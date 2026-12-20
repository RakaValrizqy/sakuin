import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/providers/clock_provider.dart';
import 'package:sakuin/core/services/home_widget_service.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/spending_insights_calculator.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/features/budget/budget_providers.dart';
import 'package:sakuin/features/transaction/transaction_providers.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

final safeToSpendConfigProvider =
    StateNotifierProvider<SafeToSpendConfigNotifier, SafeToSpendConfig>(
      (ref) => SafeToSpendConfigNotifier(),
    );

class SafeToSpendConfigNotifier extends StateNotifier<SafeToSpendConfig> {
  SafeToSpendConfigNotifier() : super(const SafeToSpendConfig()) {
    _load();
  }

  Future<void> _load() async {
    state = await SpendingInsightsCalculator.loadSafeToSpendConfig();
  }

  Future<void> update(SafeToSpendConfig config) async {
    state = config;
    await SpendingInsightsCalculator.saveSafeToSpendConfig(config);
  }
}

final todayTransactionsProvider = StreamProvider<List<Transaction>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final todayKey = ref.watch(currentDayKeyProvider);
  return db.watchTransactionsForDay(todayKey);
});

class SafeToSpendCard extends ConsumerWidget {
  const SafeToSpendCard({super.key});

  Future<void> _openConfigSheet(
    BuildContext context,
    WidgetRef ref,
    List<PocketWithBalance> allPockets,
  ) async {
    final current = ref.read(safeToSpendConfigProvider);
    final grouped = SpendingInsightsCalculator.groupPocketsByName(allPockets);
    var mode = current.mode;

    // Migrasi otomatis pilihan ID lama ke kunci nama pos gabungan
    final selectedNames = Set<String>.from(current.selectedPocketNames);
    if (selectedNames.isEmpty && current.selectedPocketIds.isNotEmpty) {
      for (final g in grouped) {
        if (g.pocketIds.any(current.selectedPocketIds.contains)) {
          selectedNames.add(g.normalizedKey);
        }
      }
    }

    final saved = await showModalBottomSheet<SafeToSpendConfig>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final tt = Theme.of(ctx).textTheme;
          final muted = AppColors.textMuted(ctx);

          final modeTiles = <Widget>[
            _ModeOptionTile(
              selected: mode == SafeToSpendMode.auto,
              title: 'Otomatis',
              subtitle: 'Pakai sisa anggaran bulanan, lalu pos harian, atau total saldo',
              onTap: () => setModalState(() => mode = SafeToSpendMode.auto),
            ),
            _ModeOptionTile(
              selected: mode == SafeToSpendMode.budgets,
              title: 'Sisa Anggaran Bulanan',
              subtitle: 'Menghitung total sisa batas anggaran periode ini',
              onTap: () => setModalState(() => mode = SafeToSpendMode.budgets),
            ),
            if (grouped.isNotEmpty)
              _ModeOptionTile(
                selected: mode == SafeToSpendMode.pockets,
                title: 'Pos Budget Pilihan',
                subtitle: 'Pos bernama sama lintas saku otomatis digabung',
                onTap: () =>
                    setModalState(() => mode = SafeToSpendMode.pockets),
              ),
            _ModeOptionTile(
              selected: mode == SafeToSpendMode.totalBalance,
              title: 'Total Saldo Aktif',
              subtitle: 'Seluruh saldo dompet yang termasuk total saldo',
              onTap: () =>
                  setModalState(() => mode = SafeToSpendMode.totalBalance),
            ),
          ];

          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const NeobankSheetHeader(
                    title: 'Sumber Batas Aman Harian',
                    subtitle: 'Pilih sumber dana yang dibagi rata ke sisa hari periode ini',
                    padding: EdgeInsets.fromLTRB(0, 4, 0, 16),
                  ),
                  NeobankGroupedCard(
                    color: AppColors.surfaceSubtle(ctx),
                    radius: 16,
                    children: modeTiles,
                  ),
                  if (mode == SafeToSpendMode.pockets &&
                      grouped.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(
                      'Pilih Pos Budget',
                      style: tt.labelMedium?.copyWith(color: muted),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final g in grouped)
                          FilterChip(
                            label: Text(
                              g.walletCount > 1
                                  ? '${g.displayName} (${CurrencyFormatter.formatCompact(g.totalBalance)} · ${g.walletCount} saku)'
                                  : '${g.displayName} (${CurrencyFormatter.formatCompact(g.totalBalance)})',
                            ),
                            selected: selectedNames.contains(g.normalizedKey),
                            onSelected: (sel) {
                              setModalState(() {
                                if (sel) {
                                  selectedNames.add(g.normalizedKey);
                                } else {
                                  selectedNames.remove(g.normalizedKey);
                                }
                              });
                            },
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () {
                        final matchedIds = <int>{};
                        for (final g in grouped) {
                          if (selectedNames.contains(g.normalizedKey)) {
                            matchedIds.addAll(g.pocketIds);
                          }
                        }
                        Navigator.pop(
                          ctx,
                          SafeToSpendConfig(
                            mode: mode,
                            selectedPocketIds: matchedIds,
                            selectedPocketNames: selectedNames,
                          ),
                        );
                      },
                      child: const Text('Simpan Sumber'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (saved != null) {
      await ref.read(safeToSpendConfigProvider.notifier).update(saved);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(safeToSpendConfigProvider);
    final totalBalance = ref.watch(totalBalanceProvider);
    final wallets =
        ref.watch(walletsWithBalancesProvider).valueOrNull ?? const [];
    final allPockets =
        ref.watch(allActivePocketsProvider).valueOrNull ?? const [];
    final budgets =
        ref.watch(budgetProgressListProvider).valueOrNull ?? const [];
    final todayTxs =
        ref.watch(todayTransactionsProvider).valueOrNull ?? const [];
    final hideBalances = ref.watch(
      settingsProvider.select((s) => s.hideBalances),
    );
    final startDay = ref.watch(
      settingsProvider.select((s) => s.periodStartDay),
    );
    // Pastikan rebuild saat transaksi atau tanggal hari ini berubah
    ref.watch(transactionRevisionProvider);
    final todayKey = ref.watch(currentDayKeyProvider);

    final now = AppDateUtils.fromDayKey(todayKey);
    final period = AppDateUtils.periodForDate(now, startDay);

    final globalBudget = budgets
        .where((b) => b.budget.categoryId == null)
        .firstOrNull;
    final totalBudgetRemaining = globalBudget != null
        ? (globalBudget.remaining < 0 ? 0 : globalBudget.remaining)
        : budgets.fold<int>(
            0,
            (sum, b) => sum + (b.remaining < 0 ? 0 : b.remaining),
          );
    final hasBudgets = budgets.isNotEmpty;
    final budgetedCategoryIds = budgets
        .map((b) => b.budget.categoryId)
        .whereType<int>()
        .toSet();
    final includedWalletIds = wallets
        .where((w) => w.wallet.includeInTotal && !w.wallet.isArchived)
        .map((w) => w.wallet.id)
        .toSet();

    int poolAmount;
    String sourceLabel;
    Set<int> chosenPocketIds = const {};

    final effectiveMode = config.mode == SafeToSpendMode.auto
        ? (hasBudgets
              ? SafeToSpendMode.budgets
              : (allPockets.isNotEmpty
                    ? SafeToSpendMode.pockets
                    : SafeToSpendMode.totalBalance))
        : config.mode;

    switch (effectiveMode) {
      case SafeToSpendMode.budgets:
        poolAmount = totalBudgetRemaining;
        sourceLabel = hasBudgets
            ? 'Sisa Anggaran (${budgets.length} kategori)'
            : 'Belum ada anggaran';
      case SafeToSpendMode.pockets:
        final grouped = SpendingInsightsCalculator.groupPocketsByName(
          allPockets,
        );
        List<GroupedPocketSummary> chosenGroups;
        if (config.selectedPocketNames.isNotEmpty) {
          chosenGroups = grouped
              .where(
                (g) => config.selectedPocketNames.contains(g.normalizedKey),
              )
              .toList();
        } else if (config.selectedPocketIds.isNotEmpty) {
          chosenGroups = grouped
              .where((g) => g.pocketIds.any(config.selectedPocketIds.contains))
              .toList();
        } else {
          // Otomatis cari pos bernama Harian/Jajan/Makan; jika tak ada, gunakan semua pos
          final dailyLike = grouped.where((g) {
            final n = g.displayName.toLowerCase();
            return n.contains('harian') ||
                n.contains('jajan') ||
                n.contains('makan') ||
                n.contains('daily');
          }).toList();
          chosenGroups = dailyLike.isNotEmpty ? dailyLike : grouped;
        }
        chosenPocketIds = chosenGroups.expand((g) => g.pocketIds).toSet();
        poolAmount = chosenGroups.fold<int>(0, (s, g) => s + g.totalBalance);
        sourceLabel = chosenGroups.length == 1
            ? (chosenGroups.first.walletCount > 1
                  ? 'Pos ${chosenGroups.first.displayName} (${chosenGroups.first.walletCount} saku)'
                  : 'Pos ${chosenGroups.first.displayName}')
            : 'Pos Budget (${chosenGroups.length} pos)';
      case SafeToSpendMode.totalBalance:
      case SafeToSpendMode.auto:
        poolAmount = totalBalance;
        sourceLabel = 'Total Saldo Aktif';
    }

    final spentToday = SpendingInsightsCalculator.computeSpentToday(
      todayTransactions: todayTxs,
      effectiveMode: effectiveMode,
      chosenPocketIds: chosenPocketIds,
      budgetedCategoryIds: budgetedCategoryIds,
      hasGlobalBudget: globalBudget != null,
      includedWalletIds: includedWalletIds,
    );

    final result = SpendingInsightsCalculator.calculateSafeToSpend(
      now: now,
      period: period,
      remainingPool: poolAmount,
      spentToday: spentToday,
      sourceLabel: sourceLabel,
    );

    // Sinkronkan ringkasan terbaru ke Widget Layar Utama Android secara non-blocking
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref
          .read(homeWidgetServiceProvider)
          .syncSafeToSpendSnapshot(
            result: result,
            personalBalance: totalBalance,
            hideBalances: hideBalances,
            snapshotDayKey: todayKey,
            periodEndDayKey: period.endDayKey,
            periodStartDay: startDay,
          );
    });

    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);
    final statusColor = result.isOverDailyLimit
        ? AppColors.expense(context)
        : (result.todayRatio >= 0.8
              ? AppColors.warning(context)
              : AppColors.accent(context));

    final remainingLabel = hideBalances
        ? CurrencyFormatter.masked
        : (result.isOverDailyLimit
              ? 'Lewat ${CurrencyFormatter.format(result.remainingToday.abs())}'
              : CurrencyFormatter.format(result.remainingToday));

    return NeobankCard(
      padding: const EdgeInsets.all(20),
      onTap: () => _openConfigSheet(context, ref, allPockets),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Aman Dipakai Hari Ini',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.titleSmall?.copyWith(
                    color: AppColors.textPrimary(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${result.daysRemaining} hari lagi',
                style: tt.labelSmall?.copyWith(
                  color: muted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.tune_rounded, size: 16, color: muted),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                remainingLabel,
                style: tt.headlineSmall?.copyWith(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                  height: 1.15,
                  color: statusColor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (!hideBalances)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    'dari ${CurrencyFormatter.formatCompact(result.dailyAllowance)}/hari',
                    style: tt.bodySmall?.copyWith(
                      color: muted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          NeobankProgressBar(
            value: result.todayRatio,
            color: statusColor,
            height: 6,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  result.sourceLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodySmall?.copyWith(color: muted),
                ),
              ),
              if (!hideBalances) ...[
                const SizedBox(width: 12),
                Text(
                  'Terpakai ${CurrencyFormatter.formatCompact(result.spentToday)}',
                  style: tt.bodySmall?.copyWith(
                    color: muted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _ModeOptionTile extends StatelessWidget {
  const _ModeOptionTile({
    required this.selected,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final bool selected;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final accent = AppColors.accent(context);
    final muted = AppColors.textMuted(context);

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                size: 20,
                color: selected ? accent : muted,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: tt.titleSmall?.copyWith(
                      color: AppColors.textPrimary(context),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(subtitle, style: tt.bodySmall?.copyWith(color: muted)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
