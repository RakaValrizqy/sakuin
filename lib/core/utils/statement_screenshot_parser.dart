import 'dart:convert';

import 'package:sakuin/core/utils/text_formatter.dart';

/// Satu baris transaksi hasil ekstraksi dari screenshot riwayat/mutasi m-Banking & E-Wallet
/// (Livin' by Mandiri, wondr by BNI, DANA, GoPay, BCA/myBCA, OVO, ShopeePay, SeaBank, BRI/BRImo, dll.).
class ParsedStatementTx {
  const ParsedStatementTx({
    required this.id,
    required this.type, // 'expense' | 'income'
    required this.amount,
    required this.title,
    this.merchantName,
    required this.occurredAt,
    this.suggestedCategoryName,
    this.rawLine = '',
  });

  final String id;
  final String type;
  final int amount;
  final String title;
  final String? merchantName;
  final DateTime occurredAt;
  final String? suggestedCategoryName;
  final String rawLine;
}

class ParsedStatementResult {
  const ParsedStatementResult({
    this.sourceBank,
    required this.transactions,
    required this.engineUsed, // 'gemini_vision' | 'mlkit_offline'
    this.rawText = '',
    this.fallbackNotice,
  });

  final String? sourceBank;
  final List<ParsedStatementTx> transactions;
  final String engineUsed;
  final String rawText;
  final String? fallbackNotice;
}

/// Parser hibrida (Gemini Vision JSON + OCR Offline ML Kit) khusus mutasi/riwayat
/// transaksi m-Banking & E-Wallet Indonesia.
class StatementScreenshotParser {
  StatementScreenshotParser._();

  static const Map<String, int> _monthMap = {
    'jan': 1,
    'januari': 1,
    'january': 1,
    'feb': 2,
    'februari': 2,
    'february': 2,
    'mar': 3,
    'maret': 3,
    'march': 3,
    'apr': 4,
    'april': 4,
    'mei': 5,
    'may': 5,
    'jun': 6,
    'juni': 6,
    'june': 6,
    'jul': 7,
    'juli': 7,
    'july': 7,
    'agu': 8,
    'agt': 8,
    'agustus': 8,
    'aug': 8,
    'august': 8,
    'sep': 9,
    'sept': 9,
    'september': 9,
    'okt': 10,
    'oktober': 10,
    'oct': 10,
    'october': 10,
    'nov': 11,
    'november': 11,
    'des': 12,
    'desember': 12,
    'dec': 12,
    'december': 12,
  };

  /// Deteksi nama bank / e-wallet sumber dari teks screenshot (Livin', wondr, DANA, GoPay, dll.).
  static String? detectSourceApp(String rawText) {
    final lower = rawText.toLowerCase();
    if (lower.contains("livin") || lower.contains('mandiri')) return 'Mandiri';
    if (lower.contains('wondr') ||
        lower.contains('bni mobile') ||
        RegExp(r'\bbni\b').hasMatch(lower)) {
      return 'BNI';
    }
    if (lower.contains('gopay') || lower.contains('gojek')) return 'GoPay';
    if (lower.contains('shopeepay') || lower.contains('spay')) {
      return 'ShopeePay';
    }
    if (lower.contains('seabank')) return 'SeaBank';
    if (lower.contains('blu by bca')) return 'Blu';
    if (lower.contains('mybca') ||
        lower.contains('m-bca') ||
        lower.contains('bca mobile') ||
        RegExp(r'\bbca\b').hasMatch(lower)) {
      return 'BCA';
    }
    if (lower.contains('brimo') || RegExp(r'\bbri\b').hasMatch(lower)) {
      return 'BRI';
    }
    if (lower.contains('byond') || RegExp(r'\bbsi\b').hasMatch(lower)) {
      return 'BSI';
    }
    if (RegExp(r'\bdana\b').hasMatch(lower) ||
        lower.contains('dana protection') ||
        lower.contains('riwayat dana')) {
      return 'DANA';
    }
    if (RegExp(r'\bovo\b').hasMatch(lower)) return 'OVO';
    if (lower.contains('linkaja')) return 'LinkAja';
    if (lower.contains('bank jago') || RegExp(r'\bjago\b').hasMatch(lower)) {
      return 'Jago';
    }
    return null;
  }

