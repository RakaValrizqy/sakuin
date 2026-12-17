import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/services/notification_service.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/features/transaction/transaction_providers.dart';
import 'package:share_plus/share_plus.dart';

final allDebtsProvider = StreamProvider<List<DebtWithSummary>>((ref) {
  return ref.watch(appDatabaseProvider).watchDebtsWithSummary();
});

final peopleProvider = StreamProvider<List<Person>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(
    db.people,
  )..orderBy([(p) => OrderingTerm.asc(p.name)])).watch();
});

final personDebtSummariesProvider = StreamProvider<List<PersonDebtSummary>>((
  ref,
) {
  return ref.watch(appDatabaseProvider).watchPersonDebtSummaries();
});

final debtPaymentsProvider = StreamProvider.family<List<DebtPayment>, int>((
  ref,
  debtId,
) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.debtPayments)
        ..where((dp) => dp.debtId.equals(debtId))
        ..orderBy([(dp) => OrderingTerm.desc(dp.paidAt)]))
      .watch();
});

final debtPaymentDetailsProvider =
    StreamProvider.family<List<DebtPaymentDetail>, int>((ref, debtId) {
      return ref
          .watch(appDatabaseProvider)
          .watchDebtPaymentsWithDetails(debtId);
    });

class DebtTotals {
  const DebtTotals({required this.iOweTotal, required this.theyOweTotal});

  final int iOweTotal;
  final int theyOweTotal;

  /// Positif = lebih banyak piutang (akan diterima); Negatif = lebih banyak hutang.
  int get net => theyOweTotal - iOweTotal;
}

final debtTotalsProvider = Provider<DebtTotals>((ref) {
  final debts = ref.watch(allDebtsProvider).valueOrNull ?? const [];
  var iOwe = 0;
  var theyOwe = 0;
  for (final d in debts) {
    if (d.debt.status != 'open') continue;
    if (d.debt.direction == 'i_owe') {
      iOwe += d.remaining;
    } else {
      theyOwe += d.remaining;
    }
  }
  return DebtTotals(iOweTotal: iOwe, theyOweTotal: theyOwe);
});

final debtActionsProvider = Provider<DebtActions>((ref) {
  return DebtActions(ref);
});

class DebtActions {
  DebtActions(this._ref);

  final Ref _ref;
  AppDatabase get _db => _ref.read(appDatabaseProvider);
  NotificationService get _notif => _ref.read(notificationServiceProvider);

  void _bumpRevision() {
    _ref.read(transactionRevisionProvider.notifier).state++;
  }

  Future<int> saveDebt({
    int? existingId,
    required String personName,
    String? personPhone,
    required String direction,
    required int principal,
    required String note,
    required DateTime createdAt,
    DateTime? dueDate,
    int? walletId,
    int? pocketId,
  }) async {
    final person = await _db.findOrCreatePerson(personName, phone: personPhone);
    final effectivePocketId = walletId == null ? null : pocketId;
    late int debtId;
    if (existingId != null) {
      await (_db.update(
        _db.debts,
      )..where((d) => d.id.equals(existingId))).write(
        DebtsCompanion(
          personId: Value(person.id),
          direction: Value(direction),
          principal: Value(principal),
          note: Value(note.trim()),
          createdAt: Value(createdAt.toUtc().millisecondsSinceEpoch),
          dueDate: Value(dueDate?.toUtc().millisecondsSinceEpoch),
          walletId: Value(walletId),
          pocketId: Value(effectivePocketId),
        ),
      );
      debtId = existingId;
      await _db.recalculateDebtStatus(debtId);
    } else {
      debtId = await _db
          .into(_db.debts)
          .insert(
            DebtsCompanion.insert(
              personId: person.id,
              direction: direction,
              principal: principal,
              note: Value(note.trim()),
              createdAt: createdAt.toUtc().millisecondsSinceEpoch,
              dueDate: Value(dueDate?.toUtc().millisecondsSinceEpoch),
              walletId: Value(walletId),
              pocketId: Value(effectivePocketId),
            ),
          );
    }

    _bumpRevision();

    await _notif.scheduleDebtReminder(
      debtId: debtId,
      personName: person.name,
      direction: direction,
      remaining: principal,
      dueDate: dueDate,
    );
    return debtId;
  }

