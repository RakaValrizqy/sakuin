import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/widgets/empty_state.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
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
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);

    final totalSpentAll = _items.fold<int>(0, (s, i) => s + i.totalSpent);
    final totalQtyAll = _items.fold<int>(0, (s, i) => s + i.totalQty);

    return Scaffold(
      appBar: AppBar(title: const Text('Analitik Harga & Item')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Column(
              children: [
                TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => _load(),
                  decoration: InputDecoration(
                    hintText: 'Cari nama item atau merchant',
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      size: 20,
                      color: muted,
                    ),
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: muted,
                            ),
                            onPressed: () {
                              _searchCtrl.clear();
                              _load();
                            },
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 12),
                _TypeSegmentedToggle(
                  value: _type,
                  onChanged: (next) {
                    if (next == _type) return;
                    setState(() {
                      _type = next;
                      _loading = true;
                    });
                    _load();
                  },
                ),
                if (!_loading && _items.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle(context),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.border(context),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${_items.length} item unik • $totalQtyAll qty',
                          style: tt.labelMedium?.copyWith(
                            color: muted,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        Text(
                          CurrencyFormatter.format(totalSpentAll),
                          style: tt.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: _type == 'expense'
                                ? AppColors.expense(context)
                                : AppColors.income(context),
                            fontFeatures: const [FontFeature.tabularFigures()],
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
                    subtitle: 'Isi nama item saat mencatat transaksi untuk memantau riwayat dan tren harga per satuan secara otomatis.',
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                    itemCount: _items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (_, idx) {
                      final item = _items[idx];
                      final pct = item.priceDeltaPercent;
                      final delta = item.priceDelta;
                      final isRising = delta != null && delta > 0;
                      final isFalling = delta != null && delta < 0;

                      return NeobankCard(
                        padding: const EdgeInsets.all(16),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => ItemPriceDetailScreen(
                              normalizedName: item.normalizedName,
                              displayName: item.displayName,
                              type: _type,
                            ),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    item.displayName,
                                    style: tt.titleSmall,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                if (pct != null && delta != 0)
                                  NeobankStatusPill(
                                    label: '${pct.abs().toStringAsFixed(0)}%',
                                    icon: isRising
                                        ? Icons.arrow_upward_rounded
                                        : Icons.arrow_downward_rounded,
                                    color: isRising
                                        ? AppColors.expense(context)
                                        : AppColors.income(context),
                                  )
                                else if (item.txCount >= 2 &&
                                    !isRising &&
                                    !isFalling)
                                  NeobankStatusPill(
                                    label: 'Stabil',
                                    color: muted,
                                    backgroundColor: AppColors.surfaceSubtle(
                                      context,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Terakhir ${CurrencyFormatter.format(item.latestUnitPrice)}/item',
                                        style: tt.bodyMedium?.copyWith(
                                          fontWeight: FontWeight.w500,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${item.txCount}x transaksi • ${item.totalQty} qty${item.lastMerchantName != null ? ' • ${item.lastMerchantName}' : ''}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: tt.bodySmall?.copyWith(
                                          color: muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      CurrencyFormatter.formatCompact(
                                        item.totalSpent,
                                      ),
                                      style: tt.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: _type == 'expense'
                                            ? AppColors.expense(context)
                                            : AppColors.income(context),
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      item.minUnitPrice != item.maxUnitPrice
                                          ? '${CurrencyFormatter.formatCompact(item.minUnitPrice)} – ${CurrencyFormatter.formatCompact(item.maxUnitPrice)}'
                                          : 'Rata-rata ${CurrencyFormatter.formatCompact(item.avgUnitPrice)}',
                                      style: tt.labelSmall?.copyWith(
                                        color: muted,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ],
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

class _TypeSegmentedToggle extends StatelessWidget {
  const _TypeSegmentedToggle({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border(context), width: 1),
      ),
      child: Row(
        children: [
          for (final entry in const [
            ('expense', 'Pengeluaran'),
            ('income', 'Pemasukan'),
          ])
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(entry.$1),
                behavior: HitTestBehavior.opaque,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: value == entry.$1
                        ? AppColors.surface(context)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    border: value == entry.$1
                        ? Border.all(color: AppColors.border(context), width: 1)
                        : null,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    entry.$2,
                    style: tt.labelLarge?.copyWith(
                      fontSize: 13.5,
                      fontWeight: value == entry.$1
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: value == entry.$1
                          ? AppColors.accent(context)
                          : AppColors.textMuted(context),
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
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);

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
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
              children: [
                // 1. Ringkasan Harga Satuan
                NeobankCard(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Harga terakhir per item',
                        style: tt.labelMedium?.copyWith(color: muted),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        CurrencyFormatter.format(_history.first.unitPrice),
                        style: tt.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSubtle(context),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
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
                      ),
                      Divider(height: 28, color: AppColors.border(context)),
                      Text(
                        'Total ${_history.length}x beli • $totalQty item • ${CurrencyFormatter.format(totalSpent)}',
                        style: tt.bodySmall?.copyWith(
                          color: muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),

                // 2. Grafik Tren Harga Satuan (jika >= 2 titik)
                if (_history.length >= 2) ...[
                  const NeobankSectionHeader(title: 'Tren Harga per Item'),
                  NeobankCard(
                    padding: const EdgeInsets.all(20),
                    child: SizedBox(
                      height: 140,
                      child: _PriceTrendChart(
                        points: _history.reversed.toList(),
                        lineColor: AppColors.accent(context),
                        gridColor: AppColors.border(context),
                        surfaceColor: AppColors.surface(context),
                      ),
                    ),
                  ),
                ],

                // 3. Perbandingan Harga per Merchant
                if (_merchants.isNotEmpty) ...[
                  const NeobankSectionHeader(
                    title: 'Perbandingan per Merchant',
                  ),
                  NeobankGroupedCard(
                    children: [
                      for (var i = 0; i < _merchants.length; i++)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceSubtle(context),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  Icons.storefront_outlined,
                                  size: 18,
                                  color: AppColors.textMuted(context),
                                ),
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
                                            _merchants[i].merchantName,
                                            style: tt.titleSmall,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        if (i == 0 &&
                                            _merchants.length > 1) ...[
                                          const SizedBox(width: 8),
                                          NeobankStatusPill(
                                            label: 'Termurah',
                                            color: AppColors.income(context),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${_merchants[i].txCount}x beli • ${_merchants[i].totalQty} qty • Terakhir ${CurrencyFormatter.formatCompact(_merchants[i].latestUnitPrice)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: tt.bodySmall?.copyWith(
                                        color: muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                '${CurrencyFormatter.formatCompact(_merchants[i].avgUnitPrice)}/item',
                                style: tt.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],

                // 4. Linimasa Pembelian
                const NeobankSectionHeader(title: 'Riwayat Pembelian'),
                NeobankGroupedCard(
                  children: [
                    for (final pt in _history)
                      Builder(
                        builder: (_) {
                          final dt = DateTime.fromMillisecondsSinceEpoch(
                            pt.occurredAt,
                          ).toLocal();
                          final sub = <String>[
                            AppDateUtils.formatDayDate(dt),
                            if (pt.merchantName != null) pt.merchantName!,
                            pt.walletName,
                            if (pt.pocketName != null) 'Pos ${pt.pocketName}',
                          ];
                          return Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        pt.quantity > 1
                                            ? '${pt.quantity}x @${CurrencyFormatter.format(pt.unitPrice)}'
                                            : CurrencyFormatter.format(
                                                pt.unitPrice,
                                              ),
                                        style: tt.titleSmall?.copyWith(
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        sub.join(' • '),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: tt.bodySmall?.copyWith(
                                          color: muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  CurrencyFormatter.format(pt.amount),
                                  style: tt.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: widget.type == 'expense'
                                        ? AppColors.expense(context)
                                        : AppColors.income(context),
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                  ],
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: tt.labelSmall?.copyWith(color: AppColors.textMuted(context)),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: tt.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
            color: color ?? AppColors.textPrimary(context),
            fontFeatures: const [FontFeature.tabularFigures()],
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
    required this.gridColor,
    required this.surfaceColor,
  });

  final List<ItemPricePoint> points;
  final Color lineColor;
  final Color gridColor;
  final Color surfaceColor;

  @override
  Widget build(BuildContext context) {
    final shown = points.length > 20
        ? points.sublist(points.length - 20)
        : points;
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _PriceTrendPainter(
          points: shown,
          lineColor: lineColor,
          gridColor: gridColor,
          surfaceColor: surfaceColor,
        ),
      ),
    );
  }
}

class _PriceTrendPainter extends CustomPainter {
  _PriceTrendPainter({
    required this.points,
    required this.lineColor,
    required this.gridColor,
    required this.surfaceColor,
  });

  final List<ItemPricePoint> points;
  final Color lineColor;
  final Color gridColor;
  final Color surfaceColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final minV = points.map((e) => e.unitPrice).reduce((a, b) => a < b ? a : b);
    final maxV = points.map((e) => e.unitPrice).reduce((a, b) => a > b ? a : b);
    final range = (maxV - minV) == 0 ? 1 : (maxV - minV);

    const padTop = 12.0;
    const padBottom = 14.0;
    const padX = 8.0;
    final w = size.width - padX * 2;
    final h = size.height - padTop - padBottom;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var i = 0; i <= 2; i++) {
      final y = padTop + h * (i / 2);
      canvas.drawLine(Offset(padX, y), Offset(size.width - padX, y), gridPaint);
    }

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

    final strokePaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, strokePaint);

    final haloPaint = Paint()..color = surfaceColor;
    final dotPaint = Paint()..color = lineColor;
    for (var i = 0; i < offsets.length; i++) {
      final isLatest = i == offsets.length - 1;
      canvas.drawCircle(offsets[i], isLatest ? 5.5 : 4.2, haloPaint);
      canvas.drawCircle(offsets[i], isLatest ? 3.8 : 2.8, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _PriceTrendPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.gridColor != gridColor;
}
