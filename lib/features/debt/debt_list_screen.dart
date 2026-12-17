import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/widgets/amount_text.dart';
import 'package:sakuin/core/widgets/empty_state.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/features/debt/batch_settle_debt_sheet.dart';
import 'package:sakuin/features/debt/debt_detail_screen.dart';
import 'package:sakuin/features/debt/debt_form_sheet.dart';
import 'package:sakuin/features/debt/debt_providers.dart';
import 'package:sakuin/features/debt/person_debt_screen.dart';

class DebtListScreen extends ConsumerStatefulWidget {
  const DebtListScreen({super.key});

  @override
  ConsumerState<DebtListScreen> createState() => _DebtListScreenState();
}

class _DebtListScreenState extends ConsumerState<DebtListScreen> {
  String _viewMode = 'they_owe'; // 'they_owe' | 'i_owe' | 'people'
  String _statusFilter = 'open'; // 'open' | 'settled' | 'overdue'

  @override
  Widget build(BuildContext context) {
    final debtsAsync = ref.watch(allDebtsProvider);
    final peopleAsync = ref.watch(personDebtSummariesProvider);
    final totals = ref.watch(debtTotalsProvider);
    final tt = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Hutang & Piutang'),
        actions: [
          if (totals.iOweTotal > 0 || totals.theyOweTotal > 0)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton.icon(
                onPressed: () => showBatchSettleDebtSheet(
                  context,
                  initialDirection: _viewMode == 'i_owe'
                      ? 'i_owe'
                      : (_viewMode == 'they_owe'
                            ? 'they_owe'
                            : (totals.iOweTotal > 0 ? 'i_owe' : 'they_owe')),
                ),
                icon: const Icon(Icons.done_all_rounded, size: 18),
                label: const Text('Bayar Sekaligus'),
              ),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showDebtFormSheet(
          context,
          initialDirection: _viewMode == 'i_owe' ? 'i_owe' : 'they_owe',
        ),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Catat Hutang'),
      ),
      body: Column(
        children: [
          // Ringkasan Total Hutang & Piutang
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: NeobankCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Akan Diterima',
                              style: tt.labelMedium?.copyWith(
                                color: AppColors.textMuted(context),
                              ),
                            ),
                            const SizedBox(height: 6),
                            AmountText(
                              amount: totals.theyOweTotal,
                              type: 'income',
                              style: tt.titleLarge,
                            ),
                          ],
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 40,
                        margin: const EdgeInsets.symmetric(horizontal: 16),
                        color: AppColors.border(context),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Harus Dibayar',
                              style: tt.labelMedium?.copyWith(
                                color: AppColors.textMuted(context),
                              ),
                            ),
                            const SizedBox(height: 6),
                            AmountText(
                              amount: totals.iOweTotal,
                              type: 'expense',
                              style: tt.titleLarge,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  Divider(
                    height: 28,
                    thickness: 1,
                    color: AppColors.border(context),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Saldo Bersih',
                        style: tt.bodyMedium?.copyWith(
                          color: AppColors.textMuted(context),
                        ),
                      ),
                      AmountText(
                        amount: totals.net,
                        type: totals.net > 0
                            ? 'income'
                            : (totals.net < 0 ? 'expense' : null),
                        signed: true,
                        style: tt.titleMedium,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // Segmented Tab (Piutang / Hutang Saya / Per Orang)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'they_owe', label: Text('Piutang')),
                  ButtonSegment(value: 'i_owe', label: Text('Hutang Saya')),
                  ButtonSegment(value: 'people', label: Text('Per Orang')),
                ],
                selected: {_viewMode},
                onSelectionChanged: (s) => setState(() => _viewMode = s.first),
              ),
            ),
          ),

          if (_viewMode != 'people') ...[
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  ChoiceChip(
                    showCheckmark: false,
                    label: const Text('Aktif'),
                    selected: _statusFilter == 'open',
                    onSelected: (_) => setState(() => _statusFilter = 'open'),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    showCheckmark: false,
                    label: const Text('Jatuh Tempo'),
                    selected: _statusFilter == 'overdue',
                    onSelected: (_) =>
                        setState(() => _statusFilter = 'overdue'),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    showCheckmark: false,
                    label: const Text('Lunas'),
                    selected: _statusFilter == 'settled',
                    onSelected: (_) =>
                        setState(() => _statusFilter = 'settled'),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),

          Expanded(
            child: _viewMode == 'people'
                ? peopleAsync.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (e, _) => Center(child: Text('Error: $e')),
                    data: (people) {
                      if (people.isEmpty) {
                        return EmptyState(
                          icon: Icons.people_outline_rounded,
                          title: 'Belum ada kontak teman',
                          subtitle: 'Kontak teman otomatis tersimpan saat kamu mencatat hutang-piutang.',
                          actionLabel: 'Catat Hutang',
                          onAction: () => showDebtFormSheet(context),
                        );
                      }
                      return ListView(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                        children: [
                          NeobankGroupedCard(
                            dividerIndent: 72,
                            children: [
                              for (final summary in people)
                                _PersonSummaryRow(summary: summary),
                            ],
                          ),
                        ],
                      );
                    },
                  )
                : debtsAsync.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (e, _) => Center(child: Text('Error: $e')),
                    data: (allDebts) {
                      final filtered = allDebts.where((d) {
                        if (d.debt.direction != _viewMode) return false;
                        if (_statusFilter == 'settled') {
                          return d.debt.status == 'settled';
                        }
                        if (_statusFilter == 'overdue') {
                          return d.isOverdue;
                        }
                        return d.debt.status == 'open';
                      }).toList();

                      if (filtered.isEmpty) {
                        return EmptyState(
                          icon: Icons.handshake_outlined,
                          title: 'Tidak ada catatan',
                          subtitle: _statusFilter == 'overdue'
                              ? 'Tidak ada hutang atau piutang yang melewati jatuh tempo.'
                              : 'Ketuk tombol "Catat Hutang" untuk menambahkan catatan baru.',
                          actionLabel: 'Catat Hutang',
                          onAction: () => showDebtFormSheet(
                            context,
                            initialDirection: _viewMode,
                          ),
                        );
                      }

                      return ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (_, idx) => _DebtCard(item: filtered[idx]),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _PersonSummaryRow extends StatelessWidget {
  const _PersonSummaryRow({required this.summary});

  final PersonDebtSummary summary;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final net = summary.netTheyOwe;
    final accent = net > 0
        ? AppColors.income(context)
        : (net < 0 ? AppColors.expense(context) : AppColors.textMuted(context));
    final subtitle = net > 0
        ? 'Berutang ke kamu'
        : (net < 0 ? 'Kamu berutang' : 'Semua lunas');
    final initial = summary.person.name.isNotEmpty
        ? summary.person.name[0].toUpperCase()
        : '?';

    return InkWell(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PersonDebtScreen(person: summary.person),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: net == 0
                    ? AppColors.surfaceSubtle(context)
                    : accent.withValues(
                        alpha: AppColors.isDark(context) ? 0.14 : 0.10,
                      ),
                borderRadius: BorderRadius.circular(12),
              ),
              alignment: Alignment.center,
              child: Text(
                initial,
                style: tt.titleSmall?.copyWith(color: accent),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    summary.person.name,
                    style: tt.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: tt.bodySmall?.copyWith(
                      color: AppColors.textMuted(context),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (net != 0)
              AmountText(
                amount: net.abs(),
                type: net > 0 ? 'income' : 'expense',
                style: tt.titleSmall,
              )
            else
              NeobankStatusPill(
                label: 'Lunas',
                color: AppColors.textMuted(context),
                backgroundColor: AppColors.surfaceSubtle(context),
              ),
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: AppColors.textMuted(context),
            ),
          ],
        ),
      ),
    );
  }
}

