import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/widgets/empty_state.dart';
import 'package:sakuin/features/transaction/transaction_providers.dart';

/// Layar Analitik Harga & Riwayat per Item:
/// Menampilkan harga terakhir, tren naik/turun, total kuantitas dibeli, rentang harga,
/// serta drill-down perbandingan harga per merchant & grafik tren harga satuan.
class ItemPriceAnalyticsScreen extends ConsumerStatefulWidget {
  const ItemPriceAnalyticsScreen({super.key, this.initialQuery});

  final String? initialQuery;

  @override
  ConsumerState<ItemPriceAnalyticsScreen> createState() =>
      _ItemPriceAnalyticsScreenState();
}

class _ItemPriceAnalyticsScreenState
    extends ConsumerState<ItemPriceAnalyticsScreen> {
  final _searchCtrl = TextEditingController();
  String _type = 'expense';
  List<ItemPriceSummary> _items = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    if (widget.initialQuery != null && widget.initialQuery!.isNotEmpty) {
      _searchCtrl.text = widget.initialQuery!;
    }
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
        .getItemPriceAnalytics(type: _type, searchQuery: _searchCtrl.text);
    if (!mounted) return;
    setState(() {
      _items = rows;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(transactionRevisionProvider, (_, _) => _load());
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    final totalSpentAll = _items.fold<int>(0, (s, i) => s + i.totalSpent);
    final totalQtyAll = _items.fold<int>(0, (s, i) => s + i.totalQty);

    return Scaffold(
      appBar: AppBar(title: const Text('Analitik Harga & Item')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            child: Column(
              children: [
                TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => _load(),
                  decoration: InputDecoration(
                    hintText: 'Cari nama item atau merchant...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    isDense: true,
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded),
                            onPressed: () {
                              _searchCtrl.clear();
                              _load();
                            },
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: SegmentedButton<String>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: 'expense',
                            label: Text('Pengeluaran'),
                          ),
                          ButtonSegment(
                            value: 'income',
                            label: Text('Pemasukan'),
                          ),
                        ],
                        selected: {_type},
                        onSelectionChanged: (s) {
                          setState(() {
                            _type = s.first;
                            _loading = true;
                          });
                          _load();
                        },
                      ),
                    ),
                  ],
                ),
                if (!_loading && _items.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: cs.primaryContainer.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${_items.length} item unik • $totalQtyAll qty',
                          style: tt.labelMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          CurrencyFormatter.format(totalSpentAll),
                          style: tt.labelLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: _type == 'expense'
                                ? AppColors.expense(context)
                                : AppColors.income(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _items.isEmpty
                ? const EmptyState(
                    icon: Icons.insights_rounded,
                    title: 'Belum ada data item',
                    subtitle: 'Isi nama item saat mencatat transaksi untuk memantau riwayat & tren harga per satuan secara otomatis.',
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                    itemCount: _items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final item = _items[idx];
                      final pct = item.priceDeltaPercent;
                      final delta = item.priceDelta;
                      final isRising = delta != null && delta > 0;
                      final isFalling = delta != null && delta < 0;

                      return Card(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ItemPriceDetailScreen(
                                normalizedName: item.normalizedName,
                                displayName: item.displayName,
                                type: _type,
                              ),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        item.displayName,
                                        style: tt.titleSmall?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (pct != null && delta != 0)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color:
                                              (isRising
                                                      ? AppColors.expense(
                                                          context,
                                                        )
                                                      : AppColors.income(
                                                          context,
                                                        ))
                                                  .withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                        child: Text(
                                          '${isRising ? '▲' : '▼'} ${pct.abs().toStringAsFixed(0)}%',
                                          style: tt.labelSmall?.copyWith(
                                            color: isRising
                                                ? AppColors.expense(context)
                                                : AppColors.income(context),
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      )
                                    else if (item.txCount >= 2 &&
                                        !isRising &&
                                        !isFalling)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: cs.surfaceContainerHighest,
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                        child: Text(
                                          'Stabil',
                                          style: tt.labelSmall?.copyWith(
                                            color: cs.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Terakhir: ${CurrencyFormatter.format(item.latestUnitPrice)}/item',
                                          style: tt.bodyMedium?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        Text(
                                          '${item.txCount}x transaksi • ${item.totalQty} qty${item.lastMerchantName != null ? ' • ${item.lastMerchantName}' : ''}',
                                          style: tt.bodySmall?.copyWith(
                                            color: cs.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          CurrencyFormatter.formatCompact(
                                            item.totalSpent,
                                          ),
                                          style: tt.titleSmall?.copyWith(
                                            fontWeight: FontWeight.w800,
                                            color: _type == 'expense'
                                                ? AppColors.expense(context)
                                                : AppColors.income(context),
                                          ),
                                        ),
                                        if (item.minUnitPrice !=
                                            item.maxUnitPrice)
                                          Text(
                                            '${CurrencyFormatter.formatCompact(item.minUnitPrice)}–${CurrencyFormatter.formatCompact(item.maxUnitPrice)}',
                                            style: tt.labelSmall?.copyWith(
                                              color: cs.onSurfaceVariant,
                                            ),
                                          )
                                        else
                                          Text(
                                            'Rata2 ${CurrencyFormatter.formatCompact(item.avgUnitPrice)}',
                                            style: tt.labelSmall?.copyWith(
                                              color: cs.onSurfaceVariant,
                                            ),
                                          ),
                                      ],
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
    );
  }
}

class ItemPriceDetailScreen extends ConsumerStatefulWidget {
  const ItemPriceDetailScreen({
    super.key,
    required this.normalizedName,
    required this.displayName,
    this.type = 'expense',
  });

  final String normalizedName;
  final String displayName;
  final String type;

  @override
  ConsumerState<ItemPriceDetailScreen> createState() =>
      _ItemPriceDetailScreenState();
}

class _ItemPriceDetailScreenState extends ConsumerState<ItemPriceDetailScreen> {
  List<ItemPricePoint> _history = const [];
  List<MerchantPriceComparison> _merchants = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final res = await ref
        .read(appDatabaseProvider)
        .getItemPriceHistory(widget.normalizedName, type: widget.type);
    if (!mounted) return;
    setState(() {
      _history = res.history;
      _merchants = res.merchants;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    final totalQty = _history.fold<int>(0, (s, e) => s + e.quantity);
    final totalSpent = _history.fold<int>(0, (s, e) => s + e.amount);
    final avgUnit = _history.isEmpty
        ? 0
        : (_history.fold<int>(0, (s, e) => s + e.unitPrice) ~/ _history.length);
    final minUnit = _history.isEmpty
        ? 0
        : _history.map((e) => e.unitPrice).reduce((a, b) => a < b ? a : b);
    final maxUnit = _history.isEmpty
        ? 0
        : _history.map((e) => e.unitPrice).reduce((a, b) => a > b ? a : b);

    return Scaffold(
      appBar: AppBar(title: Text(widget.displayName)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _history.isEmpty
          ? const EmptyState(
              icon: Icons.insights_rounded,
              title: 'Riwayat harga kosong',
              subtitle: 'Belum ada transaksi untuk item ini.',
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
              children: [
                // 1. Ringkasan Harga Satuan
                Card(
                  color: cs.primaryContainer.withValues(alpha: 0.35),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Harga Terakhir per Item',
                          style: tt.labelMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          CurrencyFormatter.format(_history.first.unitPrice),
                          style: tt.headlineMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: _StatCol(
                                label: 'Rata-rata',
                                value: CurrencyFormatter.formatCompact(avgUnit),
                              ),
                            ),
                            Expanded(
                              child: _StatCol(
                                label: 'Termurah',
                                value: CurrencyFormatter.formatCompact(minUnit),
                                color: AppColors.income(context),
                              ),
                            ),
                            Expanded(
                              child: _StatCol(
                                label: 'Termahal',
                                value: CurrencyFormatter.formatCompact(maxUnit),
                                color: AppColors.expense(context),
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 20),
                        Text(
                          'Total: ${_history.length}x beli • $totalQty item • ${CurrencyFormatter.format(totalSpent)}',
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // 2. Grafik Tren Harga Satuan (jika >= 2 titik)
                if (_history.length >= 2) ...[
                  Text('Tren Harga per Item', style: tt.titleMedium),
                  const SizedBox(height: 8),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: SizedBox(
                        height: 130,
                        child: _PriceTrendChart(
                          points: _history.reversed.toList(),
                          lineColor: cs.primary,
                          labelColor: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                // 3. Perbandingan Harga per Merchant
                if (_merchants.isNotEmpty) ...[
                  Text('Perbandingan per Merchant', style: tt.titleMedium),
                  const SizedBox(height: 8),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (var i = 0; i < _merchants.length; i++) ...[
                          if (i > 0) const Divider(height: 1),
                          ListTile(
                            leading: CircleAvatar(
                              backgroundColor: cs.secondaryContainer,
                              child: Icon(
                                Icons.storefront_rounded,
                                size: 18,
                                color: cs.onSecondaryContainer,
                              ),
                            ),
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _merchants[i].merchantName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (i == 0 && _merchants.length > 1)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.income(context)
                                          .withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      'Termurah',
                                      style: tt.labelSmall?.copyWith(
                                        color: AppColors.income(context),
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            subtitle: Text(
                              '${_merchants[i].txCount}x beli • ${_merchants[i].totalQty} qty • Terakhir ${CurrencyFormatter.formatCompact(_merchants[i].latestUnitPrice)}',
                            ),
                            trailing: Text(
                              '${CurrencyFormatter.formatCompact(_merchants[i].avgUnitPrice)}/item',
                              style: tt.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                // 4. Linimasa Pembelian
                Text('Riwayat Pembelian', style: tt.titleMedium),
                const SizedBox(height: 8),
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (var i = 0; i < _history.length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        Builder(
                          builder: (_) {
                            final pt = _history[i];
                            final dt = DateTime.fromMillisecondsSinceEpoch(
                              pt.occurredAt,
                            ).toLocal();
                            final sub = <String>[
                              AppDateUtils.formatDayDate(dt),
                              if (pt.merchantName != null) pt.merchantName!,
                              pt.walletName,
                              if (pt.pocketName != null) 'Pos ${pt.pocketName}',
                            ];
                            return ListTile(
                              title: Text(
                                pt.quantity > 1
                                    ? '${pt.quantity}x @${CurrencyFormatter.format(pt.unitPrice)}'
                                    : CurrencyFormatter.format(pt.unitPrice),
                                style: tt.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(sub.join(' • ')),
                              trailing: Text(
                                CurrencyFormatter.format(pt.amount),
                                style: tt.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: widget.type == 'expense'
                                      ? AppColors.expense(context)
                                      : AppColors.income(context),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _StatCol extends StatelessWidget {
  const _StatCol({required this.label, required this.value, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
        const SizedBox(height: 2),
        Text(
          value,
          style: tt.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _PriceTrendChart extends StatelessWidget {
  const _PriceTrendChart({
    required this.points,
    required this.lineColor,
    required this.labelColor,
  });

  final List<ItemPricePoint> points;
  final Color lineColor;
  final Color labelColor;

  @override
  Widget build(BuildContext context) {
    final shown = points.length > 20
        ? points.sublist(points.length - 20)
        : points;
    return CustomPaint(
      size: Size.infinite,
      painter: _PriceTrendPainter(
        points: shown,
        lineColor: lineColor,
        labelColor: labelColor,
      ),
    );
  }
}

class _PriceTrendPainter extends CustomPainter {
  _PriceTrendPainter({
    required this.points,
    required this.lineColor,
    required this.labelColor,
  });

  final List<ItemPricePoint> points;
  final Color lineColor;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final minV = points.map((e) => e.unitPrice).reduce((a, b) => a < b ? a : b);
    final maxV = points.map((e) => e.unitPrice).reduce((a, b) => a > b ? a : b);
    final range = (maxV - minV) == 0 ? 1 : (maxV - minV);

    const padTop = 14.0;
    const padBottom = 18.0;
    const padX = 10.0;
    final w = size.width - padX * 2;
    final h = size.height - padTop - padBottom;

    final path = Path();
    final offsets = <Offset>[];
    for (var i = 0; i < points.length; i++) {
      final x = padX + (i / (points.length - 1)) * w;
      final normalized = (maxV == minV)
          ? 0.5
          : (points[i].unitPrice - minV) / range;
      final y = padTop + h - (normalized * h);
      offsets.add(Offset(x, y));
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    final gridPaint = Paint()
      ..color = labelColor.withValues(alpha: 0.15)
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(padX, padTop + h),
      Offset(size.width - padX, padTop + h),
      gridPaint,
    );

    final strokePaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, strokePaint);

    final dotPaint = Paint()..color = lineColor;
    for (final pt in offsets) {
      canvas.drawCircle(pt, 3.6, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _PriceTrendPainter oldDelegate) =>
      oldDelegate.points != points || oldDelegate.lineColor != lineColor;
}
