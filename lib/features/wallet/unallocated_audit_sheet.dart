import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/haptics.dart';
import 'package:sakuin/core/widgets/amount_text.dart';
import 'package:sakuin/core/widgets/category_icon.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/features/transaction/transaction_form_sheet.dart';
import 'package:sakuin/features/transaction/transaction_providers.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

/// Buka sheet pelacakan mutasi Saldo Bebas (Audit Selisih Saku) agar pengguna
/// bisa langsung tahu transaksi/alokasi mana yang membuat Saldo Bebas minus atau tidak nol,
/// lalu memperbaikinya dalam 1 ketukan.
Future<bool?> showUnallocatedAuditSheet(
  BuildContext context, {
  int? walletId,
  String walletName = 'Semua Saku (Global)',
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.92,
      child: UnallocatedAuditSheet(walletId: walletId, walletName: walletName),
    ),
  );
}

class UnallocatedAuditSheet extends ConsumerStatefulWidget {
  const UnallocatedAuditSheet({
    super.key,
    this.walletId,
    this.walletName = 'Semua Saku (Global)',
  });

  final int? walletId;
  final String walletName;

  @override
  ConsumerState<UnallocatedAuditSheet> createState() =>
      _UnallocatedAuditSheetState();
}

class _UnallocatedAuditSheetState extends ConsumerState<UnallocatedAuditSheet> {
  String _filter = 'all'; // 'all' | 'unassigned_tx' | 'allocation'
  List<UnallocatedAuditEvent> _events = const [];
  bool _loading = true;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await ref
        .read(appDatabaseProvider)
        .getGlobalUnallocatedAuditEvents();
    if (!mounted) return;
    setState(() {
      _events = list;
      _loading = false;
    });
  }

  Future<void> _moveTxToPocket(
    UnallocatedAuditEvent event,
    List<PocketWithBalance> pockets,
  ) async {
    final detail = event.transactionDetail;
    if (detail == null || pockets.isEmpty) return;

    final picked = await showModalBottomSheet<PocketWithBalance>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NeobankSheetHeader(
                title: 'Pindahkan ke Pos Budget',
                subtitle:
                    '${event.title} (${CurrencyFormatter.format(event.delta.abs())}) akan dipindahkan dari Saldo Bebas',
                showDivider: true,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: NeobankGroupedCard(
                  dividerIndent: 68,
                  children: [
                    for (final p in pockets)
                      InkWell(
                        onTap: () => Navigator.pop(ctx, p),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              CategoryIconBadge(
                                iconKey: p.pocket.icon,
                                colorValue: p.pocket.color,
                                size: 38,
                                iconSize: 18,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      p.pocket.name,
                                      style: Theme.of(ctx).textTheme.titleSmall,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Saldo saat ini ${CurrencyFormatter.format(p.balance)}',
                                      style: Theme.of(ctx).textTheme.bodySmall
                                          ?.copyWith(
                                            color: AppColors.textMuted(ctx),
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 18,
                                color: AppColors.textMuted(ctx),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;

    await ref
        .read(appDatabaseProvider)
        .assignTransactionPocket(
          transactionId: detail.transaction.id,
          pocketId: picked.pocket.id,
          isIncomingTransferTarget: event.isIncomingTransferToUnallocated,
        );
    ref.read(transactionRevisionProvider.notifier).state++;
    AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);
    _changed = true;
    await _load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '"${event.title}" dipindahkan ke pos ${picked.pocket.name}',
          ),
        ),
      );
    }
  }

  Future<void> _closeDeficitFromPocket(
    int deficitAmount,
    List<PocketWithBalance> pockets,
  ) async {
    if (deficitAmount <= 0 || pockets.isEmpty) return;
    final picked = await showModalBottomSheet<PocketWithBalance>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NeobankSheetHeader(
                title:
                    'Tutup Selisih ${CurrencyFormatter.format(deficitAmount)}',
                subtitle: 'Pilih pos yang dikurangi agar Saldo Bebas kembali Rp 0 (saldo total dompet tetap sama)',
                showDivider: true,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: NeobankGroupedCard(
                  dividerIndent: 68,
                  children: [
                    for (final p in pockets)
                      InkWell(
                        onTap: () => Navigator.pop(ctx, p),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              CategoryIconBadge(
                                iconKey: p.pocket.icon,
                                colorValue: p.pocket.color,
                                size: 38,
                                iconSize: 18,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      p.pocket.name,
                                      style: Theme.of(ctx).textTheme.titleSmall,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${CurrencyFormatter.format(p.balance)} → ${CurrencyFormatter.format(p.balance - deficitAmount)}',
                                      style: Theme.of(ctx).textTheme.bodySmall
                                          ?.copyWith(
                                            color: AppColors.textMuted(ctx),
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 18,
                                color: AppColors.textMuted(ctx),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;

    await ref
        .read(walletActionsProvider)
        .allocateOrMovePocket(
          fromPocketId: picked.pocket.id,
          toPocketId: null,
          amount: deficitAmount,
          note: 'Penyesuaian selisih Saldo Bebas',
        );
    AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);
    _changed = true;
    await _load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Selisih ${CurrencyFormatter.format(deficitAmount)} ditutup dari ${picked.pocket.name}',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final walletBalance = ref.watch(totalBalanceProvider);
    final pockets = ref.watch(allActivePocketsProvider).valueOrNull ?? const [];
    final totalAllocated = pockets.fold<int>(0, (s, p) => s + p.balance);
    final unallocated = walletBalance - totalAllocated;

    final filtered = _events.where((e) {
      if (_filter == 'unassigned_tx') {
        return e.transactionDetail != null;
      }
      if (_filter == 'allocation') {
        return e.kind == 'allocation' || e.kind == 'initial';
      }
      return true;
    }).toList();

    // Cari kandidat paling dicurigai jika Saldo Bebas minus (mis. nominal transaksi persis sama dengan selisih)
    final exactSuspects = unallocated < 0
        ? _events
              .where(
                (e) =>
                    e.transactionDetail != null &&
                    e.delta < 0 &&
                    e.delta == unallocated,
              )
              .toList()
        : const <UnallocatedAuditEvent>[];

    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);
    final border = AppColors.border(context);
    final isNegative = unallocated < 0;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          NeobankSheetHeader(
            title: 'Lacak Saldo Bebas',
            subtitle: 'Audit selisih alokasi ${widget.walletName}',
            onClose: () => Navigator.of(context).pop(_changed),
            padding: const EdgeInsets.fromLTRB(20, 14, 16, 12),
            showDivider: true,
          ),

          // Kartu Diagnosis Singkat
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: NeobankCard(
              color: isNegative
                  ? AppColors.expenseContainer(context)
                  : AppColors.surfaceSubtle(context),
              borderColor: isNegative
                  ? AppColors.expense(context).withValues(alpha: 0.34)
                  : border,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Saldo Aktif ${CurrencyFormatter.format(walletBalance)}',
                        style: tt.labelMedium?.copyWith(
                          color: muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Text(
                        'Total Pos ${CurrencyFormatter.format(totalAllocated)}',
                        style: tt.labelMedium?.copyWith(
                          color: muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Saldo Bebas Sekarang', style: tt.titleSmall),
                      AmountText(
                        amount: unallocated,
                        type: isNegative
                            ? 'expense'
                            : (unallocated > 0 ? 'income' : null),
                        style: tt.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    isNegative
                        ? (exactSuspects.isNotEmpty
                              ? 'Ditemukan ${exactSuspects.length} transaksi tanpa Pos Budget yang nominalnya persis ${CurrencyFormatter.format(unallocated.abs())}. Ketuk "Pindah ke Pos" untuk memperbaikinya.'
                              : 'Biasanya terjadi karena ada pengeluaran atau transfer keluar dari ${widget.walletName} tanpa Pos Budget, atau alokasi pos melebihi saldo.')
                        : (unallocated == 0
                              ? 'Seluruh saldo ${widget.walletName} sudah pas 100% terbagi ke pos budget.'
                              : 'Ada ${CurrencyFormatter.format(unallocated)} dana di Saldo Bebas yang belum dialokasikan ke pos.'),
                    style: tt.bodySmall?.copyWith(color: muted),
                  ),
                ],
              ),
            ),
          ),

          // Filter Chips
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ChoiceChip(
                    label: Text('Semua (${_events.length})'),
                    selected: _filter == 'all',
                    onSelected: (_) => setState(() => _filter = 'all'),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: Text(
                      'Tanpa Pos (${_events.where((e) => e.transactionDetail != null).length})',
                    ),
                    selected: _filter == 'unassigned_tx',
                    onSelected: (_) =>
                        setState(() => _filter = 'unassigned_tx'),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('Alokasi & Modal'),
                    selected: _filter == 'allocation',
                    onSelected: (_) => setState(() => _filter = 'allocation'),
                  ),
                ],
              ),
            ),
          ),

          // Daftar Riwayat Mutasi Saldo Bebas
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : filtered.isEmpty
                ? Center(
                    child: Text(
                      'Tidak ada mutasi Saldo Bebas untuk filter ini',
                      style: tt.bodyMedium?.copyWith(color: muted),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, idx) {
                      final e = filtered[idx];
                      final isExactSuspect =
                          isNegative &&
                          e.transactionDetail != null &&
                          e.delta == unallocated;
                      final isNegativeUnassigned =
                          isNegative &&
                          e.transactionDetail != null &&
                          e.delta < 0;
                      final dt = e.timestamp > 0
                          ? DateTime.fromMillisecondsSinceEpoch(e.timestamp)
                                .toLocal()
                          : null;
                      final deltaColor = e.delta < 0
                          ? AppColors.expense(context)
                          : AppColors.income(context);

                      return NeobankCard(
                        color: isExactSuspect
                            ? AppColors.expenseContainer(context)
                            : null,
                        borderColor: isExactSuspect
                            ? AppColors.expense(context).withValues(alpha: 0.34)
                            : null,
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: deltaColor.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Icon(
                                    e.transactionDetail != null
                                        ? Icons.receipt_long_outlined
                                        : (e.kind == 'allocation'
                                              ? Icons.swap_horiz_rounded
                                              : (e.kind == 'initial'
                                                    ? Icons.flag_outlined
                                                    : (e.kind == 'trust'
                                                          ? Icons
                                                                .card_travel_rounded
                                                          : Icons
                                                                .handshake_outlined))),
                                    size: 18,
                                    color: deltaColor,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              e.title,
                                              style: tt.titleSmall,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          if (isExactSuspect) ...[
                                            const SizedBox(width: 6),
                                            NeobankStatusPill(
                                              label: 'Cocok selisih',
                                              color: AppColors.expense(context),
                                            ),
                                          ],
                                        ],
                                      ),
                                      if (e.subtitle.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          e.subtitle,
                                          style: tt.bodySmall?.copyWith(
                                            color: muted,
                                          ),
                                        ),
                                      ],
                                      const SizedBox(height: 4),
                                      Text(
                                        '${dt != null ? '${AppDateUtils.formatShortDate(dt)} ${AppDateUtils.formatTime(dt)} · ' : ''}Saldo Bebas jadi ${CurrencyFormatter.format(e.runningBalanceAfter)}',
                                        style: tt.labelSmall?.copyWith(
                                          color: e.runningBalanceAfter < 0
                                              ? AppColors.expense(context)
                                              : muted,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '${e.delta >= 0 ? '+' : '-'}${CurrencyFormatter.format(e.delta.abs())}',
                                  style: tt.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: deltaColor,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            if (e.transactionDetail != null) ...[
                              const SizedBox(height: 10),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  TextButton.icon(
                                    onPressed: () async {
                                      final ok = await showTransactionFormSheet(
                                        context,
                                        existing: e.transactionDetail,
                                      );
                                      if (ok == true) {
                                        _changed = true;
                                        await _load();
                                      }
                                    },
                                    icon: const Icon(
                                      Icons.edit_outlined,
                                      size: 16,
                                    ),
                                    label: const Text('Edit'),
                                  ),
                                  if (pockets.isNotEmpty) ...[
                                    const SizedBox(width: 8),
                                    FilledButton.tonalIcon(
                                      onPressed: () =>
                                          _moveTxToPocket(e, pockets),
                                      icon: const Icon(
                                        Icons.drive_file_move_outlined,
                                        size: 16,
                                      ),
                                      label: Text(
                                        isNegativeUnassigned
                                            ? 'Pindah ke Pos'
                                            : 'Pilih Pos',
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
          ),

          if (isNegative && pockets.isNotEmpty)
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                decoration: BoxDecoration(
                  color: AppColors.surface(context),
                  border: Border(top: BorderSide(color: border)),
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () =>
                        _closeDeficitFromPocket(unallocated.abs(), pockets),
                    icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                    label: Text(
                      'Tutup Selisih ${CurrencyFormatter.format(unallocated.abs())} dari Pos',
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
