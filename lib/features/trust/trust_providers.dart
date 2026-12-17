import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/features/transaction/transaction_providers.dart';
import 'package:share_plus/share_plus.dart';

final allTrustFundsProvider = StreamProvider<List<TrustFundWithSummary>>((ref) {
  return ref.watch(appDatabaseProvider).watchTrustFundsWithSummary();
});

final openTrustFundsProvider = Provider<List<TrustFundWithSummary>>((ref) {
  final all = ref.watch(allTrustFundsProvider).valueOrNull ?? const [];
  return all.where((f) => f.fund.status == 'open').toList();
});

final totalTrustBalanceProvider = Provider<int>((ref) {
  final all = ref.watch(allTrustFundsProvider).valueOrNull ?? const [];
  var sum = 0;
  for (final item in all) {
    sum += item.balance;
  }
  return sum;
});

final trustEntriesProvider = StreamProvider.family<List<TrustEntryDetail>, int>(
  (ref, fundId) {
    return ref.watch(appDatabaseProvider).watchTrustEntriesForFund(fundId);
  },
);

final trustActionsProvider = Provider<TrustActions>((ref) {
  return TrustActions(ref.watch(appDatabaseProvider), ref);
});

class TrustActions {
  TrustActions(this._db, this._ref);

  final AppDatabase _db;
  final Ref _ref;

  void _bumpRevision() {
    _ref.read(transactionRevisionProvider.notifier).state++;
  }

  Future<int> saveFund({
    int? id,
    required String title,
    required String ownerName,
    String note = '',
    String icon = 'travel',
    required int color,
    int? initialDepositAmount,
    int? initialWalletId,
    DateTime? occurredAt,
  }) async {
    final fundId = await _db.saveTrustFund(
      id: id,
      title: title,
      ownerName: ownerName,
      note: note,
      icon: icon,
      color: color,
      initialDepositAmount: initialDepositAmount,
      initialWalletId: initialWalletId,
      occurredAt: occurredAt,
    );
    _bumpRevision();
    return fundId;
  }

  Future<int> addEntry({
    required int trustFundId,
    required String entryType,
    required int amount,
    required int walletId,
    required String title,
    String? merchantName,
    String note = '',
    String? externalRef,
    int quantity = 1,
    int? unitPrice,
    String? attachmentPath,
    required DateTime occurredAt,
    bool autoCloseIfZero = false,
  }) async {
    final entryId = await _db.addTrustEntry(
      trustFundId: trustFundId,
      entryType: entryType,
      amount: amount,
      walletId: walletId,
      title: title,
      merchantName: merchantName,
      note: note,
      externalRef: externalRef,
      quantity: quantity,
      unitPrice: unitPrice,
      attachmentPath: attachmentPath,
      occurredAt: occurredAt,
      autoCloseIfZero: autoCloseIfZero,
    );
    _bumpRevision();
    return entryId;
  }

  Future<({int entryId, int transactionId})> claimRemainderAsIncome({
    required int trustFundId,
    required int amount,
    required int walletId,
    int? categoryId,
    String? itemName,
    String note = '',
    required DateTime occurredAt,
    bool autoCloseIfZero = true,
  }) async {
    final res = await _db.claimTrustRemainderAsIncome(
      trustFundId: trustFundId,
      amount: amount,
      walletId: walletId,
      categoryId: categoryId,
      itemName: itemName,
      note: note,
      occurredAt: occurredAt,
      autoCloseIfZero: autoCloseIfZero,
    );
    _bumpRevision();
    return res;
  }

  Future<({int entryId, int debtId})> convertOverdrawToDebt({
    required int trustFundId,
    int? amountOverride,
    String note = '',
    DateTime? occurredAt,
    bool autoCloseIfZero = true,
  }) async {
    final res = await _db.convertTrustOverdrawToDebt(
      trustFundId: trustFundId,
      amountOverride: amountOverride,
      note: note,
      occurredAt: occurredAt,
      autoCloseIfZero: autoCloseIfZero,
    );
    _bumpRevision();
    return res;
  }