  /// Parse JSON terstruktur hasil Gemini Vision untuk screenshot mutasi bank/e-wallet.
  static ParsedStatementResult? parseGeminiJson(
    String rawResponse, {
    DateTime? referenceNow,
  }) {
    final now = referenceNow ?? DateTime.now();
    final cleaned = _stripCodeFence(rawResponse);
    if (cleaned.isEmpty) return null;

    dynamic decoded;
    try {
      decoded = jsonDecode(cleaned);
    } catch (_) {
      final start = cleaned.indexOf('{');
      final end = cleaned.lastIndexOf('}');
      if (start < 0 || end <= start) return null;
      try {
        decoded = jsonDecode(cleaned.substring(start, end + 1));
      } catch (_) {
        return null;
      }
    }

    if (decoded is! Map<String, dynamic>) return null;
    final rawSource =
        (decoded['sourceBank'] ?? decoded['sourceApp']) as String?;
    final detectedSource = (rawSource != null && rawSource.trim().isNotEmpty)
        ? (detectSourceApp(rawSource) ??
              TextFormatter.toSmartTitleCase(rawSource))
        : null;

    final rawList = decoded['transactions'];
    if (rawList is! List) return null;

    final txs = <ParsedStatementTx>[];
    for (var i = 0; i < rawList.length; i++) {
      final row = rawList[i];
      if (row is! Map) continue;
      final amt = _toPositiveInt(row['amount']);
      if (amt <= 0) continue;

      final rawType = (row['type'] as String? ?? 'expense')
          .toLowerCase()
          .trim();
      final type = rawType == 'income' ? 'income' : 'expense';
      final rawTitle = (row['title'] ?? row['itemName'] ?? '')
          .toString()
          .trim();
      final rawMerchant = (row['merchantName'] ?? row['merchant'] ?? '')
          .toString()
          .trim();

      final cleanMerchant = rawMerchant.isEmpty
          ? null
          : TextFormatter.toSmartTitleCase(rawMerchant);
      final cleanTitle = rawTitle.isNotEmpty
          ? TextFormatter.toSmartTitleCase(rawTitle)
          : (cleanMerchant ??
                (type == 'income' ? 'Pemasukan Mutasi' : 'Transaksi Mutasi'));

      final dateStr = (row['date'] as String?)?.trim();
      final timeStr = (row['time'] as String?)?.trim();
      final dt = _parseIsoDateAndTime(dateStr, timeStr, now);

      final cat = (row['category'] as String?)?.trim();
      final effectiveCat = (cat != null && cat.isNotEmpty)
          ? cat
          : guessCategoryName(cleanTitle, cleanMerchant, type);

      txs.add(
        ParsedStatementTx(
          id: 'stmt_ai_${now.microsecondsSinceEpoch}_$i',
          type: type,
          amount: amt,
          title: cleanTitle,
          merchantName: cleanMerchant,
          occurredAt: dt,
          suggestedCategoryName: effectiveCat,
          rawLine: '$cleanTitle • $amt',
        ),
      );
    }

    if (txs.isEmpty) return null;
    return ParsedStatementResult(
      sourceBank: detectedSource,
      transactions: txs,
      engineUsed: 'gemini_vision',
      rawText: cleaned,
    );
  }

  /// Parse teks OCR mentah (ML Kit Offline) dari screenshot riwayat transaksi
  /// Livin' by Mandiri, wondr by BNI, DANA, GoPay, BCA, OVO, ShopeePay, SeaBank, BRImo.
  static ParsedStatementResult parseOcrText(
    String rawText, {
    DateTime? referenceNow,
    String engineUsed = 'mlkit_offline',
    String? fallbackNotice,
  }) {
    final now = referenceNow ?? DateTime.now();
    final source = detectSourceApp(rawText);
    final lines = rawText
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim().replaceAll(RegExp(r'\s+'), ' '))
        .where((l) => l.isNotEmpty)
        .toList();

