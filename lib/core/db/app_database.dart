import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sakuin/core/constants/default_categories.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/text_formatter.dart';

part 'app_database.g.dart';

// ---------------------------------------------------------------------------
// Tables
// ---------------------------------------------------------------------------

class Wallets extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  TextColumn get type => text()(); // cash | bank | ewallet | other
  TextColumn get icon => text()();
  IntColumn get color => integer()();
  IntColumn get initialBalance => integer().withDefault(const Constant(0))();
  BoolColumn get includeInTotal =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

class Categories extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  TextColumn get type => text()(); // income | expense
  TextColumn get icon => text()();
  IntColumn get color => integer()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
}

@TableIndex(name: 'idx_wallet_pockets_wallet_id', columns: {#walletId})
class WalletPockets extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Di v6+ bernilai null karena Pos Budget bersifat Global (lintas semua dompet, gaya YNAB).
  IntColumn get walletId => integer().nullable().references(Wallets, #id)();
  TextColumn get name => text()();
  TextColumn get icon => text()();
  IntColumn get color => integer()();
  IntColumn get targetAmount => integer().nullable()();

  /// Target tanggal pencapaian tabungan (local yyyymmdd, opsional) untuk Kalkulator Target.
  IntColumn get targetDate => integer().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
}

@TableIndex(name: 'idx_pocket_alloc_wallet_id', columns: {#walletId})
@TableIndex(name: 'idx_pocket_alloc_from', columns: {#fromPocketId})
@TableIndex(name: 'idx_pocket_alloc_to', columns: {#toPocketId})
class PocketAllocations extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Di v6+ bernilai null karena Alokasi Pos Budget bersifat Global.
  IntColumn get walletId => integer().nullable().references(Wallets, #id)();
  @ReferenceName('outgoingAllocations')
  IntColumn get fromPocketId =>
      integer().nullable().references(WalletPockets, #id)();
  @ReferenceName('incomingAllocations')
  IntColumn get toPocketId =>
      integer().nullable().references(WalletPockets, #id)();
  IntColumn get amount => integer()();
  TextColumn get note => text().withDefault(const Constant(''))();
  IntColumn get createdAt => integer()();
}

@TableIndex(name: 'idx_tx_day_key', columns: {#dayKey})
@TableIndex(name: 'idx_tx_wallet_id', columns: {#walletId})
@TableIndex(name: 'idx_tx_to_wallet_id', columns: {#toWalletId})
@TableIndex(name: 'idx_tx_pocket_id', columns: {#pocketId})
@TableIndex(name: 'idx_tx_to_pocket_id', columns: {#toPocketId})
@TableIndex(name: 'idx_tx_category_id', columns: {#categoryId})
@TableIndex(name: 'idx_tx_type_day_key', columns: {#type, #dayKey})
@TableIndex(name: 'idx_tx_occurred_at', columns: {#occurredAt})
@TableIndex(name: 'idx_tx_split_group_id', columns: {#splitGroupId})
class Transactions extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get type => text()(); // income | expense | transfer
  IntColumn get amount => integer()();
  IntColumn get categoryId =>
      integer().nullable().references(Categories, #id)();
  @ReferenceName('outgoingTransactions')
  IntColumn get walletId => integer().references(Wallets, #id)();
  @ReferenceName('incomingTransactions')
  IntColumn get toWalletId => integer().nullable().references(Wallets, #id)();
  @ReferenceName('pocketTransactions')
  IntColumn get pocketId =>
      integer().nullable().references(WalletPockets, #id)();
  @ReferenceName('incomingPocketTransactions')
  IntColumn get toPocketId =>
      integer().nullable().references(WalletPockets, #id)();
  IntColumn get fee => integer().withDefault(const Constant(0))();
  TextColumn get note => text().withDefault(const Constant(''))();
  TextColumn get itemName => text().nullable()();
  TextColumn get merchantName => text().nullable()();
  TextColumn get splitGroupId => text().nullable()();
  TextColumn get externalRef => text().nullable()();

  /// Jumlah kuantitas item (bilangan bulat >= 1) & harga per satuan (opsional).
  IntColumn get quantity => integer().withDefault(const Constant(1))();
  IntColumn get unitPrice => integer().nullable()();

  /// Path lokal foto lampiran struk / bukti transfer (opsional).
  TextColumn get attachmentPath => text().nullable()();
  IntColumn get occurredAt => integer()(); // UTC epoch millis
  IntColumn get dayKey => integer()(); // Local yyyymmdd
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
}

@TableIndex(name: 'idx_qris_drafts_status', columns: {#status})
class ImportedQrisDrafts extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get emailUid => text().unique()();
  TextColumn get sender => text()();
  TextColumn get subject => text()();
  TextColumn get bankName => text()();
  TextColumn get merchantName => text()();
  IntColumn get amount => integer()();
  IntColumn get occurredAt => integer()(); // UTC epoch millis
  IntColumn get suggestedWalletId =>
      integer().nullable().references(Wallets, #id)();
  TextColumn get rawSnippet => text().withDefault(const Constant(''))();
  TextColumn get txType =>
      text().withDefault(const Constant('expense'))(); // expense | income
  TextColumn get status => text().withDefault(
    const Constant('pending'),
  )(); // pending | confirmed | dismissed
  IntColumn get createdAt => integer()();
}

@TableIndex(
  name: 'idx_item_memory_rank',
  columns: {#isPinned, #useCount, #lastUsedAt},
)
class ItemMemory extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get nameNormalized => text().unique()();
  TextColumn get displayName => text()();
  TextColumn get type => text()(); // income | expense
  IntColumn get lastAmount => integer()();
  IntColumn get lastUnitPrice => integer().nullable()();
  TextColumn get lastMerchantName => text().nullable()();
  IntColumn get lastCategoryId =>
      integer().nullable().references(Categories, #id)();
  IntColumn get lastWalletId => integer().nullable().references(Wallets, #id)();
  IntColumn get lastPocketId =>
      integer().nullable().references(WalletPockets, #id)();
  TextColumn get lastNote => text().withDefault(const Constant(''))();
  IntColumn get useCount => integer().withDefault(const Constant(1))();
  IntColumn get lastUsedAt => integer()();
  BoolColumn get isPinned => boolean().withDefault(const Constant(false))();
}

@TableIndex(name: 'idx_merchant_memory_rank', columns: {#useCount, #lastUsedAt})
class MerchantMemory extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get merchantNormalized => text().unique()();
  TextColumn get displayMerchant => text()();
  TextColumn get type => text().withDefault(const Constant('expense'))();
  TextColumn get lastItemName => text().nullable()();
  IntColumn get lastAmount => integer()();
  IntColumn get lastCategoryId =>
      integer().nullable().references(Categories, #id)();
  IntColumn get lastWalletId => integer().nullable().references(Wallets, #id)();
  IntColumn get lastPocketId =>
      integer().nullable().references(WalletPockets, #id)();
  TextColumn get lastNote => text().withDefault(const Constant(''))();
  IntColumn get useCount => integer().withDefault(const Constant(1))();
  IntColumn get lastUsedAt => integer()();
}

class RecurringRules extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get title => text()();
  TextColumn get type => text()(); // income | expense
  IntColumn get amount => integer()();
  IntColumn get categoryId =>
      integer().nullable().references(Categories, #id)();
  IntColumn get walletId => integer().references(Wallets, #id)();
  TextColumn get note => text().withDefault(const Constant(''))();
  TextColumn get frequency => text()(); // daily | weekly | monthly
  IntColumn get dayOfWeek => integer().nullable()(); // 1 (Mon) .. 7 (Sun)
  IntColumn get dayOfMonth => integer().nullable()(); // 1 .. 28
  IntColumn get nextDue => integer()(); // yyyymmdd
  BoolColumn get autoCreate => boolean().withDefault(const Constant(true))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
}

@DataClassName('Person')
class People extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  TextColumn get phone => text().nullable()();
  TextColumn get note => text().withDefault(const Constant(''))();
}

@TableIndex(name: 'idx_debts_person_id', columns: {#personId})
@TableIndex(name: 'idx_debts_status', columns: {#status})
@TableIndex(name: 'idx_debts_wallet_id', columns: {#walletId})
@TableIndex(name: 'idx_debts_pocket_id', columns: {#pocketId})
class Debts extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get personId => integer().references(People, #id)();
  TextColumn get direction => text()(); // i_owe | they_owe
  IntColumn get principal => integer()();
  TextColumn get note => text().withDefault(const Constant(''))();
  IntColumn get createdAt => integer()();
  IntColumn get dueDate => integer().nullable()(); // UTC epoch millis
  IntColumn get walletId => integer().nullable().references(Wallets, #id)();
  IntColumn get pocketId =>
      integer().nullable().references(WalletPockets, #id)();
  TextColumn get status =>
      text().withDefault(const Constant('open'))(); // open | settled
}

@TableIndex(name: 'idx_debt_payments_debt_id', columns: {#debtId})
@TableIndex(name: 'idx_debt_payments_wallet_id', columns: {#walletId})
@TableIndex(name: 'idx_debt_payments_pocket_id', columns: {#pocketId})
class DebtPayments extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get debtId =>
      integer().references(Debts, #id, onDelete: KeyAction.cascade)();
  IntColumn get amount => integer()();
  IntColumn get paidAt => integer()();
  IntColumn get walletId => integer().nullable().references(Wallets, #id)();
  IntColumn get pocketId =>
      integer().nullable().references(WalletPockets, #id)();
  TextColumn get note => text().withDefault(const Constant(''))();
  TextColumn get attachmentPath => text().nullable()();
}

class Budgets extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get categoryId =>
      integer().nullable().references(Categories, #id)(); // null = total
  IntColumn get amount => integer()();
  TextColumn get periodType => text().withDefault(const Constant('monthly'))();
}

class TrustFunds extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get title => text()();
  TextColumn get ownerName => text()();
  TextColumn get note => text().withDefault(const Constant(''))();
  TextColumn get icon => text().withDefault(const Constant('travel'))();
  IntColumn get color => integer()();
  TextColumn get status =>
      text().withDefault(const Constant('open'))(); // open | closed
  IntColumn get createdAt => integer()();
  IntColumn get closedAt => integer().nullable()();
}

@TableIndex(name: 'idx_trust_entries_fund_id', columns: {#trustFundId})
@TableIndex(name: 'idx_trust_entries_wallet_id', columns: {#walletId})
@TableIndex(name: 'idx_trust_entries_occurred_at', columns: {#occurredAt})
class TrustEntries extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get trustFundId =>
      integer().references(TrustFunds, #id, onDelete: KeyAction.cascade)();

  /// 'deposit' | 'spend' | 'refund' | 'claim' | 'convert_debt'
  TextColumn get entryType => text()();
  IntColumn get amount => integer()();
  IntColumn get walletId => integer().nullable().references(Wallets, #id)();
  TextColumn get title => text()();
  TextColumn get merchantName => text().nullable()();
  TextColumn get note => text().withDefault(const Constant(''))();
  TextColumn get externalRef => text().nullable()();
  IntColumn get quantity => integer().withDefault(const Constant(1))();
  IntColumn get unitPrice => integer().nullable()();
  TextColumn get attachmentPath => text().nullable()();
  IntColumn get occurredAt => integer()();
  IntColumn get dayKey => integer()();
  IntColumn get createdAt => integer()();
}

/// Template / Paket transaksi multi-item yang sering berulang (mis. Sarapan rutin).
class TransactionTemplates extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  TextColumn get type =>
      text().withDefault(const Constant('expense'))(); // expense | income
  TextColumn get merchantName => text().nullable()();
  IntColumn get defaultWalletId =>
      integer().nullable().references(Wallets, #id)();
  TextColumn get note => text().withDefault(const Constant(''))();
  IntColumn get useCount => integer().withDefault(const Constant(0))();
  IntColumn get lastUsedAt => integer().nullable()();
  IntColumn get createdAt => integer()();
}

@TableIndex(name: 'idx_template_items_tpl_id', columns: {#templateId})
class TransactionTemplateItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get templateId => integer().references(
    TransactionTemplates,
    #id,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get itemName => text()();
  IntColumn get quantity => integer().withDefault(const Constant(1))();
  IntColumn get unitPrice => integer()();
  IntColumn get amount => integer()();
  IntColumn get categoryId =>
      integer().nullable().references(Categories, #id)();
  IntColumn get pocketId =>
      integer().nullable().references(WalletPockets, #id)();
  TextColumn get note => text().withDefault(const Constant(''))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

// ---------------------------------------------------------------------------
// DTOs for SQL Aggregate Queries
// ---------------------------------------------------------------------------

class WalletWithBalance {
  const WalletWithBalance({required this.wallet, required this.balance});

  final Wallet wallet;
  final int balance;
}

class PocketWithBalance {
  const PocketWithBalance({required this.pocket, required this.balance});

  final WalletPocket pocket;
  final int balance;

  double? get targetProgress {
    final target = pocket.targetAmount;
    if (target == null || target <= 0) return null;
    return (balance / target).clamp(0.0, 1.0);
  }
}

class TransactionDetail {
  const TransactionDetail({
    required this.transaction,
    required this.wallet,
    this.toWallet,
    this.category,
    this.pocketName,
    this.toPocketName,
  });

  final Transaction transaction;
  final Wallet wallet;
  final Wallet? toWallet;
  final Category? category;
  final String? pocketName;
  final String? toPocketName;
}

class PeriodSummary {
  const PeriodSummary({required this.income, required this.expense});

  final int income;
  final int expense;

  int get net => income - expense;
}

class CategoryAggregate {
  const CategoryAggregate({
    required this.categoryId,
    required this.categoryName,
    required this.icon,
    required this.color,
    required this.total,
    required this.count,
  });

  final int? categoryId;
  final String categoryName;
  final String icon;
  final int color;
  final int total;
  final int count;
}

class DailyTrendPoint {
  const DailyTrendPoint({
    required this.dayKey,
    required this.income,
    required this.expense,
  });

  final int dayKey;
  final int income;
  final int expense;
}

class DebtWithSummary {
  const DebtWithSummary({
    required this.debt,
    required this.person,
    required this.paidTotal,
    this.walletName,
    this.pocketName,
  });

  final Debt debt;
  final Person person;
  final int paidTotal;
  final String? walletName;
  final String? pocketName;

  int get remaining => (debt.principal - paidTotal).clamp(0, debt.principal);
  double get progress =>
      debt.principal <= 0 ? 1.0 : (paidTotal / debt.principal).clamp(0.0, 1.0);
  bool get isOverdue =>
      debt.status == 'open' &&
      debt.dueDate != null &&
      DateTime.fromMillisecondsSinceEpoch(debt.dueDate!)
          .isBefore(DateTime.now());
}

class PersonDebtSummary {
  const PersonDebtSummary({
    required this.person,
    required this.iOweRemaining,
    required this.theyOweRemaining,
    required this.openCount,
  });

  final Person person;
  final int iOweRemaining;
  final int theyOweRemaining;
  final int openCount;

  /// Positif = mereka berutang ke saya; Negatif = saya berutang ke mereka.
  int get netTheyOwe => theyOweRemaining - iOweRemaining;
}

class DebtPaymentDetail {
  const DebtPaymentDetail({
    required this.payment,
    this.walletName,
    this.pocketName,
    this.linkedTxCount = 0,
    this.forgivenTxCount = 0,
    this.offsetTxCount = 0,
  });

  final DebtPayment payment;
  final String? walletName;
  final String? pocketName;
  final int linkedTxCount;
  final int forgivenTxCount;
  final int offsetTxCount;

  bool get recordedAsTransaction => linkedTxCount > 0;
  bool get isForgiven =>
      forgivenTxCount > 0 ||
      payment.note.trim().toLowerCase().startsWith('diikhlaskan');
  bool get isOffset =>
      offsetTxCount > 0 ||
      payment.note.trim().toLowerCase().startsWith('potong silang');
  bool get affectsWallet =>
      !isForgiven &&
      !isOffset &&
      (payment.walletId != null || linkedTxCount > 0);
}

class UnallocatedAuditEvent {
  const UnallocatedAuditEvent({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.delta,
    required this.timestamp,
    this.runningBalanceAfter = 0,
    this.transactionDetail,
    this.isIncomingTransferToUnallocated = false,
  });

  /// 'initial' | 'tx_expense' | 'tx_income' | 'tx_transfer_out' | 'tx_transfer_in' | 'allocation' | 'debt' | 'debt_payment'
  final String kind;
  final String title;
  final String subtitle;
  final int delta;
  final int timestamp;
  final int runningBalanceAfter;
  final TransactionDetail? transactionDetail;
  final bool isIncomingTransferToUnallocated;

  UnallocatedAuditEvent copyWith({int? runningBalanceAfter}) {
    return UnallocatedAuditEvent(
      kind: kind,
      title: title,
      subtitle: subtitle,
      delta: delta,
      timestamp: timestamp,
      runningBalanceAfter: runningBalanceAfter ?? this.runningBalanceAfter,
      transactionDetail: transactionDetail,
      isIncomingTransferToUnallocated: isIncomingTransferToUnallocated,
    );
  }
}

/// Satu baris mutasi lengkap (buku besar) milik suatu dompet beserta saldo berjalan
/// untuk memudahkan pengecekan transaksi mana yang membuat saldo tidak balance.
class WalletLedgerEntry {
  const WalletLedgerEntry({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.delta,
    required this.timestamp,
    this.runningBalanceAfter = 0,
    this.pocketName,
    this.transactionDetail,
    this.debtId,
    this.trustFundId,
  });

  /// 'initial' | 'expense' | 'income' | 'transfer_out' | 'transfer_in' | 'debt' | 'debt_payment' | 'trust'
  final String kind;
  final String title;
  final String subtitle;
  final int delta;
  final int timestamp;
  final int runningBalanceAfter;
  final String? pocketName;
  final TransactionDetail? transactionDetail;
  final int? debtId;
  final int? trustFundId;

  WalletLedgerEntry copyWith({int? runningBalanceAfter}) {
    return WalletLedgerEntry(
      kind: kind,
      title: title,
      subtitle: subtitle,
      delta: delta,
      timestamp: timestamp,
      runningBalanceAfter: runningBalanceAfter ?? this.runningBalanceAfter,
      pocketName: pocketName,
      transactionDetail: transactionDetail,
      debtId: debtId,
      trustFundId: trustFundId,
    );
  }
}

class TrustFundWithSummary {
  const TrustFundWithSummary({
    required this.fund,
    required this.depositTotal,
    required this.spendTotal,
    required this.refundTotal,
    required this.claimTotal,
    required this.convertDebtTotal,
    required this.entryCount,
  });

  final TrustFund fund;
  final int depositTotal;
  final int spendTotal;
  final int refundTotal;
  final int claimTotal;
  final int convertDebtTotal;
  final int entryCount;

  /// Sisa dana titipan yang masih ada di rekening pengguna:
  /// > 0 berarti masih ada uang titipan, 0 berarti habis/lunas, < 0 berarti nombok (pakai uang pribadi).
  int get balance =>
      depositTotal + convertDebtTotal - spendTotal - refundTotal - claimTotal;
}

class TrustEntryDetail {
  const TrustEntryDetail({
    required this.entry,
    this.walletName,
    this.walletColor,
    this.walletIcon,
  });

  final TrustEntry entry;
  final String? walletName;
  final int? walletColor;
  final String? walletIcon;

  int get fundDelta {
    switch (entry.entryType) {
      case 'deposit':
      case 'convert_debt':
        return entry.amount;
      case 'spend':
      case 'refund':
      case 'claim':
        return -entry.amount;
      default:
        return 0;
    }
  }
}

class PocketInflowSummary {
  const PocketInflowSummary({
    required this.pocketId,
    required this.pocketName,
    required this.icon,
    required this.color,
    required this.allocationIn,
    required this.directIncome,
    required this.allocationOut,
    required this.entryCount,
    required this.currentBalance,
    this.periodExpense = 0,
    this.expenseCount = 0,
    this.openingBalance = 0,
  });

  final int pocketId;
  final String pocketName;
  final String icon;
  final int color;
  final int allocationIn;
  final int directIncome;
  final int allocationOut;
  final int entryCount;
  final int currentBalance;
  final int periodExpense;
  final int expenseCount;
  final int openingBalance;

  int get totalInflow => allocationIn + directIncome;
  int get netInflow => allocationIn + directIncome - allocationOut;
  int get periodNetChange => netInflow - periodExpense;
  int get totalActivityCount => entryCount + expenseCount;
}

class PocketInflowEvent {
  const PocketInflowEvent({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.timestamp,
    this.targetOrSourceName,
  });

  /// 'allocation_in' | 'allocation_out' | 'direct_income' | 'expense'
  final String kind;
  final String title;
  final String subtitle;

  /// Positif untuk dana masuk, negatif untuk pindah pos keluar / belanja pengeluaran.
  final int amount;
  final int timestamp;

  /// Nama pos/sumber tujuan (mis. 'Lifestyle', 'Saldo Bebas') untuk ringkasan pindah pos.
  final String? targetOrSourceName;
}

class MonthlyPocketInflowPoint {
  const MonthlyPocketInflowPoint({
    required this.label,
    required this.inflow,
    required this.outflow,
    required this.net,
  });

  final String label;
  final int inflow;
  final int outflow;
  final int net;
}

class DebtOffsetResult {
  const DebtOffsetResult({
    required this.offsetAmount,
    required this.iOwePaymentIds,
    required this.theyOwePaymentIds,
    required this.expenseTxIds,
    this.splitGroupId,
  });

  final int offsetAmount;
  final List<int> iOwePaymentIds;
  final List<int> theyOwePaymentIds;
  final List<int> expenseTxIds;
  final String? splitGroupId;
}

// ---------------------------------------------------------------------------
// Database
// ---------------------------------------------------------------------------

class SplitComponentInput {
  const SplitComponentInput({
    required this.itemName,
    required this.amount,
    this.quantity = 1,
    this.unitPrice,
    this.categoryId,
    this.pocketId,
    this.note = '',
  });

  final String itemName;
  final int amount;
  final int quantity;
  final int? unitPrice;
  final int? categoryId;
  final int? pocketId;
  final String note;
}

class BatchSettleDebtItemInput {
  const BatchSettleDebtItemInput({
    required this.debtId,
    required this.amount,
    this.categoryId,
    this.itemName,
  });

  final int debtId;
  final int amount;
  final int? categoryId;
  final String? itemName;
}

class TemplateItemInput {
  const TemplateItemInput({
    required this.itemName,
    this.quantity = 1,
    required this.unitPrice,
    int? amount,
    this.categoryId,
    this.pocketId,
    this.note = '',
  }) : amount = amount ?? (unitPrice * (quantity < 1 ? 1 : quantity));

  final String itemName;
  final int quantity;
  final int unitPrice;
  final int amount;
  final int? categoryId;
  final int? pocketId;
  final String note;
}

class TransactionTemplateWithItems {
  const TransactionTemplateWithItems({
    required this.template,
    required this.items,
  });

  final TransactionTemplate template;
  final List<TransactionTemplateItem> items;

  int get totalAmount => items.fold(0, (s, i) => s + i.amount);
  int get totalQuantity => items.fold(0, (s, i) => s + i.quantity);
}

class FilteredTransactionsSummary {
  const FilteredTransactionsSummary({
    required this.count,
    required this.totalQuantity,
    required this.incomeTotal,
    required this.expenseTotal,
    required this.transferTotal,
    required this.feeTotal,
  });

  static const empty = FilteredTransactionsSummary(
    count: 0,
    totalQuantity: 0,
    incomeTotal: 0,
    expenseTotal: 0,
    transferTotal: 0,
    feeTotal: 0,
  );

  final int count;
  final int totalQuantity;
  final int incomeTotal;
  final int expenseTotal;
  final int transferTotal;
  final int feeTotal;

  int get net => incomeTotal - expenseTotal - feeTotal;
}

class ItemPriceSummary {
  const ItemPriceSummary({
    required this.normalizedName,
    required this.displayName,
    required this.txCount,
    required this.totalQty,
    required this.totalSpent,
    required this.latestUnitPrice,
    this.previousUnitPrice,
    required this.minUnitPrice,
    required this.maxUnitPrice,
    required this.avgUnitPrice,
    required this.lastOccurredAt,
    this.lastMerchantName,
  });

  final String normalizedName;
  final String displayName;
  final int txCount;
  final int totalQty;
  final int totalSpent;
  final int latestUnitPrice;
  final int? previousUnitPrice;
  final int minUnitPrice;
  final int maxUnitPrice;
  final int avgUnitPrice;
  final int lastOccurredAt;
  final String? lastMerchantName;

  int? get priceDelta =>
      previousUnitPrice == null ? null : latestUnitPrice - previousUnitPrice!;

  double? get priceDeltaPercent {
    final prev = previousUnitPrice;
    if (prev == null || prev <= 0) return null;
    return ((latestUnitPrice - prev) / prev) * 100;
  }
}

class ItemPricePoint {
  const ItemPricePoint({
    required this.transactionId,
    required this.occurredAt,
    required this.dayKey,
    required this.quantity,
    required this.unitPrice,
    required this.amount,
    this.merchantName,
    required this.walletName,
    this.categoryName,
    this.pocketName,
  });

  final int transactionId;
  final int occurredAt;
  final int dayKey;
  final int quantity;
  final int unitPrice;
  final int amount;
  final String? merchantName;
  final String walletName;
  final String? categoryName;
  final String? pocketName;
}

class MerchantPriceComparison {
  const MerchantPriceComparison({
    required this.merchantName,
    required this.txCount,
    required this.totalQty,
    required this.avgUnitPrice,
    required this.minUnitPrice,
    required this.maxUnitPrice,
    required this.latestUnitPrice,
  });

  final String merchantName;
  final int txCount;
  final int totalQty;
  final int avgUnitPrice;
  final int minUnitPrice;
  final int maxUnitPrice;
  final int latestUnitPrice;
}

@DriftDatabase(
  tables: [
    Wallets,
    WalletPockets,
    PocketAllocations,
    Categories,
    Transactions,
    ItemMemory,
    MerchantMemory,
    RecurringRules,
    People,
    Debts,
    DebtPayments,
    Budgets,
    ImportedQrisDrafts,
    TrustFunds,
    TrustEntries,
    TransactionTemplates,
    TransactionTemplateItems,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  /// Versi skema Drift. Naikkan angka ini saat menambah/mengubah tabel di masa depan
  /// dan tambahkan langkah migrasi non-destruktif di [migration.onUpgrade]
  /// agar update APK tanpa uninstall tetap mempertahankan seluruh data pengguna.
  @override
  int get schemaVersion => 9;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _seedDefaultCategories();
    },
    onUpgrade: (m, from, to) async {
      // Migrasi bertahap non-destruktif — JANGAN pernah drop tabel pengguna.
      if (from < 2) {
        await m.createTable(walletPockets);
        await m.createTable(pocketAllocations);
        await m.addColumn(transactions, transactions.pocketId);
        await m.addColumn(transactions, transactions.toPocketId);
        await m.addColumn(itemMemory, itemMemory.lastPocketId);
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_wallet_pockets_wallet_id ON wallet_pockets (wallet_id)',
        );
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_pocket_alloc_wallet_id ON pocket_allocations (wallet_id)',
        );
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_pocket_alloc_from ON pocket_allocations (from_pocket_id)',
        );
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_pocket_alloc_to ON pocket_allocations (to_pocket_id)',
        );
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_tx_pocket_id ON transactions (pocket_id)',
        );
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_tx_to_pocket_id ON transactions (to_pocket_id)',
        );
      }
      if (from < 3) {
        await m.addColumn(transactions, transactions.splitGroupId);
        await m.addColumn(transactions, transactions.externalRef);
        await m.createTable(importedQrisDrafts);
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_tx_split_group_id ON transactions (split_group_id)',
        );
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_qris_drafts_status ON imported_qris_drafts (status)',
        );
      }
      if (from < 4) {
        await m.addColumn(transactions, transactions.merchantName);
        await m.addColumn(itemMemory, itemMemory.lastMerchantName);
        await m.addColumn(importedQrisDrafts, importedQrisDrafts.txType);
        await m.createTable(merchantMemory);
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_merchant_memory_rank ON merchant_memory (use_count, last_used_at)',
        );
      }
      if (from < 5) {
        await m.addColumn(debts, debts.pocketId);
        await m.addColumn(debtPayments, debtPayments.pocketId);
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_debts_pocket_id ON debts (pocket_id)',
        );
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_debt_payments_pocket_id ON debt_payments (pocket_id)',
        );
      }
      if (from < 6) {
        // Migrasi v5 -> v6: Pos Budget menjadi Global (Amplop Gaya YNAB)
        // 1) Bangun ulang wallet_pockets & pocket_allocations agar wallet_id bersifat NULLABLE
        //    (pada onUpgrade, PRAGMA foreign_keys masih OFF sebelum beforeOpen dijalankan).
        await customStatement('''
          CREATE TABLE wallet_pockets_v6 (
            id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
            wallet_id INTEGER NULL REFERENCES wallets (id),
            name TEXT NOT NULL,
            icon TEXT NOT NULL,
            color INTEGER NOT NULL,
            target_amount INTEGER NULL,
            sort_order INTEGER NOT NULL DEFAULT 0,
            is_archived INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1))
          )
        ''');
        await customStatement('''
          INSERT INTO wallet_pockets_v6 (id, wallet_id, name, icon, color, target_amount, sort_order, is_archived)
          SELECT id, wallet_id, name, icon, color, target_amount, sort_order, is_archived FROM wallet_pockets
        ''');
        await customStatement('DROP TABLE wallet_pockets');
        await customStatement(
          'ALTER TABLE wallet_pockets_v6 RENAME TO wallet_pockets',
        );

        await customStatement('''
          CREATE TABLE pocket_allocations_v6 (
            id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
            wallet_id INTEGER NULL REFERENCES wallets (id),
            from_pocket_id INTEGER NULL REFERENCES wallet_pockets (id),
            to_pocket_id INTEGER NULL REFERENCES wallet_pockets (id),
            amount INTEGER NOT NULL,
            note TEXT NOT NULL DEFAULT '',
            created_at INTEGER NOT NULL
          )
        ''');
        await customStatement('''
          INSERT INTO pocket_allocations_v6 (id, wallet_id, from_pocket_id, to_pocket_id, amount, note, created_at)
          SELECT id, wallet_id, from_pocket_id, to_pocket_id, amount, note, created_at FROM pocket_allocations
        ''');
        await customStatement('DROP TABLE pocket_allocations');
        await customStatement(
          'ALTER TABLE pocket_allocations_v6 RENAME TO pocket_allocations',
        );

        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_wallet_pockets_wallet_id ON wallet_pockets (wallet_id)',
        );
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_pocket_alloc_wallet_id ON pocket_allocations (wallet_id)',
        );
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_pocket_alloc_from ON pocket_allocations (from_pocket_id)',
        );
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_pocket_alloc_to ON pocket_allocations (to_pocket_id)',
        );

        // 2) Gabungkan pos bernama sama lintas saku aktif menjadi 1 Pos Budget Global
        //    tanpa kehilangan 1 rupiah pun dari saldo maupun riwayat transaksi.
        await consolidatePocketsToGlobal();
      }
      if (from < 7) {
        // Migrasi v6 -> v7: Fitur Dana Titipan (Custodial / Escrow Fund)
        await m.createTable(trustFunds);
        await m.createTable(trustEntries);
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_trust_entries_fund_id ON trust_entries (trust_fund_id)',
        );
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_trust_entries_wallet_id ON trust_entries (wallet_id)',
        );
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_trust_entries_occurred_at ON trust_entries (occurred_at)',
        );
      }
      if (from < 8) {
        // Migrasi v7 -> v8: Qty & Harga per Item, Lampiran Foto, Target Tanggal Tabungan, & Paket Transaksi
        await m.addColumn(transactions, transactions.quantity);
        await m.addColumn(transactions, transactions.unitPrice);
        await m.addColumn(transactions, transactions.attachmentPath);
        await m.addColumn(itemMemory, itemMemory.lastUnitPrice);
        await m.addColumn(trustEntries, trustEntries.quantity);
        await m.addColumn(trustEntries, trustEntries.unitPrice);
        await m.addColumn(trustEntries, trustEntries.attachmentPath);
        await m.addColumn(walletPockets, walletPockets.targetDate);
        await m.createTable(transactionTemplates);
        await m.createTable(transactionTemplateItems);
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_template_items_tpl_id ON transaction_template_items (template_id)',
        );
      }
      if (from < 9) {
        // Migrasi v8 -> v9: Lampiran foto bukti pembayaran hutang & penyeragaman Title Case nama lama
        await m.addColumn(debtPayments, debtPayments.attachmentPath);
        await normalizeAllExistingNamesToTitleCase();
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      await customStatement('PRAGMA journal_mode = WAL');
      // Pastikan kategori default tersedia jika tabel kosong (mis. setelah restore parsial)
      final catCount = await _countCategories();
      if (catCount == 0) {
        await _seedDefaultCategories();
      }
    },
  );

  Future<int> _countCategories() async {
    final row = await customSelect('SELECT COUNT(*) AS c FROM categories')
        .getSingle();
    return row.read<int>('c');
  }

  Future<void> _seedDefaultCategories() async {
    await batch((b) {
      for (final seed in DefaultSeeds.categories) {
        b.insert(
          categories,
          CategoriesCompanion.insert(
            name: seed.name,
            type: seed.type,
            icon: seed.icon,
            color: seed.color,
            sortOrder: Value(seed.sortOrder),
          ),
        );
      }
    });
  }

  // -------------------------------------------------------------------------
  // Wallets (SQL-aggregated balances)
  // -------------------------------------------------------------------------

  static const String _walletBalanceSql = '''
SELECT
  w.id,
  w.name,
  w.type,
  w.icon,
  w.color,
  w.initial_balance,
  w.include_in_total,
  w.is_archived,
  w.sort_order,
  w.initial_balance
  + COALESCE((SELECT SUM(t.amount) FROM transactions t WHERE t.wallet_id = w.id AND t.type = 'income'), 0)
  - COALESCE((SELECT SUM(t.amount) FROM transactions t WHERE t.wallet_id = w.id AND t.type = 'expense'), 0)
  - COALESCE((SELECT SUM(t.amount + t.fee) FROM transactions t WHERE t.wallet_id = w.id AND t.type = 'transfer'), 0)
  + COALESCE((SELECT SUM(t.amount) FROM transactions t WHERE t.to_wallet_id = w.id AND t.type = 'transfer'), 0)
  + COALESCE((SELECT SUM(CASE WHEN d.direction = 'i_owe' THEN d.principal ELSE -d.principal END) FROM debts d WHERE d.wallet_id = w.id), 0)
  + COALESCE((SELECT SUM(CASE WHEN d.direction = 'they_owe' THEN dp.amount ELSE -dp.amount END) FROM debt_payments dp INNER JOIN debts d ON d.id = dp.debt_id WHERE dp.wallet_id = w.id), 0)
  + COALESCE((SELECT SUM(CASE WHEN te.entry_type = 'deposit' THEN te.amount WHEN te.entry_type IN ('spend', 'refund', 'claim') THEN -te.amount ELSE 0 END) FROM trust_entries te WHERE te.wallet_id = w.id), 0)
  AS balance
FROM wallets w
''';

  WalletWithBalance _mapWalletBalanceRow(QueryRow row) {
    final wallet = Wallet(
      id: row.read<int>('id'),
      name: row.read<String>('name'),
      type: row.read<String>('type'),
      icon: row.read<String>('icon'),
      color: row.read<int>('color'),
      initialBalance: row.read<int>('initial_balance'),
      includeInTotal: row.read<bool>('include_in_total'),
      isArchived: row.read<bool>('is_archived'),
      sortOrder: row.read<int>('sort_order'),
    );
    return WalletWithBalance(wallet: wallet, balance: row.read<int>('balance'));
  }

  Stream<List<WalletWithBalance>> watchWalletsWithBalances({
    bool includeArchived = false,
  }) {
    final whereClause = includeArchived ? '' : 'WHERE w.is_archived = 0';
    final sql =
        '$_walletBalanceSql $whereClause ORDER BY w.sort_order ASC, w.id ASC';
    return customSelect(
      sql,
      readsFrom: {wallets, transactions, debts, debtPayments, trustEntries},
    ).watch().map((rows) => rows.map(_mapWalletBalanceRow).toList());
  }

  Future<List<WalletWithBalance>> getWalletsWithBalances({
    bool includeArchived = false,
  }) async {
    final whereClause = includeArchived ? '' : 'WHERE w.is_archived = 0';
    final sql =
        '$_walletBalanceSql $whereClause ORDER BY w.sort_order ASC, w.id ASC';
    final rows = await customSelect(sql).get();
    return rows.map(_mapWalletBalanceRow).toList();
  }

  Future<WalletWithBalance?> getWalletWithBalance(int walletId) async {
    final sql = '$_walletBalanceSql WHERE w.id = ?';
    final rows = await customSelect(
      sql,
      variables: [Variable.withInt(walletId)],
    ).get();
    if (rows.isEmpty) return null;
    return _mapWalletBalanceRow(rows.first);
  }

  Future<int> countWalletReferences(int walletId) async {
    final row = await customSelect(
      '''
      SELECT
        (SELECT COUNT(*) FROM transactions WHERE wallet_id = ? OR to_wallet_id = ?) +
        (SELECT COUNT(*) FROM debts WHERE wallet_id = ?) +
        (SELECT COUNT(*) FROM debt_payments WHERE wallet_id = ?) +
        (SELECT COUNT(*) FROM recurring_rules WHERE wallet_id = ?) +
        (SELECT COUNT(*) FROM trust_entries WHERE wallet_id = ?) AS total
      ''',
      variables: [
        Variable.withInt(walletId),
        Variable.withInt(walletId),
        Variable.withInt(walletId),
        Variable.withInt(walletId),
        Variable.withInt(walletId),
        Variable.withInt(walletId),
      ],
    ).getSingle();
    return row.read<int>('total');
  }

  Future<void> reorderWallets(List<int> orderedIds) async {
    await transaction(() async {
      for (var i = 0; i < orderedIds.length; i++) {
        await (update(wallets)..where((w) => w.id.equals(orderedIds[i]))).write(
          WalletsCompanion(sortOrder: Value(i)),
        );
      }
    });
  }

  // -------------------------------------------------------------------------
  // Wallet Pockets / Pos Budget di dalam Saku (SQL-aggregated balances)
  // -------------------------------------------------------------------------

  static const String _pocketBalanceSql = '''
SELECT
  p.id,
  p.wallet_id,
  p.name,
  p.icon,
  p.color,
  p.target_amount,
  p.target_date,
  p.sort_order,
  p.is_archived,
  COALESCE((SELECT SUM(pa.amount) FROM pocket_allocations pa WHERE pa.to_pocket_id = p.id), 0)
  - COALESCE((SELECT SUM(pa.amount) FROM pocket_allocations pa WHERE pa.from_pocket_id = p.id), 0)
  + COALESCE((SELECT SUM(t.amount) FROM transactions t WHERE t.pocket_id = p.id AND t.type = 'income'), 0)
  - COALESCE((SELECT SUM(t.amount) FROM transactions t WHERE t.pocket_id = p.id AND t.type = 'expense'), 0)
  - COALESCE((SELECT SUM(t.amount + t.fee) FROM transactions t WHERE t.pocket_id = p.id AND t.type = 'transfer'), 0)
  + COALESCE((SELECT SUM(t.amount) FROM transactions t WHERE t.to_pocket_id = p.id AND t.type = 'transfer'), 0)
  + COALESCE((SELECT SUM(CASE WHEN d.direction = 'i_owe' THEN d.principal ELSE -d.principal END) FROM debts d WHERE d.pocket_id = p.id), 0)
  + COALESCE((SELECT SUM(CASE WHEN d.direction = 'they_owe' THEN dp.amount ELSE -dp.amount END) FROM debt_payments dp INNER JOIN debts d ON d.id = dp.debt_id WHERE dp.pocket_id = p.id), 0)
  AS balance
FROM wallet_pockets p
''';

  PocketWithBalance _mapPocketBalanceRow(QueryRow r) {
    final pocket = WalletPocket(
      id: r.read<int>('id'),
      walletId: r.readNullable<int>('wallet_id'),
      name: r.read<String>('name'),
      icon: r.read<String>('icon'),
      color: r.read<int>('color'),
      targetAmount: r.readNullable<int>('target_amount'),
      targetDate: r.readNullable<int>('target_date'),
      sortOrder: r.read<int>('sort_order'),
      isArchived: r.read<bool>('is_archived'),
    );
    return PocketWithBalance(pocket: pocket, balance: r.read<int>('balance'));
  }

  /// Gabungkan seluruh Pos Budget per-saku (skema lama v2-v5) menjadi
  /// Pos Budget Global (gaya YNAB, 1 amplop unik per nama) secara idempoten
  /// tanpa kehilangan 1 rupiah pun dari saldo maupun riwayat transaksi.
  Future<void> consolidatePocketsToGlobal() async {
    // 1. Arsipkan pos yang sebelumnya menempel di dompet arsip agar tidak mencampuri pos aktif.
    await customStatement('''
      UPDATE wallet_pockets
      SET is_archived = 1
      WHERE wallet_id IS NOT NULL
        AND wallet_id IN (SELECT id FROM wallets WHERE is_archived = 1)
    ''');

    // 2. Kelompokkan pos aktif berdasarkan nama ternormalisasi.
    final activeRows = await customSelect('''
      SELECT id, name, target_amount, sort_order
      FROM wallet_pockets
      WHERE is_archived = 0
      ORDER BY sort_order ASC, id ASC
    ''').get();

    final grouped = <String, List<QueryRow>>{};
    for (final r in activeRows) {
      final rawName = r.read<String>('name');
      final key = normalizeItemName(rawName);
      if (key.isEmpty) continue;
      grouped.putIfAbsent(key, () => []).add(r);
    }

    var sortIdx = 0;
    for (final entry in grouped.entries) {
      final group = entry.value;
      final canonicalId = group.first.read<int>('id');
      var mergedTarget = 0;
      var hasTarget = false;
      for (final r in group) {
        final t = r.readNullable<int>('target_amount');
        if (t != null && t > 0) {
          mergedTarget += t;
          hasTarget = true;
        }
      }

      if (group.length > 1) {
        for (var i = 1; i < group.length; i++) {
          final dupId = group[i].read<int>('id');
          await customStatement(
            'UPDATE transactions SET pocket_id = ? WHERE pocket_id = ?',
            [canonicalId, dupId],
          );
          await customStatement(
            'UPDATE transactions SET to_pocket_id = ? WHERE to_pocket_id = ?',
            [canonicalId, dupId],
          );
          await customStatement(
            'UPDATE pocket_allocations SET from_pocket_id = ? WHERE from_pocket_id = ?',
            [canonicalId, dupId],
          );
          await customStatement(
            'UPDATE pocket_allocations SET to_pocket_id = ? WHERE to_pocket_id = ?',
            [canonicalId, dupId],
          );
          await customStatement(
            'UPDATE debts SET pocket_id = ? WHERE pocket_id = ?',
            [canonicalId, dupId],
          );
          await customStatement(
            'UPDATE debt_payments SET pocket_id = ? WHERE pocket_id = ?',
            [canonicalId, dupId],
          );
          await customStatement(
            'UPDATE item_memory SET last_pocket_id = ? WHERE last_pocket_id = ?',
            [canonicalId, dupId],
          );
          await customStatement(
            'UPDATE merchant_memory SET last_pocket_id = ? WHERE last_pocket_id = ?',
            [canonicalId, dupId],
          );
          await customStatement('DELETE FROM wallet_pockets WHERE id = ?', [
            dupId,
          ]);
        }
      }

      await customStatement(
        'UPDATE wallet_pockets SET wallet_id = NULL, target_amount = ?, sort_order = ? WHERE id = ?',
        [hasTarget ? mergedTarget : null, sortIdx, canonicalId],
      );
      sortIdx++;
    }

    // 3. Bersihkan self-loop alokasi & lepaskan ikatan wallet_id agar semua pos/alokasi bersifat global.
    await customStatement('''
      DELETE FROM pocket_allocations
      WHERE from_pocket_id IS NOT NULL AND from_pocket_id = to_pocket_id
    ''');
    await customStatement('UPDATE wallet_pockets SET wallet_id = NULL');
    await customStatement('UPDATE pocket_allocations SET wallet_id = NULL');
  }

  Stream<List<PocketWithBalance>> watchAllActivePockets() {
    return customSelect(
      '$_pocketBalanceSql WHERE p.is_archived = 0 ORDER BY p.sort_order ASC, p.id ASC',
      readsFrom: {
        walletPockets,
        pocketAllocations,
        transactions,
        debts,
        debtPayments,
      },
    ).watch().map((rows) => rows.map(_mapPocketBalanceRow).toList());
  }

  Future<List<PocketWithBalance>> getActivePockets({
    bool includeArchived = false,
  }) async {
    final whereSql = includeArchived ? '' : 'WHERE p.is_archived = 0';
    final rows = await customSelect(
      '$_pocketBalanceSql $whereSql ORDER BY p.sort_order ASC, p.id ASC',
    ).get();
    return rows.map(_mapPocketBalanceRow).toList();
  }

  /// Alias kompatibilitas: di v6+ semua Pos Budget bersifat Global (tidak terikat 1 dompet).
  Stream<List<PocketWithBalance>> watchPocketsForWallet(
    int walletId, {
    bool includeArchived = false,
  }) {
    if (!includeArchived) return watchAllActivePockets();
    return customSelect(
      '$_pocketBalanceSql ORDER BY p.sort_order ASC, p.id ASC',
      readsFrom: {
        walletPockets,
        pocketAllocations,
        transactions,
        debts,
        debtPayments,
      },
    ).watch().map((rows) => rows.map(_mapPocketBalanceRow).toList());
  }

  /// Alias kompatibilitas: mengembalikan seluruh Pos Budget Global.
  Future<List<PocketWithBalance>> getPocketsForWallet(
    int walletId, {
    bool includeArchived = false,
  }) => getActivePockets(includeArchived: includeArchived);

  /// Saldo Bebas Global (Belum Dialokasikan) = Saldo Pribadi Bersih
  /// (Total Saldo Dompet Aktif includeInTotal dikurangi Total Sisa Dana Titipan)
  /// dikurangi Total Saldo Seluruh Pos Budget Global Aktif.
  Future<int> getGlobalUnallocatedBalance() async {
    final activeWallets = await getWalletsWithBalances();
    var totalWalletBalance = 0;
    for (final wb in activeWallets) {
      if (wb.wallet.includeInTotal) {
        totalWalletBalance += wb.balance;
      }
    }
    final totalTrustBalance = await getTotalTrustBalance();
    final activePockets = await getActivePockets();
    var allocated = 0;
    for (final p in activePockets) {
      allocated += p.balance;
    }
    return totalWalletBalance - totalTrustBalance - allocated;
  }

  /// Alias kompatibilitas; mengembalikan Saldo Bebas Global.
  Future<int> getWalletUnallocatedBalance(int walletId) =>
      getGlobalUnallocatedBalance();

  /// Alokasi manual (dari Saldo Bebas Global ke Pos, atau tarik kembali ke Saldo Bebas)
  /// maupun pemindahan jatah antar Pos Budget Global.
  Future<int> allocateOrMovePocket({
    int? walletId,
    int? fromPocketId,
    int? toPocketId,
    required int amount,
    String note = '',
    DateTime? createdAt,
  }) async {
    if (amount <= 0 || fromPocketId == toPocketId) {
      throw ArgumentError('Nominal harus > 0 dan asal/tujuan harus berbeda');
    }
    return into(pocketAllocations).insert(
      PocketAllocationsCompanion.insert(
        walletId: Value(walletId),
        fromPocketId: Value(fromPocketId),
        toPocketId: Value(toPocketId),
        amount: amount,
        note: Value(note.trim()),
        createdAt: (createdAt ?? DateTime.now()).toUtc().millisecondsSinceEpoch,
      ),
    );
  }

  /// Atur saldo Pos secara manual langsung ke angka target (selisihnya diambil/dikembalikan ke Saldo Bebas Global).
  Future<void> setPocketBalanceManually({
    int? walletId,
    required int pocketId,
    required int targetBalance,
    String note = 'Alokasi manual',
  }) async {
    final pockets = await getActivePockets(includeArchived: true);
    final current =
        pockets.where((p) => p.pocket.id == pocketId).firstOrNull?.balance ?? 0;
    final diff = targetBalance - current;
    if (diff == 0) return;
    if (diff > 0) {
      await allocateOrMovePocket(
        walletId: walletId,
        fromPocketId: null,
        toPocketId: pocketId,
        amount: diff,
        note: note,
      );
    } else {
      await allocateOrMovePocket(
        walletId: walletId,
        fromPocketId: pocketId,
        toPocketId: null,
        amount: diff.abs(),
        note: note,
      );
    }
  }

  /// Kembalikan saldo tersisa ke Saldo Bebas Global lalu hapus jika belum dipakai riwayat, atau arsipkan.
  Future<bool> deleteOrArchivePocket(int pocketId) async {
    return transaction(() async {
      final pockets = await getActivePockets(includeArchived: true);
      final current =
          pockets.where((p) => p.pocket.id == pocketId).firstOrNull?.balance ??
          0;
      if (current != 0) {
        await allocateOrMovePocket(
          fromPocketId: current > 0 ? pocketId : null,
          toPocketId: current > 0 ? null : pocketId,
          amount: current.abs(),
          note: 'Pengembalian saldo pos',
        );
      }

      final refRow = await customSelect(
        '''
        SELECT
          (SELECT COUNT(*) FROM transactions WHERE pocket_id = ? OR to_pocket_id = ?) +
          (SELECT COUNT(*) FROM debts WHERE pocket_id = ?) +
          (SELECT COUNT(*) FROM debt_payments WHERE pocket_id = ?) AS cnt
        ''',
        variables: [
          Variable.withInt(pocketId),
          Variable.withInt(pocketId),
          Variable.withInt(pocketId),
          Variable.withInt(pocketId),
        ],
      ).getSingle();
      final totalRefs = refRow.read<int>('cnt');

      if (totalRefs == 0) {
        await (delete(pocketAllocations)..where(
              (pa) =>
                  pa.fromPocketId.equals(pocketId) |
                  pa.toPocketId.equals(pocketId),
            ))
            .go();
        await (update(itemMemory)
              ..where((m) => m.lastPocketId.equals(pocketId)))
            .write(const ItemMemoryCompanion(lastPocketId: Value(null)));
        await (update(merchantMemory)
              ..where((m) => m.lastPocketId.equals(pocketId)))
            .write(const MerchantMemoryCompanion(lastPocketId: Value(null)));
        await (update(
          transactionTemplateItems,
        )..where((ti) => ti.pocketId.equals(pocketId))).write(
          const TransactionTemplateItemsCompanion(pocketId: Value(null)),
        );
        await (delete(walletPockets)..where((p) => p.id.equals(pocketId))).go();
        return true;
      }

      await (update(walletPockets)..where((p) => p.id.equals(pocketId))).write(
        const WalletPocketsCompanion(isArchived: Value(true)),
      );
      return false;
    });
  }

  /// Hapus dompet permanen jika tidak punya referensi riwayat, atau arsipkan.
  /// Membersihkan referensi memori, draf QRIS, serta melepaskan wallet_id pada Pos Global.
  Future<bool> deleteOrArchiveWalletSafe(int walletId) async {
    return transaction(() async {
      final refs = await countWalletReferences(walletId);
      if (refs == 0) {
        await (update(itemMemory)
              ..where((m) => m.lastWalletId.equals(walletId)))
            .write(const ItemMemoryCompanion(lastWalletId: Value(null)));
        await (update(merchantMemory)
              ..where((m) => m.lastWalletId.equals(walletId)))
            .write(const MerchantMemoryCompanion(lastWalletId: Value(null)));
        await (update(
          importedQrisDrafts,
        )..where((q) => q.suggestedWalletId.equals(walletId))).write(
          const ImportedQrisDraftsCompanion(suggestedWalletId: Value(null)),
        );
        await (update(pocketAllocations)
              ..where((pa) => pa.walletId.equals(walletId)))
            .write(const PocketAllocationsCompanion(walletId: Value(null)));
        await (update(walletPockets)..where((p) => p.walletId.equals(walletId)))
            .write(const WalletPocketsCompanion(walletId: Value(null)));
        await (update(
          transactionTemplates,
        )..where((t) => t.defaultWalletId.equals(walletId))).write(
          const TransactionTemplatesCompanion(defaultWalletId: Value(null)),
        );
        await (delete(wallets)..where((w) => w.id.equals(walletId))).go();
        return true;
      }
      await (update(wallets)..where((w) => w.id.equals(walletId))).write(
        const WalletsCompanion(isArchived: Value(true)),
      );
      return false;
    });
  }

  Stream<List<PocketAllocation>> watchRecentGlobalPocketAllocations({
    int limit = 25,
  }) {
    final q = select(pocketAllocations)
      ..orderBy([(pa) => OrderingTerm.desc(pa.createdAt)])
      ..limit(limit);
    return q.watch();
  }

  Stream<List<PocketAllocation>> watchRecentPocketAllocations(
    int walletId, {
    int limit = 20,
  }) => watchRecentGlobalPocketAllocations(limit: limit);

  // -------------------------------------------------------------------------
  // Categories (ordered by recent usage or sort_order)
  // -------------------------------------------------------------------------

  Stream<List<Category>> watchCategories({
    String? type,
    bool includeArchived = false,
  }) {
    final q = select(categories);
    if (type != null) {
      q.where((c) => c.type.equals(type));
    }
    if (!includeArchived) {
      q.where((c) => c.isArchived.equals(false));
    }
    q.orderBy([
      (c) => OrderingTerm.asc(c.sortOrder),
      (c) => OrderingTerm.asc(c.id),
    ]);
    return q.watch();
  }

  /// Mengurutkan kategori berdasarkan pemakaian terbaru lalu sort_order (smart defaults).
  Future<List<Category>> getCategoriesByRecentUsage(String type) async {
    final rows = await customSelect(
      '''
      SELECT c.*, COALESCE(MAX(t.occurred_at), 0) AS last_used
      FROM categories c
      LEFT JOIN transactions t ON t.category_id = c.id
      WHERE c.type = ? AND c.is_archived = 0
      GROUP BY c.id
      ORDER BY last_used DESC, c.sort_order ASC, c.id ASC
      ''',
      variables: [Variable.withString(type)],
    ).get();

    return rows
        .map(
          (r) => Category(
            id: r.read<int>('id'),
            name: r.read<String>('name'),
            type: r.read<String>('type'),
            icon: r.read<String>('icon'),
            color: r.read<int>('color'),
            sortOrder: r.read<int>('sort_order'),
            isArchived: r.read<bool>('is_archived'),
          ),
        )
        .toList();
  }

  Future<int?> findCategoryIdByName(String name, String type) async {
    final q = select(categories)
      ..where((c) => c.name.equals(name) & c.type.equals(type))
      ..limit(1);
    final cat = await q.getSingleOrNull();
    return cat?.id;
  }

  // -------------------------------------------------------------------------
  // Transactions (Keyset Pagination + CRUD + Item Memory Upsert)
  // -------------------------------------------------------------------------

  static String normalizeItemName(String raw) =>
      raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  Future<int> saveTransactionWithMemory({
    required String type,
    required int amount,
    required int walletId,
    int? categoryId,
    int? toWalletId,
    int? pocketId,
    int? toPocketId,
    int fee = 0,
    String note = '',
    String? itemName,
    String? merchantName,
    String? splitGroupId,
    String? externalRef,
    int quantity = 1,
    int? unitPrice,
    String? attachmentPath,
    bool clearAttachment = false,
    required DateTime occurredAt,
    int? existingId,
    bool updateItemMemory = true,
  }) async {
    final nowMillis = DateTime.now().toUtc().millisecondsSinceEpoch;
    final occurredMillis = occurredAt.toUtc().millisecondsSinceEpoch;
    final dayKey = AppDateUtils.toDayKey(occurredAt);
    final safeQty = quantity < 1 ? 1 : quantity;
    final effectiveUnitPrice =
        unitPrice ?? (safeQty > 1 ? (amount ~/ safeQty) : null);
    final cleanItem = TextFormatter.toSmartTitleCaseOrNull(itemName);
    final cleanMerchant = TextFormatter.toSmartTitleCaseOrNull(merchantName);
    final trimmedAttachment = attachmentPath?.trim();
    final cleanAttachment =
        (trimmedAttachment == null || trimmedAttachment.isEmpty)
        ? null
        : trimmedAttachment;

    return transaction(() async {
      late int txId;
      if (existingId != null) {
        final existingTx = await (select(
          transactions,
        )..where((t) => t.id.equals(existingId))).getSingleOrNull();
        await (update(
          transactions,
        )..where((t) => t.id.equals(existingId))).write(
          TransactionsCompanion(
            type: Value(type),
            amount: Value(amount),
            categoryId: Value(categoryId),
            walletId: Value(walletId),
            toWalletId: Value(toWalletId),
            pocketId: Value(pocketId),
            toPocketId: Value(toPocketId),
            fee: Value(fee),
            note: Value(note.trim()),
            itemName: Value(cleanItem),
            merchantName: Value(cleanMerchant),
            splitGroupId: splitGroupId != null
                ? Value(splitGroupId)
                : const Value.absent(),
            externalRef: externalRef != null
                ? Value(externalRef)
                : const Value.absent(),
            quantity: Value(safeQty),
            unitPrice: Value(effectiveUnitPrice),
            attachmentPath: clearAttachment
                ? const Value(null)
                : (cleanAttachment != null
                      ? Value(cleanAttachment)
                      : const Value.absent()),
            occurredAt: Value(occurredMillis),
            dayKey: Value(dayKey),
            updatedAt: Value(nowMillis),
          ),
        );
        // Jika transaksi ini hasil klaim sisa Dana Titipan, sinkronkan nominal & dompet pada
        // entri claim agar saldo fisik dompet tetap netral (0 perubahan).
        final linkedRef = externalRef ?? existingTx?.externalRef;
        if (linkedRef != null && linkedRef.startsWith('trust_claim:')) {
          final trustEntryId = int.tryParse(
            linkedRef.substring('trust_claim:'.length),
          );
          if (trustEntryId != null) {
            await (update(
              trustEntries,
            )..where((te) => te.id.equals(trustEntryId))).write(
              TrustEntriesCompanion(
                amount: Value(amount),
                walletId: Value(walletId),
                occurredAt: Value(occurredMillis),
                dayKey: Value(dayKey),
              ),
            );
          }
        } else if (linkedRef != null && linkedRef.startsWith('debt_forgive:')) {
          final payId = int.tryParse(
            linkedRef.substring('debt_forgive:'.length),
          );
          if (payId != null) {
            final payRow = await (select(
              debtPayments,
            )..where((dp) => dp.id.equals(payId))).getSingleOrNull();
            if (payRow != null) {
              await (update(
                debtPayments,
              )..where((dp) => dp.id.equals(payId))).write(
                DebtPaymentsCompanion(
                  amount: Value(amount),
                  walletId: Value(walletId),
                  pocketId: Value(pocketId),
                  paidAt: Value(occurredMillis),
                ),
              );
              await _recalculateDebtStatus(payRow.debtId);
            }
          }
        } else if (linkedRef != null && linkedRef.startsWith('debt_offset:')) {
          final payId = int.tryParse(
            linkedRef.substring('debt_offset:'.length),
          );
          if (payId != null) {
            final payRow = await (select(
              debtPayments,
            )..where((dp) => dp.id.equals(payId))).getSingleOrNull();
            if (payRow != null) {
              await (update(
                debtPayments,
              )..where((dp) => dp.id.equals(payId))).write(
                DebtPaymentsCompanion(
                  amount: Value(amount),
                  walletId: Value(walletId),
                  paidAt: Value(occurredMillis),
                ),
              );
              await _recalculateDebtStatus(payRow.debtId);
            }
          }
        }
        txId = existingId;
      } else {
        txId = await into(transactions).insert(
          TransactionsCompanion.insert(
            type: type,
            amount: amount,
            categoryId: Value(categoryId),
            walletId: walletId,
            toWalletId: Value(toWalletId),
            pocketId: Value(pocketId),
            toPocketId: Value(toPocketId),
            fee: Value(fee),
            note: Value(note.trim()),
            itemName: Value(cleanItem),
            merchantName: Value(cleanMerchant),
            splitGroupId: Value(splitGroupId),
            externalRef: Value(externalRef),
            quantity: Value(safeQty),
            unitPrice: Value(effectiveUnitPrice),
            attachmentPath: Value(cleanAttachment),
            occurredAt: occurredMillis,
            dayKey: dayKey,
            createdAt: nowMillis,
            updatedAt: nowMillis,
          ),
        );
      }

      if (updateItemMemory && (type == 'income' || type == 'expense')) {
        if (cleanItem != null) {
          await upsertItemMemory(
            displayName: cleanItem,
            type: type,
            amount: amount,
            unitPrice: effectiveUnitPrice ?? (amount ~/ safeQty),
            merchantName: cleanMerchant,
            categoryId: categoryId,
            walletId: walletId,
            pocketId: pocketId,
            note: note.trim(),
          );
        }
        if (cleanMerchant != null) {
          await upsertMerchantMemory(
            displayMerchant: cleanMerchant,
            type: type,
            itemName: cleanItem,
            amount: amount,
            categoryId: categoryId,
            walletId: walletId,
            pocketId: pocketId,
            note: note.trim(),
          );
        }
      }

      return txId;
    });
  }

  /// Pecah satu transaksi (atau edit pecahan yang sudah ada) menjadi beberapa komponen
  /// secara atomik tanpa dobel hitung saldo maupun laporan kategori.
  Future<String> saveSplitTransactions({
    required String type,
    required int walletId,
    required DateTime occurredAt,
    required List<SplitComponentInput> components,
    String? merchantName,
    String? attachmentPath,
    int? replaceSingleTransactionId,
    String? existingSplitGroupId,
    String? externalRef,
  }) async {
    if (components.isEmpty) {
      throw ArgumentError('Minimal harus ada 1 komponen pecahan');
    }
    final groupId =
        existingSplitGroupId ??
        'split_${DateTime.now().microsecondsSinceEpoch}';
    final nowMillis = DateTime.now().toUtc().millisecondsSinceEpoch;
    final occurredMillis = occurredAt.toUtc().millisecondsSinceEpoch;
    final dayKey = AppDateUtils.toDayKey(occurredAt);
    String? cleanMerchant = TextFormatter.toSmartTitleCaseOrNull(merchantName);
    final trimmedAttachment = attachmentPath?.trim();
    String? preservedAttachment =
        (trimmedAttachment == null || trimmedAttachment.isEmpty)
        ? null
        : trimmedAttachment;

    return transaction(() async {
      String? preservedRef = externalRef;
      if (replaceSingleTransactionId != null) {
        final orig =
            await (select(transactions)
                  ..where((t) => t.id.equals(replaceSingleTransactionId)))
                .getSingleOrNull();
        preservedRef ??= orig?.externalRef;
        cleanMerchant ??= orig?.merchantName;
        preservedAttachment ??= orig?.attachmentPath;
        await (delete(
          transactions,
        )..where((t) => t.id.equals(replaceSingleTransactionId))).go();
      } else if (existingSplitGroupId != null) {
        final siblings = await (select(
          transactions,
        )..where((t) => t.splitGroupId.equals(existingSplitGroupId))).get();
        if (preservedRef == null) {
          for (final s in siblings) {
            if (s.externalRef != null) {
              preservedRef = s.externalRef;
              break;
            }
          }
        }
        if (cleanMerchant == null) {
          for (final s in siblings) {
            if (s.merchantName != null && s.merchantName!.trim().isNotEmpty) {
              cleanMerchant = s.merchantName;
              break;
            }
          }
        }
        if (preservedAttachment == null) {
          for (final s in siblings) {
            if (s.attachmentPath != null &&
                s.attachmentPath!.trim().isNotEmpty) {
              preservedAttachment = s.attachmentPath;
              break;
            }
          }
        }
        await (delete(
          transactions,
        )..where((t) => t.splitGroupId.equals(existingSplitGroupId))).go();
      }

      var totalAmount = 0;
      for (var i = 0; i < components.length; i++) {
        final comp = components[i];
        totalAmount += comp.amount;
        final cleanName = TextFormatter.toSmartTitleCase(comp.itemName);
        final safeQty = comp.quantity < 1 ? 1 : comp.quantity;
        final effectiveUnit =
            comp.unitPrice ?? (safeQty > 1 ? (comp.amount ~/ safeQty) : null);
        await into(transactions).insert(
          TransactionsCompanion.insert(
            type: type,
            amount: comp.amount,
            categoryId: Value(comp.categoryId),
            walletId: walletId,
            pocketId: Value(comp.pocketId),
            note: Value(comp.note.trim()),
            itemName: Value(cleanName.isEmpty ? null : cleanName),
            merchantName: Value(cleanMerchant),
            splitGroupId: Value(components.length > 1 ? groupId : null),
            externalRef: Value(preservedRef),
            quantity: Value(safeQty),
            unitPrice: Value(effectiveUnit),
            attachmentPath: Value(preservedAttachment),
            occurredAt: occurredMillis,
            dayKey: dayKey,
            createdAt: nowMillis + i,
            updatedAt: nowMillis + i,
          ),
        );
        if (cleanName.isNotEmpty && (type == 'income' || type == 'expense')) {
          await upsertItemMemory(
            displayName: cleanName,
            type: type,
            amount: comp.amount,
            unitPrice: effectiveUnit ?? (comp.amount ~/ safeQty),
            merchantName: cleanMerchant,
            categoryId: comp.categoryId,
            walletId: walletId,
            pocketId: comp.pocketId,
            note: comp.note.trim(),
          );
        }
      }

      final resolvedMerchant = cleanMerchant;
      if (resolvedMerchant != null && (type == 'income' || type == 'expense')) {
        final first = components.first;
        await upsertMerchantMemory(
          displayMerchant: resolvedMerchant,
          type: type,
          itemName: TextFormatter.toSmartTitleCaseOrNull(first.itemName),
          amount: totalAmount,
          categoryId: first.categoryId,
          walletId: walletId,
          pocketId: first.pocketId,
          note: first.note.trim(),
        );
      }

      return groupId;
    });
  }

  Future<List<Transaction>> getTransactionsBySplitGroup(String groupId) {
    return (select(transactions)
          ..where((t) => t.splitGroupId.equals(groupId))
          ..orderBy([(t) => OrderingTerm.asc(t.id)]))
        .get();
  }

  // -------------------------------------------------------------------------
  // Imported QRIS Email Drafts (Antrean Review & Dedup)
  // -------------------------------------------------------------------------

  Stream<List<ImportedQrisDraft>> watchPendingQrisDrafts() {
    return (select(importedQrisDrafts)
          ..where((d) => d.status.equals('pending'))
          ..orderBy([(d) => OrderingTerm.desc(d.occurredAt)]))
        .watch();
  }

  Future<bool> hasImportedEmailUid(String emailUid) async {
    final row =
        await (select(importedQrisDrafts)
              ..where((d) => d.emailUid.equals(emailUid))
              ..limit(1))
            .getSingleOrNull();
    return row != null;
  }

  Future<int?> insertQrisDraftIfNew({
    required String emailUid,
    required String sender,
    required String subject,
    required String bankName,
    required String merchantName,
    required int amount,
    required DateTime occurredAt,
    int? suggestedWalletId,
    String rawSnippet = '',
    String txType = 'expense',
    String status = 'pending',
  }) async {
    if (await hasImportedEmailUid(emailUid)) return null;
    return into(importedQrisDrafts).insert(
      ImportedQrisDraftsCompanion.insert(
        emailUid: emailUid,
        sender: sender,
        subject: subject,
        bankName: bankName,
        merchantName: TextFormatter.toSmartTitleCase(merchantName).isEmpty
            ? merchantName.trim()
            : TextFormatter.toSmartTitleCase(merchantName),
        amount: amount,
        occurredAt: occurredAt.toUtc().millisecondsSinceEpoch,
        suggestedWalletId: Value(suggestedWalletId),
        rawSnippet: Value(rawSnippet),
        txType: Value(txType),
        status: Value(status),
        createdAt: DateTime.now().toUtc().millisecondsSinceEpoch,
      ),
    );
  }

  Future<void> markQrisDraftStatus(int draftId, String status) async {
    await (update(importedQrisDrafts)..where((d) => d.id.equals(draftId)))
        .write(ImportedQrisDraftsCompanion(status: Value(status)));
  }

  /// Restore transaksi utuh setelah Undo delete.
  Future<int> restoreDeletedTransaction(Transaction tx) {
    return into(transactions).insert(
      TransactionsCompanion(
        id: Value(tx.id),
        type: Value(tx.type),
        amount: Value(tx.amount),
        categoryId: Value(tx.categoryId),
        walletId: Value(tx.walletId),
        toWalletId: Value(tx.toWalletId),
        pocketId: Value(tx.pocketId),
        toPocketId: Value(tx.toPocketId),
        fee: Value(tx.fee),
        note: Value(tx.note),
        itemName: Value(tx.itemName),
        merchantName: Value(tx.merchantName),
        splitGroupId: Value(tx.splitGroupId),
        externalRef: Value(tx.externalRef),
        quantity: Value(tx.quantity),
        unitPrice: Value(tx.unitPrice),
        attachmentPath: Value(tx.attachmentPath),
        occurredAt: Value(tx.occurredAt),
        dayKey: Value(tx.dayKey),
        createdAt: Value(tx.createdAt),
        updatedAt: Value(tx.updatedAt),
      ),
      mode: InsertMode.insertOrReplace,
    );
  }

  Future<void> deleteTransactionsByIds(List<int> ids) async {
    if (ids.isEmpty) return;
    await transaction(() async {
      final rows = await (select(
        transactions,
      )..where((t) => t.id.isIn(ids))).get();
      final affectedFundIds = <int>{};
      final affectedDebtIds = <int>{};
      final offsetUndoByPersonAndTime = <(int, int), int>{};
      for (final tx in rows) {
        final ref = tx.externalRef;
        if (ref != null && ref.startsWith('trust_claim:')) {
          final entryId = int.tryParse(ref.substring('trust_claim:'.length));
          if (entryId != null) {
            final entry = await (select(
              trustEntries,
            )..where((te) => te.id.equals(entryId))).getSingleOrNull();
            if (entry != null) {
              affectedFundIds.add(entry.trustFundId);
              await (delete(
                trustEntries,
              )..where((te) => te.id.equals(entryId))).go();
            }
          }
        } else if (ref != null && ref.startsWith('debt_forgive:')) {
          final payId = int.tryParse(ref.substring('debt_forgive:'.length));
          if (payId != null) {
            final pay = await (select(
              debtPayments,
            )..where((dp) => dp.id.equals(payId))).getSingleOrNull();
            if (pay != null) {
              affectedDebtIds.add(pay.debtId);
              await (delete(
                debtPayments,
              )..where((dp) => dp.id.equals(payId))).go();
            }
          }
        } else if (ref != null && ref.startsWith('debt_offset:')) {
          final payId = int.tryParse(ref.substring('debt_offset:'.length));
          if (payId != null) {
            final pay = await (select(
              debtPayments,
            )..where((dp) => dp.id.equals(payId))).getSingleOrNull();
            if (pay != null) {
              final debtRow = await (select(
                debts,
              )..where((d) => d.id.equals(pay.debtId))).getSingleOrNull();
              affectedDebtIds.add(pay.debtId);
              await (delete(
                debtPayments,
              )..where((dp) => dp.id.equals(payId))).go();
              if (debtRow != null) {
                final key = (debtRow.personId, pay.paidAt);
                offsetUndoByPersonAndTime[key] =
                    (offsetUndoByPersonAndTime[key] ?? 0) + pay.amount;
              }
            }
          }
        }
      }
      // Batalkan juga pembayaran pasangan i_owe dari potong silang yang sama secara simetris.
      for (final entry in offsetUndoByPersonAndTime.entries) {
        final (personId, paidAtMillis) = entry.key;
        var remainingToUndo = entry.value;
        if (remainingToUndo <= 0) continue;
        final pairedRows = await customSelect(
          '''
          SELECT dp.id AS dp_id, dp.debt_id AS debt_id, dp.amount AS amount
          FROM debt_payments dp
          INNER JOIN debts d ON d.id = dp.debt_id
          WHERE d.person_id = ?
            AND d.direction = 'i_owe'
            AND dp.paid_at = ?
            AND dp.wallet_id IS NULL
            AND LOWER(dp.note) LIKE 'potong silang%'
          ORDER BY dp.id DESC
          ''',
          variables: [
            Variable.withInt(personId),
            Variable.withInt(paidAtMillis),
          ],
        ).get();
        for (final pr in pairedRows) {
          if (remainingToUndo <= 0) break;
          final pairedPayId = pr.read<int>('dp_id');
          final pairedDebtId = pr.read<int>('debt_id');
          final pairedAmt = pr.read<int>('amount');
          affectedDebtIds.add(pairedDebtId);
          if (pairedAmt <= remainingToUndo) {
            await (delete(
              debtPayments,
            )..where((dp) => dp.id.equals(pairedPayId))).go();
            remainingToUndo -= pairedAmt;
          } else {
            await (update(
              debtPayments,
            )..where((dp) => dp.id.equals(pairedPayId))).write(
              DebtPaymentsCompanion(amount: Value(pairedAmt - remainingToUndo)),
            );
            remainingToUndo = 0;
          }
        }
      }
      await (delete(transactions)..where((t) => t.id.isIn(ids))).go();
      for (final debtId in affectedDebtIds) {
        await _recalculateDebtStatus(debtId);
      }
      for (final fundId in affectedFundIds) {
        final summary = await getTrustFundWithSummary(fundId);
        if (summary != null &&
            summary.fund.status == 'closed' &&
            summary.balance != 0) {
          await (update(trustFunds)..where((f) => f.id.equals(fundId))).write(
            const TrustFundsCompanion(
              status: Value('open'),
              closedAt: Value(null),
            ),
          );
        }
      }
    });
  }

  Future<TransactionDetail?> getLatestTransaction() async {
    final list = await fetchTransactionsPage(limit: 1);
    return list.isEmpty ? null : list.first;
  }

  /// Keyset pagination berbasis (occurredAt, id) menurun untuk scroll 120 Hz.
  Future<List<TransactionDetail>> fetchTransactionsPage({
    int limit = 40,
    int? cursorOccurredAt,
    int? cursorId,
    int? startDayKey,
    int? endDayKey,
    String? type,
    int? categoryId,
    int? walletId,
    String? searchQuery,
  }) async {
    final conditions = <String>[];
    final vars = <Variable>[];

    if (cursorOccurredAt != null && cursorId != null) {
      conditions.add('(t.occurred_at < ? OR (t.occurred_at = ? AND t.id < ?))');
      vars.add(Variable.withInt(cursorOccurredAt));
      vars.add(Variable.withInt(cursorOccurredAt));
      vars.add(Variable.withInt(cursorId));
    }
    if (startDayKey != null) {
      conditions.add('t.day_key >= ?');
      vars.add(Variable.withInt(startDayKey));
    }
    if (endDayKey != null) {
      conditions.add('t.day_key <= ?');
      vars.add(Variable.withInt(endDayKey));
    }
    if (type != null && type.isNotEmpty) {
      conditions.add('t.type = ?');
      vars.add(Variable.withString(type));
    }
    if (categoryId != null) {
      conditions.add('t.category_id = ?');
      vars.add(Variable.withInt(categoryId));
    }
    if (walletId != null) {
      conditions.add('(t.wallet_id = ? OR t.to_wallet_id = ?)');
      vars.add(Variable.withInt(walletId));
      vars.add(Variable.withInt(walletId));
    }
    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      final like = '%${searchQuery.trim().toLowerCase()}%';
      conditions.add(
        '(LOWER(COALESCE(t.item_name, \'\')) LIKE ? OR LOWER(COALESCE(t.merchant_name, \'\')) LIKE ? OR LOWER(t.note) LIKE ? OR LOWER(COALESCE(c.name, \'\')) LIKE ? OR LOWER(w.name) LIKE ?)',
      );
      vars.add(Variable.withString(like));
      vars.add(Variable.withString(like));
      vars.add(Variable.withString(like));
      vars.add(Variable.withString(like));
      vars.add(Variable.withString(like));
    }

    final whereSql = conditions.isEmpty
        ? ''
        : 'WHERE ${conditions.join(' AND ')}';
    vars.add(Variable.withInt(limit));

    final rows = await customSelect('''
      SELECT
        t.id AS t_id, t.type AS t_type, t.amount AS t_amount, t.category_id AS t_category_id,
        t.wallet_id AS t_wallet_id, t.to_wallet_id AS t_to_wallet_id,
        t.pocket_id AS t_pocket_id, t.to_pocket_id AS t_to_pocket_id, t.fee AS t_fee,
        t.note AS t_note, t.item_name AS t_item_name, t.merchant_name AS t_merchant_name,
        t.split_group_id AS t_split_group_id, t.external_ref AS t_external_ref,
        t.occurred_at AS t_occurred_at,
        t.day_key AS t_day_key, t.created_at AS t_created_at, t.updated_at AS t_updated_at,
        t.quantity AS t_quantity, t.unit_price AS t_unit_price, t.attachment_path AS t_attachment_path,
        w.id AS w_id, w.name AS w_name, w.type AS w_type, w.icon AS w_icon,
        w.color AS w_color, w.initial_balance AS w_initial_balance,
        w.include_in_total AS w_include_in_total, w.is_archived AS w_is_archived,
        w.sort_order AS w_sort_order,
        tw.id AS tw_id, tw.name AS tw_name, tw.type AS tw_type, tw.icon AS tw_icon,
        tw.color AS tw_color, tw.initial_balance AS tw_initial_balance,
        tw.include_in_total AS tw_include_in_total, tw.is_archived AS tw_is_archived,
        tw.sort_order AS tw_sort_order,
        c.id AS c_id, c.name AS c_name, c.type AS c_type, c.icon AS c_icon,
        c.color AS c_color, c.sort_order AS c_sort_order, c.is_archived AS c_is_archived,
        pk.name AS pk_name,
        tpk.name AS tpk_name
      FROM transactions t
      INNER JOIN wallets w ON w.id = t.wallet_id
      LEFT JOIN wallets tw ON tw.id = t.to_wallet_id
      LEFT JOIN categories c ON c.id = t.category_id
      LEFT JOIN wallet_pockets pk ON pk.id = t.pocket_id
      LEFT JOIN wallet_pockets tpk ON tpk.id = t.to_pocket_id
      $whereSql
      ORDER BY t.occurred_at DESC, t.id DESC
      LIMIT ?
      ''', variables: vars).get();

    return rows.map(_mapTransactionDetailRow).toList();
  }

  Stream<List<TransactionDetail>> watchRecentTransactions({int limit = 10}) {
    return customSelect(
      '''
      SELECT
        t.id AS t_id, t.type AS t_type, t.amount AS t_amount, t.category_id AS t_category_id,
        t.wallet_id AS t_wallet_id, t.to_wallet_id AS t_to_wallet_id,
        t.pocket_id AS t_pocket_id, t.to_pocket_id AS t_to_pocket_id, t.fee AS t_fee,
        t.note AS t_note, t.item_name AS t_item_name, t.merchant_name AS t_merchant_name,
        t.split_group_id AS t_split_group_id, t.external_ref AS t_external_ref,
        t.occurred_at AS t_occurred_at,
        t.day_key AS t_day_key, t.created_at AS t_created_at, t.updated_at AS t_updated_at,
        t.quantity AS t_quantity, t.unit_price AS t_unit_price, t.attachment_path AS t_attachment_path,
        w.id AS w_id, w.name AS w_name, w.type AS w_type, w.icon AS w_icon,
        w.color AS w_color, w.initial_balance AS w_initial_balance,
        w.include_in_total AS w_include_in_total, w.is_archived AS w_is_archived,
        w.sort_order AS w_sort_order,
        tw.id AS tw_id, tw.name AS tw_name, tw.type AS tw_type, tw.icon AS tw_icon,
        tw.color AS tw_color, tw.initial_balance AS tw_initial_balance,
        tw.include_in_total AS tw_include_in_total, tw.is_archived AS tw_is_archived,
        tw.sort_order AS tw_sort_order,
        c.id AS c_id, c.name AS c_name, c.type AS c_type, c.icon AS c_icon,
        c.color AS c_color, c.sort_order AS c_sort_order, c.is_archived AS c_is_archived,
        pk.name AS pk_name,
        tpk.name AS tpk_name
      FROM transactions t
      INNER JOIN wallets w ON w.id = t.wallet_id
      LEFT JOIN wallets tw ON tw.id = t.to_wallet_id
      LEFT JOIN categories c ON c.id = t.category_id
      LEFT JOIN wallet_pockets pk ON pk.id = t.pocket_id
      LEFT JOIN wallet_pockets tpk ON tpk.id = t.to_pocket_id
      ORDER BY t.occurred_at DESC, t.id DESC
      LIMIT ?
      ''',
      variables: [Variable.withInt(limit)],
      readsFrom: {transactions, wallets, categories, walletPockets},
    ).watch().map((rows) => rows.map(_mapTransactionDetailRow).toList());
  }

  /// Ambil transaksi yang melibatkan salah satu pos budget pada [pocketIds]
  /// (pengeluaran, pemasukan, atau transfer masuk/keluar pos tersebut).
  Future<List<TransactionDetail>> fetchTransactionsForPocketIds(
    Set<int> pocketIds, {
    int? startDayKey,
    int? endDayKey,
    int limit = 200,
  }) async {
    if (pocketIds.isEmpty) return const [];
    final placeholders = List.filled(pocketIds.length, '?').join(',');
    final conditions = <String>[
      '(t.pocket_id IN ($placeholders) OR t.to_pocket_id IN ($placeholders))',
    ];
    final vars = <Variable>[
      for (final id in pocketIds) Variable.withInt(id),
      for (final id in pocketIds) Variable.withInt(id),
    ];
    if (startDayKey != null) {
      conditions.add('t.day_key >= ?');
      vars.add(Variable.withInt(startDayKey));
    }
    if (endDayKey != null) {
      conditions.add('t.day_key <= ?');
      vars.add(Variable.withInt(endDayKey));
    }
    vars.add(Variable.withInt(limit));

    final rows = await customSelect('''
      SELECT
        t.id AS t_id, t.type AS t_type, t.amount AS t_amount, t.category_id AS t_category_id,
        t.wallet_id AS t_wallet_id, t.to_wallet_id AS t_to_wallet_id,
        t.pocket_id AS t_pocket_id, t.to_pocket_id AS t_to_pocket_id, t.fee AS t_fee,
        t.note AS t_note, t.item_name AS t_item_name, t.merchant_name AS t_merchant_name,
        t.split_group_id AS t_split_group_id, t.external_ref AS t_external_ref,
        t.occurred_at AS t_occurred_at,
        t.day_key AS t_day_key, t.created_at AS t_created_at, t.updated_at AS t_updated_at,
        t.quantity AS t_quantity, t.unit_price AS t_unit_price, t.attachment_path AS t_attachment_path,
        w.id AS w_id, w.name AS w_name, w.type AS w_type, w.icon AS w_icon,
        w.color AS w_color, w.initial_balance AS w_initial_balance,
        w.include_in_total AS w_include_in_total, w.is_archived AS w_is_archived,
        w.sort_order AS w_sort_order,
        tw.id AS tw_id, tw.name AS tw_name, tw.type AS tw_type, tw.icon AS tw_icon,
        tw.color AS tw_color, tw.initial_balance AS tw_initial_balance,
        tw.include_in_total AS tw_include_in_total, tw.is_archived AS tw_is_archived,
        tw.sort_order AS tw_sort_order,
        c.id AS c_id, c.name AS c_name, c.type AS c_type, c.icon AS c_icon,
        c.color AS c_color, c.sort_order AS c_sort_order, c.is_archived AS c_is_archived,
        pk.name AS pk_name,
        tpk.name AS tpk_name
      FROM transactions t
      INNER JOIN wallets w ON w.id = t.wallet_id
      LEFT JOIN wallets tw ON tw.id = t.to_wallet_id
      LEFT JOIN categories c ON c.id = t.category_id
      LEFT JOIN wallet_pockets pk ON pk.id = t.pocket_id
      LEFT JOIN wallet_pockets tpk ON tpk.id = t.to_pocket_id
      WHERE ${conditions.join(' AND ')}
      ORDER BY t.occurred_at DESC, t.id DESC
      LIMIT ?
      ''', variables: vars).get();

    return rows.map(_mapTransactionDetailRow).toList();
  }

  Future<void> updatePocketTargetAmount(int pocketId, int? targetAmount) async {
    await (update(walletPockets)..where((p) => p.id.equals(pocketId))).write(
      WalletPocketsCompanion(targetAmount: Value(targetAmount)),
    );
  }

  Future<void> updatePocketTarget(
    int pocketId, {
    int? targetAmount,
    int? targetDate,
  }) async {
    await (update(walletPockets)..where((p) => p.id.equals(pocketId))).write(
      WalletPocketsCompanion(
        targetAmount: Value(targetAmount),
        targetDate: Value(targetAmount == null ? null : targetDate),
      ),
    );
  }

  /// Pindahkan transaksi yang sebelumnya tercatat di Saldo Bebas ke suatu Pos Budget.
  Future<void> assignTransactionPocket({
    required int transactionId,
    required int pocketId,
    bool isIncomingTransferTarget = false,
  }) async {
    final nowMillis = DateTime.now().toUtc().millisecondsSinceEpoch;
    await (update(
      transactions,
    )..where((t) => t.id.equals(transactionId))).write(
      TransactionsCompanion(
        pocketId: isIncomingTransferTarget
            ? const Value.absent()
            : Value(pocketId),
        toPocketId: isIncomingTransferTarget
            ? Value(pocketId)
            : const Value.absent(),
        updatedAt: Value(nowMillis),
      ),
    );
  }

  /// Lacak seluruh mutasi yang memengaruhi Saldo Bebas Global (Belum Dialokasikan)
  /// lintas seluruh dompet aktif (yang termasuk total saldo) & Pos Budget Global aktif.
  /// Jumlah seluruh `delta` dijamin 100% sama dengan [getGlobalUnallocatedBalance].
  Future<List<UnallocatedAuditEvent>> getGlobalUnallocatedAuditEvents() async {
    final activeWallets = await getWalletsWithBalances();
    final includedWallets = activeWallets
        .where((w) => w.wallet.includeInTotal && !w.wallet.isArchived)
        .toList();
    final includedWalletIds = includedWallets.map((w) => w.wallet.id).toSet();

    final allPockets = await getActivePockets(includeArchived: true);
    final activePocketIds = allPockets
        .where((p) => !p.pocket.isArchived)
        .map((p) => p.pocket.id)
        .toSet();
    final pocketNames = {
      for (final p in allPockets) p.pocket.id: p.pocket.name,
    };

    final events = <UnallocatedAuditEvent>[];

    // 1. Saldo awal seluruh dompet aktif yang termasuk total saldo
    for (final wb in includedWallets) {
      if (wb.wallet.initialBalance != 0) {
        events.add(
          UnallocatedAuditEvent(
            kind: 'initial',
            title: 'Saldo Awal ${wb.wallet.name}',
            subtitle: 'Modal awal dompet',
            delta: wb.wallet.initialBalance,
            timestamp: 0,
          ),
        );
      }
    }

    // 2. Transaksi yang memengaruhi selisih (Dompet Aktif Included - Pos Global Aktif)
    final txRows = await customSelect('''
      SELECT
        t.id AS t_id, t.type AS t_type, t.amount AS t_amount, t.category_id AS t_category_id,
        t.wallet_id AS t_wallet_id, t.to_wallet_id AS t_to_wallet_id,
        t.pocket_id AS t_pocket_id, t.to_pocket_id AS t_to_pocket_id, t.fee AS t_fee,
        t.note AS t_note, t.item_name AS t_item_name, t.merchant_name AS t_merchant_name,
        t.split_group_id AS t_split_group_id, t.external_ref AS t_external_ref,
        t.occurred_at AS t_occurred_at,
        t.day_key AS t_day_key, t.created_at AS t_created_at, t.updated_at AS t_updated_at,
        t.quantity AS t_quantity, t.unit_price AS t_unit_price, t.attachment_path AS t_attachment_path,
        w.id AS w_id, w.name AS w_name, w.type AS w_type, w.icon AS w_icon,
        w.color AS w_color, w.initial_balance AS w_initial_balance,
        w.include_in_total AS w_include_in_total, w.is_archived AS w_is_archived,
        w.sort_order AS w_sort_order,
        tw.id AS tw_id, tw.name AS tw_name, tw.type AS tw_type, tw.icon AS tw_icon,
        tw.color AS tw_color, tw.initial_balance AS tw_initial_balance,
        tw.include_in_total AS tw_include_in_total, tw.is_archived AS tw_is_archived,
        tw.sort_order AS tw_sort_order,
        c.id AS c_id, c.name AS c_name, c.type AS c_type, c.icon AS c_icon,
        c.color AS c_color, c.sort_order AS c_sort_order, c.is_archived AS c_is_archived,
        pk.name AS pk_name,
        tpk.name AS tpk_name
      FROM transactions t
      INNER JOIN wallets w ON w.id = t.wallet_id
      LEFT JOIN wallets tw ON tw.id = t.to_wallet_id
      LEFT JOIN categories c ON c.id = t.category_id
      LEFT JOIN wallet_pockets pk ON pk.id = t.pocket_id
      LEFT JOIN wallet_pockets tpk ON tpk.id = t.to_pocket_id
      ORDER BY t.occurred_at ASC, t.id ASC
    ''').get();

    // Pasangan debt_offset yang netral pada dompet DAN pos (tx.pocket_id == dp.pocket_id)
    // tidak mengubah Saldo Bebas Global sehingga dilewati agar riwayat audit tetap bersih.
    final neutralOffsetRows = await customSelect('''
      SELECT t.id AS tx_id, dp.id AS dp_id
      FROM transactions t
      INNER JOIN debt_payments dp ON t.external_ref = ('debt_offset:' || dp.id)
      WHERE t.wallet_id = dp.wallet_id
        AND t.amount = dp.amount
        AND ((t.pocket_id IS NULL AND dp.pocket_id IS NULL) OR t.pocket_id = dp.pocket_id)
    ''').get();
    final neutralOffsetTxIds = <int>{
      for (final r in neutralOffsetRows) r.read<int>('tx_id'),
    };
    final neutralOffsetPayIds = <int>{
      for (final r in neutralOffsetRows) r.read<int>('dp_id'),
    };

    for (final row in txRows) {
      final detail = _mapTransactionDetailRow(row);
      final tx = detail.transaction;
      if ((tx.externalRef != null &&
              tx.externalRef!.startsWith('debt_forgive:')) ||
          neutralOffsetTxIds.contains(tx.id)) {
        continue;
      }
      var wDelta = 0;
      var pDelta = 0;

      if (tx.type == 'income') {
        if (includedWalletIds.contains(tx.walletId)) wDelta += tx.amount;
        if (tx.pocketId != null && activePocketIds.contains(tx.pocketId)) {
          pDelta += tx.amount;
        }
      } else if (tx.type == 'expense') {
        if (includedWalletIds.contains(tx.walletId)) wDelta -= tx.amount;
        if (tx.pocketId != null && activePocketIds.contains(tx.pocketId)) {
          pDelta -= tx.amount;
        }
      } else if (tx.type == 'transfer') {
        if (includedWalletIds.contains(tx.walletId)) {
          wDelta -= (tx.amount + tx.fee);
        }
        if (tx.toWalletId != null &&
            includedWalletIds.contains(tx.toWalletId)) {
          wDelta += tx.amount;
        }
        if (tx.pocketId != null && activePocketIds.contains(tx.pocketId)) {
          pDelta -= (tx.amount + tx.fee);
        }
        if (tx.toPocketId != null && activePocketIds.contains(tx.toPocketId)) {
          pDelta += tx.amount;
        }
      }

      final net = wDelta - pDelta;
      if (net == 0) continue;

      if (tx.type == 'expense') {
        final label = (tx.itemName != null && tx.itemName!.trim().isNotEmpty)
            ? tx.itemName!.trim()
            : (tx.merchantName != null && tx.merchantName!.trim().isNotEmpty
                  ? tx.merchantName!.trim()
                  : (detail.category?.name ?? 'Pengeluaran'));
        events.add(
          UnallocatedAuditEvent(
            kind: 'tx_expense',
            title: label,
            subtitle:
                '${detail.wallet.name} • Tanpa Pos Budget${detail.category != null ? ' • ${detail.category!.name}' : ''}',
            delta: net,
            timestamp: tx.occurredAt,
            transactionDetail: detail,
          ),
        );
      } else if (tx.type == 'income') {
        final label = (tx.itemName != null && tx.itemName!.trim().isNotEmpty)
            ? tx.itemName!.trim()
            : (detail.category?.name ?? 'Pemasukan');
        events.add(
          UnallocatedAuditEvent(
            kind: 'tx_income',
            title: label,
            subtitle:
                '${detail.wallet.name} • Masuk Saldo Bebas${detail.category != null ? ' • ${detail.category!.name}' : ''}',
            delta: net,
            timestamp: tx.occurredAt,
            transactionDetail: detail,
          ),
        );
      } else {
        events.add(
          UnallocatedAuditEvent(
            kind: net > 0 ? 'tx_transfer_in' : 'tx_transfer_out',
            title:
                'Transfer ${detail.wallet.name} → ${detail.toWallet?.name ?? "Saku lain"}',
            subtitle: tx.fee > 0 && net == -tx.fee
                ? 'Biaya admin transfer dari Saldo Bebas'
                : 'Selisih transfer antar dompet / pos lama',
            delta: net,
            timestamp: tx.occurredAt,
            transactionDetail: detail,
          ),
        );
      }
    }

    // 3. Alokasi manual dari/ke Saldo Bebas Global
    final allocRows = await (select(
      pocketAllocations,
    )..orderBy([(pa) => OrderingTerm.asc(pa.createdAt)])).get();
    for (final pa in allocRows) {
      final fromActive =
          pa.fromPocketId != null && activePocketIds.contains(pa.fromPocketId);
      final toActive =
          pa.toPocketId != null && activePocketIds.contains(pa.toPocketId);
      final pDelta = (toActive ? pa.amount : 0) - (fromActive ? pa.amount : 0);
      final net = -pDelta;
      if (net == 0) continue;

      if (net < 0) {
        final targetName = pocketNames[pa.toPocketId] ?? 'Pos Budget';
        events.add(
          UnallocatedAuditEvent(
            kind: 'allocation',
            title: 'Alokasi ke $targetName',
            subtitle: pa.note.isNotEmpty
                ? pa.note
                : 'Alokasi dari Saldo Bebas ke pos',
            delta: net,
            timestamp: pa.createdAt,
          ),
        );
      } else {
        final sourceName = pocketNames[pa.fromPocketId] ?? 'Pos Budget';
        events.add(
          UnallocatedAuditEvent(
            kind: 'allocation',
            title: 'Tarik dari $sourceName',
            subtitle: pa.note.isNotEmpty
                ? pa.note
                : 'Dikembalikan ke Saldo Bebas',
            delta: net,
            timestamp: pa.createdAt,
          ),
        );
      }
    }

    // 4. Hutang/Piutang yang langsung memengaruhi Saldo Bebas Global
    final debtRows = await customSelect('''
      SELECT d.direction, d.principal, d.note, d.created_at, d.wallet_id, d.pocket_id, p.name AS person_name
      FROM debts d
      INNER JOIN people p ON p.id = d.person_id
      ORDER BY d.created_at ASC
    ''').get();
    for (final r in debtRows) {
      final dir = r.read<String>('direction');
      final principal = r.read<int>('principal');
      final wId = r.readNullable<int>('wallet_id');
      final pkId = r.readNullable<int>('pocket_id');
      final sign = dir == 'i_owe' ? principal : -principal;
      final wDelta = (wId != null && includedWalletIds.contains(wId))
          ? sign
          : 0;
      final pDelta = (pkId != null && activePocketIds.contains(pkId))
          ? sign
          : 0;
      final net = wDelta - pDelta;
      if (net == 0) continue;

      final person = r.read<String>('person_name');
      final note = r.read<String>('note');
      final isIOwe = dir == 'i_owe';
      events.add(
        UnallocatedAuditEvent(
          kind: 'debt',
          title: isIOwe ? 'Pinjaman dari $person' : 'Piutang ke $person',
          subtitle: note.isNotEmpty
              ? note
              : (isIOwe
                    ? 'Masuk ke Saldo Bebas'
                    : 'Keluar dari Saldo Bebas (talangan/pinjaman)'),
          delta: net,
          timestamp: r.read<int>('created_at'),
        ),
      );
    }

    // 5. Pembayaran cicilan hutang-piutang yang memengaruhi Saldo Bebas Global
    final payRows = await customSelect('''
      SELECT dp.id AS dp_id, dp.amount, dp.paid_at, dp.note, dp.wallet_id, dp.pocket_id, d.direction, p.name AS person_name
      FROM debt_payments dp
      INNER JOIN debts d ON d.id = dp.debt_id
      INNER JOIN people p ON p.id = d.person_id
      WHERE NOT EXISTS (
        SELECT 1 FROM transactions tfx
        WHERE tfx.external_ref = ('debt_forgive:' || dp.id)
      )
      ORDER BY dp.paid_at ASC
    ''').get();
    for (final r in payRows) {
      if (neutralOffsetPayIds.contains(r.read<int>('dp_id'))) continue;
      final dir = r.read<String>('direction');
      final amt = r.read<int>('amount');
      final wId = r.readNullable<int>('wallet_id');
      final pkId = r.readNullable<int>('pocket_id');
      final sign = dir == 'they_owe' ? amt : -amt;
      final wDelta = (wId != null && includedWalletIds.contains(wId))
          ? sign
          : 0;
      final pDelta = (pkId != null && activePocketIds.contains(pkId))
          ? sign
          : 0;
      final net = wDelta - pDelta;
      if (net == 0) continue;

      final person = r.read<String>('person_name');
      final note = r.read<String>('note');
      final isTheyOwe = dir == 'they_owe';
      events.add(
        UnallocatedAuditEvent(
          kind: 'debt_payment',
          title: isTheyOwe
              ? 'Pelunasan dari $person'
              : 'Bayar hutang ke $person',
          subtitle: note.isNotEmpty
              ? note
              : (isTheyOwe
                    ? 'Pelunasan piutang masuk Saldo Bebas'
                    : 'Bayar hutang keluar dari Saldo Bebas'),
          delta: net,
          timestamp: r.read<int>('paid_at'),
        ),
      );
    }

    // 6. Mutasi Dana Titipan yang memengaruhi selisih (Dompet Included - Sisa Titipan)
    final trustRows = await customSelect('''
      SELECT te.entry_type, te.amount, te.wallet_id, te.title, te.note, te.occurred_at,
             tf.title AS fund_title, tf.owner_name AS owner_name
      FROM trust_entries te
      INNER JOIN trust_funds tf ON tf.id = te.trust_fund_id
      ORDER BY te.occurred_at ASC, te.id ASC
    ''').get();
    for (final r in trustRows) {
      final entryType = r.read<String>('entry_type');
      final amt = r.read<int>('amount');
      final wId = r.readNullable<int>('wallet_id');
      final fundTitle = r.read<String>('fund_title');
      final ownerName = r.read<String>('owner_name');
      final title = r.read<String>('title');

      var wDelta = 0;
      var tDelta = 0;
      if (entryType == 'deposit') {
        if (wId != null && includedWalletIds.contains(wId)) wDelta = amt;
        tDelta = amt;
      } else if (entryType == 'spend' ||
          entryType == 'refund' ||
          entryType == 'claim') {
        if (wId != null && includedWalletIds.contains(wId)) wDelta = -amt;
        tDelta = -amt;
      } else if (entryType == 'convert_debt') {
        tDelta = amt;
      }

      final net = wDelta - tDelta;
      if (net == 0) continue;

      events.add(
        UnallocatedAuditEvent(
          kind: 'trust',
          title: entryType == 'convert_debt'
              ? 'Nombok titipan → Piutang $ownerName'
              : 'Titipan: $title',
          subtitle: entryType == 'convert_debt'
              ? 'Selisih nombok "$fundTitle" dialihkan ke Piutang'
              : '$fundTitle ($ownerName)',
          delta: net,
          timestamp: r.read<int>('occurred_at'),
        ),
      );
    }

    // Urutkan kronologis naik untuk menghitung saldo berjalan (running balance)
    events.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    var running = 0;
    final withRunning = <UnallocatedAuditEvent>[];
    for (final e in events) {
      running += e.delta;
      withRunning.add(e.copyWith(runningBalanceAfter: running));
    }

    // Kembalikan terbaru di atas agar penyebab paling baru langsung terlihat
    return withRunning.reversed.toList();
  }

  /// Alias kompatibilitas: di v6+ audit Saldo Bebas bersifat Global lintas semua dompet aktif.
  Future<List<UnallocatedAuditEvent>> getWalletUnallocatedAuditEvents(
    int walletId,
  ) => getGlobalUnallocatedAuditEvents();

  /// Mutasi lengkap (buku besar) seluruh aktivitas yang mengubah total saldo sebuah dompet
  /// lengkap dengan saldo berjalan (running balance) seperti mutasi rekening bank.
  Future<List<WalletLedgerEntry>> getWalletFullLedger(int walletId) async {
    final wallet = await (select(
      wallets,
    )..where((w) => w.id.equals(walletId))).getSingleOrNull();
    if (wallet == null) return const [];

    final entries = <WalletLedgerEntry>[];

    // 1. Saldo awal dompet
    if (wallet.initialBalance != 0) {
      entries.add(
        WalletLedgerEntry(
          kind: 'initial',
          title: 'Saldo Awal ${wallet.name}',
          subtitle: 'Modal awal saat dompet dibuat',
          delta: wallet.initialBalance,
          timestamp: 0,
        ),
      );
    }

    // 2. Seluruh transaksi yang melibatkan dompet ini
    final txRows = await customSelect(
      '''
      SELECT
        t.id AS t_id, t.type AS t_type, t.amount AS t_amount, t.category_id AS t_category_id,
        t.wallet_id AS t_wallet_id, t.to_wallet_id AS t_to_wallet_id,
        t.pocket_id AS t_pocket_id, t.to_pocket_id AS t_to_pocket_id, t.fee AS t_fee,
        t.note AS t_note, t.item_name AS t_item_name, t.merchant_name AS t_merchant_name,
        t.split_group_id AS t_split_group_id, t.external_ref AS t_external_ref,
        t.occurred_at AS t_occurred_at,
        t.day_key AS t_day_key, t.created_at AS t_created_at, t.updated_at AS t_updated_at,
        t.quantity AS t_quantity, t.unit_price AS t_unit_price, t.attachment_path AS t_attachment_path,
        w.id AS w_id, w.name AS w_name, w.type AS w_type, w.icon AS w_icon,
        w.color AS w_color, w.initial_balance AS w_initial_balance,
        w.include_in_total AS w_include_in_total, w.is_archived AS w_is_archived,
        w.sort_order AS w_sort_order,
        tw.id AS tw_id, tw.name AS tw_name, tw.type AS tw_type, tw.icon AS tw_icon,
        tw.color AS tw_color, tw.initial_balance AS tw_initial_balance,
        tw.include_in_total AS tw_include_in_total, tw.is_archived AS tw_is_archived,
        tw.sort_order AS tw_sort_order,
        c.id AS c_id, c.name AS c_name, c.type AS c_type, c.icon AS c_icon,
        c.color AS c_color, c.sort_order AS c_sort_order, c.is_archived AS c_is_archived,
        pk.name AS pk_name,
        tpk.name AS tpk_name
      FROM transactions t
      INNER JOIN wallets w ON w.id = t.wallet_id
      LEFT JOIN wallets tw ON tw.id = t.to_wallet_id
      LEFT JOIN categories c ON c.id = t.category_id
      LEFT JOIN wallet_pockets pk ON pk.id = t.pocket_id
      LEFT JOIN wallet_pockets tpk ON tpk.id = t.to_pocket_id
      WHERE t.wallet_id = ? OR (t.type = 'transfer' AND t.to_wallet_id = ?)
      ORDER BY t.occurred_at ASC, t.id ASC
      ''',
      variables: [Variable.withInt(walletId), Variable.withInt(walletId)],
    ).get();

    for (final row in txRows) {
      final detail = _mapTransactionDetailRow(row);
      final tx = detail.transaction;
      // Klaim sisa dana titipan, ikhlaskan hutang/piutang, & potong silang hanya memindahkan
      // status akuntansi (saldo fisik dompet tetap netral = 0), sehingga dilewati agar mutasi cocok 1:1 dengan bank.
      if (tx.externalRef != null &&
          (tx.externalRef!.startsWith('trust_claim:') ||
              tx.externalRef!.startsWith('debt_forgive:') ||
              tx.externalRef!.startsWith('debt_offset:'))) {
        continue;
      }
      if (tx.type == 'expense' && tx.walletId == walletId) {
        final label = (tx.itemName != null && tx.itemName!.trim().isNotEmpty)
            ? tx.itemName!.trim()
            : (tx.merchantName != null && tx.merchantName!.trim().isNotEmpty
                  ? tx.merchantName!.trim()
                  : (detail.category?.name ?? 'Pengeluaran'));
        final subParts = <String>[
          if (tx.merchantName != null &&
              tx.merchantName!.trim().isNotEmpty &&
              tx.merchantName!.trim().toLowerCase() != label.toLowerCase())
            tx.merchantName!.trim(),
          if (detail.category != null) detail.category!.name,
          if (tx.note.isNotEmpty) tx.note,
        ];
        entries.add(
          WalletLedgerEntry(
            kind: 'expense',
            title: label,
            subtitle: subParts.isEmpty ? 'Pengeluaran' : subParts.join(' • '),
            delta: -tx.amount,
            timestamp: tx.occurredAt,
            pocketName: detail.pocketName,
            transactionDetail: detail,
          ),
        );
      } else if (tx.type == 'income' && tx.walletId == walletId) {
        final label = (tx.itemName != null && tx.itemName!.trim().isNotEmpty)
            ? tx.itemName!.trim()
            : (detail.category?.name ?? 'Pemasukan');
        final subParts = <String>[
          if (tx.merchantName != null && tx.merchantName!.trim().isNotEmpty)
            tx.merchantName!.trim(),
          if (detail.category != null) detail.category!.name,
          if (tx.note.isNotEmpty) tx.note,
        ];
        entries.add(
          WalletLedgerEntry(
            kind: 'income',
            title: label,
            subtitle: subParts.isEmpty ? 'Pemasukan' : subParts.join(' • '),
            delta: tx.amount,
            timestamp: tx.occurredAt,
            pocketName: detail.pocketName,
            transactionDetail: detail,
          ),
        );
      } else if (tx.type == 'transfer') {
        if (tx.walletId == walletId && tx.toWalletId == walletId) {
          // Transfer intra-saku (jika ada fee)
          if (tx.fee > 0) {
            entries.add(
              WalletLedgerEntry(
                kind: 'transfer_out',
                title: 'Biaya admin transfer internal',
                subtitle: tx.note.isNotEmpty ? tx.note : 'Transfer antar pos',
                delta: -tx.fee,
                timestamp: tx.occurredAt,
                pocketName: detail.pocketName,
                transactionDetail: detail,
              ),
            );
          }
        } else if (tx.walletId == walletId) {
          entries.add(
            WalletLedgerEntry(
              kind: 'transfer_out',
              title: 'Transfer ke ${detail.toWallet?.name ?? "Dompet lain"}',
              subtitle: tx.fee > 0
                  ? 'Nominal ${tx.amount} + Admin ${tx.fee}${tx.note.isNotEmpty ? ' • ${tx.note}' : ''}'
                  : (tx.note.isNotEmpty ? tx.note : 'Transfer keluar'),
              delta: -(tx.amount + tx.fee),
              timestamp: tx.occurredAt,
              pocketName: detail.pocketName,
              transactionDetail: detail,
            ),
          );
        } else if (tx.toWalletId == walletId) {
          entries.add(
            WalletLedgerEntry(
              kind: 'transfer_in',
              title: 'Transfer dari ${detail.wallet.name}',
              subtitle: tx.note.isNotEmpty ? tx.note : 'Transfer masuk',
              delta: tx.amount,
              timestamp: tx.occurredAt,
              pocketName: detail.toPocketName,
              transactionDetail: detail,
            ),
          );
        }
      }
    }

    // 3. Hutang/Piutang yang memengaruhi saldo dompet ini
    final debtRows = await customSelect(
      '''
      SELECT d.id AS d_id, d.direction, d.principal, d.note, d.created_at,
             p.name AS person_name, pk.name AS pk_name
      FROM debts d
      INNER JOIN people p ON p.id = d.person_id
      LEFT JOIN wallet_pockets pk ON pk.id = d.pocket_id
      WHERE d.wallet_id = ?
      ORDER BY d.created_at ASC
      ''',
      variables: [Variable.withInt(walletId)],
    ).get();
    for (final r in debtRows) {
      final isIOwe = r.read<String>('direction') == 'i_owe';
      final principal = r.read<int>('principal');
      final person = r.read<String>('person_name');
      final note = r.read<String>('note');
      entries.add(
        WalletLedgerEntry(
          kind: 'debt',
          title: isIOwe ? 'Pinjaman dari $person' : 'Piutang ke $person',
          subtitle: note.isNotEmpty
              ? note
              : (isIOwe ? 'Hutang masuk dompet' : 'Talangan / pinjaman keluar'),
          delta: isIOwe ? principal : -principal,
          timestamp: r.read<int>('created_at'),
          pocketName: r.readNullable<String>('pk_name'),
          debtId: r.read<int>('d_id'),
        ),
      );
    }

    // 4. Pembayaran / pelunasan hutang-piutang yang memakai dompet ini
    final payRows = await customSelect(
      '''
      SELECT dp.debt_id AS d_id, dp.amount, dp.paid_at, dp.note,
             d.direction, p.name AS person_name, pk.name AS pk_name
      FROM debt_payments dp
      INNER JOIN debts d ON d.id = dp.debt_id
      INNER JOIN people p ON p.id = d.person_id
      LEFT JOIN wallet_pockets pk ON pk.id = dp.pocket_id
      WHERE dp.wallet_id = ?
        AND NOT EXISTS (
          SELECT 1 FROM transactions tfx
          WHERE tfx.external_ref IN (
            ('debt_forgive:' || dp.id),
            ('debt_offset:' || dp.id)
          )
        )
      ORDER BY dp.paid_at ASC
      ''',
      variables: [Variable.withInt(walletId)],
    ).get();
    for (final r in payRows) {
      final isTheyOwe = r.read<String>('direction') == 'they_owe';
      final amt = r.read<int>('amount');
      final person = r.read<String>('person_name');
      final note = r.read<String>('note');
      entries.add(
        WalletLedgerEntry(
          kind: 'debt_payment',
          title: isTheyOwe
              ? 'Pelunasan dari $person'
              : 'Bayar hutang ke $person',
          subtitle: note.isNotEmpty
              ? note
              : (isTheyOwe ? 'Pelunasan piutang' : 'Cicilan hutang'),
          delta: isTheyOwe ? amt : -amt,
          timestamp: r.read<int>('paid_at'),
          pocketName: r.readNullable<String>('pk_name'),
          debtId: r.read<int>('d_id'),
        ),
      );
    }

    // 5. Mutasi Dana Titipan yang mengubah saldo fisik dompet ini (deposit, spend, refund)
    final trustRows = await customSelect(
      '''
      SELECT te.trust_fund_id AS tf_id, te.entry_type, te.amount, te.title,
             te.merchant_name, te.note, te.occurred_at,
             tf.title AS fund_title, tf.owner_name AS owner_name
      FROM trust_entries te
      INNER JOIN trust_funds tf ON tf.id = te.trust_fund_id
      WHERE te.wallet_id = ? AND te.entry_type IN ('deposit', 'spend', 'refund')
      ORDER BY te.occurred_at ASC, te.id ASC
      ''',
      variables: [Variable.withInt(walletId)],
    ).get();
    for (final r in trustRows) {
      final entryType = r.read<String>('entry_type');
      final amt = r.read<int>('amount');
      final title = r.read<String>('title');
      final merchant = r.readNullable<String>('merchant_name');
      final note = r.read<String>('note');
      final fundTitle = r.read<String>('fund_title');
      final ownerName = r.read<String>('owner_name');
      final delta = entryType == 'deposit' ? amt : -amt;
      final kindLabel = entryType == 'deposit'
          ? 'Dana titipan masuk'
          : (entryType == 'refund'
                ? 'Kembalikan sisa titipan'
                : 'Pakai dana titipan');
      final subParts = <String>[
        '$kindLabel • $fundTitle ($ownerName)',
        if (merchant != null &&
            merchant.trim().isNotEmpty &&
            merchant.trim().toLowerCase() != title.trim().toLowerCase())
          merchant.trim(),
        if (note.isNotEmpty) note,
      ];
      entries.add(
        WalletLedgerEntry(
          kind: 'trust',
          title: title.isNotEmpty ? title : kindLabel,
          subtitle: subParts.join(' • '),
          delta: delta,
          timestamp: r.read<int>('occurred_at'),
          trustFundId: r.read<int>('tf_id'),
        ),
      );
    }

    entries.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    var running = 0;
    final withRunning = <WalletLedgerEntry>[];
    for (final e in entries) {
      running += e.delta;
      withRunning.add(e.copyWith(runningBalanceAfter: running));
    }

    return withRunning.reversed.toList();
  }

  TransactionDetail _mapTransactionDetailRow(QueryRow r) {
    final tx = Transaction(
      id: r.read<int>('t_id'),
      type: r.read<String>('t_type'),
      amount: r.read<int>('t_amount'),
      categoryId: r.readNullable<int>('t_category_id'),
      walletId: r.read<int>('t_wallet_id'),
      toWalletId: r.readNullable<int>('t_to_wallet_id'),
      pocketId: r.readNullable<int>('t_pocket_id'),
      toPocketId: r.readNullable<int>('t_to_pocket_id'),
      fee: r.read<int>('t_fee'),
      note: r.read<String>('t_note'),
      itemName: r.readNullable<String>('t_item_name'),
      merchantName: r.readNullable<String>('t_merchant_name'),
      splitGroupId: r.readNullable<String>('t_split_group_id'),
      externalRef: r.readNullable<String>('t_external_ref'),
      quantity: r.read<int>('t_quantity'),
      unitPrice: r.readNullable<int>('t_unit_price'),
      attachmentPath: r.readNullable<String>('t_attachment_path'),
      occurredAt: r.read<int>('t_occurred_at'),
      dayKey: r.read<int>('t_day_key'),
      createdAt: r.read<int>('t_created_at'),
      updatedAt: r.read<int>('t_updated_at'),
    );
    final wallet = Wallet(
      id: r.read<int>('w_id'),
      name: r.read<String>('w_name'),
      type: r.read<String>('w_type'),
      icon: r.read<String>('w_icon'),
      color: r.read<int>('w_color'),
      initialBalance: r.read<int>('w_initial_balance'),
      includeInTotal: r.read<bool>('w_include_in_total'),
      isArchived: r.read<bool>('w_is_archived'),
      sortOrder: r.read<int>('w_sort_order'),
    );
    final twId = r.readNullable<int>('tw_id');
    final toWallet = twId == null
        ? null
        : Wallet(
            id: twId,
            name: r.read<String>('tw_name'),
            type: r.read<String>('tw_type'),
            icon: r.read<String>('tw_icon'),
            color: r.read<int>('tw_color'),
            initialBalance: r.read<int>('tw_initial_balance'),
            includeInTotal: r.read<bool>('tw_include_in_total'),
            isArchived: r.read<bool>('tw_is_archived'),
            sortOrder: r.read<int>('tw_sort_order'),
          );
    final cId = r.readNullable<int>('c_id');
    final category = cId == null
        ? null
        : Category(
            id: cId,
            name: r.read<String>('c_name'),
            type: r.read<String>('c_type'),
            icon: r.read<String>('c_icon'),
            color: r.read<int>('c_color'),
            sortOrder: r.read<int>('c_sort_order'),
            isArchived: r.read<bool>('c_is_archived'),
          );
    return TransactionDetail(
      transaction: tx,
      wallet: wallet,
      toWallet: toWallet,
      category: category,
      pocketName: r.readNullable<String>('pk_name'),
      toPocketName: r.readNullable<String>('tpk_name'),
    );
  }

  // -------------------------------------------------------------------------
  // Item Memory (Auto-learn + Autocomplete + Quick Items)
  // -------------------------------------------------------------------------

  Future<void> upsertItemMemory({
    required String displayName,
    required String type,
    required int amount,
    int? unitPrice,
    String? merchantName,
    int? categoryId,
    int? walletId,
    int? pocketId,
    String note = '',
    bool? isPinned,
  }) async {
    final normalized = normalizeItemName(displayName);
    if (normalized.isEmpty) return;
    final formattedDisplay = TextFormatter.toSmartTitleCase(displayName);
    final effectiveMerchant = TextFormatter.toSmartTitleCaseOrNull(
      merchantName,
    );
    final effectiveUnitPrice = unitPrice ?? amount;
    final nowMillis = DateTime.now().toUtc().millisecondsSinceEpoch;

    final existing = await (select(
      itemMemory,
    )..where((m) => m.nameNormalized.equals(normalized))).getSingleOrNull();

    if (existing != null) {
      await (update(itemMemory)..where((m) => m.id.equals(existing.id))).write(
        ItemMemoryCompanion(
          displayName: Value(formattedDisplay),
          type: Value(type),
          lastAmount: Value(amount),
          lastUnitPrice: Value(effectiveUnitPrice),
          lastMerchantName: effectiveMerchant != null
              ? Value(effectiveMerchant)
              : const Value.absent(),
          lastCategoryId: Value(categoryId),
          lastWalletId: Value(walletId),
          lastPocketId: Value(pocketId),
          lastNote: Value(note),
          useCount: Value(existing.useCount + 1),
          lastUsedAt: Value(nowMillis),
          isPinned: isPinned != null ? Value(isPinned) : const Value.absent(),
        ),
      );
    } else {
      await into(itemMemory).insert(
        ItemMemoryCompanion.insert(
          nameNormalized: normalized,
          displayName: formattedDisplay,
          type: type,
          lastAmount: amount,
          lastUnitPrice: Value(effectiveUnitPrice),
          lastMerchantName: Value(effectiveMerchant),
          lastCategoryId: Value(categoryId),
          lastWalletId: Value(walletId),
          lastPocketId: Value(pocketId),
          lastNote: Value(note),
          useCount: const Value(1),
          lastUsedAt: nowMillis,
          isPinned: Value(isPinned ?? false),
        ),
      );
    }
  }

  Future<void> upsertMerchantMemory({
    required String displayMerchant,
    required String type,
    String? itemName,
    required int amount,
    int? categoryId,
    int? walletId,
    int? pocketId,
    String note = '',
  }) async {
    final normalized = normalizeItemName(displayMerchant);
    if (normalized.isEmpty) return;
    final formattedMerchant = TextFormatter.toSmartTitleCase(displayMerchant);
    final effectiveItem = TextFormatter.toSmartTitleCaseOrNull(itemName);
    final nowMillis = DateTime.now().toUtc().millisecondsSinceEpoch;

    final existing = await (select(
      merchantMemory,
    )..where((m) => m.merchantNormalized.equals(normalized))).getSingleOrNull();

    if (existing != null) {
      await (update(
        merchantMemory,
      )..where((m) => m.id.equals(existing.id))).write(
        MerchantMemoryCompanion(
          displayMerchant: Value(formattedMerchant),
          type: Value(type),
          lastItemName: effectiveItem != null
              ? Value(effectiveItem)
              : const Value.absent(),
          lastAmount: Value(amount),
          lastCategoryId: Value(categoryId),
          lastWalletId: Value(walletId),
          lastPocketId: Value(pocketId),
          lastNote: Value(note),
          useCount: Value(existing.useCount + 1),
          lastUsedAt: Value(nowMillis),
        ),
      );
    } else {
      await into(merchantMemory).insert(
        MerchantMemoryCompanion.insert(
          merchantNormalized: normalized,
          displayMerchant: formattedMerchant,
          type: Value(type),
          lastItemName: Value(effectiveItem),
          lastAmount: amount,
          lastCategoryId: Value(categoryId),
          lastWalletId: Value(walletId),
          lastPocketId: Value(pocketId),
          lastNote: Value(note),
          useCount: const Value(1),
          lastUsedAt: nowMillis,
        ),
      );
    }
  }

  Future<List<MerchantMemoryData>> searchMerchantMemory(
    String query, {
    String? type,
    int limit = 8,
  }) async {
    final normalized = normalizeItemName(query);
    final q = select(merchantMemory);
    if (type != null && (type == 'income' || type == 'expense')) {
      q.where((m) => m.type.equals(type));
    }
    if (normalized.isNotEmpty) {
      q.where((m) => m.merchantNormalized.like('%$normalized%'));
    }
    q.orderBy([
      (m) => OrderingTerm.desc(m.useCount),
      (m) => OrderingTerm.desc(m.lastUsedAt),
    ]);
    q.limit(limit);
    return q.get();
  }

  Stream<List<MerchantMemoryData>> watchAllMerchantMemory() {
    return (select(merchantMemory)..orderBy([
          (m) => OrderingTerm.desc(m.useCount),
          (m) => OrderingTerm.desc(m.lastUsedAt),
        ]))
        .watch();
  }

  Future<MerchantMemoryData?> findMerchantMemoryForName(
    String merchantName, {
    String? type,
  }) async {
    final normalized = normalizeItemName(merchantName);
    if (normalized.isEmpty) return null;
    final exactQ = select(merchantMemory)
      ..where((m) => m.merchantNormalized.equals(normalized));
    if (type != null) {
      exactQ.where((m) => m.type.equals(type));
    }
    exactQ.limit(1);
    final exact = await exactQ.getSingleOrNull();
    if (exact != null) return exact;

    final all = await searchMerchantMemory('', type: type, limit: 100);
    for (final m in all) {
      if (m.merchantNormalized.length >= 3 &&
          (normalized.contains(m.merchantNormalized) ||
              m.merchantNormalized.contains(normalized))) {
        return m;
      }
    }
    return null;
  }

  Future<List<ItemMemoryData>> searchItemMemory(
    String query, {
    String? type,
    int limit = 8,
  }) async {
    final normalized = normalizeItemName(query);
    final q = select(itemMemory);
    if (type != null && (type == 'income' || type == 'expense')) {
      q.where((m) => m.type.equals(type));
    }
    if (normalized.isNotEmpty) {
      q.where((m) => m.nameNormalized.like('%$normalized%'));
    }
    q.orderBy([
      (m) => OrderingTerm.desc(m.isPinned),
      (m) => OrderingTerm.desc(m.useCount),
      (m) => OrderingTerm.desc(m.lastUsedAt),
    ]);
    q.limit(limit);
    return q.get();
  }

  Stream<List<ItemMemoryData>> watchQuickItems({int limit = 12}) {
    final q = select(itemMemory)
      ..orderBy([
        (m) => OrderingTerm.desc(m.isPinned),
        (m) => OrderingTerm.desc(m.useCount),
        (m) => OrderingTerm.desc(m.lastUsedAt),
      ])
      ..limit(limit);
    return q.watch();
  }

  Future<void> togglePinItemMemory(int id, bool pinned) async {
    await (update(itemMemory)..where((m) => m.id.equals(id))).write(
      ItemMemoryCompanion(isPinned: Value(pinned)),
    );
  }

  // -------------------------------------------------------------------------
  // Reports & Aggregates (100% SQL)
  // -------------------------------------------------------------------------

  Stream<PeriodSummary> watchPeriodSummary(int startDayKey, int endDayKey) {
    return customSelect(
      '''
      SELECT
        COALESCE(SUM(CASE WHEN type = 'income' THEN amount ELSE 0 END), 0) AS income,
        COALESCE(SUM(CASE WHEN type = 'expense' THEN amount ELSE 0 END), 0)
          + COALESCE(SUM(CASE WHEN type = 'transfer' AND fee > 0 THEN fee ELSE 0 END), 0) AS expense
      FROM transactions
      WHERE day_key >= ? AND day_key <= ?
      ''',
      variables: [Variable.withInt(startDayKey), Variable.withInt(endDayKey)],
      readsFrom: {transactions},
    ).watchSingle().map(
      (r) => PeriodSummary(
        income: r.read<int>('income'),
        expense: r.read<int>('expense'),
      ),
    );
  }

  Stream<List<Transaction>> watchTransactionsForDay(int dayKey) {
    return (select(
      transactions,
    )..where((t) => t.dayKey.equals(dayKey))).watch();
  }

  Future<PeriodSummary> getPeriodSummary(int startDayKey, int endDayKey) async {
    final r = await customSelect(
      '''
      SELECT
        COALESCE(SUM(CASE WHEN type = 'income' THEN amount ELSE 0 END), 0) AS income,
        COALESCE(SUM(CASE WHEN type = 'expense' THEN amount ELSE 0 END), 0)
          + COALESCE(SUM(CASE WHEN type = 'transfer' AND fee > 0 THEN fee ELSE 0 END), 0) AS expense
      FROM transactions
      WHERE day_key >= ? AND day_key <= ?
      ''',
      variables: [Variable.withInt(startDayKey), Variable.withInt(endDayKey)],
    ).getSingle();
    return PeriodSummary(
      income: r.read<int>('income'),
      expense: r.read<int>('expense'),
    );
  }

  /// Breakdown per kategori (termasuk fee transfer dimasukkan ke kategori "Biaya Admin").
  Future<List<CategoryAggregate>> getCategoryBreakdown({
    required int startDayKey,
    required int endDayKey,
    required String type, // 'expense' | 'income'
  }) async {
    final rows = await customSelect(
      '''
      SELECT
        c.id AS cat_id,
        COALESCE(c.name, 'Tanpa Kategori') AS cat_name,
        COALESCE(c.icon, 'other') AS cat_icon,
        COALESCE(c.color, 4284771979) AS cat_color,
        SUM(t.amount) AS total,
        COUNT(*) AS cnt
      FROM transactions t
      LEFT JOIN categories c ON c.id = t.category_id
      WHERE t.type = ? AND t.day_key >= ? AND t.day_key <= ?
      GROUP BY c.id
      ORDER BY total DESC
      ''',
      variables: [
        Variable.withString(type),
        Variable.withInt(startDayKey),
        Variable.withInt(endDayKey),
      ],
    ).get();

    final list = rows
        .map(
          (r) => CategoryAggregate(
            categoryId: r.readNullable<int>('cat_id'),
            categoryName: r.read<String>('cat_name'),
            icon: r.read<String>('cat_icon'),
            color: r.read<int>('cat_color'),
            total: r.read<int>('total'),
            count: r.read<int>('cnt'),
          ),
        )
        .toList();

    // Tambahkan biaya admin transfer ke kategori "Biaya Admin" pada laporan pengeluaran
    if (type == 'expense') {
      final feeRow = await customSelect(
        '''
        SELECT COALESCE(SUM(fee), 0) AS total_fee, COUNT(*) AS cnt
        FROM transactions
        WHERE type = 'transfer' AND fee > 0 AND day_key >= ? AND day_key <= ?
        ''',
        variables: [Variable.withInt(startDayKey), Variable.withInt(endDayKey)],
      ).getSingle();
      final totalFee = feeRow.read<int>('total_fee');
      final feeCount = feeRow.read<int>('cnt');
      if (totalFee > 0) {
        final adminCat =
            await (select(categories)
                  ..where(
                    (c) =>
                        c.name.equals(DefaultSeeds.adminFeeCategoryName) &
                        c.type.equals('expense'),
                  )
                  ..limit(1))
                .getSingleOrNull();
        final existingIdx = list.indexWhere(
          (e) =>
              (adminCat != null && e.categoryId == adminCat.id) ||
              e.categoryName == DefaultSeeds.adminFeeCategoryName,
        );
        if (existingIdx >= 0) {
          final prev = list[existingIdx];
          list[existingIdx] = CategoryAggregate(
            categoryId: prev.categoryId,
            categoryName: prev.categoryName,
            icon: prev.icon,
            color: prev.color,
            total: prev.total + totalFee,
            count: prev.count + feeCount,
          );
        } else {
          list.add(
            CategoryAggregate(
              categoryId: adminCat?.id,
              categoryName: adminCat?.name ?? DefaultSeeds.adminFeeCategoryName,
              icon: adminCat?.icon ?? 'admin_fee',
              color: adminCat?.color ?? 0xFF475569,
              total: totalFee,
              count: feeCount,
            ),
          );
        }
        list.sort((a, b) => b.total.compareTo(a.total));
      }
    }

    return list;
  }

  Future<List<DailyTrendPoint>> getDailyTrend({
    required int startDayKey,
    required int endDayKey,
    int? walletId,
  }) async {
    final walletFilter = walletId == null
        ? ''
        : 'AND (wallet_id = ? OR to_wallet_id = ?)';
    final vars = <Variable>[
      Variable.withInt(startDayKey),
      Variable.withInt(endDayKey),
      if (walletId != null) Variable.withInt(walletId),
      if (walletId != null) Variable.withInt(walletId),
    ];

    final rows = await customSelect('''
      SELECT
        day_key,
        COALESCE(SUM(CASE WHEN type = 'income' THEN amount ELSE 0 END), 0) AS income,
        COALESCE(SUM(CASE WHEN type = 'expense' THEN amount ELSE 0 END), 0)
          + COALESCE(SUM(CASE WHEN type = 'transfer' AND fee > 0 THEN fee ELSE 0 END), 0) AS expense
      FROM transactions
      WHERE day_key >= ? AND day_key <= ? $walletFilter
      GROUP BY day_key
      ORDER BY day_key ASC
      ''', variables: vars).get();

    return rows
        .map(
          (r) => DailyTrendPoint(
            dayKey: r.read<int>('day_key'),
            income: r.read<int>('income'),
            expense: r.read<int>('expense'),
          ),
        )
        .toList();
  }

  Future<int> getCategorySpentInPeriod({
    required int? categoryId,
    required int startDayKey,
    required int endDayKey,
  }) async {
    if (categoryId == null) {
      final summary = await getPeriodSummary(startDayKey, endDayKey);
      return summary.expense;
    }
    final row = await customSelect(
      '''
      SELECT COALESCE(SUM(amount), 0) AS total
      FROM transactions
      WHERE type = 'expense' AND category_id = ? AND day_key >= ? AND day_key <= ?
      ''',
      variables: [
        Variable.withInt(categoryId),
        Variable.withInt(startDayKey),
        Variable.withInt(endDayKey),
      ],
    ).getSingle();
    var total = row.read<int>('total');

    // Jika kategori adalah Biaya Admin, tambahkan transfer fee
    final adminCatId = await findCategoryIdByName(
      DefaultSeeds.adminFeeCategoryName,
      'expense',
    );
    if (adminCatId != null && adminCatId == categoryId) {
      final feeRow = await customSelect(
        '''
        SELECT COALESCE(SUM(fee), 0) AS total_fee
        FROM transactions
        WHERE type = 'transfer' AND fee > 0 AND day_key >= ? AND day_key <= ?
        ''',
        variables: [Variable.withInt(startDayKey), Variable.withInt(endDayKey)],
      ).getSingle();
      total += feeRow.read<int>('total_fee');
    }

    return total;
  }

  /// Ringkasan dana masuk & keluar per Pos Budget Global aktif pada rentang periode tertentu.
  Future<List<PocketInflowSummary>> getPocketInflowSummary({
    required int startMillis,
    required int endMillis,
    required int startDayKey,
    required int endDayKey,
  }) async {
    final activePockets = await getActivePockets();
    if (activePockets.isEmpty) return const [];

    final allocInRows = await customSelect(
      '''
      SELECT to_pocket_id AS pid, COALESCE(SUM(amount), 0) AS total, COUNT(*) AS cnt
      FROM pocket_allocations
      WHERE to_pocket_id IS NOT NULL AND created_at >= ? AND created_at <= ?
      GROUP BY to_pocket_id
      ''',
      variables: [Variable.withInt(startMillis), Variable.withInt(endMillis)],
    ).get();
    final allocInMap = <int, ({int total, int cnt})>{
      for (final r in allocInRows)
        r.read<int>('pid'): (
          total: r.read<int>('total'),
          cnt: r.read<int>('cnt'),
        ),
    };

    final allocOutRows = await customSelect(
      '''
      SELECT from_pocket_id AS pid, COALESCE(SUM(amount), 0) AS total, COUNT(*) AS cnt
      FROM pocket_allocations
      WHERE from_pocket_id IS NOT NULL AND created_at >= ? AND created_at <= ?
      GROUP BY from_pocket_id
      ''',
      variables: [Variable.withInt(startMillis), Variable.withInt(endMillis)],
    ).get();
    final allocOutMap = <int, ({int total, int cnt})>{
      for (final r in allocOutRows)
        r.read<int>('pid'): (
          total: r.read<int>('total'),
          cnt: r.read<int>('cnt'),
        ),
    };

    final directInRows = await customSelect(
      '''
      SELECT pocket_id AS pid, COALESCE(SUM(amount), 0) AS total, COUNT(*) AS cnt
      FROM transactions
      WHERE type = 'income' AND pocket_id IS NOT NULL AND day_key >= ? AND day_key <= ?
      GROUP BY pocket_id
      ''',
      variables: [Variable.withInt(startDayKey), Variable.withInt(endDayKey)],
    ).get();
    final directInMap = <int, ({int total, int cnt})>{
      for (final r in directInRows)
        r.read<int>('pid'): (
          total: r.read<int>('total'),
          cnt: r.read<int>('cnt'),
        ),
    };

    final expenseRows = await customSelect(
      '''
      SELECT pocket_id AS pid, COALESCE(SUM(amount), 0) AS total, COUNT(*) AS cnt
      FROM transactions
      WHERE type = 'expense' AND pocket_id IS NOT NULL AND day_key >= ? AND day_key <= ?
      GROUP BY pocket_id
      ''',
      variables: [Variable.withInt(startDayKey), Variable.withInt(endDayKey)],
    ).get();
    final expenseMap = <int, ({int total, int cnt})>{
      for (final r in expenseRows)
        r.read<int>('pid'): (
          total: r.read<int>('total'),
          cnt: r.read<int>('cnt'),
        ),
    };

    // Saldo awal periode (carry-over sebelum startMillis / startDayKey)
    final openingRows = await customSelect(
      '''
      SELECT
        p.id AS pid,
        COALESCE((SELECT SUM(pa.amount) FROM pocket_allocations pa WHERE pa.to_pocket_id = p.id AND pa.created_at < ?), 0)
        - COALESCE((SELECT SUM(pa.amount) FROM pocket_allocations pa WHERE pa.from_pocket_id = p.id AND pa.created_at < ?), 0)
        + COALESCE((SELECT SUM(t.amount) FROM transactions t WHERE t.pocket_id = p.id AND t.type = 'income' AND t.day_key < ?), 0)
        - COALESCE((SELECT SUM(t.amount) FROM transactions t WHERE t.pocket_id = p.id AND t.type = 'expense' AND t.day_key < ?), 0)
        - COALESCE((SELECT SUM(t.amount + t.fee) FROM transactions t WHERE t.pocket_id = p.id AND t.type = 'transfer' AND t.day_key < ?), 0)
        + COALESCE((SELECT SUM(t.amount) FROM transactions t WHERE t.to_pocket_id = p.id AND t.type = 'transfer' AND t.day_key < ?), 0)
        + COALESCE((SELECT SUM(CASE WHEN d.direction = 'i_owe' THEN d.principal ELSE -d.principal END) FROM debts d WHERE d.pocket_id = p.id AND d.created_at < ?), 0)
        + COALESCE((SELECT SUM(CASE WHEN d.direction = 'they_owe' THEN dp.amount ELSE -dp.amount END) FROM debt_payments dp INNER JOIN debts d ON d.id = dp.debt_id WHERE dp.pocket_id = p.id AND dp.paid_at < ?), 0)
        AS opening_balance
      FROM wallet_pockets p
      WHERE p.is_archived = 0
      ''',
      variables: [
        Variable.withInt(startMillis),
        Variable.withInt(startMillis),
        Variable.withInt(startDayKey),
        Variable.withInt(startDayKey),
        Variable.withInt(startDayKey),
        Variable.withInt(startDayKey),
        Variable.withInt(startMillis),
        Variable.withInt(startMillis),
      ],
    ).get();
    final openingMap = <int, int>{
      for (final r in openingRows)
        r.read<int>('pid'): r.read<int>('opening_balance'),
    };

    final sortOrderById = <int, int>{};
    final result = <PocketInflowSummary>[];
    for (final pwb in activePockets) {
      final p = pwb.pocket;
      sortOrderById[p.id] = p.sortOrder;
      final aIn = allocInMap[p.id];
      final aOut = allocOutMap[p.id];
      final dIn = directInMap[p.id];
      final exp = expenseMap[p.id];
      result.add(
        PocketInflowSummary(
          pocketId: p.id,
          pocketName: p.name,
          icon: p.icon,
          color: p.color,
          allocationIn: aIn?.total ?? 0,
          directIncome: dIn?.total ?? 0,
          allocationOut: aOut?.total ?? 0,
          entryCount: (aIn?.cnt ?? 0) + (aOut?.cnt ?? 0) + (dIn?.cnt ?? 0),
          currentBalance: pwb.balance,
          periodExpense: exp?.total ?? 0,
          expenseCount: exp?.cnt ?? 0,
          openingBalance: openingMap[p.id] ?? 0,
        ),
      );
    }

    result.sort((a, b) {
      final inflowCmp = b.totalInflow.compareTo(a.totalInflow);
      if (inflowCmp != 0) return inflowCmp;
      final orderCmp = (sortOrderById[a.pocketId] ?? 0).compareTo(
        sortOrderById[b.pocketId] ?? 0,
      );
      if (orderCmp != 0) return orderCmp;
      return a.pocketId.compareTo(b.pocketId);
    });
    return result;
  }

  /// Rincian kronologis (terbaru di atas) seluruh aktivitas suatu Pos Budget
  /// pada periode tertentu (alokasi masuk, pindah pos keluar, pemasukan langsung,
  /// dan opsional pengeluaran belanja bila [includeExpenses] = true).
  Future<List<PocketInflowEvent>> getPocketInflowEvents({
    required int pocketId,
    required int startMillis,
    required int endMillis,
    required int startDayKey,
    required int endDayKey,
    bool includeExpenses = false,
  }) async {
    final events = <PocketInflowEvent>[];

    final allocRows = await customSelect(
      '''
      SELECT
        pa.from_pocket_id,
        pa.to_pocket_id,
        pa.amount,
        pa.note,
        pa.created_at,
        fp.name AS from_name,
        tp.name AS to_name
      FROM pocket_allocations pa
      LEFT JOIN wallet_pockets fp ON fp.id = pa.from_pocket_id
      LEFT JOIN wallet_pockets tp ON tp.id = pa.to_pocket_id
      WHERE (pa.to_pocket_id = ? OR pa.from_pocket_id = ?)
        AND pa.created_at >= ?
        AND pa.created_at <= ?
      ORDER BY pa.created_at DESC, pa.id DESC
      ''',
      variables: [
        Variable.withInt(pocketId),
        Variable.withInt(pocketId),
        Variable.withInt(startMillis),
        Variable.withInt(endMillis),
      ],
    ).get();

    for (final r in allocRows) {
      final toId = r.readNullable<int>('to_pocket_id');
      final amount = r.read<int>('amount');
      final note = r.read<String>('note').trim();
      final createdAt = r.read<int>('created_at');
      if (toId == pocketId) {
        final sourceName = r.readNullable<String>('from_name') ?? 'Saldo Bebas';
        events.add(
          PocketInflowEvent(
            kind: 'allocation_in',
            title: 'Dari $sourceName',
            subtitle: note.isNotEmpty ? note : 'Alokasi masuk ke pos',
            amount: amount,
            timestamp: createdAt,
            targetOrSourceName: sourceName,
          ),
        );
      } else {
        final rawToName = r.readNullable<String>('to_name');
        final targetName = rawToName ?? 'Saldo Bebas';
        events.add(
          PocketInflowEvent(
            kind: 'allocation_out',
            title: 'Ke $targetName',
            subtitle: note.isNotEmpty
                ? note
                : (rawToName == null
                      ? 'Tarik ke Saldo Bebas'
                      : 'Pindah ke pos lain'),
            amount: -amount,
            timestamp: createdAt,
            targetOrSourceName: targetName,
          ),
        );
      }
    }

    final incomeRows = await customSelect(
      '''
      SELECT
        t.amount,
        t.item_name,
        t.note,
        t.occurred_at,
        w.name AS wallet_name,
        c.name AS cat_name
      FROM transactions t
      INNER JOIN wallets w ON w.id = t.wallet_id
      LEFT JOIN categories c ON c.id = t.category_id
      WHERE t.type = 'income'
        AND t.pocket_id = ?
        AND t.day_key >= ?
        AND t.day_key <= ?
      ORDER BY t.occurred_at DESC, t.id DESC
      ''',
      variables: [
        Variable.withInt(pocketId),
        Variable.withInt(startDayKey),
        Variable.withInt(endDayKey),
      ],
    ).get();

    for (final r in incomeRows) {
      final amount = r.read<int>('amount');
      final itemName = r.readNullable<String>('item_name')?.trim();
      final catName = r.readNullable<String>('cat_name')?.trim();
      final walletName = r.read<String>('wallet_name').trim();
      final note = r.read<String>('note').trim();
      final title = (itemName != null && itemName.isNotEmpty)
          ? itemName
          : ((catName != null && catName.isNotEmpty)
                ? catName
                : 'Pemasukan Langsung');
      final subParts = <String>[
        if (walletName.isNotEmpty) walletName,
        if (catName != null &&
            catName.isNotEmpty &&
            catName.toLowerCase() != title.toLowerCase())
          catName,
        if (note.isNotEmpty) note,
      ];
      events.add(
        PocketInflowEvent(
          kind: 'direct_income',
          title: title,
          subtitle: subParts.isNotEmpty
              ? subParts.join(' • ')
              : 'Pemasukan langsung ke pos',
          amount: amount,
          timestamp: r.read<int>('occurred_at'),
        ),
      );
    }

    if (includeExpenses) {
      final expenseRows = await customSelect(
        '''
        SELECT
          t.amount,
          t.item_name,
          t.merchant_name,
          t.note,
          t.occurred_at,
          w.name AS wallet_name,
          c.name AS cat_name
        FROM transactions t
        INNER JOIN wallets w ON w.id = t.wallet_id
        LEFT JOIN categories c ON c.id = t.category_id
        WHERE t.type = 'expense'
          AND t.pocket_id = ?
          AND t.day_key >= ?
          AND t.day_key <= ?
        ORDER BY t.occurred_at DESC, t.id DESC
        ''',
        variables: [
          Variable.withInt(pocketId),
          Variable.withInt(startDayKey),
          Variable.withInt(endDayKey),
        ],
      ).get();

      for (final r in expenseRows) {
        final amount = r.read<int>('amount');
        final itemName = r.readNullable<String>('item_name')?.trim();
        final merchantName = r.readNullable<String>('merchant_name')?.trim();
        final catName = r.readNullable<String>('cat_name')?.trim();
        final walletName = r.read<String>('wallet_name').trim();
        final title = (itemName != null && itemName.isNotEmpty)
            ? itemName
            : ((merchantName != null && merchantName.isNotEmpty)
                  ? merchantName
                  : ((catName != null && catName.isNotEmpty)
                        ? catName
                        : 'Belanja'));
        final subParts = <String>[
          if (merchantName != null &&
              merchantName.isNotEmpty &&
              merchantName.toLowerCase() != title.toLowerCase())
            merchantName,
          if (catName != null &&
              catName.isNotEmpty &&
              catName.toLowerCase() != title.toLowerCase())
            catName,
          if (walletName.isNotEmpty) walletName,
        ];
        events.add(
          PocketInflowEvent(
            kind: 'expense',
            title: title,
            subtitle: subParts.isNotEmpty
                ? subParts.join(' • ')
                : 'Belanja dari pos',
            amount: -amount,
            timestamp: r.read<int>('occurred_at'),
          ),
        );
      }
    }

    events.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return events;
  }

  /// Riwayat bulanan dana masuk, keluar, dan neto untuk satu Pos Budget tertentu
  /// lintas daftar periode [periods].
  Future<List<MonthlyPocketInflowPoint>> getPocketMonthlyInflowHistory({
    required int pocketId,
    required List<DatePeriod> periods,
  }) async {
    final points = <MonthlyPocketInflowPoint>[];
    for (final p in periods) {
      final startMillis = DateTime(
        p.start.year,
        p.start.month,
        p.start.day,
      ).toUtc().millisecondsSinceEpoch;
      final endMillis = DateTime(
        p.end.year,
        p.end.month,
        p.end.day,
        23,
        59,
        59,
        999,
      ).toUtc().millisecondsSinceEpoch;

      final row = await customSelect(
        '''
        SELECT
          COALESCE((SELECT SUM(amount) FROM pocket_allocations WHERE to_pocket_id = ? AND created_at >= ? AND created_at <= ?), 0) AS alloc_in,
          COALESCE((SELECT SUM(amount) FROM pocket_allocations WHERE from_pocket_id = ? AND created_at >= ? AND created_at <= ?), 0) AS alloc_out,
          COALESCE((SELECT SUM(amount) FROM transactions WHERE type = 'income' AND pocket_id = ? AND day_key >= ? AND day_key <= ?), 0) AS direct_in
        ''',
        variables: [
          Variable.withInt(pocketId),
          Variable.withInt(startMillis),
          Variable.withInt(endMillis),
          Variable.withInt(pocketId),
          Variable.withInt(startMillis),
          Variable.withInt(endMillis),
          Variable.withInt(pocketId),
          Variable.withInt(p.startDayKey),
          Variable.withInt(p.endDayKey),
        ],
      ).getSingle();

      final allocIn = row.read<int>('alloc_in');
      final allocOut = row.read<int>('alloc_out');
      final directIn = row.read<int>('direct_in');
      final inflow = allocIn + directIn;
      points.add(
        MonthlyPocketInflowPoint(
          label: p.label,
          inflow: inflow,
          outflow: allocOut,
          net: inflow - allocOut,
        ),
      );
    }
    return points;
  }

  // -------------------------------------------------------------------------
  // Debts & People (SQL aggregates)
  // -------------------------------------------------------------------------

  Future<List<DebtWithSummary>> getDebtsWithSummary({
    String? direction,
    String? status,
    int? personId,
  }) => watchDebtsWithSummary(
    direction: direction,
    status: status,
    personId: personId,
  ).first;

  Stream<List<DebtWithSummary>> watchDebtsWithSummary({
    String? direction,
    String? status,
    int? personId,
  }) {
    final conditions = <String>[];
    final vars = <Variable>[];
    if (direction != null) {
      conditions.add('d.direction = ?');
      vars.add(Variable.withString(direction));
    }
    if (status != null) {
      conditions.add('d.status = ?');
      vars.add(Variable.withString(status));
    }
    if (personId != null) {
      conditions.add('d.person_id = ?');
      vars.add(Variable.withInt(personId));
    }
    final whereSql = conditions.isEmpty
        ? ''
        : 'WHERE ${conditions.join(' AND ')}';

    return customSelect(
      '''
      SELECT
        d.id AS d_id, d.person_id AS d_person_id, d.direction AS d_direction,
        d.principal AS d_principal, d.note AS d_note, d.created_at AS d_created_at,
        d.due_date AS d_due_date, d.wallet_id AS d_wallet_id, d.pocket_id AS d_pocket_id,
        d.status AS d_status,
        p.id AS p_id, p.name AS p_name, p.phone AS p_phone, p.note AS p_note,
        w.name AS w_name,
        pk.name AS pk_name,
        COALESCE((SELECT SUM(dp.amount) FROM debt_payments dp WHERE dp.debt_id = d.id), 0) AS paid_total
      FROM debts d
      INNER JOIN people p ON p.id = d.person_id
      LEFT JOIN wallets w ON w.id = d.wallet_id
      LEFT JOIN wallet_pockets pk ON pk.id = d.pocket_id
      $whereSql
      ORDER BY
        CASE WHEN d.status = 'open' THEN 0 ELSE 1 END ASC,
        COALESCE(d.due_date, 9223372036854775807) ASC,
        d.created_at DESC
      ''',
      variables: vars,
      readsFrom: {debts, debtPayments, people, wallets, walletPockets},
    ).watch().map(
      (rows) => rows
          .map(
            (r) => DebtWithSummary(
              debt: Debt(
                id: r.read<int>('d_id'),
                personId: r.read<int>('d_person_id'),
                direction: r.read<String>('d_direction'),
                principal: r.read<int>('d_principal'),
                note: r.read<String>('d_note'),
                createdAt: r.read<int>('d_created_at'),
                dueDate: r.readNullable<int>('d_due_date'),
                walletId: r.readNullable<int>('d_wallet_id'),
                pocketId: r.readNullable<int>('d_pocket_id'),
                status: r.read<String>('d_status'),
              ),
              person: Person(
                id: r.read<int>('p_id'),
                name: r.read<String>('p_name'),
                phone: r.readNullable<String>('p_phone'),
                note: r.read<String>('p_note'),
              ),
              paidTotal: r.read<int>('paid_total'),
              walletName: r.readNullable<String>('w_name'),
              pocketName: r.readNullable<String>('pk_name'),
            ),
          )
          .toList(),
    );
  }

  Stream<List<PersonDebtSummary>> watchPersonDebtSummaries() {
    return customSelect(
      '''
      SELECT
        p.id AS p_id, p.name AS p_name, p.phone AS p_phone, p.note AS p_note,
        COALESCE(SUM(CASE
          WHEN d.direction = 'i_owe' AND d.status = 'open'
          THEN MAX(0, d.principal - COALESCE((SELECT SUM(dp.amount) FROM debt_payments dp WHERE dp.debt_id = d.id), 0))
          ELSE 0
        END), 0) AS i_owe_rem,
        COALESCE(SUM(CASE
          WHEN d.direction = 'they_owe' AND d.status = 'open'
          THEN MAX(0, d.principal - COALESCE((SELECT SUM(dp.amount) FROM debt_payments dp WHERE dp.debt_id = d.id), 0))
          ELSE 0
        END), 0) AS they_owe_rem,
        COALESCE(SUM(CASE WHEN d.status = 'open' THEN 1 ELSE 0 END), 0) AS open_cnt
      FROM people p
      LEFT JOIN debts d ON d.person_id = p.id
      GROUP BY p.id
      ORDER BY open_cnt DESC, p.name ASC
      ''',
      readsFrom: {people, debts, debtPayments},
    ).watch().map(
      (rows) => rows
          .map(
            (r) => PersonDebtSummary(
              person: Person(
                id: r.read<int>('p_id'),
                name: r.read<String>('p_name'),
                phone: r.readNullable<String>('p_phone'),
                note: r.read<String>('p_note'),
              ),
              iOweRemaining: r.read<int>('i_owe_rem'),
              theyOweRemaining: r.read<int>('they_owe_rem'),
              openCount: r.read<int>('open_cnt'),
            ),
          )
          .toList(),
    );
  }

  /// Pantau riwayat pembayaran suatu hutang beserta nama dompet/pos & info transaksi terkait.
  Stream<List<DebtPaymentDetail>> watchDebtPaymentsWithDetails(int debtId) {
    return customSelect(
      '''
      SELECT
        dp.id AS dp_id,
        dp.debt_id AS dp_debt_id,
        dp.amount AS dp_amount,
        dp.paid_at AS dp_paid_at,
        dp.wallet_id AS dp_wallet_id,
        dp.pocket_id AS dp_pocket_id,
        dp.note AS dp_note,
        dp.attachment_path AS dp_attachment_path,
        COALESCE(
          w.name,
          (SELECT w2.name FROM transactions t
           INNER JOIN wallets w2 ON w2.id = t.wallet_id
           WHERE t.external_ref = ('debt_payment:' || dp.id)
           ORDER BY t.id ASC LIMIT 1)
        ) AS w_name,
        COALESCE(
          pk.name,
          (SELECT pk2.name FROM transactions t
           INNER JOIN wallet_pockets pk2 ON pk2.id = t.pocket_id
           WHERE t.external_ref = ('debt_payment:' || dp.id)
           ORDER BY t.id ASC LIMIT 1)
        ) AS pk_name,
        (SELECT COUNT(*) FROM transactions t
         WHERE t.external_ref = ('debt_payment:' || dp.id)) AS linked_tx_cnt,
        (SELECT COUNT(*) FROM transactions t
         WHERE t.external_ref = ('debt_forgive:' || dp.id)) AS forgiven_tx_cnt,
        (SELECT COUNT(*) FROM transactions t
         WHERE t.external_ref = ('debt_offset:' || dp.id)) AS offset_tx_cnt
      FROM debt_payments dp
      LEFT JOIN wallets w ON w.id = dp.wallet_id
      LEFT JOIN wallet_pockets pk ON pk.id = dp.pocket_id
      WHERE dp.debt_id = ?
      ORDER BY dp.paid_at DESC, dp.id DESC
      ''',
      variables: [Variable.withInt(debtId)],
      readsFrom: {debtPayments, wallets, walletPockets, transactions},
    ).watch().map(
      (rows) => rows
          .map(
            (r) => DebtPaymentDetail(
              payment: DebtPayment(
                id: r.read<int>('dp_id'),
                debtId: r.read<int>('dp_debt_id'),
                amount: r.read<int>('dp_amount'),
                paidAt: r.read<int>('dp_paid_at'),
                walletId: r.readNullable<int>('dp_wallet_id'),
                pocketId: r.readNullable<int>('dp_pocket_id'),
                note: r.read<String>('dp_note'),
                attachmentPath: r.readNullable<String>('dp_attachment_path'),
              ),
              walletName: r.readNullable<String>('w_name'),
              pocketName: r.readNullable<String>('pk_name'),
              linkedTxCount: r.read<int>('linked_tx_cnt'),
              forgivenTxCount: r.read<int>('forgiven_tx_cnt'),
              offsetTxCount: r.read<int>('offset_tx_cnt'),
            ),
          )
          .toList(),
    );
  }

  /// Tambah pembayaran cicilan hutang & otomatis ubah status ke 'settled' jika lunas.
  Future<int> addDebtPayment({
    required int debtId,
    required int amount,
    required DateTime paidAt,
    int? walletId,
    int? pocketId,
    String note = '',
    String? attachmentPath,
  }) async {
    final trimmedAttach = attachmentPath?.trim();
    final cleanAttach = (trimmedAttach == null || trimmedAttach.isEmpty)
        ? null
        : trimmedAttach;
    return transaction(() async {
      final paymentId = await into(debtPayments).insert(
        DebtPaymentsCompanion.insert(
          debtId: debtId,
          amount: amount,
          paidAt: paidAt.toUtc().millisecondsSinceEpoch,
          walletId: Value(walletId),
          pocketId: Value(walletId == null ? null : pocketId),
          note: Value(note.trim()),
          attachmentPath: Value(cleanAttach),
        ),
      );
      await _recalculateDebtStatus(debtId);
      return paymentId;
    });
  }

  /// Catat pelunasan hutang (`i_owe`) sekaligus sebagai transaksi Pengeluaran biasa
  /// secara atomik tanpa dobel potong saldo dompet/pos.
  /// - `debt_payments.wallet_id` dikosongkan karena saldo dompet & pos sudah dipotong
  ///   oleh baris `transactions` yang tertaut lewat `external_ref = 'debt_payment:<id>'`.
  Future<int> addDebtPaymentAsExpense({
    required int debtId,
    required int amount,
    required DateTime paidAt,
    required int walletId,
    int? pocketId,
    int? categoryId,
    required String itemName,
    String? merchantName,
    String note = '',
    String? attachmentPath,
  }) async {
    final trimmedAttach = attachmentPath?.trim();
    final cleanAttach = (trimmedAttach == null || trimmedAttach.isEmpty)
        ? null
        : trimmedAttach;
    return transaction(() async {
      final paymentId = await into(debtPayments).insert(
        DebtPaymentsCompanion.insert(
          debtId: debtId,
          amount: amount,
          paidAt: paidAt.toUtc().millisecondsSinceEpoch,
          walletId: const Value(null),
          pocketId: const Value(null),
          note: Value(note.trim()),
          attachmentPath: Value(cleanAttach),
        ),
      );
      await saveTransactionWithMemory(
        type: 'expense',
        amount: amount,
        walletId: walletId,
        pocketId: pocketId,
        categoryId: categoryId,
        itemName: itemName.trim().isEmpty
            ? 'Pelunasan Hutang'
            : TextFormatter.toSmartTitleCase(itemName),
        merchantName: TextFormatter.toSmartTitleCaseOrNull(merchantName),
        note: note.trim(),
        externalRef: 'debt_payment:$paymentId',
        attachmentPath: cleanAttach,
        occurredAt: paidAt,
        updateItemMemory: false,
      );
      await _recalculateDebtStatus(debtId);
      return paymentId;
    });
  }

  /// Ikhlaskan / Anggap Lunas sebuah hutang atau piutang secara atomik:
  /// - Untuk Piutang (`they_owe`) dengan [recordInReport] = true (default Opsi 1):
  ///   mencatat Pengeluaran (mis. kategori Hadiah/Sedekah) di Laporan Pengeluaran
  ///   sambil menjaga saldo fisik dompet & pos budget TETAP NETRAL (0 perubahan):
  ///   `debt_payments` (+amount) + `transactions(expense)` (-amount) = 0!
  /// - Untuk Hutang Saya (`i_owe`) dengan [recordInReport] = false (default):
  ///   menutup sisa hutang sebagai lunas tanpa mengubah dompet maupun laporan.
  ///   Jika [recordInReport] = true: mencatat Pemasukan (mis. Hadiah) dengan pasangan netral.
  Future<({int paymentId, int? transactionId})> forgiveDebt({
    required int debtId,
    int? amount,
    required DateTime occurredAt,
    required bool recordInReport,
    int? categoryId,
    int? fallbackWalletId,
    String note = '',
  }) async {
    return transaction(() async {
      final debt = await (select(
        debts,
      )..where((d) => d.id.equals(debtId))).getSingleOrNull();
      if (debt == null) {
        throw StateError('Catatan hutang/piutang tidak ditemukan');
      }
      final person = await (select(
        people,
      )..where((p) => p.id.equals(debt.personId))).getSingle();
      final paidRow = await customSelect(
        'SELECT COALESCE(SUM(amount), 0) AS paid FROM debt_payments WHERE debt_id = ?',
        variables: [Variable.withInt(debtId)],
      ).getSingle();
      final remaining = (debt.principal - paidRow.read<int>('paid')).clamp(
        0,
        1 << 60,
      );
      final effectiveAmount = amount ?? remaining;
      if (effectiveAmount <= 0) {
        throw ArgumentError('Nominal yang diikhlaskan harus > 0');
      }

      final cleanNote = note.trim().isEmpty
          ? (debt.direction == 'they_owe'
                ? 'Diikhlaskan (piutang dianggap lunas)'
                : 'Dianggap lunas / dibebaskan')
          : (note.trim().toLowerCase().startsWith('diikhlaskan')
                ? note.trim()
                : 'Diikhlaskan: ${note.trim()}');

      if (!recordInReport) {
        final paymentId = await into(debtPayments).insert(
          DebtPaymentsCompanion.insert(
            debtId: debtId,
            amount: effectiveAmount,
            paidAt: occurredAt.toUtc().millisecondsSinceEpoch,
            walletId: const Value(null),
            pocketId: const Value(null),
            note: Value(cleanNote),
          ),
        );
        await _recalculateDebtStatus(debtId);
        return (paymentId: paymentId, transactionId: null);
      }

      // Cari dompet referensi agar pasangan (+dp & -tx atau -dp & +tx) netral 0 pada dompet & pos.
      int? refWalletId = debt.walletId ?? fallbackWalletId;
      if (refWalletId == null) {
        final firstW =
            await (select(wallets)
                  ..where((w) => w.isArchived.equals(false))
                  ..orderBy([(w) => OrderingTerm.asc(w.sortOrder)])
                  ..limit(1))
                .getSingleOrNull();
        refWalletId = firstW?.id;
      }
      if (refWalletId == null) {
        // Tidak ada dompet sama sekali: jatuh ke tutup tanpa transaksi.
        final paymentId = await into(debtPayments).insert(
          DebtPaymentsCompanion.insert(
            debtId: debtId,
            amount: effectiveAmount,
            paidAt: occurredAt.toUtc().millisecondsSinceEpoch,
            walletId: const Value(null),
            pocketId: const Value(null),
            note: Value(cleanNote),
          ),
        );
        await _recalculateDebtStatus(debtId);
        return (paymentId: paymentId, transactionId: null);
      }

      final refPocketId = debt.pocketId;
      final paymentId = await into(debtPayments).insert(
        DebtPaymentsCompanion.insert(
          debtId: debtId,
          amount: effectiveAmount,
          paidAt: occurredAt.toUtc().millisecondsSinceEpoch,
          walletId: Value(refWalletId),
          pocketId: Value(refPocketId),
          note: Value(cleanNote),
        ),
      );

      final isTheyOwe = debt.direction == 'they_owe';
      final txType = isTheyOwe ? 'expense' : 'income';
      final defaultLabel = isTheyOwe
          ? 'Piutang Diikhlaskan (${person.name})'
          : 'Hutang Dibebaskan (${person.name})';

      final txId = await saveTransactionWithMemory(
        type: txType,
        amount: effectiveAmount,
        walletId: refWalletId,
        pocketId: refPocketId,
        categoryId: categoryId,
        itemName: debt.note.trim().isNotEmpty
            ? TextFormatter.toSmartTitleCase(
                '${isTheyOwe ? 'Ikhlaskan' : 'Bebas Hutang'} ${debt.note.trim()}',
              )
            : defaultLabel,
        merchantName: person.name,
        note: cleanNote,
        externalRef: 'debt_forgive:$paymentId',
        occurredAt: occurredAt,
        updateItemMemory: false,
      );

      await _recalculateDebtStatus(debtId);
      return (paymentId: paymentId, transactionId: txId);
    });
  }

  /// Lunasi beberapa catatan hutang/piutang sekaligus dalam 1 transaksi atomik
  /// dengan 1 bukti lampiran foto yang sama (`attachmentPath`):
  /// - Untuk `i_owe` dengan [recordAsExpense] = true (Opsi B):
  ///   setiap item dicatat sebagai baris Pengeluaran dalam 1 grup (`splitGroupId`)
  ///   dengan `itemName` & `categoryId` masing-masing dan foto bukti yang sama,
  ///   sementara `debt_payments.wallet_id = null` sehingga saldo dompet hanya terpotong SEKALI!
  /// - Untuk `they_owe` (atau `i_owe` tanpa catat pengeluaran):
  ///   mencatat `debt_payments` untuk tiap item terpilih dengan dompet, pos, dan foto bukti yang sama.
  Future<({List<int> paymentIds, String? splitGroupId})> batchSettleDebts({
    required List<BatchSettleDebtItemInput> items,
    required DateTime paidAt,
    required int? walletId,
    int? pocketId,
    bool recordAsExpense = true,
    int? defaultCategoryId,
    String note = '',
    String? attachmentPath,
  }) async {
    if (items.isEmpty) {
      throw ArgumentError('Pilih minimal 1 hutang untuk dilunasi');
    }
    final trimmedAttach = attachmentPath?.trim();
    final cleanAttach = (trimmedAttach == null || trimmedAttach.isEmpty)
        ? null
        : trimmedAttach;
    final batchGroupId = 'debt_batch_${DateTime.now().microsecondsSinceEpoch}';

    return transaction(() async {
      final paymentIds = <int>[];
      var createdExpenseGroup = false;
      final paidMillis = paidAt.toUtc().millisecondsSinceEpoch;
      final dayKey = AppDateUtils.toDayKey(paidAt);
      final nowMillis = DateTime.now().toUtc().millisecondsSinceEpoch;

      for (var i = 0; i < items.length; i++) {
        final input = items[i];
        if (input.amount <= 0) continue;
        final debt = await (select(
          debts,
        )..where((d) => d.id.equals(input.debtId))).getSingleOrNull();
        if (debt == null) continue;
        final person = await (select(
          people,
        )..where((p) => p.id.equals(debt.personId))).getSingle();

        final asExpense =
            recordAsExpense && debt.direction == 'i_owe' && walletId != null;

        if (asExpense) {
          final payId = await into(debtPayments).insert(
            DebtPaymentsCompanion.insert(
              debtId: debt.id,
              amount: input.amount,
              paidAt: paidMillis,
              walletId: const Value(null),
              pocketId: const Value(null),
              note: Value(
                note.trim().isEmpty ? 'Pelunasan gabungan' : note.trim(),
              ),
              attachmentPath: Value(cleanAttach),
            ),
          );
          final rawItem = (input.itemName?.trim().isNotEmpty ?? false)
              ? input.itemName!.trim()
              : (debt.note.trim().isNotEmpty
                    ? debt.note.trim()
                    : 'Pelunasan Hutang ke ${person.name}');
          await into(transactions).insert(
            TransactionsCompanion.insert(
              type: 'expense',
              amount: input.amount,
              categoryId: Value(input.categoryId ?? defaultCategoryId),
              walletId: walletId,
              pocketId: Value(pocketId),
              note: Value(note.trim()),
              itemName: Value(TextFormatter.toSmartTitleCase(rawItem)),
              merchantName: Value(TextFormatter.toSmartTitleCase(person.name)),
              splitGroupId: Value(items.length > 1 ? batchGroupId : null),
              externalRef: Value('debt_payment:$payId'),
              attachmentPath: Value(cleanAttach),
              occurredAt: paidMillis,
              dayKey: dayKey,
              createdAt: nowMillis + i,
              updatedAt: nowMillis + i,
            ),
          );
          createdExpenseGroup = items.length > 1;
          paymentIds.add(payId);
        } else {
          final payId = await into(debtPayments).insert(
            DebtPaymentsCompanion.insert(
              debtId: debt.id,
              amount: input.amount,
              paidAt: paidMillis,
              walletId: Value(walletId),
              pocketId: Value(walletId == null ? null : pocketId),
              note: Value(
                note.trim().isEmpty ? 'Pelunasan gabungan' : note.trim(),
              ),
              attachmentPath: Value(cleanAttach),
            ),
          );
          paymentIds.add(payId);
        }

        await _recalculateDebtStatus(debt.id);
      }

      return (
        paymentIds: paymentIds,
        splitGroupId: createdExpenseGroup ? batchGroupId : null,
      );
    });
  }

  /// Potong silang (imbang) Hutang Saya (`i_owe`) dengan Piutang (`they_owe`) milik
  /// satu orang yang sama secara atomik (FIFO tertua dulu):
  /// - Jika [recordIOweAsExpense] = true (default):
  ///   - Sisi `i_owe`: dicatat `debt_payments` tanpa dompet/pos (`walletId = null`, `pocketId = null`).
  ///   - Sisi `they_owe`: dicatat `debt_payments` (`+chunk` pada `refWalletId` & `theyOweDebt.pocketId`)
  ///     berpasangan dengan `transactions(expense)` (`-chunk` pada `refWalletId` & `expensePocketId`,
  ///     `externalRef = 'debt_offset:<theyOwePayId>'`).
  ///   - Perubahan saldo fisik dompet = 0, Laporan Pengeluaran naik `+offsetAmount`!
  /// - Jika [recordIOweAsExpense] = false:
  ///   - Kedua sisi ditutup dengan `debt_payments` tanpa dompet/pos (`walletId = null`, `pocketId = null`).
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
    return transaction(() async {
      final person = await (select(
        people,
      )..where((p) => p.id.equals(personId))).getSingleOrNull();
      if (person == null) {
        throw StateError('Data orang tidak ditemukan');
      }

      final openRows = await customSelect(
        '''
        SELECT
          d.id, d.person_id, d.direction, d.principal, d.note,
          d.created_at, d.due_date, d.wallet_id, d.pocket_id, d.status,
          COALESCE((SELECT SUM(dp.amount) FROM debt_payments dp WHERE dp.debt_id = d.id), 0) AS paid_total
        FROM debts d
        WHERE d.person_id = ? AND d.status = 'open'
        ORDER BY d.created_at ASC, d.id ASC
        ''',
        variables: [Variable.withInt(personId)],
      ).get();

      final iOweFilter = (iOweDebtIds != null && iOweDebtIds.isNotEmpty)
          ? iOweDebtIds.toSet()
          : null;
      final theyOweFilter =
          (theyOweDebtIds != null && theyOweDebtIds.isNotEmpty)
          ? theyOweDebtIds.toSet()
          : null;

      final iOweOpen = <({Debt debt, int remaining})>[];
      final theyOweOpen = <({Debt debt, int remaining})>[];

      for (final r in openRows) {
        final d = Debt(
          id: r.read<int>('id'),
          personId: r.read<int>('person_id'),
          direction: r.read<String>('direction'),
          principal: r.read<int>('principal'),
          note: r.read<String>('note'),
          createdAt: r.read<int>('created_at'),
          dueDate: r.readNullable<int>('due_date'),
          walletId: r.readNullable<int>('wallet_id'),
          pocketId: r.readNullable<int>('pocket_id'),
          status: r.read<String>('status'),
        );
        final paid = r.read<int>('paid_total');
        final remaining = (d.principal - paid).clamp(0, d.principal);
        if (remaining <= 0) continue;

        if (d.direction == 'i_owe') {
          if (iOweFilter == null || iOweFilter.contains(d.id)) {
            iOweOpen.add((debt: d, remaining: remaining));
          }
        } else if (d.direction == 'they_owe') {
          if (theyOweFilter == null || theyOweFilter.contains(d.id)) {
            theyOweOpen.add((debt: d, remaining: remaining));
          }
        }
      }

      var sumIOwe = 0;
      for (final item in iOweOpen) {
        sumIOwe += item.remaining;
      }
      var sumTheyOwe = 0;
      for (final item in theyOweOpen) {
        sumTheyOwe += item.remaining;
      }
      final maxOffset = sumIOwe < sumTheyOwe ? sumIOwe : sumTheyOwe;
      final offsetAmt = amountOverride != null
          ? (amountOverride < maxOffset ? amountOverride : maxOffset)
          : maxOffset;
      if (offsetAmt <= 0) {
        throw ArgumentError('Nominal potong silang harus > 0');
      }

      final occurredMillis = occurredAt.toUtc().millisecondsSinceEpoch;
      final dayKey = AppDateUtils.toDayKey(occurredAt);
      final nowMillis = DateTime.now().toUtc().millisecondsSinceEpoch;
      final trimmedNote = note.trim();
      final iOweNote = trimmedNote.isEmpty
          ? 'Potong silang utang dengan ${person.name}'
          : (trimmedNote.toLowerCase().startsWith('potong silang')
                ? trimmedNote
                : 'Potong silang utang: $trimmedNote');
      final theyOweNote = trimmedNote.isEmpty
          ? 'Potong silang piutang dengan ${person.name}'
          : (trimmedNote.toLowerCase().startsWith('potong silang')
                ? trimmedNote
                : 'Potong silang piutang: $trimmedNote');

      // 1. Alokasikan offsetAmt secara FIFO pada hutang saya (i_owe)
      final iOwePaymentIds = <int>[];
      final iOweNotes = <String>[];
      var remIOwe = offsetAmt;
      for (final item in iOweOpen) {
        if (remIOwe <= 0) break;
        final chunk = item.remaining < remIOwe ? item.remaining : remIOwe;
        final payId = await into(debtPayments).insert(
          DebtPaymentsCompanion.insert(
            debtId: item.debt.id,
            amount: chunk,
            paidAt: occurredMillis,
            walletId: const Value(null),
            pocketId: const Value(null),
            note: Value(iOweNote),
          ),
        );
        iOwePaymentIds.add(payId);
        if (item.debt.note.trim().isNotEmpty) {
          iOweNotes.add(item.debt.note.trim());
        }
        await _recalculateDebtStatus(item.debt.id);
        remIOwe -= chunk;
      }

      // 2. Hitung pecahan FIFO pada piutang (they_owe) terlebih dulu untuk menentukan splitGroupId
      final theyOweChunks = <({Debt debt, int chunk})>[];
      var remTheyOwe = offsetAmt;
      for (final item in theyOweOpen) {
        if (remTheyOwe <= 0) break;
        final chunk = item.remaining < remTheyOwe ? item.remaining : remTheyOwe;
        theyOweChunks.add((debt: item.debt, chunk: chunk));
        remTheyOwe -= chunk;
      }

      Wallet? firstActiveWallet;
      int? effectiveCategoryId;
      if (recordIOweAsExpense) {
        firstActiveWallet =
            await (select(wallets)
                  ..where((w) => w.isArchived.equals(false))
                  ..orderBy([
                    (w) => OrderingTerm.asc(w.sortOrder),
                    (w) => OrderingTerm.asc(w.id),
                  ])
                  ..limit(1))
                .getSingleOrNull();
        effectiveCategoryId =
            categoryId ?? await findCategoryIdByName('Lainnya', 'expense');
      }

      final offsetGroupId =
          'debt_offset_${DateTime.now().microsecondsSinceEpoch}';
      final useSplitGroup = recordIOweAsExpense && theyOweChunks.length > 1;
      final baseExpenseItem = iOweNotes.isNotEmpty
          ? TextFormatter.toSmartTitleCase(iOweNotes.join(', '))
          : 'Potong Silang (${person.name})';

      final theyOwePaymentIds = <int>[];
      final expenseTxIds = <int>[];

      for (var i = 0; i < theyOweChunks.length; i++) {
        final entry = theyOweChunks[i];
        final d = entry.debt;
        final chunk = entry.chunk;

        if (!recordIOweAsExpense) {
          final payId = await into(debtPayments).insert(
            DebtPaymentsCompanion.insert(
              debtId: d.id,
              amount: chunk,
              paidAt: occurredMillis,
              walletId: const Value(null),
              pocketId: const Value(null),
              note: Value(theyOweNote),
            ),
          );
          theyOwePaymentIds.add(payId);
        } else {
          final refWalletId =
              d.walletId ?? fallbackWalletId ?? firstActiveWallet?.id;
          if (refWalletId == null) {
            final payId = await into(debtPayments).insert(
              DebtPaymentsCompanion.insert(
                debtId: d.id,
                amount: chunk,
                paidAt: occurredMillis,
                walletId: const Value(null),
                pocketId: const Value(null),
                note: Value(theyOweNote),
              ),
            );
            theyOwePaymentIds.add(payId);
          } else {
            final payId = await into(debtPayments).insert(
              DebtPaymentsCompanion.insert(
                debtId: d.id,
                amount: chunk,
                paidAt: occurredMillis,
                walletId: Value(refWalletId),
                pocketId: Value(d.pocketId),
                note: Value(theyOweNote),
              ),
            );
            theyOwePaymentIds.add(payId);

            final txId = await into(transactions).insert(
              TransactionsCompanion.insert(
                type: 'expense',
                amount: chunk,
                categoryId: Value(effectiveCategoryId),
                walletId: refWalletId,
                pocketId: Value(expensePocketId),
                note: Value(theyOweNote),
                itemName: Value(baseExpenseItem),
                merchantName: Value(
                  TextFormatter.toSmartTitleCase(person.name),
                ),
                splitGroupId: Value(useSplitGroup ? offsetGroupId : null),
                externalRef: Value('debt_offset:$payId'),
                occurredAt: occurredMillis,
                dayKey: dayKey,
                createdAt: nowMillis + i,
                updatedAt: nowMillis + i,
              ),
            );
            expenseTxIds.add(txId);
          }
        }

        await _recalculateDebtStatus(d.id);
      }

      return DebtOffsetResult(
        offsetAmount: offsetAmt,
        iOwePaymentIds: iOwePaymentIds,
        theyOwePaymentIds: theyOwePaymentIds,
        expenseTxIds: expenseTxIds,
        splitGroupId: useSplitGroup && expenseTxIds.length > 1
            ? offsetGroupId
            : null,
      );
    });
  }

  /// Seragamkan seluruh nama/judul/merchant/orang lama di database ke Smart Title Case
  /// (tanpa mengubah kolom catatan/`note`). Aman dijalankan berulang (idempoten).
  Future<int> normalizeAllExistingNamesToTitleCase() async {
    var updatedCount = 0;

    // 1. Transactions: item_name & merchant_name (note TIDAK diubah)
    final allTx = await select(transactions).get();
    for (final tx in allTx) {
      final newItem = TextFormatter.toSmartTitleCaseOrNull(tx.itemName);
      final newMerchant = TextFormatter.toSmartTitleCaseOrNull(tx.merchantName);
      if (newItem != tx.itemName || newMerchant != tx.merchantName) {
        await (update(transactions)..where((t) => t.id.equals(tx.id))).write(
          TransactionsCompanion(
            itemName: Value(newItem),
            merchantName: Value(newMerchant),
          ),
        );
        updatedCount++;
      }
    }

    // 2. ItemMemory: display_name & last_merchant_name (last_note TIDAK diubah)
    final allItems = await select(itemMemory).get();
    for (final im in allItems) {
      final newDisplay = TextFormatter.toSmartTitleCase(im.displayName);
      final newMerchant = TextFormatter.toSmartTitleCaseOrNull(
        im.lastMerchantName,
      );
      if ((newDisplay.isNotEmpty && newDisplay != im.displayName) ||
          newMerchant != im.lastMerchantName) {
        await (update(itemMemory)..where((m) => m.id.equals(im.id))).write(
          ItemMemoryCompanion(
            displayName: Value(
              newDisplay.isEmpty ? im.displayName : newDisplay,
            ),
            lastMerchantName: Value(newMerchant),
          ),
        );
        updatedCount++;
      }
    }

    // 3. MerchantMemory: display_merchant & last_item_name (last_note TIDAK diubah)
    final allMerchants = await select(merchantMemory).get();
    for (final mm in allMerchants) {
      final newDisplay = TextFormatter.toSmartTitleCase(mm.displayMerchant);
      final newItem = TextFormatter.toSmartTitleCaseOrNull(mm.lastItemName);
      if ((newDisplay.isNotEmpty && newDisplay != mm.displayMerchant) ||
          newItem != mm.lastItemName) {
        await (update(merchantMemory)..where((m) => m.id.equals(mm.id))).write(
          MerchantMemoryCompanion(
            displayMerchant: Value(
              newDisplay.isEmpty ? mm.displayMerchant : newDisplay,
            ),
            lastItemName: Value(newItem),
          ),
        );
        updatedCount++;
      }
    }

    // 4. People: name (note TIDAK diubah)
    final allPeople = await select(people).get();
    for (final p in allPeople) {
      final newName = TextFormatter.toSmartTitleCase(p.name);
      if (newName.isNotEmpty && newName != p.name) {
        await (update(people)..where((row) => row.id.equals(p.id))).write(
          PeopleCompanion(name: Value(newName)),
        );
        updatedCount++;
      }
    }

    // 5. TrustFunds: title & owner_name (note TIDAK diubah)
    final allFunds = await select(trustFunds).get();
    for (final f in allFunds) {
      final newTitle = TextFormatter.toSmartTitleCase(f.title);
      final newOwner = TextFormatter.toSmartTitleCase(f.ownerName);
      if ((newTitle.isNotEmpty && newTitle != f.title) ||
          (newOwner.isNotEmpty && newOwner != f.ownerName)) {
        await (update(trustFunds)..where((row) => row.id.equals(f.id))).write(
          TrustFundsCompanion(
            title: Value(newTitle.isEmpty ? f.title : newTitle),
            ownerName: Value(newOwner.isEmpty ? f.ownerName : newOwner),
          ),
        );
        updatedCount++;
      }
    }

    // 6. TrustEntries: title & merchant_name (note TIDAK diubah)
    final allTrustEntries = await select(trustEntries).get();
    for (final te in allTrustEntries) {
      final newTitle = TextFormatter.toSmartTitleCase(te.title);
      final newMerchant = TextFormatter.toSmartTitleCaseOrNull(te.merchantName);
      if ((newTitle.isNotEmpty && newTitle != te.title) ||
          newMerchant != te.merchantName) {
        await (update(
          trustEntries,
        )..where((row) => row.id.equals(te.id))).write(
          TrustEntriesCompanion(
            title: Value(newTitle.isEmpty ? te.title : newTitle),
            merchantName: Value(newMerchant),
          ),
        );
        updatedCount++;
      }
    }

    // 7. TransactionTemplates & Items: name, merchant_name, item_name (note TIDAK diubah)
    final allTpls = await select(transactionTemplates).get();
    for (final tpl in allTpls) {
      final newName = TextFormatter.toSmartTitleCase(tpl.name);
      final newMerchant = TextFormatter.toSmartTitleCaseOrNull(
        tpl.merchantName,
      );
      if ((newName.isNotEmpty && newName != tpl.name) ||
          newMerchant != tpl.merchantName) {
        await (update(
          transactionTemplates,
        )..where((row) => row.id.equals(tpl.id))).write(
          TransactionTemplatesCompanion(
            name: Value(newName.isEmpty ? tpl.name : newName),
            merchantName: Value(newMerchant),
          ),
        );
        updatedCount++;
      }
    }
    final allTplItems = await select(transactionTemplateItems).get();
    for (final ti in allTplItems) {
      final newName = TextFormatter.toSmartTitleCase(ti.itemName);
      if (newName.isNotEmpty && newName != ti.itemName) {
        await (update(transactionTemplateItems)
              ..where((row) => row.id.equals(ti.id)))
            .write(TransactionTemplateItemsCompanion(itemName: Value(newName)));
        updatedCount++;
      }
    }

    // 8. RecurringRules: title (note TIDAK diubah)
    final allRecurring = await select(recurringRules).get();
    for (final r in allRecurring) {
      final newTitle = TextFormatter.toSmartTitleCase(r.title);
      if (newTitle.isNotEmpty && newTitle != r.title) {
        await (update(recurringRules)..where((row) => row.id.equals(r.id)))
            .write(RecurringRulesCompanion(title: Value(newTitle)));
        updatedCount++;
      }
    }

    // 9. ImportedQrisDrafts: merchant_name
    final allDrafts = await select(importedQrisDrafts).get();
    for (final d in allDrafts) {
      final newMerchant = TextFormatter.toSmartTitleCase(d.merchantName);
      if (newMerchant.isNotEmpty && newMerchant != d.merchantName) {
        await (update(
          importedQrisDrafts,
        )..where((row) => row.id.equals(d.id))).write(
          ImportedQrisDraftsCompanion(merchantName: Value(newMerchant)),
        );
        updatedCount++;
      }
    }

    return updatedCount;
  }

  /// Ubah `external_ref` transaksi (mis. menautkan hasil breakdown/pecah item ke ID cicilan hutang).
  Future<void> retagTransactionExternalRef(String oldRef, String newRef) async {
    await (update(transactions)..where((t) => t.externalRef.equals(oldRef)))
        .write(TransactionsCompanion(externalRef: Value(newRef)));
  }

  /// Lepaskan tautan dompet langsung pada pembayaran hutang lama (agar tidak dobel potong
  /// saat hutang yang sudah dibayar di-breakdown menjadi transaksi biasa / pecahan item).
  Future<int> clearDirectWalletLinksOnDebtPayments(int debtId) async {
    return (update(
      debtPayments,
    )..where((dp) => dp.debtId.equals(debtId) & dp.walletId.isNotNull())).write(
      const DebtPaymentsCompanion(walletId: Value(null), pocketId: Value(null)),
    );
  }

  Future<void> deleteDebtPayment(int paymentId, int debtId) async {
    await transaction(() async {
      await (delete(transactions)..where(
            (t) => t.externalRef.isIn([
              'debt_payment:$paymentId',
              'debt_forgive:$paymentId',
              'debt_offset:$paymentId',
            ]),
          ))
          .go();
      await (delete(debtPayments)..where((dp) => dp.id.equals(paymentId))).go();
      await _recalculateDebtStatus(debtId);
    });
  }

  Future<void> deleteDebtWithLinkedTransactions(int debtId) async {
    await transaction(() async {
      final pays = await (select(
        debtPayments,
      )..where((dp) => dp.debtId.equals(debtId))).get();
      final refs = <String>[
        'debt_breakdown:$debtId',
        for (final p in pays) ...[
          'debt_payment:${p.id}',
          'debt_forgive:${p.id}',
          'debt_offset:${p.id}',
        ],
      ];
      await (delete(transactions)..where((t) => t.externalRef.isIn(refs))).go();
      // Jika piutang berasal dari konversi nombok Dana Titipan, hapus juga entri convert_debt terkait
      final linkedTrustEntries = await (select(
        trustEntries,
      )..where((te) => te.externalRef.equals('debt:$debtId'))).get();
      final affectedFundIds = linkedTrustEntries
          .map((e) => e.trustFundId)
          .toSet();
      if (linkedTrustEntries.isNotEmpty) {
        await (delete(
          trustEntries,
        )..where((te) => te.externalRef.equals('debt:$debtId'))).go();
      }
      await (delete(debts)..where((d) => d.id.equals(debtId))).go();
      for (final fundId in affectedFundIds) {
        final summary = await getTrustFundWithSummary(fundId);
        if (summary != null &&
            summary.fund.status == 'closed' &&
            summary.balance != 0) {
          await (update(trustFunds)..where((f) => f.id.equals(fundId))).write(
            const TrustFundsCompanion(
              status: Value('open'),
              closedAt: Value(null),
            ),
          );
        }
      }
    });
  }

  Future<void> recalculateDebtStatus(int debtId) =>
      _recalculateDebtStatus(debtId);

  Future<void> _recalculateDebtStatus(int debtId) async {
    final debt = await (select(
      debts,
    )..where((d) => d.id.equals(debtId))).getSingleOrNull();
    if (debt == null) return;
    final paidRow = await customSelect(
      'SELECT COALESCE(SUM(amount), 0) AS paid FROM debt_payments WHERE debt_id = ?',
      variables: [Variable.withInt(debtId)],
    ).getSingle();
    final paid = paidRow.read<int>('paid');
    final newStatus = paid >= debt.principal ? 'settled' : 'open';
    if (newStatus != debt.status) {
      await (update(debts)..where((d) => d.id.equals(debtId))).write(
        DebtsCompanion(status: Value(newStatus)),
      );
    }
  }

  Future<Person> findOrCreatePerson(String name, {String? phone}) async {
    final trimmed = TextFormatter.toSmartTitleCase(name);
    final existing = await customSelect(
      'SELECT * FROM people WHERE LOWER(name) = LOWER(?) LIMIT 1',
      variables: [Variable.withString(trimmed)],
    ).getSingleOrNull();
    if (existing != null) {
      return Person(
        id: existing.read<int>('id'),
        name: existing.read<String>('name'),
        phone: existing.readNullable<String>('phone'),
        note: existing.read<String>('note'),
      );
    }
    final id = await into(people).insert(
      PeopleCompanion.insert(
        name: trimmed,
        phone: Value(phone?.trim().isEmpty ?? true ? null : phone!.trim()),
      ),
    );
    return Person(
      id: id,
      name: trimmed,
      phone: phone?.trim().isEmpty ?? true ? null : phone!.trim(),
      note: '',
    );
  }

  // -------------------------------------------------------------------------
  // Dana Titipan (Custodial / Escrow Funds)
  // -------------------------------------------------------------------------

  static const String _trustSummarySql = '''
SELECT
  tf.id,
  tf.title,
  tf.owner_name,
  tf.note,
  tf.icon,
  tf.color,
  tf.status,
  tf.created_at,
  tf.closed_at,
  COALESCE((SELECT SUM(te.amount) FROM trust_entries te WHERE te.trust_fund_id = tf.id AND te.entry_type = 'deposit'), 0) AS deposit_total,
  COALESCE((SELECT SUM(te.amount) FROM trust_entries te WHERE te.trust_fund_id = tf.id AND te.entry_type = 'spend'), 0) AS spend_total,
  COALESCE((SELECT SUM(te.amount) FROM trust_entries te WHERE te.trust_fund_id = tf.id AND te.entry_type = 'refund'), 0) AS refund_total,
  COALESCE((SELECT SUM(te.amount) FROM trust_entries te WHERE te.trust_fund_id = tf.id AND te.entry_type = 'claim'), 0) AS claim_total,
  COALESCE((SELECT SUM(te.amount) FROM trust_entries te WHERE te.trust_fund_id = tf.id AND te.entry_type = 'convert_debt'), 0) AS convert_debt_total,
  COALESCE((SELECT COUNT(*) FROM trust_entries te WHERE te.trust_fund_id = tf.id), 0) AS entry_count
FROM trust_funds tf
''';

  TrustFundWithSummary _mapTrustFundSummaryRow(QueryRow r) {
    final fund = TrustFund(
      id: r.read<int>('id'),
      title: r.read<String>('title'),
      ownerName: r.read<String>('owner_name'),
      note: r.read<String>('note'),
      icon: r.read<String>('icon'),
      color: r.read<int>('color'),
      status: r.read<String>('status'),
      createdAt: r.read<int>('created_at'),
      closedAt: r.readNullable<int>('closed_at'),
    );
    return TrustFundWithSummary(
      fund: fund,
      depositTotal: r.read<int>('deposit_total'),
      spendTotal: r.read<int>('spend_total'),
      refundTotal: r.read<int>('refund_total'),
      claimTotal: r.read<int>('claim_total'),
      convertDebtTotal: r.read<int>('convert_debt_total'),
      entryCount: r.read<int>('entry_count'),
    );
  }

  Stream<List<TrustFundWithSummary>> watchTrustFundsWithSummary({
    bool includeClosed = true,
  }) {
    final whereClause = includeClosed ? '' : "WHERE tf.status = 'open'";
    final sql =
        "$_trustSummarySql $whereClause ORDER BY CASE WHEN tf.status = 'open' THEN 0 ELSE 1 END ASC, tf.created_at DESC, tf.id DESC";
    return customSelect(
      sql,
      readsFrom: {trustFunds, trustEntries},
    ).watch().map((rows) => rows.map(_mapTrustFundSummaryRow).toList());
  }

  Future<List<TrustFundWithSummary>> getTrustFundsWithSummary({
    bool includeClosed = true,
  }) async {
    final whereClause = includeClosed ? '' : "WHERE tf.status = 'open'";
    final sql =
        "$_trustSummarySql $whereClause ORDER BY CASE WHEN tf.status = 'open' THEN 0 ELSE 1 END ASC, tf.created_at DESC, tf.id DESC";
    final rows = await customSelect(sql).get();
    return rows.map(_mapTrustFundSummaryRow).toList();
  }

  Future<TrustFundWithSummary?> getTrustFundWithSummary(int fundId) async {
    final rows = await customSelect(
      '$_trustSummarySql WHERE tf.id = ?',
      variables: [Variable.withInt(fundId)],
    ).get();
    if (rows.isEmpty) return null;
    return _mapTrustFundSummaryRow(rows.first);
  }

  Future<int> getTotalTrustBalance() async {
    final row = await customSelect('''
      SELECT COALESCE(SUM(
        CASE
          WHEN te.entry_type IN ('deposit', 'convert_debt') THEN te.amount
          WHEN te.entry_type IN ('spend', 'refund', 'claim') THEN -te.amount
          ELSE 0
        END
      ), 0) AS total
      FROM trust_entries te
    ''').getSingle();
    return row.read<int>('total');
  }

  Stream<int> watchTotalTrustBalance() {
    return customSelect(
      '''
      SELECT COALESCE(SUM(
        CASE
          WHEN te.entry_type IN ('deposit', 'convert_debt') THEN te.amount
          WHEN te.entry_type IN ('spend', 'refund', 'claim') THEN -te.amount
          ELSE 0
        END
      ), 0) AS total
      FROM trust_entries te
      ''',
      readsFrom: {trustFunds, trustEntries},
    ).watchSingle().map((r) => r.read<int>('total'));
  }

  TrustEntryDetail _mapTrustEntryDetailRow(QueryRow r) {
    final entry = TrustEntry(
      id: r.read<int>('id'),
      trustFundId: r.read<int>('trust_fund_id'),
      entryType: r.read<String>('entry_type'),
      amount: r.read<int>('amount'),
      walletId: r.readNullable<int>('wallet_id'),
      title: r.read<String>('title'),
      merchantName: r.readNullable<String>('merchant_name'),
      note: r.read<String>('note'),
      externalRef: r.readNullable<String>('external_ref'),
      quantity: r.read<int>('quantity'),
      unitPrice: r.readNullable<int>('unit_price'),
      attachmentPath: r.readNullable<String>('attachment_path'),
      occurredAt: r.read<int>('occurred_at'),
      dayKey: r.read<int>('day_key'),
      createdAt: r.read<int>('created_at'),
    );
    return TrustEntryDetail(
      entry: entry,
      walletName: r.readNullable<String>('wallet_name'),
      walletColor: r.readNullable<int>('wallet_color'),
      walletIcon: r.readNullable<String>('wallet_icon'),
    );
  }

  Stream<List<TrustEntryDetail>> watchTrustEntriesForFund(int fundId) {
    return customSelect(
      '''
      SELECT te.*, w.name AS wallet_name, w.color AS wallet_color, w.icon AS wallet_icon
      FROM trust_entries te
      LEFT JOIN wallets w ON w.id = te.wallet_id
      WHERE te.trust_fund_id = ?
      ORDER BY te.occurred_at DESC, te.id DESC
      ''',
      variables: [Variable.withInt(fundId)],
      readsFrom: {trustEntries, wallets},
    ).watch().map((rows) => rows.map(_mapTrustEntryDetailRow).toList());
  }

  Future<List<TrustEntryDetail>> getTrustEntriesForFund(int fundId) async {
    final rows = await customSelect(
      '''
      SELECT te.*, w.name AS wallet_name, w.color AS wallet_color, w.icon AS wallet_icon
      FROM trust_entries te
      LEFT JOIN wallets w ON w.id = te.wallet_id
      WHERE te.trust_fund_id = ?
      ORDER BY te.occurred_at DESC, te.id DESC
      ''',
      variables: [Variable.withInt(fundId)],
    ).get();
    return rows.map(_mapTrustEntryDetailRow).toList();
  }

  Future<int> saveTrustFund({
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
    final cleanTitle = TextFormatter.toSmartTitleCase(title);
    final cleanOwner = TextFormatter.toSmartTitleCase(ownerName);
    if (cleanTitle.isEmpty || cleanOwner.isEmpty) {
      throw ArgumentError('Judul dan nama pemilik dana titipan wajib diisi');
    }
    final nowMillis = DateTime.now().toUtc().millisecondsSinceEpoch;
    return transaction(() async {
      if (id != null) {
        await (update(trustFunds)..where((f) => f.id.equals(id))).write(
          TrustFundsCompanion(
            title: Value(cleanTitle),
            ownerName: Value(cleanOwner),
            note: Value(note.trim()),
            icon: Value(icon),
            color: Value(color),
          ),
        );
        return id;
      }

      final fundId = await into(trustFunds).insert(
        TrustFundsCompanion.insert(
          title: cleanTitle,
          ownerName: cleanOwner,
          note: Value(note.trim()),
          icon: Value(icon),
          color: color,
          createdAt: nowMillis,
        ),
      );

      if (initialDepositAmount != null &&
          initialDepositAmount > 0 &&
          initialWalletId != null) {
        final dt = occurredAt ?? DateTime.now();
        await into(trustEntries).insert(
          TrustEntriesCompanion.insert(
            trustFundId: fundId,
            entryType: 'deposit',
            amount: initialDepositAmount,
            walletId: Value(initialWalletId),
            title: 'Titipan awal dari $cleanOwner',
            note: Value(note.trim()),
            occurredAt: dt.toUtc().millisecondsSinceEpoch,
            dayKey: AppDateUtils.toDayKey(dt),
            createdAt: nowMillis,
          ),
        );
      }

      return fundId;
    });
  }

  Future<int> addTrustEntry({
    required int trustFundId,
    required String entryType, // 'deposit' | 'spend' | 'refund'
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
    if (amount <= 0) {
      throw ArgumentError('Nominal harus > 0');
    }
    if (entryType != 'deposit' &&
        entryType != 'spend' &&
        entryType != 'refund') {
      throw ArgumentError('entryType tidak valid untuk addTrustEntry');
    }
    final nowMillis = DateTime.now().toUtc().millisecondsSinceEpoch;
    final cleanMerchant = TextFormatter.toSmartTitleCaseOrNull(merchantName);
    final safeQty = quantity < 1 ? 1 : quantity;
    final effectiveUnit =
        unitPrice ?? (safeQty > 1 ? (amount ~/ safeQty) : null);
    final trimmedAttachment = attachmentPath?.trim();
    final cleanAttachment =
        (trimmedAttachment == null || trimmedAttachment.isEmpty)
        ? null
        : trimmedAttachment;
    return transaction(() async {
      final entryId = await into(trustEntries).insert(
        TrustEntriesCompanion.insert(
          trustFundId: trustFundId,
          entryType: entryType,
          amount: amount,
          walletId: Value(walletId),
          title: title.trim().isEmpty
              ? (entryType == 'deposit'
                    ? 'Tambah Dana Titipan'
                    : (entryType == 'refund'
                          ? 'Kembalikan Sisa Dana'
                          : 'Pemakaian Dana Titipan'))
              : TextFormatter.toSmartTitleCase(title),
          merchantName: Value(cleanMerchant),
          note: Value(note.trim()),
          externalRef: Value(externalRef),
          quantity: Value(safeQty),
          unitPrice: Value(effectiveUnit),
          attachmentPath: Value(cleanAttachment),
          occurredAt: occurredAt.toUtc().millisecondsSinceEpoch,
          dayKey: AppDateUtils.toDayKey(occurredAt),
          createdAt: nowMillis,
        ),
      );

      final summary = await getTrustFundWithSummary(trustFundId);
      if (summary != null) {
        if (autoCloseIfZero && summary.balance == 0) {
          await (update(
            trustFunds,
          )..where((f) => f.id.equals(trustFundId))).write(
            TrustFundsCompanion(
              status: const Value('closed'),
              closedAt: Value(nowMillis),
            ),
          );
        } else if (summary.fund.status == 'closed' && summary.balance != 0) {
          await (update(
            trustFunds,
          )..where((f) => f.id.equals(trustFundId))).write(
            const TrustFundsCompanion(
              status: Value('open'),
              closedAt: Value(null),
            ),
          );
        }
      }
      return entryId;
    });
  }

  /// Klaim sisa dana titipan menjadi Pemasukan Pribadi pengguna secara atomik:
  /// - Saldo fisik dompet TIDAK berubah (-claim + income = 0) → nol dobel hitung!
  /// - Sisa dana titipan berkurang -amount.
  /// - Tercatat di Laporan Pemasukan Pribadi & menambah Saldo Bebas Global (+amount).
  Future<({int entryId, int transactionId})> claimTrustRemainderAsIncome({
    required int trustFundId,
    required int amount,
    required int walletId,
    int? categoryId,
    String? itemName,
    String note = '',
    required DateTime occurredAt,
    bool autoCloseIfZero = true,
  }) async {
    if (amount <= 0) {
      throw ArgumentError('Nominal klaim harus > 0');
    }
    final nowMillis = DateTime.now().toUtc().millisecondsSinceEpoch;
    final occurredMillis = occurredAt.toUtc().millisecondsSinceEpoch;
    final dayKey = AppDateUtils.toDayKey(occurredAt);

    return transaction(() async {
      final summary = await getTrustFundWithSummary(trustFundId);
      if (summary == null) {
        throw StateError('Dana titipan tidak ditemukan');
      }
      final fund = summary.fund;
      final cleanItem = (itemName?.trim().isNotEmpty ?? false)
          ? TextFormatter.toSmartTitleCase(itemName!)
          : 'Sisa Titipan: ${fund.title}';
      final cleanNote = note.trim().isNotEmpty
          ? note.trim()
          : 'Klaim sisa dana titipan dari ${fund.ownerName}';

      final entryId = await into(trustEntries).insert(
        TrustEntriesCompanion.insert(
          trustFundId: trustFundId,
          entryType: 'claim',
          amount: amount,
          walletId: Value(walletId),
          title: cleanItem,
          note: Value(cleanNote),
          occurredAt: occurredMillis,
          dayKey: dayKey,
          createdAt: nowMillis,
        ),
      );

      final txId = await into(transactions).insert(
        TransactionsCompanion.insert(
          type: 'income',
          amount: amount,
          categoryId: Value(categoryId),
          walletId: walletId,
          pocketId: const Value(null),
          note: Value(cleanNote),
          itemName: Value(cleanItem),
          externalRef: Value('trust_claim:$entryId'),
          occurredAt: occurredMillis,
          dayKey: dayKey,
          createdAt: nowMillis,
          updatedAt: nowMillis,
        ),
      );

      if (autoCloseIfZero) {
        final updated = await getTrustFundWithSummary(trustFundId);
        if (updated != null && updated.balance == 0) {
          await (update(
            trustFunds,
          )..where((f) => f.id.equals(trustFundId))).write(
            TrustFundsCompanion(
              status: const Value('closed'),
              closedAt: Value(nowMillis),
            ),
          );
        }
      }

      return (entryId: entryId, transactionId: txId);
    });
  }

  /// Alihkan kondisi nombok (saldo dana titipan < 0) menjadi Piutang ('they_owe')
  /// kepada pemilik dana tanpa memotong saldo dompet dua kali (walletId = null).
  Future<({int entryId, int debtId})> convertTrustOverdrawToDebt({
    required int trustFundId,
    int? amountOverride,
    String note = '',
    DateTime? occurredAt,
    bool autoCloseIfZero = true,
  }) async {
    final nowMillis = DateTime.now().toUtc().millisecondsSinceEpoch;
    final dt = occurredAt ?? DateTime.now();
    final occurredMillis = dt.toUtc().millisecondsSinceEpoch;
    final dayKey = AppDateUtils.toDayKey(dt);

    return transaction(() async {
      final summary = await getTrustFundWithSummary(trustFundId);
      if (summary == null) {
        throw StateError('Dana titipan tidak ditemukan');
      }
      final nombok =
          amountOverride ?? (summary.balance < 0 ? summary.balance.abs() : 0);
      if (nombok <= 0) {
        throw ArgumentError('Dana titipan tidak dalam kondisi nombok');
      }

      final fund = summary.fund;
      final person = await findOrCreatePerson(fund.ownerName);
      final cleanNote = note.trim().isNotEmpty
          ? note.trim()
          : 'Nombok dana titipan: ${fund.title}';

      final debtId = await into(debts).insert(
        DebtsCompanion.insert(
          personId: person.id,
          direction: 'they_owe',
          principal: nombok,
          note: Value(cleanNote),
          createdAt: occurredMillis,
          walletId: const Value(null),
          pocketId: const Value(null),
          status: const Value('open'),
        ),
      );

      final entryId = await into(trustEntries).insert(
        TrustEntriesCompanion.insert(
          trustFundId: trustFundId,
          entryType: 'convert_debt',
          amount: nombok,
          walletId: const Value(null),
          title: 'Nombok dialihkan ke Piutang (${person.name})',
          note: Value(cleanNote),
          externalRef: Value('debt:$debtId'),
          occurredAt: occurredMillis,
          dayKey: dayKey,
          createdAt: nowMillis,
        ),
      );

      if (autoCloseIfZero) {
        final updated = await getTrustFundWithSummary(trustFundId);
        if (updated != null && updated.balance == 0) {
          await (update(
            trustFunds,
          )..where((f) => f.id.equals(trustFundId))).write(
            TrustFundsCompanion(
              status: const Value('closed'),
              closedAt: Value(nowMillis),
            ),
          );
        }
      }

      return (entryId: entryId, debtId: debtId);
    });
  }

  Future<void> setTrustFundStatus(int fundId, String status) async {
    final nowMillis = DateTime.now().toUtc().millisecondsSinceEpoch;
    await (update(trustFunds)..where((f) => f.id.equals(fundId))).write(
      TrustFundsCompanion(
        status: Value(status),
        closedAt: Value(status == 'closed' ? nowMillis : null),
      ),
    );
  }

  Future<void> deleteTrustEntry(int entryId) async {
    await transaction(() async {
      final entry = await (select(
        trustEntries,
      )..where((te) => te.id.equals(entryId))).getSingleOrNull();
      if (entry == null) return;

      if (entry.entryType == 'claim') {
        await (delete(
          transactions,
        )..where((t) => t.externalRef.equals('trust_claim:$entryId'))).go();
      } else if (entry.entryType == 'convert_debt' &&
          entry.externalRef != null &&
          entry.externalRef!.startsWith('debt:')) {
        final debtId = int.tryParse(
          entry.externalRef!.substring('debt:'.length),
        );
        if (debtId != null) {
          await deleteDebtWithLinkedTransactions(debtId);
        }
      }

      await (delete(trustEntries)..where((te) => te.id.equals(entryId))).go();

      final summary = await getTrustFundWithSummary(entry.trustFundId);
      if (summary != null &&
          summary.fund.status == 'closed' &&
          summary.balance != 0) {
        await (update(
          trustFunds,
        )..where((f) => f.id.equals(entry.trustFundId))).write(
          const TrustFundsCompanion(
            status: Value('open'),
            closedAt: Value(null),
          ),
        );
      }
    });
  }

  Future<void> deleteTrustFund(int fundId) async {
    await transaction(() async {
      final entries = await (select(
        trustEntries,
      )..where((te) => te.trustFundId.equals(fundId))).get();
      final txRefs = <String>[];
      final linkedDebtIds = <int>[];
      for (final e in entries) {
        if (e.entryType == 'claim') {
          txRefs.add('trust_claim:${e.id}');
        } else if (e.entryType == 'convert_debt' &&
            e.externalRef != null &&
            e.externalRef!.startsWith('debt:')) {
          final debtId = int.tryParse(e.externalRef!.substring('debt:'.length));
          if (debtId != null) linkedDebtIds.add(debtId);
        }
      }
      if (txRefs.isNotEmpty) {
        await (delete(
          transactions,
        )..where((t) => t.externalRef.isIn(txRefs))).go();
      }
      for (final debtId in linkedDebtIds) {
        await deleteDebtWithLinkedTransactions(debtId);
      }
      await (delete(trustFunds)..where((f) => f.id.equals(fundId))).go();
    });
  }

  // -------------------------------------------------------------------------
  // Ringkasan Total Hasil Pencarian & Filter Transaksi (SQL Aggregate)
  // -------------------------------------------------------------------------

  Future<FilteredTransactionsSummary> getFilteredTransactionsSummary({
    int? startDayKey,
    int? endDayKey,
    String? type,
    int? categoryId,
    int? walletId,
    String? searchQuery,
  }) async {
    final conditions = <String>[];
    final vars = <Variable>[];

    if (startDayKey != null) {
      conditions.add('t.day_key >= ?');
      vars.add(Variable.withInt(startDayKey));
    }
    if (endDayKey != null) {
      conditions.add('t.day_key <= ?');
      vars.add(Variable.withInt(endDayKey));
    }
    if (type != null && type.isNotEmpty) {
      conditions.add('t.type = ?');
      vars.add(Variable.withString(type));
    }
    if (categoryId != null) {
      conditions.add('t.category_id = ?');
      vars.add(Variable.withInt(categoryId));
    }
    if (walletId != null) {
      conditions.add('(t.wallet_id = ? OR t.to_wallet_id = ?)');
      vars.add(Variable.withInt(walletId));
      vars.add(Variable.withInt(walletId));
    }
    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      final like = '%${searchQuery.trim().toLowerCase()}%';
      conditions.add(
        '(LOWER(COALESCE(t.item_name, \'\')) LIKE ? OR LOWER(COALESCE(t.merchant_name, \'\')) LIKE ? OR LOWER(t.note) LIKE ? OR LOWER(COALESCE(c.name, \'\')) LIKE ? OR LOWER(w.name) LIKE ?)',
      );
      vars.add(Variable.withString(like));
      vars.add(Variable.withString(like));
      vars.add(Variable.withString(like));
      vars.add(Variable.withString(like));
      vars.add(Variable.withString(like));
    }

    final whereSql = conditions.isEmpty
        ? ''
        : 'WHERE ${conditions.join(' AND ')}';

    final row = await customSelect('''
      SELECT
        COUNT(*) AS cnt,
        COALESCE(SUM(CASE WHEN t.quantity > 0 THEN t.quantity ELSE 1 END), 0) AS total_qty,
        COALESCE(SUM(CASE WHEN t.type = 'income' THEN t.amount ELSE 0 END), 0) AS income_total,
        COALESCE(SUM(CASE WHEN t.type = 'expense' THEN t.amount ELSE 0 END), 0) AS expense_total,
        COALESCE(SUM(CASE WHEN t.type = 'transfer' THEN t.amount ELSE 0 END), 0) AS transfer_total,
        COALESCE(SUM(CASE WHEN t.type = 'transfer' THEN t.fee ELSE 0 END), 0) AS fee_total
      FROM transactions t
      INNER JOIN wallets w ON w.id = t.wallet_id
      LEFT JOIN categories c ON c.id = t.category_id
      $whereSql
      ''', variables: vars).getSingle();

    return FilteredTransactionsSummary(
      count: row.read<int>('cnt'),
      totalQuantity: row.read<int>('total_qty'),
      incomeTotal: row.read<int>('income_total'),
      expenseTotal: row.read<int>('expense_total'),
      transferTotal: row.read<int>('transfer_total'),
      feeTotal: row.read<int>('fee_total'),
    );
  }

  // -------------------------------------------------------------------------
  // Analitik Harga & Riwayat per Item
  // -------------------------------------------------------------------------

  Future<List<ItemPriceSummary>> getItemPriceAnalytics({
    String type = 'expense',
    String? searchQuery,
  }) async {
    final rows = await customSelect(
      '''
      SELECT t.item_name, t.merchant_name, t.amount, t.quantity, t.unit_price, t.occurred_at
      FROM transactions t
      WHERE t.type = ? AND t.item_name IS NOT NULL AND TRIM(t.item_name) != ''
      ORDER BY t.occurred_at DESC, t.id DESC
      ''',
      variables: [Variable.withString(type)],
    ).get();

    final query = searchQuery?.trim().toLowerCase() ?? '';
    final grouped = <String, List<QueryRow>>{};
    for (final r in rows) {
      final rawName = r.read<String>('item_name');
      final norm = normalizeItemName(rawName);
      if (norm.isEmpty) continue;
      if (query.isNotEmpty) {
        final merchant = (r.readNullable<String>('merchant_name') ?? '')
            .toLowerCase();
        if (!norm.contains(query) && !merchant.contains(query)) continue;
      }
      grouped.putIfAbsent(norm, () => []).add(r);
    }

    final summaries = <ItemPriceSummary>[];
    for (final entry in grouped.entries) {
      final list = entry.value; // sudah urut terbaru -> terlama
      final first = list.first;
      final displayName = first.read<String>('item_name').trim();
      final lastOccurredAt = first.read<int>('occurred_at');
      final lastMerchant = first.readNullable<String>('merchant_name');

      var totalQty = 0;
      var totalSpent = 0;
      var minUnit = 1 << 60;
      var maxUnit = 0;
      var unitSum = 0;
      int? latestUnit;
      int? previousUnit;

      for (var i = 0; i < list.length; i++) {
        final r = list[i];
        final amt = r.read<int>('amount');
        final rawQty = r.read<int>('quantity');
        final qty = rawQty > 0 ? rawQty : 1;
        final unit = r.readNullable<int>('unit_price') ?? (amt ~/ qty);

        totalQty += qty;
        totalSpent += amt;
        unitSum += unit;
        if (unit < minUnit) minUnit = unit;
        if (unit > maxUnit) maxUnit = unit;
        if (i == 0) {
          latestUnit = unit;
        } else if (i == 1) {
          previousUnit = unit;
        }
      }

      summaries.add(
        ItemPriceSummary(
          normalizedName: entry.key,
          displayName: displayName,
          txCount: list.length,
          totalQty: totalQty,
          totalSpent: totalSpent,
          latestUnitPrice: latestUnit ?? 0,
          previousUnitPrice: previousUnit,
          minUnitPrice: minUnit == (1 << 60) ? 0 : minUnit,
          maxUnitPrice: maxUnit,
          avgUnitPrice: list.isEmpty ? 0 : (unitSum ~/ list.length),
          lastOccurredAt: lastOccurredAt,
          lastMerchantName: lastMerchant,
        ),
      );
    }

    summaries.sort((a, b) {
      final byTotal = b.totalSpent.compareTo(a.totalSpent);
      if (byTotal != 0) return byTotal;
      return b.lastOccurredAt.compareTo(a.lastOccurredAt);
    });
    return summaries;
  }

  Future<
    ({List<ItemPricePoint> history, List<MerchantPriceComparison> merchants})
  >
  getItemPriceHistory(String normalizedName, {String type = 'expense'}) async {
    final normTarget = normalizeItemName(normalizedName);
    final rows = await customSelect(
      '''
      SELECT
        t.id, t.item_name, t.merchant_name, t.amount, t.quantity, t.unit_price,
        t.occurred_at, t.day_key,
        w.name AS wallet_name,
        c.name AS category_name,
        pk.name AS pocket_name
      FROM transactions t
      INNER JOIN wallets w ON w.id = t.wallet_id
      LEFT JOIN categories c ON c.id = t.category_id
      LEFT JOIN wallet_pockets pk ON pk.id = t.pocket_id
      WHERE t.type = ? AND t.item_name IS NOT NULL
      ORDER BY t.occurred_at DESC, t.id DESC
      ''',
      variables: [Variable.withString(type)],
    ).get();

    final history = <ItemPricePoint>[];
    final byMerchant = <String, List<ItemPricePoint>>{};

    for (final r in rows) {
      final rawName = r.read<String>('item_name');
      if (normalizeItemName(rawName) != normTarget) continue;
      final amt = r.read<int>('amount');
      final rawQty = r.read<int>('quantity');
      final qty = rawQty > 0 ? rawQty : 1;
      final unit = r.readNullable<int>('unit_price') ?? (amt ~/ qty);
      final merchant = r.readNullable<String>('merchant_name')?.trim();
      final pt = ItemPricePoint(
        transactionId: r.read<int>('id'),
        occurredAt: r.read<int>('occurred_at'),
        dayKey: r.read<int>('day_key'),
        quantity: qty,
        unitPrice: unit,
        amount: amt,
        merchantName: (merchant == null || merchant.isEmpty) ? null : merchant,
        walletName: r.read<String>('wallet_name'),
        categoryName: r.readNullable<String>('category_name'),
        pocketName: r.readNullable<String>('pocket_name'),
      );
      history.add(pt);
      final mKey = pt.merchantName ?? 'Tanpa Merchant';
      byMerchant.putIfAbsent(mKey, () => []).add(pt);
    }

    final merchants = <MerchantPriceComparison>[];
    for (final e in byMerchant.entries) {
      final pts = e.value;
      var minP = 1 << 60;
      var maxP = 0;
      var sumP = 0;
      var sumQ = 0;
      for (final p in pts) {
        sumP += p.unitPrice;
        sumQ += p.quantity;
        if (p.unitPrice < minP) minP = p.unitPrice;
        if (p.unitPrice > maxP) maxP = p.unitPrice;
      }
      merchants.add(
        MerchantPriceComparison(
          merchantName: e.key,
          txCount: pts.length,
          totalQty: sumQ,
          avgUnitPrice: pts.isEmpty ? 0 : (sumP ~/ pts.length),
          minUnitPrice: minP == (1 << 60) ? 0 : minP,
          maxUnitPrice: maxP,
          latestUnitPrice: pts.first.unitPrice,
        ),
      );
    }
    merchants.sort((a, b) => a.avgUnitPrice.compareTo(b.avgUnitPrice));

    return (history: history, merchants: merchants);
  }

  // -------------------------------------------------------------------------
  // Kalender Pengeluaran / Pemasukan Berfilter (Kategori / Pos Budget / Dompet)
  // -------------------------------------------------------------------------

  Future<Map<int, int>> getDailyHeatmapFiltered({
    required int startDayKey,
    required int endDayKey,
    String type = 'expense',
    int? categoryId,
    int? pocketId,
    int? walletId,
  }) async {
    final conditions = <String>['t.day_key >= ?', 't.day_key <= ?'];
    final vars = <Variable>[
      Variable.withInt(startDayKey),
      Variable.withInt(endDayKey),
    ];

    if (categoryId != null) {
      conditions.add('t.category_id = ?');
      vars.add(Variable.withInt(categoryId));
    }
    if (pocketId != null) {
      conditions.add('t.pocket_id = ?');
      vars.add(Variable.withInt(pocketId));
    }
    if (walletId != null) {
      conditions.add('t.wallet_id = ?');
      vars.add(Variable.withInt(walletId));
    }

    final sumExpr = type == 'income'
        ? "COALESCE(SUM(CASE WHEN t.type = 'income' THEN t.amount ELSE 0 END), 0)"
        : (categoryId != null
              ? "COALESCE(SUM(CASE WHEN t.type = 'expense' THEN t.amount ELSE 0 END), 0)"
              : "COALESCE(SUM(CASE WHEN t.type = 'expense' THEN t.amount WHEN t.type = 'transfer' AND t.fee > 0 THEN t.fee ELSE 0 END), 0)");

    final rows = await customSelect('''
      SELECT t.day_key, $sumExpr AS total
      FROM transactions t
      WHERE ${conditions.join(' AND ')}
      GROUP BY t.day_key
      HAVING total > 0
      ORDER BY t.day_key ASC
      ''', variables: vars).get();

    return {for (final r in rows) r.read<int>('day_key'): r.read<int>('total')};
  }

  Future<List<TransactionDetail>> fetchTransactionsForDayFiltered({
    required int dayKey,
    String? type,
    int? categoryId,
    int? pocketId,
    int? walletId,
  }) async {
    final conditions = <String>['t.day_key = ?'];
    final vars = <Variable>[Variable.withInt(dayKey)];

    if (type == 'income') {
      conditions.add("t.type = 'income'");
    } else if (type == 'expense') {
      if (categoryId != null) {
        conditions.add("t.type = 'expense'");
      } else {
        conditions.add(
          "(t.type = 'expense' OR (t.type = 'transfer' AND t.fee > 0))",
        );
      }
    }
    if (categoryId != null) {
      conditions.add('t.category_id = ?');
      vars.add(Variable.withInt(categoryId));
    }
    if (pocketId != null) {
      conditions.add('t.pocket_id = ?');
      vars.add(Variable.withInt(pocketId));
    }
    if (walletId != null) {
      conditions.add('t.wallet_id = ?');
      vars.add(Variable.withInt(walletId));
    }

    final rows = await customSelect('''
      SELECT
        t.id AS t_id, t.type AS t_type, t.amount AS t_amount, t.category_id AS t_category_id,
        t.wallet_id AS t_wallet_id, t.to_wallet_id AS t_to_wallet_id,
        t.pocket_id AS t_pocket_id, t.to_pocket_id AS t_to_pocket_id, t.fee AS t_fee,
        t.note AS t_note, t.item_name AS t_item_name, t.merchant_name AS t_merchant_name,
        t.split_group_id AS t_split_group_id, t.external_ref AS t_external_ref,
        t.occurred_at AS t_occurred_at,
        t.day_key AS t_day_key, t.created_at AS t_created_at, t.updated_at AS t_updated_at,
        t.quantity AS t_quantity, t.unit_price AS t_unit_price, t.attachment_path AS t_attachment_path,
        w.id AS w_id, w.name AS w_name, w.type AS w_type, w.icon AS w_icon,
        w.color AS w_color, w.initial_balance AS w_initial_balance,
        w.include_in_total AS w_include_in_total, w.is_archived AS w_is_archived,
        w.sort_order AS w_sort_order,
        tw.id AS tw_id, tw.name AS tw_name, tw.type AS tw_type, tw.icon AS tw_icon,
        tw.color AS tw_color, tw.initial_balance AS tw_initial_balance,
        tw.include_in_total AS tw_include_in_total, tw.is_archived AS tw_is_archived,
        tw.sort_order AS tw_sort_order,
        c.id AS c_id, c.name AS c_name, c.type AS c_type, c.icon AS c_icon,
        c.color AS c_color, c.sort_order AS c_sort_order, c.is_archived AS c_is_archived,
        pk.name AS pk_name,
        tpk.name AS tpk_name
      FROM transactions t
      INNER JOIN wallets w ON w.id = t.wallet_id
      LEFT JOIN wallets tw ON tw.id = t.to_wallet_id
      LEFT JOIN categories c ON c.id = t.category_id
      LEFT JOIN wallet_pockets pk ON pk.id = t.pocket_id
      LEFT JOIN wallet_pockets tpk ON tpk.id = t.to_pocket_id
      WHERE ${conditions.join(' AND ')}
      ORDER BY t.occurred_at DESC, t.id DESC
      ''', variables: vars).get();

    return rows.map(_mapTransactionDetailRow).toList();
  }

  // -------------------------------------------------------------------------
  // Template / Paket Transaksi Multi-Item
  // -------------------------------------------------------------------------

  Stream<List<TransactionTemplateWithItems>> watchTransactionTemplates() {
    return customSelect(
      'SELECT id FROM transaction_templates ORDER BY use_count DESC, COALESCE(last_used_at, created_at) DESC',
      readsFrom: {transactionTemplates, transactionTemplateItems},
    ).watch().asyncMap((_) => getTransactionTemplatesWithItems());
  }

  Future<List<TransactionTemplateWithItems>>
  getTransactionTemplatesWithItems() async {
    final tpls =
        await (select(transactionTemplates)..orderBy([
              (t) => OrderingTerm.desc(t.useCount),
              (t) => OrderingTerm.desc(t.createdAt),
            ]))
            .get();
    if (tpls.isEmpty) return const [];
    final allItems =
        await (select(transactionTemplateItems)..orderBy([
              (i) => OrderingTerm.asc(i.sortOrder),
              (i) => OrderingTerm.asc(i.id),
            ]))
            .get();
    final itemsByTpl = <int, List<TransactionTemplateItem>>{};
    for (final it in allItems) {
      itemsByTpl.putIfAbsent(it.templateId, () => []).add(it);
    }
    return [
      for (final tpl in tpls)
        TransactionTemplateWithItems(
          template: tpl,
          items: itemsByTpl[tpl.id] ?? const [],
        ),
    ];
  }

  Future<int> saveTransactionTemplate({
    int? id,
    required String name,
    String type = 'expense',
    String? merchantName,
    int? defaultWalletId,
    String note = '',
    required List<TemplateItemInput> items,
  }) async {
    final cleanName = TextFormatter.toSmartTitleCase(name);
    if (cleanName.isEmpty) {
      throw ArgumentError('Nama paket transaksi wajib diisi');
    }
    if (items.isEmpty) {
      throw ArgumentError('Minimal harus ada 1 item dalam paket');
    }
    final effectiveMerchant = TextFormatter.toSmartTitleCaseOrNull(
      merchantName,
    );
    final nowMillis = DateTime.now().toUtc().millisecondsSinceEpoch;

    return transaction(() async {
      late int tplId;
      if (id != null) {
        await (update(
          transactionTemplates,
        )..where((t) => t.id.equals(id))).write(
          TransactionTemplatesCompanion(
            name: Value(cleanName),
            type: Value(type),
            merchantName: Value(effectiveMerchant),
            defaultWalletId: Value(defaultWalletId),
            note: Value(note.trim()),
          ),
        );
        await (delete(
          transactionTemplateItems,
        )..where((i) => i.templateId.equals(id))).go();
        tplId = id;
      } else {
        tplId = await into(transactionTemplates).insert(
          TransactionTemplatesCompanion.insert(
            name: cleanName,
            type: Value(type),
            merchantName: Value(effectiveMerchant),
            defaultWalletId: Value(defaultWalletId),
            note: Value(note.trim()),
            createdAt: nowMillis,
          ),
        );
      }

      for (var i = 0; i < items.length; i++) {
        final it = items[i];
        final qty = it.quantity < 1 ? 1 : it.quantity;
        await into(transactionTemplateItems).insert(
          TransactionTemplateItemsCompanion.insert(
            templateId: tplId,
            itemName: TextFormatter.toSmartTitleCase(it.itemName),
            quantity: Value(qty),
            unitPrice: it.unitPrice,
            amount: it.amount > 0 ? it.amount : it.unitPrice * qty,
            categoryId: Value(it.categoryId),
            pocketId: Value(it.pocketId),
            note: Value(it.note.trim()),
            sortOrder: Value(i),
          ),
        );
      }

      return tplId;
    });
  }

  /// Terapkan Paket Transaksi Multi-Item ke riwayat transaksi secara atomik.
  /// Jika [overrideItems] diisi (mis. hasil penyesuaian sekali pakai karena diskon/GoPay Coins/ongkir),
  /// item tersebut yang disimpan tanpa mengubah isi paket permanen di database.
  Future<String> applyTransactionTemplate({
    required int templateId,
    required int walletId,
    DateTime? occurredAt,
    String? attachmentPath,
    String? externalRef,
    String? merchantNameOverride,
    List<TemplateItemInput>? overrideItems,
  }) async {
    final tpl = await (select(
      transactionTemplates,
    )..where((t) => t.id.equals(templateId))).getSingleOrNull();
    if (tpl == null) {
      throw StateError('Paket transaksi tidak ditemukan');
    }

    final components = <SplitComponentInput>[];
    if (overrideItems != null && overrideItems.isNotEmpty) {
      for (final it in overrideItems) {
        if (it.amount <= 0) continue;
        components.add(
          SplitComponentInput(
            itemName: it.itemName,
            quantity: it.quantity,
            unitPrice: it.unitPrice,
            amount: it.amount,
            categoryId: it.categoryId,
            pocketId: it.pocketId,
            note: it.note.isNotEmpty ? it.note : tpl.note,
          ),
        );
      }
    } else {
      final items =
          await (select(transactionTemplateItems)
                ..where((i) => i.templateId.equals(templateId))
                ..orderBy([
                  (i) => OrderingTerm.asc(i.sortOrder),
                  (i) => OrderingTerm.asc(i.id),
                ]))
              .get();
      for (final it in items) {
        components.add(
          SplitComponentInput(
            itemName: it.itemName,
            quantity: it.quantity,
            unitPrice: it.unitPrice,
            amount: it.amount,
            categoryId: it.categoryId,
            pocketId: it.pocketId,
            note: it.note.isNotEmpty ? it.note : tpl.note,
          ),
        );
      }
    }

    if (components.isEmpty) {
      throw StateError('Paket transaksi tidak memiliki item');
    }

    final dt = occurredAt ?? DateTime.now();
    final nowMillis = DateTime.now().toUtc().millisecondsSinceEpoch;
    final effectiveMerchant =
        (merchantNameOverride != null && merchantNameOverride.trim().isNotEmpty)
        ? merchantNameOverride.trim()
        : tpl.merchantName;

    return transaction(() async {
      final groupId = await saveSplitTransactions(
        type: tpl.type,
        walletId: walletId,
        occurredAt: dt,
        merchantName: effectiveMerchant,
        attachmentPath: attachmentPath,
        externalRef: externalRef,
        components: components,
      );

      await (update(
        transactionTemplates,
      )..where((t) => t.id.equals(templateId))).write(
        TransactionTemplatesCompanion(
          useCount: Value(tpl.useCount + 1),
          lastUsedAt: Value(nowMillis),
        ),
      );
      return groupId;
    });
  }

  /// Tandai paket transaksi telah digunakan (saat dimuat ke Pecah Item, Split Bill, Hutang, dll).
  Future<void> markTemplateUsed(int templateId) async {
    final tpl = await (select(
      transactionTemplates,
    )..where((t) => t.id.equals(templateId))).getSingleOrNull();
    if (tpl == null) return;
    await (update(
      transactionTemplates,
    )..where((t) => t.id.equals(templateId))).write(
      TransactionTemplatesCompanion(
        useCount: Value(tpl.useCount + 1),
        lastUsedAt: Value(DateTime.now().toUtc().millisecondsSinceEpoch),
      ),
    );
  }

  /// Terapkan seluruh item Paket Transaksi sebagai catatan pemakaian (`spend`) pada Dana Titipan
  /// secara atomik (tetap memotong saldo fisik dompet & dana titipan tanpa menyentuh laporan pribadi).
  /// Jika [overrideItems] diisi (hasil penyesuaian sekali pakai), item tersebut yang disimpan
  /// tanpa mengubah paket permanen di database.
  Future<List<int>> applyTemplateToTrustFund({
    required int templateId,
    required int trustFundId,
    required int walletId,
    DateTime? occurredAt,
    String? attachmentPath,
    String? externalRef,
    String note = '',
    List<TemplateItemInput>? overrideItems,
  }) async {
    final tpl = await (select(
      transactionTemplates,
    )..where((t) => t.id.equals(templateId))).getSingleOrNull();
    if (tpl == null) {
      throw StateError('Paket transaksi tidak ditemukan');
    }

    final effectiveItems = <TemplateItemInput>[];
    if (overrideItems != null && overrideItems.isNotEmpty) {
      for (final it in overrideItems) {
        if (it.amount > 0) effectiveItems.add(it);
      }
    } else {
      final dbItems =
          await (select(transactionTemplateItems)
                ..where((i) => i.templateId.equals(templateId))
                ..orderBy([
                  (i) => OrderingTerm.asc(i.sortOrder),
                  (i) => OrderingTerm.asc(i.id),
                ]))
              .get();
      for (final it in dbItems) {
        effectiveItems.add(
          TemplateItemInput(
            itemName: it.itemName,
            quantity: it.quantity,
            unitPrice: it.unitPrice,
            amount: it.amount,
            categoryId: it.categoryId,
            pocketId: it.pocketId,
            note: it.note,
          ),
        );
      }
    }
    if (effectiveItems.isEmpty) {
      throw StateError('Paket transaksi tidak memiliki item');
    }

    final dt = occurredAt ?? DateTime.now();
    final nowMillis = DateTime.now().toUtc().millisecondsSinceEpoch;
    final cleanExtraNote = note.trim();

    return transaction(() async {
      final entryIds = <int>[];
      for (final it in effectiveItems) {
        final itemNote = it.note.isNotEmpty
            ? it.note
            : (cleanExtraNote.isNotEmpty ? cleanExtraNote : tpl.note);
        final entryId = await addTrustEntry(
          trustFundId: trustFundId,
          entryType: 'spend',
          amount: it.amount,
          walletId: walletId,
          title: it.itemName,
          merchantName: tpl.merchantName,
          note: itemNote,
          externalRef: externalRef,
          quantity: it.quantity,
          unitPrice: it.unitPrice,
          attachmentPath: attachmentPath,
          occurredAt: dt,
        );
        entryIds.add(entryId);
      }

      await (update(
        transactionTemplates,
      )..where((t) => t.id.equals(templateId))).write(
        TransactionTemplatesCompanion(
          useCount: Value(tpl.useCount + 1),
          lastUsedAt: Value(nowMillis),
        ),
      );
      return entryIds;
    });
  }

  /// Buat catatan Hutang/Piutang dari sebuah Paket Transaksi:
  /// - Jika [splitPerItem] = true: membuat 1 catatan hutang per item paket (agar nanti bisa dilunasi
  ///   sebagian sekaligus lewat fitur Bayar Sekaligus).
  /// - Jika [splitPerItem] = false: membuat 1 catatan hutang gabungan dengan rincian item pada catatan.
  /// - Jika [overrideItems] diisi (hasil penyesuaian sekali pakai karena diskon/ongkir), item tersebut
  ///   yang disimpan tanpa mengubah paket permanen.
  Future<List<int>> createDebtsFromTemplate({
    required int templateId,
    required String personName,
    String? personPhone,
    required String direction,
    required DateTime createdAt,
    DateTime? dueDate,
    int? walletId,
    int? pocketId,
    required bool splitPerItem,
    String extraNote = '',
    List<TemplateItemInput>? overrideItems,
  }) async {
    final tpl = await (select(
      transactionTemplates,
    )..where((t) => t.id.equals(templateId))).getSingleOrNull();
    if (tpl == null) {
      throw StateError('Paket transaksi tidak ditemukan');
    }

    final effectiveItems = <TemplateItemInput>[];
    if (overrideItems != null && overrideItems.isNotEmpty) {
      for (final it in overrideItems) {
        if (it.amount > 0) effectiveItems.add(it);
      }
    } else {
      final dbItems =
          await (select(transactionTemplateItems)
                ..where((i) => i.templateId.equals(templateId))
                ..orderBy([
                  (i) => OrderingTerm.asc(i.sortOrder),
                  (i) => OrderingTerm.asc(i.id),
                ]))
              .get();
      for (final it in dbItems) {
        effectiveItems.add(
          TemplateItemInput(
            itemName: it.itemName,
            quantity: it.quantity,
            unitPrice: it.unitPrice,
            amount: it.amount,
            categoryId: it.categoryId,
            pocketId: it.pocketId,
            note: it.note,
          ),
        );
      }
    }
    if (effectiveItems.isEmpty) {
      throw StateError('Paket transaksi tidak memiliki item');
    }

    final createdMillis = createdAt.toUtc().millisecondsSinceEpoch;
    final dueMillis = dueDate?.toUtc().millisecondsSinceEpoch;
    final effectivePocketId = walletId == null ? null : pocketId;
    final cleanExtra = extraNote.trim();

    return transaction(() async {
      final person = await findOrCreatePerson(personName, phone: personPhone);
      final debtIds = <int>[];

      if (splitPerItem) {
        for (final it in effectiveItems) {
          final qtyPrefix = it.quantity > 1 ? '${it.quantity}x ' : '';
          final baseLabel = '$qtyPrefix${it.itemName}';
          final noteParts = <String>[
            baseLabel,
            if (tpl.merchantName != null && tpl.merchantName!.trim().isNotEmpty)
              tpl.merchantName!.trim(),
            if (cleanExtra.isNotEmpty) cleanExtra,
          ];
          final id = await into(debts).insert(
            DebtsCompanion.insert(
              personId: person.id,
              direction: direction,
              principal: it.amount,
              note: Value(noteParts.join(' • ')),
              createdAt: createdMillis,
              dueDate: Value(dueMillis),
              walletId: Value(walletId),
              pocketId: Value(effectivePocketId),
            ),
          );
          debtIds.add(id);
        }
      } else {
        final total = effectiveItems.fold<int>(0, (s, it) => s + it.amount);
        final itemSummary = effectiveItems
            .map(
              (it) => it.quantity > 1
                  ? '${it.quantity}x ${it.itemName}'
                  : it.itemName,
            )
            .join(', ');
        final noteParts = <String>[
          '${tpl.name}: $itemSummary',
          if (cleanExtra.isNotEmpty) cleanExtra,
        ];
        final id = await into(debts).insert(
          DebtsCompanion.insert(
            personId: person.id,
            direction: direction,
            principal: total,
            note: Value(noteParts.join(' • ')),
            createdAt: createdMillis,
            dueDate: Value(dueMillis),
            walletId: Value(walletId),
            pocketId: Value(effectivePocketId),
          ),
        );
        debtIds.add(id);
      }

      await (update(
        transactionTemplates,
      )..where((t) => t.id.equals(templateId))).write(
        TransactionTemplatesCompanion(
          useCount: Value(tpl.useCount + 1),
          lastUsedAt: Value(DateTime.now().toUtc().millisecondsSinceEpoch),
        ),
      );
      return debtIds;
    });
  }

  Future<void> deleteTransactionTemplate(int templateId) async {
    await (delete(
      transactionTemplates,
    )..where((t) => t.id.equals(templateId))).go();
  }
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/sakuin.db');
    return NativeDatabase.createInBackground(file);
  });
}
