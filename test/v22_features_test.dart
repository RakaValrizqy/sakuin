import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/services/backup_service.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/quick_input_parser.dart';
import 'package:sakuin/core/utils/savings_goal_calculator.dart';
import 'package:sakuin/features/trust/trust_providers.dart';

AppDatabase _openMemoryDb() => AppDatabase(NativeDatabase.memory());

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('v2.2.0 — 8 New Features Full Verification', () {
    late AppDatabase db;

    setUp(() => db = _openMemoryDb());
    tearDown(() => db.close());

    Future<
      ({
        int mandiriId,
        int gopayId,
        int foodCatId,
        int transCatId,
        int harianId,
        int dateId,
      })
    >
    seedEnv() async {
      final mandiriId = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'Mandiri',
              type: 'bank',
              icon: 'bank',
              color: 0xFF1D4ED8,
              initialBalance: const Value(2000000),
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
      final foodCatId =
          await db.findCategoryIdByName('Makanan & Minuman', 'expense') ??
          (await db.select(db.categories).get()).first.id;
      final transCatId =
          await db.findCategoryIdByName('Transportasi', 'expense') ??
          (await db.select(db.categories).get()).last.id;
      final harianId = await db
          .into(db.walletPockets)
          .insert(
            WalletPocketsCompanion.insert(
              name: 'Uang Harian',
              icon: 'food',
              color: 0xFFEA580C,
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
      await db.allocateOrMovePocket(toPocketId: harianId, amount: 1000000);
      await db.allocateOrMovePocket(toPocketId: dateId, amount: 500000);
      return (
        mandiriId: mandiriId,
        gopayId: gopayId,
        foodCatId: foodCatId,
        transCatId: transCatId,
        harianId: harianId,
        dateId: dateId,
      );
    }

    test('#1 & #7 — Qty x UnitPrice + Photo Attachment work across single tx, split tx, QuickInputParser, ItemMemory, & Dana Titipan', () async {
      final env = await seedEnv();
      final now = DateTime(2026, 12, 17, 10, 0);

      // 1a. Transaksi tunggal: 3x Kopi Susu @ Rp 18.000 = Rp 54.000 + lampiran foto
      final txId = await db.saveTransactionWithMemory(
        type: 'expense',
        amount: 54000,
        quantity: 3,
        unitPrice: 18000,
        attachmentPath: '/fake/attachments/kopi_receipt.jpg',
        walletId: env.gopayId,
        pocketId: env.harianId,
        categoryId: env.foodCatId,
        itemName: 'Kopi Susu',
        merchantName: 'Kopi Kenangan',
        occurredAt: now,
      );
      final page = await db.fetchTransactionsPage(limit: 10);
      final saved = page.singleWhere((e) => e.transaction.id == txId);
      expect(saved.transaction.quantity, 3);
      expect(saved.transaction.unitPrice, 18000);
      expect(saved.transaction.amount, 54000);
      expect(
        saved.transaction.attachmentPath,
        '/fake/attachments/kopi_receipt.jpg',
      );

      // ItemMemory menyimpan lastUnitPrice = 18.000!
      final mem = await db.searchItemMemory('kopi', type: 'expense');
      expect(mem.first.lastUnitPrice, 18000);

      // 1b. QuickInputParser mengenali "3x kopi 18rb gopay harian" & "2x kopi susu gopay" (pakai lastUnitPrice!)
      final wallets = await db.getWalletsWithBalances();
      final pockets = await db.getActivePockets();
      final parsed1 = QuickInputParser.parse(
        rawInput: '3x telur 3rb gopay harian',
        wallets: wallets,
        pockets: pockets,
      );
      expect(parsed1.quantity, 3);
      expect(parsed1.unitPrice, 3000);
      expect(parsed1.amount, 9000);
      expect(parsed1.itemName, 'Telur');

      final parsed2 = QuickInputParser.parse(
        rawInput: '2x kopi susu gopay',
        wallets: wallets,
        pockets: pockets,
        itemMemories: mem,
      );
      expect(parsed2.quantity, 2);
      expect(parsed2.unitPrice, 18000);
      expect(parsed2.amount, 36000);

      // 1c. Split transactions menyimpan qty, unitPrice, & attachmentPath
      await db.saveSplitTransactions(
        type: 'expense',
        walletId: env.mandiriId,
        occurredAt: now.add(const Duration(hours: 1)),
        merchantName: 'Bunderan Telkom',
        attachmentPath: '/fake/attachments/sarapan.jpg',
        components: [
          SplitComponentInput(
            itemName: 'Nasi Kuning',
            quantity: 2,
            unitPrice: 10000,
            amount: 20000,
            categoryId: env.foodCatId,
            pocketId: env.harianId,
          ),
          SplitComponentInput(
            itemName: 'Telur',
            quantity: 2,
            unitPrice: 3000,
            amount: 6000,
            categoryId: env.foodCatId,
            pocketId: env.harianId,
          ),
        ],
      );
      final allTxs = await db.fetchTransactionsPage(limit: 10);
      final splitEgg = allTxs.firstWhere(
        (t) => t.transaction.itemName == 'Telur',
      );
      expect(splitEgg.transaction.quantity, 2);
      expect(splitEgg.transaction.unitPrice, 3000);
      expect(splitEgg.transaction.amount, 6000);
      expect(
        splitEgg.transaction.attachmentPath,
        '/fake/attachments/sarapan.jpg',
      );

      // 1d. Dana Titipan menyimpan qty, unitPrice, attachmentPath, & tampil di Rekap WhatsApp
      final fundId = await db.saveTrustFund(
        title: 'Liburan Bandung',
        ownerName: 'Bunda',
        color: 0xFF0284C7,
        initialDepositAmount: 1000000,
        initialWalletId: env.mandiriId,
        occurredAt: now,
      );
      await db.addTrustEntry(
        trustFundId: fundId,
        entryType: 'spend',
        amount: 600000,
        quantity: 3,
        unitPrice: 200000,
        attachmentPath: '/fake/attachments/whoosh.jpg',
        walletId: env.mandiriId,
        title: 'Tiket Whoosh',
        merchantName: 'KCIC',
        occurredAt: now.add(const Duration(hours: 2)),
      );
      final trustSummary = (await db.getTrustFundWithSummary(fundId))!;
      final trustEntries = await db.getTrustEntriesForFund(fundId);
      expect(trustEntries.first.entry.quantity, 3);
      expect(trustEntries.first.entry.unitPrice, 200000);
      expect(
        trustEntries.first.entry.attachmentPath,
        '/fake/attachments/whoosh.jpg',
      );
      final waText = TrustActions.formatWhatsAppReport(
        trustSummary,
        trustEntries,
      );
      expect(waText, contains('3x @Rp 200.000'));
    });

    test('#2 — Item Price Analytics & Per-Merchant Price Comparison compute trends accurately', () async {
      final env = await seedEnv();
      await db.saveTransactionWithMemory(
        type: 'expense',
        amount: 20000,
        quantity: 2,
        unitPrice: 10000,
        walletId: env.gopayId,
        categoryId: env.foodCatId,
        itemName: 'Nasi Kuning',
        merchantName: 'Bunderan Telkom',
        occurredAt: DateTime(2026, 12, 10, 8, 0),
      );
      await db.saveTransactionWithMemory(
        type: 'expense',
        amount: 12000,
        quantity: 1,
        unitPrice: 12000,
        walletId: env.gopayId,
        categoryId: env.foodCatId,
        itemName: 'Nasi Kuning',
        merchantName: 'Warung Baru',
        occurredAt: DateTime(2026, 12, 15, 8, 0),
      );

      final analytics = await db.getItemPriceAnalytics(type: 'expense');
      expect(analytics.length, 1);
      final nk = analytics.single;
      expect(nk.displayName, 'Nasi Kuning');
      expect(nk.txCount, 2);
      expect(nk.totalQty, 3);
      expect(nk.totalSpent, 32000);
      expect(nk.latestUnitPrice, 12000);
      expect(nk.previousUnitPrice, 10000);
      expect(nk.minUnitPrice, 10000);
      expect(nk.maxUnitPrice, 12000);
      expect(nk.priceDelta, 2000);
      expect(nk.priceDeltaPercent, closeTo(20.0, 0.01));

      final detail = await db.getItemPriceHistory('nasi kuning');
      expect(detail.history.length, 2);
      expect(detail.merchants.length, 2);
      // Urut termurah dulu
      expect(detail.merchants.first.merchantName, 'Bunderan Telkom');
      expect(detail.merchants.first.avgUnitPrice, 10000);
      expect(detail.merchants.last.merchantName, 'Warung Baru');
      expect(detail.merchants.last.avgUnitPrice, 12000);
    });

    test('#3 — Filtered Transactions SQL Summary aggregates exact totals & quantities across all matching rows', () async {
      final env = await seedEnv();
      await db.saveTransactionWithMemory(
        type: 'expense',
        amount: 36000,
        quantity: 2,
        unitPrice: 18000,
        walletId: env.gopayId,
        categoryId: env.foodCatId,
        itemName: 'Kopi Susu',
        merchantName: 'Kopi Kenangan',
        occurredAt: DateTime(2026, 12, 12, 10, 0),
      );
      await db.saveTransactionWithMemory(
        type: 'expense',
        amount: 22000,
        quantity: 1,
        unitPrice: 22000,
        walletId: env.mandiriId,
        categoryId: env.foodCatId,
        itemName: 'Kopi Latte',
        merchantName: 'Fore Coffee',
        occurredAt: DateTime(2026, 12, 14, 15, 0),
      );
      await db.saveTransactionWithMemory(
        type: 'expense',
        amount: 15000,
        quantity: 1,
        walletId: env.gopayId,
        categoryId: env.transCatId,
        itemName: 'Gojek',
        occurredAt: DateTime(2026, 12, 15, 9, 0),
      );

      final kopiSum = await db.getFilteredTransactionsSummary(
        searchQuery: 'kopi',
      );
      expect(kopiSum.count, 2);
      expect(kopiSum.totalQuantity, 3);
      expect(kopiSum.expenseTotal, 58000);
      expect(kopiSum.incomeTotal, 0);

      final gopaySum = await db.getFilteredTransactionsSummary(
        walletId: env.gopayId,
      );
      expect(gopaySum.count, 2);
      expect(gopaySum.totalQuantity, 3);
      expect(gopaySum.expenseTotal, 51000);
    });

    test('#5 — Savings Goal Calculator & Pocket targetDate persistence compute monthly/daily projections accurately', () async {
      final env = await seedEnv();
      final today = DateTime(2026, 12, 17);
      final targetDate = DateTime(2027, 6, 17); // ~182 hari (~6.07 bulan)
      final targetDateKey = AppDateUtils.toDayKey(targetDate);

      await db.updatePocketTarget(
        env.harianId,
        targetAmount: 4000000,
        targetDate: targetDateKey,
      );
      final pocket = (await db.getActivePockets()).firstWhere(
        (p) => p.pocket.id == env.harianId,
      );
      expect(pocket.pocket.targetAmount, 4000000);
      expect(pocket.pocket.targetDate, targetDateKey);

      final proj = SavingsGoalCalculator.calculate(
        currentBalance: pocket.balance, // 1.000.000
        targetAmount: 4000000,
        targetDateDayKey: targetDateKey,
        now: today,
      );
      expect(proj.remainingAmount, 3000000);
      expect(proj.progress, closeTo(0.25, 0.001));
      expect(proj.isAchieved, isFalse);
      expect(proj.daysRemaining, 182);
      expect(proj.requiredPerDay, greaterThan(16000));
      expect(proj.requiredPerMonth, greaterThan(490000));

      // Simulator: kalau nabung Rp 500.000/bulan untuk kurang 3.000.000 -> 6 bulan!
      final sim = SavingsGoalCalculator.estimateCompletion(
        remainingAmount: 3000000,
        monthlyContribution: 500000,
        now: today,
      )!;
      expect(sim.monthsNeeded, 6);
      expect(sim.estimatedDate, DateTime(2027, 6, 17));
    });

    test('#6 — Multi-Item Transaction Templates save, apply atomically, update balances/useCount, & stay FK-safe', () async {
      final env = await seedEnv();
      final tplId = await db.saveTransactionTemplate(
        name: 'Sarapan Bunderan',
        type: 'expense',
        merchantName: 'Bunderan Telkom',
        defaultWalletId: env.gopayId,
        note: 'Paket pagi',
        items: [
          TemplateItemInput(
            itemName: 'Nasi Kuning',
            quantity: 1,
            unitPrice: 10000,
            categoryId: env.foodCatId,
            pocketId: env.harianId,
          ),
          TemplateItemInput(
            itemName: 'Telur',
            quantity: 2,
            unitPrice: 3000,
            categoryId: env.foodCatId,
            pocketId: env.harianId,
          ),
        ],
      );

      final tpls = await db.getTransactionTemplatesWithItems();
      expect(tpls.length, 1);
      expect(tpls.single.totalAmount, 16000);
      expect(tpls.single.totalQuantity, 3);

      // Terapkan 1-ketuk!
      await db.applyTransactionTemplate(
        templateId: tplId,
        walletId: env.gopayId,
        occurredAt: DateTime(2026, 12, 17, 7, 30),
      );

      expect((await db.getWalletWithBalance(env.gopayId))!.balance, 484000);
      final harianBal = (await db.getActivePockets())
          .firstWhere((p) => p.pocket.id == env.harianId)
          .balance;
      expect(harianBal, 984000);
      final tplsAfter = await db.getTransactionTemplatesWithItems();
      expect(tplsAfter.single.template.useCount, 1);

      final savedTxs = await db.fetchTransactionsPage(limit: 10);
      expect(savedTxs.length, 2);
      expect(
        savedTxs.first.transaction.splitGroupId,
        savedTxs.last.transaction.splitGroupId,
      );
    });

    test('#8 — Filterable Expense Calendar filters accurately by Category, Pos Budget, Wallet, & Income/Expense', () async {
      final env = await seedEnv();
      // 10 Des: Makanan (Pos Harian, GoPay) Rp 25.000
      await db.saveTransactionWithMemory(
        type: 'expense',
        amount: 25000,
        walletId: env.gopayId,
        pocketId: env.harianId,
        categoryId: env.foodCatId,
        itemName: 'Ayam Penyet',
        occurredAt: DateTime(2026, 12, 10, 12, 0),
      );
      // 10 Des: Transport (Pos Date, Mandiri) Rp 40.000
      await db.saveTransactionWithMemory(
        type: 'expense',
        amount: 40000,
        walletId: env.mandiriId,
        pocketId: env.dateId,
        categoryId: env.transCatId,
        itemName: 'Gojek Sipa',
        occurredAt: DateTime(2026, 12, 10, 18, 0),
      );
      // 12 Des: Pemasukan Rp 500.000
      await db.saveTransactionWithMemory(
        type: 'income',
        amount: 500000,
        walletId: env.mandiriId,
        itemName: 'Bonus',
        occurredAt: DateTime(2026, 12, 12, 9, 0),
      );

      // Semua pengeluaran Des
      final allExp = await db.getDailyHeatmapFiltered(
        startDayKey: 20261201,
        endDayKey: 20261231,
        type: 'expense',
      );
      expect(allExp[20261210], 65000);
      expect(allExp[20261212], isNull);

      // Filter khusus Pos Date
      final datePocketMap = await db.getDailyHeatmapFiltered(
        startDayKey: 20261201,
        endDayKey: 20261231,
        type: 'expense',
        pocketId: env.dateId,
      );
      expect(datePocketMap[20261210], 40000);
      final dateDayTxs = await db.fetchTransactionsForDayFiltered(
        dayKey: 20261210,
        type: 'expense',
        pocketId: env.dateId,
      );
      expect(dateDayTxs.length, 1);
      expect(dateDayTxs.single.transaction.itemName, 'Gojek Sipa');

      // Filter khusus Kategori Makanan
      final foodMap = await db.getDailyHeatmapFiltered(
        startDayKey: 20261201,
        endDayKey: 20261231,
        type: 'expense',
        categoryId: env.foodCatId,
      );
      expect(foodMap[20261210], 25000);

      // Filter khusus Pemasukan
      final incMap = await db.getDailyHeatmapFiltered(
        startDayKey: 20261201,
        endDayKey: 20261231,
        type: 'income',
      );
      expect(incMap[20261212], 500000);
      expect(incMap[20261210], isNull);
    });

    test('Backup & Restore v8 preserves qty, unitPrice, attachments, targetDate, templates & stays backward-compatible with v7 JSON', () async {
      final env = await seedEnv();
      await db.updatePocketTarget(
        env.harianId,
        targetAmount: 3000000,
        targetDate: 20270601,
      );
      await db.saveTransactionWithMemory(
        type: 'expense',
        amount: 30000,
        quantity: 2,
        unitPrice: 15000,
        attachmentPath: '/docs/attachments/struk1.jpg',
        walletId: env.gopayId,
        pocketId: env.harianId,
        categoryId: env.foodCatId,
        itemName: 'Es Kopi',
        occurredAt: DateTime(2026, 12, 17, 9, 0),
      );
      await db.saveTransactionTemplate(
        name: 'Kopi Pagi',
        defaultWalletId: env.gopayId,
        items: [
          TemplateItemInput(
            itemName: 'Es Kopi',
            quantity: 2,
            unitPrice: 15000,
            categoryId: env.foodCatId,
            pocketId: env.harianId,
          ),
        ],
      );

      final jsonV8 = await BackupService(db).buildJsonBackup();
      final previewV8 = BackupService(db).parseBackupJson(jsonV8);
      expect(previewV8.schemaVersion, BackupService.currentBackupVersion);

      // 1. Replace mode
      final dbReplace = _openMemoryDb();
      addTearDown(dbReplace.close);
      await BackupService(dbReplace)
          .restoreBackup(previewV8, replaceExisting: true);
      final restoredTx = (await dbReplace.fetchTransactionsPage(limit: 5))
          .single
          .transaction;
      expect(restoredTx.quantity, 2);
      expect(restoredTx.unitPrice, 15000);
      expect(restoredTx.attachmentPath, '/docs/attachments/struk1.jpg');
      expect((await dbReplace.getTransactionTemplatesWithItems()).length, 1);
      final restoredHarian = (await dbReplace.getActivePockets()).firstWhere(
        (p) => p.pocket.name == 'Uang Harian',
      );
      expect(restoredHarian.pocket.targetDate, 20270601);

      // 2. Merge mode
      final dbMerge = _openMemoryDb();
      addTearDown(dbMerge.close);
      await BackupService(dbMerge)
          .restoreBackup(previewV8, replaceExisting: false);
      expect((await dbMerge.getTransactionTemplatesWithItems()).length, 1);

      // 3. Simulasi restore backup lama v7 (tanpa field quantity / templates!)
      final decoded = jsonDecode(jsonV8) as Map<String, dynamic>;
      decoded['backup_version'] = 7;
      final data = decoded['data'] as Map<String, dynamic>;
      data.remove('transaction_templates');
      data.remove('transaction_template_items');
      for (final tx in (data['transactions'] as List)) {
        (tx as Map<String, dynamic>).remove('quantity');
        tx.remove('unitPrice');
        tx.remove('attachmentPath');
      }
      final previewV7 = BackupService(db).parseBackupJson(jsonEncode(decoded));
      final dbFromV7 = _openMemoryDb();
      addTearDown(dbFromV7.close);
      await BackupService(dbFromV7)
          .restoreBackup(previewV7, replaceExisting: true);
      final txFromV7 = (await dbFromV7.fetchTransactionsPage(limit: 5))
          .single
          .transaction;
      expect(txFromV7.quantity, 1); // Aman fallback ke default 1!
    });
  });
}
