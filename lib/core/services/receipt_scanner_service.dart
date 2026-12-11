import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sakuin/core/utils/receipt_parser.dart';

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

  /// Uji cepat apakah Gemini API Key valid dan dapat menghubungi server Gemini.
  Future<String?> testGeminiApiKey(String apiKey) async {
    final cleaned = apiKey.trim();
    if (cleaned.isEmpty) return 'API Key kosong';
    const testModels = [
      'gemini-2.5-flash',
      'gemini-2.5-flash-lite',
      'gemini-2.0-flash',
    ];
    String? lastError;
    for (final model in testModels) {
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
                  {'text': 'Balas dengan satu kata: OK'},
                ],
              },
            ],
            'generationConfig': {
              'maxOutputTokens': 8,
              if (model.startsWith('gemini-2.5'))
                'thinkingConfig': {'thinkingBudget': 0},
            },
          }),
        );
        final res = await req.close().timeout(const Duration(seconds: 15));
        final resBody = await res.transform(utf8.decoder).join();
        if (res.statusCode == 200) {
          return null; // Sukses!
        }
        final apiMsg = _extractApiErrorMessage(resBody);
        if (res.statusCode == 401 || res.statusCode == 403) {
          return apiMsg ??
              'API Key Gemini tidak valid (HTTP ${res.statusCode})';
        }
        lastError = apiMsg ?? 'HTTP ${res.statusCode} ($model)';
      } on SocketException {
        return 'Tidak ada koneksi internet atau jaringan memblokir Google API';
      } on TimeoutException {
        lastError = 'Koneksi ke $model timeout';
      } catch (e) {
        lastError = '$e';
      } finally {
        client.close(force: true);
      }
    }
    return lastError ?? 'Gagal terhubung ke Gemini';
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

    // Urutan model:
    // 1) gemini-2.5-flash (thinkingBudget: 0 -> respons cepat ~2 detik, bebas token thought)
    // 2) gemini-2.5-flash-lite (hemat kuota free tier, sangat cepat)
    // 3) gemini-2.5-flash tanpa thinkingConfig (jaga-jaga jika API menolak field tsb)
    // 4) gemini-2.0-flash (fallback kompatibilitas)
    const attempts = <(String, bool)>[
      ('gemini-2.5-flash', true),
      ('gemini-2.5-flash-lite', true),
      ('gemini-2.5-flash', false),
      ('gemini-2.0-flash', false),
    ];
    Object? lastError;

    for (final (model, disableThinking) in attempts) {
      final bodyPayload = jsonEncode({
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
        'generationConfig': {
          'temperature': 0.1,
          'responseMimeType': 'application/json',
          if (disableThinking) 'thinkingConfig': {'thinkingBudget': 0},
        },
      });

      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 12);
      try {
        final uri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
        );
        final req = await client.postUrl(uri);
        req.headers.contentType = ContentType.json;
        req.headers.set('x-goog-api-key', apiKey);
        req.write(bodyPayload);
        final res = await req.close().timeout(const Duration(seconds: 30));
        final resBody = await res.transform(utf8.decoder).join();

        if (res.statusCode == 401 || res.statusCode == 403) {
          final apiMsg = _extractApiErrorMessage(resBody);
          throw Exception(
            apiMsg ?? 'API Key Gemini tidak valid (HTTP ${res.statusCode})',
          );
        }
        if (res.statusCode == 400 ||
            res.statusCode == 404 ||
            res.statusCode == 429 ||
            res.statusCode == 503) {
          final apiMsg = _extractApiErrorMessage(resBody);
          lastError = apiMsg != null
              ? '$model: $apiMsg (HTTP ${res.statusCode})'
              : 'Model $model gagal (HTTP ${res.statusCode})';
          continue;
        }
        if (res.statusCode != 200) {
          final apiMsg = _extractApiErrorMessage(resBody);
          lastError = apiMsg ?? 'HTTP ${res.statusCode}';
          continue;
        }

        final decoded = jsonDecode(resBody);
        if (decoded is! Map<String, dynamic>) {
          lastError = 'Format respons Gemini tidak dikenali';
          continue;
        }
        final text = extractGeminiText(decoded);
        if (text == null || text.trim().isEmpty) {
          lastError = 'Respons Gemini kosong ($model)';
          continue;
        }

        final parsed = ReceiptParser.parseGeminiJson(text);
        if (parsed != null) return parsed;
        lastError = 'JSON struk dari $model tidak dapat diparse';
      } on SocketException {
        rethrow;
      } on TimeoutException {
        lastError = TimeoutException('Koneksi ke $model melewati batas waktu');
        continue;
      } catch (e) {
        if (e.toString().contains('tidak valid') ||
            e.toString().contains('API_KEY_INVALID')) {
          rethrow;
        }
        lastError = e;
      } finally {
        client.close(force: true);
      }
    }

    if (lastError != null) throw lastError;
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
