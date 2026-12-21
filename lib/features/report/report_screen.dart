import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/spending_insights_calculator.dart';
import 'package:sakuin/core/widgets/amount_text.dart';
import 'package:sakuin/core/widgets/category_icon.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/features/budget/budget_providers.dart';
import 'package:sakuin/features/budget/budget_screen.dart';
import 'package:sakuin/features/report/export_service.dart';
import 'package:sakuin/features/report/item_price_analytics_screen.dart';
import 'package:sakuin/features/report/report_providers.dart';
import 'package:sakuin/features/report/widgets/donut_chart.dart';
import 'package:sakuin/features/report/widgets/spending_heatmap_card.dart';
import 'package:sakuin/features/report/widgets/trend_chart.dart';
import 'package:sakuin/features/transaction/transaction_form_sheet.dart';
import 'package:sakuin/features/transaction/widgets/transaction_tile.dart';
import 'package:sakuin/features/wallet/pocket_group_detail_screen.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

class ReportScreen extends ConsumerStatefulWidget {
  const ReportScreen({super.key});

  @override
  ConsumerState<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends ConsumerState<ReportScreen> {
  int? _selectedCategoryId;
  bool _exporting = false;

  String _presetLabel(ReportPeriodPreset preset) {
    return switch (preset) {
      ReportPeriodPreset.thisPeriod => 'Periode ini',
      ReportPeriodPreset.lastPeriod => 'Periode lalu',
      ReportPeriodPreset.last7Days => '7 Hari',
      ReportPeriodPreset.last30Days => '30 Hari',
      ReportPeriodPreset.thisYear => 'Tahun ini',
      ReportPeriodPreset.custom => 'Kustom',
    };
  }

  void _selectPreset(ReportPeriodPreset preset) {
    if (preset == ReportPeriodPreset.custom) {
      _pickCustomRange();
      return;
    }
    ref.read(reportPeriodSelectionProvider.notifier).state =
        ReportPeriodSelection(preset: preset);
  }

  Future<void> _pickCustomRange() async {
    final current = ref.read(activeReportPeriodProvider);
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDateRange: DateTimeRange(start: current.start, end: current.end),
    );
    if (range != null) {
      ref
          .read(reportPeriodSelectionProvider.notifier)
          .state = ReportPeriodSelection(
        preset: ReportPeriodPreset.custom,
        customStart: range.start,
        customEnd: range.end,
      );
    }
  }

