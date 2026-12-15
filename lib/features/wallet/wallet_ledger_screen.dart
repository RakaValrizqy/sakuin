import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/widgets/amount_text.dart';
import 'package:sakuin/features/debt/debt_detail_screen.dart';
import 'package:sakuin/features/transaction/transaction_form_sheet.dart';
import 'package:sakuin/features/transaction/transaction_providers.dart';
import 'package:sakuin/features/trust/trust_detail_screen.dart';
import 'package:sakuin/features/wallet/unallocated_audit_sheet.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

/// Layar Mutasi Lengkap / Buku Besar per Dompet dengan saldo berjalan (running balance)
/// untuk memudahkan pengecekan transaksi mana yang membuat saldo tidak cocok (unbalance).
class WalletLedgerScreen extends ConsumerStatefulWidget {
  const WalletLedgerScreen({
    super.key,
    required this.walletId,
    required this.walletName,
  });

  final int walletId;
  final String walletName;

  @override
  ConsumerState<WalletLedgerScreen> createState() => _WalletLedgerScreenState();
}

class _WalletLedgerScreenState extends ConsumerState<WalletLedgerScreen> {
  final _searchCtrl = TextEditingController();
  bool _searching = false;
  String _filter = 'all'; // 'all' | 'expense' | 'income' | 'transfer' | 'debt' | 'unallocated'
  List<WalletLedgerEntry> _entries = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await ref
        .read(appDatabaseProvider)
        .getWalletFullLedger(widget.walletId);
    if (!mounted) return;
    setState(() {
      _entries = rows;
      _loading = false;
    });
  }

  IconData _iconForKind(String kind) {
    switch (kind) {
      case 'initial':
        return Icons.flag_outlined;
      case 'income':
        return Icons.south_west_rounded;
      case 'expense':
        return Icons.north_east_rounded;
      case 'transfer_in':
      case 'transfer_out':
        return Icons.swap_horiz_rounded;
      case 'debt':
      case 'debt_payment':
        return Icons.handshake_outlined;
      case 'trust':
        return Icons.card_travel_rounded;
      default:
        return Icons.receipt_long_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(transactionRevisionProvider, (_, _) => _load());
    final wallets =
        ref.watch(allWalletsWithBalancesProvider).valueOrNull ?? const [];
    final wb = wallets.where((w) => w.wallet.id == widget.walletId).firstOrNull;
    final pockets = ref.watch(allActivePocketsProvider).valueOrNull ?? const [];

    final hasPockets = pockets.isNotEmpty;
    final currentBalance = wb?.balance ?? 0;

    final query = _searchCtrl.text.trim().toLowerCase();
    final digitsQuery = query.replaceAll(RegExp(r'[^0-9]'), '');

    final filtered = _entries.where((e) {
      if (_filter == 'expense' && e.kind != 'expense') return false;
      if (_filter == 'income' && e.kind != 'income') return false;
      if (_filter == 'transfer' &&
          e.kind != 'transfer_in' &&
          e.kind != 'transfer_out') {
        return false;
      }
      if (_filter == 'debt' && e.kind != 'debt' && e.kind != 'debt_payment') {
        return false;
      }
      if (_filter == 'trust' && e.kind != 'trust') {
        return false;
      }
      if (_filter == 'unallocated' &&
          (e.kind == 'initial' || e.kind == 'trust' || e.pocketName != null)) {
        return false;
      }

      if (query.isNotEmpty) {
        final textHit =
            e.title.toLowerCase().contains(query) ||
            e.subtitle.toLowerCase().contains(query) ||
            (e.pocketName?.toLowerCase().contains(query) ?? false);
        final numHit =
            digitsQuery.isNotEmpty &&
            (e.delta.abs().toString().contains(digitsQuery) ||
                e.runningBalanceAfter.abs().toString().contains(digitsQuery));
        if (!textHit && !numHit) return false;
      }
      return true;
    }).toList();

    var totalIn = 0;
    var totalOut = 0;
    for (final e in filtered) {
      if (e.kind == 'initial') continue;
      if (e.delta > 0) {
        totalIn += e.delta;
      } else {
        totalOut += e.delta.abs();
      }
    }

    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(
                controller: _searchCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Cari item, merchant, nominal (mis. 18000)...',
                  border: InputBorder.none,
                  filled: false,
                ),
                onChanged: (_) => setState(() {}),
              )
            : Text('Mutasi ${wb?.wallet.name ?? widget.walletName}'),
        actions: [
          IconButton(
            tooltip: _searching ? 'Tutup pencarian' : 'Cari mutasi / nominal',
            icon: Icon(_searching ? Icons.close_rounded : Icons.search_rounded),
            onPressed: () {
              setState(() {
                _searching = !_searching;
                if (!_searching) _searchCtrl.clear();
              });
            },
          ),
          if (hasPockets)
            IconButton(
              tooltip: 'Lacak Saldo Bebas',
              icon: const Icon(Icons.manage_search_rounded),
              onPressed: () async {
                final changed = await showUnallocatedAuditSheet(
                  context,
                  walletId: widget.walletId,
                  walletName: wb?.wallet.name ?? widget.walletName,
                );
                if (changed == true) _load();
              },
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: Column(
          children: [
            // Ringkasan Saldo & Arus Mutasi Dompet
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Card(
                color: cs.primaryContainer.withValues(alpha: 0.35),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Saldo Tercatat Sekarang',
                            style: tt.labelMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            '${filtered.length} mutasi',
                            style: tt.labelSmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      AmountText(
                        amount: currentBalance,
                        style: tt.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Masuk: +${CurrencyFormatter.formatCompact(totalIn)}',
                              style: tt.labelMedium?.copyWith(
                                color: AppColors.income(context),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              'Keluar: -${CurrencyFormatter.formatCompact(totalOut)}',
                              textAlign: TextAlign.end,
                              style: tt.labelMedium?.copyWith(
                                color: AppColors.expense(context),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Cocokkan "Saldo setelah" di tiap baris dengan mutasi bank untuk menemukan transaksi yang selisih. Ketuk baris untuk mengedit.',
                        style: tt.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Filter Chips
            SizedBox(
              height: 42,
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                scrollDirection: Axis.horizontal,
                children: [
                  _FilterPill(
                    label: 'Semua',
                    selected: _filter == 'all',
                    onTap: () => setState(() => _filter = 'all'),
                  ),
                  const SizedBox(width: 6),
                  _FilterPill(
                    label: 'Pengeluaran',
                    selected: _filter == 'expense',
                    onTap: () => setState(() => _filter = 'expense'),
                  ),
                  const SizedBox(width: 6),
                  _FilterPill(
                    label: 'Pemasukan',
                    selected: _filter == 'income',
                    onTap: () => setState(() => _filter = 'income'),
                  ),
                  const SizedBox(width: 6),
                  _FilterPill(
                    label: 'Transfer',
                    selected: _filter == 'transfer',
                    onTap: () => setState(() => _filter = 'transfer'),
                  ),
                  const SizedBox(width: 6),
                  _FilterPill(
                    label: 'Hutang/Piutang',
                    selected: _filter == 'debt',
                    onTap: () => setState(() => _filter = 'debt'),
                  ),
                  const SizedBox(width: 6),
                  _FilterPill(
                    label: 'Dana Titipan',
                    selected: _filter == 'trust',
                    onTap: () => setState(() => _filter = 'trust'),
                  ),
                  if (hasPockets) ...[
                    const SizedBox(width: 6),
                    _FilterPill(
                      label: 'Tanpa Pos',
                      selected: _filter == 'unallocated',
                      onTap: () => setState(() => _filter = 'unallocated'),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 6),

            // Daftar Mutasi dengan Saldo Berjalan
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : filtered.isEmpty
                  ? Center(
                      child: Text(
                        'Tidak ada mutasi yang cocok.',
                        style: tt.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final e = filtered[idx];
                        final dt = e.timestamp > 0
                            ? DateTime.fromMillisecondsSinceEpoch(e.timestamp)
                                  .toLocal()
                            : null;
                        final isPositive = e.delta >= 0;
                        final deltaColor = isPositive
                            ? AppColors.income(context)
                            : AppColors.expense(context);
                        final canTap =
                            e.transactionDetail != null ||
                            e.debtId != null ||
                            e.trustFundId != null;

                        return Card(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: !canTap
                                ? null
                                : () async {
                                    if (e.transactionDetail != null) {
                                      final ok = await showTransactionFormSheet(
                                        context,
                                        existing: e.transactionDetail,
                                      );
                                      if (ok == true) _load();
                                    } else if (e.debtId != null) {
                                      await Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) => DebtDetailScreen(
                                            debtId: e.debtId!,
                                          ),
                                        ),
                                      );
                                      _load();
                                    } else if (e.trustFundId != null) {
                                      await Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) => TrustDetailScreen(
                                            fundId: e.trustFundId!,
                                          ),
                                        ),
                                      );
                                      _load();
                                    }
                                  },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 11,
                              ),
                              child: Row(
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
                                      _iconForKind(e.kind),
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
                                        Text(
                                          e.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: tt.titleSmall?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          e.subtitle,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: tt.bodySmall?.copyWith(
                                            color: cs.onSurfaceVariant,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            if (dt != null)
                                              Text(
                                                '${AppDateUtils.formatShortDate(dt)} ${AppDateUtils.formatTime(dt)}',
                                                style: tt.labelSmall?.copyWith(
                                                  color: cs.onSurfaceVariant,
                                                ),
                                              ),
                                            if (e.kind == 'trust')
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 1.5,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: cs.secondaryContainer
                                                      .withValues(alpha: 0.7),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  'Dana Titipan',
                                                  style: tt.labelSmall
                                                      ?.copyWith(
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                ),
                                              )
                                            else if (hasPockets &&
                                                e.kind != 'initial')
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 1.5,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: e.pocketName != null
                                                      ? cs.primaryContainer
                                                            .withValues(
                                                              alpha: 0.55,
                                                            )
                                                      : cs.surfaceContainerHighest,
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  e.pocketName != null
                                                      ? 'Pos ${e.pocketName}'
                                                      : 'Saldo Bebas',
                                                  style: tt.labelSmall
                                                      ?.copyWith(
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        '${isPositive ? '+' : '-'}${CurrencyFormatter.format(e.delta.abs())}',
                                        style: tt.titleSmall?.copyWith(
                                          fontWeight: FontWeight.w800,
                                          color: deltaColor,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        'Saldo ${CurrencyFormatter.format(e.runningBalanceAfter)}',
                                        style: tt.labelSmall?.copyWith(
                                          color: cs.onSurfaceVariant,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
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

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      visualDensity: VisualDensity.compact,
    );
  }
}
