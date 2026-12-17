import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/db/db_provider.dart';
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
  }) async {
    final groupId = await _db.applyTransactionTemplate(
      templateId: templateId,
      walletId: walletId,
      occurredAt: occurredAt,
      attachmentPath: attachmentPath,
    );
    _bumpRevision();
    return groupId;
  }

  Future<void> deleteTemplate(int templateId) async {
    await _db.deleteTransactionTemplate(templateId);
    _bumpRevision();
  }
}
