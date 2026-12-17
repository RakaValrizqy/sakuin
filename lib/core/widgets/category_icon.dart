import 'package:flutter/material.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/constants/app_icons.dart';

class CategoryIconBadge extends StatelessWidget {
  const CategoryIconBadge({
    super.key,
    required this.iconKey,
    required this.colorValue,
    this.size = 44,
    this.iconSize = 22,
  });

  final String iconKey;
  final int colorValue;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final baseColor = Color(colorValue);
    final isDark = AppColors.isDark(context);
    // Jaga kontras ikon di tema gelap ketika warna pilihan cukup pekat.
    final iconColor = isDark && baseColor.computeLuminance() < 0.16
        ? Color.lerp(baseColor, Colors.white, 0.28) ?? baseColor
        : baseColor;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: iconColor.withValues(alpha: isDark ? 0.16 : 0.11),
        borderRadius: BorderRadius.circular(size * 0.30),
      ),
      alignment: Alignment.center,
      child: Icon(AppIcons.fromKey(iconKey), color: iconColor, size: iconSize),
    );
  }
}