  Future<void> setStatus(int fundId, String status) async {
    await _db.setTrustFundStatus(fundId, status);
    _bumpRevision();
  }

  Future<void> deleteEntry(int entryId) async {
    await _db.deleteTrustEntry(entryId);
    _bumpRevision();
  }

  Future<void> deleteFund(int fundId) async {
    await _db.deleteTrustFund(fundId);
    _bumpRevision();
  }

  static String formatWhatsAppReport(
    TrustFundWithSummary summary,
    List<TrustEntryDetail> entries,
  ) {
    final fund = summary.fund;
    final buf = StringBuffer();
    buf.writeln('*Rekap Dana Titipan: ${fund.title}*');
    buf.writeln('Pemilik dana: ${fund.ownerName}');
    if (fund.note.isNotEmpty) {
      buf.writeln('Catatan: ${fund.note}');
    }
    buf.writeln('');
    buf.writeln(
      '• Total Dana Masuk : ${CurrencyFormatter.format(summary.depositTotal)}',
    );
    buf.writeln(
      '• Total Pemakaian  : ${CurrencyFormatter.format(summary.spendTotal)}',
    );
    if (summary.refundTotal > 0) {
      buf.writeln(
        '• Dikembalikan     : ${CurrencyFormatter.format(summary.refundTotal)}',
      );
    }
    if (summary.claimTotal > 0) {
      buf.writeln(
        '• Sisa Diberikan   : ${CurrencyFormatter.format(summary.claimTotal)}',
      );
    }
    if (summary.convertDebtTotal > 0) {
      buf.writeln(
        '• Dialihkan Piutang: ${CurrencyFormatter.format(summary.convertDebtTotal)}',
      );
    }
    if (summary.balance > 0) {
      buf.writeln(
        '*Sisa Dana Titipan : ${CurrencyFormatter.format(summary.balance)}*',
      );
    } else if (summary.balance < 0) {
      buf.writeln(
        '*Nombok / Kurang   : ${CurrencyFormatter.format(summary.balance.abs())}*',
      );
    } else {
      buf.writeln('*Sisa Dana Titipan : Rp 0 (Lunas/Selesai)*');
    }

    if (entries.isNotEmpty) {
      buf.writeln('');
      buf.writeln('*Rincian Transaksi:*');
      final chronological = entries.reversed.toList();
      for (var i = 0; i < chronological.length; i++) {
        final item = chronological[i];
        final e = item.entry;
        final dt = DateTime.fromMillisecondsSinceEpoch(e.occurredAt).toLocal();
        final dateStr = AppDateUtils.formatDayDate(dt);
        final sign = (e.entryType == 'deposit' || e.entryType == 'convert_debt')
            ? '+'
            : '-';
        final walletPart = item.walletName != null
            ? ' [${item.walletName}]'
            : '';
        final merchantPart =
            (e.merchantName != null &&
                e.merchantName!.trim().isNotEmpty &&
                e.merchantName!.trim().toLowerCase() !=
                    e.title.trim().toLowerCase())
            ? ' (${e.merchantName!.trim()})'
            : '';
        final qtyPart = e.quantity > 1
            ? ' [${e.quantity}x @${CurrencyFormatter.format(e.unitPrice ?? (e.amount ~/ e.quantity))}]'
            : '';
        buf.writeln(
          '${i + 1}. $dateStr — ${e.title}$qtyPart$merchantPart$walletPart: $sign${CurrencyFormatter.format(e.amount)}',
        );
      }
    }

    buf.writeln('');
    buf.write('_Dicatat rapi lewat aplikasi Sakuin_');
    return buf.toString();
  }

  Future<void> shareReport(
    TrustFundWithSummary summary,
    List<TrustEntryDetail> entries,
  ) async {
    final text = formatWhatsAppReport(summary, entries);
    await SharePlus.instance.share(
      ShareParams(
        text: text,
        subject: 'Rekap Dana Titipan: ${summary.fund.title}',
      ),
    );
  }
}
