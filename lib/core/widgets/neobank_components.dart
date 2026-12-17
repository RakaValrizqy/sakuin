import 'package:flutter/material.dart';
import 'package:sakuin/core/constants/app_colors.dart';

/// Kartu permukaan datar bergaya Neobank Modern dengan hairline border halus.
class NeobankCard extends StatelessWidget {
  const NeobankCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.color,
    this.borderColor,
    this.onTap,
    this.onLongPress,
    this.radius = 20,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final Color? color;
  final Color? borderColor;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final bg = color ?? AppColors.surface(context);
    final border = borderColor ?? AppColors.border(context);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: border, width: 1),
    );

    Widget content = Padding(padding: padding, child: child);
    if (onTap != null || onLongPress != null) {
      content = InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(radius),
        child: content,
      );
    }

    final card = Material(
      color: bg,
      surfaceTintColor: Colors.transparent,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: content,
    );

    if (margin != null) {
      return Padding(padding: margin!, child: card);
    }
    return card;
  }
}

/// Membungkus daftar item dalam satu kartu dengan garis pemisah hairline 1px
/// agar menghindari kartu bertumpuk yang ramai.
class NeobankGroupedCard extends StatelessWidget {
  const NeobankGroupedCard({
    super.key,
    required this.children,
    this.padding = EdgeInsets.zero,
    this.margin,
    this.color,
    this.borderColor,
    this.radius = 20,
    this.dividerIndent = 16,
    this.dividerEndIndent = 16,
    this.showDividers = true,
  });

  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final Color? color;
  final Color? borderColor;
  final double radius;
  final double dividerIndent;
  final double dividerEndIndent;
  final bool showDividers;

  @override
  Widget build(BuildContext context) {
    final dividerColor = AppColors.border(context);
    final items = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      items.add(children[i]);
      if (showDividers && i < children.length - 1) {
        items.add(
          Divider(
            height: 1,
            thickness: 1,
            indent: dividerIndent,
            endIndent: dividerEndIndent,
            color: dividerColor,
          ),
        );
      }
    }

    return NeobankCard(
      padding: padding,
      margin: margin,
      color: color,
      borderColor: borderColor,
      radius: radius,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: items,
      ),
    );
  }
}

/// Header bagian dengan ritme spasi lega (lebih jauh dari blok atas, dekat ke kontennya).
class NeobankSectionHeader extends StatelessWidget {
  const NeobankSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailingLabel,
    this.onTrailingTap,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(4, 24, 4, 12),
  });

  final String title;
  final String? subtitle;
  final String? trailingLabel;
  final VoidCallback? onTrailingTap;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final accent = AppColors.accent(context);
    final muted = AppColors.textMuted(context);

    Widget? trailingWidget = trailing;
    if (trailingWidget == null && trailingLabel != null) {
      trailingWidget = InkWell(
        onTap: onTrailingTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                trailingLabel!,
                style: tt.labelMedium?.copyWith(
                  color: onTrailingTap != null ? accent : muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (onTrailingTap != null) ...[
                const SizedBox(width: 2),
                Icon(Icons.chevron_right_rounded, size: 16, color: accent),
              ],
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: tt.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: tt.bodySmall?.copyWith(color: muted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          if (trailingWidget != null) ...[
            const SizedBox(width: 12),
            trailingWidget,
          ],
        ],
      ),
    );
  }
}

/// Tombol aksi cepat melingkar (44–48px) dengan label tenang dan opsional badge dot/angka.
class NeobankQuickAction extends StatelessWidget {
  const NeobankQuickAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.accent = false,
    this.iconColor,
    this.backgroundColor,
    this.badgeCount,
    this.showBadgeDot = false,
    this.size = 48,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool accent;
  final Color? iconColor;
  final Color? backgroundColor;
  final int? badgeCount;
  final bool showBadgeDot;
  final double size;

