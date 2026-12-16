import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/providers/clock_provider.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/spending_insights_calculator.dart';
import 'package:sakuin/features/home/home_screen.dart';
import 'package:sakuin/features/home/safe_to_spend_card.dart';
import 'package:sakuin/features/recurring/recurring_service.dart';
import 'package:sakuin/features/report/report_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

AppDatabase _openMemoryDb() => AppDatabase(NativeDatabase.memory());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('v2.1.1 — Day & Month Rollover (currentDayKeyProvider)', () {
    late AppDatabase db;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      db = _openMemoryDb();
    });
    tearDown(() => db.close());

    test('todayTransactionsProvider & Safe-to-Spend reset cleanly from Dec 15 (Rp 33rb) to Dec 16 (Rp 0 -> Rp 48.615/hari) without force-closing app', () async {
      final walletId = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'Mandiri',
              type: 'bank',
              icon: 'bank',
              color: 0xFF1D4ED8,
              initialBalance: const Value(810844),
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
      await db.allocateOrMovePocket(toPocketId: harianId, amount: 810844);

      final foodCatId =
          await db.findCategoryIdByName('Makanan & Minuman', 'expense') ??
          (await db.select(db.categories).get()).first.id;

      // 3 transaksi Uang Harian pada 15 Desember 2026 (total Rp 33.000)
      final dec15 = DateTime(2026, 12, 15, 12, 0);
      await db.saveTransactionWithMemory(
        type: 'expense',
        amount: 20000,
        walletId: walletId,
        pocketId: harianId,
        categoryId: foodCatId,
        itemName: 'Nasi Padang',
        occurredAt: dec15,
      );
      await db.saveTransactionWithMemory(
        type: 'expense',
        amount: 3000,
        walletId: walletId,
        pocketId: harianId,
        categoryId: foodCatId,
        itemName: 'Telur',
        occurredAt: dec15.add(const Duration(hours: 1)),
      );
      await db.saveTransactionWithMemory(
        type: 'expense',
        amount: 10000,
        walletId: walletId,
        pocketId: harianId,
        categoryId: foodCatId,
        itemName: 'Nasi Kuning',
        occurredAt: dec15.add(const Duration(hours: 2)),
      );

      // Saldo Pos Uang Harian sekarang tepat Rp 777.844
      final remainingHarian = (await db.getActivePockets()).single.balance;
      expect(remainingHarian, 777844);

      // Simulasikan aplikasi dibuka sejak kemarin (15 Des 2026)
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          currentDayKeyProvider.overrideWith((ref) => 20261215),
        ],
      );
      addTearDown(container.dispose);

      final sub = container.listen(todayTransactionsProvider, (_, _) {});
      addTearDown(sub.close);

      final txsDec15 = await container.read(todayTransactionsProvider.future);
      expect(txsDec15.length, 3);
      final spentDec15 = SpendingInsightsCalculator.computeSpentToday(
        todayTransactions: txsDec15,
        effectiveMode: SafeToSpendMode.pockets,
        chosenPocketIds: {harianId},
      );
      expect(spentDec15, 33000);

      // Hari berganti ke 16 Desember 2026 (aplikasi resume dari background / lewat tengah malam)
      container.read(currentDayKeyProvider.notifier).state = 20261216;
      final txsDec16 = await container.read(todayTransactionsProvider.future);
      expect(txsDec16, isEmpty);

      final spentDec16 = SpendingInsightsCalculator.computeSpentToday(
        todayTransactions: txsDec16,
        effectiveMode: SafeToSpendMode.pockets,
        chosenPocketIds: {harianId},
      );
      expect(spentDec16, 0);

      final dec16Date = AppDateUtils.fromDayKey(20261216);
      final period = AppDateUtils.periodForDate(dec16Date, 1);
      final sts = SpendingInsightsCalculator.calculateSafeToSpend(
        now: dec16Date,
        period: period,
        remainingPool: remainingHarian,
        spentToday: spentDec16,
        sourceLabel: 'Pos Uang Harian',
      );
      expect(sts.daysRemaining, 16);
      expect(sts.dailyAllowance, 48615);
      expect(sts.remainingToday, 48615);
    });

    test('currentPeriodSummaryProvider, activeReportPeriodProvider, & pendingRecurringRulesProvider react to month/day rollover', () async {
      final walletId = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'Tunai',
              type: 'cash',
              icon: 'cash',
              color: 0xFF0F766E,
              initialBalance: const Value(500000),
            ),
          );
      await db.saveTransactionWithMemory(
        type: 'expense',
        amount: 50000,
        walletId: walletId,
        itemName: 'Makan Des',
        occurredAt: DateTime(2026, 12, 31, 18, 0),
      );
      await db
          .into(db.recurringRules)
          .insert(
            RecurringRulesCompanion.insert(
              title: 'Listrik Jan',
              type: 'expense',
              amount: 100000,
              walletId: walletId,
              frequency: 'monthly',
              nextDue: 20270101,
              autoCreate: const Value(false),
            ),
          );

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          currentDayKeyProvider.overrideWith((ref) => 20261231),
        ],
      );
      addTearDown(container.dispose);

      final subSummary = container.listen(
        currentPeriodSummaryProvider,
        (_, _) {},
      );
      final subRules = container.listen(recurringRulesProvider, (_, _) {});
      addTearDown(subSummary.close);
      addTearDown(subRules.close);

      await container.read(recurringRulesProvider.future);
      final decSummary = await container.read(
        currentPeriodSummaryProvider.future,
      );
      expect(decSummary.expense, 50000);
      expect(container.read(activeReportPeriodProvider).startDayKey, 20261201);
      expect(container.read(pendingRecurringRulesProvider), isEmpty);

      // Lewat tengah malam -> 1 Januari 2027
      container.read(currentDayKeyProvider.notifier).state = 20270101;
      final janSummary = await container.read(
        currentPeriodSummaryProvider.future,
      );
      expect(janSummary.expense, 0);
      expect(container.read(activeReportPeriodProvider).startDayKey, 20270101);
      expect(container.read(pendingRecurringRulesProvider).length, 1);
    });
  });
}
