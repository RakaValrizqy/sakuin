import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/services/backup_service.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/features/trust/trust_providers.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

AppDatabase _openMemoryDb() => AppDatabase(NativeDatabase.memory());

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('v2.1.0 — Dana Titipan (Custodial / Escrow Fund)', () {
    late AppDatabase db;

    setUp(() => db = _openMemoryDb());
    tearDown(() => db.close());

    Future<({int mandiriId, int gopayId, int hadiahCatId})> seedBase() async {
      final mandiriId = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'Mandiri',
              type: 'bank',
              icon: 'bank',
              color: 0xFF1D4ED8,
              initialBalance: const Value(1000000),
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
              initialBalance: const Value(500000),
            ),
          );
      final hadiahCatId =
          await db.findCategoryIdByName('Hadiah', 'income') ??
          await db
              .into(db.categories)
              .insert(
                CategoriesCompanion.insert(
                  name: 'Hadiah',
                  type: 'income',
                  icon: 'gift',
                  color: 0xFF15803D,
                ),
              );
      return (mandiriId: mandiriId, gopayId: gopayId, hadiahCatId: hadiahCatId);
    }

    test('Bunda Bandung end-to-end: deposit, multi-wallet spend, partial refund, & optional claim remainder as personal income with ZERO double-counting', () async {
      final base = await seedBase();
      final today = DateTime(2026, 12, 15, 10, 0);
      final period = AppDateUtils.periodForDate(today, 1);

      // Buat Pos Budget Global pribadi: Uang Harian Rp 1.000.000 (Saldo Bebas = Rp 500.000)
      final harianPocketId = await db
          .into(db.walletPockets)
          .insert(
            WalletPocketsCompanion.insert(
              name: 'Uang Harian',
              icon: 'food',
              color: 0xFFEA580C,
            ),
          );
      await db.allocateOrMovePocket(
        fromPocketId: null,
        toPocketId: harianPocketId,
        amount: 1000000,
        note: 'Alokasi awal',
      );
      expect(await db.getGlobalUnallocatedBalance(), 500000);

      // 1. Bunda transfer Rp 5.000.000 ke Mandiri untuk liburan Bandung
      final fundId = await db.saveTrustFund(
        title: 'Liburan Bunda ke Bandung',
        ownerName: 'Bunda',
        note: 'Order hotel, makan, & tiket',
        icon: 'travel',
        color: 0xFF0284C7,
        initialDepositAmount: 5000000,
        initialWalletId: base.mandiriId,
        occurredAt: today,
      );

      // Saldo fisik Mandiri naik +5 jt, tapi laporan pribadi & Saldo Bebas TIDAK berubah!
      expect((await db.getWalletWithBalance(base.mandiriId))!.balance, 6000000);
      expect(await db.getTotalTrustBalance(), 5000000);
      expect(await db.getGlobalUnallocatedBalance(), 500000);
      final periodAfterDeposit = await db
          .watchPeriodSummary(period.startDayKey, period.endDayKey)
          .first;
      expect(periodAfterDeposit.income, 0);
      expect(periodAfterDeposit.expense, 0);

      // 2. Booking hotel pakai Mandiri Rp 1.500.000 & order Gojek/makan pakai GoPay Rp 500.000
      await db.addTrustEntry(
        trustFundId: fundId,
        entryType: 'spend',
        amount: 1500000,
        walletId: base.mandiriId,
        title: 'Booking Hotel Bandung',
        merchantName: 'Traveloka',
        occurredAt: today.add(const Duration(hours: 2)),
      );
      await db.addTrustEntry(
        trustFundId: fundId,
        entryType: 'spend',
        amount: 500000,
        walletId: base.gopayId,
        title: 'Makan & Gojek',
        merchantName: 'Gojek',
        occurredAt: today.add(const Duration(hours: 4)),
      );

      expect((await db.getWalletWithBalance(base.mandiriId))!.balance, 4500000);
      expect((await db.getWalletWithBalance(base.gopayId))!.balance, 0);
      expect(await db.getTotalTrustBalance(), 3000000);
      expect(await db.getGlobalUnallocatedBalance(), 500000);
      final pocketsAfterSpend = await db.getActivePockets();
      expect(pocketsAfterSpend.first.balance, 1000000); // Pos pribadi aman!
      final periodAfterSpend = await db
          .watchPeriodSummary(period.startDayKey, period.endDayKey)
          .first;
      expect(periodAfterSpend.income, 0);
      expect(periodAfterSpend.expense, 0);

      // 3. Kembalikan sebagian sisa (Rp 2.550.000) ke Bunda lewat Mandiri
      await db.addTrustEntry(
        trustFundId: fundId,
        entryType: 'refund',
        amount: 2550000,
        walletId: base.mandiriId,
        title: 'Transfer sisa ke Bunda',
        occurredAt: today.add(const Duration(days: 2)),
      );
      expect((await db.getWalletWithBalance(base.mandiriId))!.balance, 1950000);
      expect(await db.getTotalTrustBalance(), 450000);
      expect(await db.getGlobalUnallocatedBalance(), 500000);

      // 4. Sisa Rp 450.000 dikasih Bunda → Klaim jadi Pemasukan Pribadi!
      final claimRes = await db.claimTrustRemainderAsIncome(
        trustFundId: fundId,
        amount: 450000,
        walletId: base.mandiriId,
        categoryId: base.hadiahCatId,
        itemName: 'Sisa liburan dari Bunda',
        occurredAt: today.add(const Duration(days: 2, hours: 1)),
      );
      expect(claimRes.entryId, greaterThan(0));
      expect(claimRes.transactionId, greaterThan(0));

      // VERIFIKASI KUNCI:
      // - Saldo fisik Mandiri TETAP 1.950.000 (NOL dobel hitung!)
      expect((await db.getWalletWithBalance(base.mandiriId))!.balance, 1950000);
      // - Sisa dana titipan menjadi 0 dan otomatis closed
      final fundSummary = (await db.getTrustFundWithSummary(fundId))!;
      expect(fundSummary.balance, 0);
      expect(fundSummary.fund.status, 'closed');
      expect(await db.getTotalTrustBalance(), 0);
      // - Tercatat di Laporan Pemasukan Pribadi sebesar +450.000
      final periodAfterClaim = await db
          .watchPeriodSummary(period.startDayKey, period.endDayKey)
          .first;
      expect(periodAfterClaim.income, 450000);
      expect(periodAfterClaim.expense, 0);
      // - Saldo Bebas Global bertambah +450.000 (500.000 -> 950.000) siap dialokasi ke Pos Budget!
      expect(await db.getGlobalUnallocatedBalance(), 950000);

      // - Audit Saldo Bebas Global cocok 100% sampai rupiah terakhir!
      final auditEvents = await db.getGlobalUnallocatedAuditEvents();
      expect(auditEvents.first.runningBalanceAfter, 950000);

      // - Buku Besar (Mutasi Lengkap) Mandiri cocok 1:1 dengan saldo fisik bank & tanpa baris kembar claim!
      final ledger = await db.getWalletFullLedger(base.mandiriId);
      expect(ledger.first.runningBalanceAfter, 1950000);
      expect(
        ledger.where((e) => e.kind == 'trust').length,
        3, // deposit, spend, refund (bukan claim!)
      );
      expect(ledger.where((e) => e.kind == 'income').isEmpty, isTrue);

      // - Alokasikan 450.000 hasil klaim ke Pos Budget Tabungan
      final tabunganId = await db
          .into(db.walletPockets)
          .insert(
            WalletPocketsCompanion.insert(
              name: 'Tabungan',
              icon: 'savings',
              color: 0xFF15803D,
            ),
          );
      await db.allocateOrMovePocket(
        fromPocketId: null,
        toPocketId: tabunganId,
        amount: 450000,
        note: 'Alokasi sisa liburan',
      );
      expect(await db.getGlobalUnallocatedBalance(), 500000);
      expect(
        (await db.getGlobalUnallocatedAuditEvents()).first.runningBalanceAfter,
        500000,
      );
    });

    test('Symmetric delete & edit on claimed income keeps wallet physical balance and trust fund 100% synced', () async {
      final base = await seedBase();
      final now = DateTime(2026, 12, 15, 12, 0);

      final fundId = await db.saveTrustFund(
        title: 'Titipan Jastip',
        ownerName: 'Dina',
        color: 0xFF7C3AED,
        initialDepositAmount: 1000000,
        initialWalletId: base.mandiriId,
        occurredAt: now,
      );
      await db.addTrustEntry(
        trustFundId: fundId,
        entryType: 'spend',
        amount: 700000,
        walletId: base.mandiriId,
        title: 'Belanja Jastip',
        occurredAt: now.add(const Duration(hours: 1)),
      );
      // Mandiri = 1.000.000 + 1.000.000 - 700.000 = 1.300.000; Trust = 300.000
      final claim = await db.claimTrustRemainderAsIncome(
        trustFundId: fundId,
        amount: 300000,
        walletId: base.mandiriId,
        categoryId: base.hadiahCatId,
        occurredAt: now.add(const Duration(hours: 2)),
      );
      expect((await db.getWalletWithBalance(base.mandiriId))!.balance, 1300000);
      expect((await db.getTrustFundWithSummary(fundId))!.fund.status, 'closed');

      // A. Edit transaksi pemasukan hasil klaim (ubah nominal 300k -> 200k)
      await db.saveTransactionWithMemory(
        existingId: claim.transactionId,
        type: 'income',
        amount: 200000,
        walletId: base.mandiriId,
        categoryId: base.hadiahCatId,
        occurredAt: now.add(const Duration(hours: 2)),
        updateItemMemory: false,
      );
      // Saldo fisik tetap 1.300.000, sisa titipan kembali 100.000!
      expect((await db.getWalletWithBalance(base.mandiriId))!.balance, 1300000);
      expect((await db.getTrustFundWithSummary(fundId))!.balance, 100000);

      // B. Hapus transaksi pemasukan hasil klaim -> trust_entries claim ikut terhapus & fund terbuka lagi
      await db.deleteTransactionsByIds([claim.transactionId]);
      expect((await db.getWalletWithBalance(base.mandiriId))!.balance, 1300000);
      final reopened = (await db.getTrustFundWithSummary(fundId))!;
      expect(reopened.balance, 300000);
      expect(reopened.fund.status, 'open');

      // C. Klaim lagi lalu hapus lewat deleteTrustEntry -> transaksi pemasukan ikut terhapus
      final claim2 = await db.claimTrustRemainderAsIncome(
        trustFundId: fundId,
        amount: 300000,
        walletId: base.mandiriId,
        categoryId: base.hadiahCatId,
        occurredAt: now.add(const Duration(hours: 3)),
      );
      await db.deleteTrustEntry(claim2.entryId);
      final txRemaining = await db.select(db.transactions).get();
      expect(txRemaining, isEmpty);
      expect((await db.getTrustFundWithSummary(fundId))!.balance, 300000);
      expect((await db.getTrustFundWithSummary(fundId))!.fund.status, 'open');
      expect((await db.getWalletWithBalance(base.mandiriId))!.balance, 1300000);
    });

    test('Overdraw (nombok) converts to they_owe Debt without double-deducting wallet and reconciles to zero upon repayment', () async {
      final base = await seedBase();
      final now = DateTime(2026, 12, 15, 9, 0);

      final fundId = await db.saveTrustFund(
        title: 'Oleh-oleh Bandung',
        ownerName: 'Bunda',
        color: 0xFFD97706,
        initialDepositAmount: 500000,
        initialWalletId: base.mandiriId,
        occurredAt: now,
      );
      // Belanja Rp 700.000 (nombok Rp 200.000)
      await db.addTrustEntry(
        trustFundId: fundId,
        entryType: 'spend',
        amount: 700000,
        walletId: base.mandiriId,
        title: 'Kartika Sari & Brownies',
        occurredAt: now.add(const Duration(hours: 1)),
      );

      // Mandiri fisik = 800k, Trust = -200k, Global Unallocated = 800k - (-200k) + 500k(gopay) = 1.500k
      expect((await db.getWalletWithBalance(base.mandiriId))!.balance, 800000);
      expect(await db.getTotalTrustBalance(), -200000);
      expect(await db.getGlobalUnallocatedBalance(), 1500000);

      // Alihkan nombok Rp 200.000 ke Piutang (they_owe)
      final converted = await db.convertTrustOverdrawToDebt(
        trustFundId: fundId,
        occurredAt: now.add(const Duration(hours: 2)),
      );

      // Verifikasi Debt terbuat dengan walletId = null (TIDAK memotong Mandiri dua kali!)
      final debt = await (db.select(
        db.debts,
      )..where((d) => d.id.equals(converted.debtId))).getSingle();
      expect(debt.direction, 'they_owe');
      expect(debt.principal, 200000);
      expect(debt.walletId, isNull);
      expect(debt.status, 'open');

      // Mandiri tetap 800k, Trust menjadi 0 & closed, Global Unallocated = 1.300k (sesuai kas pribadi saat ini)
      expect((await db.getWalletWithBalance(base.mandiriId))!.balance, 800000);
      final fundAfter = (await db.getTrustFundWithSummary(fundId))!;
      expect(fundAfter.balance, 0);
      expect(fundAfter.fund.status, 'closed');
      expect(await db.getGlobalUnallocatedBalance(), 1300000);
      expect(
        (await db.getGlobalUnallocatedAuditEvents()).first.runningBalanceAfter,
        1300000,
      );

      // Bunda melunasi piutang Rp 200.000 ke Mandiri
      await db.addDebtPayment(
        debtId: converted.debtId,
        amount: 200000,
        paidAt: now.add(const Duration(days: 1)),
        walletId: base.mandiriId,
        note: 'Ganti nombok oleh-oleh',
      );
      expect((await db.getWalletWithBalance(base.mandiriId))!.balance, 1000000);
      expect(await db.getGlobalUnallocatedBalance(), 1500000);
      expect(
        (await db.getGlobalUnallocatedAuditEvents()).first.runningBalanceAfter,
        1500000,
      );
      final settledDebt = await (db.select(
        db.debts,
      )..where((d) => d.id.equals(converted.debtId))).getSingle();
      expect(settledDebt.status, 'settled');
    });

    test('Deleting linked Debt from convert_debt symmetrically restores overdrawn Trust Fund', () async {
      final base = await seedBase();
      final now = DateTime(2026, 12, 15, 9, 0);

      final fundId = await db.saveTrustFund(
        title: 'Titipan Acara',
        ownerName: 'Rina',
        color: 0xFF4F46E5,
        initialDepositAmount: 100000,
        initialWalletId: base.mandiriId,
        occurredAt: now,
      );
      await db.addTrustEntry(
        trustFundId: fundId,
        entryType: 'spend',
        amount: 250000,
        walletId: base.mandiriId,
        title: 'Konsumsi',
        occurredAt: now.add(const Duration(hours: 1)),
      );
      final conv = await db.convertTrustOverdrawToDebt(trustFundId: fundId);
      expect((await db.getTrustFundWithSummary(fundId))!.balance, 0);

      // Hapus piutang di menu Hutang -> entri convert_debt ikut terhapus & fund terbuka kembali dengan -150.000
      await db.deleteDebtWithLinkedTransactions(conv.debtId);
      final reopened = (await db.getTrustFundWithSummary(fundId))!;
      expect(reopened.balance, -150000);
      expect(reopened.fund.status, 'open');
    });

    test('Wallet referenced by trust_entries archives safely instead of crashing FK on delete', () async {
      final base = await seedBase();
      await db.saveTrustFund(
        title: 'Titipan Aman',
        ownerName: 'Ayah',
        color: 0xFF0F766E,
        initialDepositAmount: 250000,
        initialWalletId: base.gopayId,
      );

      expect(await db.countWalletReferences(base.gopayId), 1);
      final hardDeleted = await db.deleteOrArchiveWalletSafe(base.gopayId);
      expect(hardDeleted, isFalse);
      final archived = await (db.select(
        db.wallets,
      )..where((w) => w.id.equals(base.gopayId))).getSingle();
      expect(archived.isArchived, isTrue);
    });

    test('QRIS / Notification drafts routed to Trust Fund confirm cleanly without polluting personal transactions', () async {
      final base = await seedBase();
      final now = DateTime(2026, 12, 15, 14, 0);

      final inDraftId = (await db.insertQrisDraftIfNew(
        emailUid: 'notif_mandiri_in_1',
        sender: 'Livin by Mandiri',
        subject: 'Dana Masuk',
        bankName: 'Mandiri',
        merchantName: 'Transfer dari Bunda',
        amount: 2000000,
        occurredAt: now,
        suggestedWalletId: base.mandiriId,
        txType: 'income',
      ))!;
      final outDraftId = (await db.insertQrisDraftIfNew(
        emailUid: 'qris_gopay_out_1',
        sender: 'GoPay',
        subject: 'Pembayaran QRIS',
        bankName: 'GoPay',
        merchantName: 'Warung Sunda Bandung',
        amount: 175000,
        occurredAt: now.add(const Duration(hours: 2)),
        suggestedWalletId: base.gopayId,
        txType: 'expense',
      ))!;

      final fundId = await db.saveTrustFund(
        title: 'Bandung Bunda',
        ownerName: 'Bunda',
        color: 0xFF0284C7,
      );
      await db.addTrustEntry(
        trustFundId: fundId,
        entryType: 'deposit',
        amount: 2000000,
        walletId: base.mandiriId,
        title: 'Transfer dari Bunda',
        externalRef: 'qris:notif_mandiri_in_1',
        occurredAt: now,
      );
      await db.markQrisDraftStatus(inDraftId, 'confirmed');

      await db.addTrustEntry(
        trustFundId: fundId,
        entryType: 'spend',
        amount: 175000,
        walletId: base.gopayId,
        title: 'Warung Sunda Bandung',
        merchantName: 'Warung Sunda Bandung',
        externalRef: 'qris:qris_gopay_out_1',
        occurredAt: now.add(const Duration(hours: 2)),
      );
      await db.markQrisDraftStatus(outDraftId, 'confirmed');

      final pending = await db.watchPendingQrisDrafts().first;
      expect(pending, isEmpty);
      expect(await db.select(db.transactions).get(), isEmpty);
      expect((await db.getWalletWithBalance(base.mandiriId))!.balance, 3000000);
      expect((await db.getWalletWithBalance(base.gopayId))!.balance, 325000);
      expect(await db.getTotalTrustBalance(), 1825000);
      expect(await db.getGlobalUnallocatedBalance(), 1500000);
    });

    test('Backup & Restore v7 preserves trust_funds, trust_entries, and linked claim/debt refs in both Replace and Merge modes', () async {
      final base = await seedBase();
      final now = DateTime(2026, 12, 15, 16, 0);

      // Fund 1: deposit + spend + claim
      final fund1 = await db.saveTrustFund(
        title: 'Liburan Bunda',
        ownerName: 'Bunda',
        color: 0xFF0284C7,
        initialDepositAmount: 1000000,
        initialWalletId: base.mandiriId,
        occurredAt: now,
      );
      await db.addTrustEntry(
        trustFundId: fund1,
        entryType: 'spend',
        amount: 800000,
        walletId: base.mandiriId,
        title: 'Hotel',
        occurredAt: now.add(const Duration(hours: 1)),
      );
      await db.claimTrustRemainderAsIncome(
        trustFundId: fund1,
        amount: 200000,
        walletId: base.mandiriId,
        categoryId: base.hadiahCatId,
        occurredAt: now.add(const Duration(hours: 2)),
      );

      // Fund 2: active with remaining balance 350.000
      await db.saveTrustFund(
        title: 'Kas Panitia',
        ownerName: 'Tim Kampus',
        color: 0xFF4F46E5,
        initialDepositAmount: 350000,
        initialWalletId: base.gopayId,
        occurredAt: now.add(const Duration(hours: 3)),
      );

      final backup = BackupService(db);
      final jsonStr = await backup.buildJsonBackup();
      final preview = backup.parseBackupJson(jsonStr);
      expect(preview.schemaVersion, BackupService.currentBackupVersion);
      expect(preview.trustFundCount, 2);

      // 1. Replace mode into fresh DB
      final dbReplace = _openMemoryDb();
      addTearDown(dbReplace.close);
      await BackupService(dbReplace)
          .restoreBackup(preview, replaceExisting: true);
      expect((await dbReplace.getTrustFundsWithSummary()).length, 2);
      expect(await dbReplace.getTotalTrustBalance(), 350000);
      expect(
        (await dbReplace.getWalletWithBalance(base.mandiriId))!.balance,
        1200000,
      );
      expect(
        (await dbReplace.getWalletWithBalance(base.gopayId))!.balance,
        850000,
      );
      expect(await dbReplace.getGlobalUnallocatedBalance(), 1700000);

      // 2. Merge mode into DB that already has another fund + wallet
      final dbMerge = _openMemoryDb();
      addTearDown(dbMerge.close);
      final preWalletId = await dbMerge
          .into(dbMerge.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'BNI',
              type: 'bank',
              icon: 'bank',
              color: 0xFFEA580C,
              initialBalance: const Value(400000),
            ),
          );
      await dbMerge.saveTrustFund(
        title: 'Titipan Lama',
        ownerName: 'Kakak',
        color: 0xFF15803D,
        initialDepositAmount: 100000,
        initialWalletId: preWalletId,
      );
      await BackupService(dbMerge)
          .restoreBackup(preview, replaceExisting: false);

      final mergedFunds = await dbMerge.getTrustFundsWithSummary();
      expect(mergedFunds.length, 3);
      expect(await dbMerge.getTotalTrustBalance(), 450000); // 100k + 350k
      // Pastikan externalRef trust_claim:<newEntryId> ter-remap ke ID entri baru yang valid!
      final mergedClaimTx = (await dbMerge.select(dbMerge.transactions).get())
          .where((t) => t.externalRef?.startsWith('trust_claim:') ?? false)
          .single;
      final mappedEntryId = int.parse(
        mergedClaimTx.externalRef!.substring('trust_claim:'.length),
      );
      final mappedEntry = await (dbMerge.select(
        dbMerge.trustEntries,
      )..where((te) => te.id.equals(mappedEntryId))).getSingleOrNull();
      expect(mappedEntry, isNotNull);
      expect(mappedEntry!.entryType, 'claim');
    });

    test('Riverpod providers reactively compute Personal Net Balance vs Physical Balance & format WhatsApp report', () async {
      final base = await seedBase();
      final container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);

      // Subscribe streams
      final subWallets = container.listen(
        walletsWithBalancesProvider,
        (_, _) {},
      );
      final subTrust = container.listen(allTrustFundsProvider, (_, _) {});
      final subPockets = container.listen(allActivePocketsProvider, (_, _) {});
      addTearDown(subWallets.close);
      addTearDown(subTrust.close);
      addTearDown(subPockets.close);

      await container.read(walletsWithBalancesProvider.future);
      await container.read(allTrustFundsProvider.future);
      await container.read(allActivePocketsProvider.future);

      expect(container.read(totalPhysicalBalanceProvider), 1500000);
      expect(container.read(totalTrustBalanceProvider), 0);
      expect(container.read(totalBalanceProvider), 1500000);
      expect(container.read(globalUnallocatedBalanceProvider), 1500000);

      final fundId = await container
          .read(trustActionsProvider)
          .saveFund(
            title: 'Liburan Bunda',
            ownerName: 'Bunda',
            color: 0xFF0284C7,
            initialDepositAmount: 5000000,
            initialWalletId: base.mandiriId,
            occurredAt: DateTime(2026, 12, 15, 10, 0),
          );
      await container
          .read(trustActionsProvider)
          .addEntry(
            trustFundId: fundId,
            entryType: 'spend',
            amount: 1200000,
            walletId: base.mandiriId,
            title: 'Tiket Whoosh PP',
            merchantName: 'KCIC',
            occurredAt: DateTime(2026, 12, 15, 11, 0),
          );

      // Tunggu stream Drift emit update
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(container.read(totalPhysicalBalanceProvider), 5300000);
      expect(container.read(totalTrustBalanceProvider), 3800000);
      // Saldo Pribadi Bersih tetap Rp 1.500.000!
      expect(container.read(totalBalanceProvider), 1500000);
      expect(container.read(globalUnallocatedBalanceProvider), 1500000);

      final summary = (await db.getTrustFundWithSummary(fundId))!;
      final entries = await db.getTrustEntriesForFund(fundId);
      final report = TrustActions.formatWhatsAppReport(summary, entries);
      expect(report, contains('Liburan Bunda'));
      expect(report, contains('Bunda'));
      expect(report, contains('Tiket Whoosh PP'));
      expect(report, contains('KCIC'));
      expect(report, contains('3.800.000'));
    });
  });
}
