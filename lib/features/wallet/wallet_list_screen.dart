import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/constants/app_icons.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/utils/amount_parser.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/spending_insights_calculator.dart';
import 'package:sakuin/core/utils/thousands_input_formatter.dart';
import 'package:sakuin/core/widgets/amount_text.dart';
import 'package:sakuin/core/widgets/category_icon.dart';
import 'package:sakuin/core/widgets/empty_state.dart';
import 'package:sakuin/features/trust/trust_list_screen.dart';
import 'package:sakuin/features/trust/trust_providers.dart';
import 'package:sakuin/features/wallet/income_allocation_sheet.dart';
import 'package:sakuin/features/wallet/pocket_group_detail_screen.dart';
import 'package:sakuin/features/wallet/pocket_sheets.dart';
import 'package:sakuin/features/wallet/transfer_sheet.dart';
import 'package:sakuin/features/wallet/unallocated_audit_sheet.dart';
import 'package:sakuin/features/wallet/wallet_detail_screen.dart';
import 'package:sakuin/features/wallet/wallet_form_sheet.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

class WalletListScreen extends ConsumerStatefulWidget {
  const WalletListScreen({super.key});

  @override
  ConsumerState<WalletListScreen> createState() => _WalletListScreenState();
}

class _WalletListScreenState extends ConsumerState<WalletListScreen> {
  bool _showArchived = false;

