import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/haptics.dart';
import 'package:sakuin/core/widgets/empty_state.dart';
import 'package:sakuin/features/template/template_form_sheet.dart';
import 'package:sakuin/features/template/template_providers.dart';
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

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Catat "${item.template.name}"?',
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                Text(
                  '${item.items.length} item (${item.totalQuantity} qty) • Total ${CurrencyFormatter.format(item.totalAmount)}',
                  style: Theme.of(ctx).textTheme.bodyMedium,
                ),
                const SizedBox(height: 10),
                for (final it in item.items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            it.quantity > 1
                                ? '• ${it.itemName} (${it.quantity}x @${CurrencyFormatter.formatCompact(it.unitPrice)})'
                                : '• ${it.itemName}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(
                          CurrencyFormatter.format(it.amount),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: walletId,
                  decoration: const InputDecoration(labelText: 'Dompet / Saku'),
                  items: [
                    for (final wb in wallets)
                      DropdownMenuItem(
                        value: wb.wallet.id,
                        child: Text(wb.wallet.name),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) setModalState(() => walletId = v);
                  },
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => Navigator.pop(ctx, true),
                    icon: const Icon(Icons.bolt_rounded),
                    label: Text(
                      'Catat Sekarang • ${CurrencyFormatter.format(item.totalAmount)}',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (confirmed != true || !context.mounted) return;
    await ref
        .read(templateActionsProvider)
        .applyTemplate(templateId: item.template.id, walletId: walletId);
    AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Paket "${item.template.name}" (${CurrencyFormatter.format(item.totalAmount)}) berhasil dicatat',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final templatesAsync = ref.watch(transactionTemplatesProvider);
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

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
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
            itemCount: list.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (_, idx) {
              final item = list[idx];
              final tpl = item.template;
              final isIncome = tpl.type == 'income';
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            backgroundColor: cs.primaryContainer,
                            child: Icon(
                              Icons.layers_rounded,
                              size: 20,
                              color: cs.onPrimaryContainer,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  tpl.name,
                                  style: tt.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  '${item.items.length} item (${item.totalQuantity} qty)${tpl.merchantName != null ? ' • ${tpl.merchantName}' : ''}${tpl.useCount > 0 ? ' • Dipakai ${tpl.useCount}x' : ''}',
                                  style: tt.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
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
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final it in item.items.take(4))
                            Chip(
                              visualDensity: VisualDensity.compact,
                              label: Text(
                                it.quantity > 1
                                    ? '${it.quantity}x ${it.itemName}'
                                    : it.itemName,
                                style: tt.labelSmall,
                              ),
                            ),
                          if (item.items.length > 4)
                            Chip(
                              visualDensity: VisualDensity.compact,
                              label: Text(
                                '+${item.items.length - 4} lagi',
                                style: tt.labelSmall,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () =>
                                showTemplateFormSheet(context, existing: item),
                            child: const Text('Edit'),
                          ),
                          TextButton(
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
                                      onPressed: () =>
                                          Navigator.pop(ctx, false),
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
                          const SizedBox(width: 6),
                          FilledButton.tonalIcon(
                            onPressed: () => _applyTemplate(context, ref, item),
                            icon: const Icon(Icons.bolt_rounded, size: 16),
                            label: const Text('Catat'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