class _DebtCard extends ConsumerWidget {
  const _DebtCard({required this.item});

  final DebtWithSummary item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tt = Theme.of(context).textTheme;
    final isTheyOwe = item.debt.direction == 'they_owe';
    final isSettled = item.debt.status == 'settled';
    final color = isTheyOwe
        ? AppColors.income(context)
        : AppColors.expense(context);
    final initial = item.person.name.isNotEmpty
        ? item.person.name[0].toUpperCase()
        : '?';

    return NeobankCard(
      padding: const EdgeInsets.all(16),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => DebtDetailScreen(debtId: item.debt.id),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: color.withValues(
                    alpha: AppColors.isDark(context) ? 0.14 : 0.10,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: Text(
                  initial,
                  style: tt.titleSmall?.copyWith(color: color),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.person.name,
                      style: tt.titleSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (item.debt.note.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        item.debt.note,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tt.bodySmall?.copyWith(
                          color: AppColors.textMuted(context),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  AmountText(
                    amount: item.remaining == 0
                        ? item.debt.principal
                        : item.remaining,
                    type: isTheyOwe ? 'income' : 'expense',
                    style: tt.titleMedium,
                  ),
                  if (item.debt.dueDate != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Tempo ${AppDateUtils.formatShortDate(DateTime.fromMillisecondsSinceEpoch(item.debt.dueDate!).toLocal())}',
                      style: tt.labelSmall?.copyWith(
                        color: item.isOverdue
                            ? AppColors.expense(context)
                            : AppColors.textMuted(context),
                      ),
                    ),
                  ] else if (isSettled) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Lunas',
                      style: tt.labelSmall?.copyWith(
                        color: AppColors.income(context),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          NeobankProgressBar(value: item.progress, height: 6, color: color),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Terbayar ${CurrencyFormatter.format(item.paidTotal)} / ${CurrencyFormatter.format(item.debt.principal)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.labelMedium?.copyWith(
                    color: AppColors.textMuted(context),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (item.remaining > 0) ...[
                const SizedBox(width: 8),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () =>
                      ref.read(debtActionsProvider).shareBillingReminder(item),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.share_rounded,
                          size: 15,
                          color: AppColors.accent(context),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Ingatkan',
                          style: tt.labelMedium?.copyWith(
                            color: AppColors.accent(context),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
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
