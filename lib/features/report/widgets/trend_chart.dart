import 'package:flutter/material.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';

/// Grafik tren pengeluaran & pemasukan (`CustomPainter` + `RepaintBoundary`)
/// dengan garis grid hairline tenang dan fokus visual pada hari puncak/terbaru.
class PeriodTrendChart extends StatelessWidget {
  const PeriodTrendChart({super.key, required this.points});

  final List<DailyTrendPoint> points;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);
    final subtle = AppColors.textSubtle(context);

    if (points.isEmpty) {
      return SizedBox(
        height: 152,
        child: Center(
          child: Text(
            'Belum ada data tren pada periode ini',
            style: tt.bodySmall?.copyWith(color: muted),
          ),
        ),
      );
    }

    var maxVal = 1;
    var activeIndex = points.length - 1;
    var maxCombined = -1;
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      if (p.income > maxVal) maxVal = p.income;
      if (p.expense > maxVal) maxVal = p.expense;
      final peak = p.income > p.expense ? p.income : p.expense;
      if (peak >= maxCombined && peak > 0) {
        maxCombined = peak;
        activeIndex = i;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Puncak ${CurrencyFormatter.formatCompact(maxVal)}',
              style: tt.labelMedium?.copyWith(
                color: muted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Row(
              children: [
                _LegendDot(color: AppColors.income(context), label: 'Masuk'),
                const SizedBox(width: 12),
                _LegendDot(color: AppColors.expense(context), label: 'Keluar'),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 156,
          width: double.infinity,
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _TrendBarPainter(
                points: points,
                maxVal: maxVal,
                activeIndex: activeIndex,
                incomeColor: AppColors.income(context),
                expenseColor: AppColors.expense(context),
                mutedBarColor: AppColors.surfaceSubtle(context),
                gridColor: AppColors.border(context),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              AppDateUtils.formatDayMonth(
                AppDateUtils.fromDayKey(points.first.dayKey),
              ),
              style: tt.labelSmall?.copyWith(
                color: subtle,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (points.length > 2)
              Text(
                AppDateUtils.formatDayMonth(
                  AppDateUtils.fromDayKey(points[points.length ~/ 2].dayKey),
                ),
                style: tt.labelSmall?.copyWith(
                  color: subtle,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            Text(
              AppDateUtils.formatDayMonth(
                AppDateUtils.fromDayKey(points.last.dayKey),
              ),
              style: tt.labelSmall?.copyWith(
                color: subtle,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ],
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
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: AppColors.textMuted(context)),
        ),
      ],
    );
  }
}

class _TrendBarPainter extends CustomPainter {
  _TrendBarPainter({
    required this.points,
    required this.maxVal,
    required this.activeIndex,
    required this.incomeColor,
    required this.expenseColor,
    required this.mutedBarColor,
    required this.gridColor,
  });

  final List<DailyTrendPoint> points;
  final int maxVal;
  final int activeIndex;
  final Color incomeColor;
  final Color expenseColor;
  final Color mutedBarColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;

    // 3 garis grid hairline tenang
    for (var i = 0; i <= 2; i++) {
      final y = (size.height - 6) * (i / 2) + 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final slotWidth = size.width / points.length;
    final barWidth = (slotWidth * 0.34).clamp(3.0, 12.0);
    final usableHeight = size.height - 12;

    final activeIncPaint = Paint()..color = incomeColor;
    final calmIncPaint = Paint()..color = incomeColor.withValues(alpha: 0.52);
    final activeExpPaint = Paint()..color = expenseColor;
    final calmExpPaint = Paint()..color = expenseColor.withValues(alpha: 0.56);
    final baseBarPaint = Paint()..color = mutedBarColor;

    for (var i = 0; i < points.length; i++) {
      final pt = points[i];
      final cx = i * slotWidth + slotWidth / 2;
      final isFocus = i == activeIndex || i == points.length - 1;

      if (pt.income == 0 && pt.expense == 0) {
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(cx - barWidth * 0.5, size.height - 6, barWidth, 3),
            topLeft: const Radius.circular(2),
            topRight: const Radius.circular(2),
          ),
          baseBarPaint,
        );
        continue;
      }

      if (pt.income > 0) {
        final h = ((pt.income / maxVal) * usableHeight).clamp(
          4.0,
          usableHeight,
        );
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(cx - barWidth - 1, size.height - 3 - h, barWidth, h),
            topLeft: const Radius.circular(4),
            topRight: const Radius.circular(4),
          ),
          isFocus ? activeIncPaint : calmIncPaint,
        );
      }
      if (pt.expense > 0) {
        final h = ((pt.expense / maxVal) * usableHeight).clamp(
          4.0,
          usableHeight,
        );
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(cx + 1, size.height - 3 - h, barWidth, h),
            topLeft: const Radius.circular(4),
            topRight: const Radius.circular(4),
          ),
          isFocus ? activeExpPaint : calmExpPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TrendBarPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.maxVal != maxVal ||
      oldDelegate.activeIndex != activeIndex ||
      oldDelegate.incomeColor != incomeColor ||
      oldDelegate.expenseColor != expenseColor ||
      oldDelegate.gridColor != gridColor;
}
