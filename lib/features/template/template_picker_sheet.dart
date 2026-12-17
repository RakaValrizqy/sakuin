import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/features/template/template_form_sheet.dart';
import 'package:sakuin/features/template/template_providers.dart';

/// Bottom sheet universal untuk memilih salah satu Paket Transaksi Multi-Item
/// dari fitur mana pun (QRIS/Notifikasi, Pecah Item, Tambah Hutang, Split Bill, Dana Titipan, Form Transaksi).
Future<TransactionTemplateWithItems?> showTemplatePickerSheet(
  BuildContext context, {
  String? filterType,
  int? targetAmount,
  String? merchantHint,
  String title = 'Pilih Paket Transaksi',
  String? subtitle,
}) {
  return showModalBottomSheet<TransactionTemplateWithItems>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _TemplatePickerSheet(
      filterType: filterType,
      targetAmount: targetAmount,
      merchantHint: merchantHint,
      title: title,
      subtitle: subtitle,
    ),
  );
}

class _TemplatePickerSheet extends ConsumerWidget {
  const _TemplatePickerSheet({
    this.filterType,
    this.targetAmount,
    this.merchantHint,
    required this.title,
    this.subtitle,
  });

  final String? filterType;
  final int? targetAmount;
  final String? merchantHint;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final templatesAsync = ref.watch(transactionTemplatesProvider);
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: tt.titleLarge)),
              TextButton.icon(
                onPressed: () => showTemplateFormSheet(context),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Buat Baru'),
              ),
            ],
          ),
          if (subtitle != null && subtitle!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
          const SizedBox(height: 12),
          Flexible(
            child: templatesAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => Text('Gagal memuat paket: $e'),
              data: (all) {
                final sorted = TemplateMatcher.sortByRelevance(
                  all,
                  targetAmount: targetAmount,
                  merchantHint: merchantHint,
                  filterType: filterType,
                );
                if (sorted.isEmpty) {
                  return Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.layers_outlined,
                          size: 36,
                          color: cs.onSurfaceVariant,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Belum ada Paket Transaksi yang cocok.',
                          style: tt.titleSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Buat paket belanja rutin dulu agar bisa dipakai di mana saja dalam 1 ketukan.',
                          textAlign: TextAlign.center,
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.tonalIcon(
                          onPressed: () => showTemplateFormSheet(context),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Buat Paket Pertama'),
                        ),
                      ],
                    ),
                  );
                }

                return ListView.separated(
                  shrinkWrap: true,
                  itemCount: sorted.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final item = sorted[idx];
                    final tpl = item.template;
                    final score = TemplateMatcher.matchScore(
                      item,
                      targetAmount: targetAmount,
                      merchantHint: merchantHint,
                      filterType: filterType,
                    );
                    final isExactMatch = score >= 2;
                    final isMerchantMatch = score == 1;
                    final isIncome = tpl.type == 'income';

                    return Card(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: isExactMatch
                            ? BorderSide(color: cs.primary, width: 1.5)
                            : BorderSide(color: cs.outlineVariant),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => Navigator.pop(context, item),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.layers_rounded,
                                    size: 20,
                                    color: cs.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      tpl.name,
                                      style: tt.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  if (isExactMatch)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      margin: const EdgeInsets.only(right: 8),
                                      decoration: BoxDecoration(
                                        color: cs.primaryContainer,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        'Cocok Persis',
                                        style: tt.labelSmall?.copyWith(
                                          color: cs.onPrimaryContainer,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    )
                                  else if (isMerchantMatch)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      margin: const EdgeInsets.only(right: 8),
                                      decoration: BoxDecoration(
                                        color: cs.secondaryContainer,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        'Merchant Cocok',
                                        style: tt.labelSmall?.copyWith(
                                          color: cs.onSecondaryContainer,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  Text(
                                    CurrencyFormatter.format(item.totalAmount),
                                    style: tt.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      color: isIncome
                                          ? AppColors.income(context)
                                          : AppColors.expense(context),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${item.items.length} item (${item.totalQuantity} qty)${tpl.merchantName != null ? ' • ${tpl.merchantName}' : ''}',
                                style: tt.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                item.items
                                    .map(
                                      (it) => it.quantity > 1
                                          ? '${it.quantity}x ${it.itemName} (${CurrencyFormatter.formatCompact(it.amount)})'
                                          : '${it.itemName} (${CurrencyFormatter.formatCompact(it.amount)})',
                                    )
                                    .join(' • '),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: tt.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