  Future<void> _showBalanceCorrectionDialog(WalletWithBalance wb) async {
    final ctrl = TextEditingController(
      text: CurrencyFormatter.format(wb.balance, withSymbol: false),
    );
    final confirmed = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Koreksi Saldo ${wb.wallet.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Saldo tercatat: ${CurrencyFormatter.format(wb.balance)}',
              style: Theme.of(ctx).textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [ThousandsSeparatorInputFormatter()],
              decoration: const InputDecoration(
                labelText: 'Saldo nyata sekarang',
                prefixText: 'Rp ',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () {
              final val = AmountParser.parse(ctrl.text);
              if (val != null) Navigator.pop(ctx, val);
            },
            child: const Text('Sesuaikan'),
          ),
        ],
      ),
    );
    ctrl.dispose();

    if (confirmed != null) {
      await ref
          .read(walletActionsProvider)
          .adjustBalance(
            walletId: wb.wallet.id,
            currentBalance: wb.balance,
            actualBalance: confirmed,
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Saldo berhasil dikoreksi')),
        );
      }
    }
  }

  Future<void> _deleteOrArchive(WalletWithBalance wb) async {
    final deleted = await ref
        .read(walletActionsProvider)
        .deleteOrArchiveWallet(wb.wallet.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          deleted
              ? 'Dompet "${wb.wallet.name}" dihapus'
              : 'Dompet "${wb.wallet.name}" diarsipkan karena sudah memiliki riwayat',
        ),
        action: deleted
            ? null
            : SnackBarAction(
                label: 'Urungkan',
                onPressed: () => ref
                    .read(walletActionsProvider)
                    .setArchived(wb.wallet.id, false),
              ),
      ),
    );
  }

  Future<void> _deletePocket(PocketWithBalance pb) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Hapus Pos "${pb.pocket.name}"?'),
        content: Text(
          pb.balance != 0
              ? 'Saldo pos sebesar ${CurrencyFormatter.format(pb.balance)} akan dikembalikan ke Saldo Bebas Global (total saldo dompet tetap sama).'
              : 'Pos ini akan dihapus atau diarsipkan jika sudah pernah dipakai transaksi.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Lanjutkan'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    final deleted = await ref
        .read(walletActionsProvider)
        .deleteOrArchivePocket(pb.pocket.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          deleted
              ? 'Pos "${pb.pocket.name}" dihapus (saldo dikembalikan ke Saldo Bebas)'
              : 'Pos "${pb.pocket.name}" diarsipkan (saldo dikembalikan ke Saldo Bebas)',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final allWalletsAsync = ref.watch(allWalletsWithBalancesProvider);
    final allPockets =
        ref.watch(allActivePocketsProvider).valueOrNull ?? const [];
    final recentAllocations =
        ref.watch(globalRecentAllocationsProvider).valueOrNull ?? const [];
    final totalBalance = ref.watch(totalBalanceProvider);
    final totalPhysicalBalance = ref.watch(totalPhysicalBalanceProvider);
    final totalTrustBalance = ref.watch(totalTrustBalanceProvider);
    final unallocated = ref.watch(globalUnallocatedBalanceProvider);
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    final pocketNameById = {
      for (final p in allPockets) p.pocket.id: p.pocket.name,
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('Saku & Pos Budget'),
        actions: [
          IconButton(
            tooltip: 'Transfer antar dompet',
            icon: const Icon(Icons.swap_horiz_rounded),
            onPressed: () => showTransferSheet(context),
          ),
          IconButton(
            tooltip: _showArchived ? 'Sembunyikan arsip' : 'Tampilkan arsip',
            icon: Icon(
              _showArchived ? Icons.archive_rounded : Icons.archive_outlined,
            ),
            onPressed: () => setState(() => _showArchived = !_showArchived),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showWalletFormSheet(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Dompet Baru'),
      ),
      body: allWalletsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Gagal memuat dompet: $e')),
        data: (allWallets) {
          final active = allWallets.where((w) => !w.wallet.isArchived).toList();
          final archived = allWallets
              .where((w) => w.wallet.isArchived)
              .toList();

          if (active.isEmpty && archived.isEmpty) {
            return EmptyState(
              icon: Icons.account_balance_wallet_outlined,
              title: 'Belum ada saku atau dompet',
              subtitle: 'Buat dompet pertamamu (Tunai, Bank, atau E-Wallet) untuk mulai mencatat keuangan.',
              actionLabel: 'Tambah Dompet',
              onAction: () => showWalletFormSheet(context),
            );
          }

          return CustomScrollView(
            slivers: [
              // 1. Kartu Total Saldo Aktif
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                  child: Card(
                    color: cs.primaryContainer.withValues(alpha: 0.45),
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  totalTrustBalance != 0
                                      ? 'Saldo Pribadi Bersih'
                                      : 'Total Saldo Aktif',
                                  style: tt.bodyMedium?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                AmountText(
                                  amount: totalBalance,
                                  style: tt.headlineMedium,
                                ),
                                if (totalTrustBalance != 0) ...[
                                  const SizedBox(height: 4),
                                  InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => const TrustListScreen(),
                                      ),
                                    ),
                                    child: Text(
                                      'Fisik rekening ${CurrencyFormatter.formatCompact(totalPhysicalBalance)} • Titipan ${CurrencyFormatter.formatCompact(totalTrustBalance)} ›',
                                      style: tt.labelSmall?.copyWith(
                                        color: cs.primary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: active.length >= 2
                                ? () => showTransferSheet(context)
                                : null,
                            icon: const Icon(Icons.swap_horiz_rounded),
                            label: const Text('Transfer'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // 2. Pos Budget Global (Amplop Gaya YNAB — Terpisah dari Dompet)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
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
                                  'Pos Budget Global',
                                  style: tt.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  'Jatah amplop lintas semua dompet • bayar dari dompet mana saja',
                                  style: tt.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonalIcon(
                            onPressed: () => showPocketFormSheet(
                              context,
                              unallocatedBalance: unallocated,
                            ),
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('Pos'),
                          ),
                        ],
                      ),
                      if (allPockets.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: () => showBulkAllocateSheet(
                                  context,
                                  totalWalletBalance: totalBalance,
                                  pockets: allPockets,
                                ),
                                icon: const Icon(Icons.tune_rounded, size: 18),
                                label: const Text('Atur Semua Alokasi'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: () => showPocketAllocateSheet(
                                context,
                                unallocatedBalance: unallocated,
                                pockets: allPockets,
                              ),
                              icon: const Icon(
                                Icons.swap_horiz_rounded,
                                size: 18,
                              ),
                              label: const Text('Pindah'),
                            ),
                          ],
                        ),
                        if (unallocated > 0) ...[
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.tonalIcon(
                              onPressed: () =>
                                  showIncomePercentageAllocationSheet(
                                    context,
                                    incomeAmount: unallocated,
                                    pockets: allPockets,
                                    incomeTitle: 'Saldo Bebas',
                                  ),
                              icon: const Icon(
                                Icons.pie_chart_rounded,
                                size: 18,
                              ),
                              label: Text(
                                'Bagi Saldo Bebas (${CurrencyFormatter.format(unallocated)}) per %',
                              ),
                            ),
                          ),
                        ],
                      ],
                      const SizedBox(height: 10),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Bar proporsi visual
                              if (allPockets.isNotEmpty &&
                                  totalBalance > 0) ...[
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: SizedBox(
                                    height: 10,
                                    child: Row(
                                      children: [
                                        for (final p in allPockets)
                                          if (p.balance > 0)
                                            Expanded(
                                              flex: p.balance,
                                              child: Container(
                                                color: Color(p.pocket.color),
                                              ),
                                            ),
                                        if (unallocated > 0)
                                          Expanded(
                                            flex: unallocated,
                                            child: Container(
                                              color: cs.surfaceContainerHighest,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                              ],

                              // Baris Saldo Bebas Global — ketuk untuk Lacak Penyebab
                              InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => showUnallocatedAuditSheet(context),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 2,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Container(
                                            width: 40,
                                            height: 40,
                                            decoration: BoxDecoration(
                                              color: unallocated < 0
                                                  ? AppColors.expense(context)
                                                        .withValues(alpha: 0.14)
                                                  : cs.surfaceContainerHighest
                                                        .withValues(alpha: 0.7),
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                            child: Icon(
                                              unallocated < 0
                                                  ? Icons.manage_search_rounded
                                                  : Icons
                                                        .account_balance_wallet_outlined,
                                              color: unallocated < 0
                                                  ? AppColors.expense(context)
                                                  : cs.onSurfaceVariant,
                                              size: 20,
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  'Saldo Bebas Global',
                                                  style: tt.titleSmall,
                                                ),
                                                Text(
                                                  unallocated < 0
                                                      ? 'Alokasi melebihi total saldo — ketuk untuk lacak'
                                                      : 'Belum dialokasikan ke pos mana pun',
                                                  style: tt.bodySmall?.copyWith(
                                                    color: unallocated < 0
                                                        ? AppColors.expense(
                                                            context,
                                                          )
                                                        : cs.onSurfaceVariant,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          AmountText(
                                            amount: unallocated,
                                            type: unallocated < 0
                                                ? 'expense'
                                                : null,
                                            style: tt.titleMedium?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Icon(
                                            Icons.chevron_right_rounded,
                                            size: 18,
                                            color: cs.onSurfaceVariant,
                                          ),
                                        ],
                                      ),
                                      if (unallocated != 0 &&
                                          allPockets.isNotEmpty) ...[
                                        const SizedBox(height: 8),
                                        Align(
                                          alignment: Alignment.centerRight,
                                          child: TextButton.icon(
                                            style: TextButton.styleFrom(
                                              visualDensity:
                                                  VisualDensity.compact,
                                            ),
                                            onPressed: () =>
                                                showUnallocatedAuditSheet(
                                                  context,
                                                ),
                                            icon: const Icon(
                                              Icons.manage_search_rounded,
                                              size: 16,
                                            ),
                                            label: Text(
                                              unallocated < 0
                                                  ? 'Lacak & Perbaiki Selisih'
                                                  : 'Lihat Riwayat Saldo Bebas',
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),

                              if (allPockets.isEmpty) ...[
                                const Divider(height: 22),
                                Text(
                                  'Belum ada pos budget. Tambah cepat:',
                                  style: tt.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final preset in pocketPresets.take(5))
                                      ActionChip(
                                        avatar: Icon(
                                          AppIcons.fromKey(preset.icon),
                                          size: 16,
                                          color: Color(preset.color),
                                        ),
                                        label: Text('+ ${preset.name}'),
                                        onPressed: () => showPocketFormSheet(
                                          context,
                                          unallocatedBalance: unallocated,
                                          initialPreset: preset,
                                        ),
                                      ),
                                  ],
                                ),
                              ] else ...[
                                for (final p in allPockets) ...[
                                  const Divider(height: 20),
                                  _GlobalEnvelopeRow(
                                    item: p,
                                    totalActiveBalance: totalBalance,
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => PocketGroupDetailScreen(
                                          normalizedKey:
                                              SpendingInsightsCalculator.normalizePocketGroupKey(
                                                p.pocket.name,
                                              ),
                                          initialTitle: p.pocket.name,
                                          initialIcon: p.pocket.icon,
                                          initialColor: p.pocket.color,
                                        ),
                                      ),
                                    ),
                                    onMove: () => showPocketAllocateSheet(
                                      context,
                                      unallocatedBalance: unallocated,
                                      pockets: allPockets,
                                      initialToPocketId: p.pocket.id,
                                    ),
                                    onEdit: () => showPocketFormSheet(
                                      context,
                                      unallocatedBalance: unallocated,
                                      existing: p,
                                    ),
                                    onDelete: () => _deletePocket(p),
                                  ),
                                ],
                              ],
                            ],
                          ),
                        ),
                      ),

                      // Riwayat Alokasi Budget Global
                      if (recentAllocations.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Card(
                          child: ExpansionTile(
                            shape: const Border(),
                            title: Text(
                              'Riwayat Alokasi Budget (${recentAllocations.length})',
                              style: tt.titleSmall,
                            ),
                            children: [
                              for (final pa in recentAllocations.take(15))
                                ListTile(
                                  dense: true,
                                  leading: Icon(
                                    Icons.swap_horiz_rounded,
                                    size: 18,
                                    color: cs.primary,
                                  ),
                                  title: Text(
                                    '${pa.fromPocketId == null ? "Saldo Bebas" : (pocketNameById[pa.fromPocketId] ?? "Pos")} → ${pa.toPocketId == null ? "Saldo Bebas" : (pocketNameById[pa.toPocketId] ?? "Pos")}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    '${AppDateUtils.formatShortDate(DateTime.fromMillisecondsSinceEpoch(pa.createdAt).toLocal())}${pa.note.isNotEmpty ? ' • ${pa.note}' : ''}',
                                  ),
                                  trailing: AmountText(
                                    amount: pa.amount,
                                    style: tt.labelLarge?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              // 3. Daftar Dompet / Lokasi Fisik Uang
              if (active.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Dompet & Rekening (Lokasi Uang)',
                          style: tt.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Ketuk dompet untuk lihat mutasi lengkap • Tarik garis untuk ubah urutan',
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              SliverReorderableList(
                itemCount: active.length,
                onReorderItem: (oldIndex, newIndex) async {
                  final ids = active.map((e) => e.wallet.id).toList();
                  final moved = ids.removeAt(oldIndex);
                  ids.insert(newIndex, moved);
                  await ref.read(walletActionsProvider).reorder(ids);
                },
                itemBuilder: (ctx, index) {
                  final wb = active[index];
                  return Padding(
                    key: ValueKey('wallet_${wb.wallet.id}'),
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: Card(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                WalletDetailScreen(walletId: wb.wallet.id),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              CategoryIconBadge(
                                iconKey: wb.wallet.icon,
                                colorValue: wb.wallet.color,
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            wb.wallet.name,
                                            style: tt.titleMedium,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        if (!wb.wallet.includeInTotal) ...[
                                          const SizedBox(width: 6),
                                          Icon(
                                            Icons.visibility_off_outlined,
                                            size: 16,
                                            color: cs.onSurfaceVariant,
                                          ),
                                        ],
                                      ],
                                    ),
                                    Text(
                                      walletTypeLabel(wb.wallet.type),
                                      style: tt.bodySmall?.copyWith(
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              AmountText(
                                amount: wb.balance,
                                style: tt.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              PopupMenuButton<String>(
                                onSelected: (action) {
                                  switch (action) {
                                    case 'detail':
                                      Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) => WalletDetailScreen(
                                            walletId: wb.wallet.id,
                                          ),
                                        ),
                                      );
                                    case 'edit':
                                      showWalletFormSheet(
                                        context,
                                        existing: wb.wallet,
                                      );
                                    case 'transfer':
                                      showTransferSheet(
                                        context,
                                        initialFromWalletId: wb.wallet.id,
                                      );
                                    case 'adjust':
                                      _showBalanceCorrectionDialog(wb);
                                    case 'delete':
                                      _deleteOrArchive(wb);
                                  }
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'detail',
                                    child: Text('Lihat mutasi dompet'),
                                  ),
                                  PopupMenuItem(
                                    value: 'edit',
                                    child: Text('Edit dompet'),
                                  ),
                                  PopupMenuItem(
                                    value: 'transfer',
                                    child: Text('Transfer dari sini'),
                                  ),
                                  PopupMenuItem(
                                    value: 'adjust',
                                    child: Text('Koreksi saldo'),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text('Arsipkan / Hapus'),
                                  ),
                                ],
                              ),
                              ReorderableDragStartListener(
                                index: index,
                                child: Padding(
                                  padding: const EdgeInsets.all(6),
                                  child: Icon(
                                    Icons.drag_handle_rounded,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              if (_showArchived && archived.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Text('Dompet Diarsipkan', style: tt.titleMedium),
                  ),
                ),
                SliverList.builder(
                  itemCount: archived.length,
                  itemBuilder: (_, idx) {
                    final wb = archived[idx];
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Card(
                        child: ListTile(
                          leading: CategoryIconBadge(
                            iconKey: wb.wallet.icon,
                            colorValue: wb.wallet.color,
                          ),
                          title: Text(wb.wallet.name),
                          subtitle: AmountText(amount: wb.balance),
                          trailing: TextButton(
                            onPressed: () => ref
                                .read(walletActionsProvider)
                                .setArchived(wb.wallet.id, false),
                            child: const Text('Aktifkan'),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 96)),
            ],
          );
        },
      ),
    );
  }
}

class _GlobalEnvelopeRow extends StatelessWidget {
  const _GlobalEnvelopeRow({
    required this.item,
    required this.totalActiveBalance,
    required this.onTap,
    required this.onMove,
    required this.onEdit,
    required this.onDelete,
  });

  final PocketWithBalance item;
  final int totalActiveBalance;
  final VoidCallback onTap;
  final VoidCallback onMove;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final progress = item.targetProgress;
    final sharePct = totalActiveBalance > 0 && item.balance > 0
        ? ((item.balance / totalActiveBalance) * 100).round()
        : 0;

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CategoryIconBadge(
                iconKey: item.pocket.icon,
                colorValue: item.pocket.color,
                size: 40,
                iconSize: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            item.pocket.name,
                            style: tt.titleMedium,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (sharePct > 0) ...[
                          const SizedBox(width: 6),
                          Text(
                            '$sharePct%',
                            style: tt.labelSmall?.copyWith(
                              color: Color(item.pocket.color),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (item.pocket.targetAmount != null &&
                        item.pocket.targetAmount! > 0)
                      Text(
                        'Target ${CurrencyFormatter.format(item.pocket.targetAmount!)}',
                        style: tt.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              AmountText(
                amount: item.balance,
                type: item.balance < 0 ? 'expense' : null,
                style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          if (progress != null) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 6,
                color: Color(item.pocket.color),
                backgroundColor: cs.surfaceContainerHighest,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: onMove,
                icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                label: const Text('Pindah'),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('Atur'),
              ),
              IconButton(
                tooltip: 'Hapus / Arsipkan pos',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 18,
                  color: cs.onSurfaceVariant,
                ),
                onPressed: onDelete,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
