import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/utils/amount_parser.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/thousands_input_formatter.dart';
import 'package:sakuin/core/widgets/amount_text.dart';
import 'package:sakuin/core/widgets/category_icon.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/features/transaction/transaction_form_sheet.dart';
import 'package:sakuin/features/transaction/transaction_providers.dart';
import 'package:sakuin/features/wallet/transfer_sheet.dart';
import 'package:sakuin/features/wallet/wallet_form_sheet.dart';
import 'package:sakuin/features/wallet/wallet_ledger_screen.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

class WalletDetailScreen extends ConsumerStatefulWidget {
  const WalletDetailScreen({super.key, required this.walletId});

  final int walletId;

  @override
  ConsumerState<WalletDetailScreen> createState() => _WalletDetailScreenState();
}

class _WalletDetailScreenState extends ConsumerState<WalletDetailScreen> {
  List<TransactionDetail> _transactions = [];
  List<DailyTrendPoint> _trend = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final db = ref.read(appDatabaseProvider);
    final now = DateTime.now();
    final start = now.subtract(const Duration(days: 13));
    final txs = await db.fetchTransactionsPage(
      limit: 50,
      walletId: widget.walletId,
    );
    final trend = await db.getDailyTrend(
      startDayKey: AppDateUtils.toDayKey(start),
      endDayKey: AppDateUtils.toDayKey(now),
      walletId: widget.walletId,
    );
    if (!mounted) return;
    setState(() {
      _transactions = txs;
      _trend = trend;
      _loading = false;
    });
  }

  Future<void> _adjustBalance(WalletWithBalance wb) async {
    final ctrl = TextEditingController(
      text: CurrencyFormatter.format(wb.balance, withSymbol: false),
    );
    final confirmed = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Koreksi Saldo ${wb.wallet.name}'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [ThousandsSeparatorInputFormatter()],
          decoration: const InputDecoration(
            labelText: 'Saldo nyata sekarang',
            prefixText: 'Rp ',
          ),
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
            child: const Text('Simpan'),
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
      await _loadData();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(transactionRevisionProvider, (_, _) => _loadData());
    final wallets =
        ref.watch(allWalletsWithBalancesProvider).valueOrNull ?? const [];
    final wb = wallets.where((e) => e.wallet.id == widget.walletId).firstOrNull;
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);

    if (wb == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Detail Dompet')),
        body: const Center(child: Text('Dompet tidak ditemukan')),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(wb.wallet.name),
        actions: [
          IconButton(
            tooltip: 'Edit dompet',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => showWalletFormSheet(context, existing: wb.wallet),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadData,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
          children: [
            // Kartu Saldo Utama Dompet
            NeobankCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CategoryIconBadge(
                        iconKey: wb.wallet.icon,
                        colorValue: wb.wallet.color,
                        size: 48,
                        iconSize: 24,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  walletTypeLabel(wb.wallet.type),
                                  style: tt.bodySmall?.copyWith(color: muted),
                                ),
                                if (!wb.wallet.includeInTotal) ...[
                                  const SizedBox(width: 8),
                                  NeobankStatusPill(
                                    label: 'Di luar total',
                                    color: muted,
                                    backgroundColor: AppColors.surfaceSubtle(
                                      context,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 4),
                            AmountText(
                              amount: wb.balance,
                              style: tt.headlineMedium,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final ok = await showTransferSheet(
                              context,
                              initialFromWalletId: wb.wallet.id,
                            );
                            if (ok == true) _loadData();
                          },
                          icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                          label: const Text('Transfer'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _adjustBalance(wb),
                          icon: const Icon(Icons.tune_rounded, size: 18),
                          label: const Text('Koreksi Saldo'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => WalletLedgerScreen(
                              walletId: wb.wallet.id,
                              walletName: wb.wallet.name,
                            ),
                          ),
                        );
                        _loadData();
                      },
                      icon: const Icon(Icons.receipt_long_rounded, size: 18),
                      label: const Text('Mutasi Lengkap & Saldo Berjalan'),
                    ),
                  ),
                ],
              ),
            ),

            // Tren 14 Hari Terakhir
            NeobankSectionHeader(
              title: 'Arus Kas 14 Hari Terakhir',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _LegendDot(color: AppColors.income(context), label: 'Masuk'),
                  const SizedBox(width: 12),
                  _LegendDot(
                    color: AppColors.expense(context),
                    label: 'Keluar',
                  ),
                ],
              ),
            ),
            NeobankCard(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                height: 112,
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : (_trend.isEmpty
                          ? Center(
                              child: Text(
                                'Belum ada aktivitas 14 hari terakhir',
                                style: tt.bodySmall?.copyWith(color: muted),
                              ),
                            )
                          : CustomPaint(
                              size: const Size(double.infinity, 112),
                              painter: _WalletMiniBarPainter(
                                points: _trend,
                                incomeColor: AppColors.income(context),
                                expenseColor: AppColors.expense(context),
                                gridColor: AppColors.border(context),
                              ),
                            )),
              ),
            ),

            // Riwayat Transaksi Dompet
            NeobankSectionHeader(
              title: 'Riwayat Transaksi',
              trailingLabel: _transactions.isNotEmpty
                  ? '${_transactions.length} terbaru'
                  : null,
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_transactions.isEmpty)
              NeobankCard(
                padding: const EdgeInsets.all(20),
                child: Text(
                  'Belum ada transaksi pada dompet ini',
                  style: tt.bodyMedium?.copyWith(color: muted),
                ),
              )
            else
              NeobankGroupedCard(
                dividerIndent: 68,
                children: [
                  for (final detail in _transactions)
                    _WalletTxRow(
                      detail: detail,
                      currentWalletId: wb.wallet.id,
                      onTap: () async {
                        final changed = await showTransactionFormSheet(
                          context,
                          existing: detail,
                        );
                        if (changed == true) _loadData();
                      },
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: AppColors.textMuted(context)),
        ),
      ],
    );
  }
}

