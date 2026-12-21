import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/providers/clock_provider.dart';
import 'package:sakuin/core/services/auto_backup_service.dart';
import 'package:sakuin/core/services/qris_sync_service.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/haptics.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/core/widgets/spotlight_tour.dart';
import 'package:sakuin/features/debt/debt_list_screen.dart';
import 'package:sakuin/features/debt/debt_providers.dart';
import 'package:sakuin/features/home/navigation_shell.dart';
import 'package:sakuin/features/home/quick_natural_input_card.dart';
import 'package:sakuin/features/home/safe_to_spend_card.dart';
import 'package:sakuin/features/qris/qris_inbox_screen.dart';
import 'package:sakuin/features/receipt/receipt_scanner_screen.dart';
import 'package:sakuin/features/recurring/recurring_service.dart';
import 'package:sakuin/features/settings/backup_screen.dart';
import 'package:sakuin/features/template/template_apply_sheet.dart';
import 'package:sakuin/features/template/template_list_screen.dart';
import 'package:sakuin/features/template/template_providers.dart';
import 'package:sakuin/features/transaction/split_transaction_sheet.dart';
import 'package:sakuin/features/transaction/transaction_form_sheet.dart';
import 'package:sakuin/features/transaction/transaction_providers.dart';
import 'package:sakuin/features/transaction/widgets/transaction_tile.dart';
import 'package:sakuin/features/trust/trust_list_screen.dart';
import 'package:sakuin/features/trust/trust_providers.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

