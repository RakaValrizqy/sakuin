import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/providers/clock_provider.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/spending_insights_calculator.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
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
        initialChildSize: 0.56,
        maxChildSize: 0.86,
        builder: (ctx, scrollCtrl) => Column(
          children: [
            NeobankSheetHeader(
              title: AppDateUtils.formatDayDate(date),
              subtitle: filterLabel.isNotEmpty ? filterLabel : null,
              trailing: NeobankStatusPill(
                label: '${txs.length} transaksi',
                color: AppColors.textMuted(ctx),
                backgroundColor: AppColors.surfaceSubtle(ctx),
              ),
              showDivider: true,
            ),
            Expanded(
              child: txs.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: AppColors.accentSoft(ctx),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Icon(
                                Icons.eco_outlined,
                                size: 24,
                                color: AppColors.accent(ctx),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _txType == 'expense'
                                  ? 'No-Spend Day'
                                  : 'Belum ada pemasukan',
                              style: Theme.of(ctx).textTheme.titleMedium,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _txType == 'expense'
                                  ? 'Tidak ada pengeluaran yang cocok pada tanggal ini'
                                  : 'Tidak ada pemasukan yang cocok pada tanggal ini',
                              style: Theme.of(ctx).textTheme.bodySmall
                                  ?.copyWith(color: AppColors.textMuted(ctx)),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      controller: scrollCtrl,
                      padding: const EdgeInsets.only(bottom: 24),
                      itemCount: txs.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        indent: 16,
                        endIndent: 16,
                        color: AppColors.border(ctx),
                      ),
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
      if (cName != null) activeFilterLabel += ' • $cName';
    } else if (_activePocketId != null) {
      final pName = pockets
          .where((p) => p.pocket.id == _activePocketId)
          .firstOrNull
          ?.pocket
          .name;
      if (pName != null) activeFilterLabel += ' • Pos $pName';
    } else if (_activeWalletId != null) {
      final wName = wallets
          .where((w) => w.wallet.id == _activeWalletId)
          .firstOrNull
          ?.wallet
          .name;
      if (wName != null) activeFilterLabel += ' • $wName';
    }

    final startDayKey = AppDateUtils.toDayKey(_month);
    final lastDayOfMonth = DateTime(_month.year, _month.month + 1, 0);
    final endDayKey = AppDateUtils.toDayKey(lastDayOfMonth);
    final monthLabel = DateFormat('MMM yyyy', 'id_ID').format(_month);

    final tt = Theme.of(context).textTheme;
    final isDark = AppColors.isDark(context);
    final muted = AppColors.textMuted(context);
    final subtle = AppColors.textSubtle(context);
    final todayOnly = AppDateUtils.fromDayKey(todayKey);
    final isIncomeMode = _txType == 'income';

    return NeobankCard(
      padding: const EdgeInsets.all(20),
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
                        const SizedBox(height: 2),
                        Text(
                          'Ketuk tanggal untuk rincian',
                          style: tt.bodySmall?.copyWith(color: muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle(context),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.border(context),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _MonthArrowButton(
                          tooltip: 'Bulan sebelumnya',
                          icon: Icons.chevron_left_rounded,
                          onTap: () => _shiftMonth(-1),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(
                            monthLabel,
                            style: tt.labelMedium?.copyWith(
                              color: AppColors.textPrimary(context),
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        _MonthArrowButton(
                          tooltip: 'Bulan berikutnya',
                          icon: Icons.chevron_right_rounded,
                          onTap: () => _shiftMonth(1),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Baris Filter Dimensi Kalender: Tipe + Semua / Kategori / Pos Budget / Dompet
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _FilterPill(
                      label: isIncomeMode ? 'Pemasukan' : 'Pengeluaran',
                      icon: isIncomeMode
                          ? Icons.south_west_rounded
                          : Icons.north_east_rounded,
                      iconColor: isIncomeMode
                          ? AppColors.income(context)
                          : AppColors.expense(context),
                      selected: true,
                      accentColor: isIncomeMode
                          ? AppColors.income(context)
                          : AppColors.expense(context),
                      onTap: () {
                        setState(() {
                          _txType = isIncomeMode ? 'expense' : 'income';
                          _selectedCategoryId = null;
                        });
                      },
                    ),
                    const SizedBox(width: 8),
                    _FilterPill(
                      label: 'Semua',
                      selected: _dimension == 'all',
                      onTap: () => setState(() => _dimension = 'all'),
                    ),
                    const SizedBox(width: 8),
                    _FilterPill(
                      label: 'Kategori',
                      selected: _dimension == 'category',
                      onTap: () => setState(() => _dimension = 'category'),
                    ),
                    if (pockets.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      _FilterPill(
                        label: 'Pos Budget',
                        selected: _dimension == 'pocket',
                        onTap: () => setState(() => _dimension = 'pocket'),
                      ),
                    ],
                    if (wallets.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      _FilterPill(
                        label: 'Dompet',
                        selected: _dimension == 'wallet',
                        onTap: () => setState(() => _dimension = 'wallet'),
                      ),
                    ],
                  ],
                ),
              ),

              // Pemilih Sub-Filter spesifik (Kategori / Pos / Dompet)
              if (_dimension == 'category' && categories.isNotEmpty) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 34,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: categories.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (_, i) {
                      final c = categories[i];
                      return _FilterPill(
                        label: c.name,
                        compact: true,
                        selected: _selectedCategoryId == c.id,
                        onTap: () => setState(() => _selectedCategoryId = c.id),
                      );
                    },
                  ),
                ),
              ] else if (_dimension == 'pocket' && pockets.isNotEmpty) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 34,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: pockets.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (_, i) {
                      final p = pockets[i];
                      return _FilterPill(
                        label: p.pocket.name,
                        compact: true,
                        selected: _selectedPocketId == p.pocket.id,
                        onTap: () =>
                            setState(() => _selectedPocketId = p.pocket.id),
                      );
                    },
                  ),
                ),
              ] else if (_dimension == 'wallet' && wallets.isNotEmpty) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 34,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: wallets.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (_, i) {
                      final w = wallets[i];
                      return _FilterPill(
                        label: w.wallet.name,
                        compact: true,
                        selected: _selectedWalletId == w.wallet.id,
                        onTap: () =>
                            setState(() => _selectedWalletId = w.wallet.id),
                      );
                    },
                  ),
                ),
              ],

              // Ringkasan Total Bulan Terfilter
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle(context),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        '$activeFilterLabel • $activeDays hari aktif',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tt.labelSmall?.copyWith(color: muted),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      CurrencyFormatter.format(sumActive),
                      style: tt.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: isIncomeMode
                            ? AppColors.income(context)
                            : AppColors.expense(context),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),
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
                            color: subtle,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                  childAspectRatio: 0.96,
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
                      : SpendingInsightsCalculator.heatmapLevel(val, avgActive);

                  final Color bgColor;
                  if (isIncomeMode) {
                    bgColor = switch (level) {
                      -1 => Colors.transparent,
                      0 => AppColors.surfaceSubtle(
                        context,
                      ).withValues(alpha: 0.65),
                      1 => AppColors.income(
                        context,
                      ).withValues(alpha: isDark ? 0.16 : 0.12),
                      2 => AppColors.income(
                        context,
                      ).withValues(alpha: isDark ? 0.30 : 0.24),
                      _ => AppColors.income(
                        context,
                      ).withValues(alpha: isDark ? 0.48 : 0.40),
                    };
                  } else {
                    bgColor = switch (level) {
                      -1 => Colors.transparent,
                      0 => AppColors.accentSoft(context),
                      1 => AppColors.surfaceSubtle(context),
                      2 => AppColors.warning(
                        context,
                      ).withValues(alpha: isDark ? 0.24 : 0.18),
                      _ => AppColors.expense(
                        context,
                      ).withValues(alpha: isDark ? 0.30 : 0.22),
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
                            ? Border.all(
                                color: AppColors.accent(context),
                                width: 1.5,
                              )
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
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: isFuture
                                  ? subtle.withValues(alpha: 0.42)
                                  : (isToday
                                        ? AppColors.accent(context)
                                        : AppColors.textPrimary(context)),
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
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
                                  color: muted,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 6,
                children: isIncomeMode
                    ? [
                        _LegendDot(
                          color: AppColors.surfaceSubtle(context),
                          label: 'Kosong',
                        ),
                        _LegendDot(
                          color: AppColors.income(context)
                              .withValues(alpha: isDark ? 0.18 : 0.14),
                          label: 'Kecil',
                        ),
                        _LegendDot(
                          color: AppColors.income(context)
                              .withValues(alpha: isDark ? 0.34 : 0.28),
                          label: 'Sedang',
                        ),
                        _LegendDot(
                          color: AppColors.income(context)
                              .withValues(alpha: isDark ? 0.52 : 0.44),
                          label: 'Besar',
                        ),
                      ]
                    : [
                        _LegendDot(
                          color: AppColors.accentSoft(context),
                          label: 'No-Spend',
                        ),
                        _LegendDot(
                          color: AppColors.surfaceSubtle(context),
                          label: 'Ringan',
                        ),
                        _LegendDot(
                          color: AppColors.warning(context)
                              .withValues(alpha: isDark ? 0.26 : 0.20),
                          label: 'Sedang',
                        ),
                        _LegendDot(
                          color: AppColors.expense(context)
                              .withValues(alpha: isDark ? 0.34 : 0.24),
                          label: 'Tinggi',
                        ),
                      ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _MonthArrowButton extends StatelessWidget {
  const _MonthArrowButton({
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: 32,
          height: 32,
          child: Icon(icon, size: 18, color: AppColors.textMuted(context)),
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.iconColor,
    this.accentColor,
    this.compact = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? iconColor;
  final Color? accentColor;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final activeAccent = accentColor ?? AppColors.accent(context);
    final bg = selected
        ? activeAccent.withValues(alpha: isDark ? 0.15 : 0.10)
        : AppColors.surfaceSubtle(context);
    final fg = selected ? activeAccent : AppColors.textMuted(context);
    final borderColor = selected
        ? activeAccent.withValues(alpha: isDark ? 0.30 : 0.22)
        : AppColors.border(context);

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(compact ? 10 : 12),
        side: BorderSide(color: borderColor, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 12,
            vertical: compact ? 6 : 8,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: iconColor ?? fg),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: fg,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  fontSize: compact ? 12 : 12.5,
                ),
              ),
            ],
          ),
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
            border: Border.all(color: AppColors.border(context), width: 0.5),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: AppColors.textMuted(context)),
        ),
      ],
    );
  }
}
