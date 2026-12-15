import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/services/backup_service.dart';

AppDatabase _openMemoryDb() => AppDatabase(NativeDatabase.memory());

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('v2.0.0 — Global Budget Envelopes (Opsi 2 / Gaya YNAB)', () {
    late AppDatabase db;

    setUp(() => db = _openMemoryDb());
    tearDown(() => db.close());

    test('consolidatePocketsToGlobal merges duplicate per-wallet pockets (exact screenshot scenario) with zero rupiah loss and eliminates artificial minuses', () async {
      final mandiriId = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'Mandiri',
              type: 'bank',
              icon: 'bank',
              color: 0xFF1D4ED8,
              initialBalance: const Value(1870795),
            ),
          );
      final bniId = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'BNI',
              type: 'bank',
              icon: 'bank',
              color: 0xFFEA580C,
              initialBalance: const Value(796541),
            ),
          );
      final gopayId = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'GoPay',
              type: 'ewallet',
              icon: 'ewallet',
              color: 0xFF00AA55,
              initialBalance: const Value(50000),
            ),
          );
      final archivedWalletId = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'Dompet Lama',
              type: 'bank',
              icon: 'bank',
              color: 0xFF64748B,
              initialBalance: const Value(300000),
              isArchived: const Value(true),
            ),
          );

      // Simulasikan data v5 lama: pos bernama sama di 3 dompet berbeda (termasuk yang minus!)
      Future<int> legacyPocket(int wId, String name, {int? target}) {
        return db
            .into(db.walletPockets)
            .insert(
              WalletPocketsCompanion.insert(
                walletId: Value(wId),
                name: name,
                icon: 'wallet',
                color: 0xFF0F766E,
                targetAmount: Value(target),
              ),
            );
      }

      final mTabungan = await legacyPocket(
        mandiriId,
        'Tabungan',
        target: 2000000,
      );
      final mDate = await legacyPocket(mandiriId, 'Date');
      final mHarian = await legacyPocket(mandiriId, 'Uang Harian');

      final bTabungan = await legacyPocket(bniId, 'Tabungan', target: 500000);
      final bDate = await legacyPocket(bniId, 'Date');
      final bHarian = await legacyPocket(bniId, 'Uang Harian');

      final gDate = await legacyPocket(gopayId, 'Date');
      final gHarian = await legacyPocket(gopayId, 'Uang Harian');

      final oldTabungan = await legacyPocket(archivedWalletId, 'Tabungan');

      // Alokasi awal & pengeluaran yang menyebabkan minus di v5
      await db.allocateOrMovePocket(
        walletId: mandiriId,
        toPocketId: mTabungan,
        amount: 1200000,
      );
      await db.allocateOrMovePocket(
        walletId: mandiriId,
        toPocketId: mHarian,
        amount: 139900,
      );
      // Mandiri Date jadi -31.900 karena pengeluaran
      await db.saveTransactionWithMemory(
        type: 'expense',
        amount: 31900,
        walletId: mandiriId,
        pocketId: mDate,
        itemName: 'Nonton',
        occurredAt: DateTime(2026, 12, 10, 19, 0),
      );

      await db.allocateOrMovePocket(
        walletId: bniId,
        toPocketId: bTabungan,
        amount: 299500,
      );
      await db.allocateOrMovePocket(
        walletId: bniId,
        toPocketId: bDate,
        amount: 64000,
      );
      await db.allocateOrMovePocket(
        walletId: bniId,
        toPocketId: bHarian,
        amount: 430300,
      );

      await db.allocateOrMovePocket(
        walletId: gopayId,
        toPocketId: gDate,
        amount: 10200,
      );
      // GoPay Uang Harian jadi -9.000
      await db.saveTransactionWithMemory(
        type: 'expense',
        amount: 9000,
        walletId: gopayId,
        pocketId: gHarian,
        itemName: 'Parkir',
        occurredAt: DateTime(2026, 12, 11, 10, 0),
      );

      // Pos di dompet arsip (harus diarsipkan, bukan digabung ke Tabungan aktif!)
      await db.allocateOrMovePocket(
        walletId: archivedWalletId,
        toPocketId: oldTabungan,
        amount: 300000,
      );

      // Jalankan migrasi konsolidasi v5 -> v6!
      await db.consolidatePocketsToGlobal();

      final activePockets = await db.getActivePockets();
      expect(activePockets.length, 3); // Tabungan, Date, Uang Harian (unik!)
      expect(activePockets.every((p) => p.pocket.walletId == null), isTrue);

      final tabungan = activePockets.firstWhere(
        (p) => p.pocket.name == 'Tabungan',
      );
      final date = activePockets.firstWhere((p) => p.pocket.name == 'Date');
      final harian = activePockets.firstWhere(
        (p) => p.pocket.name == 'Uang Harian',
      );

      // Total persis sama dengan gabungan v5, NOL MINUS!
      expect(tabungan.balance, 1200000 + 299500);
      expect(tabungan.pocket.targetAmount, 2500000);
      expect(date.balance, -31900 + 64000 + 10200); // +42.300!
      expect(harian.balance, 139900 + 430300 - 9000); // +561.200!

      // Bayar Gojek pacar Rp 20.000 pakai GoPay dari amplop global Date -> GoPay turun 20rb, Date turun 42.300 -> 22.300 (NOL MINUS!)
      final gopayBefore = (await db.getWalletWithBalance(gopayId))!.balance;
      await db.saveTransactionWithMemory(
        type: 'expense',
        amount: 20000,
        walletId: gopayId,
        pocketId: date.pocket.id,
        itemName: 'Gojek Pacar',
        occurredAt: DateTime(2026, 12, 14, 7, 0),
      );
      expect(
        (await db.getWalletWithBalance(gopayId))!.balance,
        gopayBefore - 20000,
      );
      final dateAfter = (await db.getActivePockets()).firstWhere(
        (p) => p.pocket.id == date.pocket.id,
      );
      expect(dateAfter.balance, 22300);

      // Verifikasi Saldo Bebas Global == saldo berjalan terakhir di Audit Saldo Bebas Global!
      final globalUnallocated = await db.getGlobalUnallocatedBalance();
      final auditEvents = await db.getGlobalUnallocatedAuditEvents();
      expect(auditEvents.first.runningBalanceAfter, globalUnallocated);
    });

    test('Wallet-to-wallet transfer moves physical money without changing Global Envelopes, and optional admin fee deducts ONLY fee from chosen envelope', () async {
      final mandiriId = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'Mandiri',
              type: 'bank',
              icon: 'bank',
              color: 0xFF1D4ED8,
              initialBalance: const Value(500000),
            ),
          );
      final gopayId = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'GoPay',
              type: 'ewallet',
              icon: 'ewallet',
              color: 0xFF00AA55,
              initialBalance: const Value(0),
            ),
          );
      final harianId = await db
          .into(db.walletPockets)
          .insert(
            WalletPocketsCompanion.insert(
              name: 'Uang Harian',
              icon: 'food',
              color: 0xFFEA580C,
            ),
          );
      await db.allocateOrMovePocket(toPocketId: harianId, amount: 500000);
      expect(await db.getGlobalUnallocatedBalance(), 0);

      // 1. Top-up GoPay Rp 100.000 gratis admin -> Uang Harian tetap 500.000 & Saldo Bebas tetap 0!
      await db.saveTransactionWithMemory(
        type: 'transfer',
        amount: 100000,
        walletId: mandiriId,
        toWalletId: gopayId,
        fee: 0,
        occurredAt: DateTime(2026, 12, 14, 8, 0),
      );
      expect((await db.getWalletWithBalance(mandiriId))!.balance, 400000);
      expect((await db.getWalletWithBalance(gopayId))!.balance, 100000);
      expect((await db.getActivePockets()).single.balance, 500000);
      expect(await db.getGlobalUnallocatedBalance(), 0);

      // 2. Top-up GoPay Rp 50.000 dgn biaya admin Rp 1.200 ditanggung Uang Harian
      await db.saveTransactionWithMemory(
        type: 'transfer',
        amount: 50000,
        walletId: mandiriId,
        toWalletId: gopayId,
        pocketId: harianId,
        toPocketId: harianId,
        fee: 1200,
        occurredAt: DateTime(2026, 12, 14, 9, 0),
      );
      expect((await db.getWalletWithBalance(mandiriId))!.balance, 348800);
      expect((await db.getWalletWithBalance(gopayId))!.balance, 150000);
      expect((await db.getActivePockets()).single.balance, 498800);
      expect(await db.getGlobalUnallocatedBalance(), 0);
    });

    test('Deleting an unused wallet preserves all Global Envelopes & Backup/Restore v6 (replace & merge) preserves global pockets cleanly', () async {
      final w1 = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'Mandiri',
              type: 'bank',
              icon: 'bank',
              color: 0xFF1D4ED8,
              initialBalance: const Value(300000),
            ),
          );
      final wUnused = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'OVO Kosong',
              type: 'ewallet',
              icon: 'ewallet',
              color: 0xFF7C3AED,
            ),
          );
      final dateId = await db
          .into(db.walletPockets)
          .insert(
            WalletPocketsCompanion.insert(
              name: 'Date',
              icon: 'gift',
              color: 0xFFDB2777,
            ),
          );
      await db.allocateOrMovePocket(toPocketId: dateId, amount: 150000);

      // Hapus dompet kosong -> Global Envelope 'Date' harus tetap ada & utuh!
      expect(await db.deleteOrArchiveWalletSafe(wUnused), isTrue);
      final pocketsAfterDelete = await db.getActivePockets();
      expect(pocketsAfterDelete.single.pocket.name, 'Date');
      expect(pocketsAfterDelete.single.balance, 150000);
      expect((await db.getWalletWithBalance(w1))!.balance, 300000);

      // Backup -> Restore ke DB baru (replace & merge)
      final jsonStr = await BackupService(db).buildJsonBackup();
      final preview = BackupService(db).parseBackupJson(jsonStr);
      expect(preview.schemaVersion, BackupService.currentBackupVersion);

      final db2 = _openMemoryDb();
      addTearDown(db2.close);
      await BackupService(db2).restoreBackup(preview, replaceExisting: true);
      final restored = await db2.getActivePockets();
      expect(restored.single.pocket.name, 'Date');
      expect(restored.single.balance, 150000);
      expect(await db2.getGlobalUnallocatedBalance(), 150000);

      // Test merge mode juga tetap menjaga Global Envelopes (walletId == null)
      final db3 = _openMemoryDb();
      addTearDown(db3.close);
      await BackupService(db3).restoreBackup(preview, replaceExisting: false);
      final merged = await db3.getActivePockets();
      expect(merged.single.pocket.name, 'Date');
      expect(merged.single.balance, 150000);
    });
  });
}
