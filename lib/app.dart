import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/providers/clock_provider.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/theme/app_theme.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/features/home/navigation_shell.dart';
import 'package:sakuin/features/onboarding/onboarding_screen.dart';
import 'package:sakuin/features/settings/pin_lock_screen.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

class SakuinApp extends ConsumerStatefulWidget {
  const SakuinApp({super.key});

  @override
  ConsumerState<SakuinApp> createState() => _SakuinAppState();
}

class _SakuinAppState extends ConsumerState<SakuinApp>
    with WidgetsBindingObserver {
  bool _unlocked = false;
  DateTime? _pausedAt;
  Timer? _midnightTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleMidnightTimer();
  }

  @override
  void dispose() {
    _midnightTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _syncTodayKey() {
    final freshKey = AppDateUtils.toDayKey(DateTime.now());
    final notifier = ref.read(currentDayKeyProvider.notifier);
    if (notifier.state != freshKey) {
      notifier.state = freshKey;
    }
  }

  void _scheduleMidnightTimer() {
    _midnightTimer?.cancel();
    final now = DateTime.now();
    final nextMidnight = DateTime(now.year, now.month, now.day + 1, 0, 0, 1);
    final delay = nextMidnight.difference(now);
    _midnightTimer = Timer(
      delay.isNegative ? const Duration(seconds: 1) : delay,
      () {
        if (!mounted) return;
        _syncTodayKey();
        _scheduleMidnightTimer();
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Selalu periksa pergantian hari saat aplikasi kembali dari background
      // (baik PIN aktif maupun nonaktif) agar Safe-to-Spend & ringkasan periode
      // tidak pernah nyangkut di tanggal kemarin.
      _syncTodayKey();
      _scheduleMidnightTimer();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _midnightTimer?.cancel();
    }

    final settings = ref.read(settingsProvider);
    if (!settings.pinEnabled) return;

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _pausedAt = DateTime.now();
      if (settings.autoLockSeconds == 0) {
        setState(() => _unlocked = false);
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_pausedAt != null && settings.autoLockSeconds > 0) {
        final elapsed = DateTime.now().difference(_pausedAt!).inSeconds;
        if (elapsed >= settings.autoLockSeconds) {
          setState(() => _unlocked = false);
        }
      }
      _pausedAt = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(settingsProvider.select((s) => s.themeMode));
    final pinEnabled = ref.watch(settingsProvider.select((s) => s.pinEnabled));
    final onboardingDone = ref.watch(
      settingsProvider.select((s) => s.onboardingCompleted),
    );
    final walletsAsync = ref.watch(allWalletsWithBalancesProvider);

    Widget homeWidget;
    if (pinEnabled && !_unlocked) {
      homeWidget = PinLockScreen(
        mode: PinScreenMode.unlock,
        onUnlocked: () => setState(() => _unlocked = true),
      );
    } else if (!onboardingDone &&
        walletsAsync.hasValue &&
        (walletsAsync.value?.isEmpty ?? true)) {
      homeWidget = const OnboardingScreen();
    } else {
      homeWidget = const NavigationShell();
    }

    return MaterialApp(
      title: 'Sakuin',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      locale: const Locale('id', 'ID'),
      supportedLocales: const [Locale('id', 'ID'), Locale('en', 'US')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: homeWidget,
    );
  }
}
