import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/widgets/amount_text.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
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
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);
    final accent = AppColors.accent(context);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NeobankSheetHeader(
              title: title,
              subtitle: subtitle,
              padding: const EdgeInsets.only(bottom: 14),
              trailing: TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                onPressed: () => showTemplateFormSheet(context),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Buat Baru'),
              ),
            ),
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
                    return NeobankCard(
                      color: AppColors.surfaceSubtle(context),
                      padding: const EdgeInsets.all(22),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: AppColors.surface(context),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.layers_outlined,
                              size: 24,
                              color: muted,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Belum ada Paket Transaksi yang cocok',
                            style: tt.titleSmall,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Buat paket belanja rutin dulu agar bisa dipakai di mana saja dalam 1 ketukan.',
                            textAlign: TextAlign.center,
                            style: tt.bodySmall?.copyWith(color: muted),
                          ),
                          const SizedBox(height: 14),
                          FilledButton.tonalIcon(
                            onPressed: () => showTemplateFormSheet(context),
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('Buat Paket Pertama'),
                          ),
                        ],
                      ),
                    );
                  }

                  return ListView.separated(
                    shrinkWrap: true,
                    itemCount: sorted.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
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
                      final isNearMatch =
                          !isExactMatch &&
                          TemplateMatcher.isNearAmountMatch(item, targetAmount);
                      final isMerchantMatch =
                          !isExactMatch &&
                          !isNearMatch &&
                          TemplateMatcher.isMerchantMatch(item, merchantHint);
                      final delta = targetAmount != null
                          ? targetAmount! - item.totalAmount
                          : 0;

                      return NeobankCard(
                        radius: 16,
                        padding: const EdgeInsets.all(14),
                        borderColor: isExactMatch
                            ? accent.withValues(alpha: 0.55)
                            : (isNearMatch
                                  ? AppColors.warning(context)
                                        .withValues(alpha: 0.45)
                                  : null),
                        onTap: () => Navigator.pop(context, item),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: AppColors.accentSoft(context),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  alignment: Alignment.center,
                                  child: Icon(
                                    Icons.layers_rounded,
                                    size: 18,
                                    color: accent,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    tpl.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: tt.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (isExactMatch) ...[
                                  const SizedBox(width: 6),
                                  const NeobankStatusPill(label: 'Cocok'),
                                ] else if (isNearMatch) ...[
                                  const SizedBox(width: 6),
                                  NeobankStatusPill(
                                    label:
                                        'Mirip ${CurrencyFormatter.formatSigned(delta)}',
                                    color: AppColors.warning(context),
                                  ),
                                ] else if (isMerchantMatch) ...[
                                  const SizedBox(width: 6),
                                  NeobankStatusPill(
                                    label: 'Merchant',
                                    color: AppColors.transfer(context),
                                  ),
                                ],
                                const SizedBox(width: 8),
                                AmountText(
                                  amount: item.totalAmount,
                                  type: tpl.type,
                                  style: tt.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${item.items.length} item (${item.totalQuantity} qty)${tpl.merchantName != null && tpl.merchantName!.trim().isNotEmpty ? ' • ${tpl.merchantName}' : ''}',
                              style: tt.bodySmall?.copyWith(color: muted),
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
                              style: tt.bodySmall?.copyWith(
                                color: AppColors.textPrimary(context),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