    final txs = <ParsedStatementTx>[];
    var currentDate = DateTime(now.year, now.month, now.day, 12, 0);
    DateTime? pendingTxTime;
    final pendingDesc = <String>[];

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (_isUiChromeNoise(line)) continue;

      // 1. Cek apakah baris adalah header tanggal murni (mis. "Hari ini", "17 Des 2026", "Kemarin")
      //    tanpa jam agar baris jam seperti "14:20 WIB" tidak menghapus deskripsi transaksi.
      final headerDate = _tryParseDateHeader(line, now);
      if (headerDate != null && _extractAmountMatch(line) == null) {
        currentDate = headerDate;
        pendingTxTime = null;
        pendingDesc.clear();
        continue;
      }

      // 2. Cek apakah baris mengandung nominal transaksi
      final amtMatch = _extractAmountMatch(line);
      if (amtMatch == null) {
        // Baris teks biasa (kemungkinan judul / merchant / sub-keterangan / jam)
        final inlineDate = _tryParseInlineDateOrTime(line, currentDate, now);
        if (inlineDate != null && _isPureDateOrTimeLine(line)) {
          if (pendingDesc.isNotEmpty) {
            // Jam/tanggal milik transaksi yang deskripsinya baru saja terbaca
            pendingTxTime = inlineDate;
          } else if (txs.isNotEmpty) {
            // Jika baru saja ada transaksi tepat sebelumnya tanpa jam, perbarui jamnya
            final last = txs.last;
            txs[txs.length - 1] = ParsedStatementTx(
              id: last.id,
              type: last.type,
              amount: last.amount,
              title: last.title,
              merchantName: last.merchantName,
              occurredAt: inlineDate,
              suggestedCategoryName: last.suggestedCategoryName,
              rawLine: last.rawLine,
            );
          } else {
            currentDate = inlineDate;
          }
          continue;
        }
        pendingDesc.add(line);
        if (pendingDesc.length > 3) {
          pendingDesc.removeAt(0);
        }
        continue;
      }

      // Baris ini memiliki nominal! Cek apakah baris summary/saldo (bukan transaksi)
      final beforeAmt = line.substring(0, amtMatch.start).trim();
      final combinedContext = [
        ...pendingDesc,
        if (beforeAmt.isNotEmpty) beforeAmt,
      ].join(' ');
      if (_isSummaryBalanceContext(beforeAmt) ||
          (beforeAmt.isEmpty &&
              pendingDesc.isNotEmpty &&
              _isSummaryBalanceContext(pendingDesc.last))) {
        pendingTxTime = null;
        pendingDesc.clear();
        continue;
      }

      // Cek apakah baris berikutnya punya keterangan/jam (pola beberapa app: nominal di kanan, tanggal/sub di bawah)
      var txDate = pendingTxTime ?? currentDate;
      final inlineFromLine = _tryParseInlineDateOrTime(line, currentDate, now);
      if (inlineFromLine != null) {
        txDate = inlineFromLine;
      } else if (pendingTxTime == null) {
        for (final d in pendingDesc) {
          final parsed = _tryParseInlineDateOrTime(d, currentDate, now);
          if (parsed != null) {
            txDate = parsed;
            break;
          }
        }
      }

      // Ekstrak label deskripsi terbaik (bersihkan tanggal/jam dari teks judul)
      final descCandidates = <String>[
        for (final d in pendingDesc)
          if (!_isPureDateOrTimeLine(d) && !_isStatusOnlyWord(d)) d,
        if (beforeAmt.isNotEmpty &&
            !_isPureDateOrTimeLine(beforeAmt) &&
            !_isStatusOnlyWord(beforeAmt))
          beforeAmt,
      ];

