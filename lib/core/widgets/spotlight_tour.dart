import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';

/// Definisi satu langkah Spotlight Coach Marks untuk panduan tampilan Sakuin v3.
class SpotlightStep {
  const SpotlightStep({
    required this.targetKey,
    required this.title,
    required this.description,
    this.borderRadius = 20,
    this.highlightPadding = const EdgeInsets.all(6),
  });

  final GlobalKey targetKey;
  final String title;
  final String description;
  final double borderRadius;
  final EdgeInsets highlightPadding;
}

/// Pemicu reaktif untuk memutar ulang panduan tampilan dari layar Pengaturan.
final replayTourTriggerProvider = StateProvider<int>((ref) => 0);

/// Kumpulan GlobalKey target untuk 6 langkah Spotlight Tour Sakuin v3.
/// Disediakan per-ProviderScope lewat [tourKeysProvider] agar aman dari duplikasi
/// GlobalKey saat widget test atau rebuild penuh.
class TourKeys {
  TourKeys();

  final GlobalKey heroBalanceKey = GlobalKey(debugLabel: 'tour_hero_balance');
  final GlobalKey quickActionsKey = GlobalKey(debugLabel: 'tour_quick_actions');
  final GlobalKey safeToSpendKey = GlobalKey(debugLabel: 'tour_safe_to_spend');
  final GlobalKey centerAddKey = GlobalKey(debugLabel: 'tour_center_add');
  final GlobalKey bottomNavTabsKey = GlobalKey(
    debugLabel: 'tour_bottom_nav_tabs',
  );
  final GlobalKey menuHubKey = GlobalKey(debugLabel: 'tour_menu_hub');
}

/// Provider [TourKeys] yang selalu membuat instance baru untuk setiap [ProviderScope].
final tourKeysProvider = Provider<TourKeys>((ref) => TourKeys());

/// Menampilkan overlay Spotlight Coach Marks bergaya Neobank Modern (tanpa dependensi luar).
///
/// Menyorot target setiap langkah dengan lubang scrim gelap + border 2px Hijau Tenang,
/// menggulir target ke area terlihat bila berada di dalam Scrollable, dan menampilkan
/// kartu tooltip yang otomatis memposisikan diri di atas/bawah target tanpa overflow.
Future<void> showSpotlightTour(
  BuildContext context, {
  required List<SpotlightStep> steps,
  VoidCallback? onFinish,
}) async {
  if (steps.isEmpty || !context.mounted) {
    onFinish?.call();
    return;
  }

  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) {
    onFinish?.call();
    return;
  }

  final completer = Completer<void>();
  late final OverlayEntry entry;

  void finish() {
    if (entry.mounted) {
      entry.remove();
    }
    if (!completer.isCompleted) {
      onFinish?.call();
      completer.complete();
    }
  }

  entry = OverlayEntry(
    builder: (overlayContext) => _SpotlightTourOverlay(
      steps: steps,
      onComplete: finish,
      onUnexpectedDispose: () {
        if (!completer.isCompleted) {
          completer.complete();
        }
      },
    ),
  );

  overlay.insert(entry);
  return completer.future;
}

class _SpotlightTourOverlay extends StatefulWidget {
  const _SpotlightTourOverlay({
    required this.steps,
    required this.onComplete,
    required this.onUnexpectedDispose,
  });

  final List<SpotlightStep> steps;
  final VoidCallback onComplete;
  final VoidCallback onUnexpectedDispose;

  @override
  State<_SpotlightTourOverlay> createState() => _SpotlightTourOverlayState();
}

