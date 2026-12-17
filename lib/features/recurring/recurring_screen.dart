import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/widgets/amount_text.dart';
import 'package:sakuin/core/widgets/empty_state.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/features/recurring/recurring_form_sheet.dart';
import 'package:sakuin/features/recurring/recurring_service.dart';

class RecurringScreen extends ConsumerWidget {
  const RecurringScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rulesAsync = ref.watch(recurringRulesProvider);
    final pending = ref.watch(pendingRecurringRulesProvider);
    final tt = Theme.of(context).textTheme;
    final accent = AppColors.accent(context);
    final muted = AppColors.textMuted(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Transaksi Berulang')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showRecurringFormSheet(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Aturan Baru'),
      ),
      body: rulesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Gagal memuat: $e')),
        data: (rules) {
          if (rules.isEmpty) {
            return EmptyState(
              icon: Icons.event_repeat_rounded,
              title: 'Belum ada transaksi berulang',
              subtitle: 'Atur gaji bulanan, langganan, atau cicilan rutin agar tercatat otomatis tepat waktu.',
              actionLabel: 'Tambah Aturan',
              onAction: () => showRecurringFormSheet(context),
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 96),
            children: [
              if (pending.isNotEmpty) ...[
                NeobankSectionHeader(
                  title: 'Menunggu Konfirmasi',
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
                  trailing: NeobankStatusPill(
                    label: '${pending.length} jatuh tempo',
                    showDot: true,
                  ),
                ),
                for (final rule in pending)
                  NeobankCard(
                    margin: const EdgeInsets.only(bottom: 12),
                    borderColor: accent.withValues(
                      alpha: AppColors.isDark(context) ? 0.35 : 0.25,
                    ),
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
                                  Text(rule.title, style: tt.titleMedium),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Jatuh tempo ${AppDateUtils.formatShortDate(AppDateUtils.fromDayKey(rule.nextDue))}',
                                    style: tt.bodySmall?.copyWith(color: muted),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            AmountText(
                              amount: rule.amount,
                              type: rule.type,
                              signed: true,
                              style: tt.titleMedium,
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton(
                              onPressed: () => ref
                                  .read(recurringServiceProvider)
                                  .skipRuleOccurrence(rule),
                              child: const Text('Lewati'),
                            ),
                            const SizedBox(width: 8),
                            FilledButton(
                              onPressed: () => ref
                                  .read(recurringServiceProvider)
                                  .confirmRuleNow(rule),
                              child: const Text('Catat Sekarang'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
              NeobankSectionHeader(
                title: 'Semua Aturan',
                subtitle: 'Tahan lama pada item untuk menghapus aturan',
                padding: EdgeInsets.fromLTRB(
                  4,
                  pending.isEmpty ? 8 : 20,
                  4,
                  12,
                ),
                trailing: NeobankStatusPill(
                  label: '${rules.length} aturan',
                  color: muted,
                  backgroundColor: AppColors.surfaceSubtle(context),
                ),
              ),
              NeobankGroupedCard(
                children: [
                  for (final rule in rules)
                    InkWell(
                      onTap: () =>
                          showRecurringFormSheet(context, existing: rule),
                      onLongPress: () async {
                        await ref
                            .read(recurringServiceProvider)
                            .deleteRule(rule.id);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Aturan "${rule.title}" dihapus'),
                            ),
                          );
                        }
                      },
                      child: Padding(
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
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          rule.title,
                                          style: tt.titleSmall?.copyWith(
                                            color: rule.isActive ? null : muted,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      NeobankStatusPill(
                                        label: rule.autoCreate
                                            ? 'Otomatis'
                                            : 'Konfirmasi',
                                        color: rule.isActive
                                            ? (rule.autoCreate
                                                  ? accent
                                                  : AppColors.transfer(context))
                                            : muted,
                                        backgroundColor: rule.isActive
                                            ? null
                                            : AppColors.surfaceSubtle(context),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${frequencyLabel(rule.frequency)} • Berikutnya ${AppDateUtils.formatShortDate(AppDateUtils.fromDayKey(rule.nextDue))}',
                                    style: tt.bodySmall?.copyWith(color: muted),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                AmountText(
                                  amount: rule.amount,
                                  type: rule.type,
                                  signed: true,
                                  style: tt.titleSmall,
                                ),
                                const SizedBox(height: 2),
                                Switch(
                                  value: rule.isActive,
                                  onChanged: (v) => ref
                                      .read(recurringServiceProvider)
                                      .toggleActive(rule.id, v),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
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
