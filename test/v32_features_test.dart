import 'package:drift/drift.dart' hide Column, isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/theme/app_theme.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/template_adjustment_helper.dart';
import 'package:sakuin/features/template/template_apply_sheet.dart';
import 'package:sakuin/features/template/template_providers.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('v3.2.0 — Pocket Flow Summary (Neto vs Belanja vs Pindah Pos vs Saldo Awal)', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    ({int startMillis, int endMillis, int startDayKey, int endDayKey})
    monthBounds(int year, int month) {
      final start = DateTime(year, month, 1);
      final end = DateTime(year, month + 1, 0);
      return (
        startMillis: DateTime(
          start.year,
          start.month,
          start.day,
        ).toUtc().millisecondsSinceEpoch,
        endMillis: DateTime(
          end.year,
          end.month,
          end.day,
          23,
          59,
          59,
          999,
        ).toUtc().millisecondsSinceEpoch,
        startDayKey: AppDateUtils.toDayKey(start),
        endDayKey: AppDateUtils.toDayKey(end),
      );
    }

    test('computes exact openingBalance, netInflow, allocationOut, periodExpense, and currentBalance reconciliation', () async {
      final danaId = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'DANA',
              type: 'ewallet',
              icon: 'ewallet',
              color: 0xFF118EEA,
              initialBalance: const Value(3000000),
            ),
          );
      final harianId = await db
          .into(db.walletPockets)
          .insert(
            WalletPocketsCompanion.insert(
              name: 'Uang Harian',
              icon: 'daily',
              color: 0xFF2E7D32,
              sortOrder: const Value(0),
            ),
          );
      final lifestyleId = await db
          .into(db.walletPockets)
          .insert(
            WalletPocketsCompanion.insert(
              name: 'Lifestyle',
              icon: 'bag',
              color: 0xFFF59E0B,
              sortOrder: const Value(1),
            ),
          );
      final dateId = await db
          .into(db.walletPockets)
          .insert(
            WalletPocketsCompanion.insert(
              name: 'Date',
              icon: 'heart',
              color: 0xFFE91E63,
              sortOrder: const Value(2),
            ),
          );
      final foodCatId =
          await db.findCategoryIdByName('Makanan & Minuman', 'expense') ?? 1;

      // Carry-over bulan November: masuk 500rb, belanja 200rb -> openingBalance Des = 300rb
      await db.allocateOrMovePocket(
        fromPocketId: null,
        toPocketId: harianId,
        amount: 500000,
        note: 'Alokasi Nov',
        createdAt: DateTime(2026, 11, 5, 10, 0),
      );
      await db.saveTransactionWithMemory(
        type: 'expense',
        amount: 200000,
        categoryId: foodCatId,
        walletId: danaId,
        pocketId: harianId,
        itemName: 'Belanja Nov',
        occurredAt: DateTime(2026, 11, 20, 12, 0),
      );

      // Bulan Desember:
      // - Masuk 1.400.000 ke Uang Harian
      await db.allocateOrMovePocket(
        fromPocketId: null,
        toPocketId: harianId,
        amount: 1000000,
        note: 'Bagi pemasukan Des',
        createdAt: DateTime(2026, 12, 2, 9, 0),
      );
      await db.saveTransactionWithMemory(
        type: 'income',
        amount: 400000,
        walletId: danaId,
        pocketId: harianId,
        itemName: 'Sangu',
        occurredAt: DateTime(2026, 12, 2, 8, 40),
      );
      // - Pindah keluar 400.000 ke pos lain (Lifestyle 150k, Date 150k, Saldo Bebas 100k)
      await db.allocateOrMovePocket(
        fromPocketId: harianId,
        toPocketId: lifestyleId,
        amount: 150000,
        createdAt: DateTime(2026, 12, 6, 15, 0),
      );
      await db.allocateOrMovePocket(
        fromPocketId: harianId,
        toPocketId: dateId,
        amount: 150000,
        createdAt: DateTime(2026, 12, 7, 12, 0),
      );
      await db.allocateOrMovePocket(
        fromPocketId: harianId,
        toPocketId: null,
        amount: 100000,
        createdAt: DateTime(2026, 12, 8, 18, 0),
      );
      // - Belanja riil 500.000 dari Uang Harian
      await db.saveTransactionWithMemory(
        type: 'expense',
        amount: 320000,
        categoryId: foodCatId,
        walletId: danaId,
        pocketId: harianId,
        itemName: 'Makan Mingguan',
        occurredAt: DateTime(2026, 12, 10, 13, 0),
      );
      await db.saveTransactionWithMemory(
        type: 'expense',
        amount: 180000,
        categoryId: foodCatId,
        walletId: danaId,
        pocketId: harianId,
        itemName: 'Kopi & Jajan',
        occurredAt: DateTime(2026, 12, 14, 16, 0),
      );

      final dec = monthBounds(2026, 12);
      final summary = await db.getPocketInflowSummary(
        startMillis: dec.startMillis,
        endMillis: dec.endMillis,
        startDayKey: dec.startDayKey,
        endDayKey: dec.endDayKey,
      );
      final harian = summary.firstWhere((s) => s.pocketId == harianId);

      expect(harian.openingBalance, 300000);
      expect(harian.totalInflow, 1400000);
      expect(harian.allocationOut, 400000);
      expect(harian.netInflow, 1000000);
      expect(harian.periodExpense, 500000);
      expect(harian.expenseCount, 2);
      expect(harian.periodNetChange, 500000);
      // Exact reconciliation: 300k (awal) + 1.000k (neto) - 500k (belanja) = 800k (sisa)
      expect(harian.currentBalance, 800000);
      expect(
        harian.openingBalance + harian.netInflow - harian.periodExpense,
        harian.currentBalance,
      );

      // Default getPocketInflowEvents (backward-compatible) excludes expenses
      final allocOnlyEvents = await db.getPocketInflowEvents(
        pocketId: harianId,
        startMillis: dec.startMillis,
        endMillis: dec.endMillis,
        startDayKey: dec.startDayKey,
        endDayKey: dec.endDayKey,
      );
      expect(allocOnlyEvents.where((e) => e.kind == 'expense'), isEmpty);
      expect(
        allocOnlyEvents
            .where((e) => e.kind == 'allocation_out')
            .map((e) => e.targetOrSourceName)
            .toSet(),
        containsAll(['Lifestyle', 'Date', 'Saldo Bebas']),
      );

      // includeExpenses: true includes both allocations and expenses
      final allEvents = await db.getPocketInflowEvents(
        pocketId: harianId,
        startMillis: dec.startMillis,
        endMillis: dec.endMillis,
        startDayKey: dec.startDayKey,
        endDayKey: dec.endDayKey,
        includeExpenses: true,
      );
      final expenseEvents = allEvents
          .where((e) => e.kind == 'expense')
          .toList();
      expect(expenseEvents.length, 2);
      expect(expenseEvents.fold<int>(0, (s, e) => s + e.amount), -500000);
    });
  });

  group('v3.2.0 — TemplateAdjustmentHelper & Fuzzy Matching (GoPay Coins / Ongkir)', () {
    List<TransactionTemplateItem> buildGacoanItems() => const [
      TransactionTemplateItem(
        id: 1,
        templateId: 10,
        itemName: 'Mie Gacoan',
        quantity: 2,
        unitPrice: 9500,
        amount: 19000,
        categoryId: 1,
        pocketId: 2,
        note: '',
        sortOrder: 0,
      ),
      TransactionTemplateItem(
        id: 2,
        templateId: 10,
        itemName: 'Dimsum Udang Keju',
        quantity: 2,
        unitPrice: 7000,
        amount: 14000,
        categoryId: 1,
        pocketId: 2,
        note: '',
        sortOrder: 1,
      ),
    ];

    test(
      'GoPay Coins -Rp 20 defaults to proportional and sums to exact Rp 32.980',
      () {
        final items = buildGacoanItems();
        final defaultMode = TemplateAdjustmentHelper.defaultModeFor(
          templateTotal: 33000,
          actualTotal: 32980,
        );
        expect(defaultMode, TemplateAdjustmentMode.proportional);

        final adjusted = TemplateAdjustmentHelper.adjustTemplateItems(
          items,
          actualTotal: 32980,
          mode: defaultMode,
        );
        expect(adjusted.length, 2);
        expect(adjusted.fold<int>(0, (s, i) => s + i.amount), 32980);
        // Both items got proportionally reduced (approx -12 and -8)
        expect(adjusted[0].amount, lessThan(19000));
        expect(adjusted[1].amount, lessThan(14000));
        expect(adjusted[0].quantity, 2);
        expect(adjusted[1].quantity, 2);
      },
    );

    test('largestItem mode trims -Rp 20 only from largest item and keeps others intact', () {
      final items = buildGacoanItems();
      final adjusted = TemplateAdjustmentHelper.adjustTemplateItems(
        items,
        actualTotal: 32980,
        mode: TemplateAdjustmentMode.largestItem,
      );
      expect(adjusted.length, 2);
      expect(adjusted[0].amount, 18980);
      expect(adjusted[1].amount, 14000);
      expect(adjusted.fold<int>(0, (s, i) => s + i.amount), 32980);
    });

    test('extra ongkir (+Rp 4.500) defaults to extraFeeLine without altering Mie & Dimsum prices', () {
      final items = buildGacoanItems();
      final defaultMode = TemplateAdjustmentHelper.defaultModeFor(
        templateTotal: 33000,
        actualTotal: 37500,
      );
      expect(defaultMode, TemplateAdjustmentMode.extraFeeLine);

      final adjusted = TemplateAdjustmentHelper.adjustTemplateItems(
        items,
        actualTotal: 37500,
        mode: defaultMode,
      );
      expect(adjusted.length, 3);
      expect(adjusted[0].amount, 19000);
      expect(adjusted[1].amount, 14000);
      expect(
        adjusted[2].itemName,
        TemplateAdjustmentHelper.defaultExtraFeeLabel,
      );
      expect(adjusted[2].amount, 4500);
      expect(adjusted[2].pocketId, 2);
      expect(adjusted[2].categoryId, 1);
      expect(adjusted.fold<int>(0, (s, i) => s + i.amount), 37500);
    });

    test('TemplateMatcher fuzzy matches GoFood Rp 32.980 against Rp 33.000 template', () {
      final now = DateTime(2026, 12, 21).millisecondsSinceEpoch;
      final gacoan = TransactionTemplateWithItems(
        template: TransactionTemplate(
          id: 10,
          name: 'Paket Mie Gacoan',
          type: 'expense',
          merchantName: 'Mie Gacoan',
          defaultWalletId: null,
          note: '',
          useCount: 3,
          lastUsedAt: now,
          createdAt: now,
        ),
        items: buildGacoanItems(),
      );
      final kopi = TransactionTemplateWithItems(
        template: TransactionTemplate(
          id: 11,
          name: 'Kopi Pagi',
          type: 'expense',
          merchantName: 'Fore Coffee',
          defaultWalletId: null,
          note: '',
          useCount: 5,
          lastUsedAt: now,
          createdAt: now,
        ),
        items: const [
          TransactionTemplateItem(
            id: 3,
            templateId: 11,
            itemName: 'Aren Latte',
            quantity: 1,
            unitPrice: 24000,
            amount: 24000,
            categoryId: 1,
            pocketId: 2,
            note: '',
            sortOrder: 0,
          ),
        ],
      );

      // 1) Even with generic merchant ("Pembayaran QRIS"), Rp 32.980 matches Rp 33.000!
      final bestGeneric = TemplateMatcher.findBestMatch(
        [gacoan, kopi],
        amount: 32980,
        merchantName: 'Pembayaran QRIS',
        type: 'expense',
      );
      expect(bestGeneric?.template.id, 10);
      expect(TemplateMatcher.isNearAmountMatch(gacoan, 32980), isTrue);

      // 2) With merchant "GoFood - Mie Gacoan" & Rp 32.980 -> matches Gacoan
      final bestMerchant = TemplateMatcher.findBestMatch(
        [gacoan, kopi],
        amount: 32980,
        merchantName: 'GoFood - Mie Gacoan',
        type: 'expense',
      );
      expect(bestMerchant?.template.id, 10);

      // 3) Far amount (Rp 120.000) with generic merchant should NOT match
      final noMatch = TemplateMatcher.findBestMatch(
        [gacoan, kopi],
        amount: 120000,
        merchantName: 'Pembayaran QRIS',
        type: 'expense',
      );
      expect(noMatch, isNull);
    });

    test('applyTransactionTemplate with overrideItems records Rp 32.980 while keeping permanent Rp 33.000 template untouched', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() => db.close());

      final gopayId = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'GoPay',
              type: 'ewallet',
              icon: 'ewallet',
              color: 0xFF00AA13,
              initialBalance: const Value(100000),
            ),
          );
      final harianId = await db
          .into(db.walletPockets)
          .insert(
            WalletPocketsCompanion.insert(
              name: 'Uang Harian',
              icon: 'daily',
              color: 0xFF2E7D32,
            ),
          );
      await db.allocateOrMovePocket(
        fromPocketId: null,
        toPocketId: harianId,
        amount: 100000,
      );
      final foodCatId =
          await db.findCategoryIdByName('Makanan & Minuman', 'expense') ?? 1;

      final tplId = await db.saveTransactionTemplate(
        name: 'Paket Mie Gacoan',
        type: 'expense',
        merchantName: 'Mie Gacoan',
        defaultWalletId: gopayId,
        items: [
          TemplateItemInput(
            itemName: 'Mie Gacoan',
            quantity: 2,
            unitPrice: 9500,
            amount: 19000,
            categoryId: foodCatId,
            pocketId: harianId,
          ),
          TemplateItemInput(
            itemName: 'Dimsum Udang Keju',
            quantity: 2,
            unitPrice: 7000,
            amount: 14000,
            categoryId: foodCatId,
            pocketId: harianId,
          ),
        ],
      );

      final loaded = (await db.watchTransactionTemplates().first).first;
      final adjusted = TemplateAdjustmentHelper.adjustTemplateItems(
        loaded.items,
        actualTotal: 32980,
        mode: TemplateAdjustmentMode.proportional,
      );

      await db.applyTransactionTemplate(
        templateId: tplId,
        walletId: gopayId,
        overrideItems: adjusted,
      );

      // Wallet & pocket deducted by exact adjusted amount (32.980)
      final wallets = await db.getWalletsWithBalances();
      expect(wallets.first.balance, 100000 - 32980);
      final pockets = await db.getActivePockets();
      expect(pockets.first.balance, 100000 - 32980);

      // Permanent template in DB is STILL untouched at 33.000, with useCount == 1
      final afterTpl = (await db.watchTransactionTemplates().first).first;
      expect(afterTpl.totalAmount, 33000);
      expect(afterTpl.template.useCount, 1);
      expect(afterTpl.items[0].amount, 19000);
      expect(afterTpl.items[1].amount, 14000);
    });

    test('applyTemplateToTrustFund & createDebtsFromTemplate respect overrideItems without altering permanent template', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() => db.close());

      final gopayId = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'GoPay',
              type: 'ewallet',
              icon: 'ewallet',
              color: 0xFF00AA13,
              initialBalance: const Value(200000),
            ),
          );
      final foodCatId =
          await db.findCategoryIdByName('Makanan & Minuman', 'expense') ?? 1;

      final tplId = await db.saveTransactionTemplate(
        name: 'Paket Mie Gacoan',
        type: 'expense',
        merchantName: 'Mie Gacoan',
        defaultWalletId: gopayId,
        items: [
          TemplateItemInput(
            itemName: 'Mie Gacoan',
            quantity: 2,
            unitPrice: 9500,
            amount: 19000,
            categoryId: foodCatId,
          ),
          TemplateItemInput(
            itemName: 'Dimsum Udang Keju',
            quantity: 2,
            unitPrice: 7000,
            amount: 14000,
            categoryId: foodCatId,
          ),
        ],
      );

      final loaded = (await db.watchTransactionTemplates().first).first;

      // 1) Dana Titipan with GoPay Coins -Rp 20 -> total 32.980
      final fundId = await db.saveTrustFund(
        title: 'Liburan Bunda',
        ownerName: 'Bunda',
        color: 0xFF009688,
        initialDepositAmount: 100000,
        initialWalletId: gopayId,
      );
      final discountedItems = TemplateAdjustmentHelper.adjustTemplateItems(
        loaded.items,
        actualTotal: 32980,
        mode: TemplateAdjustmentMode.proportional,
      );
      final trustEntryIds = await db.applyTemplateToTrustFund(
        templateId: tplId,
        trustFundId: fundId,
        walletId: gopayId,
        overrideItems: discountedItems,
      );
      expect(trustEntryIds.length, 2);
      final fundSummary = await db.getTrustFundWithSummary(fundId);
      expect(fundSummary!.balance, 100000 - 32980);

      // 2) Hutang split per item with extra ongkir +Rp 4.500 -> 3 debts totaling 37.500
      final ongkirItems = TemplateAdjustmentHelper.adjustTemplateItems(
        loaded.items,
        actualTotal: 37500,
        mode: TemplateAdjustmentMode.extraFeeLine,
      );
      final debtIds = await db.createDebtsFromTemplate(
        templateId: tplId,
        personName: 'Biyu',
        direction: 'they_owe',
        createdAt: DateTime(2026, 12, 21, 10, 0),
        splitPerItem: true,
        overrideItems: ongkirItems,
      );
      expect(debtIds.length, 3);
      final debts = await db.getDebtsWithSummary();
      expect(debts.fold<int>(0, (s, d) => s + d.debt.principal), 37500);

      // Permanent template stays 100% untouched at 33.000
      final afterTpl = (await db.watchTransactionTemplates().first).first;
      expect(afterTpl.totalAmount, 33000);
      expect(afterTpl.items.length, 2);
    });
  });

  group('v3.2.0 — showApplyTemplateSheet Widget Smoke Tests (360px Dark & Light)', () {
    final now = DateTime(2026, 12, 21).millisecondsSinceEpoch;
    final sampleTemplate = TransactionTemplateWithItems(
      template: TransactionTemplate(
        id: 1,
        name: 'Paket Mie Gacoan',
        type: 'expense',
        merchantName: 'Mie Gacoan',
        defaultWalletId: 1,
        note: '',
        useCount: 2,
        lastUsedAt: now,
        createdAt: now,
      ),
      items: const [
        TransactionTemplateItem(
          id: 1,
          templateId: 1,
          itemName: 'Mie Gacoan',
          quantity: 2,
          unitPrice: 9500,
          amount: 19000,
          categoryId: 1,
          pocketId: 1,
          note: '',
          sortOrder: 0,
        ),
        TransactionTemplateItem(
          id: 2,
          templateId: 1,
          itemName: 'Dimsum Udang Keju',
          quantity: 2,
          unitPrice: 7000,
          amount: 14000,
          categoryId: 1,
          pocketId: 1,
          note: '',
          sortOrder: 1,
        ),
      ],
    );
    final sampleWallets = [
      WalletWithBalance(
        wallet: Wallet(
          id: 1,
          name: 'GoPay',
          type: 'ewallet',
          icon: 'ewallet',
          color: 0xFF00AA13,
          initialBalance: 200000,
          includeInTotal: true,
          isArchived: false,
          sortOrder: 0,
        ),
        balance: 200000,
      ),
    ];

    for (final mode in [ThemeMode.dark, ThemeMode.light]) {
      testWidgets(
        'renders proportional discount (-Rp 20) & extra ongkir (+Rp 4.500) cleanly in $mode at 360x780',
        (tester) async {
          tester.view.physicalSize = const Size(360, 780);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          TemplateApplyResult? capturedResult;

          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(
                theme: AppTheme.lightTheme,
                darkTheme: AppTheme.darkTheme,
                themeMode: mode,
                home: Builder(
                  builder: (ctx) => Scaffold(
                    body: Center(
                      child: ElevatedButton(
                        onPressed: () async {
                          capturedResult = await showApplyTemplateSheet(
                            ctx,
                            template: sampleTemplate,
                            wallets: sampleWallets,
                            initialWalletId: 1,
                            initialActualAmount: 32980,
                            primaryLabel: 'Simpan',
                          );
                        },
                        child: const Text('Buka'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );

          await tester.tap(find.text('Buka'));
          await tester.pumpAndSettle();

          expect(find.text('Paket "Paket Mie Gacoan"'), findsOneWidget);
          expect(find.text('- Potongan / Diskon'), findsOneWidget);
          expect(find.text('+ Ongkir / Layanan'), findsOneWidget);
          expect(find.text('Bagi proporsional'), findsOneWidget);
          expect(find.text('Potong 1 item terbesar'), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Test quick "+ Ongkir / Layanan" chip -> type 4500 -> adds Ongkir line automatically!
          await tester.tap(find.text('+ Ongkir / Layanan'));
          await tester.pumpAndSettle();
          await tester.enterText(
            find.widgetWithText(TextField, 'Nominal ongkir / biaya tambahan'),
            '4500',
          );
          await tester.pumpAndSettle();
          expect(find.text('Ongkir / Biaya Layanan'), findsOneWidget);

          // Switch back to "- Potongan / Diskon" -> type 20 -> exact 32.980
          await tester.tap(find.text('- Potongan / Diskon'));
          await tester.pumpAndSettle();
          await tester.enterText(
            find.widgetWithText(TextField, 'Nominal potongan / koin / diskon'),
            '20',
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Confirm apply -> returns exact adjusted items summing to 32.980
          await tester.tap(find.textContaining('Simpan'));
          await tester.pumpAndSettle();

          expect(capturedResult, isNotNull);
          expect(capturedResult!.action, 'apply');
          expect(capturedResult!.wasAdjusted, isTrue);
          expect(capturedResult!.actualAmount, 32980);
          expect(
            capturedResult!.adjustedItems.fold<int>(0, (s, i) => s + i.amount),
            32980,
          );
        },
      );
    }
  });
}
