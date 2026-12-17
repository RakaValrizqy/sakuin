import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/utils/text_formatter.dart';
import 'package:sakuin/features/trust/trust_providers.dart';

final walletsWithBalancesProvider = StreamProvider<List<WalletWithBalance>>((
  ref,
) {
  final db = ref.watch(appDatabaseProvider);
  return db.watchWalletsWithBalances();
});

final allWalletsWithBalancesProvider = StreamProvider<List<WalletWithBalance>>((
  ref,
) {
  final db = ref.watch(appDatabaseProvider);
  return db.watchWalletsWithBalances(includeArchived: true);
});

final walletPocketsProvider =
    StreamProvider.family<List<PocketWithBalance>, int>((ref, walletId) {
      return ref.watch(appDatabaseProvider).watchPocketsForWallet(walletId);
    });

final allActivePocketsProvider = StreamProvider<List<PocketWithBalance>>((ref) {
  return ref.watch(appDatabaseProvider).watchAllActivePockets();
});

final walletRecentAllocationsProvider =
    StreamProvider.family<List<PocketAllocation>, int>((ref, walletId) {
      return ref
          .watch(appDatabaseProvider)
          .watchRecentGlobalPocketAllocations();
    });

final globalRecentAllocationsProvider = StreamProvider<List<PocketAllocation>>((
  ref,
) {
  return ref.watch(appDatabaseProvider).watchRecentGlobalPocketAllocations();
});

/// Total saldo fisik seluruh dompet aktif yang termasuk total saldo (termasuk dana titipan di dalamnya).
final totalPhysicalBalanceProvider = Provider<int>((ref) {
  final wallets =
      ref.watch(walletsWithBalancesProvider).valueOrNull ?? const [];
  var sum = 0;
  for (final item in wallets) {
    if (item.wallet.includeInTotal) {
      sum += item.balance;
    }
  }
  return sum;
});

/// Saldo Pribadi Bersih = Total Saldo Fisik Dompet Aktif dikurangi Total Sisa Dana Titipan,
/// sehingga uang titipan orang lain tidak membuat saldo pribadi atau Saldo Bebas tampak lebih besar.
final totalBalanceProvider = Provider<int>((ref) {
  final physical = ref.watch(totalPhysicalBalanceProvider);
  final trust = ref.watch(totalTrustBalanceProvider);
  return physical - trust;
});

final globalUnallocatedBalanceProvider = Provider<int>((ref) {
  final totalBalance = ref.watch(totalBalanceProvider);
  final pockets = ref.watch(allActivePocketsProvider).valueOrNull ?? const [];
  var allocated = 0;
  for (final p in pockets) {
    allocated += p.balance;
  }
  return totalBalance - allocated;
});

final walletActionsProvider = Provider<WalletActions>((ref) {
  return WalletActions(ref.watch(appDatabaseProvider));
});

class WalletActions {
  WalletActions(this._db);

  final AppDatabase _db;

  Future<int> saveWallet({
    int? id,
    required String name,
    required String type,
    required String icon,
    required int color,
    required int initialBalance,
    required bool includeInTotal,
  }) async {
    final cleanName = TextFormatter.toSmartTitleCase(name);
    if (id != null) {
      await (_db.update(_db.wallets)..where((w) => w.id.equals(id))).write(
        WalletsCompanion(
          name: Value(cleanName),
          type: Value(type),
          icon: Value(icon),
          color: Value(color),
          initialBalance: Value(initialBalance),
          includeInTotal: Value(includeInTotal),
        ),
      );
      return id;
    }

    final existing = await _db.select(_db.wallets).get();
    return _db
        .into(_db.wallets)
        .insert(
          WalletsCompanion.insert(
            name: cleanName,
            type: type,
            icon: icon,
            color: color,
            initialBalance: Value(initialBalance),
            includeInTotal: Value(includeInTotal),
            sortOrder: Value(existing.length),
          ),
        );
  }

  Future<void> setArchived(int walletId, bool archived) async {
    await (_db.update(_db.wallets)..where((w) => w.id.equals(walletId))).write(
      WalletsCompanion(isArchived: Value(archived)),
    );
  }

  /// Hapus permanen jika kosong, atau arsipkan jika sudah memiliki transaksi/hutang.
  /// Mengembalikan `true` jika dihapus permanen, `false` jika diarsipkan.
  Future<bool> deleteOrArchiveWallet(int walletId) =>
      _db.deleteOrArchiveWalletSafe(walletId);

  Future<void> reorder(List<int> orderedIds) => _db.reorderWallets(orderedIds);

  /// Koreksi saldo dengan membuat transaksi penyesuaian (income/expense).
  Future<int?> adjustBalance({
    required int walletId,
    required int currentBalance,
    required int actualBalance,
  }) async {
    final diff = actualBalance - currentBalance;
    if (diff == 0) return null;
    final type = diff > 0 ? 'income' : 'expense';
    final catId = await _db.findCategoryIdByName('Lainnya', type);
    return _db.saveTransactionWithMemory(
      type: type,
      amount: diff.abs(),
      walletId: walletId,
      categoryId: catId,
      itemName: 'Koreksi saldo',
      note: 'Penyesuaian saldo dompet',
      occurredAt: DateTime.now(),
      updateItemMemory: false,
    );
  }