final currentPeriodSummaryProvider = StreamProvider<PeriodSummary>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final startDay = ref.watch(settingsProvider.select((s) => s.periodStartDay));
  final todayKey = ref.watch(currentDayKeyProvider);
  final period = AppDateUtils.periodForDate(
    AppDateUtils.fromDayKey(todayKey),
    startDay,
  );
  return db.watchPeriodSummary(period.startDayKey, period.endDayKey);
});

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  bool _tourRunning = false;
  bool _autoTourChecked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeStartAutoTour());
  }

  Future<void> _maybeStartAutoTour() async {
    if (_autoTourChecked || !mounted) return;
    _autoTourChecked = true;
    final settings = await ref.read(settingsProvider.notifier).ensureLoaded();
    if (!mounted || settings.v3TourSeen || _tourRunning) return;
    if (ref.read(navigationIndexProvider) != NavTab.home) return;
    await _startSpotlightTour();
  }

  Future<void> _startSpotlightTour() async {
    if (!mounted || _tourRunning) return;
    _tourRunning = true;
    final tourKeys = ref.read(tourKeysProvider);
    final steps = <SpotlightStep>[
      SpotlightStep(
        targetKey: tourKeys.heroBalanceKey,
        title: 'Saldo Pribadi',
        description: 'Lihat saldo pribadi bersih, arus kas bulan ini, dan ringkasan Dana Titipan di satu kartu.',
        borderRadius: 20,
        highlightPadding: const EdgeInsets.all(4),
      ),
      SpotlightStep(
        targetKey: tourKeys.quickActionsKey,
        title: '4 Aksi Cepat',
        description: 'Akses instan ke Catat Cepat, Scan Struk, Antrean QRIS/Notif, dan Hutang-Piutang.',
        borderRadius: 18,
        highlightPadding: const EdgeInsets.all(6),
      ),
      SpotlightStep(
        targetKey: tourKeys.safeToSpendKey,
        title: 'Aman Dipakai Hari Ini',
        description:
            'Pantau jatah harian otomatis yang dihitung dari Pos Uang Harian.',
        borderRadius: 20,
        highlightPadding: const EdgeInsets.all(4),
      ),
      SpotlightStep(
        targetKey: tourKeys.centerAddKey,
        title: 'Catat Transaksi (+)',
        description: 'Ketuk tombol ini dari halaman mana saja untuk mencatat pengeluaran, pemasukan, transfer, atau paket transaksi.',
        borderRadius: 28,
        highlightPadding: const EdgeInsets.all(6),
      ),
      SpotlightStep(
        targetKey: tourKeys.bottomNavTabsKey,
        title: 'Navigasi Utama',
        description: 'Pindah cepat antara Beranda, riwayat Transaksi, Kantong Dompet & Pos, dan Laporan bulanan.',
        borderRadius: 16,
        highlightPadding: const EdgeInsets.all(2),
      ),
      SpotlightStep(
        targetKey: tourKeys.menuHubKey,
        title: 'Menu & Fitur Lengkap',
        description: 'Buka hub Dana Titipan, Paket Transaksi, Auto-Catat, Analitik Harga, Anggaran, & Pengaturan.',
        borderRadius: 16,
        highlightPadding: const EdgeInsets.all(4),
      ),
    ];

    try {
      await showSpotlightTour(
        context,
        steps: steps,
        onFinish: () {
          if (mounted) {
            ref.read(settingsProvider.notifier).setV3TourSeen(true);
          }
        },
      );
    } finally {
      _tourRunning = false;
    }
  }

  Future<void> _onQuickItemTap(
    BuildContext context,
    WidgetRef ref,
    ItemMemoryData item,
  ) async {
    final settings = ref.read(settingsProvider);
    AppHaptics.selection(settings.hapticsEnabled);

    if (settings.quickSaveMode) {
      final actions = ref.read(transactionActionsProvider);
      final saved = await actions.quickSaveItem(item);
      if (saved != null && context.mounted) {
        AppHaptics.medium(settings.hapticsEnabled);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                'Tersimpan: ${item.displayName} (${CurrencyFormatter.format(item.lastAmount)})',
              ),
              action: SnackBarAction(
                label: 'Urungkan',
                onPressed: () => actions.deleteTransaction(saved),
              ),
            ),
          );
      }
    } else {
      await showTransactionFormSheet(context, prefillItem: item);
    }
  }

  Future<void> _deleteWithUndo(
    BuildContext context,
    WidgetRef ref,
    Transaction tx,
  ) async {
    final actions = ref.read(transactionActionsProvider);
    AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);
    await actions.deleteTransaction(tx);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('Transaksi dihapus'),
          action: SnackBarAction(
            label: 'Urungkan',
            onPressed: () => actions.undoDelete([tx]),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(replayTourTriggerProvider, (previous, next) {
      if (next > (previous ?? 0)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _startSpotlightTour();
        });
      }
    });

    final tourKeys = ref.watch(tourKeysProvider);
    final totalBalance = ref.watch(totalBalanceProvider);
    final totalTrustBalance = ref.watch(totalTrustBalanceProvider);
    final openTrustFunds = ref.watch(openTrustFundsProvider);
    final allPockets =
        ref.watch(allActivePocketsProvider).valueOrNull ?? const [];
    final summary =
        ref.watch(currentPeriodSummaryProvider).valueOrNull ??
        const PeriodSummary(income: 0, expense: 0);
    final quickItems = ref.watch(quickItemsProvider).valueOrNull ?? const [];
    final templates =
        ref.watch(transactionTemplatesProvider).valueOrNull ?? const [];
    final recentTxs =
        ref.watch(recentTransactionsProvider).valueOrNull ?? const [];
    final debtTotals = ref.watch(debtTotalsProvider);
    final pendingRecurring = ref.watch(pendingRecurringRulesProvider);
    final pendingQris =
        ref.watch(pendingQrisDraftsProvider).valueOrNull ?? const [];

    final hideBalances = ref.watch(
      settingsProvider.select((s) => s.hideBalances),
    );
    final startDay = ref.watch(
      settingsProvider.select((s) => s.periodStartDay),
    );
    final quickSaveMode = ref.watch(
      settingsProvider.select((s) => s.quickSaveMode),
    );
    final hapticsEnabled = ref.watch(
      settingsProvider.select((s) => s.hapticsEnabled),
    );
    final todayKey = ref.watch(currentDayKeyProvider);
    final period = AppDateUtils.periodForDate(
      AppDateUtils.fromDayKey(todayKey),
      startDay,
    );

    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);
    final hasActiveDebt =
        debtTotals.iOweTotal > 0 || debtTotals.theyOweTotal > 0;
    final hubBadgeCount = pendingQris.length;
    final hasActiveTrust = openTrustFunds.isNotEmpty || totalTrustBalance != 0;

    void switchToTransactionsTab() {
      AppHaptics.selection(hapticsEnabled);
      ref.read(navigationIndexProvider.notifier).state = NavTab.transactions;
    }

    void switchToWalletsTab() {
      AppHaptics.selection(hapticsEnabled);
      ref.read(navigationIndexProvider.notifier).state = NavTab.wallets;
    }

    void openDebts() {
      AppHaptics.selection(hapticsEnabled);
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const DebtListScreen()));
    }

    void openTrustScreen() {
      AppHaptics.selection(hapticsEnabled);
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const TrustListScreen()));
    }

    final totalPocketBalance = allPockets.fold<int>(
      0,
      (sum, p) => sum + (p.balance > 0 ? p.balance : 0),
    );

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Sakuin',
              style: tt.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
                letterSpacing: -0.3,
              ),
            ),
            Text(period.label, style: tt.bodySmall?.copyWith(color: muted)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: hideBalances ? 'Tampilkan saldo' : 'Sembunyikan saldo',
            icon: Icon(
              hideBalances
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
              size: 22,
              color: muted,
            ),
            onPressed: () {
              AppHaptics.selection(hapticsEnabled);
              ref
                  .read(settingsProvider.notifier)
                  .setHideBalances(!hideBalances);
            },
          ),
          _HubMenuButton(
            key: tourKeys.menuHubKey,
            badgeCount: hubBadgeCount,
            onPressed: () {
              AppHaptics.selection(hapticsEnabled);
              openMoreHub(context);
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          // 1. Hero Balance Card (1 kartu tenang + Dana Titipan inline jika aktif)
          _HeroBalanceCard(
            key: tourKeys.heroBalanceKey,
            totalBalance: totalBalance,
            trustBalance: totalTrustBalance,
            hasActiveTrust: hasActiveTrust,
            openTrustCount: openTrustFunds.length,
            income: summary.income,
            expense: summary.expense,
            hideBalances: hideBalances,
            periodLabel: period.label,
            onTrustTap: openTrustScreen,
          ),
          const SizedBox(height: 20),

          // 2. 4 Circular Quick Actions
          Row(
            key: tourKeys.quickActionsKey,
            children: [
              Expanded(
                child: NeobankQuickAction(
                  icon: Icons.bolt_rounded,
                  label: 'Catat Cepat',
                  accent: true,
                  onTap: () {
                    AppHaptics.selection(hapticsEnabled);
                    showQuickNaturalInputSheet(context);
                  },
                ),
              ),
              Expanded(
                child: NeobankQuickAction(
                  icon: Icons.document_scanner_outlined,
                  label: 'Scan Struk',
                  onTap: () {
                    AppHaptics.selection(hapticsEnabled);
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const ReceiptScannerScreen(),
                      ),
                    );
                  },
                ),
              ),
              Expanded(
                child: NeobankQuickAction(
                  icon: Icons.qr_code_2_rounded,
                  label: 'QRIS',
                  badgeCount: pendingQris.isNotEmpty
                      ? pendingQris.length
                      : null,
                  onTap: () {
                    AppHaptics.selection(hapticsEnabled);
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const QrisInboxScreen(),
                      ),
                    );
                  },
                ),
              ),
              Expanded(
                child: NeobankQuickAction(
                  icon: Icons.handshake_outlined,
                  label: 'Hutang',
                  showBadgeDot: hasActiveDebt,
                  onTap: openDebts,
                ),
              ),
            ],
          ),

          // 2b. Pengingat Halus Backup & Transaksi Berulang Jatuh Tempo
          const _BackupOverdueBanner(),
          if (pendingRecurring.isNotEmpty) ...[
            const SizedBox(height: 16),
            NeobankGroupedCard(
              children: [
                for (final rule in pendingRecurring.take(2))
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.event_repeat_rounded,
                          size: 18,
                          color: muted,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                rule.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: tt.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Jatuh tempo · ${CurrencyFormatter.format(rule.amount)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: tt.bodySmall?.copyWith(
                                  color: muted,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: () => ref
                              .read(recurringServiceProvider)
                              .skipRuleOccurrence(rule),
                          child: const Text('Lewati'),
                        ),
                        FilledButton.tonal(
                          onPressed: () => ref
                              .read(recurringServiceProvider)
                              .confirmRuleNow(rule),
                          child: const Text('Catat'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],

          // 3. Calm Safe-to-Spend Card
          const SizedBox(height: 20),
          SafeToSpendCard(key: tourKeys.safeToSpendKey),

          // 4. Pos Budget Kantong Preview Strip
          if (allPockets.isNotEmpty) ...[
            NeobankSectionHeader(
              title: 'Pos Budget',
              trailingLabel: 'Semua',
              onTrailingTap: switchToWalletsTab,
            ),
            SizedBox(
              height: 112,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: allPockets.length > 6 ? 6 : allPockets.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, idx) {
                  final pocketItem = allPockets[idx];
                  final ratio =
                      pocketItem.targetProgress ??
                      (totalPocketBalance > 0
                          ? (pocketItem.balance / totalPocketBalance).clamp(
                              0.0,
                              1.0,
                            )
                          : 0.0);
                  return _KantongMiniCard(
                    pocket: pocketItem,
                    progress: ratio,
                    hideBalances: hideBalances,
                    onTap: switchToWalletsTab,
                  );
                },
              ),
            ),
          ],

          // 5. Paket Transaksi (opsional, tampil tenang jika ada)
          if (templates.isNotEmpty) ...[
            NeobankSectionHeader(
              title: 'Paket Transaksi',
              trailingLabel: 'Kelola',
              onTrailingTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const TemplateListScreen()),
              ),
            ),
            SizedBox(
              height: 40,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: templates.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final item = templates[idx];
                  return _QuietActionPill(
                    dotColor: AppColors.accent(context),
                    label:
                        '${item.template.name} · ${CurrencyFormatter.formatCompact(item.totalAmount)}',
                    onTap: () async {
                      final wallets =
                          ref.read(walletsWithBalancesProvider).valueOrNull ??
                          const [];
                      if (wallets.isEmpty) return;
                      final wId =
                          (item.template.defaultWalletId != null &&
                              wallets.any(
                                (w) =>
                                    w.wallet.id ==
                                    item.template.defaultWalletId,
                              ))
                          ? item.template.defaultWalletId!
                          : wallets.first.wallet.id;
                      final res = await showApplyTemplateSheet(
                        context,
                        template: item,
                        wallets: wallets,
                        initialWalletId: wId,
                        initialActualAmount: item.totalAmount,
                        primaryLabel: 'Catat',
                        customizeLabel: 'Edit Item',
                      );
                      if (res == null || !context.mounted) return;
                      if (res.action == 'customize') {
                        await ref
                            .read(templateActionsProvider)
                            .markTemplateUsed(item.template.id);
                        if (!context.mounted) return;
                        await showSplitNewTransactionSheet(
                          context,
                          totalAmount: res.actualAmount,
                          walletId: res.walletId,
                          occurredAt: DateTime.now(),
                          merchantName:
                              item.template.merchantName ?? item.template.name,
                          type: item.template.type,
                          initialTemplate: item,
                        );
                        return;
                      }
                      await ref
                          .read(templateActionsProvider)
                          .applyTemplate(
                            templateId: item.template.id,
                            walletId: res.walletId,
                            overrideItems: res.wasAdjusted
                                ? res.adjustedItems
                                : null,
                          );
                      AppHaptics.medium(
                        ref.read(settingsProvider).hapticsEnabled,
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            SnackBar(
                              content: Text(
                                res.wasAdjusted
                                    ? 'Paket "${item.template.name}" disesuaikan & tersimpan (${CurrencyFormatter.format(res.actualAmount)})'
                                    : 'Paket "${item.template.name}" (${CurrencyFormatter.format(item.totalAmount)}) tersimpan',
                              ),
                            ),
                          );
                      }
                    },
                  );
                },
              ),
            ),
          ],

          // 6. Item Cepat (opsional, tampil tenang jika ada)
          if (quickItems.isNotEmpty) ...[
            NeobankSectionHeader(
              title: 'Item Cepat',
              trailing: Text(
                quickSaveMode ? 'Ketuk = simpan' : 'Ketuk = isi form',
                style: tt.bodySmall?.copyWith(color: muted),
              ),
            ),
            SizedBox(
              height: 40,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: quickItems.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final item = quickItems[idx];
                  final dotColor = item.type == 'expense'
                      ? AppColors.expense(context)
                      : AppColors.income(context);
                  return _QuietActionPill(
                    dotColor: dotColor,
                    isPinned: item.isPinned,
                    label:
                        '${item.displayName} · ${CurrencyFormatter.formatCompact(item.lastAmount)}',
                    onTap: () => _onQuickItemTap(context, ref, item),
                    onLongPress: () async {
                      await ref
                          .read(appDatabaseProvider)
                          .togglePinItemMemory(item.id, !item.isPinned);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              item.isPinned
                                  ? 'Pin dilepas dari "${item.displayName}"'
                                  : '"${item.displayName}" disematkan',
                            ),
                          ),
                        );
                      }
                    },
                  );
                },
              ),
            ),
          ],

          // 7. Transaksi Terbaru (1 NeobankGroupedCard dengan hairline dividers)
          NeobankSectionHeader(
            title: 'Transaksi Terbaru',
            trailingLabel: 'Lihat semua',
            onTrailingTap: switchToTransactionsTab,
          ),
          if (recentTxs.isEmpty)
            NeobankCard(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
              child: Column(
                children: [
                  Icon(Icons.receipt_long_outlined, size: 32, color: muted),
                  const SizedBox(height: 12),
                  Text(
                    'Belum ada transaksi',
                    style: tt.titleSmall?.copyWith(
                      color: AppColors.textPrimary(context),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Ketuk tombol + di bawah untuk mulai mencatat',
                    style: tt.bodySmall?.copyWith(color: muted),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            )
          else
            NeobankGroupedCard(
              children: [
                for (final txDetail in recentTxs)
                  TransactionTile(
                    detail: txDetail,
                    onTap: () =>
                        showTransactionFormSheet(context, existing: txDetail),
                    onDelete: () =>
                        _deleteWithUndo(context, ref, txDetail.transaction),
                    onDuplicate: () => showTransactionFormSheet(
                      context,
                      duplicateFrom: txDetail,
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _HubMenuButton extends StatelessWidget {
  const _HubMenuButton({
    super.key,
    required this.badgeCount,
    required this.onPressed,
  });

  final int badgeCount;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accent(context);
    final canvas = AppColors.canvas(context);
    final hasBadge = badgeCount > 0;

    return IconButton(
      tooltip: 'Menu & Fitur',
      onPressed: onPressed,
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          Icon(
            Icons.grid_view_rounded,
            size: 22,
            color: AppColors.textPrimary(context),
          ),
          if (hasBadge)
            Positioned(
              right: -3,
              top: -3,
              child: Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                  border: Border.all(color: canvas, width: 1.5),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _HeroBalanceCard extends StatelessWidget {
  const _HeroBalanceCard({
    super.key,
    required this.totalBalance,
    required this.trustBalance,
    required this.hasActiveTrust,
    required this.openTrustCount,
    required this.income,
    required this.expense,
    required this.hideBalances,
    required this.periodLabel,
    required this.onTrustTap,
  });

  final int totalBalance;
  final int trustBalance;
  final bool hasActiveTrust;
  final int openTrustCount;
  final int income;
  final int expense;
  final bool hideBalances;
  final String periodLabel;
  final VoidCallback onTrustTap;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final primaryText = AppColors.textPrimary(context);
    final muted = AppColors.textMuted(context);
    final border = AppColors.border(context);

    final trustValueText = hideBalances
        ? CurrencyFormatter.masked
        : (trustBalance < 0
              ? 'Nombok ${CurrencyFormatter.format(trustBalance.abs())}'
              : CurrencyFormatter.format(trustBalance));

    return NeobankCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Saldo Pribadi',
                  style: tt.bodyMedium?.copyWith(color: muted),
                ),
              ),
              const SizedBox(width: 8),
              NeobankStatusPill(
                label: periodLabel,
                color: muted,
                backgroundColor: AppColors.surfaceSubtle(context),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (hideBalances)
            Text(
              CurrencyFormatter.masked,
              style: tt.headlineMedium?.copyWith(
                fontSize: 32,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.8,
                height: 1.15,
                color: primaryText,
              ),
            )
          else
            TweenAnimationBuilder<double>(
              tween: Tween<double>(end: totalBalance.toDouble()),
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              builder: (_, value, _) => FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  CurrencyFormatter.format(value.round()),
                  style: tt.headlineMedium?.copyWith(
                    fontSize: 32,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.8,
                    height: 1.15,
                    color: primaryText,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          const SizedBox(height: 20),
          Divider(height: 1, thickness: 1, color: border),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _FlowSummaryColumn(
                  label: 'Pemasukan',
                  dotColor: AppColors.income(context),
                  amountColor: AppColors.income(context),
                  amountText: hideBalances
                      ? CurrencyFormatter.masked
                      : CurrencyFormatter.format(income),
                ),
              ),
              Container(
                width: 1,
                height: 36,
                margin: const EdgeInsets.symmetric(horizontal: 12),
                color: border,
              ),
              Expanded(
                child: _FlowSummaryColumn(
                  label: 'Pengeluaran',
                  dotColor: AppColors.expense(context),
                  amountColor: AppColors.expense(context),
                  amountText: hideBalances
                      ? CurrencyFormatter.masked
                      : CurrencyFormatter.format(expense),
                ),
              ),
            ],
          ),
          if (hasActiveTrust) ...[
            const SizedBox(height: 16),
            Divider(height: 1, thickness: 1, color: border),
            const SizedBox(height: 4),
            InkWell(
              onTap: onTrustTap,
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: AppColors.accent(context),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        openTrustCount > 1
                            ? 'Dana Titipan ($openTrustCount) · $trustValueText'
                            : 'Dana Titipan · $trustValueText',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tt.bodySmall?.copyWith(
                          color: primaryText,
                          fontWeight: FontWeight.w500,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.chevron_right_rounded, size: 18, color: muted),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FlowSummaryColumn extends StatelessWidget {
  const _FlowSummaryColumn({
    required this.label,
    required this.dotColor,
    required this.amountColor,
    required this.amountText,
  });

  final String label;
  final Color dotColor;
  final Color amountColor;
  final String amountText;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.bodySmall?.copyWith(
                  color: AppColors.textMuted(context),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          amountText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: tt.titleMedium?.copyWith(
            color: amountColor,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _KantongMiniCard extends StatelessWidget {
  const _KantongMiniCard({
    required this.pocket,
    required this.progress,
    required this.hideBalances,
    required this.onTap,
  });

  final PocketWithBalance pocket;
  final double progress;
  final bool hideBalances;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final pocketColor = Color(pocket.pocket.color);

    return SizedBox(
      width: 152,
      child: NeobankCard(
        padding: const EdgeInsets.all(14),
        radius: 16,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: pocketColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    pocket.pocket.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tt.labelMedium?.copyWith(
                      color: AppColors.textMuted(context),
                    ),
                  ),
                ),
              ],
            ),
            Text(
              hideBalances
                  ? CurrencyFormatter.masked
                  : CurrencyFormatter.format(pocket.balance),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tt.titleMedium?.copyWith(
                color: AppColors.textPrimary(context),
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            NeobankProgressBar(
              value: progress,
              color: pocketColor,
              height: 4,
              animate: false,
            ),
          ],
        ),
      ),
    );
  }
}

class _QuietActionPill extends StatelessWidget {
  const _QuietActionPill({
    required this.dotColor,
    required this.label,
    required this.onTap,
    this.onLongPress,
    this.isPinned = false,
  });

  final Color dotColor;
  final String label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool isPinned;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;

    return Material(
      color: AppColors.surface(context),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: AppColors.border(context), width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isPinned)
                Icon(Icons.push_pin_rounded, size: 13, color: dotColor)
              else
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
              const SizedBox(width: 8),
              Text(
                label,
                style: tt.bodySmall?.copyWith(
                  color: AppColors.textPrimary(context),
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BackupOverdueBanner extends ConsumerStatefulWidget {
  const _BackupOverdueBanner();

  @override
  ConsumerState<_BackupOverdueBanner> createState() =>
      _BackupOverdueBannerState();
}

class _BackupOverdueBannerState extends ConsumerState<_BackupOverdueBanner> {
  bool _dismissed = false;
  bool _checked = false;

  @override
  void initState() {
    super.initState();
    _checkDismissed();
  }

  Future<void> _checkDismissed() async {
    final dismissed = await ref
        .read(autoBackupServiceProvider)
        .isReminderDismissedToday();
    if (mounted) {
      setState(() {
        _dismissed = dismissed;
        _checked = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_checked || _dismissed) return const SizedBox.shrink();

    final lastBackupMillis = ref.watch(
      settingsProvider.select((s) => s.lastBackupMillis),
    );
    final autoCfg = ref.watch(autoBackupConfigProvider).valueOrNull;
    final wallets =
        ref.watch(walletsWithBalancesProvider).valueOrNull ?? const [];
    if (autoCfg == null || wallets.isEmpty) return const SizedBox.shrink();

    final overdue = AutoBackupService.isBackupOverdue(
      lastBackupMillis: lastBackupMillis,
      autoBackupEnabled: autoCfg.enabled,
      now: DateTime.now(),
    );
    if (!overdue) return const SizedBox.shrink();

    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: NeobankCard(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        radius: 16,
        child: Row(
          children: [
            Icon(
              Icons.backup_outlined,
              color: AppColors.warning(context),
              size: 20,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    lastBackupMillis == null
                        ? 'Belum pernah cadangkan data'
                        : 'Sudah >14 hari belum cadangkan',
                    style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Aktifkan cadangan otomatis agar data tetap aman',
                    style: tt.bodySmall?.copyWith(color: muted),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const BackupScreen())),
              child: const Text('Atur'),
            ),
            IconButton(
              tooltip: 'Tutup hari ini',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.close_rounded, size: 18, color: muted),
              onPressed: () async {
                await ref
                    .read(autoBackupServiceProvider)
                    .dismissReminderToday();
                if (mounted) setState(() => _dismissed = true);
              },
            ),
          ],
        ),
      ),
    );
  }
}
