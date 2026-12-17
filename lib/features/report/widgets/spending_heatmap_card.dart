import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/providers/clock_provider.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/spending_insights_calculator.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/features/category/category_providers.dart';
import 'package:sakuin/features/transaction/transaction_providers.dart';
import 'package:sakuin/features/transaction/widgets/transaction_tile.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

/// Kalender Pengeluaran / Pemasukan Interaktif (Spending Heatmap)
/// dengan filter dinamis berdasarkan: Semua, Kategori, Pos Budget Global, atau Dompet.
class SpendingHeatmapCard extends ConsumerStatefulWidget {
  const SpendingHeatmapCard({super.key});

  @override
  ConsumerState<SpendingHeatmapCard> createState() =>
      _SpendingHeatmapCardState();
}

class _SpendingHeatmapCardState extends ConsumerState<SpendingHeatmapCard> {
  late DateTime _month;
  String _txType = 'expense'; // 'expense' | 'income'
  String _dimension = 'all'; // 'all' | 'category' | 'pocket' | 'wallet'
  int? _selectedCategoryId;
  int? _selectedPocketId;
  int? _selectedWalletId;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month, 1);
  }

  void _shiftMonth(int delta) {
    setState(() {
      _month = DateTime(_month.year, _month.month + delta, 1);
    });
  }

  int? get _activeCategoryId =>
      _dimension == 'category' ? _selectedCategoryId : null;
  int? get _activePocketId => _dimension == 'pocket' ? _selectedPocketId : null;
  int? get _activeWalletId => _dimension == 'wallet' ? _selectedWalletId : null;

  Future<void> _showDayTransactions(
    DateTime date,
    int dayKey,
    String filterLabel,
  ) async {
    final db = ref.read(appDatabaseProvider);
    final txs = await db.fetchTransactionsForDayFiltered(
      dayKey: dayKey,
      type: _txType,
      categoryId: _activeCategoryId,
      pocketId: _activePocketId,
      walletId: _activeWalletId,
    );
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.55,
        maxChildSize: 0.85,
        builder: (ctx, scrollCtrl) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppDateUtils.formatDayDate(date),
                          style: Theme.of(ctx).textTheme.titleMedium,
                        ),
                        if (filterLabel.isNotEmpty)
                          Text(
                            filterLabel,
                            style: Theme.of(ctx).textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                  Text(
                    '${txs.length} transaksi',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: txs.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.eco_rounded,
                              size: 36,
                              color: AppColors.income(ctx),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _txType == 'expense'
                                  ? 'No-Spend Day! Tidak ada pengeluaran yang cocok pada hari ini.'
                                  : 'Tidak ada pemasukan yang cocok pada hari ini.',
                              style: Theme.of(ctx).textTheme.bodyMedium,
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      controller: scrollCtrl,
                      itemCount: txs.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) =>
                          TransactionTile(detail: txs[i], enableSwipe: false),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(appDatabaseProvider);
    ref.watch(transactionRevisionProvider);
    final todayKey = ref.watch(currentDayKeyProvider);

    final categories =
        (_txType == 'income'
            ? ref.watch(incomeCategoriesProvider).valueOrNull
            : ref.watch(expenseCategoriesProvider).valueOrNull) ??
        const [];
    final pockets = ref.watch(allActivePocketsProvider).valueOrNull ?? const [];
    final wallets =
        ref.watch(walletsWithBalancesProvider).valueOrNull ?? const [];

    if (_dimension == 'category' &&
        categories.isNotEmpty &&
        (_selectedCategoryId == null ||
            !categories.any((c) => c.id == _selectedCategoryId))) {
      _selectedCategoryId = categories.first.id;
    }
    if (_dimension == 'pocket' &&
        pockets.isNotEmpty &&
        (_selectedPocketId == null ||
            !pockets.any((p) => p.pocket.id == _selectedPocketId))) {
      _selectedPocketId = pockets.first.pocket.id;
    }
    if (_dimension == 'wallet' &&
        wallets.isNotEmpty &&
        (_selectedWalletId == null ||
            !wallets.any((w) => w.wallet.id == _selectedWalletId))) {
      _selectedWalletId = wallets.first.wallet.id;
    }

    String activeFilterLabel = _txType == 'income'
        ? 'Pemasukan'
        : 'Pengeluaran';
    if (_activeCategoryId != null) {
      final cName = categories
          .where((c) => c.id == _activeCategoryId)
          .firstOrNull
          ?.name;
      if (cName != null) activeFilterLabel += ' • Kategori: $cName';
    } else if (_activePocketId != null) {
      final pName = pockets
          .where((p) => p.pocket.id == _activePocketId)
          .firstOrNull
          ?.pocket
          .name;
      if (pName != null) activeFilterLabel += ' • Pos: $pName';
    } else if (_activeWalletId != null) {
      final wName = wallets
          .where((w) => w.wallet.id == _activeWalletId)
          .firstOrNull
          ?.wallet
          .name;
      if (wName != null) activeFilterLabel += ' • Dompet: $wName';
    }

    final startDayKey = AppDateUtils.toDayKey(_month);
    final lastDayOfMonth = DateTime(_month.year, _month.month + 1, 0);
    final endDayKey = AppDateUtils.toDayKey(lastDayOfMonth);
    final monthLabel = DateFormat('MMMM yyyy', 'id_ID').format(_month);

    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final todayOnly = AppDateUtils.fromDayKey(todayKey);
    final isIncomeMode = _txType == 'income';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: FutureBuilder<Map<int, int>>(
          future: db.getDailyHeatmapFiltered(
            startDayKey: startDayKey,
            endDayKey: endDayKey,
            type: _txType,
            categoryId: _activeCategoryId,
            pocketId: _activePocketId,
            walletId: _activeWalletId,
          ),
          builder: (context, snap) {
            final amountByDay = snap.data ?? const <int, int>{};

            var activeDays = 0;
            var sumActive = 0;
            for (final v in amountByDay.values) {
              if (v > 0) {
                activeDays++;
                sumActive += v;
              }
            }
            final avgActive = activeDays > 0 ? sumActive ~/ activeDays : 0;

            final leadingEmpty = _month.weekday - 1; // Senin = 0
            final totalDays = lastDayOfMonth.day;
            final cellCount = leadingEmpty + totalDays;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isIncomeMode
                                ? 'Kalender Pemasukan'
                                : 'Kalender Pengeluaran',
                            style: tt.titleMedium,
                          ),
                          Text(
                            'Ketuk tanggal untuk melihat rincian',
                            style: tt.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Bulan sebelumnya',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.chevron_left_rounded),
                      onPressed: () => _shiftMonth(-1),
                    ),
                    Text(
                      monthLabel,
                      style: tt.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Bulan berikutnya',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.chevron_right_rounded),
                      onPressed: () => _shiftMonth(1),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Baris Filter Dimensi Kalender: Semua / Kategori / Pos Budget / Dompet + Tipe
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(isIncomeMode ? 'Pemasukan' : 'Pengeluaran'),
                        avatar: Icon(
                          isIncomeMode
                              ? Icons.south_west_rounded
                              : Icons.north_east_rounded,
                          size: 14,
                          color: isIncomeMode
                              ? AppColors.income(context)
                              : AppColors.expense(context),
                        ),
                        selected: true,
                        onSelected: (_) {
                          setState(() {
                            _txType = isIncomeMode ? 'expense' : 'income';
                            _selectedCategoryId = null;
                          });
                        },
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: const Text('Semua'),
                        selected: _dimension == 'all',
                        onSelected: (_) => setState(() => _dimension = 'all'),
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: const Text('Kategori'),
                        selected: _dimension == 'category',
                        onSelected: (_) =>
                            setState(() => _dimension = 'category'),
                      ),
                      if (pockets.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          label: const Text('Pos Budget'),
                          selected: _dimension == 'pocket',
                          onSelected: (_) =>
                              setState(() => _dimension = 'pocket'),
                        ),
                      ],
                      if (wallets.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          label: const Text('Dompet'),
                          selected: _dimension == 'wallet',
                          onSelected: (_) =>
                              setState(() => _dimension = 'wallet'),
                        ),
                      ],
                    ],
                  ),
                ),

                // Pemilih Sub-Filter spesifik (Kategori / Pos / Dompet)
                if (_dimension == 'category' && categories.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 36,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: categories.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 6),
                      itemBuilder: (_, i) {
                        final c = categories[i];
                        return FilterChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(c.name),
                          selected: _selectedCategoryId == c.id,
                          onSelected: (_) =>
                              setState(() => _selectedCategoryId = c.id),
                        );
                      },
                    ),
                  ),
                ] else if (_dimension == 'pocket' && pockets.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 36,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: pockets.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 6),
                      itemBuilder: (_, i) {
                        final p = pockets[i];
                        return FilterChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(p.pocket.name),
                          selected: _selectedPocketId == p.pocket.id,
                          onSelected: (_) =>
                              setState(() => _selectedPocketId = p.pocket.id),
                        );
                      },
                    ),
                  ),
                ] else if (_dimension == 'wallet' && wallets.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 36,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: wallets.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 6),
                      itemBuilder: (_, i) {
                        final w = wallets[i];
                        return FilterChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(w.wallet.name),
                          selected: _selectedWalletId == w.wallet.id,
                          onSelected: (_) =>
                              setState(() => _selectedWalletId = w.wallet.id),
                        );
                      },
                    ),
                  ),
                ],

                // Ringkasan Total Bulan Terfilter
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          '$activeFilterLabel ($activeDays hari aktif)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tt.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        CurrencyFormatter.format(sumActive),
                        style: tt.labelLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: isIncomeMode
                              ? AppColors.income(context)
                              : AppColors.expense(context),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 10),
                Row(
                  children: [
                    for (final label in const [
                      'Sen',
                      'Sel',
                      'Rab',
                      'Kam',
                      'Jum',
                      'Sab',
                      'Min',
                    ])
                      Expanded(
                        child: Center(
                          child: Text(
                            label,
                            style: tt.labelSmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 7,
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 6,
                    childAspectRatio: 0.95,
                  ),
                  itemCount: cellCount,
                  itemBuilder: (_, idx) {
                    if (idx < leadingEmpty) return const SizedBox.shrink();
                    final dayNum = idx - leadingEmpty + 1;
                    final date = DateTime(_month.year, _month.month, dayNum);
                    final dayKey = AppDateUtils.toDayKey(date);
                    final isFuture = date.isAfter(todayOnly);
                    final isToday = date == todayOnly;
                    final val = amountByDay[dayKey] ?? 0;
                    final level = isFuture
                        ? -1
                        : SpendingInsightsCalculator.heatmapLevel(
                            val,
                            avgActive,
                          );

                    final Color bgColor;
                    if (isIncomeMode) {
                      bgColor = switch (level) {
                        -1 => cs.surfaceContainerLowest,
                        0 => cs.surfaceContainerHighest.withValues(alpha: 0.45),
                        1 => AppColors.income(context).withValues(alpha: 0.2),
                        2 => AppColors.income(context).withValues(alpha: 0.4),
                        _ => AppColors.income(context).withValues(alpha: 0.65),
                      };
                    } else {
                      bgColor = switch (level) {
                        -1 => cs.surfaceContainerLowest,
                        0 => AppColors.income(context).withValues(alpha: 0.14),
                        1 => AppColors.warning(context).withValues(alpha: 0.22),
                        2 => AppColors.warning(context).withValues(alpha: 0.5),
                        _ => AppColors.expense(context).withValues(alpha: 0.42),
                      };
                    }

                    return InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: isFuture
                          ? null
                          : () => _showDayTransactions(
                              date,
                              dayKey,
                              activeFilterLabel,
                            ),
                      child: Container(
                        decoration: BoxDecoration(
                          color: bgColor,
                          borderRadius: BorderRadius.circular(10),
                          border: isToday
                              ? Border.all(color: cs.primary, width: 1.8)
                              : null,
                        ),
                        padding: const EdgeInsets.all(2),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              '$dayNum',
                              style: tt.labelMedium?.copyWith(
                                fontWeight: isToday
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: isFuture
                                    ? cs.onSurfaceVariant.withValues(alpha: 0.4)
                                    : cs.onSurface,
                              ),
                            ),
                            if (!isFuture && val > 0)
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  CurrencyFormatter.formatCompact(val)
                                      .replaceFirst('Rp ', ''),
                                  style: tt.labelSmall?.copyWith(
                                    fontSize: 9,
                                    color: cs.onSurface.withValues(alpha: 0.85),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  children: isIncomeMode
                      ? [
                          _LegendDot(
                            color: cs.surfaceContainerHighest,
                            label: 'Kosong',
                          ),
                          _LegendDot(
                            color: AppColors.income(context)
                                .withValues(alpha: 0.25),
                            label: 'Kecil',
                          ),
                          _LegendDot(
                            color: AppColors.income(context)
                                .withValues(alpha: 0.45),
                            label: 'Sedang',
                          ),
                          _LegendDot(
                            color: AppColors.income(context)
                                .withValues(alpha: 0.7),
                            label: 'Besar',
                          ),
                        ]
                      : [
                          _LegendDot(
                            color: AppColors.income(context)
                                .withValues(alpha: 0.24),
                            label: 'No-Spend',
                          ),
                          _LegendDot(
                            color: AppColors.warning(context)
                                .withValues(alpha: 0.28),
                            label: 'Ringan',
                          ),
                          _LegendDot(
                            color: AppColors.warning(context)
                                .withValues(alpha: 0.55),
                            label: 'Sedang',
                          ),
                          _LegendDot(
                            color: AppColors.expense(context)
                                .withValues(alpha: 0.48),
                            label: 'Tinggi',
                          ),
                        ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