class _SpotlightTourOverlayState extends State<_SpotlightTourOverlay> {
  int _currentIndex = 0;
  Rect? _targetRect;
  bool _closing = false;
  int _resolveToken = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _resolveStep(0);
      }
    });
  }

  @override
  void dispose() {
    if (!_closing) {
      widget.onUnexpectedDispose();
    }
    super.dispose();
  }

  void _finishTour() {
    if (_closing) return;
    _closing = true;
    widget.onComplete();
  }

  void _nextStep() {
    if (_closing) return;
    if (_currentIndex + 1 >= widget.steps.length) {
      _finishTour();
    } else {
      _resolveStep(_currentIndex + 1);
    }
  }

  Future<void> _resolveStep(int startIndex) async {
    final token = ++_resolveToken;

    for (var idx = startIndex; idx < widget.steps.length; idx++) {
      if (!mounted || _closing || token != _resolveToken) return;

      final step = widget.steps[idx];
      final targetContext = step.targetKey.currentContext;
      if (targetContext == null || !targetContext.mounted) {
        continue;
      }

      Rect? rect = _measureTargetRect(targetContext, step.highlightPadding);
      if (rect == null) {
        continue;
      }

      // Jika target berada di dalam Scrollable dan belum sepenuhnya nyaman di layar,
      // gulir dulu agar sorotan tidak terpotong tepi atas/bawah.
      final scrollable = Scrollable.maybeOf(targetContext);
      if (scrollable != null && !_isComfortablyVisible(rect)) {
        try {
          await Scrollable.ensureVisible(
            targetContext,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: 0.32,
          );
        } catch (_) {
          // Abaikan jika Scrollable tidak mendukung ensureVisible.
        }
        if (!mounted || _closing || token != _resolveToken) return;
        await _waitForNextFrame();
        if (!mounted || _closing || token != _resolveToken) return;

        final freshContext = step.targetKey.currentContext;
        if (freshContext == null || !freshContext.mounted) {
          continue;
        }
        rect = _measureTargetRect(freshContext, step.highlightPadding);
        if (rect == null) {
          continue;
        }
      }

      if (!mounted || _closing || token != _resolveToken) return;
      setState(() {
        _currentIndex = idx;
        _targetRect = rect;
      });
      return;
    }

    // Tidak ada lagi langkah dengan target terpasang -> tutup tur dengan aman.
    if (mounted && !_closing && token == _resolveToken) {
      _finishTour();
    }
  }

  Future<void> _waitForNextFrame() {
    final completer = Completer<void>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!completer.isCompleted) {
        completer.complete();
      }
    });
    return completer.future;
  }

  bool _isComfortablyVisible(Rect rect) {
    final mq = MediaQuery.of(context);
    final topBound = mq.padding.top + 16;
    final bottomBound = mq.size.height - mq.padding.bottom - 16;
    return rect.top >= topBound && rect.bottom <= bottomBound;
  }

  Rect? _measureTargetRect(BuildContext targetContext, EdgeInsets padding) {
    final renderObj = targetContext.findRenderObject();
    final overlayRenderObj = context.findRenderObject();
    if (renderObj is! RenderBox || !renderObj.hasSize || !renderObj.attached) {
      return null;
    }
    if (overlayRenderObj is! RenderBox ||
        !overlayRenderObj.hasSize ||
        !overlayRenderObj.attached) {
      return null;
    }

    final topLeft = renderObj.localToGlobal(
      Offset.zero,
      ancestor: overlayRenderObj,
    );
    final raw = Rect.fromLTWH(
      topLeft.dx - padding.left,
      topLeft.dy - padding.top,
      renderObj.size.width + padding.horizontal,
      renderObj.size.height + padding.vertical,
    );

    final bounds = Offset.zero & overlayRenderObj.size;
    final left = raw.left.clamp(bounds.left + 2, bounds.right - 2);
    final top = raw.top.clamp(bounds.top + 2, bounds.bottom - 2);
    final right = raw.right.clamp(left + 8, bounds.right - 2);
    final bottom = raw.bottom.clamp(top + 8, bounds.bottom - 2);
    return Rect.fromLTRB(left, top, right, bottom);
  }

  @override
  Widget build(BuildContext context) {
    final rect = _targetRect;
    if (rect == null) {
      return const SizedBox.shrink();
    }

    final step = widget.steps[_currentIndex];
    final mq = MediaQuery.of(context);
    final screenSize = mq.size;
    final safeTop = mq.padding.top + 12;
    final safeBottom = mq.padding.bottom + 12;
    const gap = 14.0;

    final spaceAbove = math.max(0.0, rect.top - safeTop - gap);
    final spaceBelow = math.max(
      0.0,
      screenSize.height - safeBottom - rect.bottom - gap,
    );
    final placeBelow = spaceBelow >= 196 || spaceBelow >= spaceAbove;
    final maxCardHeight = math.max(120.0, placeBelow ? spaceBelow : spaceAbove);

    final accent = AppColors.accent(context);
    final isLast = _currentIndex >= widget.steps.length - 1;

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          // Scrim gelap dengan lubang cutout + border 2px Hijau Tenang
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) {
                if (rect.contains(details.localPosition)) {
                  _nextStep();
                }
              },
              child: CustomPaint(
                painter: _SpotlightScrimPainter(
                  targetRect: rect,
                  borderRadius: step.borderRadius,
                  borderColor: accent,
                ),
              ),
            ),
          ),

          // Area sentuh eksplisit pada target cutout agar mudah diuji dan responsif
          Positioned.fromRect(
            rect: rect,
            child: Semantics(
              button: true,
              label: '${step.title}. Ketuk untuk lanjut',
              child: GestureDetector(
                key: const ValueKey('spotlight_target_cutout'),
                behavior: HitTestBehavior.translucent,
                onTap: _nextStep,
                child: const SizedBox.expand(),
              ),
            ),
          ),

          // Kartu tooltip Neobank yang ter-clamp rapi dalam SafeArea
          Positioned(
            left: 16,
            right: 16,
            top: placeBelow ? rect.bottom + gap : null,
            bottom: placeBelow ? null : screenSize.height - rect.top + gap,
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 360,
                  maxHeight: maxCardHeight,
                ),
                child: _SpotlightTooltipCard(
                  stepIndex: _currentIndex,
                  totalSteps: widget.steps.length,
                  title: step.title,
                  description: step.description,
                  isLast: isLast,
                  onSkip: _finishTour,
                  onNext: _nextStep,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SpotlightTooltipCard extends StatelessWidget {
  const _SpotlightTooltipCard({
    required this.stepIndex,
    required this.totalSteps,
    required this.title,
    required this.description,
    required this.isLast,
    required this.onSkip,
    required this.onNext,
  });

  final int stepIndex;
  final int totalSteps;
  final String title;
  final String description;
  final bool isLast;
  final VoidCallback onSkip;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final accent = AppColors.accent(context);
    final muted = AppColors.textMuted(context);
    final dotInactive = AppColors.surfaceElevated(context);

    return NeobankCard(
      padding: const EdgeInsets.all(20),
      radius: 20,
      borderColor: AppColors.borderStrong(context),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < totalSteps; i++) ...[
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOutCubic,
                          width: i == stepIndex ? 18 : 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: i == stepIndex ? accent : dotInactive,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        if (i < totalSteps - 1) const SizedBox(width: 5),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${stepIndex + 1} / $totalSteps',
                  style: tt.labelMedium?.copyWith(
                    color: muted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: tt.titleMedium?.copyWith(
                color: AppColors.textPrimary(context),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              description,
              style: tt.bodyMedium?.copyWith(color: muted, height: 1.45),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                TextButton(
                  onPressed: onSkip,
                  style: TextButton.styleFrom(
                    foregroundColor: muted,
                    minimumSize: const Size(48, 40),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                  child: const Text('Lewati'),
                ),
                const Spacer(),
                FilledButton(
                  onPressed: onNext,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(100, 42),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 10,
                    ),
                  ),
                  child: Text(isLast ? 'Selesai' : 'Lanjut'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SpotlightScrimPainter extends CustomPainter {
  const _SpotlightScrimPainter({
    required this.targetRect,
    required this.borderRadius,
    required this.borderColor,
  });

  final Rect targetRect;
  final double borderRadius;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final fullScreenPath = Path()..addRect(Offset.zero & size);
    final rrect = RRect.fromRectAndRadius(
      targetRect,
      Radius.circular(borderRadius),
    );
    final cutoutPath = Path()..addRRect(rrect);

    final scrimPath = Path.combine(
      PathOperation.difference,
      fullScreenPath,
      cutoutPath,
    );

    final scrimPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.72)
      ..style = PaintingStyle.fill;
    canvas.drawPath(scrimPath, scrimPaint);

    final borderPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawRRect(rrect, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _SpotlightScrimPainter oldDelegate) {
    return oldDelegate.targetRect != targetRect ||
        oldDelegate.borderRadius != borderRadius ||
        oldDelegate.borderColor != borderColor;
  }
}
