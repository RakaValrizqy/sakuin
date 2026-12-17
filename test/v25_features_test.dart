import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/income_allocation_calculator.dart';
import 'package:sakuin/features/wallet/income_allocation_sheet.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('v2.5.0 — Pocket Inflow, Auto-Tambal & Sapu Sisa, Potong Silang Utang', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    Future<
      ({
        int gopayId,
        int bniId,
        int harianId,
        int tabunganId,
        int dateId,
        int foodCatId,
        int salaryCatId,
      })
    >
    seedEnv({int gopayInitial = 500000, int bniInitial = 1000000}) async {
      final gopayId = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'GoPay',
              type: 'ewallet',
              icon: 'ewallet',
              color: 0xFF00AA13,
              initialBalance: Value(gopayInitial),
            ),
          );
      final bniId = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'BNI',
              type: 'bank',
              icon: 'bank',
              color: 0xFFE65100,
              initialBalance: Value(bniInitial),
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
      final tabunganId = await db
          .into(db.walletPockets)
          .insert(
            WalletPocketsCompanion.insert(
              name: 'Tabungan',
              icon: 'savings',
              color: 0xFF1565C0,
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
      final salaryCatId =
          await db.findCategoryIdByName('Gaji', 'income') ??
          await db
              .into(db.categories)
              .insert(
                CategoriesCompanion.insert(
                  name: 'Gaji',
                  type: 'income',
                  icon: 'salary',
                  color: 0xFF10B981,
                ),
              );
      return (
        gopayId: gopayId,
        bniId: bniId,
        harianId: harianId,
        tabunganId: tabunganId,
        dateId: dateId,
        foodCatId: foodCatId,
        salaryCatId: salaryCatId,
      );
    }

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

    // =========================================================================
    // FEATURE 1: Pocket Inflow Reporting
    // =========================================================================

    group('Feature 1 — Pocket Inflow Reporting', () {
      test('getPocketInflowSummary & getPocketInflowEvents aggregate allocations in/out and direct income across months accurately', () async {
        final env = await seedEnv();

        // --- Oktober 2026 ---
        await db.allocateOrMovePocket(
          fromPocketId: null,
          toPocketId: env.tabunganId,
          amount: 500000,
          note: 'Tabung gaji Okt',
          createdAt: DateTime(2026, 10, 5, 10, 0),
        );
        await db.allocateOrMovePocket(
          fromPocketId: null,
          toPocketId: env.harianId,
          amount: 1000000,
          note: 'Budget harian Okt',
          createdAt: DateTime(2026, 10, 5, 10, 5),
        );

        // --- November 2026 ---
        // 1) Alokasi dari Saldo Bebas ke Tabungan (+800k)
        await db.allocateOrMovePocket(
          fromPocketId: null,
          toPocketId: env.tabunganId,
          amount: 800000,
          note: 'Bagi pemasukan Nov',
          createdAt: DateTime(2026, 11, 2, 9, 0),
        );
        // 2) Alokasi dari Saldo Bebas ke Uang Harian (+1.200k)
        await db.allocateOrMovePocket(
          fromPocketId: null,
          toPocketId: env.harianId,
          amount: 1200000,
          note: 'Bagi pemasukan Nov',
          createdAt: DateTime(2026, 11, 2, 9, 5),
        );
        // 3) Sapu sisa dari Uang Harian ke Tabungan (+250k ke Tabungan, -250k dari Harian)
        await db.allocateOrMovePocket(
          fromPocketId: env.harianId,
          toPocketId: env.tabunganId,
          amount: 250000,
          note: 'Sapu sisa Oktober',
          createdAt: DateTime(2026, 11, 3, 12, 0),
        );
        // 4) Tarik sebagian dari Tabungan ke Saldo Bebas (-100k)
        await db.allocateOrMovePocket(
          fromPocketId: env.tabunganId,
          toPocketId: null,
          amount: 100000,
          note: 'Tarik darurat kecil',
          createdAt: DateTime(2026, 11, 10, 15, 0),
        );
        // 5) Pemasukan langsung ke Tabungan (bonus bunga +150k)
        await db.saveTransactionWithMemory(
          type: 'income',
          amount: 150000,
          categoryId: env.salaryCatId,
          walletId: env.bniId,
          pocketId: env.tabunganId,
          itemName: 'Bonus Cashback',
          note: 'Langsung ke tabungan',
          occurredAt: DateTime(2026, 11, 15, 18, 30),
        );

        final nov = monthBounds(2026, 11);
        final summary = await db.getPocketInflowSummary(
          startMillis: nov.startMillis,
          endMillis: nov.endMillis,
          startDayKey: nov.startDayKey,
          endDayKey: nov.endDayKey,
        );

        expect(summary.length, 3);
        // Sorted descending by totalInflow:
        // Tabungan: allocIn = 800k + 250k = 1.050k, directIncome = 150k => totalInflow = 1.200k
        // Uang Harian: allocIn = 1.200k, directIncome = 0 => totalInflow = 1.200k (sortOrder 0 < 1)
        // Date: totalInflow = 0
        expect(summary[0].pocketId, env.harianId);
        expect(summary[0].allocationIn, 1200000);
        expect(summary[0].directIncome, 0);
        expect(summary[0].allocationOut, 250000);
        expect(summary[0].totalInflow, 1200000);
        expect(summary[0].netInflow, 950000);
        expect(summary[0].entryCount, 2);

        expect(summary[1].pocketId, env.tabunganId);
        expect(summary[1].allocationIn, 1050000);
        expect(summary[1].directIncome, 150000);
        expect(summary[1].allocationOut, 100000);
        expect(summary[1].totalInflow, 1200000);
        expect(summary[1].netInflow, 1100000);
        expect(summary[1].entryCount, 4);
        // Current balance across Oct + Nov: 500k + 800k + 250k - 100k + 150k = 1.600k
        expect(summary[1].currentBalance, 1600000);

        expect(summary[2].pocketId, env.dateId);
        expect(summary[2].totalInflow, 0);
        expect(summary[2].entryCount, 0);

        // Check getPocketInflowEvents for Tabungan in November (newest first!)
        final events = await db.getPocketInflowEvents(
          pocketId: env.tabunganId,
          startMillis: nov.startMillis,
          endMillis: nov.endMillis,
          startDayKey: nov.startDayKey,
          endDayKey: nov.endDayKey,
        );
        expect(events.length, 4);
        expect(events[0].kind, 'direct_income');
        expect(events[0].title, 'Bonus Cashback');
        expect(events[0].amount, 150000);

        expect(events[1].kind, 'allocation_out');
        expect(events[1].title, 'Ke Saldo Bebas');
        expect(events[1].subtitle, 'Tarik darurat kecil');
        expect(events[1].amount, -100000);

        expect(events[2].kind, 'allocation_in');
        expect(events[2].title, 'Dari Uang Harian');
        expect(events[2].subtitle, 'Sapu sisa Oktober');
        expect(events[2].amount, 250000);

        expect(events[3].kind, 'allocation_in');
        expect(events[3].title, 'Dari Saldo Bebas');
        expect(events[3].amount, 800000);
      });

      test('getPocketMonthlyInflowHistory computes multi-month history across Tabungan and other pockets', () async {
        final env = await seedEnv();

        // 3 monthly periods: Sep, Oct, Nov 2026
        final periods = [
          DatePeriod(
            start: DateTime(2026, 9, 1),
            end: DateTime(2026, 9, 30),
            label: 'Sep 2026',
          ),
          DatePeriod(
            start: DateTime(2026, 10, 1),
            end: DateTime(2026, 10, 31),
            label: 'Okt 2026',
          ),
          DatePeriod(
            start: DateTime(2026, 11, 1),
            end: DateTime(2026, 11, 30),
            label: 'Nov 2026',
          ),
        ];

        // Sep: Tabungan +400k (alloc), Date +200k
        await db.allocateOrMovePocket(
          fromPocketId: null,
          toPocketId: env.tabunganId,
          amount: 400000,
          createdAt: DateTime(2026, 9, 5, 10, 0),
        );
        await db.allocateOrMovePocket(
          fromPocketId: null,
          toPocketId: env.dateId,
          amount: 200000,
          createdAt: DateTime(2026, 9, 6, 10, 0),
        );

        // Oct: Tabungan 0 inflow, -50k outflow; Date +300k direct income
        await db.allocateOrMovePocket(
          fromPocketId: env.tabunganId,
          toPocketId: null,
          amount: 50000,
          createdAt: DateTime(2026, 10, 12, 10, 0),
        );
        await db.saveTransactionWithMemory(
          type: 'income',
          amount: 300000,
          categoryId: env.salaryCatId,
          walletId: env.gopayId,
          pocketId: env.dateId,
          itemName: 'Patungan Date',
          occurredAt: DateTime(2026, 10, 18, 12, 0),
        );

        // Nov: Tabungan +600k (alloc) + 100k (direct) - 150k (outflow) = net 550k
        await db.allocateOrMovePocket(
          fromPocketId: null,
          toPocketId: env.tabunganId,
          amount: 600000,
          createdAt: DateTime(2026, 11, 1, 10, 0),
        );
        await db.saveTransactionWithMemory(
          type: 'income',
          amount: 100000,
          categoryId: env.salaryCatId,
          walletId: env.bniId,
          pocketId: env.tabunganId,
          itemName: 'Bunga Tabungan',
          occurredAt: DateTime(2026, 11, 20, 14, 0),
        );
        await db.allocateOrMovePocket(
          fromPocketId: env.tabunganId,
          toPocketId: env.harianId,
          amount: 150000,
          createdAt: DateTime(2026, 11, 25, 14, 0),
        );

        final tabunganHistory = await db.getPocketMonthlyInflowHistory(
          pocketId: env.tabunganId,
          periods: periods,
        );
        expect(tabunganHistory.length, 3);
        expect(tabunganHistory[0].label, 'Sep 2026');
        expect(tabunganHistory[0].inflow, 400000);
        expect(tabunganHistory[0].outflow, 0);
        expect(tabunganHistory[0].net, 400000);

        expect(tabunganHistory[1].label, 'Okt 2026');
        expect(tabunganHistory[1].inflow, 0);
        expect(tabunganHistory[1].outflow, 50000);
        expect(tabunganHistory[1].net, -50000);

        expect(tabunganHistory[2].label, 'Nov 2026');
        expect(tabunganHistory[2].inflow, 700000);
        expect(tabunganHistory[2].outflow, 150000);
        expect(tabunganHistory[2].net, 550000);

        final dateHistory = await db.getPocketMonthlyInflowHistory(
          pocketId: env.dateId,
          periods: periods,
        );
        expect(dateHistory[0].inflow, 200000);
        expect(dateHistory[1].inflow, 300000);
        expect(dateHistory[2].inflow, 0);
      });
    });

    // =========================================================================
    // FEATURE 2: Auto-Tambal Pos Minus & Sapu Sisa ke Tabungan
    // =========================================================================

    group('Feature 2 — Auto-Tambal Pos Minus & Sapu Sisa ke Tabungan', () {
      test('Auto-tambal negative pocket (-120k -> 0) and splits remaining income across pockets atomically', () async {
        final env = await seedEnv(gopayInitial: 500000, bniInitial: 0);
        final container = ProviderContainer(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        // Buat Uang Harian minus -120.000 (belanja 120k tanpa alokasi sebelumnya)
        await db.saveTransactionWithMemory(
          type: 'expense',
          amount: 120000,
          categoryId: env.foodCatId,
          walletId: env.gopayId,
          pocketId: env.harianId,
          itemName: 'Makan akhir bulan',
          occurredAt: DateTime(2026, 11, 29, 12, 0),
        );

        var pockets = await db.getActivePockets();
        expect(
          pockets.firstWhere((p) => p.pocket.id == env.harianId).balance,
          -120000,
        );

        // Pemasukan baru masuk Rp 1.000.000 ke BNI (masuk Saldo Bebas dulu)
        const incomeAmount = 1000000;
        await db.saveTransactionWithMemory(
          type: 'income',
          amount: incomeAmount,
          categoryId: env.salaryCatId,
          walletId: env.bniId,
          pocketId: null,
          itemName: 'Gaji Desember',
          occurredAt: DateTime(2026, 12, 1, 9, 0),
        );

        // 1) Verifikasi pure planner computeDeficitTopUpPlan (enabled: true)
        final plan = computeDeficitTopUpPlan(
          incomeAmount: incomeAmount,
          pockets: pockets,
          enabled: true,
        );
        expect(plan.hasDeficit, isTrue);
        expect(plan.totalDeficit, 120000);
        expect(plan.tambalByPocketId[env.harianId], 120000);
        expect(plan.tambalTotal, 120000);
        expect(plan.distributableAmount, 880000);
        expect(plan.isCapped, isFalse);

        // Verifikasi juga saat income < totalDeficit (capped)
        final cappedPlan = computeDeficitTopUpPlan(
          incomeAmount: 80000,
          pockets: pockets,
          enabled: true,
        );
        expect(cappedPlan.isCapped, isTrue);
        expect(cappedPlan.tambalByPocketId[env.harianId], 80000);
        expect(cappedPlan.distributableAmount, 0);

        // Verifikasi saat disabled
        final disabledPlan = computeDeficitTopUpPlan(
          incomeAmount: incomeAmount,
          pockets: pockets,
          enabled: false,
        );
        expect(disabledPlan.tambalTotal, 0);
        expect(disabledPlan.distributableAmount, incomeAmount);

        // 2) Bagi sisa 880.000: 50% Uang Harian (440k), 30% Tabungan (264k), 20% Saldo Bebas (176k)
        final split = IncomeAllocationCalculator.calculate(
          incomeAmount: plan.distributableAmount,
          pocketIds: [env.harianId, env.tabunganId, env.dateId],
          rawPercentByPocketId: {env.harianId: 50, env.tabunganId: 30},
        );
        expect(split.amountByPocketId[env.harianId], 440000);
        expect(split.amountByPocketId[env.tabunganId], 264000);
        expect(split.unallocatedAmount, 176000);

        // 3) Eksekusi batch atomik melalui WalletActions.allocateBatchToPockets
        final walletActions = container.read(walletActionsProvider);
        await walletActions.allocateBatchToPockets([
          for (final e in plan.tambalByPocketId.entries)
            (
              fromPocketId: null,
              toPocketId: e.key,
              amount: e.value,
              note: 'Tambal pos minus dari pemasukan',
            ),
          for (final e in split.amountByPocketId.entries)
            if (e.value > 0)
              (
                fromPocketId: null,
                toPocketId: e.key,
                amount: e.value,
                note: 'Bagi pemasukan: Gaji Desember',
              ),
        ], walletId: env.bniId);

        // 4) Cek saldo akhir setiap pos:
        // Uang Harian: -120k + 120k (tambal -> 0) + 440k = 440k
        // Tabungan: 0 + 264k = 264k
        // Total dompet = 500k - 120k + 1.000k = 1.380k
        // Saldo Bebas Global = 1.380k - (440k + 264k) = 676k (= 500k awal + 176k unallocated!)
        pockets = await db.getActivePockets();
        expect(
          pockets.firstWhere((p) => p.pocket.id == env.harianId).balance,
          440000,
        );
        expect(
          pockets.firstWhere((p) => p.pocket.id == env.tabunganId).balance,
          264000,
        );
        final unalloc = await db.getGlobalUnallocatedBalance();
        expect(unalloc, 676000);

        // Audit Saldo Bebas Global cocok 100% dengan SQL
        final audit = await db.getGlobalUnallocatedAuditEvents();
        expect(audit.first.runningBalanceAfter, unalloc);
      });

      test('Sapu Sisa (sweepPocketToPocket) moves leftover Uang Harian -> Tabungan while preserving exact total & unallocated balance', () async {
        final env = await seedEnv(gopayInitial: 500000, bniInitial: 1000000);
        final container = ProviderContainer(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        // Alokasi awal: Uang Harian 400k, Tabungan 300k (Saldo Bebas = 1.500k - 700k = 800k)
        await db.allocateOrMovePocket(
          fromPocketId: null,
          toPocketId: env.harianId,
          amount: 400000,
          note: 'Budget bulan lalu',
        );
        await db.allocateOrMovePocket(
          fromPocketId: null,
          toPocketId: env.tabunganId,
          amount: 300000,
          note: 'Tabungan awal',
        );
        // Pakai 150k dari Uang Harian -> sisa 250k
        await db.saveTransactionWithMemory(
          type: 'expense',
          amount: 150000,
          categoryId: env.foodCatId,
          walletId: env.gopayId,
          pocketId: env.harianId,
          itemName: 'Belanja mingguan',
          occurredAt: DateTime.now(),
        );

        final totalWalletBefore =
            (await db.getWalletWithBalance(env.gopayId))!.balance +
            (await db.getWalletWithBalance(env.bniId))!.balance;
        final unallocBefore = await db.getGlobalUnallocatedBalance();
        expect(totalWalletBefore, 1350000);
        expect(unallocBefore, 800000);

        // Sapu sisa 250k dari Uang Harian ke Tabungan
        final walletActions = container.read(walletActionsProvider);
        await walletActions.sweepPocketToPocket(
          fromPocketId: env.harianId,
          toPocketId: env.tabunganId,
          amount: 250000,
          note: 'Sapu sisa Uang Harian ke Tabungan',
        );

        final pocketsAfter = await db.getActivePockets();
        expect(
          pocketsAfter.firstWhere((p) => p.pocket.id == env.harianId).balance,
          0,
        );
        expect(
          pocketsAfter.firstWhere((p) => p.pocket.id == env.tabunganId).balance,
          550000,
        );

        // Total dompet & Saldo Bebas Global TIDAK berubah sama sekali!
        final totalWalletAfter =
            (await db.getWalletWithBalance(env.gopayId))!.balance +
            (await db.getWalletWithBalance(env.bniId))!.balance;
        final unallocAfter = await db.getGlobalUnallocatedBalance();
        expect(totalWalletAfter, totalWalletBefore);
        expect(unallocAfter, unallocBefore);

        final audit = await db.getGlobalUnallocatedAuditEvents();
        expect(audit.first.runningBalanceAfter, unallocAfter);
      });
    });

    // =========================================================================
    // FEATURE 3: Potong Silang / Imbang Utang-Piutang (Skenario Biyu)
    // =========================================================================

    group('Feature 3 — Potong Silang Utang-Piutang (offsetPersonDebts)', () {
      test('Biyu scenario (22rb [15k+7k] they_owe vs 19rb i_owe) with recordIOweAsExpense: true — wallet neutral, report +19k, ledger & audit exact, symmetric delete reopens debts', () async {
        final env = await seedEnv(gopayInitial: 500000, bniInitial: 0);
        final biyu = await db.findOrCreatePerson('biyu');
        expect(biyu.name, 'Biyu');

        // 2 item Piutang (they_owe) dari GoPay: 15rb + 7rb = 22rb
        final theyOwe1 = await db
            .into(db.debts)
            .insert(
              DebtsCompanion.insert(
                personId: biyu.id,
                direction: 'they_owe',
                principal: 15000,
                note: const Value('talangan kopi'),
                createdAt: DateTime(
                  2026,
                  12,
                  10,
                  10,
                  0,
                ).toUtc().millisecondsSinceEpoch,
                walletId: Value(env.gopayId),
                pocketId: const Value(null),
              ),
            );
        final theyOwe2 = await db
            .into(db.debts)
            .insert(
              DebtsCompanion.insert(
                personId: biyu.id,
                direction: 'they_owe',
                principal: 7000,
                note: const Value('talangan parkir'),
                createdAt: DateTime(
                  2026,
                  12,
                  11,
                  10,
                  0,
                ).toUtc().millisecondsSinceEpoch,
                walletId: Value(env.gopayId),
                pocketId: const Value(null),
              ),
            );
        // 1 item Hutang Saya (i_owe) ke Biyu: 19rb (Biyu bayarin makan)
        final iOwe1 = await db
            .into(db.debts)
            .insert(
              DebtsCompanion.insert(
                personId: biyu.id,
                direction: 'i_owe',
                principal: 19000,
                note: const Value('ayam geprek'),
                createdAt: DateTime(
                  2026,
                  12,
                  12,
                  12,
                  0,
                ).toUtc().millisecondsSinceEpoch,
                walletId: const Value(null),
                pocketId: const Value(null),
              ),
            );

        // Sebelum potong silang: GoPay = 500k - 22k = 478k
        expect((await db.getWalletWithBalance(env.gopayId))!.balance, 478000);
        final unallocBefore = await db.getGlobalUnallocatedBalance();
        expect(unallocBefore, 478000);

        // Jalankan Potong Silang dengan recordIOweAsExpense = true
        final offsetRes = await db.offsetPersonDebts(
          personId: biyu.id,
          occurredAt: DateTime(2026, 12, 14, 15, 0),
          recordIOweAsExpense: true,
          categoryId: env.foodCatId,
          expensePocketId: null,
        );

        expect(offsetRes.offsetAmount, 19000);
        expect(offsetRes.iOwePaymentIds.length, 1);
        expect(offsetRes.theyOwePaymentIds.length, 2);
        expect(offsetRes.expenseTxIds.length, 2);
        expect(offsetRes.splitGroupId, isNotNull);

        // 1) GoPay wallet delta = 0 (tetap 478.000!)
        expect((await db.getWalletWithBalance(env.gopayId))!.balance, 478000);

        // 2) Expense Report = +19.000 (Income = 0)
        final dec = monthBounds(2026, 12);
        final summary = await db.getPeriodSummary(
          dec.startDayKey,
          dec.endDayKey,
        );
        expect(summary.expense, 19000);
        expect(summary.income, 0);

        // 3) Status utang: i_owe settled, they_owe1 settled, they_owe2 open sisa 3rb
        final biyuDebts = await db.getDebtsWithSummary(personId: biyu.id);
        final dIOwe = biyuDebts.firstWhere((d) => d.debt.id == iOwe1);
        final dThey1 = biyuDebts.firstWhere((d) => d.debt.id == theyOwe1);
        final dThey2 = biyuDebts.firstWhere((d) => d.debt.id == theyOwe2);

        expect(dIOwe.debt.status, 'settled');
        expect(dIOwe.remaining, 0);
        expect(dThey1.debt.status, 'settled');
        expect(dThey1.remaining, 0);
        expect(dThey2.debt.status, 'open');
        expect(dThey2.remaining, 3000);

        // 4) getWalletFullLedger running balance 1:1 exact (478k), tanpa baris mirror offset!
        final ledger = await db.getWalletFullLedger(env.gopayId);
        expect(ledger.first.runningBalanceAfter, 478000);
        // Hanya: Saldo Awal (+500k), Piutang 1 (-15k), Piutang 2 (-7k) = 3 baris!
        expect(ledger.length, 3);

        // 5) getGlobalUnallocatedAuditEvents running balance 100% exact
        final unallocAfter = await db.getGlobalUnallocatedBalance();
        expect(unallocAfter, unallocBefore);
        final audit = await db.getGlobalUnallocatedAuditEvents();
        expect(audit.first.runningBalanceAfter, unallocAfter);

        // 6) Hapus transaksi expense offset -> secara simetris membuka kembali seluruh utang!
        await db.deleteTransactionsByIds(offsetRes.expenseTxIds);

        final reopened = await db.getDebtsWithSummary(personId: biyu.id);
        expect(
          reopened.firstWhere((d) => d.debt.id == iOwe1).debt.status,
          'open',
        );
        expect(reopened.firstWhere((d) => d.debt.id == iOwe1).remaining, 19000);
        expect(
          reopened.firstWhere((d) => d.debt.id == theyOwe1).debt.status,
          'open',
        );
        expect(
          reopened.firstWhere((d) => d.debt.id == theyOwe1).remaining,
          15000,
        );
        expect(
          reopened.firstWhere((d) => d.debt.id == theyOwe2).debt.status,
          'open',
        );
        expect(
          reopened.firstWhere((d) => d.debt.id == theyOwe2).remaining,
          7000,
        );
        // Dompet tetap 478k & Expense Report kembali 0
        expect((await db.getWalletWithBalance(env.gopayId))!.balance, 478000);
        expect(
          (await db.getPeriodSummary(dec.startDayKey, dec.endDayKey)).expense,
          0,
        );
        expect(
          (await db.getWalletFullLedger(env.gopayId)).first.runningBalanceAfter,
          478000,
        );
        expect(
          (await db.getGlobalUnallocatedAuditEvents())
              .first
              .runningBalanceAfter,
          await db.getGlobalUnallocatedBalance(),
        );
      });

      test('Biyu scenario with recordIOweAsExpense: false — wallet delta 0, report 0, remaining 3rb', () async {
        final env = await seedEnv(gopayInitial: 500000, bniInitial: 0);
        final biyu = await db.findOrCreatePerson('Biyu');

        final theyOwe1 = await db
            .into(db.debts)
            .insert(
              DebtsCompanion.insert(
                personId: biyu.id,
                direction: 'they_owe',
                principal: 15000,
                note: const Value('kopi'),
                createdAt: DateTime(
                  2026,
                  12,
                  10,
                ).toUtc().millisecondsSinceEpoch,
                walletId: Value(env.gopayId),
              ),
            );
        final theyOwe2 = await db
            .into(db.debts)
            .insert(
              DebtsCompanion.insert(
                personId: biyu.id,
                direction: 'they_owe',
                principal: 7000,
                note: const Value('parkir'),
                createdAt: DateTime(
                  2026,
                  12,
                  11,
                ).toUtc().millisecondsSinceEpoch,
                walletId: Value(env.gopayId),
              ),
            );
        final iOwe1 = await db
            .into(db.debts)
            .insert(
              DebtsCompanion.insert(
                personId: biyu.id,
                direction: 'i_owe',
                principal: 19000,
                note: const Value('makan siang'),
                createdAt: DateTime(
                  2026,
                  12,
                  12,
                ).toUtc().millisecondsSinceEpoch,
              ),
            );

        final res = await db.offsetPersonDebts(
          personId: biyu.id,
          occurredAt: DateTime(2026, 12, 14, 15, 0),
          recordIOweAsExpense: false,
        );

        expect(res.offsetAmount, 19000);
        expect(res.expenseTxIds, isEmpty);
        expect(res.splitGroupId, isNull);
        expect(res.iOwePaymentIds.length, 1);
        expect(res.theyOwePaymentIds.length, 2);

        // Dompet tetap 478k (delta 0), Expense Report = 0
        expect((await db.getWalletWithBalance(env.gopayId))!.balance, 478000);
        final dec = monthBounds(2026, 12);
        final summary = await db.getPeriodSummary(
          dec.startDayKey,
          dec.endDayKey,
        );
        expect(summary.expense, 0);
        expect(summary.income, 0);

        final biyuDebts = await db.getDebtsWithSummary(personId: biyu.id);
        expect(
          biyuDebts.firstWhere((d) => d.debt.id == iOwe1).debt.status,
          'settled',
        );
        expect(
          biyuDebts.firstWhere((d) => d.debt.id == theyOwe1).debt.status,
          'settled',
        );
        expect(
          biyuDebts.firstWhere((d) => d.debt.id == theyOwe2).remaining,
          3000,
        );
      });

      test('Paying remaining 3rb after Biyu offset brings wallet net -19k, expense report 19k, debts 0, ledger & audit 100% exact', () async {
        final env = await seedEnv(gopayInitial: 500000, bniInitial: 0);
        final biyu = await db.findOrCreatePerson('Biyu');

        await db
            .into(db.debts)
            .insert(
              DebtsCompanion.insert(
                personId: biyu.id,
                direction: 'they_owe',
                principal: 15000,
                note: const Value('kopi'),
                createdAt: DateTime(
                  2026,
                  12,
                  10,
                ).toUtc().millisecondsSinceEpoch,
                walletId: Value(env.gopayId),
              ),
            );
        final theyOwe2 = await db
            .into(db.debts)
            .insert(
              DebtsCompanion.insert(
                personId: biyu.id,
                direction: 'they_owe',
                principal: 7000,
                note: const Value('parkir'),
                createdAt: DateTime(
                  2026,
                  12,
                  11,
                ).toUtc().millisecondsSinceEpoch,
                walletId: Value(env.gopayId),
              ),
            );
        await db
            .into(db.debts)
            .insert(
              DebtsCompanion.insert(
                personId: biyu.id,
                direction: 'i_owe',
                principal: 19000,
                note: const Value('ayam geprek'),
                createdAt: DateTime(
                  2026,
                  12,
                  12,
                ).toUtc().millisecondsSinceEpoch,
              ),
            );

        // 1) Potong silang 19rb (catat sebagai pengeluaran)
        await db.offsetPersonDebts(
          personId: biyu.id,
          occurredAt: DateTime(2026, 12, 14, 15, 0),
          recordIOweAsExpense: true,
          categoryId: env.foodCatId,
        );
        expect((await db.getWalletWithBalance(env.gopayId))!.balance, 478000);

        // 2) Biyu melunasi sisa 3rb ke GoPay
        await db.batchSettleDebts(
          items: [
            BatchSettleDebtItemInput(
              debtId: theyOwe2,
              amount: 3000,
              itemName: 'Sisa piutang parkir',
            ),
          ],
          paidAt: DateTime(2026, 12, 14, 15, 5),
          walletId: env.gopayId,
          pocketId: null,
          recordAsExpense: false,
          note: 'Pelunasan selisih 3rb dari Biyu',
        );

        // 3) Verifikasi akhir 100% seimbang:
        // - GoPay akhir = 500k - 22k + 3k = 481k => net wallet delta = -19k!
        final gopayAfter = (await db.getWalletWithBalance(env.gopayId))!
            .balance;
        expect(gopayAfter, 481000);
        expect(gopayAfter - 500000, -19000);

        // - Expense Report = +19k, Income = 0
        final dec = monthBounds(2026, 12);
        final summary = await db.getPeriodSummary(
          dec.startDayKey,
          dec.endDayKey,
        );
        expect(summary.expense, 19000);
        expect(summary.income, 0);

        // - Seluruh utang/piutang Biyu = 0 (settled semua)
        final allBiyu = await db.getDebtsWithSummary(personId: biyu.id);
        expect(allBiyu.every((d) => d.debt.status == 'settled'), isTrue);
        expect(allBiyu.fold<int>(0, (s, d) => s + d.remaining), 0);

        // - Buku Besar GoPay & Audit Saldo Bebas Global cocok 1:1!
        final ledger = await db.getWalletFullLedger(env.gopayId);
        expect(ledger.first.runningBalanceAfter, 481000);
        expect(
          (await db.getGlobalUnallocatedAuditEvents())
              .first
              .runningBalanceAfter,
          await db.getGlobalUnallocatedBalance(),
        );
      });

      test('Cross-pocket offset (theyOwe pocket != expensePocketId) keeps unallocated audit 100% synced with SQL & partial tx delete partially reopens i_owe', () async {
        final env = await seedEnv(gopayInitial: 500000, bniInitial: 0);
        // Alokasi 200k ke Uang Harian (Saldo Bebas = 300k)
        await db.allocateOrMovePocket(
          fromPocketId: null,
          toPocketId: env.harianId,
          amount: 200000,
          createdAt: DateTime(2026, 12, 1),
        );

        final biyu = await db.findOrCreatePerson('Biyu');
        // Piutang 15rb + 7rb dari GoPay & Pos Uang Harian
        final theyOwe1 = await db
            .into(db.debts)
            .insert(
              DebtsCompanion.insert(
                personId: biyu.id,
                direction: 'they_owe',
                principal: 15000,
                note: const Value('kopi'),
                createdAt: DateTime(
                  2026,
                  12,
                  10,
                ).toUtc().millisecondsSinceEpoch,
                walletId: Value(env.gopayId),
                pocketId: Value(env.harianId),
              ),
            );
        await db
            .into(db.debts)
            .insert(
              DebtsCompanion.insert(
                personId: biyu.id,
                direction: 'they_owe',
                principal: 7000,
                note: const Value('parkir'),
                createdAt: DateTime(
                  2026,
                  12,
                  11,
                ).toUtc().millisecondsSinceEpoch,
                walletId: Value(env.gopayId),
                pocketId: Value(env.harianId),
              ),
            );
        final iOwe1 = await db
            .into(db.debts)
            .insert(
              DebtsCompanion.insert(
                personId: biyu.id,
                direction: 'i_owe',
                principal: 19000,
                note: const Value('makan'),
                createdAt: DateTime(
                  2026,
                  12,
                  12,
                ).toUtc().millisecondsSinceEpoch,
              ),
            );

        // Offset dengan expensePocketId = null (Saldo Bebas), sedangkan theyOwe berasal dari Uang Harian!
        final res = await db.offsetPersonDebts(
          personId: biyu.id,
          occurredAt: DateTime(2026, 12, 14, 15, 0),
          recordIOweAsExpense: true,
          categoryId: env.foodCatId,
          expensePocketId: null,
        );

        // GoPay tetap 478k; Uang Harian = 200k - 22k + 19k = 197k; Saldo Bebas = 478k - 197k = 281k
        expect((await db.getWalletWithBalance(env.gopayId))!.balance, 478000);
        final harianBal = (await db.getActivePockets())
            .firstWhere((p) => p.pocket.id == env.harianId)
            .balance;
        expect(harianBal, 197000);
        final unalloc = await db.getGlobalUnallocatedBalance();
        expect(unalloc, 281000);

        // Audit Saldo Bebas Global tetap 100% cocok dengan SQL!
        final audit = await db.getGlobalUnallocatedAuditEvents();
        expect(audit.first.runningBalanceAfter, unalloc);

        // Hapus HANYA transaksi pertama (15rb) -> theyOwe1 buka 15rb & iOwe1 buka sisa 15rb!
        await db.deleteTransactionsByIds([res.expenseTxIds.first]);
        final partialDebts = await db.getDebtsWithSummary(personId: biyu.id);
        expect(
          partialDebts.firstWhere((d) => d.debt.id == theyOwe1).remaining,
          15000,
        );
        expect(
          partialDebts.firstWhere((d) => d.debt.id == iOwe1).remaining,
          15000,
        );
        expect(
          (await db.getGlobalUnallocatedAuditEvents())
              .first
              .runningBalanceAfter,
          await db.getGlobalUnallocatedBalance(),
        );
      });

      test('offsetPersonDebts throws ArgumentError when no opposing open debt exists', () async {
        final env = await seedEnv();
        final solo = await db.findOrCreatePerson('Solo');
        await db
            .into(db.debts)
            .insert(
              DebtsCompanion.insert(
                personId: solo.id,
                direction: 'they_owe',
                principal: 20000,
                createdAt: DateTime(
                  2026,
                  12,
                  10,
                ).toUtc().millisecondsSinceEpoch,
                walletId: Value(env.gopayId),
              ),
            );

        await expectLater(
          () => db.offsetPersonDebts(
            personId: solo.id,
            occurredAt: DateTime(2026, 12, 14),
          ),
          throwsArgumentError,
        );
      });
    });
  });
}
