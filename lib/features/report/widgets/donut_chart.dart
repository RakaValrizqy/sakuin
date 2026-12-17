import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';

/// Grafik Donut kustom ringan (`CustomPainter` + `RepaintBoundary`)
/// bergaya Neobank Modern dengan dukungan ketuk potongan untuk drill-down kategori.
class CategoryDonutChart extends StatelessWidget {
  const CategoryDonutChart({
    super.key,
    required this.items,
    required this.total,
    required this.centerLabel,
    this.selectedCategoryId,
    this.onSliceTap,
  });

  final List<CategoryAggregate> items;
  final int total;
  final String centerLabel;
  final int? selectedCategoryId;
  final ValueChanged<CategoryAggregate>? onSliceTap;

  void _handleTap(Offset localPosition, Size size) {
    if (onSliceTap == null || items.isEmpty || total <= 0) return;
    final center = Offset(size.width / 2, size.height / 2);
    final dx = localPosition.dx - center.dx;
    final dy = localPosition.dy - center.dy;
    final distance = math.sqrt(dx * dx + dy * dy);
    final outerRadius = math.min(size.width, size.height) / 2 - 8;
    final innerRadius = outerRadius * 0.56;
    if (distance < innerRadius || distance > outerRadius) return;

    var angle = math.atan2(dy, dx) + math.pi / 2;
    if (angle < 0) angle += math.pi * 2;

    var current = 0.0;
    for (final item in items) {
      final sweep = (item.total / total) * math.pi * 2;
      if (angle >= current && angle <= current + sweep) {
        onSliceTap!(item);
        return;
      }
      current += sweep;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final isDark = AppColors.isDark(context);

    return SizedBox(
      height: 204,
      width: 204,
      child: LayoutBuilder(
        builder: (ctx, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          return GestureDetector(
            onTapUp: (details) => _handleTap(details.localPosition, size),
            child: Stack(
              alignment: Alignment.center,
              children: [
                RepaintBoundary(
                  child: CustomPaint(
                    size: size,
                    painter: _DonutPainter(
                      items: items,
                      total: total,
                      selectedCategoryId: selectedCategoryId,
                      emptyColor: AppColors.surfaceSubtle(context),
                      isDark: isDark,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        centerLabel,
                        style: tt.labelSmall?.copyWith(
                          color: AppColors.textMuted(context),
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          CurrencyFormatter.formatCompact(total),
                          style: tt.titleLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary(context),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter({
    required this.items,
    required this.total,
    required this.selectedCategoryId,
    required this.emptyColor,
    required this.isDark,
  });

  final List<CategoryAggregate> items;
  final int total;
  final int? selectedCategoryId;
  final Color emptyColor;
  final bool isDark;

  Color _tonedColor(int colorValue) {
    final base = Color(colorValue);
    if (isDark && base.computeLuminance() < 0.14) {
      return Color.lerp(base, Colors.white, 0.24) ?? base;
    }
    return base;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 14;
    const strokeWidth = 22.0;

    if (items.isEmpty || total <= 0) {
      final paint = Paint()
        ..color = emptyColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth;
      canvas.drawCircle(center, radius, paint);
      return;
    }

    var startAngle = -math.pi / 2;
    final gap = items.length > 1 ? 0.03 : 0.0;
    final hasSelection =
        selectedCategoryId != null &&
        items.any((e) => e.categoryId == selectedCategoryId);

    for (final item in items) {
      final sweep = (item.total / total) * math.pi * 2;
      final isSelected = hasSelection && item.categoryId == selectedCategoryId;
      final baseColor = _tonedColor(item.color);
      final sliceColor = hasSelection && !isSelected
          ? baseColor.withValues(alpha: 0.42)
          : baseColor;

      final paint = Paint()
        ..color = sliceColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? strokeWidth + 5 : strokeWidth
        ..strokeCap = StrokeCap.butt;

      final rect = Rect.fromCircle(center: center, radius: radius);
      final drawSweep = math.max(0.012, sweep - gap);
      canvas.drawArc(rect, startAngle + gap / 2, drawSweep, false, paint);
      startAngle += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) =>
      oldDelegate.items != items ||
      oldDelegate.total != total ||
      oldDelegate.selectedCategoryId != selectedCategoryId ||
      oldDelegate.emptyColor != emptyColor ||
      oldDelegate.isDark != isDark;
}
