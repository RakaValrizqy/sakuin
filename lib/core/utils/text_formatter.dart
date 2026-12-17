/// Utility penyeragaman penulisan nama (Smart Title Case) untuk Sakuin:
/// - Mengubah kata biasa menjadi Kapital di Awal Setiap Kata (`bubur ayam` -> `Bubur Ayam`).
/// - Mempertahankan singkatan umum (QRIS, BNI, BCA, KFC, PLN, BPJS, dll.) dan
///   penulisan brand campuran (GoPay, ShopeePay, LinkAja, SeaBank, McD, iPhone, dll.).
/// - Tidak dipakai untuk kolom catatan (`note`) agar kalimat panjang tetap natural.
class TextFormatter {
  TextFormatter._();

  static const Set<String> _upperAcronyms = {
    'QRIS',
    'BNI',
    'BCA',
    'BRI',
    'BSI',
    'BTN',
    'CIMB',
    'OCBC',
    'DBS',
    'UOB',
    'OVO',
    'DANA',
    'KFC',
    'AW',
    'PLN',
    'PDAM',
    'BPJS',
    'ATM',
    'VA',
    'PPN',
    'PB1',
    'COD',
    'MRT',
    'LRT',
    'KRL',
    'KCIC',
    'SPBU',
    'BBM',
    'SIM',
    'STNK',
    'KTP',
    'BPKB',
    'HP',
    'TV',
    'AC',
    'PC',
    'LED',
    'USB',
    'SSD',
    'RAM',
    'VIP',
    'VVIP',
    'RS',
    'RSUD',
    'UGD',
    'IGD',
    'KB',
    'TK',
    'SD',
    'SMP',
    'SMA',
    'SMK',
    'S1',
    'S2',
    'S3',
    'UKT',
    'SPP',
    'WIFI',
    'XL',
    'IM3',
    'BYU',
    'POS',
    'JNE',
    'JNT',
    'TIKI',
    'WA',
    'IG',
    'YT',
    'PT',
    'CV',
    'UD',
    'TB',
    'PP',
    'ID',
    'NO',
  };

  static const Map<String, String> _brandOverrides = {
    'gopay': 'GoPay',
    'shopeepay': 'ShopeePay',
    'spay': 'SPay',
    'linkaja': 'LinkAja',
    'seabank': 'SeaBank',
    'mcd': 'McD',
    'mcdonalds': "McDonald's",
    'iphone': 'iPhone',
    'ipad': 'iPad',
    'macbook': 'MacBook',
    'youtube': 'YouTube',
    'whatsapp': 'WhatsApp',
    'tiktok': 'TikTok',
    'gofood': 'GoFood',
    'goride': 'GoRide',
    'gocar': 'GoCar',
    'grabfood': 'GrabFood',
    'grabbike': 'GrabBike',
    'grabcar': 'GrabCar',
    'indihome': 'IndiHome',
    'brimo': 'BRImo',
    'mybca': 'myBCA',
    'm-bca': 'm-BCA',
    'e-toll': 'e-Toll',
    'e-money': 'e-Money',
    'e-wallet': 'E-Wallet',
    'qris': 'QRIS',
    'rp': 'Rp',
  };

  /// Format string menjadi Smart Title Case (setiap kata diawali huruf kapital).
  static String toSmartTitleCase(String raw) {
    final cleaned = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (cleaned.isEmpty) return '';
    return cleaned.split(' ').map(_formatToken).join(' ');
  }

  /// Sama seperti [toSmartTitleCase], mengembalikan `null` jika kosong.
  static String? toSmartTitleCaseOrNull(String? raw) {
    if (raw == null) return null;
    final formatted = toSmartTitleCase(raw);
    return formatted.isEmpty ? null : formatted;
  }

  static String _formatToken(String token) {
    if (token.isEmpty) return token;

    // Pisahkan tanda baca pembuka/penutup seperti "(telur)" atau "ayam,"
    final match = RegExp(r'^([^A-Za-z0-9]*)(.*?)([^A-Za-z0-9]*)$')
        .firstMatch(token);
    if (match == null) return token;
    final prefix = match.group(1) ?? '';
    final core = match.group(2) ?? '';
    final suffix = match.group(3) ?? '';
    if (core.isEmpty) return token;

    final lowerCore = core.toLowerCase();
    // Cek override brand utuh (termasuk yang mengandung tanda hubung seperti e-Toll)
    final brandExact = _brandOverrides[lowerCore];
    if (brandExact != null) {
      return '$prefix$brandExact$suffix';
    }

    // Jika mengandung pemisah internal ("/" atau "-"), format tiap bagiannya
    if (core.contains('/') || core.contains('-')) {
      final formatted = core.replaceAllMapped(
        RegExp(r'[A-Za-z0-9]+'),
        (m) => _formatWord(m.group(0)!),
      );
      return '$prefix$formatted$suffix';
    }

    return '$prefix${_formatWord(core)}$suffix';
  }

  static String _formatWord(String word) {
    if (word.isEmpty) return word;
    final lower = word.toLowerCase();
    final upper = word.toUpperCase();

    // 1. Override brand populer
    final brand = _brandOverrides[lower];
    if (brand != null) return brand;

    // 2. Singkatan umum Indonesia / bank / institusi
    if (_upperAcronyms.contains(upper)) return upper;

    // 3. Token kuantitas/angka seperti "2x", "10rb", "500ml", "1kg"
    if (RegExp(r'^\d+[a-zA-Z]*$').hasMatch(word)) {
      return lower;
    }

    // 4. Pertahankan camelCase yang jelas disengaja pengguna (mis. "PayLater", "IndoMaret")
    //    tapi ubah ALL-CAPS biasa ("BUBUR") atau lowercase ("bubur") menjadi Title Case.
    final hasLower = word != upper;
    final hasInternalUpper =
        word.length > 1 && word.substring(1) != word.substring(1).toLowerCase();
    if (hasLower && hasInternalUpper) {
      return word[0].toUpperCase() + word.substring(1);
    }

    return lower[0].toUpperCase() + lower.substring(1);
  }
}