  // -------------------------------------------------------------------------
  // Global Budget Envelopes / Pos Budget Global (Gaya YNAB)
  // -------------------------------------------------------------------------

  Future<int> savePocket({
    int? id,
    int? walletId,
    required String name,
    required String icon,
    required int color,
    int? targetAmount,
    int? manualAllocationBalance,
  }) async {
    final cleanName = TextFormatter.toSmartTitleCase(name);
    return _db.transaction(() async {
      late int pocketId;
      if (id != null) {
        await (_db.update(
          _db.walletPockets,
        )..where((p) => p.id.equals(id))).write(
          WalletPocketsCompanion(
            name: Value(cleanName),
            icon: Value(icon),
            color: Value(color),
            targetAmount: Value(targetAmount),
          ),
        );
        pocketId = id;
      } else {
        final existing = await _db.getActivePockets();
        pocketId = await _db
            .into(_db.walletPockets)
            .insert(
              WalletPocketsCompanion.insert(
                walletId: Value(walletId),
                name: cleanName,
                icon: icon,
                color: color,
                targetAmount: Value(targetAmount),
                sortOrder: Value(existing.length),
              ),
            );
      }

      if (manualAllocationBalance != null) {
        await _db.setPocketBalanceManually(
          walletId: walletId,
          pocketId: pocketId,
          targetBalance: manualAllocationBalance,
          note: id == null ? 'Alokasi awal pos' : 'Penyesuaian alokasi manual',
        );
      }

      return pocketId;
    });
  }

  Future<void> allocateOrMovePocket({
    int? walletId,
    int? fromPocketId,
    int? toPocketId,
    required int amount,
    String note = '',
  }) async {
    await _db.allocateOrMovePocket(
      walletId: walletId,
      fromPocketId: fromPocketId,
      toPocketId: toPocketId,
      amount: amount,
      note: note,
    );
  }

  /// Alokasikan dana pemasukan dari Saldo Bebas Global ke beberapa Pos Budget Global
  /// secara atomik dalam satu transaksi database.
  Future<void> allocateIncomeToPockets({
    int? walletId,
    required Map<int, int> amountByPocketId,
    String note = 'Bagi otomatis dari pemasukan',
  }) async {
    await _db.transaction(() async {
      for (final entry in amountByPocketId.entries) {
        if (entry.value <= 0) continue;
        await _db.allocateOrMovePocket(
          walletId: walletId,
          fromPocketId: null,
          toPocketId: entry.key,
          amount: entry.value,
          note: note,
        );
      }
    });
  }

  /// Pindahkan sisa saldo dari satu Pos Budget ke Pos Budget lainnya (mis. Sapu Sisa ke Tabungan).
  Future<void> sweepPocketToPocket({
    required int fromPocketId,
    required int toPocketId,
    required int amount,
    String note = 'Sapu sisa ke tabungan',
  }) async {
    await _db.allocateOrMovePocket(
      fromPocketId: fromPocketId,
      toPocketId: toPocketId,
      amount: amount,
      note: note,
    );
  }

  /// Jalankan beberapa alokasi/pemindahan Pos Budget (dari Saldo Bebas atau antar pos)
  /// secara atomik dalam satu transaksi database.
  Future<void> allocateBatchToPockets(
    List<({int? fromPocketId, int? toPocketId, int amount, String note})>
    transfers, {
    int? walletId,
  }) async {
    await _db.transaction(() async {
      for (final t in transfers) {
        if (t.amount <= 0 || t.fromPocketId == t.toPocketId) continue;
        await _db.allocateOrMovePocket(
          walletId: walletId,
          fromPocketId: t.fromPocketId,
          toPocketId: t.toPocketId,
          amount: t.amount,
          note: t.note,
        );
      }
    });
  }

  /// Simpan alokasi beberapa Pos Budget Global sekaligus secara atomik.
  Future<void> saveBulkPocketAllocations({
    int? walletId,
    required Map<int, int> targetBalanceByPocketId,
  }) async {
    await _db.transaction(() async {
      for (final entry in targetBalanceByPocketId.entries) {
        await _db.setPocketBalanceManually(
          walletId: walletId,
          pocketId: entry.key,
          targetBalance: entry.value,
          note: 'Atur alokasi budget global',
        );
      }
    });
  }

  Future<bool> deleteOrArchivePocket(int pocketId) =>
      _db.deleteOrArchivePocket(pocketId);
}

String walletTypeLabel(String type) => switch (type) {
  'cash' => 'Tunai',
  'bank' => 'Rekening Bank',
  'ewallet' => 'E-Wallet',
  _ => 'Lainnya',
};