  Future<int> addPayment({
    required DebtWithSummary debtSummary,
    required int amount,
    required DateTime paidAt,
    int? walletId,
    int? pocketId,
    bool recordAsExpense = false,
    int? categoryId,
    String? itemName,
    String note = '',
    String? attachmentPath,
  }) async {
    late int paymentId;
    final canRecordExpense =
        recordAsExpense &&
        debtSummary.debt.direction == 'i_owe' &&
        walletId != null;

    if (canRecordExpense) {
      final defaultItem = itemName != null && itemName.trim().isNotEmpty
          ? itemName.trim()
          : (debtSummary.debt.note.trim().isNotEmpty
                ? debtSummary.debt.note.trim()
                : 'Bayar Hutang ${debtSummary.person.name}');
      final effectiveCatId =
          categoryId ?? await _db.findCategoryIdByName('Lainnya', 'expense');
      paymentId = await _db.addDebtPaymentAsExpense(
        debtId: debtSummary.debt.id,
        amount: amount,
        paidAt: paidAt,
        walletId: walletId,
        pocketId: pocketId,
        categoryId: effectiveCatId,
        itemName: defaultItem,
        merchantName: debtSummary.person.name,
        note: note.trim().isNotEmpty
            ? note.trim()
            : 'Pelunasan hutang ke ${debtSummary.person.name}',
        attachmentPath: attachmentPath,
      );
    } else {
      paymentId = await _db.addDebtPayment(
        debtId: debtSummary.debt.id,
        amount: amount,
        paidAt: paidAt,
        walletId: walletId,
        pocketId: walletId == null ? null : pocketId,
        note: note,
        attachmentPath: attachmentPath,
      );
    }

    _bumpRevision();

    final newRemaining = (debtSummary.remaining - amount).clamp(
      0,
      debtSummary.debt.principal,
    );
    if (newRemaining <= 0) {
      await _notif.cancelDebtReminder(debtSummary.debt.id);
    } else if (debtSummary.debt.dueDate != null) {
      await _notif.scheduleDebtReminder(
        debtId: debtSummary.debt.id,
        personName: debtSummary.person.name,
        direction: debtSummary.debt.direction,
        remaining: newRemaining,
        dueDate: DateTime.fromMillisecondsSinceEpoch(debtSummary.debt.dueDate!)
            .toLocal(),
      );
    }
    return paymentId;
  }

  /// Ikhlaskan / Anggap Lunas hutang atau piutang.
  Future<({int paymentId, int? transactionId})> forgiveDebt({
    required DebtWithSummary debtSummary,
    int? amount,
    required DateTime occurredAt,
    required bool recordInReport,
    int? categoryId,
    int? fallbackWalletId,
    String note = '',
  }) async {
    final result = await _db.forgiveDebt(
      debtId: debtSummary.debt.id,
      amount: amount,
      occurredAt: occurredAt,
      recordInReport: recordInReport,
      categoryId: categoryId,
      fallbackWalletId: fallbackWalletId,
      note: note,
    );
    _bumpRevision();

    final forgivenAmt = amount ?? debtSummary.remaining;
    final newRemaining = (debtSummary.remaining - forgivenAmt).clamp(
      0,
      debtSummary.debt.principal,
    );
    if (newRemaining <= 0) {
      await _notif.cancelDebtReminder(debtSummary.debt.id);
    } else if (debtSummary.debt.dueDate != null) {
      await _notif.scheduleDebtReminder(
        debtId: debtSummary.debt.id,
        personName: debtSummary.person.name,
        direction: debtSummary.debt.direction,
        remaining: newRemaining,
        dueDate: DateTime.fromMillisecondsSinceEpoch(debtSummary.debt.dueDate!)
            .toLocal(),
      );
    }
    return result;
  }

  /// Lunasi beberapa catatan hutang/piutang sekaligus dengan 1 bukti transaksi yang sama.
  Future<({List<int> paymentIds, String? splitGroupId})> batchSettleDebts({
    required List<DebtWithSummary> selectedDebts,
    required List<BatchSettleDebtItemInput> items,
    required DateTime paidAt,
    required int? walletId,
    int? pocketId,
    bool recordAsExpense = true,
    int? defaultCategoryId,
    String note = '',
    String? attachmentPath,
  }) async {
    final effectiveCatId =
        defaultCategoryId ??
        await _db.findCategoryIdByName('Lainnya', 'expense');
    final result = await _db.batchSettleDebts(
      items: items,
      paidAt: paidAt,
      walletId: walletId,
      pocketId: pocketId,
      recordAsExpense: recordAsExpense,
      defaultCategoryId: effectiveCatId,
      note: note,
      attachmentPath: attachmentPath,
    );
    _bumpRevision();

    final byId = {for (final d in selectedDebts) d.debt.id: d};
    for (final input in items) {
      final d = byId[input.debtId];
      if (d == null) continue;
      final newRem = (d.remaining - input.amount).clamp(0, d.debt.principal);
      if (newRem <= 0) {
        await _notif.cancelDebtReminder(d.debt.id);
      } else if (d.debt.dueDate != null) {
        await _notif.scheduleDebtReminder(
          debtId: d.debt.id,
          personName: d.person.name,
          direction: d.debt.direction,
          remaining: newRem,
          dueDate: DateTime.fromMillisecondsSinceEpoch(d.debt.dueDate!)
              .toLocal(),
        );
      }
    }
    return result;
  }

