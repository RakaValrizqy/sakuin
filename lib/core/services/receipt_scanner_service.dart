import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sakuin/core/utils/receipt_parser.dart';
import 'package:sakuin/core/utils/statement_screenshot_parser.dart';

class GeminiKeyTestResult {
  const GeminiKeyTestResult({
    required this.ok,
    required this.message,
    this.workingModel,
  });

  final bool ok;
  final String message;
  final String? workingModel;
}

class ReceiptScannerService {
  ReceiptScannerService()
    : _storage = const FlutterSecureStorage(
        aOptions: AndroidOptions(encryptedSharedPreferences: true),
      ) {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  static const _channel = MethodChannel('id.rakavalrizqy.sakuin/receipt');
  static const _kGeminiApiKey = 'sakuin_gemini_api_key';

  final FlutterSecureStorage _storage;
  final _sharedImageController = StreamController<String>.broadcast();
  List<String>? _cachedDiscoveredModels;
  String? _cachedDiscoveryKey;

  Stream<String> get sharedImageStream => _sharedImageController.stream;

  Future<void> _handleNativeCall(MethodCall call) async {
    if (call.method == 'onSharedImage') {
      final path = call.arguments as String?;
      if (path != null && path.isNotEmpty) {
        _sharedImageController.add(path);
      }
    }
  }

  Future<String?> getGeminiApiKey() async {
    try {
      final key = await _storage.read(key: _kGeminiApiKey);
      if (key == null || key.trim().isEmpty) return null;
      return key.trim();
    } catch (_) {
      return null;
    }
  }

  Future<bool> hasGeminiApiKey() async {
    final key = await getGeminiApiKey();
    return key != null && key.isNotEmpty;
  }

  Future<void> saveGeminiApiKey(String? apiKey) async {
    final cleaned = apiKey?.trim() ?? '';
    _cachedDiscoveredModels = null;
    _cachedDiscoveryKey = null;
    if (cleaned.isEmpty) {
      await _storage.delete(key: _kGeminiApiKey);
    } else {
      await _storage.write(key: _kGeminiApiKey, value: cleaned);
    }
  }

  Future<String?> captureReceiptPhoto() async {
    try {
      return await _channel.invokeMethod<String>('captureReceiptPhoto');
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Gagal membuka kamera');
    }
  }

  Future<String?> pickReceiptImage() async {
    try {
      return await _channel.invokeMethod<String>('pickReceiptImage');
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Gagal memilih gambar dari galeri');
    }
  }

  Future<String?> consumePendingSharedImage() async {
    try {
      return await _channel.invokeMethod<String>('getPendingSharedImage');
    } catch (_) {
      return null;
    }
  }

  Future<void> cleanupReceiptCache() async {
    try {
      await _channel.invokeMethod('cleanupReceiptCache');
    } catch (_) {}
  }

  /// Scan struk secara Hybrid (Opsi 3):
  /// - Jika Gemini API Key terpasang & [forceOffline] == false -> coba AI Vision Gemini terlebih dahulu
  ///   (lebih akurat untuk struk panjang, diskon/PPN, & pecah item), dan otomatis fallback ke
  ///   Google ML Kit Offline OCR jika sedang tidak ada internet / kuota habis.
  /// - Jika API key kosong atau [forceOffline] == true -> langsung jalankan ML Kit Offline OCR 100% lokal.
  Future<ParsedReceipt> scanReceipt(
    String filePath, {
    bool forceOffline = false,
  }) async {
    final apiKey = forceOffline ? null : await getGeminiApiKey();
    String? fallbackNotice;

    if (apiKey != null && apiKey.isNotEmpty) {
      try {
        final aiReceipt = await _scanWithGeminiVision(filePath, apiKey);
        if (aiReceipt != null) {
          return aiReceipt;
        }
        fallbackNotice = 'AI Vision tidak dapat membaca struk — dialihkan otomatis ke OCR Offline.';
      } on SocketException {
        fallbackNotice =
            'Sedang offline — menggunakan OCR Lokal (ML Kit) di perangkat.';
      } on TimeoutException {
        fallbackNotice =
            'Koneksi ke Gemini lambat — dialihkan ke OCR Lokal (ML Kit).';
      } catch (e) {
        fallbackNotice =
            'Gemini tidak tersedia ($e) — dialihkan ke OCR Lokal (ML Kit).';
      }
    }

    final rawText = await _recognizeTextOffline(filePath);
    return ReceiptParser.parseOcrText(
      rawText,
      engineUsed: 'mlkit_offline',
      fallbackNotice: fallbackNotice,
    );
  }

  /// Ekstrak daftar transaksi dari screenshot riwayat/mutasi m-Banking & E-Wallet
  /// (Livin' by Mandiri, wondr by BNI, DANA, GoPay, BCA/myBCA, OVO, ShopeePay, SeaBank, BRImo, dll.).
  /// Hibrida: mencoba Gemini Vision jika API Key aktif, dan otomatis fallback ke OCR Lokal ML Kit.
  Future<ParsedStatementResult> scanStatementScreenshot(
    String filePath, {
    bool forceOffline = false,
  }) async {
    final apiKey = forceOffline ? null : await getGeminiApiKey();
    String? fallbackNotice;

    if (apiKey != null && apiKey.isNotEmpty) {
      try {
        final aiRes = await _scanStatementWithGeminiVision(filePath, apiKey);
        if (aiRes != null && aiRes.transactions.isNotEmpty) {
          return aiRes;
        }
        fallbackNotice = 'AI Vision tidak menemukan baris mutasi — dialihkan otomatis ke OCR Lokal (ML Kit).';
      } on SocketException {
        fallbackNotice =
            'Sedang offline — menggunakan OCR Lokal (ML Kit) di perangkat.';
      } on TimeoutException {
        fallbackNotice =
            'Koneksi ke Gemini lambat — dialihkan ke OCR Lokal (ML Kit).';
      } catch (e) {
        fallbackNotice =
            'Gemini tidak tersedia ($e) — dialihkan ke OCR Lokal (ML Kit).';
      }
    }

    final rawText = await _recognizeTextOffline(filePath);
    return StatementScreenshotParser.parseOcrText(
      rawText,
      engineUsed: 'mlkit_offline',
      fallbackNotice: fallbackNotice,
    );
  }

  Future<String> _recognizeTextOffline(String filePath) async {
    try {
      final text = await _channel.invokeMethod<String>('recognizeText', {
        'filePath': filePath,
      });
      return text ?? '';
    } on PlatformException catch (e) {
      throw Exception(e.message ?? 'Gagal menjalankan OCR lokal');
    }
  }

  /// Deteksi MIME type gambar dari magic bytes agar aman walau kompresi dilewati.
  static String detectImageMimeType(Uint8List bytes) {
    if (bytes.length >= 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'image/webp';
    }
    return 'image/jpeg';
  }

  /// Ekstrak teks output dari respons JSON Gemini, melewati bagian `thought: true`
  /// yang dihasilkan model thinking (seperti gemini-2.5-flash).
  static String? extractGeminiText(Map<String, dynamic> decoded) {
    final candidates = decoded['candidates'] as List?;
    if (candidates == null || candidates.isEmpty) return null;
    final first = candidates.first;
    if (first is! Map) return null;
    final content = first['content'];
    if (content is! Map) return null;
    final parts = content['parts'] as List?;
    if (parts == null || parts.isEmpty) return null;

    final buffer = StringBuffer();
    for (final p in parts) {
      if (p is! Map) continue;
      if (p['thought'] == true) continue;
      final t = p['text'];
      if (t is String && t.trim().isNotEmpty) {
        if (buffer.isNotEmpty) buffer.writeln();
        buffer.write(t.trim());
      }
    }
    if (buffer.isNotEmpty) return buffer.toString();

    // Fallback jika semua part bertanda thought
    for (final p in parts) {
      if (p is Map &&
          p['text'] is String &&
          (p['text'] as String).trim().isNotEmpty) {
        return (p['text'] as String).trim();
      }
    }
    return null;
  }

  static String? _extractApiErrorMessage(String resBody) {
    try {
      final decoded = jsonDecode(resBody);
      if (decoded is Map && decoded['error'] is Map) {
        final msg = (decoded['error'] as Map)['message'];
        if (msg is String && msg.trim().isNotEmpty) return msg.trim();
      }
    } catch (_) {}
    return null;
  }

  static const List<String> _fallbackFlashModels = [
    'gemini-flash-latest',
    'gemini-3.8-flash',
    'gemini-3.5-flash-lite',
    'gemini-2.5-flash',
    'gemini-2.5-flash-lite',
  ];

  /// Pilih dan urutkan model Flash/Vision aktif terbaik dari respons resmi
  /// `GET https://generativelanguage.googleapis.com/v1beta/models`.
  static List<String> selectBestFlashModelsFromList(
    Map<String, dynamic> decoded,
  ) {
    final rawModels = decoded['models'];
    if (rawModels is! List) return const [];

    final excludedTokens = [
      'embedding',
      'aqa',
      'imagen',
      'veo',
      'tts',
      'audio',
      'live',
      'robotics',
      'computer-use',
      'deep-research',
      'gemini-1.',
      'gemini-2.0',
      'bison',
      'gecko',
    ];

    final candidates = <String>[];
    for (final entry in rawModels) {
      if (entry is! Map) continue;
      final methods = entry['supportedGenerationMethods'];
      if (methods is! List || !methods.contains('generateContent')) continue;
      var name = (entry['name'] as String?)?.trim() ?? '';
      if (name.startsWith('models/')) {
        name = name.substring('models/'.length);
      }
      if (name.isEmpty) continue;
      final lower = name.toLowerCase();
      if (!lower.startsWith('gemini-')) continue;
      if (excludedTokens.any(lower.contains)) continue;
      // Prioritaskan model cepat/multimodal: flash, flash-lite, atau seri 4 cepat (neon/carbon/hydrogen)
      final isFastMultimodal =
          lower.contains('flash') ||
          lower.contains('neon') ||
          lower.contains('carbon') ||
          lower.contains('hydrogen');
      if (!isFastMultimodal) continue;
      candidates.add(name);
    }

    int scoreModel(String model) {
      final m = model.toLowerCase();
      if (m == 'gemini-flash-latest') return 10000;
      if (m == 'gemini-flash-lite-latest') return 9500;

      // Ekstrak versi numerik mis. gemini-3.8-flash -> 3*100 + 8*10 = 380
      final verMatch = RegExp(r'^gemini-(\d+)(?:\.(\d+))?').firstMatch(m);
      final major = int.tryParse(verMatch?.group(1) ?? '') ?? 0;
      final minor = int.tryParse(verMatch?.group(2) ?? '') ?? 0;
      var score = major * 1000 + minor * 100;

      if (m.contains('flash') && !m.contains('lite')) {
        score += 60;
      } else if (m.contains('flash-lite') || m.contains('lite')) {
        score += 45;
      } else if (m.contains('neon') || m.contains('carbon')) {
        score += 55;
      }

      // Utamakan model stabil dibandingkan preview/exp/dated snapshot
      if (m.contains('preview') || m.contains('exp')) score -= 15;
      if (RegExp(r'-\d{3,4}$').hasMatch(m)) score -= 10;
      return score;
    }

    final unique = candidates.toSet().toList()
      ..sort((a, b) => scoreModel(b).compareTo(scoreModel(a)));
    return unique.take(6).toList();
  }

  /// Temukan daftar model aktif yang tersedia pada API Key pengguna via `/v1beta/models`
  /// (gratis, 0 kuota generate, di-cache di memori) agar tahan jangka panjang saat Google ganti generasi model.
  Future<List<String>> _resolveCandidateModels(
    String apiKey, {
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh &&
        _cachedDiscoveryKey == apiKey &&
        _cachedDiscoveredModels != null &&
        _cachedDiscoveredModels!.isNotEmpty) {
      return _cachedDiscoveredModels!;
    }

    final discovered = <String>[];
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models?pageSize=100',
      );
      final req = await client.getUrl(uri);
      req.headers.set('x-goog-api-key', apiKey);
      final res = await req.close().timeout(const Duration(seconds: 10));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 401 || res.statusCode == 403) {
        final apiMsg = _extractApiErrorMessage(body);
        throw Exception(
          apiMsg ?? 'API Key Gemini tidak valid (HTTP ${res.statusCode})',
        );
      }
      if (res.statusCode == 200) {
        final decoded = jsonDecode(body);
        if (decoded is Map<String, dynamic>) {
          discovered.addAll(selectBestFlashModelsFromList(decoded));
        }
      }
    } on SocketException {
      rethrow;
    } catch (e) {
      if (e.toString().contains('tidak valid') ||
          e.toString().contains('API_KEY_INVALID')) {
        rethrow;
      }
      // Jika list models gagal sementara, lanjut pakai daftar fallback terbaru
    } finally {
      client.close(force: true);
    }

    final merged = <String>[
      ...discovered,
      for (final fb in _fallbackFlashModels)
        if (!discovered.contains(fb)) fb,
    ];
    if (discovered.isNotEmpty) {
      _cachedDiscoveryKey = apiKey;
      _cachedDiscoveredModels = merged;
    }
    return merged;
  }

  /// Uji cepat apakah Gemini API Key valid dan dapat menghubungi server Gemini.
  /// Mengembalikan nama model aktif yang berhasil dipakai.
  Future<GeminiKeyTestResult> testGeminiApiKey(String apiKey) async {
    final cleaned = apiKey.trim();
    if (cleaned.isEmpty) {
      return const GeminiKeyTestResult(ok: false, message: 'API Key kosong');
    }

    late List<String> candidates;
    try {
      candidates = await _resolveCandidateModels(cleaned, forceRefresh: true);
    } on SocketException {
      return const GeminiKeyTestResult(
        ok: false,
        message:
            'Tidak ada koneksi internet atau jaringan memblokir Google API',
      );
    } catch (e) {
      return GeminiKeyTestResult(ok: false, message: '$e');
    }

    final errors = <String>[];
    for (final model in candidates.take(4)) {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 10);
      try {
        final uri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
        );
        final req = await client.postUrl(uri);
        req.headers.contentType = ContentType.json;
        req.headers.set('x-goog-api-key', cleaned);
        req.write(
          jsonEncode({
            'contents': [
              {
                'parts': [
                  {'text': 'Balas satu kata saja: OK'},
                ],
              },
            ],
          }),
        );
        final res = await req.close().timeout(const Duration(seconds: 15));
        final resBody = await res.transform(utf8.decoder).join();
        if (res.statusCode == 200) {
          return GeminiKeyTestResult(
            ok: true,
            workingModel: model,
            message:
                'Koneksi Gemini berhasil via $model! Siap dipakai untuk Scan Struk.',
          );
        }
        final apiMsg = _extractApiErrorMessage(resBody);
        if (res.statusCode == 401 || res.statusCode == 403) {
          return GeminiKeyTestResult(
            ok: false,
            message:
                apiMsg ?? 'API Key Gemini tidak valid (HTTP ${res.statusCode})',
          );
        }
        errors.add('$model: ${apiMsg ?? "HTTP ${res.statusCode}"}');
      } on SocketException {
        return const GeminiKeyTestResult(
          ok: false,
          message:
              'Tidak ada koneksi internet atau jaringan memblokir Google API',
        );
      } on TimeoutException {
        errors.add('$model: timeout');
      } catch (e) {
        errors.add('$model: $e');
      } finally {
        client.close(force: true);
      }
    }
    return GeminiKeyTestResult(
      ok: false,
      message: errors.isEmpty
          ? 'Gagal terhubung ke Gemini'
          : errors.take(2).join(' | '),
    );
  }

  Future<ParsedReceipt?> _scanWithGeminiVision(
    String filePath,
    String apiKey,
  ) async {
    var preparedPath = filePath;
    try {
      final compressed = await _channel.invokeMethod<String>(
        'prepareImageForAi',
        {'filePath': filePath},
      );
      if (compressed != null && compressed.isNotEmpty) {
        preparedPath = compressed;
      }
    } catch (_) {}

    final bytes = await File(preparedPath).readAsBytes();
    final mimeType = detectImageMimeType(bytes);
    final b64 = base64Encode(bytes);

    const prompt = '''
Kamu adalah pembaca struk belanja & bukti transaksi Indonesia (Rupiah).
Ekstrak gambar struk ini menjadi JSON MURNI tanpa markdown dengan format persis:
{
  "merchantName": "Nama toko/resto/merchant",
  "date": "YYYY-MM-DD atau null jika tidak terbaca",
  "items": [
    {"name": "Nama produk/menu", "quantity": 1, "totalPrice": 15000, "category": "Makanan & Minuman"}
  ],
  "tax": 0,
  "serviceCharge": 0,
  "discount": 0,
  "total": 15000
}
Aturan penting:
- Semua nominal dalam integer Rupiah tanpa titik/koma (contoh: 15000, bukan "15.000").
- totalPrice pada setiap item adalah total baris item tersebut (qty x harga satuan).
- discount adalah angka positif (total potongan/promo/voucher).
- Jangan masukkan baris TUNAI, KEMBALI, QRIS, DEBIT, atau SUBTOTAL sebagai item.
- Untuk category pilih salah satu dari: "Makanan & Minuman", "Belanja", "Transportasi", "Tagihan & Utilitas", "Kesehatan", "Hiburan", "Lainnya".
''';

    final models = await _resolveCandidateModels(apiKey);
    final attemptErrors = <String>[];

    Future<({int statusCode, String body})> callModel(
      String model, {
      required bool useJsonConfig,
    }) async {
      final payload = <String, dynamic>{
        'contents': [
          {
            'parts': [
              {'text': prompt},
              {
                'inline_data': {'mime_type': mimeType, 'data': b64},
              },
            ],
          },
        ],
        if (useJsonConfig)
          'generationConfig': {
            'temperature': 0.1,
            'responseMimeType': 'application/json',
          },
      };

      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 12);
      try {
        final uri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
        );
        final req = await client.postUrl(uri);
        req.headers.contentType = ContentType.json;
        req.headers.set('x-goog-api-key', apiKey);
        req.write(jsonEncode(payload));
        final res = await req.close().timeout(const Duration(seconds: 30));
        final resBody = await res.transform(utf8.decoder).join();
        return (statusCode: res.statusCode, body: resBody);
      } finally {
        client.close(force: true);
      }
    }

    for (final model in models.take(4)) {
      try {
        var result = await callModel(model, useJsonConfig: true);
        // Jika model menolak generationConfig tertentu (HTTP 400), ulangi 1x dengan payload polos
        if (result.statusCode == 400) {
          result = await callModel(model, useJsonConfig: false);
        }

        if (result.statusCode == 401 || result.statusCode == 403) {
          final apiMsg = _extractApiErrorMessage(result.body);
          throw Exception(
            apiMsg ?? 'API Key Gemini tidak valid (HTTP ${result.statusCode})',
          );
        }
        if (result.statusCode != 200) {
          final apiMsg = _extractApiErrorMessage(result.body);
          attemptErrors.add(
            apiMsg != null
                ? '$model: $apiMsg (HTTP ${result.statusCode})'
                : '$model: HTTP ${result.statusCode}',
          );
          continue;
        }

        final decoded = jsonDecode(result.body);
        if (decoded is! Map<String, dynamic>) {
          attemptErrors.add('$model: respons tidak dikenali');
          continue;
        }
        final text = extractGeminiText(decoded);
        if (text == null || text.trim().isEmpty) {
          attemptErrors.add('$model: respons kosong');
          continue;
        }

        final parsed = ReceiptParser.parseGeminiJson(text);
        if (parsed != null) return parsed;
        attemptErrors.add('$model: JSON struk tidak dapat diparse');
      } on SocketException {
        rethrow;
      } on TimeoutException {
        attemptErrors.add('$model: timeout');
        continue;
      } catch (e) {
        if (e.toString().contains('tidak valid') ||
            e.toString().contains('API_KEY_INVALID')) {
          rethrow;
        }
        attemptErrors.add('$model: $e');
      }
    }

    if (attemptErrors.isNotEmpty) {
      throw Exception(attemptErrors.take(2).join(' | '));
    }
    return null;
  }

  Future<ParsedStatementResult?> _scanStatementWithGeminiVision(
    String filePath,
    String apiKey,
  ) async {
    var preparedPath = filePath;
    try {
      final compressed = await _channel.invokeMethod<String>(
        'prepareImageForAi',
        {'filePath': filePath},
      );
      if (compressed != null && compressed.isNotEmpty) {
        preparedPath = compressed;
      }
    } catch (_) {}

    final bytes = await File(preparedPath).readAsBytes();
    final mimeType = detectImageMimeType(bytes);
    final b64 = base64Encode(bytes);
    final now = DateTime.now();
    final todayIso =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

    final prompt =
        '''
Kamu adalah pembaca screenshot riwayat/mutasi transaksi m-Banking & E-Wallet Indonesia (Livin' by Mandiri, wondr by BNI, DANA, GoPay, BCA/myBCA, OVO, ShopeePay, SeaBank, BRImo, Jago, Blu).
Tanggal hari ini adalah $todayIso.
Ekstrak SELURUH baris transaksi yang terlihat pada screenshot ini menjadi JSON MURNI tanpa markdown dengan format persis:
{
  "sourceBank": "Mandiri | BNI | DANA | GoPay | BCA | OVO | ShopeePay | SeaBank | BRI | BSI | Jago | Blu | null",
  "transactions": [
    {
      "type": "expense | income",
      "amount": 25000,
      "title": "Nama singkat item / keterangan transaksi",
      "merchantName": "Nama merchant / pengirim / penerima atau null",
      "date": "YYYY-MM-DD",
      "time": "HH:mm atau null",
      "category": "Makanan & Minuman | Transportasi | Belanja | Tagihan & Utilitas | Kesehatan | Hiburan | Gaji | Bonus | Hadiah | Lainnya"
    }
  ]
}
Aturan penting:
- Semua nominal integer Rupiah positif tanpa titik/koma (contoh: 25000).
- Gunakan tanda (- / merah / DB / Keluar / Bayar / QRIS) sebagai "expense", dan (+ / hijau / CR / Masuk / Terima / Top Up) sebagai "income".
- JANGAN masukkan baris ringkasan saldo ("Saldo Rekening", "Total Pengeluaran", "Total Pemasukan") sebagai transaksi.
- Jika tertulis "Hari ini", gunakan $todayIso; jika "Kemarin", gunakan tanggal kemarin.
- Pertahankan urutan transaksi dari atas ke bawah sesuai screenshot.
''';

    final models = await _resolveCandidateModels(apiKey);
    final attemptErrors = <String>[];

    Future<({int statusCode, String body})> callModel(
      String model, {
      required bool useJsonConfig,
    }) async {
      final payload = <String, dynamic>{
        'contents': [
          {
            'parts': [
              {'text': prompt},
              {
                'inline_data': {'mime_type': mimeType, 'data': b64},
              },
            ],
          },
        ],
        if (useJsonConfig)
          'generationConfig': {
            'temperature': 0.1,
            'responseMimeType': 'application/json',
          },
      };

      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 12);
      try {
        final uri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
        );
        final req = await client.postUrl(uri);
        req.headers.contentType = ContentType.json;
        req.headers.set('x-goog-api-key', apiKey);
        req.write(jsonEncode(payload));
        final res = await req.close().timeout(const Duration(seconds: 35));
        final resBody = await res.transform(utf8.decoder).join();
        return (statusCode: res.statusCode, body: resBody);
      } finally {
        client.close(force: true);
      }
    }

    for (final model in models.take(4)) {
      try {
        var result = await callModel(model, useJsonConfig: true);
        if (result.statusCode == 400) {
          result = await callModel(model, useJsonConfig: false);
        }
        if (result.statusCode == 401 || result.statusCode == 403) {
          final apiMsg = _extractApiErrorMessage(result.body);
          throw Exception(
            apiMsg ?? 'API Key Gemini tidak valid (HTTP ${result.statusCode})',
          );
        }
        if (result.statusCode != 200) {
          final apiMsg = _extractApiErrorMessage(result.body);
          attemptErrors.add(
            apiMsg != null
                ? '$model: $apiMsg (HTTP ${result.statusCode})'
                : '$model: HTTP ${result.statusCode}',
          );
          continue;
        }
        final decoded = jsonDecode(result.body);
        if (decoded is! Map<String, dynamic>) continue;
        final text = extractGeminiText(decoded);
        if (text == null || text.trim().isEmpty) continue;
        final parsed = StatementScreenshotParser.parseGeminiJson(
          text,
          referenceNow: now,
        );
        if (parsed != null && parsed.transactions.isNotEmpty) return parsed;
        attemptErrors.add('$model: JSON mutasi tidak dapat diparse');
      } on SocketException {
        rethrow;
      } on TimeoutException {
        attemptErrors.add('$model: timeout');
        continue;
      } catch (e) {
        if (e.toString().contains('tidak valid') ||
            e.toString().contains('API_KEY_INVALID')) {
          rethrow;
        }
        attemptErrors.add('$model: $e');
      }
    }

    if (attemptErrors.isNotEmpty) {
      throw Exception(attemptErrors.take(2).join(' | '));
    }
    return null;
  }

  void dispose() {
    _sharedImageController.close();
  }
}

final receiptScannerServiceProvider = Provider<ReceiptScannerService>((ref) {
  final svc = ReceiptScannerService();
  ref.onDispose(svc.dispose);
  return svc;
});

final hasGeminiApiKeyProvider = FutureProvider<bool>((ref) {
  return ref.watch(receiptScannerServiceProvider).hasGeminiApiKey();
});
