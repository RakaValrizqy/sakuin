import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/services/notification_service.dart';
import 'package:sakuin/core/utils/template_adjustment_helper.dart';
import 'package:sakuin/features/transaction/transaction_providers.dart';

final transactionTemplatesProvider =
    StreamProvider<List<TransactionTemplateWithItems>>((ref) {
      return ref.watch(appDatabaseProvider).watchTransactionTemplates();
    });

final templateActionsProvider = Provider<TemplateActions>((ref) {
  return TemplateActions(ref.watch(appDatabaseProvider), ref);
});

class TemplateActions {
  TemplateActions(this._db, this._ref);

  final AppDatabase _db;
  final Ref _ref;

  void _bumpRevision() {
    _ref.read(transactionRevisionProvider.notifier).state++;
  }

  Future<int> saveTemplate({
    int? id,
    required String name,
    String type = 'expense',
    String? merchantName,
    int? defaultWalletId,
    String note = '',
    required List<TemplateItemInput> items,
  }) async {
    final res = await _db.saveTransactionTemplate(
      id: id,
      name: name,
      type: type,
      merchantName: merchantName,
      defaultWalletId: defaultWalletId,
      note: note,
      items: items,
    );
    _bumpRevision();
    return res;
  }

  Future<String> applyTemplate({
    required int templateId,
    required int walletId,
    DateTime? occurredAt,
    String? attachmentPath,
    String? externalRef,
    String? merchantNameOverride,
    List<TemplateItemInput>? overrideItems,
  }) async {
    final groupId = await _db.applyTransactionTemplate(
      templateId: templateId,
      walletId: walletId,
      occurredAt: occurredAt,
      attachmentPath: attachmentPath,
      externalRef: externalRef,
      merchantNameOverride: merchantNameOverride,
      overrideItems: overrideItems,
    );
    _bumpRevision();
    return groupId;
  }

  Future<void> markTemplateUsed(int templateId) async {
    await _db.markTemplateUsed(templateId);
  }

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
    final ids = await _db.applyTemplateToTrustFund(
      templateId: templateId,
      trustFundId: trustFundId,
      walletId: walletId,
      occurredAt: occurredAt,
      attachmentPath: attachmentPath,
      externalRef: externalRef,
      note: note,
      overrideItems: overrideItems,
    );
    _bumpRevision();
    return ids;
  }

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
    final ids = await _db.createDebtsFromTemplate(
      templateId: templateId,
      personName: personName,
      personPhone: personPhone,
      direction: direction,
      createdAt: createdAt,
      dueDate: dueDate,
      walletId: walletId,
      pocketId: pocketId,
      splitPerItem: splitPerItem,
      extraNote: extraNote,
      overrideItems: overrideItems,
    );
    _bumpRevision();

    if (dueDate != null && ids.isNotEmpty) {
      final notif = _ref.read(notificationServiceProvider);
      final person = await _db.findOrCreatePerson(personName);
      final allDebts = await _db.getDebtsWithSummary();
      for (final id in ids) {
        final d = allDebts.where((x) => x.debt.id == id).firstOrNull;
        if (d != null) {
          await notif.scheduleDebtReminder(
            debtId: id,
            personName: person.name,
            direction: direction,
            remaining: d.remaining,
            dueDate: dueDate,
          );
        }
      }
    }
    return ids;
  }

  Future<void> deleteTemplate(int templateId) async {
    await _db.deleteTransactionTemplate(templateId);
    _bumpRevision();
  }
}

/// Utilitas pencocokan Paket Transaksi terhadap transaksi QRIS / Notifikasi / nominal target.
class TemplateMatcher {
  TemplateMatcher._();

  static bool _isGenericMerchant(String? raw) {
    final lower = (raw ?? '').trim().toLowerCase();
    return lower.isEmpty ||
        lower == 'pembayaran qris' ||
        lower.startsWith('transaksi ') ||
        lower.startsWith('dana masuk ');
  }

  /// Cek apakah merchant cocok dengan paket.
  static bool isMerchantMatch(
    TransactionTemplateWithItems tpl,
    String? merchantHint,
  ) {
    if (_isGenericMerchant(merchantHint)) return false;
    final tplMerchant = tpl.template.merchantName?.trim() ?? '';
    if (tplMerchant.isEmpty) return false;
    final a = AppDatabase.normalizeItemName(merchantHint!);
    final b = AppDatabase.normalizeItemName(tplMerchant);
    return a.length >= 3 &&
        b.length >= 3 &&
        (a == b || a.contains(b) || b.contains(a));
  }

