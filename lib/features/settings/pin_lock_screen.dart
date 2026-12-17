import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/services/security_service.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/utils/haptics.dart';

enum PinScreenMode { unlock, setup }

class PinLockScreen extends ConsumerStatefulWidget {
  const PinLockScreen({super.key, required this.mode, this.onUnlocked});

  final PinScreenMode mode;
  final VoidCallback? onUnlocked;

  @override
  ConsumerState<PinLockScreen> createState() => _PinLockScreenState();
}

class _PinLockScreenState extends ConsumerState<PinLockScreen> {
  String _entered = '';
  String? _firstPin; // dipakai saat mode setup (konfirmasi)
  String? _error;
  bool _verifying = false;

  @override
  void initState() {
    super.initState();
    if (widget.mode == PinScreenMode.unlock) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _tryBiometric());
    }
  }

  Future<void> _tryBiometric() async {
    final settings = ref.read(settingsProvider);
    if (!settings.biometricEnabled) return;
    final security = ref.read(securityServiceProvider);
    final ok = await security.authenticateBiometric();
    if (ok && mounted) {
      widget.onUnlocked?.call();
    }
  }

  void _appendDigit(String d) {
    if (_entered.length >= 6 || _verifying) return;
    AppHaptics.selection(ref.read(settingsProvider).hapticsEnabled);
    setState(() {
      _error = null;
      _entered += d;
    });

    // Untuk mode unlock, verifikasi otomatis saat 4/5/6 digit jika cocok
    if (widget.mode == PinScreenMode.unlock && _entered.length >= 4) {
      _checkUnlock(silentOnFail: _entered.length < 6);
    }
  }

  void _backspace() {
    if (_entered.isEmpty || _verifying) return;
    setState(() {
      _error = null;
      _entered = _entered.substring(0, _entered.length - 1);
    });
  }

  Future<void> _checkUnlock({required bool silentOnFail}) async {
    setState(() => _verifying = true);
    final ok = await ref.read(securityServiceProvider).verifyPin(_entered);
    if (!mounted) return;
    if (ok) {
      AppHaptics.light(ref.read(settingsProvider).hapticsEnabled);
      setState(() => _verifying = false);
      widget.onUnlocked?.call();
      return;
    }
    setState(() {
      _verifying = false;
      if (!silentOnFail) {
        _error = 'PIN salah, coba lagi';
        _entered = '';
      }
    });
  }

  Future<void> _submitSetupOrUnlock() async {
    if (_entered.length < 4) {
      setState(() => _error = 'PIN minimal 4 digit');
      return;
    }

    if (widget.mode == PinScreenMode.unlock) {
      await _checkUnlock(silentOnFail: false);
      return;
    }

    // Mode setup: 2 langkah (buat -> konfirmasi)
    if (_firstPin == null) {
      setState(() {
        _firstPin = _entered;
        _entered = '';
        _error = null;
      });
    } else {
      if (_entered != _firstPin) {
        setState(() {
          _error = 'Konfirmasi PIN tidak cocok. Ulangi dari awal.';
          _firstPin = null;
          _entered = '';
        });
        return;
      }
      await ref.read(securityServiceProvider).setPin(_entered);
      await ref.read(settingsProvider.notifier).setPinEnabled(true);
      AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);
      if (mounted) Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final accent = AppColors.accent(context);
    final surface = AppColors.surface(context);
    final border = AppColors.border(context);
    final muted = AppColors.textMuted(context);
    final errorColor = AppColors.expense(context);
    final biometricEnabled = ref.watch(
      settingsProvider.select((s) => s.biometricEnabled),
    );

    final title = widget.mode == PinScreenMode.unlock
        ? 'Masukkan PIN Sakuin'
        : (_firstPin == null ? 'Buat PIN Baru' : 'Konfirmasi PIN');
    final subtitle = widget.mode == PinScreenMode.unlock
        ? 'Masukkan 4–6 digit PIN untuk membuka aplikasi'
        : (_firstPin == null
              ? 'Pilih 4–6 digit angka yang mudah diingat'
              : 'Ketik ulang PIN yang baru dibuat');

    Widget digitButton(
      String label, {
      VoidCallback? onTap,
      IconData? icon,
      Color? iconColor,
    }) {
      return SizedBox(
        width: 72,
        height: 72,
        child: Material(
          color: surface,
          shape: CircleBorder(side: BorderSide(color: border, width: 1)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Center(
              child: icon != null
                  ? Icon(
                      icon,
                      size: 24,
                      color: iconColor ?? AppColors.textPrimary(context),
                    )
                  : Text(
                      label,
                      style: tt.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w500,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: widget.mode == PinScreenMode.setup
          ? AppBar(title: const Text('Atur Kunci PIN'))
          : null,
      body: SafeArea(
        child: Column(
          children: [
            const Spacer(),
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: AppColors.accentSoft(context),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: accent.withValues(
                    alpha: AppColors.isDark(context) ? 0.25 : 0.16,
                  ),
                ),
              ),
              alignment: Alignment.center,
              child: Icon(Icons.lock_outline_rounded, size: 28, color: accent),
            ),
            const SizedBox(height: 18),
            Text(title, style: tt.headlineSmall),
            const SizedBox(height: 6),
            Text(subtitle, style: tt.bodySmall?.copyWith(color: muted)),
            const SizedBox(height: 24),

            // Indikator titik PIN (maks 6)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < 6; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOutCubic,
                    margin: const EdgeInsets.symmetric(horizontal: 7),
                    width: i < _entered.length ? 14 : 12,
                    height: i < _entered.length ? 14 : 12,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _error != null
                          ? errorColor.withValues(alpha: 0.4)
                          : (i < _entered.length
                                ? accent
                                : AppColors.surfaceSubtle(context)),
                      border: Border.all(
                        color: _error != null
                            ? errorColor
                            : (i < _entered.length
                                  ? accent
                                  : AppColors.borderStrong(context)),
                        width: 1.5,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 22,
              child: _error != null
                  ? Text(
                      _error!,
                      style: tt.bodySmall?.copyWith(
                        color: errorColor,
                        fontWeight: FontWeight.w500,
                      ),
                    )
                  : null,
            ),
            const Spacer(),

            // Keypad angka
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 36),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      digitButton('1', onTap: () => _appendDigit('1')),
                      digitButton('2', onTap: () => _appendDigit('2')),
                      digitButton('3', onTap: () => _appendDigit('3')),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      digitButton('4', onTap: () => _appendDigit('4')),
                      digitButton('5', onTap: () => _appendDigit('5')),
                      digitButton('6', onTap: () => _appendDigit('6')),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      digitButton('7', onTap: () => _appendDigit('7')),
                      digitButton('8', onTap: () => _appendDigit('8')),
                      digitButton('9', onTap: () => _appendDigit('9')),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      if (widget.mode == PinScreenMode.unlock &&
                          biometricEnabled)
                        digitButton(
                          '',
                          icon: Icons.fingerprint_rounded,
                          iconColor: accent,
                          onTap: _tryBiometric,
                        )
                      else
                        const SizedBox(width: 72, height: 72),
                      digitButton('0', onTap: () => _appendDigit('0')),
                      digitButton(
                        '',
                        icon: Icons.backspace_outlined,
                        iconColor: muted,
                        onTap: _backspace,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _entered.length >= 4 && !_verifying
                      ? _submitSetupOrUnlock
                      : null,
                  child: Text(
                    widget.mode == PinScreenMode.unlock
                        ? 'Buka Kunci'
                        : (_firstPin == null ? 'Lanjut' : 'Simpan PIN'),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}