  Future<void> _drillDownCategory(
    CategoryAggregate category,
    DatePeriod period,
    String type,
  ) async {
    setState(() => _selectedCategoryId = category.categoryId);
    final db = ref.read(appDatabaseProvider);
    var txs = await db.fetchTransactionsPage(
      limit: 200,
      startDayKey: period.startDayKey,
      endDayKey: period.endDayKey,
      type: type,
      categoryId: category.categoryId,
    );
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final tt = Theme.of(ctx).textTheme;
          final muted = AppColors.textMuted(ctx);
          final border = AppColors.border(ctx);
          final totalShown = txs.fold<int>(
            0,
            (sum, d) => sum + d.transaction.amount,
          );
          final effectiveTotal = totalShown > 0 ? totalShown : category.total;
          final txCount = txs.isNotEmpty ? txs.length : category.count;
          final avgPerTx = txCount > 0 ? effectiveTotal ~/ txCount : 0;

          final grouped = <int, List<TransactionDetail>>{};
          for (final d in txs) {
            grouped.putIfAbsent(d.transaction.dayKey, () => []).add(d);
          }
          final dayKeys = grouped.keys.toList()..sort((a, b) => b.compareTo(a));

          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.72,
            maxChildSize: 0.92,
            builder: (ctx, scrollCtrl) => Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CategoryIconBadge(
                            iconKey: category.icon,
                            colorValue: category.color,
                            size: 42,
                            iconSize: 20,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  category.categoryName,
                                  style: tt.titleLarge,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '$txCount transaksi • ${period.label}',
                                  style: tt.bodySmall?.copyWith(color: muted),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          AmountText(
                            amount: effectiveTotal,
                            type: type,
                            style: tt.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      if (txCount > 1) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceSubtle(ctx),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Rata-rata per transaksi',
                                style: tt.bodySmall?.copyWith(color: muted),
                              ),
                              Text(
                                CurrencyFormatter.format(avgPerTx),
                                style: tt.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Divider(height: 1, color: border),
                Expanded(
                  child: txs.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              'Termasuk biaya admin transfer (lihat daftar transaksi)',
                              style: tt.bodySmall?.copyWith(color: muted),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      : ListView.builder(
                          controller: scrollCtrl,
                          padding: const EdgeInsets.only(bottom: 24),
                          itemCount: dayKeys.length,
                          itemBuilder: (_, dayIdx) {
                            final dayKey = dayKeys[dayIdx];
                            final dayItems = grouped[dayKey]!;
                            final dayDate = AppDateUtils.fromDayKey(dayKey);
                            final daySubtotal = dayItems.fold<int>(
                              0,
                              (sum, d) => sum + d.transaction.amount,
                            );
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: double.infinity,
                                  color: AppColors.surfaceSubtle(ctx),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                    vertical: 10,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.calendar_today_outlined,
                                        size: 14,
                                        color: muted,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          AppDateUtils.formatDayDate(dayDate),
                                          style: tt.labelMedium?.copyWith(
                                            fontWeight: FontWeight.w600,
                                            color: muted,
                                          ),
                                        ),
                                      ),
                                      AmountText(
                                        amount: daySubtotal,
                                        type: type,
                                        signed: true,
                                        style: tt.labelMedium?.copyWith(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                for (var i = 0; i < dayItems.length; i++) ...[
                                  if (i > 0)
                                    Divider(
                                      height: 1,
                                      indent: 20,
                                      endIndent: 20,
                                      color: border,
                                    ),
                                  TransactionTile(
                                    detail: dayItems[i],
                                    enableSwipe: false,
                                    showDate: true,
                                    onTap: () async {
                                      final edited =
                                          await showTransactionFormSheet(
                                            ctx,
                                            existing: dayItems[i],
                                          );
                                      if (edited == true) {
                                        final refreshed = await db
                                            .fetchTransactionsPage(
                                              limit: 200,
                                              startDayKey: period.startDayKey,
                                              endDayKey: period.endDayKey,
                                              type: type,
                                              categoryId: category.categoryId,
                                            );
                                        if (ctx.mounted) {
                                          setModalState(() => txs = refreshed);
                                        }
                                      }
                                    },
                                  ),
                                ],
                              ],
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _showPocketInflowEventsSheet(
    PocketInflowSummary item,
    DatePeriod period,
  ) async {
    final db = ref.read(appDatabaseProvider);
    final range = periodMillisRange(period);
    final events = await db.getPocketInflowEvents(
      pocketId: item.pocketId,
      startMillis: range.startMillis,
      endMillis: range.endMillis,
      startDayKey: period.startDayKey,
      endDayKey: period.endDayKey,
      includeExpenses: true,
    );
    if (!mounted) return;

    // Ringkas tujuan pindah keluar (mis. Lifestyle -100 rb, Saldo Bebas -99,5 rb)
    final outByTarget = <String, int>{};
    for (final ev in events) {
      if (ev.kind == 'allocation_out') {
        final label =
            (ev.targetOrSourceName ?? ev.title.replaceFirst('Ke ', '')).trim();
        outByTarget[label] = (outByTarget[label] ?? 0) + ev.amount.abs();
      }
    }
    final sortedOutTargets = outByTarget.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final allocCount = events.where((e) => e.kind != 'expense').length;
    final expenseCount = events.where((e) => e.kind == 'expense').length;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        var activeTab = 'all'; // 'all' | 'alloc' | 'expense'
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final tt = Theme.of(ctx).textTheme;
            final muted = AppColors.textMuted(ctx);
            final border = AppColors.border(ctx);
            final incomeColor = AppColors.income(ctx);
            final expenseColor = AppColors.expense(ctx);
            final warningColor = AppColors.warning(ctx);

            final filtered = switch (activeTab) {
              'alloc' => events.where((e) => e.kind != 'expense').toList(),
              'expense' => events.where((e) => e.kind == 'expense').toList(),
              _ => events,
            };

            Widget metricTile({
              required String label,
              required String value,
              required Color valueColor,
              String? sub,
            }) {
              return Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle(ctx),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.labelSmall?.copyWith(color: muted),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: valueColor,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (sub != null && sub.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tt.labelSmall?.copyWith(
                          fontSize: 10.5,
                          color: AppColors.textSubtle(ctx),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }

            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.78,
              maxChildSize: 0.94,
              builder: (ctx, scrollCtrl) => Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CategoryIconBadge(
                              iconKey: item.icon,
                              colorValue: item.color,
                              size: 42,
                              iconSize: 20,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.pocketName,
                                    style: tt.titleLarge,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${events.length} aktivitas • ${period.label}',
                                    style: tt.bodySmall?.copyWith(color: muted),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  CurrencyFormatter.format(item.currentBalance),
                                  style: tt.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: item.currentBalance >= 0
                                        ? AppColors.textPrimary(ctx)
                                        : expenseColor,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                Text(
                                  'Sisa saldo pos',
                                  style: tt.labelSmall?.copyWith(color: muted),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        // Grid 2x2: Jatah Bersih (Neto), Terpakai Belanja, Pindah Pos Lain, Saldo Awal/Perubahan
                        Row(
                          children: [
                            Expanded(
                              child: metricTile(
                                label: 'Jatah bersih (neto)',
                                value: CurrencyFormatter.formatSigned(
                                  item.netInflow,
                                ),
                                valueColor: item.netInflow >= 0
                                    ? incomeColor
                                    : expenseColor,
                                sub: item.allocationOut > 0
                                    ? 'Masuk ${CurrencyFormatter.formatCompact(item.totalInflow)}'
                                    : (item.directIncome > 0
                                          ? 'Langsung ${CurrencyFormatter.formatCompact(item.directIncome)}'
                                          : 'Alokasi masuk'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: metricTile(
                                label: 'Terpakai belanja',
                                value: item.periodExpense > 0
                                    ? '-${CurrencyFormatter.format(item.periodExpense)}'
                                    : 'Rp 0',
                                valueColor: item.periodExpense > 0
                                    ? expenseColor
                                    : muted,
                                sub: '${item.expenseCount}x transaksi',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: metricTile(
                                label: 'Pindah pos lain',
                                value: item.allocationOut > 0
                                    ? '-${CurrencyFormatter.format(item.allocationOut)}'
                                    : 'Rp 0',
                                valueColor: item.allocationOut > 0
                                    ? warningColor
                                    : muted,
                                sub: item.allocationOut > 0
                                    ? 'Bukan belanja'
                                    : 'Tidak ada pindah',
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: metricTile(
                                label: 'Saldo awal periode',
                                value: CurrencyFormatter.format(
                                  item.openingBalance,
                                ),
                                valueColor: AppColors.textPrimary(ctx),
                                sub:
                                    'Perubahan ${CurrencyFormatter.formatSigned(item.periodNetChange)}',
                              ),
                            ),
                          ],
                        ),
                        if (activeTab != 'expense' &&
                            sortedOutTargets.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.warningContainer(ctx),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: warningColor.withValues(alpha: 0.25),
                              ),
                            ),
                            child: Text(
                              'Pindah keluar ke: ${sortedOutTargets.take(4).map((e) => '${e.key} (-${CurrencyFormatter.formatCompact(e.value)})').join(' • ')}',
                              style: tt.labelSmall?.copyWith(
                                color: AppColors.textPrimary(ctx),
                                height: 1.35,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              ChoiceChip(
                                label: Text('Semua (${events.length})'),
                                selected: activeTab == 'all',
                                onSelected: (_) =>
                                    setModalState(() => activeTab = 'all'),
                              ),
                              const SizedBox(width: 8),
                              ChoiceChip(
                                label: Text('Alokasi & Pindah ($allocCount)'),
                                selected: activeTab == 'alloc',
                                onSelected: (_) =>
                                    setModalState(() => activeTab = 'alloc'),
                              ),
                              const SizedBox(width: 8),
                              ChoiceChip(
                                label: Text('Belanja ($expenseCount)'),
                                selected: activeTab == 'expense',
                                onSelected: (_) =>
                                    setModalState(() => activeTab = 'expense'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: border),
                  Expanded(
                    child: filtered.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.inbox_outlined,
                                    size: 32,
                                    color: muted,
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    activeTab == 'expense'
                                        ? 'Belum ada pengeluaran belanja dari pos ini pada periode ini'
                                        : 'Belum ada aktivitas pada kategori ini di periode ini',
                                    textAlign: TextAlign.center,
                                    style: tt.bodySmall?.copyWith(color: muted),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : ListView.separated(
                            controller: scrollCtrl,
                            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                            itemCount: filtered.length,
                            separatorBuilder: (_, _) =>
                                Divider(height: 1, indent: 50, color: border),
                            itemBuilder: (_, idx) {
                              final ev = filtered[idx];
                              final dt = DateTime.fromMillisecondsSinceEpoch(
                                ev.timestamp,
                              );
                              final Color color;
                              final IconData icon;
                              if (ev.kind == 'direct_income') {
                                icon = Icons.add_circle_outline_rounded;
                                color = incomeColor;
                              } else if (ev.kind == 'allocation_in') {
                                icon = Icons.south_west_rounded;
                                color = incomeColor;
                              } else if (ev.kind == 'allocation_out') {
                                icon = Icons.north_east_rounded;
                                color = warningColor;
                              } else {
                                icon = Icons.shopping_bag_outlined;
                                color = expenseColor;
                              }

                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      width: 38,
                                      height: 38,
                                      decoration: BoxDecoration(
                                        color: color.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Icon(icon, size: 18, color: color),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(ev.title, style: tt.titleSmall),
                                          if (ev.subtitle.isNotEmpty) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              ev.subtitle,
                                              style: tt.bodySmall?.copyWith(
                                                color: muted,
                                              ),
                                            ),
                                          ],
                                          const SizedBox(height: 4),
                                          Text(
                                            '${AppDateUtils.formatDayDate(dt)} • ${AppDateUtils.formatTime(dt)}',
                                            style: tt.labelSmall?.copyWith(
                                              color: AppColors.textSubtle(ctx),
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      CurrencyFormatter.formatSigned(ev.amount),
                                      style: tt.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: color,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _export(String format, ReportData data) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final service = ref.read(reportExportServiceProvider);
      if (format == 'csv') {
        await service.exportCsvAndShare(data.period);
      } else {
        await service.exportPdfAndShare(data);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Gagal mengekspor: $e')));
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selection = ref.watch(reportPeriodSelectionProvider);
    final reportType = ref.watch(reportTypeProvider);
    final reportAsync = ref.watch(reportDataProvider);
    final insightsAsync = ref.watch(periodInsightsProvider);
    final pocketReportAsync = ref.watch(pocketReportProvider);
    final pocketInflowAsync = ref.watch(pocketInflowReportProvider);
    final pocketMonthlyInflowAsync = ref.watch(pocketMonthlyInflowProvider);
    final growthAsync = ref.watch(savingsGrowthProvider);
    final allPockets =
        ref.watch(allActivePocketsProvider).valueOrNull ?? const [];
    final budgetsAsync = ref.watch(budgetProgressListProvider);

    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Laporan'),
        actions: [
          PopupMenuButton<ReportPeriodPreset>(
            tooltip: 'Pilih periode laporan',
            onSelected: _selectPreset,
            itemBuilder: (_) => [
              for (final preset in ReportPeriodPreset.values)
                PopupMenuItem(
                  value: preset,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _presetLabel(preset),
                          style: tt.bodyMedium?.copyWith(
                            fontWeight: selection.preset == preset
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: selection.preset == preset
                                ? AppColors.accent(context)
                                : AppColors.textPrimary(context),
                          ),
                        ),
                      ),
                      if (selection.preset == preset) ...[
                        const SizedBox(width: 12),
                        Icon(
                          Icons.check_rounded,
                          size: 18,
                          color: AppColors.accent(context),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.surfaceSubtle(context),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: AppColors.border(context), width: 1),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.calendar_today_outlined,
                    size: 14,
                    color: AppColors.accent(context),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _presetLabel(selection.preset),
                    style: tt.labelMedium?.copyWith(
                      color: AppColors.textPrimary(context),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 16,
                    color: muted,
                  ),
                ],
              ),
            ),
          ),
          if (reportAsync.valueOrNull != null)
            PopupMenuButton<String>(
              tooltip: 'Ekspor laporan',
              icon: _exporting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.ios_share_rounded, size: 20),
              onSelected: (fmt) => _export(fmt, reportAsync.valueOrNull!),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'csv',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading: Icon(Icons.table_chart_outlined, size: 20),
                    title: Text('Ekspor CSV'),
                  ),
                ),
                PopupMenuItem(
                  value: 'pdf',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading: Icon(Icons.picture_as_pdf_outlined, size: 20),
                    title: Text('Ekspor PDF'),
                  ),
                ),
              ],
            )
          else
            const SizedBox(width: 12),
        ],
      ),
      body: reportAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Gagal memuat laporan: $e')),
        data: (data) {
          final expChange = data.percentChange(
            data.summary.expense,
            data.previousSummary.expense,
          );
          final incChange = data.percentChange(
            data.summary.income,
            data.previousSummary.income,
          );
          final chartTotal = reportType == 'expense'
              ? data.summary.expense
              : data.summary.income;

          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 108),
            children: [
              // 1. Ringkasan Periode + Arus Kas Bersih
              NeobankCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            data.period.label,
                            style: tt.titleMedium,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        NeobankStatusPill(
                          label: '${data.period.totalDays} hari',
                          color: muted,
                          backgroundColor: AppColors.surfaceSubtle(context),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: _SummaryMetricTile(
                            label: 'Pemasukan',
                            amount: data.summary.income,
                            type: 'income',
                            deltaPercent: incChange,
                            lowerIsBetter: false,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _SummaryMetricTile(
                            label: 'Pengeluaran',
                            amount: data.summary.expense,
                            type: 'expense',
                            deltaPercent: expChange,
                            lowerIsBetter: true,
                          ),
                        ),
                      ],
                    ),
                    Divider(height: 28, color: AppColors.border(context)),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Selisih arus kas',
                                style: tt.labelSmall?.copyWith(color: muted),
                              ),
                              const SizedBox(height: 4),
                              AmountText(
                                amount: data.summary.net,
                                type: data.summary.net >= 0
                                    ? 'income'
                                    : 'expense',
                                signed: true,
                                style: tt.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              'Rata-rata / hari',
                              style: tt.labelSmall?.copyWith(color: muted),
                            ),
                            const SizedBox(height: 4),
                            AmountText(
                              amount: data.dailyAverageExpense,
                              style: tt.titleMedium?.copyWith(
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 2. Segmented Control Pengeluaran / Pemasukan
              _ReportTypeSegment(
                value: reportType,
                onChanged: (next) {
                  setState(() => _selectedCategoryId = null);
                  ref.read(reportTypeProvider.notifier).state = next;
                },
              ),

              // 3. Grafik Donut & Rincian per Kategori
              NeobankSectionHeader(
                title: reportType == 'expense'
                    ? 'Rincian Pengeluaran'
                    : 'Rincian Pemasukan',
                subtitle: data.categories.isEmpty
                    ? null
                    : 'Ketuk grafik atau kategori untuk melihat transaksi',
                padding: const EdgeInsets.fromLTRB(4, 20, 4, 12),
              ),
              NeobankCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Center(
                      child: CategoryDonutChart(
                        items: data.categories,
                        total: chartTotal,
                        centerLabel: reportType == 'expense'
                            ? 'Pengeluaran'
                            : 'Pemasukan',
                        selectedCategoryId: _selectedCategoryId,
                        onSliceTap: (cat) =>
                            _drillDownCategory(cat, data.period, reportType),
                      ),
                    ),
                    if (data.categories.isEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Belum ada transaksi pada periode ini',
                        style: tt.bodySmall?.copyWith(color: muted),
                      ),
                    ] else ...[
                      const SizedBox(height: 16),
                      Divider(height: 1, color: AppColors.border(context)),
                      const SizedBox(height: 8),
                      for (var i = 0; i < data.categories.length; i++) ...[
                        if (i > 0)
                          Divider(
                            height: 1,
                            indent: 50,
                            color: AppColors.border(context),
                          ),
                        _CategoryBarRow(
                          item: data.categories[i],
                          total: chartTotal,
                          type: reportType,
                          onTap: () => _drillDownCategory(
                            data.categories[i],
                            data.period,
                            reportType,
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),

              // Pada mode Pemasukan, tampilkan Dana Masuk & Riwayat 6 Bulan tepat di bawah rincian kategori
              if (reportType == 'income') ...[
                if ((pocketInflowAsync.valueOrNull ?? const []).isNotEmpty)
                  _PocketInflowReportSection(
                    items: pocketInflowAsync.valueOrNull!,
                    periodIncome: data.summary.income,
                    onPocketTap: (item) =>
                        _showPocketInflowEventsSheet(item, data.period),
                  ),
                if (pocketMonthlyInflowAsync.valueOrNull != null &&
                    allPockets.isNotEmpty)
                  _PocketMonthlyInflowSection(
                    data: pocketMonthlyInflowAsync.valueOrNull!,
                    allPockets: allPockets,
                    onSelectPocket: (id) =>
                        ref
                                .read(selectedInflowPocketIdProvider.notifier)
                                .state =
                            id,
                  ),
              ],

              // 4. Grafik Tren Harian
              const NeobankSectionHeader(title: 'Tren Harian'),
              NeobankCard(
                padding: const EdgeInsets.all(20),
                child: PeriodTrendChart(points: data.trend),
              ),

              // 5. Insight & Perbandingan Periode Otomatis
              if (insightsAsync.valueOrNull != null)
                _PeriodInsightsSection(insights: insightsAsync.valueOrNull!),

              // 6. Laporan Khusus Pos Budget (Pemakaian & Sisa per Pos Gabungan)
              if ((pocketReportAsync.valueOrNull ?? const []).isNotEmpty)
                _PocketBudgetReportSection(
                  items: pocketReportAsync.valueOrNull!,
                ),

              // Pada mode Pengeluaran, tampilkan Dana Masuk & Riwayat 6 Bulan berdampingan dengan Pos Budget
              if (reportType != 'income') ...[
                if ((pocketInflowAsync.valueOrNull ?? const []).isNotEmpty)
                  _PocketInflowReportSection(
                    items: pocketInflowAsync.valueOrNull!,
                    periodIncome: data.summary.income,
                    onPocketTap: (item) =>
                        _showPocketInflowEventsSheet(item, data.period),
                  ),
                if (pocketMonthlyInflowAsync.valueOrNull != null &&
                    allPockets.isNotEmpty)
                  _PocketMonthlyInflowSection(
                    data: pocketMonthlyInflowAsync.valueOrNull!,
                    allPockets: allPockets,
                    onSelectPocket: (id) =>
                        ref
                                .read(selectedInflowPocketIdProvider.notifier)
                                .state =
                            id,
                  ),
              ],

              // 7. Grafik Pertumbuhan Saldo & Tabungan (6 Periode Terakhir)
              if ((growthAsync.valueOrNull ?? const []).isNotEmpty)
                _SavingsGrowthSection(
                  points: growthAsync.valueOrNull!,
                  allPockets: allPockets,
                ),

              // 8. Analitik Harga & Riwayat per Item
              const SizedBox(height: 20),
              NeobankCard(
                padding: const EdgeInsets.all(16),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const ItemPriceAnalyticsScreen(),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: AppColors.accentSoft(context),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Icon(
                        Icons.insights_rounded,
                        size: 20,
                        color: AppColors.accent(context),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Analitik Harga & Riwayat Item',
                            style: tt.titleSmall,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Pantau tren harga satuan, kuantitas, dan merchant',
                            style: tt.bodySmall?.copyWith(color: muted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(Icons.chevron_right_rounded, size: 20, color: muted),
                  ],
                ),
              ),

              // 9. Kalender Pengeluaran Interaktif (Spending Heatmap)
              const SizedBox(height: 20),
              const SpendingHeatmapCard(),

              // 10. Ringkasan Anggaran
              NeobankSectionHeader(
                title: 'Anggaran Periode Ini',
                trailingLabel: 'Kelola',
                onTrailingTap: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => const BudgetScreen())),
              ),
              budgetsAsync.when(
                loading: () => const SizedBox.shrink(),
                error: (_, _) => const SizedBox.shrink(),
                data: (budgets) {
                  if (budgets.isEmpty) {
                    return NeobankCard(
                      padding: const EdgeInsets.all(16),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const BudgetScreen()),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: AppColors.surfaceSubtle(context),
                              borderRadius: BorderRadius.circular(13),
                            ),
                            child: Icon(
                              Icons.pie_chart_outline_rounded,
                              size: 20,
                              color: muted,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Belum ada anggaran bulanan',
                                  style: tt.titleSmall,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Atur batas pengeluaran untuk pantauan 80% dan 100%',
                                  style: tt.bodySmall?.copyWith(color: muted),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 20,
                            color: muted,
                          ),
                        ],
                      ),
                    );
                  }
                  return Column(
                    children: [
                      for (final b in budgets.take(3))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: BudgetProgressCard(item: b),
                        ),
                    ],
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ReportTypeSegment extends StatelessWidget {
  const _ReportTypeSegment({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border(context), width: 1),
      ),
      child: Row(
        children: [
          for (final entry in const [
            ('expense', 'Pengeluaran'),
            ('income', 'Pemasukan'),
          ])
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(entry.$1),
                behavior: HitTestBehavior.opaque,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: value == entry.$1
                        ? AppColors.surface(context)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    border: value == entry.$1
                        ? Border.all(color: AppColors.border(context), width: 1)
                        : null,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    entry.$2,
                    style: tt.labelLarge?.copyWith(
                      fontSize: 13.5,
                      fontWeight: value == entry.$1
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: value == entry.$1
                          ? AppColors.accent(context)
                          : AppColors.textMuted(context),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SummaryMetricTile extends StatelessWidget {
  const _SummaryMetricTile({
    required this.label,
    required this.amount,
    required this.type,
    required this.deltaPercent,
    required this.lowerIsBetter,
  });

  final String label;
  final int amount;
  final String type;
  final double? deltaPercent;
  final bool lowerIsBetter;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);

    String? deltaText;
    Color? deltaColor;
    if (deltaPercent != null) {
      final sign = deltaPercent! > 0 ? '+' : '';
      deltaText = '$sign${deltaPercent!.toStringAsFixed(0)}% vs lalu';
      final isGood = lowerIsBetter ? deltaPercent! <= 0 : deltaPercent! >= 0;
      deltaColor = isGood
          ? AppColors.income(context)
          : AppColors.expense(context);
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle(context),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: tt.labelSmall?.copyWith(color: muted)),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: AmountText(
              amount: amount,
              type: type,
              style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            deltaText ?? 'Periode awal',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tt.labelSmall?.copyWith(
              color: deltaColor ?? AppColors.textSubtle(context),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryBarRow extends StatelessWidget {
  const _CategoryBarRow({
    required this.item,
    required this.total,
    required this.type,
    required this.onTap,
  });

  final CategoryAggregate item;
  final int total;
  final String type;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ratio = total <= 0 ? 0.0 : (item.total / total).clamp(0.0, 1.0);
    final pct = (ratio * 100).toStringAsFixed(1);
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            CategoryIconBadge(
              iconKey: item.icon,
              colorValue: item.color,
              size: 38,
              iconSize: 18,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.categoryName,
                          style: tt.titleSmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        CurrencyFormatter.format(item.total),
                        style: tt.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: type == 'expense'
                              ? AppColors.expense(context)
                              : AppColors.income(context),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '$pct%',
                        style: tt.labelSmall?.copyWith(
                          color: muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  NeobankProgressBar(
                    value: ratio,
                    color: Color(item.color),
                    height: 6,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PeriodInsightsSection extends StatelessWidget {
  const _PeriodInsightsSection({required this.insights});

  final PeriodInsights insights;

  @override
  Widget build(BuildContext context) {
    final hasBullets =
        insights.busiestWeekdayName != null ||
        insights.topItemName != null ||
        insights.topRisingCategory != null ||
        insights.topFallingCategory != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const NeobankSectionHeader(title: 'Insight Periode'),
        NeobankCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _InsightStatBox(
                      icon: Icons.eco_outlined,
                      iconColor: AppColors.accent(context),
                      label: 'No-Spend Day',
                      value: '${insights.noSpendDays} hari',
                      sub: 'dari ${insights.elapsedDays} hari berjalan',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _InsightStatBox(
                      icon: Icons.trending_up_rounded,
                      iconColor: AppColors.textMuted(context),
                      label: 'Proyeksi Akhir',
                      value: CurrencyFormatter.formatCompact(
                        insights.projectedExpense,
                      ),
                      sub: 'estimasi ${insights.totalDays} hari',
                    ),
                  ),
                ],
              ),
              if (hasBullets) ...[
                Divider(height: 28, color: AppColors.border(context)),
                if (insights.busiestWeekdayName != null)
                  _InsightBullet(
                    icon: Icons.calendar_view_week_outlined,
                    text:
                        'Hari paling boros: ${insights.busiestWeekdayName} (rata-rata ${CurrencyFormatter.format(insights.busiestWeekdayAverage)}/hari)',
                  ),
                if (insights.topItemName != null)
                  _InsightBullet(
                    icon: Icons.repeat_rounded,
                    text:
                        'Item tersering: ${insights.topItemName} (${insights.topItemCount}x • total ${CurrencyFormatter.format(insights.topItemTotal)})',
                  ),
                if (insights.topRisingCategory != null)
                  _InsightBullet(
                    icon: Icons.arrow_upward_rounded,
                    iconColor: AppColors.expense(context),
                    text:
                        'Paling naik vs periode lalu: ${insights.topRisingCategory!.categoryName} (+${CurrencyFormatter.format(insights.topRisingCategory!.deltaAmount)}${insights.topRisingCategory!.deltaPercent != null ? ' • +${insights.topRisingCategory!.deltaPercent!.round()}%' : ''})',
                  ),
                if (insights.topFallingCategory != null)
                  _InsightBullet(
                    icon: Icons.arrow_downward_rounded,
                    iconColor: AppColors.income(context),
                    text:
                        'Paling hemat vs periode lalu: ${insights.topFallingCategory!.categoryName} (-${CurrencyFormatter.format(insights.topFallingCategory!.deltaAmount.abs())}${insights.topFallingCategory!.deltaPercent != null ? ' • ${insights.topFallingCategory!.deltaPercent!.round()}%' : ''})',
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _InsightStatBox extends StatelessWidget {
  const _InsightStatBox({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.sub,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final String sub;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle(context),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: iconColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.labelSmall?.copyWith(color: muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tt.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tt.labelSmall?.copyWith(color: muted),
          ),
        ],
      ),
    );
  }
}

class _InsightBullet extends StatelessWidget {
  const _InsightBullet({
    required this.icon,
    required this.text,
    this.iconColor,
  });

  final IconData icon;
  final String text;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 20,
            child: Icon(
              icon,
              size: 16,
              color: iconColor ?? AppColors.textMuted(context),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.textPrimary(context),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PocketBudgetReportSection extends StatelessWidget {
  const _PocketBudgetReportSection({required this.items});

  final List<PocketReportSummary> items;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const NeobankSectionHeader(
          title: 'Laporan per Pos Budget',
          trailingLabel: 'Ketuk detail',
        ),
        NeobankGroupedCard(
          children: [
            for (final item in items)
              InkWell(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => PocketGroupDetailScreen(
                      normalizedKey: item.group.normalizedKey,
                      initialTitle: item.group.displayName,
                      initialIcon: item.group.icon,
                      initialColor: item.group.color,
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CategoryIconBadge(
                            iconKey: item.group.icon,
                            colorValue: item.group.color,
                            size: 36,
                            iconSize: 18,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.group.walletCount > 1
                                      ? '${item.group.displayName} (${item.group.walletCount} saku)'
                                      : item.group.displayName,
                                  style: tt.titleSmall,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Sisa ${CurrencyFormatter.formatCompact(item.group.totalBalance)} • ${item.txCount} tx',
                                  style: tt.bodySmall?.copyWith(
                                    color: muted,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                CurrencyFormatter.formatCompact(
                                  item.spentInPeriod,
                                ),
                                style: tt.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: item.spentInPeriod > 0
                                      ? AppColors.expense(context)
                                      : muted,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${(item.usedRatio * 100).round()}% terpakai',
                                style: tt.labelSmall?.copyWith(
                                  color: muted,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      NeobankProgressBar(
                        value: item.usedRatio,
                        color: Color(item.group.color),
                        height: 6,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _SavingsGrowthSection extends StatelessWidget {
  const _SavingsGrowthSection({required this.points, required this.allPockets});

  final List<MonthlyGrowthPoint> points;
  final List<PocketWithBalance> allPockets;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);
    final accent = AppColors.accent(context);
    final inactiveBar = AppColors.surfaceElevated(context);

    final maxBal = points.fold<int>(
      1,
      (m, p) => p.estimatedEndingBalance.abs() > m
          ? p.estimatedEndingBalance.abs()
          : m,
    );
    final firstBal = points.first.estimatedEndingBalance;
    final lastBal = points.last.estimatedEndingBalance;
    final totalDelta = lastBal - firstBal;

    final savingsPocketsTotal = allPockets
        .where((p) {
          final n = p.pocket.name.toLowerCase();
          return n.contains('tabung') ||
              n.contains('darurat') ||
              n.contains('saving') ||
              n.contains('invest');
        })
        .fold<int>(0, (s, p) => s + p.balance);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        NeobankSectionHeader(
          title: 'Pertumbuhan Tabungan',
          subtitle: '6 periode terakhir',
          trailing: NeobankStatusPill(
            label:
                '${totalDelta >= 0 ? '+' : '-'}${CurrencyFormatter.formatCompact(totalDelta.abs())}',
            color: totalDelta >= 0
                ? AppColors.income(context)
                : AppColors.expense(context),
          ),
        ),
        NeobankCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (savingsPocketsTotal > 0) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle(context),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          'Pos Tabungan & Darurat',
                          style: tt.labelSmall?.copyWith(color: muted),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        CurrencyFormatter.format(savingsPocketsTotal),
                        style: tt.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: accent,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
              SizedBox(
                height: 148,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = 0; i < points.length; i++)
                      Builder(
                        builder: (context) {
                          final pt = points[i];
                          final isCurrent = i == points.length - 1;
                          final barHeight =
                              (pt.estimatedEndingBalance <= 0
                                      ? 6.0
                                      : (pt.estimatedEndingBalance / maxBal) *
                                            82.0)
                                  .clamp(6.0, 82.0);
                          return Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Text(
                                    CurrencyFormatter.formatCompact(
                                      pt.estimatedEndingBalance,
                                    ).replaceFirst('Rp ', ''),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: tt.labelSmall?.copyWith(
                                      fontSize: 10,
                                      fontWeight: isCurrent
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: isCurrent
                                          ? AppColors.textPrimary(context)
                                          : muted,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Container(
                                    height: barHeight,
                                    decoration: BoxDecoration(
                                      color: isCurrent ? accent : inactiveBar,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    pt.label,
                                    style: tt.labelSmall?.copyWith(
                                      color: isCurrent
                                          ? AppColors.textPrimary(context)
                                          : muted,
                                      fontWeight: isCurrent
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                    ),
                                  ),
                                  Text(
                                    pt.net == 0
                                        ? '0'
                                        : '${pt.net > 0 ? '+' : '-'}${CurrencyFormatter.formatCompact(pt.net.abs()).replaceFirst('Rp ', '')}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: tt.labelSmall?.copyWith(
                                      fontSize: 9.5,
                                      color: pt.net >= 0
                                          ? AppColors.income(context)
                                          : AppColors.expense(context),
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PocketInflowReportSection extends StatelessWidget {
  const _PocketInflowReportSection({
    required this.items,
    required this.periodIncome,
    required this.onPocketTap,
  });

  final List<PocketInflowSummary> items;
  final int periodIncome;
  final ValueChanged<PocketInflowSummary> onPocketTap;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);
    final incomeColor = AppColors.income(context);
    final expenseColor = AppColors.expense(context);
    final warningColor = AppColors.warning(context);

    final totalAllInflow = items.fold<int>(0, (s, e) => s + e.totalInflow);
    final totalAllOutflow = items.fold<int>(0, (s, e) => s + e.allocationOut);
    final totalAllNet = totalAllInflow - totalAllOutflow;
    final totalAllExpense = items.fold<int>(0, (s, e) => s + e.periodExpense);
    final maxNet = items.fold<int>(
      0,
      (m, e) => e.netInflow > m ? e.netInflow : m,
    );
    final barDenom = periodIncome > 0
        ? periodIncome
        : (maxNet > 0 ? maxNet : 1);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const NeobankSectionHeader(
          title: 'Alur Dana Pos Budget',
          trailingLabel: 'Ketuk rincian',
        ),
        NeobankCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle(context),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Jatah bersih pos',
                            style: tt.labelSmall?.copyWith(color: muted),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            CurrencyFormatter.formatSigned(totalAllNet),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tt.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: totalAllNet >= 0
                                  ? incomeColor
                                  : expenseColor,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (totalAllOutflow > 0)
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Pindah pos lain',
                              style: tt.labelSmall?.copyWith(color: muted),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '-${CurrencyFormatter.formatCompact(totalAllOutflow)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tt.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: warningColor,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            'Terpakai belanja',
                            style: tt.labelSmall?.copyWith(color: muted),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            totalAllExpense > 0
                                ? '-${CurrencyFormatter.formatCompact(totalAllExpense)}'
                                : 'Rp 0',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tt.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: totalAllExpense > 0 ? expenseColor : muted,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    indent: 48,
                    color: AppColors.border(context),
                  ),
                Builder(
                  builder: (context) {
                    final item = items[i];
                    final netPositive = item.netInflow > 0 ? item.netInflow : 0;
                    final pctOfIncome = periodIncome > 0 && netPositive > 0
                        ? (netPositive / periodIncome) * 100
                        : null;
                    final ratio = (netPositive / barDenom).clamp(0.0, 1.0);
                    final subParts = <String>[
                      if (item.periodExpense > 0)
                        'Belanja -${CurrencyFormatter.formatCompact(item.periodExpense)}',
                      if (item.allocationOut > 0)
                        'Pindah -${CurrencyFormatter.formatCompact(item.allocationOut)}',
                      if (item.periodExpense == 0 && item.allocationOut == 0)
                        'Belum ada belanja',
                    ];

                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => onPocketTap(item),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CategoryIconBadge(
                                  iconKey: item.icon,
                                  colorValue: item.color,
                                  size: 36,
                                  iconSize: 18,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              item.pocketName,
                                              style: tt.titleSmall,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          if (pctOfIncome != null) ...[
                                            const SizedBox(width: 6),
                                            NeobankStatusPill(
                                              label:
                                                  '${pctOfIncome.toStringAsFixed(pctOfIncome >= 10 ? 0 : 1)}%',
                                              color: incomeColor,
                                            ),
                                          ],
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        subParts.join(' • '),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: tt.bodySmall?.copyWith(
                                          color: muted,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      item.netInflow != 0
                                          ? CurrencyFormatter.formatSigned(
                                              item.netInflow,
                                            )
                                          : 'Rp 0',
                                      style: tt.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: item.netInflow > 0
                                            ? incomeColor
                                            : (item.netInflow < 0
                                                  ? warningColor
                                                  : muted),
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Sisa ${CurrencyFormatter.formatCompact(item.currentBalance)}',
                                      style: tt.labelSmall?.copyWith(
                                        color: muted,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            NeobankProgressBar(
                              value: ratio,
                              color: Color(item.color),
                              height: 6,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _PocketMonthlyInflowSection extends StatelessWidget {
  const _PocketMonthlyInflowSection({
    required this.data,
    required this.allPockets,
    required this.onSelectPocket,
  });

  final PocketMonthlyInflowData data;
  final List<PocketWithBalance> allPockets;
  final ValueChanged<int> onSelectPocket;

  String _shortPeriodLabel(String label) {
    final trimmed = label.trim();
    if (trimmed.contains('–')) {
      final afterDash = trimmed.split('–').last.trim();
      final parts = afterDash.split(' ');
      if (parts.length >= 2) {
        final month = parts[1];
        return month.length > 3 ? month.substring(0, 3) : month;
      }
    }
    final first = trimmed.split(' ').first;
    return first.length > 3 ? first.substring(0, 3) : first;
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final isDark = AppColors.isDark(context);
    final muted = AppColors.textMuted(context);
    final accent = AppColors.accent(context);
    final incomeColor = AppColors.income(context);
    final expenseColor = AppColors.expense(context);
    final inactiveBar = AppColors.surfaceElevated(context);
    final emptyBar = AppColors.surfaceSubtle(context);

    final totalInflow = data.points.fold<int>(0, (s, p) => s + p.inflow);
    final totalOutflow = data.points.fold<int>(0, (s, p) => s + p.outflow);
    final totalNet = totalInflow - totalOutflow;
    final activeMonths = data.points.where((p) => p.inflow > 0).length;
    final maxInflow = data.points.fold<int>(
      1,
      (m, p) => p.inflow > m ? p.inflow : m,
    );

    final selectedBalance = allPockets
        .where((p) => p.pocket.id == data.pocket.id)
        .map((p) => p.balance)
        .firstOrNull;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const NeobankSectionHeader(
          title: 'Riwayat Dana Masuk per Pos (6 Bulan)',
        ),
        NeobankCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (var i = 0; i < allPockets.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Builder(
                        builder: (context) {
                          final pwb = allPockets[i];
                          final selected = pwb.pocket.id == data.pocket.id;
                          return Material(
                            color: selected
                                ? AppColors.accentSoft(context)
                                : AppColors.surfaceSubtle(context),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(
                                color: selected
                                    ? accent.withValues(
                                        alpha: isDark ? 0.30 : 0.22,
                                      )
                                    : AppColors.border(context),
                                width: 1,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => onSelectPocket(pwb.pocket.id),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: Color(pwb.pocket.color),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      pwb.pocket.name,
                                      style: tt.labelMedium?.copyWith(
                                        color: selected ? accent : muted,
                                        fontWeight: selected
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _InsightStatBox(
                      icon: Icons.savings_outlined,
                      iconColor: accent,
                      label: 'Total masuk (6 bln)',
                      value: CurrencyFormatter.formatCompact(totalInflow),
                      sub: totalOutflow > 0
                          ? 'Neto ${CurrencyFormatter.formatSigned(totalNet)}'
                          : (selectedBalance != null
                                ? 'Saldo ${CurrencyFormatter.formatCompact(selectedBalance)}'
                                : '6 periode terakhir'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _InsightStatBox(
                      icon: Icons.calendar_month_outlined,
                      iconColor: incomeColor,
                      label: 'Rata-rata / bulan',
                      value: CurrencyFormatter.formatCompact(
                        data.averageInflow,
                      ),
                      sub: '$activeMonths/${data.points.length} periode terisi',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              SizedBox(
                height: 152,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = 0; i < data.points.length; i++)
                      Builder(
                        builder: (context) {
                          final pt = data.points[i];
                          final isCurrent = i == data.points.length - 1;
                          return Expanded(
                            child: Tooltip(
                              message: pt.outflow > 0
                                  ? '${pt.label}\nMasuk: ${CurrencyFormatter.format(pt.inflow)}\nKeluar: -${CurrencyFormatter.format(pt.outflow)}\nNeto: ${CurrencyFormatter.formatSigned(pt.net)}'
                                  : '${pt.label}\nMasuk: ${CurrencyFormatter.format(pt.inflow)}',
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    Text(
                                      pt.inflow > 0
                                          ? CurrencyFormatter.formatCompact(
                                              pt.inflow,
                                            ).replaceFirst('Rp ', '')
                                          : '0',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: tt.labelSmall?.copyWith(
                                        fontSize: 10,
                                        fontWeight: isCurrent
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                        color: pt.inflow > 0
                                            ? (isCurrent
                                                  ? AppColors.textPrimary(
                                                      context,
                                                    )
                                                  : muted)
                                            : AppColors.textSubtle(context),
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    AnimatedContainer(
                                      duration: const Duration(
                                        milliseconds: 220,
                                      ),
                                      curve: Curves.easeOutCubic,
                                      height: pt.inflow <= 0
                                          ? 6.0
                                          : ((pt.inflow / maxInflow) * 80.0)
                                                .clamp(10.0, 80.0),
                                      decoration: BoxDecoration(
                                        color: pt.inflow <= 0
                                            ? emptyBar
                                            : (isCurrent
                                                  ? accent
                                                  : inactiveBar),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      _shortPeriodLabel(pt.label),
                                      style: tt.labelSmall?.copyWith(
                                        color: isCurrent
                                            ? AppColors.textPrimary(context)
                                            : muted,
                                        fontWeight: isCurrent
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                      ),
                                    ),
                                    Text(
                                      pt.outflow > 0
                                          ? '-${CurrencyFormatter.formatCompact(pt.outflow).replaceFirst('Rp ', '')}'
                                          : (pt.inflow > 0 ? 'masuk' : '–'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: tt.labelSmall?.copyWith(
                                        fontSize: 9.5,
                                        color: pt.outflow > 0
                                            ? expenseColor
                                            : AppColors.textSubtle(context),
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
              if (totalInflow == 0) ...[
                const SizedBox(height: 12),
                Text(
                  'Belum ada dana masuk ke pos ${data.pocket.name} dalam 6 periode terakhir',
                  style: tt.bodySmall?.copyWith(color: muted),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
