import 'dart:math' as math;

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
import 'package:sakuin/features/debt/debt_offset_sheet.dart';
import 'package:sakuin/features/debt/debt_providers.dart';

class PersonDebtScreen extends ConsumerWidget {
  const PersonDebtScreen({super.key, required this.person});

  final Person person;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allDebts = ref.watch(allDebtsProvider).valueOrNull ?? const [];
    final personDebts = allDebts
        .where((d) => d.person.id == person.id)
        .toList();

    var iOwe = 0;
    var theyOwe = 0;
    for (final d in personDebts) {
      if (d.debt.status != 'open') continue;
      if (d.debt.direction == 'i_owe') {
        iOwe += d.remaining;
      } else {
        theyOwe += d.remaining;
      }
    }
    final net = theyOwe - iOwe;

    final tt = Theme.of(context).textTheme;
    final canOffset = iOwe > 0 && theyOwe > 0;
    final offsetableAmount = math.min(iOwe, theyOwe);

    String summaryLine;
    String statusLabel;
    Color statusColor;
    if (net > 0) {
      summaryLine = '${person.name} berutang ke kamu';
      statusLabel = 'Piutang';
      statusColor = AppColors.income(context);
    } else if (net < 0) {
      summaryLine = 'Kamu berutang ke ${person.name}';
      statusLabel = 'Hutang Saya';
      statusColor = AppColors.expense(context);
    } else if (canOffset) {
      summaryLine =
          'Saldo bersih impas, bisa potong silang ${CurrencyFormatter.format(offsetableAmount)}';
      statusLabel = 'Bisa Potong Silang';
      statusColor = AppColors.accent(context);
    } else {
      summaryLine = 'Tidak ada sisa hutang aktif dengan ${person.name}';
      statusLabel = 'Lunas';
      statusColor = AppColors.income(context);
    }

    final openDebts = personDebts
        .where((d) => d.debt.status == 'open' && d.remaining > 0)
        .toList();
    final hasOpenIOwe = openDebts.any((d) => d.debt.direction == 'i_owe');

    return Scaffold(
      appBar: AppBar(
        title: Text(person.name),
        actions: [
          if (canOffset)
            IconButton(
              tooltip: 'Potong silang utang & piutang',
              icon: const Icon(Icons.compare_arrows_rounded),
              onPressed: () => showDebtOffsetSheet(context, person: person),
            ),
          if (openDebts.isNotEmpty)
            IconButton(
              tooltip: 'Lunasi beberapa item sekaligus',
              icon: const Icon(Icons.done_all_rounded),
              onPressed: () => showBatchSettleDebtSheet(
                context,
                initialDirection: hasOpenIOwe ? 'i_owe' : 'they_owe',
                personId: person.id,
                personName: person.name,
              ),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () =>
            showDebtFormSheet(context, prefillPersonName: person.name),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Catat Baru'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
        children: [
          NeobankCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Saldo Bersih',
                      style: tt.labelMedium?.copyWith(
                        color: AppColors.textMuted(context),
                      ),
                    ),
                    NeobankStatusPill(
                      label: statusLabel,
                      color: statusColor,
                      showDot: true,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                AmountText(
                  amount: net.abs(),
                  type: net > 0 ? 'income' : (net < 0 ? 'expense' : null),
                  style: tt.headlineMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  summaryLine,
                  style: tt.bodyMedium?.copyWith(
                    color: AppColors.textMuted(context),
                  ),
                ),
                if (person.phone != null && person.phone!.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(
                        Icons.phone_outlined,
                        size: 15,
                        color: AppColors.textMuted(context),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        person.phone!,
                        style: tt.bodySmall?.copyWith(
                          color: AppColors.textMuted(context),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ],
                if (canOffset) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle(context),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border(context)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Piutang',
                                style: tt.labelSmall?.copyWith(
                                  color: AppColors.textMuted(context),
                                ),
                              ),
                              const SizedBox(height: 2),
                              AmountText(
                                amount: theyOwe,
                                type: 'income',
                                style: tt.titleSmall,
                              ),
                            ],
                          ),
                        ),
                        Container(
                          width: 1,
                          height: 28,
                          margin: const EdgeInsets.symmetric(horizontal: 12),
                          color: AppColors.border(context),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Hutang Saya',
                                style: tt.labelSmall?.copyWith(
                                  color: AppColors.textMuted(context),
                                ),
                              ),
                              const SizedBox(height: 2),
                              AmountText(
                                amount: iOwe,
                                type: 'expense',
                                style: tt.titleSmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () =>
                          showDebtOffsetSheet(context, person: person),
                      icon: const Icon(Icons.compare_arrows_rounded, size: 18),
                      label: Text(
                        'Potong Silang (${CurrencyFormatter.format(offsetableAmount)})',
                      ),
                    ),
                  ),
                ],
                if (openDebts.isNotEmpty) ...[
                  SizedBox(height: canOffset ? 10 : 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: () => showBatchSettleDebtSheet(
                        context,
                        initialDirection: hasOpenIOwe ? 'i_owe' : 'they_owe',
                        personId: person.id,
                        personName: person.name,
                      ),
                      icon: const Icon(Icons.done_all_rounded, size: 18),
                      label: Text(
                        openDebts.length > 1
                            ? 'Bayar Sekaligus (${openDebts.length} item)'
                            : 'Bayar / Lunasi Sekarang',
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          NeobankSectionHeader(
            title: 'Semua Catatan',
            trailingLabel: '${personDebts.length} item',
          ),
          if (personDebts.isEmpty)
            const EmptyState(
              icon: Icons.handshake_outlined,
              title: 'Belum ada catatan',
              subtitle: 'Tambahkan catatan hutang atau piutang baru.',
            )
          else
            NeobankGroupedCard(
              children: [
                for (final item in personDebts)
                  _PersonDebtItemRow(item: item, person: person),
              ],
            ),
        ],
      ),
    );
  }
}

class _PersonDebtItemRow extends StatelessWidget {
  const _PersonDebtItemRow({required this.item, required this.person});

  final DebtWithSummary item;
  final Person person;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final isTheyOwe = item.debt.direction == 'they_owe';
    final isSettled = item.debt.status == 'settled';
    final accent = isTheyOwe
        ? AppColors.income(context)
        : AppColors.expense(context);

    return InkWell(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => DebtDetailScreen(debtId: item.debt.id),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.debt.note.isNotEmpty
                            ? item.debt.note
                            : (isTheyOwe
                                  ? 'Piutang dari ${person.name}'
                                  : 'Hutang ke ${person.name}'),
                        style: tt.titleSmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${isSettled ? 'Lunas' : (item.isOverdue ? 'Jatuh Tempo' : 'Aktif')} • ${AppDateUtils.formatShortDate(DateTime.fromMillisecondsSinceEpoch(item.debt.createdAt).toLocal())}',
                        style: tt.bodySmall?.copyWith(
                          color: item.isOverdue
                              ? AppColors.expense(context)
                              : AppColors.textMuted(context),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                AmountText(
                  amount: item.remaining == 0
                      ? item.debt.principal
                      : item.remaining,
                  type: isTheyOwe ? 'income' : 'expense',
                  style: tt.titleSmall,
                ),
              ],
            ),
            const SizedBox(height: 10),
            NeobankProgressBar(value: item.progress, height: 6, color: accent),
          ],
        ),
      ),
    );
  }
}
