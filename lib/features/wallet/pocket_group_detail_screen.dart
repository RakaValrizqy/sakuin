import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/utils/amount_parser.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/savings_goal_calculator.dart';
import 'package:sakuin/core/utils/spending_insights_calculator.dart';
import 'package:sakuin/core/utils/thousands_input_formatter.dart';
import 'package:sakuin/core/widgets/amount_text.dart';
import 'package:sakuin/core/widgets/category_icon.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/core/widgets/nominal_shortcut_bar.dart';
import 'package:sakuin/features/transaction/transaction_form_sheet.dart';
import 'package:sakuin/features/transaction/transaction_providers.dart';
import 'package:sakuin/features/transaction/widgets/transaction_tile.dart';
import 'package:sakuin/features/wallet/wallet_detail_screen.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

class PocketGroupDetailScreen extends ConsumerStatefulWidget {
  const PocketGroupDetailScreen({
    super.key,
    required this.normalizedKey,
    required this.initialTitle,
    required this.initialIcon,
    required this.initialColor,
  });

  final String normalizedKey;
  final String initialTitle;
  final String initialIcon;
  final int initialColor;

  @override
  ConsumerState<PocketGroupDetailScreen> createState() =>
      _PocketGroupDetailScreenState();
}

class _PocketGroupDetailScreenState
    extends ConsumerState<PocketGroupDetailScreen> {
  final _simMonthlyCtrl = TextEditingController();

  @override
  void dispose() {
    _simMonthlyCtrl.dispose();
    super.dispose();
  }

  Future<void> _editGroupTarget(
    List<PocketWithBalance> groupPockets,
    int currentTarget,
    int? currentTargetDate,
  ) async {
    if (groupPockets.isEmpty) return;
    final ctrl = TextEditingController(
      text: currentTarget > 0
          ? CurrencyFormatter.format(currentTarget, withSymbol: false)
          : '',
    );
    DateTime? pickedDate = currentTargetDate != null
        ? AppDateUtils.fromDayKey(currentTargetDate)
        : null;
    final haptics = ref.read(settingsProvider).hapticsEnabled;

    final result = await showDialog<({int amount, int? dateKey})?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final now = DateTime.now();
          return AlertDialog(
            title: Text('Target & Kalkulator ${widget.initialTitle}'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Atur target saldo & tanggal pencapaian untuk menghitung saran setoran tabungan otomatis.',
                    style: Theme.of(ctx).textTheme.bodySmall
                        ?.copyWith(color: AppColors.textMuted(ctx)),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: ctrl,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    inputFormatters: [ThousandsSeparatorInputFormatter()],
                    decoration: const InputDecoration(
                      labelText: 'Target saldo',
                      prefixText: 'Rp ',
                      hintText: 'Contoh: 5.000.000',
                    ),
                  ),
                  const SizedBox(height: 8),
                  NominalShortcutBar(controller: ctrl, hapticsEnabled: haptics),
                  const SizedBox(height: 12),
                  Text(
                    'Target tanggal (opsional)',
                    style: Theme.of(ctx).textTheme.labelMedium,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ActionChip(
                        visualDensity: VisualDensity.compact,
                        label: const Text('+3 bln'),
                        onPressed: () => setDialogState(
                          () => pickedDate = DateTime(
                            now.year,
                            now.month + 3,
                            now.day,
                          ),
                        ),
                      ),
                      ActionChip(
                        visualDensity: VisualDensity.compact,
                        label: const Text('+6 bln'),
                        onPressed: () => setDialogState(
                          () => pickedDate = DateTime(
                            now.year,
                            now.month + 6,
                            now.day,
                          ),
                        ),
                      ),
                      ActionChip(
                        visualDensity: VisualDensity.compact,
                        label: const Text('+1 thn'),
                        onPressed: () => setDialogState(
                          () => pickedDate = DateTime(
                            now.year + 1,
                            now.month,
                            now.day,
                          ),
                        ),
                      ),
                      ActionChip(
                        visualDensity: VisualDensity.compact,
                        avatar: const Icon(
                          Icons.calendar_today_rounded,
                          size: 14,
                        ),
                        label: Text(
                          pickedDate != null
                              ? AppDateUtils.formatShortDate(pickedDate!)
                              : 'Pilih tanggal',
                        ),
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate:
                                pickedDate ??
                                DateTime(now.year, now.month + 6, now.day),
                            firstDate: now,
                            lastDate: DateTime(now.year + 20),
                          );
                          if (picked != null) {
                            setDialogState(() => pickedDate = picked);
                          }
                        },
                      ),
                      if (pickedDate != null)
                        ActionChip(
                          visualDensity: VisualDensity.compact,
                          label: const Text('Hapus tgl'),
                          onPressed: () =>
                              setDialogState(() => pickedDate = null),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: () {
                  final parsed = AmountParser.parse(ctrl.text) ?? 0;
                  Navigator.pop(ctx, (
                    amount: parsed > 0 ? parsed : 0,
                    dateKey: pickedDate != null
                        ? AppDateUtils.toDayKey(pickedDate!)
                        : null,
                  ));
                },
                child: const Text('Simpan'),
              ),
            ],
          );
        },
      ),
    );
    ctrl.dispose();

    if (result == null) return;
    final db = ref.read(appDatabaseProvider);
    final primaryId = groupPockets.first.pocket.id;
    for (final p in groupPockets) {
      await db.updatePocketTarget(
        p.pocket.id,
        targetAmount: p.pocket.id == primaryId
            ? (result.amount > 0 ? result.amount : null)
            : null,
        targetDate: p.pocket.id == primaryId ? result.dateKey : null,
      );
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.amount > 0
                ? 'Target diatur ke ${CurrencyFormatter.format(result.amount)}'
                : 'Target dihapus',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final allPockets =
        ref.watch(allActivePocketsProvider).valueOrNull ?? const [];
    final wallets =
        ref.watch(walletsWithBalancesProvider).valueOrNull ?? const [];
    final startDay = ref.watch(
      settingsProvider.select((s) => s.periodStartDay),
    );
    final revision = ref.watch(transactionRevisionProvider);

    final walletById = {for (final w in wallets) w.wallet.id: w};
    final groupPockets = allPockets
        .where(
          (p) =>
              SpendingInsightsCalculator.normalizePocketGroupKey(
                p.pocket.name,
              ) ==
              widget.normalizedKey,
        )
        .toList();

    final pocketIds = groupPockets.map((p) => p.pocket.id).toSet();
    final totalBalance = groupPockets.fold<int>(0, (s, p) => s + p.balance);
    final totalTarget = groupPockets.fold<int>(
      0,
      (s, p) => s + (p.pocket.targetAmount ?? 0),
    );
    final title = groupPockets.isNotEmpty
        ? groupPockets.first.pocket.name.trim()
        : widget.initialTitle;
    final iconKey = groupPockets.isNotEmpty
        ? groupPockets.first.pocket.icon
        : widget.initialIcon;
    final colorValue = groupPockets.isNotEmpty
        ? groupPockets.first.pocket.color
        : widget.initialColor;

    final targetDateKey = groupPockets
        .map((p) => p.pocket.targetDate)
        .whereType<int>()
        .firstOrNull;

    final period = AppDateUtils.periodForDate(DateTime.now(), startDay);
    final db = ref.read(appDatabaseProvider);
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);
    final accent = AppColors.accent(context);
    final baseColor = Color(colorValue);
    final displayColor =
        AppColors.isDark(context) && baseColor.computeLuminance() < 0.16
        ? Color.lerp(baseColor, Colors.white, 0.28) ?? baseColor
        : baseColor;

    return Scaffold(
      appBar: AppBar(
        title: Text('Pos $title'),
        actions: [
          IconButton(
            tooltip: 'Atur target & kalkulator tabungan',
            icon: const Icon(Icons.flag_outlined),
            onPressed: groupPockets.isEmpty
                ? null
                : () => _editGroupTarget(
                    groupPockets,
                    totalTarget,
                    targetDateKey,
                  ),
          ),
        ],
      ),
      body: FutureBuilder<List<TransactionDetail>>(
        key: ValueKey('pocket_group_${widget.normalizedKey}_$revision'),
        future: db.fetchTransactionsForPocketIds(pocketIds, limit: 150),
        builder: (context, snapshot) {
          final txs = snapshot.data ?? const [];

          var periodExpense = 0;
          var periodIncome = 0;
          for (final d in txs) {
            final tx = d.transaction;
            if (tx.dayKey < period.startDayKey ||
                tx.dayKey > period.endDayKey) {
              continue;
            }
            if (tx.type == 'expense' &&
                tx.pocketId != null &&
                pocketIds.contains(tx.pocketId)) {
              periodExpense += tx.amount;
            } else if (tx.type == 'income' &&
                tx.pocketId != null &&
                pocketIds.contains(tx.pocketId)) {
              periodIncome += tx.amount;
            } else if (tx.type == 'transfer') {
              if (tx.pocketId != null && pocketIds.contains(tx.pocketId)) {
                periodExpense += tx.fee;
              }
            }
          }

          final progress = totalTarget > 0
              ? (totalBalance / totalTarget).clamp(0.0, 1.0)
              : null;

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
            children: [
              // 1. Kartu Ringkasan Saldo Gabungan & Target
              NeobankCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CategoryIconBadge(
                          iconKey: iconKey,
                          colorValue: colorValue,
                          size: 46,
                          iconSize: 22,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                groupPockets.length > 1
                                    ? '$title (${groupPockets.length} saku)'
                                    : title,
                                style: tt.titleMedium,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Total saldo pos saat ini',
                                style: tt.bodySmall?.copyWith(color: muted),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    AmountText(
                      amount: totalBalance,
                      type: totalBalance < 0 ? 'expense' : null,
                      style: tt.headlineMedium,
                    ),
                    if (progress != null) ...[
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Target ${CurrencyFormatter.format(totalTarget)}',
                            style: tt.labelMedium?.copyWith(
                              color: muted,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          Text(
                            '${(progress * 100).round()}%',
                            style: tt.labelMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: displayColor,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      NeobankProgressBar(
                        value: progress,
                        color: displayColor,
                        height: 6,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        totalBalance >= totalTarget
                            ? 'Target tercapai'
                            : 'Kurang ${CurrencyFormatter.format(totalTarget - totalBalance)} lagi',
                        style: tt.bodySmall?.copyWith(
                          color: totalBalance >= totalTarget
                              ? AppColors.income(context)
                              : muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Builder(
                        builder: (_) {
                          final proj = SavingsGoalCalculator.calculate(
                            currentBalance: totalBalance,
                            targetAmount: totalTarget,
                            targetDateDayKey: targetDateKey,
                          );
                          final simMonthly =
                              AmountParser.parse(_simMonthlyCtrl.text) ?? 0;
                          final simResult = simMonthly > 0
                              ? SavingsGoalCalculator.estimateCompletion(
                                  remainingAmount: proj.remainingAmount,
                                  monthlyContribution: simMonthly,
                                )
                              : null;
                          return Container(
                            margin: const EdgeInsets.only(top: 14),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceSubtle(context),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: AppColors.border(context),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      Icons.calculate_outlined,
                                      size: 16,
                                      color: accent,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Kalkulator Target Tabungan',
                                        style: tt.titleSmall,
                                      ),
                                    ),
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                        ),
                                      ),
                                      onPressed: () => _editGroupTarget(
                                        groupPockets,
                                        totalTarget,
                                        targetDateKey,
                                      ),
                                      child: const Text('Ubah'),
                                    ),
                                  ],
                                ),
                                if (proj.targetDate != null) ...[
                                  Text(
                                    proj.isAchieved
                                        ? 'Target ${AppDateUtils.formatShortDate(proj.targetDate!)} sudah tercapai'
                                        : 'Target ${AppDateUtils.formatShortDate(proj.targetDate!)} (${proj.daysRemaining} hari lagi)',
                                    style: tt.bodySmall?.copyWith(color: muted),
                                  ),
                                  if (!proj.isAchieved) ...[
                                    const SizedBox(height: 6),
                                    Text(
                                      'Saran setoran: ${CurrencyFormatter.format(proj.requiredPerMonth ?? 0)}/bln (${CurrencyFormatter.format(proj.requiredPerDay ?? 0)}/hari)',
                                      style: tt.bodyMedium?.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: accent,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ] else if (!proj.isAchieved) ...[
                                  Text(
                                    'Atur target tanggal untuk saran setoran bulanan, atau simulasikan di bawah.',
                                    style: tt.bodySmall?.copyWith(color: muted),
                                  ),
                                ],
                                if (!proj.isAchieved) ...[
                                  const SizedBox(height: 10),
                                  TextField(
                                    controller: _simMonthlyCtrl,
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [
                                      ThousandsSeparatorInputFormatter(),
                                    ],
                                    onChanged: (_) => setState(() {}),
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      labelText: 'Simulasi nabung per bulan',
                                      prefixText: 'Rp ',
                                      hintText: 'Contoh: 500.000',
                                    ),
                                  ),
                                  if (simResult != null) ...[
                                    const SizedBox(height: 8),
                                    Text(
                                      'Estimasi tercapai dalam ${simResult.monthsNeeded} bulan (${AppDateUtils.formatShortDate(simResult.estimatedDate)})',
                                      style: tt.labelMedium?.copyWith(
                                        color: AppColors.income(context),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                    ] else ...[
                      const SizedBox(height: 12),
                      InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => _editGroupTarget(
                          groupPockets,
                          totalTarget,
                          targetDateKey,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.flag_outlined,
                                size: 16,
                                color: accent,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Atur target & kalkulator tabungan',
                                style: tt.labelMedium?.copyWith(
                                  color: accent,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: AppColors.border(context),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Terpakai (${period.label})',
                                style: tt.labelSmall?.copyWith(color: muted),
                              ),
                              const SizedBox(height: 4),
                              AmountText(
                                amount: periodExpense,
                                type: 'expense',
                                style: tt.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Pemasukan Langsung',
                                style: tt.labelSmall?.copyWith(color: muted),
                              ),
                              const SizedBox(height: 4),
                              AmountText(
                                amount: periodIncome,
                                type: 'income',
                                style: tt.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // 2. Rincian per Saku (hanya tampil jika masih ada pos yang terikat ke dompet spesifik)
              if (groupPockets.any((p) => p.pocket.walletId != null)) ...[
                const NeobankSectionHeader(title: 'Rincian per Saku'),
                NeobankGroupedCard(
                  dividerIndent: 68,
                  children: [
                    for (final p in groupPockets)
                      Builder(
                        builder: (_) {
                          final wb = walletById[p.pocket.walletId];
                          return InkWell(
                            onTap: wb == null
                                ? null
                                : () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => WalletDetailScreen(
                                        walletId: wb.wallet.id,
                                      ),
                                    ),
                                  ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  CategoryIconBadge(
                                    iconKey: wb?.wallet.icon ?? 'wallet',
                                    colorValue: wb?.wallet.color ?? colorValue,
                                    size: 38,
                                    iconSize: 18,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          wb?.wallet.name ?? 'Pos Global',
                                          style: tt.titleSmall,
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          wb != null
                                              ? 'Ketuk untuk lihat mutasi dompet'
                                              : 'Amplop global lintas dompet',
                                          style: tt.bodySmall?.copyWith(
                                            color: muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  AmountText(
                                    amount: p.balance,
                                    style: tt.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if (wb != null) ...[
                                    const SizedBox(width: 4),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      size: 18,
                                      color: muted,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ],

              // 3. Riwayat Transaksi Pos Ini
              NeobankSectionHeader(
                title: 'Riwayat Transaksi Pos',
                trailingLabel: '${txs.length} transaksi',
              ),
              if (snapshot.connectionState == ConnectionState.waiting &&
                  txs.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (txs.isEmpty)
                NeobankCard(
                  padding: const EdgeInsets.all(20),
                  child: Center(
                    child: Text(
                      'Belum ada transaksi yang memakai pos $title',
                      style: tt.bodyMedium?.copyWith(color: muted),
                    ),
                  ),
                )
              else
                NeobankGroupedCard(
                  dividerIndent: 68,
                  children: [
                    for (final tx in txs)
                      TransactionTile(
                        detail: tx,
                        enableSwipe: false,
                        onTap: () =>
                            showTransactionFormSheet(context, existing: tx),
                      ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}
