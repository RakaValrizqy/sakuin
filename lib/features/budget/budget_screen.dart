import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/widgets/category_icon.dart';
import 'package:sakuin/core/widgets/empty_state.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/features/budget/budget_form_sheet.dart';
import 'package:sakuin/features/budget/budget_providers.dart';

class BudgetScreen extends ConsumerWidget {
  const BudgetScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final budgetsAsync = ref.watch(budgetProgressListProvider);
    final startDay = ref.watch(
      settingsProvider.select((s) => s.periodStartDay),
    );
    final period = AppDateUtils.periodForDate(DateTime.now(), startDay);
    final remainingDays = period.remainingDaysFrom(DateTime.now());
    final tt = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Anggaran')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showBudgetFormSheet(context),
        icon: const Icon(Icons.add_rounded, size: 20),
        label: const Text('Tambah Anggaran'),
      ),
      body: budgetsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Gagal memuat anggaran: $e')),
        data: (items) {
          if (items.isEmpty) {
            return EmptyState(
              icon: Icons.pie_chart_outline_rounded,
              title: 'Belum ada anggaran',
              subtitle: 'Tetapkan batas pengeluaran bulanan total atau per kategori agar pengeluaran tetap terkendali.',
              actionLabel: 'Buat Anggaran',
              onAction: () => showBudgetFormSheet(context),
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
            children: [
              NeobankCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Periode aktif',
                            style: tt.labelSmall?.copyWith(
                              color: AppColors.textMuted(context),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(period.label, style: tt.titleSmall),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    NeobankStatusPill(
                      label: 'Sisa $remainingDays hari',
                      color: AppColors.accent(context),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              for (final item in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: BudgetProgressCard(
                    item: item,
                    onEdit: () =>
                        showBudgetFormSheet(context, existing: item.budget),
                    onDelete: () => ref
                        .read(budgetActionsProvider)
                        .deleteBudget(item.budget.id),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class BudgetProgressCard extends StatelessWidget {
  const BudgetProgressCard({
    super.key,
    required this.item,
    this.onEdit,
    this.onDelete,
  });

  final BudgetProgress item;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);

    final barColor = item.isExceeded
        ? AppColors.expense(context)
        : (item.isWarning
              ? AppColors.warning(context)
              : AppColors.accent(context));

    return NeobankCard(
      padding: const EdgeInsets.all(16),
      onTap: onEdit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CategoryIconBadge(
                iconKey: item.icon,
                colorValue: item.color,
                size: 40,
                iconSize: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.label,
                      style: tt.titleSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${CurrencyFormatter.format(item.spent)} / ${CurrencyFormatter.format(item.budget.amount)}',
                      style: tt.bodySmall?.copyWith(
                        color: muted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              NeobankStatusPill(label: '${item.percent}%', color: barColor),
              if (onDelete != null) ...[
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Hapus anggaran',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: muted,
                  ),
                  onPressed: onDelete,
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          NeobankProgressBar(value: item.ratio, color: barColor, height: 6),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  item.remaining >= 0
                      ? 'Sisa ${CurrencyFormatter.format(item.remaining)}'
                      : 'Melebihi ${CurrencyFormatter.format(item.remaining.abs())}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.labelMedium?.copyWith(
                    color: item.remaining < 0
                        ? AppColors.expense(context)
                        : muted,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (item.remaining > 0) ...[
                const SizedBox(width: 12),
                Text(
                  'Aman ${CurrencyFormatter.format(item.safeDailySpend)}/hari',
                  style: tt.labelMedium?.copyWith(
                    color: AppColors.income(context),
                    fontWeight: FontWeight.w500,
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
