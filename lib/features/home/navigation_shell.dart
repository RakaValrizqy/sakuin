import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/services/auto_backup_service.dart';
import 'package:sakuin/core/services/home_widget_service.dart';
import 'package:sakuin/core/services/notification_capture_service.dart';
import 'package:sakuin/core/services/notification_service.dart';
import 'package:sakuin/core/services/qris_sync_service.dart';
import 'package:sakuin/core/services/receipt_scanner_service.dart';
import 'package:sakuin/core/services/security_service.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/services/update_service.dart';
import 'package:sakuin/core/utils/haptics.dart';
import 'package:sakuin/core/widgets/spotlight_tour.dart';
import 'package:sakuin/features/home/home_screen.dart';
import 'package:sakuin/features/receipt/receipt_scanner_screen.dart';
import 'package:sakuin/features/recurring/recurring_service.dart';
import 'package:sakuin/features/report/report_screen.dart';
import 'package:sakuin/features/settings/more_screen.dart';
import 'package:sakuin/features/settings/update_sheet.dart';
import 'package:sakuin/features/transaction/transaction_form_sheet.dart';
import 'package:sakuin/features/transaction/transaction_list_screen.dart';
import 'package:sakuin/features/wallet/wallet_list_screen.dart';

/// Indeks tab utama untuk NavigationShell (Nav Opsi A: 4 Tab + Tombol Tengah `+`).
class NavTab {
  NavTab._();

  static const int home = 0;
  static const int transactions = 1;
  static const int wallets = 2;
  static const int report = 3;
}

/// Provider indeks tab aktif agar layar mana pun dapat berpindah tab secara langsung.
final navigationIndexProvider = StateProvider<int>((ref) => NavTab.home);

/// Membuka hub Menu & Fitur (`MoreScreen`) dengan transisi standar.
Future<void> openMoreHub(BuildContext context) {
  return Navigator.of(context)
      .push<void>(MaterialPageRoute<void>(builder: (_) => const MoreScreen()));
}

class NavigationShell extends ConsumerStatefulWidget {
  const NavigationShell({super.key});

  @override
  ConsumerState<NavigationShell> createState() => _NavigationShellState();
}

class _NavigationShellState extends ConsumerState<NavigationShell>
    with WidgetsBindingObserver {
  bool _postFrameInitialized = false;
  StreamSubscription<String>? _sharedImageSub;
  StreamSubscription<String>? _widgetActionSub;

  static const _screens = <Widget>[
    HomeScreen(),
    TransactionListScreen(embeddedInTab: true),
    WalletListScreen(),
    ReportScreen(),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Cold start <= 1 detik: jalankan inisialisasi notifikasi, FLAG_SECURE, recurring,
    // QRIS Gmail sync, Share Intent gambar struk, dan cek update secara lazy setelah frame pertama.
    WidgetsBinding.instance.addPostFrameCallback((_) => _runPostFirstFrame());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sharedImageSub?.cancel();
    _widgetActionSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref
          .read(notificationCaptureServiceProvider)
          .importCapturedNotifications();
    }
  }

  void _openSharedReceiptImage(String path) {
    if (!mounted || path.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReceiptScannerScreen(initialImagePath: path),
      ),
    );
  }

  void _handleWidgetAction(String action) {
    if (!mounted) return;
    if (action == 'quick_add') {
      showTransactionFormSheet(context);
    }
  }

  Future<void> _runPostFirstFrame() async {
    if (_postFrameInitialized) return;
    _postFrameInitialized = true;

    final receiptSvc = ref.read(receiptScannerServiceProvider);
    _sharedImageSub = receiptSvc.sharedImageStream.listen(
      _openSharedReceiptImage,
    );
    final pendingShared = await receiptSvc.consumePendingSharedImage();
    if (pendingShared != null && pendingShared.isNotEmpty) {
      _openSharedReceiptImage(pendingShared);
    }

    final widgetSvc = ref.read(homeWidgetServiceProvider);
    _widgetActionSub = widgetSvc.actionStream.listen(_handleWidgetAction);
    final pendingWidgetAction = await widgetSvc.consumePendingWidgetAction();
    if (pendingWidgetAction != null && pendingWidgetAction.isNotEmpty) {
      _handleWidgetAction(pendingWidgetAction);
    }

    final settings = await ref.read(settingsProvider.notifier).ensureLoaded();
    if (settings.secureScreen) {
      await ref.read(securityServiceProvider).setSecureScreenFlag(true);
    }
    await ref.read(notificationServiceProvider).init();
    await ref.read(recurringServiceProvider).processDueRules();

    final updater = ref.read(updateServiceProvider);
    await updater.cleanupOldApks();
    await updater.syncBackgroundUpdateWorker(enabled: settings.autoCheckUpdate);

    final qrisSvc = ref.read(qrisSyncServiceProvider);
    final qrisCfg = await qrisSvc.loadConfig();
    if (qrisCfg.isConfigured && qrisCfg.autoSyncOnOpen) {
      qrisSvc.syncNow();
    }
    await ref
        .read(notificationCaptureServiceProvider)
        .importCapturedNotifications();
    await ref.read(autoBackupServiceProvider).runIfDue();

    if (settings.autoCheckUpdate) {
      final result = await updater.checkForUpdate();
      final update = result.availableUpdate;
      if (mounted &&
          update != null &&
          update.tagName != settings.skippedUpdateTag) {
        await showUpdateAvailableSheet(
          context,
          currentVersion: result.currentVersion,
          update: update,
        );
      }
    }
  }

  void _selectTab(int idx, bool haptics) {
    AppHaptics.selection(haptics);
    ref.read(navigationIndexProvider.notifier).state = idx;
  }

  void _openQuickAdd(bool haptics) {
    AppHaptics.light(haptics);
    showTransactionFormSheet(context);
  }

  @override
  Widget build(BuildContext context) {
    final haptics = ref.watch(settingsProvider.select((s) => s.hapticsEnabled));
    final tabIndex = ref.watch(navigationIndexProvider).clamp(0, 3);
    final tourKeys = ref.watch(tourKeysProvider);

    return Scaffold(
      body: IndexedStack(index: tabIndex, children: _screens),
      bottomNavigationBar: _NeobankBottomBar(
        barKey: tourKeys.bottomNavTabsKey,
        centerAddKey: tourKeys.centerAddKey,
        currentIndex: tabIndex,
        onSelectTab: (idx) => _selectTab(idx, haptics),
        onAddTap: () => _openQuickAdd(haptics),
      ),
    );
  }
}

