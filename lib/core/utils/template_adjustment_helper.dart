import 'package:sakuin/core/db/app_database.dart';

/// Mode penyesuaian nominal sekali pakai saat menerapkan Paket Transaksi
/// yang total bayarnya berbeda (mis. potongan GoPay Coins/voucher atau tambahan ongkir).
/// Paket permanen di database TIDAK pernah diubah.
enum TemplateAdjustmentMode {
  /// Bagi selisih proporsional ke seluruh item (default saat bayar lebih murah / diskon).
  proportional,

  /// Potong atau tambah hanya pada 1 item terbesar (cocok untuk selisih receh).
  largestItem,

  /// Pertahankan harga seluruh item asli, tambah 1 baris "Ongkir / Biaya Layanan"
  /// sebesar selisihnya (default saat bayar lebih mahal).
  extraFeeLine,
}

class TemplateAdjustmentHelper {
  TemplateAdjustmentHelper._();

  static const String defaultExtraFeeLabel = 'Ongkir / Biaya Layanan';

  /// Pilih mode penyesuaian bawaan berdasarkan arah selisih:
  /// - `actualTotal > templateTotal` -> tambah baris "Ongkir / Biaya Layanan"
  /// - `actualTotal < templateTotal` -> bagi proporsional ke semua item
  static TemplateAdjustmentMode defaultModeFor({
    required int templateTotal,
    required int actualTotal,
  }) {
    if (actualTotal > templateTotal) {
      return TemplateAdjustmentMode.extraFeeLine;
    }
    return TemplateAdjustmentMode.proportional;
  }

  /// Cek apakah nominal [targetAmount] tergolong "cocok mirip" terhadap [templateTotal]
  /// (berbeda tapi masih dalam toleransi max(Rp 10.000, 15% dari total paket)).
  static bool isNearAmount({
    required int templateTotal,
    required int targetAmount,
  }) {
    if (templateTotal <= 0 || targetAmount <= 0) return false;
    if (templateTotal == targetAmount) return false;
    final diff = (targetAmount - templateTotal).abs();
    final pctTolerance = (templateTotal * 0.15).round();
    final tolerance = pctTolerance > 10000 ? pctTolerance : 10000;
    return diff <= tolerance;
  }

  /// Sesuaikan daftar item paket agar totalnya tepat sama dengan [actualTotal]
  /// tanpa mengubah item template asli di database.
  static List<TemplateItemInput> adjustTemplateItems(
    List<TransactionTemplateItem> items, {
    required int actualTotal,
    required TemplateAdjustmentMode mode,
    String extraLineLabel = defaultExtraFeeLabel,
  }) {
    if (items.isEmpty) return const [];
    final originalAmounts = [for (final it in items) it.amount];
    final originalTotal = originalAmounts.fold<int>(0, (s, v) => s + v);

    if (actualTotal <= 0 ||
        originalTotal <= 0 ||
        actualTotal == originalTotal) {
      return [
        for (final it in items)
          TemplateItemInput(
            itemName: it.itemName,
            quantity: it.quantity,
            unitPrice: it.unitPrice,
            amount: it.amount,
            categoryId: it.categoryId,
            pocketId: it.pocketId,
            note: it.note,
          ),
      ];
    }

    final delta = actualTotal - originalTotal;

    // 1. Mode tambah baris Ongkir / Biaya Layanan (khusus saat bayar lebih mahal)
    if (mode == TemplateAdjustmentMode.extraFeeLine && delta > 0) {
      final first = items.first;
      return [
        for (final it in items)
          TemplateItemInput(
            itemName: it.itemName,
            quantity: it.quantity,
            unitPrice: it.unitPrice,
            amount: it.amount,
            categoryId: it.categoryId,
            pocketId: it.pocketId,
            note: it.note,
          ),
        TemplateItemInput(
          itemName: extraLineLabel.trim().isEmpty
              ? defaultExtraFeeLabel
              : extraLineLabel.trim(),
          quantity: 1,
          unitPrice: delta,
          amount: delta,
          categoryId: first.categoryId,
          pocketId: first.pocketId,
          note: 'Penyesuaian otomatis dari paket',
        ),
      ];
    }

    // 2. Hitung nominal baru per item (proporsional atau 1 item terbesar)
    final adjustedAmounts = adjustAmounts(
      originalAmounts,
      actualTotal: actualTotal,
      proportional: mode != TemplateAdjustmentMode.largestItem,
    );

    final out = <TemplateItemInput>[];
    for (var i = 0; i < items.length; i++) {
      final it = items[i];
      final nextAmt = adjustedAmounts[i];
      if (nextAmt <= 0) continue;
      final qty = it.quantity < 1 ? 1 : it.quantity;
      final nextUnit = qty > 1 ? (nextAmt ~/ qty).clamp(1, nextAmt) : nextAmt;
      out.add(
        TemplateItemInput(
          itemName: it.itemName,
          quantity: qty,
          unitPrice: nextUnit,
          amount: nextAmt,
          categoryId: it.categoryId,
          pocketId: it.pocketId,
          note: it.note,
        ),
      );
    }
    return out;
  }

  /// Hitung daftar nominal baru yang jumlahnya dijamin tepat sama dengan [actualTotal].
  static List<int> adjustAmounts(
    List<int> amounts, {
    required int actualTotal,
    required bool proportional,
  }) {
    if (amounts.isEmpty) return const [];
    final originalTotal = amounts.fold<int>(0, (s, v) => s + v);
    if (actualTotal <= 0 ||
        originalTotal <= 0 ||
        actualTotal == originalTotal) {
      return List<int>.from(amounts);
    }

    // Temukan indeks item terbesar untuk menampung selisih / sisa pembulatan
    var largestIdx = 0;
    for (var i = 1; i < amounts.length; i++) {
      if (amounts[i] > amounts[largestIdx]) largestIdx = i;
    }

    final delta = actualTotal - originalTotal;

    // Mode 1 item terbesar (fallback ke proporsional jika hasilnya <= 0)
    if (!proportional && amounts[largestIdx] + delta >= 1) {
      final result = List<int>.from(amounts);
      result[largestIdx] = amounts[largestIdx] + delta;
      return result;
    }

    // Mode proporsional
    final result = List<int>.filled(amounts.length, 0);
    var runningSum = 0;
    for (var i = 0; i < amounts.length; i++) {
      final exact = (amounts[i] * actualTotal) / originalTotal;
      var rounded = exact.round();
      if (rounded < 1 && actualTotal >= amounts.length) {
        rounded = 1;
      }
      result[i] = rounded;
      runningSum += rounded;
    }

    var remainder = actualTotal - runningSum;
    if (remainder != 0) {
      // Coba taruh sisa pembulatan ke item terbesar terlebih dahulu
      if (result[largestIdx] + remainder >= 1) {
        result[largestIdx] += remainder;
        remainder = 0;
      } else {
        // Distribusikan sisa dari item terbesar ke terkecil tanpa membuat <= 0
        final order = List<int>.generate(amounts.length, (i) => i)
          ..sort((a, b) => result[b].compareTo(result[a]));
        final step = remainder > 0 ? 1 : -1;
        while (remainder != 0) {
          var moved = false;
          for (final idx in order) {
            if (remainder == 0) break;
            if (result[idx] + step >= 1) {
              result[idx] += step;
              remainder -= step;
              moved = true;
            }
          }
          if (!moved) {
            result[largestIdx] += remainder;
            remainder = 0;
          }
        }
      }
    }

    return result;
  }
}
