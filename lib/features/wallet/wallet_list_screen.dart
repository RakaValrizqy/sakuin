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
import 'package:sakuin/core/widgets/neobank_components.dart';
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
  int _selectedSegment = 0; // 0 = Pos Budget, 1 = Dompet Fisik
  bool _showArchived = false;
  bool _reordering = false;
  bool _showHistory = false;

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
              style: Theme.of(ctx).textTheme.bodyMedium
                  ?.copyWith(color: AppColors.textMuted(ctx)),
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

    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);
    final accent = AppColors.accent(context);
    final border = AppColors.border(context);

    final pocketNameById = {
      for (final p in allPockets) p.pocket.id: p.pocket.name,
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dompet & Pos'),
        actions: [
          _AppBarPillButton(
            icon: Icons.swap_horiz_rounded,
            label: 'Transfer',
            onTap: () => showTransferSheet(context),
          ),
          const SizedBox(width: 8),
          PopupMenuButton<String>(
            tooltip: 'Tambah baru',
            onSelected: (value) {
              switch (value) {
                case 'new_pocket':
                  showPocketFormSheet(context, unallocatedBalance: unallocated);
                case 'new_wallet':
                  showWalletFormSheet(context);
                case 'toggle_archived':
                  setState(() {
                    _showArchived = !_showArchived;
                    if (_showArchived) _selectedSegment = 1;
                  });
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'new_pocket',
                child: Row(
                  children: [
                    Icon(Icons.savings_outlined, size: 18),
                    SizedBox(width: 10),
                    Text('Pos Budget Baru'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'new_wallet',
                child: Row(
                  children: [
                    Icon(Icons.account_balance_wallet_outlined, size: 18),
                    SizedBox(width: 10),
                    Text('Dompet Baru'),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              PopupMenuItem(
                value: 'toggle_archived',
                child: Row(
                  children: [
                    Icon(
                      _showArchived
                          ? Icons.visibility_off_outlined
                          : Icons.archive_outlined,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      _showArchived ? 'Sembunyikan Arsip' : 'Tampilkan Arsip',
                    ),
                  ],
                ),
              ),
            ],
            child: Container(
              margin: const EdgeInsets.only(right: 16),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: AppColors.accentSoft(context),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: accent.withValues(
                    alpha: AppColors.isDark(context) ? 0.28 : 0.20,
                  ),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.add_rounded, size: 16, color: accent),
                  const SizedBox(width: 4),
                  Text(
                    'Baru',
                    style: tt.labelMedium?.copyWith(
                      color: accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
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
              title: 'Belum ada dompet',
              subtitle: 'Buat dompet pertamamu (Tunai, Bank, atau E-Wallet) untuk mulai mencatat keuangan.',
              actionLabel: 'Tambah Dompet',
              onAction: () => showWalletFormSheet(context),
            );
          }

          return CustomScrollView(
            slivers: [
              // 1. Kartu Ringkasan Saldo Aktif
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: NeobankCard(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                totalTrustBalance != 0
                                    ? 'Saldo Pribadi Bersih'
                                    : 'Total Saldo Aktif',
                                style: tt.bodySmall?.copyWith(color: muted),
                              ),
                            ),
                            NeobankStatusPill(
                              label:
                                  '${active.length} dompet · ${allPockets.length} pos',
                              color: muted,
                              backgroundColor: AppColors.surfaceSubtle(context),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        AmountText(
                          amount: totalBalance,
                          style: tt.headlineMedium,
                        ),
                        if (totalTrustBalance != 0) ...[
                          const SizedBox(height: 10),
                          InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const TrustListScreen(),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      'Fisik ${CurrencyFormatter.formatCompact(totalPhysicalBalance)} · Titipan ${CurrencyFormatter.formatCompact(totalTrustBalance)}',
                                      style: tt.labelMedium?.copyWith(
                                        color: accent,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    size: 16,
                                    color: accent,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                        if (allPockets.isNotEmpty && totalBalance > 0) ...[
                          const SizedBox(height: 16),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: SizedBox(
                              height: 6,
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
                                        color: AppColors.surfaceSubtle(context),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),

              // 2. Banner Interaktif Saldo Bebas (Belum Dialokasi)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: _UnallocatedBannerCard(
                    unallocated: unallocated,
                    pockets: allPockets,
                    onTapAudit: () => showUnallocatedAuditSheet(context),
                    onTapSplitPercent: () =>
                        showIncomePercentageAllocationSheet(
                          context,
                          incomeAmount: unallocated,
                          pockets: allPockets,
                          incomeTitle: 'Saldo Bebas',
                        ),
                  ),
                ),
              ),

              // 3. Segmented Switch: Pos Budget vs Dompet Fisik
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: _NeobankSegmentToggle(
                    selectedIndex: _selectedSegment,
                    leftLabel: 'Pos Budget',
                    leftCount: allPockets.length,
                    rightLabel: 'Dompet Fisik',
                    rightCount: active.length,
                    onChanged: (idx) => setState(() {
                      _selectedSegment = idx;
                      if (idx == 0) _reordering = false;
                    }),
                  ),
                ),
              ),

              // 4. Konten Segmen Aktif
              if (_selectedSegment == 0) ...[
                // Quick action bar Pos Budget
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: _PocketActionBar(
                      hasPockets: allPockets.isNotEmpty,
                      onBulkAllocate: () => showBulkAllocateSheet(
                        context,
                        totalWalletBalance: totalBalance,
                        pockets: allPockets,
                      ),
                      onMovePocket: () => showPocketAllocateSheet(
                        context,
                        unallocatedBalance: unallocated,
                        pockets: allPockets,
                      ),
                      onNewPocket: () => showPocketFormSheet(
                        context,
                        unallocatedBalance: unallocated,
                      ),
                    ),
                  ),
                ),

                if (allPockets.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: NeobankCard(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Belum ada pos budget', style: tt.titleMedium),
                            const SizedBox(height: 4),
                            Text(
                              'Pisahkan saldo ke amplop budget lintas dompet. Pilih pintasan di bawah untuk membuat cepat:',
                              style: tt.bodySmall?.copyWith(color: muted),
                            ),
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final preset in pocketPresets.take(6))
                                  ActionChip(
                                    avatar: Icon(
                                      AppIcons.fromKey(preset.icon),
                                      size: 16,
                                      color: Color(preset.color),
                                    ),
                                    label: Text(preset.name),
                                    onPressed: () => showPocketFormSheet(
                                      context,
                                      unallocatedBalance: unallocated,
                                      initialPreset: preset,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  // 2-Column Grid Pos Budget (responsive paired rows, zero overflow)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverList.builder(
                      itemCount: (allPockets.length / 2).ceil(),
                      itemBuilder: (ctx, rowIdx) {
                        final firstIdx = rowIdx * 2;
                        final secondIdx = firstIdx + 1;
                        final first = allPockets[firstIdx];
                        final second = secondIdx < allPockets.length
                            ? allPockets[secondIdx]
                            : null;

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: _PocketGridCard(
                                    item: first,
                                    totalActiveBalance: totalBalance,
                                    onTap: () => _openPocketDetail(first),
                                    onMove: () => showPocketAllocateSheet(
                                      context,
                                      unallocatedBalance: unallocated,
                                      pockets: allPockets,
                                      initialToPocketId: first.pocket.id,
                                    ),
                                    onEdit: () => showPocketFormSheet(
                                      context,
                                      unallocatedBalance: unallocated,
                                      existing: first,
                                    ),
                                    onDelete: () => _deletePocket(first),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: second != null
                                      ? _PocketGridCard(
                                          item: second,
                                          totalActiveBalance: totalBalance,
                                          onTap: () =>
                                              _openPocketDetail(second),
                                          onMove: () => showPocketAllocateSheet(
                                            context,
                                            unallocatedBalance: unallocated,
                                            pockets: allPockets,
                                            initialToPocketId: second.pocket.id,
                                          ),
                                          onEdit: () => showPocketFormSheet(
                                            context,
                                            unallocatedBalance: unallocated,
                                            existing: second,
                                          ),
                                          onDelete: () => _deletePocket(second),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),

                // Riwayat Alokasi Budget (Collapsible NeobankCard)
                if (recentAllocations.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                      child: NeobankCard(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            InkWell(
                              onTap: () =>
                                  setState(() => _showHistory = !_showHistory),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 14,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.history_rounded,
                                      size: 18,
                                      color: muted,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        'Riwayat Alokasi Budget',
                                        style: tt.titleSmall,
                                      ),
                                    ),
                                    NeobankStatusPill(
                                      label: '${recentAllocations.length}',
                                      color: muted,
                                      backgroundColor: AppColors.surfaceSubtle(
                                        context,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Icon(
                                      _showHistory
                                          ? Icons.keyboard_arrow_up_rounded
                                          : Icons.keyboard_arrow_down_rounded,
                                      size: 20,
                                      color: muted,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (_showHistory) ...[
                              Divider(height: 1, thickness: 1, color: border),
                              for (
                                var i = 0;
                                i < recentAllocations.take(15).length;
                                i++
                              ) ...[
                                if (i > 0)
                                  Divider(
                                    height: 1,
                                    thickness: 1,
                                    indent: 16,
                                    endIndent: 16,
                                    color: border,
                                  ),
                                Builder(
                                  builder: (_) {
                                    final pa = recentAllocations[i];
                                    final fromName = pa.fromPocketId == null
                                        ? 'Saldo Bebas'
                                        : (pocketNameById[pa.fromPocketId] ??
                                              'Pos');
                                    final toName = pa.toPocketId == null
                                        ? 'Saldo Bebas'
                                        : (pocketNameById[pa.toPocketId] ??
                                              'Pos');
                                    final dateStr =
                                        AppDateUtils.formatShortDate(
                                          DateTime.fromMillisecondsSinceEpoch(
                                            pa.createdAt,
                                          ).toLocal(),
                                        );
                                    return Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 12,
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  '$fromName → $toName',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: tt.bodyMedium
                                                      ?.copyWith(
                                                        fontWeight:
                                                            FontWeight.w500,
                                                      ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  pa.note.isNotEmpty
                                                      ? '$dateStr · ${pa.note}'
                                                      : dateStr,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: tt.bodySmall?.copyWith(
                                                    color: muted,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          AmountText(
                                            amount: pa.amount,
                                            style: tt.titleSmall,
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
              ] else ...[
                // Segment 1: Dompet Fisik
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: NeobankSectionHeader(
                      title: 'Dompet & Rekening',
                      subtitle: _reordering
                          ? 'Tarik garis di sebelah kanan untuk ubah urutan'
                          : '${active.length} lokasi uang aktif',
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (active.length >= 2)
                            TextButton(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              ),
                              onPressed: () =>
                                  setState(() => _reordering = !_reordering),
                              child: Text(_reordering ? 'Selesai' : 'Urutkan'),
                            ),
                          if (!_reordering)
                            TextButton(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              ),
                              onPressed: () => showWalletFormSheet(context),
                              child: const Text('+ Dompet'),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),

                if (active.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: NeobankCard(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Belum ada dompet aktif',
                              style: tt.titleMedium,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Aktifkan dompet dari arsip atau buat dompet baru.',
                              style: tt.bodySmall?.copyWith(color: muted),
                            ),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: () => showWalletFormSheet(context),
                              child: const Text('Tambah Dompet'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else if (!_reordering)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: NeobankGroupedCard(
                        dividerIndent: 70,
                        children: [
                          for (final wb in active)
                            _WalletListRow(
                              wb: wb,
                              onTap: () => _openWalletDetail(wb.wallet.id),
                              onMenuSelected: (action) =>
                                  _handleWalletAction(action, wb),
                            ),
                        ],
                      ),
                    ),
                  )
                else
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
                        key: ValueKey('wallet_reorder_${wb.wallet.id}'),
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: NeobankCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              CategoryIconBadge(
                                iconKey: wb.wallet.icon,
                                colorValue: wb.wallet.color,
                                size: 40,
                                iconSize: 20,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      wb.wallet.name,
                                      style: tt.titleSmall,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(
                                      walletTypeLabel(wb.wallet.type),
                                      style: tt.bodySmall?.copyWith(
                                        color: muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              AmountText(
                                amount: wb.balance,
                                style: tt.titleSmall,
                              ),
                              const SizedBox(width: 8),
                              ReorderableDragStartListener(
                                index: index,
                                child: Padding(
                                  padding: const EdgeInsets.all(6),
                                  child: Icon(
                                    Icons.drag_handle_rounded,
                                    color: muted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),

                // Dompet Diarsipkan
                if (archived.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: NeobankSectionHeader(
                        title: 'Dompet Diarsipkan (${archived.length})',
                        trailingLabel: _showArchived
                            ? 'Sembunyikan'
                            : 'Tampilkan',
                        onTrailingTap: () =>
                            setState(() => _showArchived = !_showArchived),
                      ),
                    ),
                  ),
                  if (_showArchived)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: NeobankGroupedCard(
                          dividerIndent: 70,
                          children: [
                            for (final wb in archived)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                                child: Row(
                                  children: [
                                    CategoryIconBadge(
                                      iconKey: wb.wallet.icon,
                                      colorValue: wb.wallet.color,
                                      size: 40,
                                      iconSize: 20,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            wb.wallet.name,
                                            style: tt.titleSmall,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          const SizedBox(height: 2),
                                          AmountText(
                                            amount: wb.balance,
                                            style: tt.bodySmall?.copyWith(
                                              color: muted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: () => ref
                                          .read(walletActionsProvider)
                                          .setArchived(wb.wallet.id, false),
                                      child: const Text('Aktifkan'),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ],

              const SliverToBoxAdapter(child: SizedBox(height: 32)),
            ],
          );
        },
      ),
    );
  }

  void _openPocketDetail(PocketWithBalance p) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PocketGroupDetailScreen(
          normalizedKey: SpendingInsightsCalculator.normalizePocketGroupKey(
            p.pocket.name,
          ),
          initialTitle: p.pocket.name,
          initialIcon: p.pocket.icon,
          initialColor: p.pocket.color,
        ),
      ),
    );
  }

  void _openWalletDetail(int walletId) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => WalletDetailScreen(walletId: walletId)),
    );
  }

  void _handleWalletAction(String action, WalletWithBalance wb) {
    switch (action) {
      case 'detail':
        _openWalletDetail(wb.wallet.id);
      case 'edit':
        showWalletFormSheet(context, existing: wb.wallet);
      case 'transfer':
        showTransferSheet(context, initialFromWalletId: wb.wallet.id);
      case 'adjust':
        _showBalanceCorrectionDialog(wb);
      case 'delete':
        _deleteOrArchive(wb);
    }
  }
}

class _AppBarPillButton extends StatelessWidget {
  const _AppBarPillButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Material(
      color: AppColors.surfaceSubtle(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(color: AppColors.border(context)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: AppColors.textPrimary(context)),
              const SizedBox(width: 5),
              Text(
                label,
                style: tt.labelMedium?.copyWith(
                  color: AppColors.textPrimary(context),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UnallocatedBannerCard extends StatelessWidget {
  const _UnallocatedBannerCard({
    required this.unallocated,
    required this.pockets,
    required this.onTapAudit,
    required this.onTapSplitPercent,
  });

  final int unallocated;
  final List<PocketWithBalance> pockets;
  final VoidCallback onTapAudit;
  final VoidCallback onTapSplitPercent;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);
    final accent = AppColors.accent(context);
    final isNegative = unallocated < 0;
    final expenseColor = AppColors.expense(context);

    final bgColor = isNegative
        ? AppColors.expenseContainer(context)
        : AppColors.surface(context);
    final borderColor = isNegative
        ? expenseColor.withValues(
            alpha: AppColors.isDark(context) ? 0.34 : 0.24,
          )
        : AppColors.border(context);

    return NeobankCard(
      color: bgColor,
      borderColor: borderColor,
      padding: const EdgeInsets.all(16),
      onTap: onTapAudit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: isNegative
                      ? expenseColor.withValues(alpha: 0.16)
                      : AppColors.surfaceSubtle(context),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  isNegative
                      ? Icons.manage_search_rounded
                      : Icons.inbox_outlined,
                  size: 20,
                  color: isNegative ? expenseColor : muted,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Saldo Bebas', style: tt.titleSmall),
                    const SizedBox(height: 2),
                    Text(
                      isNegative
                          ? 'Alokasi melebihi saldo · Ketuk untuk lacak'
                          : (unallocated == 0
                                ? 'Seluruh saldo sudah teralokasi'
                                : 'Belum dialokasikan ke pos budget'),
                      style: tt.bodySmall?.copyWith(
                        color: isNegative ? expenseColor : muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              AmountText(
                amount: unallocated,
                type: isNegative ? 'expense' : null,
                style: tt.titleMedium,
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, size: 18, color: muted),
            ],
          ),
          if (unallocated > 0 && pockets.isNotEmpty) ...[
            const SizedBox(height: 12),
            Divider(height: 1, thickness: 1, color: AppColors.border(context)),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: onTapSplitPercent,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.pie_chart_outline_rounded,
                            size: 16,
                            color: accent,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Bagi per % ke Pos',
                              style: tt.labelMedium?.copyWith(
                                color: accent,
                                fontWeight: FontWeight.w600,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: onTapAudit,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 4,
                    ),
                    child: Text(
                      'Audit riwayat',
                      style: tt.labelMedium?.copyWith(color: muted),
                    ),
                  ),
                ),
              ],
            ),
          ] else if (isNegative && pockets.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  'Lacak & Perbaiki Selisih',
                  style: tt.labelMedium?.copyWith(
                    color: expenseColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.arrow_forward_rounded,
                  size: 15,
                  color: expenseColor,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _NeobankSegmentToggle extends StatelessWidget {
  const _NeobankSegmentToggle({
    required this.selectedIndex,
    required this.leftLabel,
    required this.leftCount,
    required this.rightLabel,
    required this.rightCount,
    required this.onChanged,
  });

  final int selectedIndex;
  final String leftLabel;
  final int leftCount;
  final String rightLabel;
  final int rightCount;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _SegmentPill(
              label: leftLabel,
              count: leftCount,
              selected: selectedIndex == 0,
              onTap: () => onChanged(0),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _SegmentPill(
              label: rightLabel,
              count: rightCount,
              selected: selectedIndex == 1,
              onTap: () => onChanged(1),
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentPill extends StatelessWidget {
  const _SegmentPill({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final textColor = selected
        ? AppColors.textPrimary(context)
        : AppColors.textMuted(context);
    final accent = AppColors.accent(context);

    return Material(
      color: selected ? AppColors.surface(context) : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: selected
            ? BorderSide(color: AppColors.border(context))
            : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.labelLarge?.copyWith(
                    color: textColor,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.accentSoft(context)
                      : AppColors.surface(context).withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$count',
                  style: tt.labelSmall?.copyWith(
                    color: selected ? accent : AppColors.textMuted(context),
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PocketActionBar extends StatelessWidget {
  const _PocketActionBar({
    required this.hasPockets,
    required this.onBulkAllocate,
    required this.onMovePocket,
    required this.onNewPocket,
  });

  final bool hasPockets;
  final VoidCallback onBulkAllocate;
  final VoidCallback onMovePocket;
  final VoidCallback onNewPocket;

  @override
  Widget build(BuildContext context) {
    if (!hasPockets) {
      return SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: onNewPocket,
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Pos Baru'),
        ),
      );
    }

    return Row(
      children: [
        Expanded(
          child: _CompactActionTile(
            icon: Icons.tune_rounded,
            label: 'Atur Alokasi',
            accent: true,
            onTap: onBulkAllocate,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _CompactActionTile(
            icon: Icons.swap_horiz_rounded,
            label: 'Pindah Pos',
            onTap: onMovePocket,
          ),
        ),
        const SizedBox(width: 8),
        _CompactActionTile(
          icon: Icons.add_rounded,
          label: 'Pos Baru',
          onTap: onNewPocket,
        ),
      ],
    );
  }
}

class _CompactActionTile extends StatelessWidget {
  const _CompactActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.accent = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final accentColor = AppColors.accent(context);
    final bg = accent
        ? AppColors.accentSoft(context)
        : AppColors.surface(context);
    final fg = accent ? accentColor : AppColors.textPrimary(context);
    final border = accent
        ? accentColor.withValues(alpha: AppColors.isDark(context) ? 0.28 : 0.20)
        : AppColors.border(context);

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: fg),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.labelMedium?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PocketGridCard extends StatelessWidget {
  const _PocketGridCard({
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
    final muted = AppColors.textMuted(context);
    final pocketColor = Color(item.pocket.color);
    final isDark = AppColors.isDark(context);
    final displayColor = isDark && pocketColor.computeLuminance() < 0.16
        ? Color.lerp(pocketColor, Colors.white, 0.28) ?? pocketColor
        : pocketColor;

    final targetProgress = item.targetProgress;
    final shareRatio = totalActiveBalance > 0 && item.balance > 0
        ? (item.balance / totalActiveBalance).clamp(0.0, 1.0)
        : 0.0;
    final sharePct = (shareRatio * 100).round();
    final isNegative = item.balance < 0;

    return NeobankCard(
      radius: 20,
      padding: const EdgeInsets.all(16),
      borderColor: isNegative
          ? AppColors.expense(context).withValues(alpha: 0.35)
          : null,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CategoryIconBadge(
                iconKey: item.pocket.icon,
                colorValue: item.pocket.color,
                size: 36,
                iconSize: 18,
              ),
              const Spacer(),
              SizedBox(
                width: 28,
                height: 28,
                child: PopupMenuButton<String>(
                  padding: EdgeInsets.zero,
                  icon: Icon(Icons.more_horiz_rounded, size: 18, color: muted),
                  onSelected: (value) {
                    switch (value) {
                      case 'move':
                        onMove();
                      case 'edit':
                        onEdit();
                      case 'delete':
                        onDelete();
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'move', child: Text('Pindah saldo')),
                    PopupMenuItem(value: 'edit', child: Text('Atur pos')),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text('Hapus / Arsipkan'),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            item.pocket.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tt.titleSmall,
          ),
          const SizedBox(height: 4),
          AmountText(
            amount: item.balance,
            type: isNegative ? 'expense' : null,
            style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const Spacer(),
          const SizedBox(height: 12),
          if (targetProgress != null) ...[
            NeobankProgressBar(
              value: targetProgress,
              color: displayColor,
              height: 5,
            ),
            const SizedBox(height: 6),
            Text(
              '${(targetProgress * 100).round()}% · Target ${CurrencyFormatter.formatCompact(item.pocket.targetAmount!)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tt.labelSmall?.copyWith(
                color: muted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ] else if (sharePct > 0) ...[
            NeobankProgressBar(
              value: shareRatio,
              color: displayColor,
              height: 5,
            ),
            const SizedBox(height: 6),
            Text(
              '$sharePct% dari saldo',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tt.labelSmall?.copyWith(
                color: muted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ] else ...[
            NeobankProgressBar(
              value: 0,
              color: isNegative ? AppColors.expense(context) : displayColor,
              height: 5,
            ),
            const SizedBox(height: 6),
            Text(
              isNegative ? 'Saldo pos minus' : 'Belum ada saldo',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tt.labelSmall?.copyWith(
                color: isNegative ? AppColors.expense(context) : muted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _WalletListRow extends StatelessWidget {
  const _WalletListRow({
    required this.wb,
    required this.onTap,
    required this.onMenuSelected,
  });

  final WalletWithBalance wb;
  final VoidCallback onTap;
  final ValueChanged<String> onMenuSelected;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
        child: Row(
          children: [
            CategoryIconBadge(
              iconKey: wb.wallet.icon,
              colorValue: wb.wallet.color,
              size: 42,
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
                          wb.wallet.name,
                          style: tt.titleSmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (!wb.wallet.includeInTotal) ...[
                        const SizedBox(width: 6),
                        Icon(
                          Icons.visibility_off_outlined,
                          size: 14,
                          color: muted,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    walletTypeLabel(wb.wallet.type),
                    style: tt.bodySmall?.copyWith(color: muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            AmountText(
              amount: wb.balance,
              style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
            PopupMenuButton<String>(
              icon: Icon(Icons.more_vert_rounded, size: 18, color: muted),
              onSelected: onMenuSelected,
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'detail',
                  child: Text('Lihat mutasi dompet'),
                ),
                PopupMenuItem(value: 'edit', child: Text('Edit dompet')),
                PopupMenuItem(
                  value: 'transfer',
                  child: Text('Transfer dari sini'),
                ),
                PopupMenuItem(value: 'adjust', child: Text('Koreksi saldo')),
                PopupMenuItem(value: 'delete', child: Text('Arsipkan / Hapus')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