class _NeobankBottomBar extends StatelessWidget {
  const _NeobankBottomBar({
    required this.barKey,
    required this.centerAddKey,
    required this.currentIndex,
    required this.onSelectTab,
    required this.onAddTap,
  });

  final GlobalKey barKey;
  final GlobalKey centerAddKey;
  final int currentIndex;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onAddTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: barKey,
      color: AppColors.surface(context),
      surfaceTintColor: Colors.transparent,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: AppColors.border(context), width: 1),
          ),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 64,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  Expanded(
                    child: _NavTabButton(
                      label: 'Beranda',
                      icon: Icons.home_outlined,
                      selectedIcon: Icons.home_rounded,
                      selected: currentIndex == NavTab.home,
                      onTap: () => onSelectTab(NavTab.home),
                    ),
                  ),
                  Expanded(
                    child: _NavTabButton(
                      label: 'Transaksi',
                      icon: Icons.receipt_long_outlined,
                      selectedIcon: Icons.receipt_long_rounded,
                      selected: currentIndex == NavTab.transactions,
                      onTap: () => onSelectTab(NavTab.transactions),
                    ),
                  ),
                  SizedBox(
                    width: 68,
                    child: Center(
                      child: _CenterAddButton(
                        key: centerAddKey,
                        onTap: onAddTap,
                      ),
                    ),
                  ),
                  Expanded(
                    child: _NavTabButton(
                      label: 'Dompet',
                      icon: Icons.account_balance_wallet_outlined,
                      selectedIcon: Icons.account_balance_wallet_rounded,
                      selected: currentIndex == NavTab.wallets,
                      onTap: () => onSelectTab(NavTab.wallets),
                    ),
                  ),
                  Expanded(
                    child: _NavTabButton(
                      label: 'Laporan',
                      icon: Icons.bar_chart_outlined,
                      selectedIcon: Icons.bar_chart_rounded,
                      selected: currentIndex == NavTab.report,
                      onTap: () => onSelectTab(NavTab.report),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavTabButton extends StatelessWidget {
  const _NavTabButton({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accent(context);
    final muted = AppColors.textMuted(context);
    final color = selected ? accent : muted;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(selected ? selectedIcon : icon, size: 22, color: color),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: color,
                    height: 1.15,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CenterAddButton extends StatelessWidget {
  const _CenterAddButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accent(context);
    final onAccent = AppColors.onAccent(context);

    return Tooltip(
      message: 'Catat transaksi',
      child: Semantics(
        button: true,
        label: 'Catat transaksi',
        child: Material(
          color: accent,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: SizedBox(
              width: 48,
              height: 48,
              child: Icon(Icons.add_rounded, size: 26, color: onAccent),
            ),
          ),
        ),
      ),
    );
  }
}
