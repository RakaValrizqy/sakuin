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
          final cs = Theme.of(ctx).colorScheme;
          final totalShown = txs.fold<int>(
            0,
            (sum, d) => sum + d.transaction.amount,
          );
          final effectiveTotal = totalShown > 0 ? totalShown : category.total;
          final txCount = txs.isNotEmpty ? txs.length : category.count;
          final avgPerTx = txCount > 0 ? effectiveTotal ~/ txCount : 0;

          // Kelompokkan transaksi per tanggal (dayKey) agar tanggal & subtotal harian jelas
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
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CategoryIconBadge(
                            iconKey: category.icon,
                            colorValue: category.color,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  category.categoryName,
                                  style: tt.titleLarge,
                                ),
                                Text(
                                  '$txCount transaksi • ${period.label}',
                                  style: tt.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          AmountText(
                            amount: effectiveTotal,
                            type: type,
                            style: tt.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      if (txCount > 1) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHighest.withValues(
                              alpha: 0.55,
                            ),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Rata-rata per transaksi',
                                style: tt.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                              Text(
                                CurrencyFormatter.format(avgPerTx),
                                style: tt.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: txs.isEmpty
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              'Termasuk biaya admin transfer (lihat daftar transaksi)',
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
                                  color: cs.surfaceContainerHighest.withValues(
                                    alpha: 0.45,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 8,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.calendar_today_rounded,
                                        size: 14,
                                        color: cs.onSurfaceVariant,
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          AppDateUtils.formatDayDate(dayDate),
                                          style: tt.labelMedium?.copyWith(
                                            fontWeight: FontWeight.w700,
                                            color: cs.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                      AmountText(
                                        amount: daySubtotal,
                                        type: type,
                                        signed: true,
                                        style: tt.labelMedium?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                for (var i = 0; i < dayItems.length; i++) ...[
                                  if (i > 0)
                                    const Divider(height: 1, indent: 16),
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
    );
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        final tt = Theme.of(ctx).textTheme;
        final cs = Theme.of(ctx).colorScheme;
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.68,
          maxChildSize: 0.92,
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
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(item.pocketName, style: tt.titleLarge),
                              Text(
                                '${events.length} aktivitas • ${period.label}',
                                style: tt.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          CurrencyFormatter.formatSigned(item.netInflow),
                          style: tt.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: item.netInflow >= 0
                                ? AppColors.income(ctx)
                                : AppColors.expense(ctx),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHighest.withValues(
                          alpha: 0.55,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Total Masuk',
                                  style: tt.labelSmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                                Text(
                                  CurrencyFormatter.format(item.totalInflow),
                                  style: tt.labelLarge?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.income(ctx),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (item.allocationOut > 0)
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Tarik / Keluar',
                                    style: tt.labelSmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                  Text(
                                    '-${CurrencyFormatter.format(item.allocationOut)}',
                                    style: tt.labelLarge?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.expense(ctx),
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
                                  'Neto Masuk',
                                  style: tt.labelSmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                                Text(
                                  CurrencyFormatter.formatSigned(
                                    item.netInflow,
                                  ),
                                  style: tt.labelLarge?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: item.netInflow >= 0
                                        ? AppColors.income(ctx)
                                        : AppColors.expense(ctx),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: events.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.inbox_outlined,
                                size: 36,
                                color: cs.onSurfaceVariant,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Belum ada alokasi atau pemasukan langsung ke pos ini pada periode ini.',
                                textAlign: TextAlign.center,
                                style: tt.bodyMedium?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.separated(
                        controller: scrollCtrl,
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                        itemCount: events.length,
                        separatorBuilder: (_, _) =>
                            const Divider(height: 1, indent: 50),
                        itemBuilder: (_, idx) {
                          final ev = events[idx];
                          final dt = DateTime.fromMillisecondsSinceEpoch(
                            ev.timestamp,
                          );
                          final isPositive = ev.amount >= 0;
                          final color = isPositive
                              ? AppColors.income(ctx)
                              : AppColors.expense(ctx);
                          final IconData icon;
                          if (ev.kind == 'direct_income') {
                            icon = Icons.add_circle_outline_rounded;
                          } else if (ev.kind == 'allocation_out') {
                            icon = Icons.north_east_rounded;
                          } else {
                            icon = Icons.south_west_rounded;
                          }

                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    color: color.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  child: Icon(icon, size: 19, color: color),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        ev.title,
                                        style: tt.titleSmall?.copyWith(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      if (ev.subtitle.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          ev.subtitle,
                                          style: tt.bodySmall?.copyWith(
                                            color: cs.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                      const SizedBox(height: 3),
                                      Text(
                                        '${AppDateUtils.formatDayDate(dt)} • ${AppDateUtils.formatTime(dt)}',
                                        style: tt.labelSmall?.copyWith(
                                          color: cs.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  CurrencyFormatter.formatSigned(ev.amount),
                                  style: tt.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: color,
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
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Laporan'),
        actions: [
          if (reportAsync.valueOrNull != null)
            PopupMenuButton<String>(
              tooltip: 'Ekspor laporan',
              icon: _exporting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.ios_share_rounded),
              onSelected: (fmt) => _export(fmt, reportAsync.valueOrNull!),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'csv',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.table_chart_outlined),
                    title: Text('Ekspor CSV'),
                  ),
                ),
                PopupMenuItem(
                  value: 'pdf',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.picture_as_pdf_outlined),
                    title: Text('Ekspor PDF'),
                  ),
                ),
              ],
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 100),
        children: [
          // Preset Periode Cepat
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _PeriodChip(
                  label: 'Periode ini',
                  selected: selection.preset == ReportPeriodPreset.thisPeriod,
                  onTap: () =>
                      ref
                          .read(reportPeriodSelectionProvider.notifier)
                          .state = const ReportPeriodSelection(
                        preset: ReportPeriodPreset.thisPeriod,
                      ),
                ),
                const SizedBox(width: 8),
                _PeriodChip(
                  label: 'Periode lalu',
                  selected: selection.preset == ReportPeriodPreset.lastPeriod,
                  onTap: () =>
                      ref
                          .read(reportPeriodSelectionProvider.notifier)
                          .state = const ReportPeriodSelection(
                        preset: ReportPeriodPreset.lastPeriod,
                      ),
                ),
                const SizedBox(width: 8),
                _PeriodChip(
                  label: '7 Hari',
                  selected: selection.preset == ReportPeriodPreset.last7Days,
                  onTap: () =>
                      ref
                          .read(reportPeriodSelectionProvider.notifier)
                          .state = const ReportPeriodSelection(
                        preset: ReportPeriodPreset.last7Days,
                      ),
                ),
                const SizedBox(width: 8),
                _PeriodChip(
                  label: '30 Hari',
                  selected: selection.preset == ReportPeriodPreset.last30Days,
                  onTap: () =>
                      ref
                          .read(reportPeriodSelectionProvider.notifier)
                          .state = const ReportPeriodSelection(
                        preset: ReportPeriodPreset.last30Days,
                      ),
                ),
                const SizedBox(width: 8),
                _PeriodChip(
                  label: 'Tahun ini',
                  selected: selection.preset == ReportPeriodPreset.thisYear,
                  onTap: () =>
                      ref
                          .read(reportPeriodSelectionProvider.notifier)
                          .state = const ReportPeriodSelection(
                        preset: ReportPeriodPreset.thisYear,
                      ),
                ),
                const SizedBox(width: 8),
                _PeriodChip(
                  label: 'Kustom',
                  selected: selection.preset == ReportPeriodPreset.custom,
                  onTap: _pickCustomRange,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          reportAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()),
            ),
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

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Ringkasan Periode + Perbandingan
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(data.period.label, style: tt.titleMedium),
                              Text(
                                '${data.period.totalDays} hari',
                                style: tt.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: _MetricColumn(
                                  label: 'Pemasukan',
                                  amount: data.summary.income,
                                  type: 'income',
                                  deltaPercent: incChange,
                                  lowerIsBetter: false,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _MetricColumn(
                                  label: 'Pengeluaran',
                                  amount: data.summary.expense,
                                  type: 'expense',
                                  deltaPercent: expChange,
                                  lowerIsBetter: true,
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: 22),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Selisih Arus Kas',
                                    style: tt.bodySmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                  AmountText(
                                    amount: data.summary.net,
                                    type: data.summary.net >= 0
                                        ? 'income'
                                        : 'expense',
                                    signed: true,
                                    style: tt.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    'Rata-rata Pengeluaran / Hari',
                                    style: tt.bodySmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                  AmountText(
                                    amount: data.dailyAverageExpense,
                                    style: tt.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Grafik Donut per Kategori
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Per Kategori', style: tt.titleMedium),
                              SegmentedButton<String>(
                                showSelectedIcon: false,
                                style: const ButtonStyle(
                                  visualDensity: VisualDensity.compact,
                                ),
                                segments: const [
                                  ButtonSegment(
                                    value: 'expense',
                                    label: Text('Keluar'),
                                  ),
                                  ButtonSegment(
                                    value: 'income',
                                    label: Text('Masuk'),
                                  ),
                                ],
                                selected: {reportType},
                                onSelectionChanged: (s) {
                                  setState(() => _selectedCategoryId = null);
                                  ref.read(reportTypeProvider.notifier).state =
                                      s.first;
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Center(
                            child: CategoryDonutChart(
                              items: data.categories,
                              total: chartTotal,
                              centerLabel: reportType == 'expense'
                                  ? 'Pengeluaran'
                                  : 'Pemasukan',
                              selectedCategoryId: _selectedCategoryId,
                              onSliceTap: (cat) => _drillDownCategory(
                                cat,
                                data.period,
                                reportType,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          if (data.categories.isEmpty)
                            Center(
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Text(
                                  'Belum ada transaksi pada periode ini',
                                  style: tt.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            )
                          else ...[
                            Center(
                              child: Text(
                                'Ketuk grafik atau kategori untuk melihat rincian transaksi',
                                style: tt.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            for (final cat in data.categories)
                              _CategoryBarRow(
                                item: cat,
                                total: chartTotal,
                                type: reportType,
                                onTap: () => _drillDownCategory(
                                  cat,
                                  data.period,
                                  reportType,
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Pada mode Pemasukan, tampilkan Dana Masuk & Riwayat 6 Bulan tepat di bawah rincian kategori
                  if (reportType == 'income') ...[
                    if ((pocketInflowAsync.valueOrNull ?? const [])
                        .isNotEmpty) ...[
                      _PocketInflowReportCard(
                        items: pocketInflowAsync.valueOrNull!,
                        periodIncome: data.summary.income,
                        onPocketTap: (item) =>
                            _showPocketInflowEventsSheet(item, data.period),
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (pocketMonthlyInflowAsync.valueOrNull != null &&
                        allPockets.isNotEmpty) ...[
                      _PocketMonthlyInflowCard(
                        data: pocketMonthlyInflowAsync.valueOrNull!,
                        allPockets: allPockets,
                        onSelectPocket: (id) =>
                            ref
                                    .read(
                                      selectedInflowPocketIdProvider.notifier,
                                    )
                                    .state =
                                id,
                      ),
                      const SizedBox(height: 16),
                    ],
                  ],

                  // Grafik Tren Harian
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Tren Harian', style: tt.titleMedium),
                          const SizedBox(height: 12),
                          PeriodTrendChart(points: data.trend),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Insight & Perbandingan Periode Otomatis
                  if (insightsAsync.valueOrNull != null) ...[
                    _PeriodInsightsCard(insights: insightsAsync.valueOrNull!),
                    const SizedBox(height: 16),
                  ],

                  // Laporan Khusus Pos Budget (Pemakaian & Sisa per Pos Gabungan)
                  if ((pocketReportAsync.valueOrNull ?? const [])
                      .isNotEmpty) ...[
                    _PocketBudgetReportCard(
                      items: pocketReportAsync.valueOrNull!,
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Pada mode Pengeluaran, tampilkan Dana Masuk & Riwayat 6 Bulan tepat berdampingan dengan Pos Budget
                  if (reportType != 'income') ...[
                    if ((pocketInflowAsync.valueOrNull ?? const [])
                        .isNotEmpty) ...[
                      _PocketInflowReportCard(
                        items: pocketInflowAsync.valueOrNull!,
                        periodIncome: data.summary.income,
                        onPocketTap: (item) =>
                            _showPocketInflowEventsSheet(item, data.period),
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (pocketMonthlyInflowAsync.valueOrNull != null &&
                        allPockets.isNotEmpty) ...[
                      _PocketMonthlyInflowCard(
                        data: pocketMonthlyInflowAsync.valueOrNull!,
                        allPockets: allPockets,
                        onSelectPocket: (id) =>
                            ref
                                    .read(
                                      selectedInflowPocketIdProvider.notifier,
                                    )
                                    .state =
                                id,
                      ),
                      const SizedBox(height: 16),
                    ],
                  ],

                  // Grafik Pertumbuhan Saldo & Tabungan (6 Periode Terakhir)
                  if ((growthAsync.valueOrNull ?? const []).isNotEmpty) ...[
                    _SavingsGrowthCard(
                      points: growthAsync.valueOrNull!,
                      allPockets: allPockets,
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Analitik Harga & Riwayat per Item
                  Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: cs.primaryContainer,
                        child: Icon(
                          Icons.insights_rounded,
                          color: cs.onPrimaryContainer,
                        ),
                      ),
                      title: const Text('Analitik Harga & Riwayat Item'),
                      subtitle: const Text(
                        'Pantau tren harga satuan, total qty, & perbandingan merchant',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const ItemPriceAnalyticsScreen(),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Kalender Pengeluaran Interaktif (Spending Heatmap)
                  const SpendingHeatmapCard(),
                  const SizedBox(height: 16),

                  // Ringkasan Anggaran
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Anggaran Periode Ini', style: tt.titleMedium),
                      TextButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const BudgetScreen(),
                          ),
                        ),
                        child: const Text('Kelola'),
                      ),
                    ],
                  ),
                  budgetsAsync.when(
                    loading: () => const SizedBox.shrink(),
                    error: (_, _) => const SizedBox.shrink(),
                    data: (budgets) {
                      if (budgets.isEmpty) {
                        return Card(
                          child: ListTile(
                            leading: const Icon(
                              Icons.pie_chart_outline_rounded,
                            ),
                            title: const Text('Belum ada anggaran bulanan'),
                            subtitle: const Text(
                              'Atur batas pengeluaran agar dapat peringatan 80% & 100%',
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const BudgetScreen(),
                              ),
                            ),
                          ),
                        );
                      }
                      return Column(
                        children: [
                          for (final b in budgets.take(3))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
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
        ],
      ),
    );
  }
}

class _PeriodInsightsCard extends StatelessWidget {
  const _PeriodInsightsCard({required this.insights});

  final PeriodInsights insights;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_graph_rounded, size: 20, color: cs.primary),
                const SizedBox(width: 8),
                Text('Insight Periode', style: tt.titleMedium),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _InsightStatBox(
                    icon: Icons.eco_outlined,
                    iconColor: AppColors.income(context),
                    label: 'No-Spend Day',
                    value: '${insights.noSpendDays} hari',
                    sub: 'dari ${insights.elapsedDays} hari berjalan',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _InsightStatBox(
                    icon: Icons.trending_up_rounded,
                    iconColor: cs.primary,
                    label: 'Proyeksi Akhir Periode',
                    value: CurrencyFormatter.formatCompact(
                      insights.projectedExpense,
                    ),
                    sub: 'estimasi ${insights.totalDays} hari',
                  ),
                ),
              ],
            ),
            if (insights.busiestWeekdayName != null ||
                insights.topItemName != null ||
                insights.topRisingCategory != null ||
                insights.topFallingCategory != null) ...[
              const Divider(height: 22),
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
                      'Paling naik vs periode lalu: ${insights.topRisingCategory!.categoryName} (+${CurrencyFormatter.format(insights.topRisingCategory!.deltaAmount)}${insights.topRisingCategory!.deltaPercent != null ? ' / +${insights.topRisingCategory!.deltaPercent!.round()}%' : ''})',
                ),
              if (insights.topFallingCategory != null)
                _InsightBullet(
                  icon: Icons.arrow_downward_rounded,
                  iconColor: AppColors.income(context),
                  text:
                      'Paling hemat vs periode lalu: ${insights.topFallingCategory!.categoryName} (-${CurrencyFormatter.format(insights.topFallingCategory!.deltaAmount.abs())}${insights.topFallingCategory!.deltaPercent != null ? ' / ${insights.topFallingCategory!.deltaPercent!.round()}%' : ''})',
                ),
            ],
          ],
        ),
      ),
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
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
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
                  style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          Text(sub, style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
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
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: iconColor ?? cs.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
      ),
    );
  }
}

class _PeriodChip extends StatelessWidget {
  const _PeriodChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
    );
  }
}

class _MetricColumn extends StatelessWidget {
  const _MetricColumn({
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
    final cs = Theme.of(context).colorScheme;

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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        const SizedBox(height: 2),
        AmountText(
          amount: amount,
          type: type,
          style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w800),
        ),
        if (deltaText != null)
          Text(deltaText, style: tt.labelSmall?.copyWith(color: deltaColor)),
      ],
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
    final cs = Theme.of(context).colorScheme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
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
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          item.categoryName,
                          style: tt.titleSmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        '${CurrencyFormatter.format(item.total)} ($pct%)',
                        style: tt.labelLarge?.copyWith(
                          color: type == 'expense'
                              ? AppColors.expense(context)
                              : AppColors.income(context),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: ratio,
                      minHeight: 6,
                      color: Color(item.color),
                      backgroundColor: cs.surfaceContainerHighest,
                    ),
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

class _PocketBudgetReportCard extends StatelessWidget {
  const _PocketBudgetReportCard({required this.items});

  final List<PocketReportSummary> items;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.savings_outlined, size: 20, color: cs.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Laporan per Pos Budget', style: tt.titleMedium),
                ),
                Text(
                  'Ketuk detail',
                  style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
            const SizedBox(height: 10),
            for (final item in items)
              InkWell(
                borderRadius: BorderRadius.circular(12),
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
                  padding: const EdgeInsets.symmetric(
                    vertical: 8,
                    horizontal: 4,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CategoryIconBadge(
                            iconKey: item.group.icon,
                            colorValue: item.group.color,
                            size: 32,
                            iconSize: 16,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.group.walletCount > 1
                                      ? '${item.group.displayName} (${item.group.walletCount} saku)'
                                      : item.group.displayName,
                                  style: tt.titleSmall,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  'Sisa ${CurrencyFormatter.formatCompact(item.group.totalBalance)} • ${item.txCount} tx',
                                  style: tt.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                'Terpakai ${CurrencyFormatter.formatCompact(item.spentInPeriod)}',
                                style: tt.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: item.spentInPeriod > 0
                                      ? AppColors.expense(context)
                                      : cs.onSurfaceVariant,
                                ),
                              ),
                              Text(
                                '${(item.usedRatio * 100).round()}% terpakai',
                                style: tt.labelSmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: item.usedRatio,
                          minHeight: 6,
                          color: Color(item.group.color),
                          backgroundColor: cs.surfaceContainerHighest,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SavingsGrowthCard extends StatelessWidget {
  const _SavingsGrowthCard({required this.points, required this.allPockets});

  final List<MonthlyGrowthPoint> points;
  final List<PocketWithBalance> allPockets;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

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

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.trending_up_rounded,
                  size: 20,
                  color: AppColors.income(context),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Pertumbuhan Saldo (6 Periode)',
                    style: tt.titleMedium,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color:
                        (totalDelta >= 0
                                ? AppColors.income(context)
                                : AppColors.expense(context))
                            .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${totalDelta >= 0 ? '+' : '-'}${CurrencyFormatter.formatCompact(totalDelta.abs())}',
                    style: tt.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: totalDelta >= 0
                          ? AppColors.income(context)
                          : AppColors.expense(context),
                    ),
                  ),
                ),
              ],
            ),
            if (savingsPocketsTotal > 0) ...[
              const SizedBox(height: 6),
              Text(
                'Total pos Tabungan & Dana Darurat saat ini: ${CurrencyFormatter.format(savingsPocketsTotal)}',
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              height: 145,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final pt in points)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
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
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              height:
                                  (pt.estimatedEndingBalance <= 0
                                          ? 6.0
                                          : (pt.estimatedEndingBalance /
                                                    maxBal) *
                                                82.0)
                                      .clamp(6.0, 82.0),
                              decoration: BoxDecoration(
                                color: pt.net >= 0
                                    ? AppColors.income(context)
                                          .withValues(alpha: 0.78)
                                    : AppColors.expense(context)
                                          .withValues(alpha: 0.7),
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              pt.label,
                              style: tt.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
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
                              ),
                            ),
                          ],
                        ),
                      ),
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

class _PocketInflowReportCard extends StatelessWidget {
  const _PocketInflowReportCard({
    required this.items,
    required this.periodIncome,
    required this.onPocketTap,
  });

  final List<PocketInflowSummary> items;
  final int periodIncome;
  final ValueChanged<PocketInflowSummary> onPocketTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final incomeColor = AppColors.income(context);
    final expenseColor = AppColors.expense(context);

    final totalAllInflow = items.fold<int>(0, (s, e) => s + e.totalInflow);
    final totalAllOutflow = items.fold<int>(0, (s, e) => s + e.allocationOut);
    final totalAllNet = totalAllInflow - totalAllOutflow;
    final maxInflow = items.fold<int>(
      0,
      (m, e) => e.totalInflow > m ? e.totalInflow : m,
    );
    final barDenom = periodIncome > 0
        ? periodIncome
        : (maxInflow > 0 ? maxInflow : 1);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.call_received_rounded, size: 20, color: incomeColor),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Dana Masuk ke Pos Budget',
                    style: tt.titleMedium,
                  ),
                ),
                Text(
                  'Ketuk rincian',
                  style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Total Masuk Pos',
                          style: tt.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          CurrencyFormatter.format(totalAllInflow),
                          style: tt.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: totalAllInflow > 0
                                ? incomeColor
                                : cs.onSurface,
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
                            'Tarik / Keluar',
                            style: tt.labelSmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            '-${CurrencyFormatter.formatCompact(totalAllOutflow)}',
                            style: tt.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: expenseColor,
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
                          periodIncome > 0
                              ? '${((totalAllInflow / periodIncome) * 100).clamp(0, 999).toStringAsFixed(0)}% pemasukan'
                              : 'Neto Masuk',
                          style: tt.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          'Neto ${CurrencyFormatter.formatSigned(totalAllNet)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tt.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: totalAllNet >= 0
                                ? incomeColor
                                : expenseColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            for (final item in items)
              Builder(
                builder: (context) {
                  final pctOfIncome = periodIncome > 0
                      ? (item.totalInflow / periodIncome) * 100
                      : null;
                  final ratio = (item.totalInflow / barDenom).clamp(0.0, 1.0);
                  final subParts = <String>[
                    if (item.allocationOut > 0)
                      'Tarik/Keluar -${CurrencyFormatter.formatCompact(item.allocationOut)}',
                    'Neto ${CurrencyFormatter.formatSigned(item.netInflow)}',
                    if (item.allocationOut == 0 &&
                        item.allocationIn > 0 &&
                        item.directIncome > 0)
                      'Alokasi ${CurrencyFormatter.formatCompact(item.allocationIn)} + Langsung ${CurrencyFormatter.formatCompact(item.directIncome)}',
                  ];

                  return InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => onPocketTap(item),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 8,
                        horizontal: 4,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              CategoryIconBadge(
                                iconKey: item.icon,
                                colorValue: item.color,
                                size: 34,
                                iconSize: 17,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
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
                                        if (pctOfIncome != null &&
                                            item.totalInflow > 0) ...[
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 1.5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: incomeColor.withValues(
                                                alpha: 0.12,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              '${pctOfIncome.toStringAsFixed(pctOfIncome >= 10 ? 0 : 1)}%',
                                              style: tt.labelSmall?.copyWith(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w700,
                                                color: incomeColor,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    Text(
                                      subParts.join(' • '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: tt.bodySmall?.copyWith(
                                        color: cs.onSurfaceVariant,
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
                                    item.totalInflow > 0
                                        ? '+${CurrencyFormatter.formatCompact(item.totalInflow)}'
                                        : 'Rp 0',
                                    style: tt.labelLarge?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: item.totalInflow > 0
                                          ? incomeColor
                                          : cs.onSurfaceVariant,
                                    ),
                                  ),
                                  Text(
                                    item.entryCount > 0
                                        ? '${item.entryCount} aktivitas'
                                        : 'Saldo ${CurrencyFormatter.formatCompact(item.currentBalance)}',
                                    style: tt.labelSmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: ratio,
                              minHeight: 6,
                              color: Color(item.color),
                              backgroundColor: cs.surfaceContainerHighest,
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
    );
  }
}

class _PocketMonthlyInflowCard extends StatelessWidget {
  const _PocketMonthlyInflowCard({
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
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final incomeColor = AppColors.income(context);
    final expenseColor = AppColors.expense(context);
    final pocketColor = Color(data.pocket.color);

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

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.bar_chart_rounded, size: 20, color: pocketColor),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Riwayat Dana Masuk per Pos (6 Bulan)',
                    style: tt.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final pwb in allPockets) ...[
                    ChoiceChip(
                      avatar: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: Color(pwb.pocket.color),
                          shape: BoxShape.circle,
                        ),
                      ),
                      label: Text(pwb.pocket.name),
                      selected: pwb.pocket.id == data.pocket.id,
                      onSelected: (_) => onSelectPocket(pwb.pocket.id),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _InsightStatBox(
                    icon: Icons.savings_outlined,
                    iconColor: pocketColor,
                    label: 'Total Masuk (6 Bln)',
                    value: CurrencyFormatter.formatCompact(totalInflow),
                    sub: totalOutflow > 0
                        ? 'Neto ${CurrencyFormatter.formatSigned(totalNet)}'
                        : (selectedBalance != null
                              ? 'Saldo ${CurrencyFormatter.formatCompact(selectedBalance)}'
                              : '6 periode terakhir'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _InsightStatBox(
                    icon: Icons.calendar_month_outlined,
                    iconColor: incomeColor,
                    label: 'Rata-rata / Bulan',
                    value: CurrencyFormatter.formatCompact(data.averageInflow),
                    sub: '$activeMonths/${data.points.length} periode terisi',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 148,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final pt in data.points)
                    Expanded(
                      child: Tooltip(
                        message: pt.outflow > 0
                            ? '${pt.label}\nMasuk: ${CurrencyFormatter.format(pt.inflow)}\nKeluar: -${CurrencyFormatter.format(pt.outflow)}\nNeto: ${CurrencyFormatter.formatSigned(pt.net)}'
                            : '${pt.label}\nMasuk: ${CurrencyFormatter.format(pt.inflow)}',
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                pt.inflow > 0
                                    ? CurrencyFormatter.formatCompact(pt.inflow)
                                          .replaceFirst('Rp ', '')
                                    : '0',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: tt.labelSmall?.copyWith(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: pt.inflow > 0
                                      ? cs.onSurface
                                      : cs.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 4),
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 220),
                                height: pt.inflow <= 0
                                    ? 6.0
                                    : ((pt.inflow / maxInflow) * 80.0).clamp(
                                        10.0,
                                        80.0,
                                      ),
                                decoration: BoxDecoration(
                                  color: pt.inflow > 0
                                      ? pocketColor.withValues(alpha: 0.85)
                                      : cs.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _shortPeriodLabel(pt.label),
                                style: tt.labelSmall?.copyWith(
                                  color: cs.onSurfaceVariant,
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
                                      : cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (totalInflow == 0) ...[
              const SizedBox(height: 8),
              Text(
                'Belum ada dana masuk ke pos ${data.pocket.name} dalam 6 periode terakhir.',
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