class _WalletTxRow extends StatelessWidget {
  const _WalletTxRow({
    required this.detail,
    required this.currentWalletId,
    this.onTap,
  });

  final TransactionDetail detail;
  final int currentWalletId;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tx = detail.transaction;
    final date = DateTime.fromMillisecondsSinceEpoch(tx.occurredAt).toLocal();
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);
    final isTransferIn =
        tx.type == 'transfer' && tx.toWalletId == currentWalletId;
    final title = tx.type == 'transfer'
        ? (isTransferIn
              ? 'Transfer dari ${detail.wallet.name}'
              : 'Transfer ke ${detail.toWallet?.name ?? "-"}')
        : (tx.itemName ?? detail.category?.name ?? 'Transaksi');

    final pocketTag = tx.type != 'transfer' && detail.pocketName != null
        ? ' · Pos ${detail.pocketName}'
        : '';

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            CategoryIconBadge(
              iconKey: tx.type == 'transfer'
                  ? 'admin_fee'
                  : (detail.category?.icon ?? 'other'),
              colorValue: tx.type == 'transfer'
                  ? AppColors.transfer(context).toARGB32()
                  : (detail.category?.color ?? 0xFF64748B),
              size: 40,
              iconSize: 20,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tt.titleSmall,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${AppDateUtils.formatDayDate(date)}$pocketTag',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tt.bodySmall?.copyWith(color: muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            AmountText(
              amount: tx.amount,
              type: tx.type == 'transfer'
                  ? (isTransferIn ? 'income' : 'transfer')
                  : tx.type,
              signed: true,
              style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

class _WalletMiniBarPainter extends CustomPainter {
  _WalletMiniBarPainter({
    required this.points,
    required this.incomeColor,
    required this.expenseColor,
    required this.gridColor,
  });

  final List<DailyTrendPoint> points;
  final Color incomeColor;
  final Color expenseColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    final basePaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, size.height - 4),
      Offset(size.width, size.height - 4),
      basePaint,
    );

    if (points.isEmpty) return;

    var maxVal = 1;
    for (final p in points) {
      if (p.income > maxVal) maxVal = p.income;
      if (p.expense > maxVal) maxVal = p.expense;
    }

    final slotWidth = size.width / points.length;
    final barWidth = (slotWidth * 0.34).clamp(4.0, 14.0);
    final usableHeight = size.height - 12;

    final incPaint = Paint()..color = incomeColor;
    final expPaint = Paint()..color = expenseColor;

    for (var i = 0; i < points.length; i++) {
      final pt = points[i];
      final cx = i * slotWidth + slotWidth / 2;
      if (pt.income > 0) {
        final h = (pt.income / maxVal) * usableHeight;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cx - barWidth - 1, size.height - 4 - h, barWidth, h),
            const Radius.circular(3),
          ),
          incPaint,
        );
      }
      if (pt.expense > 0) {
        final h = (pt.expense / maxVal) * usableHeight;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cx + 1, size.height - 4 - h, barWidth, h),
            const Radius.circular(3),
          ),
          expPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _WalletMiniBarPainter oldDelegate) =>
      oldDelegate.points != points;
}
