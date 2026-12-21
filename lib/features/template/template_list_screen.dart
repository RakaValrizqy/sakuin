import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/haptics.dart';
import 'package:sakuin/core/widgets/amount_text.dart';
import 'package:sakuin/core/widgets/empty_state.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/features/template/template_apply_sheet.dart';
import 'package:sakuin/features/template/template_form_sheet.dart';
import 'package:sakuin/features/template/template_providers.dart';
import 'package:sakuin/features/transaction/split_transaction_sheet.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

/// Layar manajemen & eksekusi 1-ketuk Paket Transaksi Multi-Item.
class TemplateListScreen extends ConsumerWidget {
  const TemplateListScreen({super.key});

  Future<void> _applyTemplate(
    BuildContext context,
    WidgetRef ref,
    TransactionTemplateWithItems item,
  ) async {
    final wallets =
        ref.read(walletsWithBalancesProvider).valueOrNull ?? const [];
    if (wallets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Buat minimal 1 dompet terlebih dahulu')),
      );
      return;
    }

    int walletId =
        (item.template.defaultWalletId != null &&
            wallets.any((w) => w.wallet.id == item.template.defaultWalletId))
        ? item.template.defaultWalletId!
        : wallets.first.wallet.id;

    final res = await showApplyTemplateSheet(
      context,
      template: item,
      wallets: wallets,
      initialWalletId: walletId,
      initialActualAmount: item.totalAmount,
      primaryLabel: 'Catat',
      customizeLabel: 'Edit Item',
    );
    if (res == null || !context.mounted) return;

    if (res.action == 'customize') {
      await ref
          .read(templateActionsProvider)
          .markTemplateUsed(item.template.id);
      if (!context.mounted) return;
      await showSplitNewTransactionSheet(
        context,
        totalAmount: res.actualAmount,
        walletId: res.walletId,
        occurredAt: DateTime.now(),
        merchantName: item.template.merchantName ?? item.template.name,
        type: item.template.type,
        initialTemplate: item,
      );
      return;
    }

    await ref
        .read(templateActionsProvider)
        .applyTemplate(
          templateId: item.template.id,
          walletId: res.walletId,
          overrideItems: res.wasAdjusted ? res.adjustedItems : null,
        );
    AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.wasAdjusted
                ? 'Paket "${item.template.name}" disesuaikan & dicatat (${CurrencyFormatter.format(res.actualAmount)})'
                : 'Paket "${item.template.name}" (${CurrencyFormatter.format(item.totalAmount)}) berhasil dicatat',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final templatesAsync = ref.watch(transactionTemplatesProvider);
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);
    final accent = AppColors.accent(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Paket Transaksi')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showTemplateFormSheet(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Paket Baru'),
      ),
      body: templatesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Gagal memuat paket: $e')),
        data: (list) {
          if (list.isEmpty) {
            return EmptyState(
              icon: Icons.layers_outlined,
              title: 'Belum ada Paket Transaksi',
              subtitle: 'Simpan kombinasi belanja rutin (mis. Sarapan: Nasi Kuning + Telur) agar bisa dicatat semua itemnya dalam 1 ketukan.',
              actionLabel: 'Buat Paket Pertama',
              onAction: () => showTemplateFormSheet(context),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
            itemCount: list.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (_, idx) {
              final item = list[idx];
              final tpl = item.template;
              final metaParts = <String>[
                '${item.items.length} item (${item.totalQuantity} qty)',
                if (tpl.merchantName != null &&
                    tpl.merchantName!.trim().isNotEmpty)
                  tpl.merchantName!.trim(),
                if (tpl.useCount > 0) 'Dipakai ${tpl.useCount}x',
              ];

              return NeobankCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: AppColors.accentSoft(context),
                            borderRadius: BorderRadius.circular(13),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.layers_rounded,
                            size: 20,
                            color: accent,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tpl.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: tt.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                metaParts.join(' • '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: tt.bodySmall?.copyWith(color: muted),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        AmountText(
                          amount: item.totalAmount,
                          type: tpl.type,
                          style: tt.titleSmall?.copyWith(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final it in item.items.take(4))
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceSubtle(context),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              it.quantity > 1
                                  ? '${it.quantity}x ${it.itemName}'
                                  : it.itemName,
                              style: tt.labelSmall?.copyWith(
                                color: AppColors.textPrimary(context),
                              ),
                            ),
                          ),
                        if (item.items.length > 4)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceSubtle(context),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '+${item.items.length - 4} lagi',
                              style: tt.labelSmall?.copyWith(color: muted),
                            ),
                          ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Divider(
                        height: 1,
                        color: AppColors.border(context),
                      ),
                    ),
                    Row(
                      children: [
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: muted,
                            minimumSize: const Size(0, 38),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          onPressed: () =>
                              showTemplateFormSheet(context, existing: item),
                          child: const Text('Edit'),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.expense(context),
                            minimumSize: const Size(0, 38),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          onPressed: () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: Text('Hapus Paket "${tpl.name}"?'),
                                content: const Text(
                                  'Riwayat transaksi yang sudah tercatat sebelumnya tidak akan ikut terhapus.',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    child: const Text('Batal'),
                                  ),
                                  FilledButton(
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: const Text('Hapus'),
                                  ),
                                ],
                              ),
                            );
                            if (ok == true) {
                              await ref
                                  .read(templateActionsProvider)
                                  .deleteTemplate(tpl.id);
                            }
                          },
                          child: const Text('Hapus'),
                        ),
                        const Spacer(),
                        FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.accentSoft(context),
                            foregroundColor: accent,
                            minimumSize: const Size(0, 38),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                          ),
                          onPressed: () => _applyTemplate(context, ref, item),
                          icon: const Icon(Icons.bolt_rounded, size: 17),
                          label: const Text('Catat'),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