  /// Potong silang (imbangkan) Hutang Saya (`i_owe`) dengan Piutang (`they_owe`)
  /// milik satu orang yang sama secara atomik.
  Future<DebtOffsetResult> offsetPersonDebts({
    required int personId,
    List<int>? iOweDebtIds,
    List<int>? theyOweDebtIds,
    int? amountOverride,
    required DateTime occurredAt,
    bool recordIOweAsExpense = true,
    int? categoryId,
    int? expensePocketId,
    int? fallbackWalletId,
    String note = '',
  }) async {
    final effectiveCatId = recordIOweAsExpense
        ? (categoryId ?? await _db.findCategoryIdByName('Lainnya', 'expense'))
        : null;
    final result = await _db.offsetPersonDebts(
      personId: personId,
      iOweDebtIds: iOweDebtIds,
      theyOweDebtIds: theyOweDebtIds,
      amountOverride: amountOverride,
      occurredAt: occurredAt,
      recordIOweAsExpense: recordIOweAsExpense,
      categoryId: effectiveCatId,
      expensePocketId: expensePocketId,
      fallbackWalletId: fallbackWalletId,
      note: note,
    );
    _bumpRevision();

    final personDebts = await _db.getDebtsWithSummary(personId: personId);
    for (final d in personDebts) {
      if (d.debt.status == 'settled' || d.remaining <= 0) {
        await _notif.cancelDebtReminder(d.debt.id);
      } else if (d.debt.dueDate != null) {
        await _notif.scheduleDebtReminder(
          debtId: d.debt.id,
          personName: d.person.name,
          direction: d.debt.direction,
          remaining: d.remaining,
          dueDate: DateTime.fromMillisecondsSinceEpoch(d.debt.dueDate!)
              .toLocal(),
        );
      }
    }
    return result;
  }

  /// Lepaskan tautan dompet langsung pada pembayaran lama agar breakdown ke transaksi
  /// biasa / pecah item tidak memotong saldo dompet dua kali.
  Future<int> clearDirectWalletLinksOnDebtPayments(int debtId) async {
    final count = await _db.clearDirectWalletLinksOnDebtPayments(debtId);
    if (count > 0) _bumpRevision();
    return count;
  }

  Future<void> deletePayment(int paymentId, int debtId) async {
    await _db.deleteDebtPayment(paymentId, debtId);
    _bumpRevision();
  }

  Future<void> deleteDebt(int debtId) async {
    await _db.deleteDebtWithLinkedTransactions(debtId);
    _bumpRevision();
    await _notif.cancelDebtReminder(debtId);
  }

  Future<void> shareBillingReminder(DebtWithSummary item) async {
    final amountStr = CurrencyFormatter.format(item.remaining);
    final duePart = item.debt.dueDate != null
        ? ' (jatuh tempo ${AppDateUtils.formatShortDate(DateTime.fromMillisecondsSinceEpoch(item.debt.dueDate!).toLocal())})'
        : '';
    final notePart = item.debt.note.isNotEmpty
        ? ' untuk "${item.debt.note}"'
        : '';

    final message = item.debt.direction == 'they_owe'
        ? 'Halo ${item.person.name}, izin mengingatkan ya 😊 Masih ada sisa catatan pinjaman sebesar $amountStr$notePart$duePart. Terima kasih banyak!'
        : 'Halo ${item.person.name}, catatan hutang saya ke kamu masih tersisa $amountStr$notePart$duePart. Akan segera saya selesaikan ya. Terima kasih!';

    await SharePlus.instance.share(
      ShareParams(text: message, subject: 'Pengingat Catatan Hutang-Piutang'),
    );
  }
}