      // Jika sebelum nominal kosong, intip 1 baris sesudahnya (mis. layout nominal di atas, keterangan di bawah)
      if (descCandidates.isEmpty && i + 1 < lines.length) {
        final nextLine = lines[i + 1];
        if (!_isUiChromeNoise(nextLine) &&
            _extractAmountMatch(nextLine) == null &&
            _tryParseDateHeader(nextLine, now) == null &&
            !_isPureDateOrTimeLine(nextLine)) {
          descCandidates.add(nextLine);
          i++;
        }
      }

      // Jika baris setelah transaksi adalah jam (mis. "14:20 WIB" atau "17 Des 2026 • 12:30"),
      // kaitkan ke transaksi ini. Jangan pernah mencuri header tanggal murni milik kelompok berikutnya!
      if (i + 1 < lines.length) {
        final nextLine = lines[i + 1];
        if (_isPureDateOrTimeLine(nextLine) && _hasTimeToken(nextLine)) {
          final nextDt = _tryParseInlineDateOrTime(nextLine, currentDate, now);
          if (nextDt != null) {
            txDate = nextDt;
            i++;
          }
        }
      }

      final type = _inferDirection(
        explicitSign: amtMatch.sign,
        contextText: '$combinedContext ${descCandidates.join(' ')}',
      );

      final parsedLabels = _extractTitleAndMerchant(
        descCandidates,
        type: type,
        sourceBank: source,
      );

      txs.add(
        ParsedStatementTx(
          id: 'stmt_ocr_${now.microsecondsSinceEpoch}_${txs.length}',
          type: type,
          amount: amtMatch.amount,
          title: parsedLabels.title,
          merchantName: parsedLabels.merchant,
          occurredAt: txDate,
          suggestedCategoryName: guessCategoryName(
            parsedLabels.title,
            parsedLabels.merchant,
            type,
          ),
          rawLine: line,
        ),
      );