  @override
  Widget build(BuildContext context) {
    final accentColor = AppColors.accent(context);
    final bg =
        backgroundColor ??
        (accent
            ? AppColors.accentSoft(context)
            : AppColors.surfaceSubtle(context));
    final fg =
        iconColor ?? (accent ? accentColor : AppColors.textPrimary(context));
    final borderColor = accent
        ? accentColor.withValues(alpha: AppColors.isDark(context) ? 0.24 : 0.16)
        : AppColors.border(context);
    final hasCount = badgeCount != null && badgeCount! > 0;
    final canvas = AppColors.canvas(context);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    color: bg,
                    shape: BoxShape.circle,
                    border: Border.all(color: borderColor, width: 1),
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 22, color: fg),
                ),
                if (hasCount)
                  Positioned(
                    right: -2,
                    top: -2,
                    child: Container(
                      constraints: const BoxConstraints(
                        minWidth: 18,
                        minHeight: 18,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: accentColor,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: canvas, width: 1.5),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        badgeCount! > 99 ? '99+' : '$badgeCount',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: AppColors.onAccent(context),
                          height: 1.1,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  )
                else if (showBadgeDot)
                  Positioned(
                    right: 1,
                    top: 1,
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: accentColor,
                        shape: BoxShape.circle,
                        border: Border.all(color: canvas, width: 1.5),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: AppColors.textMuted(context),
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Progress bar tipis berbentuk pill (default 6px) dengan track netral tenang.
class NeobankProgressBar extends StatelessWidget {
  const NeobankProgressBar({
    super.key,
    required this.value,
    this.color,
    this.trackColor,
    this.height = 6,
    this.animate = true,
  });

  final double value;
  final Color? color;
  final Color? trackColor;
  final double height;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final clamped = value.clamp(0.0, 1.0);
    final fillColor = color ?? AppColors.accent(context);
    final bgColor = trackColor ?? AppColors.surfaceSubtle(context);
    final radius = BorderRadius.circular(height);

    return ClipRRect(
      borderRadius: radius,
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(color: bgColor),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: animate
                ? AnimatedFractionallySizedBox(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    widthFactor: clamped,
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: fillColor,
                        borderRadius: radius,
                      ),
                    ),
                  )
                : FractionallySizedBox(
                    widthFactor: clamped,
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: fillColor,
                        borderRadius: radius,
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Pill status ringkas dengan tint lembut, tanpa border keras maupun emoji.
class NeobankStatusPill extends StatelessWidget {
  const NeobankStatusPill({
    super.key,
    required this.label,
    this.color,
    this.backgroundColor,
    this.icon,
    this.showDot = false,
  });

  final String label;
  final Color? color;
  final Color? backgroundColor;
  final IconData? icon;
  final bool showDot;

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final fg = color ?? AppColors.accent(context);
    final bg = backgroundColor ?? fg.withValues(alpha: isDark ? 0.14 : 0.10);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showDot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
          ] else if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: fg,
                height: 1.2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Header standar untuk modal bottom sheet agar konsisten di seluruh aplikasi.
class NeobankSheetHeader extends StatelessWidget {
  const NeobankSheetHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.showCloseButton = true,
    this.onClose,
    this.showDivider = false,
    this.padding = const EdgeInsets.fromLTRB(20, 4, 16, 16),
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool showCloseButton;
  final VoidCallback? onClose;
  final bool showDivider;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: padding,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: tt.titleLarge,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        subtitle!,
                        style: tt.bodySmall?.copyWith(color: muted),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing!,
              ] else if (showCloseButton) ...[
                const SizedBox(width: 8),
                Material(
                  color: AppColors.surfaceSubtle(context),
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onClose ?? () => Navigator.of(context).maybePop(),
                    child: SizedBox(
                      width: 36,
                      height: 36,
                      child: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: AppColors.textMuted(context),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (showDivider)
          Divider(height: 1, thickness: 1, color: AppColors.border(context)),
      ],
    );
  }
}