  /// Cek apakah nominal [targetAmount] tergolong "cocok mirip" dengan total paket
  /// (mis. beda tipis karena GoPay Coins Rp 20, diskon, atau tambahan ongkir).
  static bool isNearAmountMatch(
    TransactionTemplateWithItems tpl,
    int? targetAmount,
  ) {
    if (targetAmount == null || targetAmount <= 0) return false;
    return TemplateAdjustmentHelper.isNearAmount(
      templateTotal: tpl.totalAmount,
      targetAmount: targetAmount,
    );
  }

  /// Skor relevansi paket terhadap (amount, merchantHint, type):
  /// - 3: tipe cocok + nominal persis sama + merchant cocok
  /// - 2: tipe cocok + nominal persis sama
  /// - 1: tipe cocok + merchant cocok ATAU nominal mirip (dalam toleransi selisih)
  /// - 0: tidak cocok langsung
  static int matchScore(
    TransactionTemplateWithItems tpl, {
    int? targetAmount,
    String? merchantHint,
    String? filterType,
  }) {
    if (filterType != null && tpl.template.type != filterType) return -1;
    final exactAmount =
        targetAmount != null &&
        targetAmount > 0 &&
        tpl.totalAmount == targetAmount;
    final merchantMatch = isMerchantMatch(tpl, merchantHint);
    final nearAmount = isNearAmountMatch(tpl, targetAmount);

    if (exactAmount && merchantMatch) return 3;
    if (exactAmount) return 2;
    if (merchantMatch || nearAmount) return 1;
    return 0;
  }

  static int _rankWeight(
    TransactionTemplateWithItems tpl, {
    int? targetAmount,
    String? merchantHint,
    String? filterType,
  }) {
    if (filterType != null && tpl.template.type != filterType) return -1;
    final exactAmount =
        targetAmount != null &&
        targetAmount > 0 &&
        tpl.totalAmount == targetAmount;
    final merchantMatch = isMerchantMatch(tpl, merchantHint);
    final nearAmount = isNearAmountMatch(tpl, targetAmount);

    if (exactAmount && merchantMatch) return 500;
    if (exactAmount) return 400;
    if (nearAmount && merchantMatch) return 300;
    if (merchantMatch) return 200;
    if (nearAmount) return 100;
    return 0;
  }

  /// Cari 1 paket terbaik yang benar-benar cocok (nominal persis, merchant cocok, atau nominal mirip).
  static TransactionTemplateWithItems? findBestMatch(
    List<TransactionTemplateWithItems> templates, {
    required int amount,
    String? merchantName,
    required String type,
  }) {
    TransactionTemplateWithItems? best;
    var bestWeight = 0;
    var bestDiff = 1 << 30;
    for (final tpl in templates) {
      final weight = _rankWeight(
        tpl,
        targetAmount: amount,
        merchantHint: merchantName,
        filterType: type,
      );
      if (weight <= 0) continue;
      final diff = (tpl.totalAmount - amount).abs();
      if (weight > bestWeight) {
        bestWeight = weight;
        bestDiff = diff;
        best = tpl;
      } else if (weight == bestWeight && best != null) {
        if (diff < bestDiff ||
            (diff == bestDiff &&
                tpl.template.useCount > best.template.useCount)) {
          bestDiff = diff;
          best = tpl;
        }
      }
    }
    return best;
  }

  /// Urutkan daftar paket: paket paling relevan di atas, lalu selisih terkecil & useCount tertinggi.
  static List<TransactionTemplateWithItems> sortByRelevance(
    List<TransactionTemplateWithItems> templates, {
    int? targetAmount,
    String? merchantHint,
    String? filterType,
  }) {
    final filtered = filterType == null
        ? List<TransactionTemplateWithItems>.from(templates)
        : templates.where((t) => t.template.type == filterType).toList();
    filtered.sort((a, b) {
      final wa = _rankWeight(
        a,
        targetAmount: targetAmount,
        merchantHint: merchantHint,
        filterType: filterType,
      );
      final wb = _rankWeight(
        b,
        targetAmount: targetAmount,
        merchantHint: merchantHint,
        filterType: filterType,
      );
      if (wb != wa) return wb.compareTo(wa);
      if (targetAmount != null && targetAmount > 0 && wa > 0) {
        final da = (a.totalAmount - targetAmount).abs();
        final db = (b.totalAmount - targetAmount).abs();
        if (da != db) return da.compareTo(db);
      }
      return b.template.useCount.compareTo(a.template.useCount);
    });
    return filtered;
  }
}