      pendingTxTime = null;
      pendingDesc.clear();
    }

    return ParsedStatementResult(
      sourceBank: source,
      transactions: txs,
      engineUsed: engineUsed,
      rawText: rawText,
      fallbackNotice: fallbackNotice,
    );
  }

  /// Tebak nama kategori awal dari judul & merchant (tetap bisa diubah user per baris).
  static String guessCategoryName(String title, String? merchant, String type) {
    final text = '$title ${merchant ?? ''}'.toLowerCase();
    if (type == 'income') {
      if (text.contains('gaji') ||
          text.contains('payroll') ||
          text.contains('salary')) {
        return 'Gaji';
      }
      if (text.contains('bonus') ||
          text.contains('cashback') ||
          text.contains('reward')) {
        return 'Bonus';
      }
      if (text.contains('hadiah') || text.contains('gift')) {
        return 'Hadiah';
      }
      return 'Lainnya';
    }
    if (RegExp(
      r'makan|kopi|coffee|cafe|resto|warung|warteg|ayam|bakso|mie|sate|nasi|bubur|gofood|grabfood|shopeefood|mcd|kfc|solaria|mixue|fore|kenangan|janji jiwa|starbucks|chatime|hokben|indomaret|alfamart|alfamidi|lawson',
    ).hasMatch(text)) {
      return 'Makanan & Minuman';
    }
    if (RegExp(
      r'gojek|goride|gocar|grab|grabbike|grabcar|maxim|bensin|spbu|pertamina|shell|parkir|tol|e-toll|kai|kereta|krl|mrt|lrt|transjakarta|tiket',
    ).hasMatch(text)) {
      return 'Transportasi';
    }
    if (RegExp(
      r'pln|listrik|pdam|wifi|indihome|biznet|telkomsel|indosat|xl|tri|pulsa|paket data|bpjs|tagihan|biaya admin|admin',
    ).hasMatch(text)) {
      return 'Tagihan & Utilitas';
    }
    if (RegExp(
      r'tokopedia|shopee|lazada|blibli|uniqlo|mall|belanja|supermarket|superindo|hypermart|transmart',
    ).hasMatch(text)) {
      return 'Belanja';
    }
    if (RegExp(r'apotek|kimia farma|halodoc|klinik|rs |rumah sakit|dokter|obat')
        .hasMatch(text)) {
      return 'Kesehatan';
    }
    if (RegExp(
      r'spotify|netflix|youtube|bioskop|xxi|cgv|game|steam|playstation|hiburan',
    ).hasMatch(text)) {
      return 'Hiburan';
    }
    return 'Lainnya';
  }

  static ({String title, String? merchant}) _extractTitleAndMerchant(
    List<String> candidates, {
    required String type,
    String? sourceBank,
  }) {
    if (candidates.isEmpty) {
      return (
        title: type == 'income' ? 'Dana Masuk' : 'Transaksi Mutasi',
        merchant: null,
      );
    }

    // Bersihkan prefiks umum m-Banking ("Pembayaran QRIS - Warung X", "QRIS Warung X", "Transfer ke Budi")
    final first = _cleanDescText(candidates.first);
    final second = candidates.length > 1 ? _cleanDescText(candidates[1]) : '';

    String? merchant;
    String title;

    final qrisToMatch = RegExp(
      r'^(?:pembayaran\s+qris|bayar\s+qris|qris|transaksi\s+qris|payment\s+qris)\s*[-:•]?\s*(.+)$',
      caseSensitive: false,
    ).firstMatch(first);
    final transferMatch = RegExp(
      r'^(?:transfer\s+(?:masuk\s+dari|keluar\s+ke|ke|dari|masuk|keluar)|kirim\s+uang(?:\s+ke)?|terima\s+(?:uang\s+)?dari|top\s*up)\s*[-:•]?\s*(.+)$',
      caseSensitive: false,
    ).firstMatch(first);

    if (qrisToMatch != null && qrisToMatch.group(1)!.trim().isNotEmpty) {
      merchant = TextFormatter.toSmartTitleCase(qrisToMatch.group(1)!);
      title = merchant;
    } else if (transferMatch != null &&
        transferMatch.group(1)!.trim().isNotEmpty) {
      final party = TextFormatter.toSmartTitleCase(transferMatch.group(1)!);
      merchant = party;
      title = TextFormatter.toSmartTitleCase(first);
    } else if (second.isNotEmpty &&
        _isGenericActionLabel(first) &&
        !_isGenericActionLabel(second)) {
      merchant = TextFormatter.toSmartTitleCase(second);
      title = merchant;
    } else {
      title = TextFormatter.toSmartTitleCase(first);
      if (second.isNotEmpty &&
          !_isGenericActionLabel(second) &&
          second.toLowerCase() != first.toLowerCase() &&
          (sourceBank == null ||
              second.toLowerCase() != sourceBank.toLowerCase())) {
        merchant = TextFormatter.toSmartTitleCase(second);
      } else if (!_isGenericActionLabel(first)) {
        merchant = title;
      }
    }

    if (title.isEmpty) {
      title = type == 'income' ? 'Dana Masuk' : 'Transaksi Mutasi';
    }
    return (title: title, merchant: merchant);
  }

  static bool _isGenericActionLabel(String s) {
    final lower = s.trim().toLowerCase();
    return lower == 'pembayaran qris' ||
        lower == 'qris' ||
        lower == 'bayar' ||
        lower == 'pembayaran' ||
        lower == 'transfer' ||
        lower == 'transfer masuk' ||
        lower == 'transfer keluar' ||
        lower == 'kirim uang' ||
        lower == 'terima uang' ||
        lower == 'top up' ||
        lower == 'debit' ||
        lower == 'kredit';
  }

  static String _cleanDescText(String raw) {
    return raw
        .replaceAll(
          RegExp(
            r'\b\d{1,2}[:.]\d{2}\s*(?:wib|wita|wit)?\b',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _inferDirection({
    required String? explicitSign,
    required String contextText,
  }) {
    if (explicitSign == '+') return 'income';
    if (explicitSign == '-') return 'expense';

    final lower = contextText.toLowerCase();
    if (RegExp(
      r'\b(transfer masuk|dana masuk|terima|diterima|top\s*up|isi saldo|refund|cashback|gaji|payroll|masuk|cr)\b',
    ).hasMatch(lower)) {
      return 'income';
    }
    return 'expense';
  }

  static ({int amount, String? sign, int start, int end})? _extractAmountMatch(
    String line,
  ) {
    // Cocokkan: -Rp 25.000, +Rp500.000,00, Rp 18.500, IDR 45.000, 25.000,00 DB, -15.000
    final re = RegExp(
      r'([+-])?\s*(?:rp\.?|idr)\s*([+-])?\s*(\d{1,3}(?:[.,]\d{3})+|\d{3,})(?:[.,](\d{2}))?(?:\s*(db|cr))?|([+-])\s*(\d{1,3}(?:\.\d{3})+)(?:,(\d{2}))?(?:\s*(db|cr))?|(\d{1,3}(?:[.,]\d{3})+)(?:[.,](\d{2}))?\s+(db|cr)\b',
      caseSensitive: false,
    );
    final matches = re.allMatches(line).toList();
    if (matches.isEmpty) return null;
    // Pada mutasi bank, nominal transaksi biasanya berada paling kanan di baris
    final m = matches.last;

    String? sign;
    String? digitsRaw;
    String? dbCr;

    if (m.group(3) != null) {
      sign = m.group(1) ?? m.group(2);
      digitsRaw = m.group(3);
      dbCr = m.group(5);
    } else if (m.group(7) != null) {
      sign = m.group(6);
      digitsRaw = m.group(7);
      dbCr = m.group(9);
    } else if (m.group(10) != null) {
      digitsRaw = m.group(10);
      dbCr = m.group(12);
    }

    if (digitsRaw == null) return null;
    final cleanDigits = digitsRaw.replaceAll(RegExp(r'[.,]'), '');
    final value = int.tryParse(cleanDigits) ?? 0;
    if (value < 100 || value > 2000000000) return null;

    if (sign == null && dbCr != null) {
      sign = dbCr.toLowerCase() == 'cr' ? '+' : '-';
    }

    return (amount: value, sign: sign, start: m.start, end: m.end);
  }

  static bool _isUiChromeNoise(String line) {
    final lower = line.toLowerCase().trim();
    if (lower.length <= 1) return true;
    // Jam status bar HP (mis. "12:13", "22:48"), baterai ("84%"), sinyal ("4G", "5G", "KB/s")
    if (RegExp(r'^\d{1,2}[:.]\d{2}$').hasMatch(lower)) return true;
    if (RegExp(r'^\d{1,3}%$').hasMatch(lower)) return true;
    if (RegExp(r'^\d+(?:[.,]\d+)?\s*(?:kb/s|mb/s|b/s)$').hasMatch(lower)) {
      return true;
    }
    const exactNoise = {
      'riwayat',
      'riwayat transaksi',
      'mutasi',
      'mutasi rekening',
      'aktivitas',
      'semua',
      'filter',
      'cari',
      'beranda',
      'home',
      'transaksi',
      'promo',
      'profil',
      'akun',
      'unduh',
      'e-statement',
      'uang masuk',
      'uang keluar',
      'pemasukan',
      'pengeluaran',
      '4g',
      '5g',
      'lte',
      'wifi',
    };
    if (exactNoise.contains(lower)) return true;
    if (lower.startsWith('cari transaksi') ||
        lower.startsWith('filter transaksi') ||
        lower.startsWith('lihat semua')) {
      return true;
    }
    return false;
  }

  static bool _isSummaryBalanceContext(String text) {
    final lower = text.toLowerCase().trim();
    if (lower.isEmpty) return false;
    return RegExp(
          r'\b(saldo akhir|saldo awal|total saldo|saldo rekening|total pengeluaran|total pemasukan|uang keluar|uang masuk|selisih|ringkasan|sisa saldo)\b',
        ).hasMatch(lower) ||
        lower == 'saldo' ||
        lower == 'pengeluaran' ||
        lower == 'pemasukan';
  }

  static bool _isStatusOnlyWord(String s) {
    final lower = s.trim().toLowerCase();
    return lower == 'berhasil' ||
        lower == 'sukses' ||
        lower == 'selesai' ||
        lower == 'completed' ||
        lower == 'success' ||
        lower == 'pending' ||
        lower == 'diproses';
  }

  static bool _isPureDateOrTimeLine(String line) {
    final cleaned = line
        .replaceAll(RegExp(r'[•·|,-]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return true;
    if (RegExp(
      r'^(?:hari ini|kemarin|today|yesterday)(?:\s+\d{1,2}[:.]\d{2}\s*(?:wib|wita|wit)?)?$',
      caseSensitive: false,
    ).hasMatch(cleaned)) {
      return true;
    }
    if (RegExp(
      r'^\d{1,2}[:.]\d{2}(?:\s*(?:wib|wita|wit))?$',
      caseSensitive: false,
    ).hasMatch(cleaned)) {
      return true;
    }
    if (RegExp(
      r'^(?:(?:senin|selasa|rabu|kamis|jumat|sabtu|minggu|sen|sel|rab|kam|jum|sab|min)\s+)?\d{1,2}\s+[a-z]{3,9}(?:\s+\d{2,4})?(?:\s+\d{1,2}[:.]\d{2}\s*(?:wib|wita|wit)?)?$',
      caseSensitive: false,
    ).hasMatch(cleaned)) {
      return true;
    }
    if (RegExp(
      r'^\d{1,2}[/-]\d{1,2}[/-]\d{2,4}(?:\s+\d{1,2}[:.]\d{2}\s*(?:wib|wita|wit)?)?$',
      caseSensitive: false,
    ).hasMatch(cleaned)) {
      return true;
    }
    return false;
  }

  static bool _hasTimeToken(String line) {
    return RegExp(
      r'\b([01]?\d|2[0-3])[:.]([0-5]\d)(?:\s*(?:wib|wita|wit))?\b',
      caseSensitive: false,
    ).hasMatch(line);
  }

  static DateTime? _tryParseDateHeader(String line, DateTime now) {
    if (!_isPureDateOrTimeLine(line)) return null;
    if (_hasTimeToken(line)) return null;
    return _tryParseInlineDateOrTime(
      line,
      DateTime(now.year, now.month, now.day, 12),
      now,
    );
  }

  static DateTime? _tryParseInlineDateOrTime(
    String line,
    DateTime fallbackDate,
    DateTime now,
  ) {
    final lower = line.toLowerCase();
    int year = fallbackDate.year;
    int month = fallbackDate.month;
    int day = fallbackDate.day;
    int hour = fallbackDate.hour;
    int minute = fallbackDate.minute;
    var matchedAny = false;

    if (lower.contains('hari ini') || lower.contains('today')) {
      year = now.year;
      month = now.month;
      day = now.day;
      matchedAny = true;
    } else if (lower.contains('kemarin') || lower.contains('yesterday')) {
      final yest = now.subtract(const Duration(days: 1));
      year = yest.year;
      month = yest.month;
      day = yest.day;
      matchedAny = true;
    }

    // Pola "17 Des 2026" atau "17 Desember"
    final namedDate = RegExp(
      r'\b(\d{1,2})\s+(jan(?:uari|uary)?|feb(?:ruari|ruary)?|mar(?:et|ch)?|apr(?:il)?|mei|may|jun(?:i|e)?|jul(?:i|y)?|agu(?:stus)?|agt|aug(?:ust)?|sep(?:t|tember)?|okt(?:ober)?|oct(?:ober)?|nov(?:ember)?|des(?:ember)?|dec(?:ember)?)(?:\s+(\d{2,4}))?\b',
      caseSensitive: false,
    ).firstMatch(line);
    if (namedDate != null) {
      final d = int.tryParse(namedDate.group(1)!) ?? day;
      final m = _monthMap[namedDate.group(2)!.toLowerCase()] ?? month;
      var y = now.year;
      if (namedDate.group(3) != null) {
        final parsedY = int.tryParse(namedDate.group(3)!) ?? now.year;
        y = parsedY < 100 ? 2000 + parsedY : parsedY;
      } else if (m > now.month + 1) {
        y = now.year - 1;
      }
      if (d >= 1 && d <= 31) {
        year = y;
        month = m;
        day = d;
        matchedAny = true;
      }
    } else {
      // Pola "17/12/2026" atau "2026-12-17"
      final dmy = RegExp(r'\b(\d{1,2})[/-](\d{1,2})[/-](\d{2,4})\b')
          .firstMatch(line);
      if (dmy != null) {
        final d = int.tryParse(dmy.group(1)!) ?? day;
        final m = int.tryParse(dmy.group(2)!) ?? month;
        var y = int.tryParse(dmy.group(3)!) ?? now.year;
        if (y < 100) y += 2000;
        if (d >= 1 && d <= 31 && m >= 1 && m <= 12) {
          year = y;
          month = m;
          day = d;
          matchedAny = true;
        }
      }
    }

    // Pola jam "14:25" atau "14.25 WIB"
    final timeMatch = RegExp(
      r'\b([01]?\d|2[0-3])[:.]([0-5]\d)(?:\s*(?:wib|wita|wit))?\b',
      caseSensitive: false,
    ).firstMatch(line);
    if (timeMatch != null) {
      hour = int.tryParse(timeMatch.group(1)!) ?? hour;
      minute = int.tryParse(timeMatch.group(2)!) ?? minute;
      matchedAny = true;
    }

    if (!matchedAny) return null;
    return DateTime(year, month, day, hour, minute);
  }

  static DateTime _parseIsoDateAndTime(
    String? dateStr,
    String? timeStr,
    DateTime now,
  ) {
    var y = now.year;
    var m = now.month;
    var d = now.day;
    var hh = 12;
    var mm = 0;

    if (dateStr != null &&
        dateStr.isNotEmpty &&
        dateStr.toLowerCase() != 'null') {
      final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(dateStr);
      if (iso != null) {
        y = int.tryParse(iso.group(1)!) ?? y;
        m = int.tryParse(iso.group(2)!) ?? m;
        d = int.tryParse(iso.group(3)!) ?? d;
      }
    }
    if (timeStr != null &&
        timeStr.isNotEmpty &&
        timeStr.toLowerCase() != 'null') {
      final tm = RegExp(r'(\d{1,2})[:.](\d{2})').firstMatch(timeStr);
      if (tm != null) {
        hh = (int.tryParse(tm.group(1)!) ?? 12).clamp(0, 23);
        mm = (int.tryParse(tm.group(2)!) ?? 0).clamp(0, 59);
      }
    }
    return DateTime(y, m, d, hh, mm);
  }

  static String _stripCodeFence(String text) {
    var t = text.trim();
    if (t.startsWith('```')) {
      t = t.replaceFirst(RegExp(r'^```[a-zA-Z]*\s*'), '');
      if (t.endsWith('```')) {
        t = t.substring(0, t.length - 3);
      }
    }
    return t.trim();
  }

  static int _toPositiveInt(dynamic v) {
    if (v is int) return v.abs();
    if (v is double) return v.round().abs();
    if (v is String) {
      final digits = v.replaceAll(RegExp(r'[^0-9]'), '');
      return int.tryParse(digits) ?? 0;
    }
    return 0;
  }
}
