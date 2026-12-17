import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/constants/app_icons.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/utils/amount_parser.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/haptics.dart';
import 'package:sakuin/core/utils/income_allocation_calculator.dart';
import 'package:sakuin/core/utils/thousands_input_formatter.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

/// Hasil perhitungan rencana tambal pos minus sebelum sisa pemasukan dibagi %.
class DeficitTopUpPlan {
  const DeficitTopUpPlan({
    required this.totalDeficit,
    required this.tambalByPocketId,
    required this.tambalTotal,
    required this.distributableAmount,
    required this.isCapped,
  });

  final int totalDeficit;
  final Map<int, int> tambalByPocketId;
  final int tambalTotal;
  final int distributableAmount;
  final bool isCapped;

  bool get hasDeficit => totalDeficit > 0;
}

/// Hitung rencana tambal pos minus (FIFO sesuai urutan pos, dibatasi [incomeAmount]).
DeficitTopUpPlan computeDeficitTopUpPlan({
  required int incomeAmount,
  required List<PocketWithBalance> pockets,
  required bool enabled,
}) {
  final safeIncome = incomeAmount < 0 ? 0 : incomeAmount;
  var totalDeficit = 0;
  final negativePockets = <PocketWithBalance>[];
  for (final p in pockets) {
    if (p.balance < 0) {
      negativePockets.add(p);
      totalDeficit += -p.balance;
    }
  }
  if (!enabled || negativePockets.isEmpty || safeIncome <= 0) {
    return DeficitTopUpPlan(
      totalDeficit: totalDeficit,
      tambalByPocketId: const {},
      tambalTotal: 0,
      distributableAmount: safeIncome,
      isCapped: false,
    );
  }
  var remaining = safeIncome;
  var tambalTotal = 0;
  final byId = <int, int>{};
  for (final p in negativePockets) {
    if (remaining <= 0) break;
    final need = -p.balance;
    final give = remaining >= need ? need : remaining;
    if (give > 0) {
      byId[p.pocket.id] = give;
      tambalTotal += give;
      remaining -= give;
    }
  }
  return DeficitTopUpPlan(
    totalDeficit: totalDeficit,
    tambalByPocketId: byId,
    tambalTotal: tambalTotal,
    distributableAmount: safeIncome - tambalTotal,
    isCapped: safeIncome < totalDeficit,
  );
}

bool _isSavingsPocket(PocketWithBalance p) {
  final lower = p.pocket.name.toLowerCase();
  return lower.contains('tabungan') ||
      lower.contains('darurat') ||
      p.pocket.icon == 'savings' ||
      p.pocket.icon == 'safe';
}

PocketWithBalance? _suggestSweepTarget(
  List<PocketWithBalance> pockets, {
  required int excludePocketId,
}) {
  final candidates = pockets
      .where((p) => p.pocket.id != excludePocketId)
      .toList();
  if (candidates.isEmpty) return null;
  for (final p in candidates) {
    if (p.pocket.name.toLowerCase().contains('tabungan')) return p;
  }
  for (final p in candidates) {
    if (p.pocket.name.toLowerCase().contains('darurat')) return p;
  }
  for (final p in candidates) {
    if (p.pocket.icon == 'savings' || p.pocket.icon == 'safe') return p;
  }
  return candidates.first;
}

/// Tampilkan bottom sheet pembagian pemasukan ke berbagai pos budget berdasarkan persentase,
/// lengkap dengan porsi otomatis "Belum Dialokasikan" (Saldo Bebas) untuk sisa persentase.
/// Mengembalikan `true` jika pengguna menerapkan alokasi, `false` jika dilewati.
Future<bool?> showIncomePercentageAllocationSheet(
  BuildContext context, {
  int? walletId,
  String walletName = 'Pos Budget Global',
  required int incomeAmount,
  required List<PocketWithBalance> pockets,
  String? incomeTitle,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.92,
      child: _IncomePercentageAllocationSheet(
        walletId: walletId,
        walletName: walletName,
        incomeAmount: incomeAmount,
        pockets: pockets,
        incomeTitle: incomeTitle,
      ),
    ),
  );
}

class _IncomePercentageAllocationSheet extends ConsumerStatefulWidget {
  const _IncomePercentageAllocationSheet({
    this.walletId,
    required this.walletName,
    required this.incomeAmount,
    required this.pockets,
    this.incomeTitle,
  });

  final int? walletId;
  final String walletName;
  final int incomeAmount;
  final List<PocketWithBalance> pockets;
  final String? incomeTitle;

  @override
  ConsumerState<_IncomePercentageAllocationSheet> createState() =>
      _IncomePercentageAllocationSheetState();
}

class _IncomePercentageAllocationSheetState
    extends ConsumerState<_IncomePercentageAllocationSheet> {
  final Map<int, int> _percents = {};
  final Map<int, TextEditingController> _pctCtrls = {};
  bool _autoTambal = true;
  bool _rememberTemplate = true;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    for (final p in widget.pockets) {
      _percents[p.pocket.id] = 0;
      _pctCtrls[p.pocket.id] = TextEditingController(text: '0');
    }
    _loadSaved();
  }

  Future<void> _loadSaved() async {
    // Template persentase kini bersifat global (key = 0) agar berlaku untuk pemasukan dari dompet mana saja
    var saved = await IncomeAllocationCalculator.loadSavedPercentages(0);
    if (saved.isEmpty && widget.walletId != null) {
      saved = await IncomeAllocationCalculator.loadSavedPercentages(
        widget.walletId!,
      );
    }
    if (!mounted) return;
    if (saved.isNotEmpty) {
      var used = 0;
      for (final p in widget.pockets) {
        final id = p.pocket.id;
        final val = (saved[id] ?? 0).clamp(0, 100 - used);
        _percents[id] = val;
        _pctCtrls[id]!.text = '$val';
        used += val;
      }
    }
    setState(() => _loading = false);
  }

  @override
  void dispose() {
    for (final c in _pctCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  List<PocketWithBalance> _resolvePockets(List<PocketWithBalance>? live) {
    if (live == null || live.isEmpty) return widget.pockets;
    final liveById = <int, PocketWithBalance>{
      for (final p in live) p.pocket.id: p,
    };
    return [for (final p in widget.pockets) liveById[p.pocket.id] ?? p];
  }

  List<int> get _pocketIds => widget.pockets.map((p) => p.pocket.id).toList();

  IncomeAllocationResult _calcFor(int distributableAmount) =>
      IncomeAllocationCalculator.calculate(
        incomeAmount: distributableAmount,
        pocketIds: _pocketIds,
        rawPercentByPocketId: _percents,
      );

  int _maxAllowedFor(int pocketId) {
    var others = 0;
    for (final entry in _percents.entries) {
      if (entry.key != pocketId) others += entry.value;
    }
    return (100 - others).clamp(0, 100);
  }

  void _setPercent(
    int pocketId,
    int requested, {
    bool updateController = true,
  }) {
    final maxAllowed = _maxAllowedFor(pocketId);
    final clamped = requested.clamp(0, maxAllowed);
    setState(() {
      _percents[pocketId] = clamped;
      if (updateController) {
        _pctCtrls[pocketId]!.text = '$clamped';
        _pctCtrls[pocketId]!.selection = TextSelection.collapsed(
          offset: _pctCtrls[pocketId]!.text.length,
        );
      }
    });
  }

  void _splitEqually() {
    if (widget.pockets.isEmpty) return;
    AppHaptics.selection(ref.read(settingsProvider).hapticsEnabled);
    final count = widget.pockets.length;
    final base = 100 ~/ count;
    final rem = 100 % count;
    setState(() {
      for (var i = 0; i < count; i++) {
        final id = widget.pockets[i].pocket.id;
        final val = base + (i < rem ? 1 : 0);
        _percents[id] = val;
        _pctCtrls[id]!.text = '$val';
      }
    });
  }

  void _resetAll() {
    AppHaptics.selection(ref.read(settingsProvider).hapticsEnabled);
    setState(() {
      for (final p in widget.pockets) {
        _percents[p.pocket.id] = 0;
        _pctCtrls[p.pocket.id]!.text = '0';
      }
    });
  }

  Future<void> _openSweepDialog(List<PocketWithBalance> activePockets) async {
    final result =
        await showDialog<({int amount, String fromName, String toName})>(
          context: context,
          builder: (_) => _SweepLeftoverDialog(pockets: activePockets),
        );
    if (result != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Sisa ${CurrencyFormatter.format(result.amount)} dari ${result.fromName} disapu ke ${result.toName}',
          ),
        ),
      );
    }
  }

  Future<void> _apply() async {
    if (_saving) return;
    final activePockets = _resolvePockets(
      ref.read(allActivePocketsProvider).valueOrNull,
    );
    final deficitPlan = computeDeficitTopUpPlan(
      incomeAmount: widget.incomeAmount,
      pockets: activePockets,
      enabled: _autoTambal,
    );
    final res = _calcFor(deficitPlan.distributableAmount);
    setState(() => _saving = true);

    if (_rememberTemplate) {
      await IncomeAllocationCalculator.savePercentages(
        0,
        res.percentByPocketId,
      );
    }

    final noteLabel =
        (widget.incomeTitle != null && widget.incomeTitle!.trim().isNotEmpty)
        ? 'Bagi pemasukan: ${widget.incomeTitle!.trim()}'
        : 'Bagi otomatis dari pemasukan';

    final transfers =
        <({int? fromPocketId, int? toPocketId, int amount, String note})>[];
    if (_autoTambal && deficitPlan.tambalTotal > 0) {
      for (final entry in deficitPlan.tambalByPocketId.entries) {
        if (entry.value <= 0) continue;
        transfers.add((
          fromPocketId: null,
          toPocketId: entry.key,
          amount: entry.value,
          note: 'Tambal pos minus dari pemasukan',
        ));
      }
    }
    if (res.allocatedTotal > 0) {
      for (final entry in res.amountByPocketId.entries) {
        if (entry.value <= 0) continue;
        transfers.add((
          fromPocketId: null,
          toPocketId: entry.key,
          amount: entry.value,
          note: noteLabel,
        ));
      }
    }

    if (transfers.isNotEmpty) {
      await ref
          .read(walletActionsProvider)
          .allocateBatchToPockets(transfers, walletId: widget.walletId);
    }

    AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);
    if (mounted) Navigator.of(context).pop(true);
  }

  String _applyButtonLabel(
    DeficitTopUpPlan deficitPlan,
    IncomeAllocationResult calc,
  ) {
    if (deficitPlan.tambalTotal > 0 && calc.allocatedTotal > 0) {
      return 'Terapkan (Tambal + ${calc.allocatedPercent}% Pos)';
    }
    if (deficitPlan.tambalTotal > 0) {
      return 'Tambal Pos Minus (${CurrencyFormatter.formatCompact(deficitPlan.tambalTotal)})';
    }
    if (calc.allocatedTotal > 0) {
      return 'Terapkan (${calc.allocatedPercent}% ke Pos)';
    }
    return 'Simpan ke Belum Dialokasikan';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final livePockets = ref.watch(allActivePocketsProvider).valueOrNull;
    final activePockets = _resolvePockets(livePockets);
    final deficitPlan = computeDeficitTopUpPlan(
      incomeAmount: widget.incomeAmount,
      pockets: activePockets,
      enabled: _autoTambal,
    );
    final calc = _calcFor(deficitPlan.distributableAmount);

    final negativePockets = activePockets.where((p) => p.balance < 0).toList();
    final sweepableSources = activePockets
        .where((p) => p.balance > 0 && !_isSavingsPocket(p))
        .toList();
    final canSweep = sweepableSources.isNotEmpty && activePockets.length >= 2;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Lewati',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.of(context).pop(false),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Bagi Pemasukan (%)', style: tt.titleLarge),
                            Text(
                              '${widget.walletName} • ${CurrencyFormatter.format(widget.incomeAmount)}',
                              style: tt.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: _splitEqually,
                        child: const Text('Bagi rata'),
                      ),
                      TextButton(onPressed: _resetAll, child: const Text('0%')),
                    ],
                  ),
                ),

                // Bar Proporsi Visual Live (Pos Budget + Belum Dialokasikan)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Dialokasikan: ${calc.allocatedPercent}%',
                                style: tt.labelLarge?.copyWith(
                                  color: cs.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                'Belum Dialokasikan: ${calc.unallocatedPercent}%',
                                style: tt.labelMedium?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                          if (deficitPlan.tambalTotal > 0) ...[
                            const SizedBox(height: 4),
                            Text(
                              'Tambal minus: ${CurrencyFormatter.format(deficitPlan.tambalTotal)} • Dibagi %: ${CurrencyFormatter.format(deficitPlan.distributableAmount)}',
                              style: tt.labelSmall?.copyWith(
                                color: AppColors.warning(context),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: SizedBox(
                              height: 12,
                              child: Row(
                                children: [
                                  for (final p in activePockets)
                                    if ((calc.percentByPocketId[p.pocket.id] ??
                                            0) >
                                        0)
                                      Expanded(
                                        flex:
                                            calc.percentByPocketId[p
                                                .pocket
                                                .id] ??
                                            0,
                                        child: Container(
                                          color: Color(p.pocket.color),
                                        ),
                                      ),
                                  if (calc.unallocatedPercent > 0)
                                    Expanded(
                                      flex: calc.unallocatedPercent,
                                      child: Container(
                                        color: cs.surfaceContainerHighest,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // Daftar Pos Budget + Auto-Tambal + Sapu Sisa + Kartu "Belum Dialokasikan"
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                    children: [
                      if (negativePockets.isNotEmpty) ...[
                        _buildAutoTambalCard(
                          context,
                          negativePockets: negativePockets,
                          plan: deficitPlan,
                        ),
                        const SizedBox(height: 10),
                      ],
                      if (canSweep) ...[
                        _buildSweepBannerCard(
                          context,
                          activePockets: activePockets,
                          sweepableSources: sweepableSources,
                        ),
                        const SizedBox(height: 10),
                      ],
                      for (final p in activePockets) ...[
                        _buildPocketRowCard(
                          context,
                          p,
                          calc,
                          tambalAmt:
                              deficitPlan.tambalByPocketId[p.pocket.id] ?? 0,
                        ),
                        const SizedBox(height: 10),
                      ],

                      // Kategori Khusus: Belum Dialokasikan (Unallocated / Saldo Bebas)
                      Card(
                        color: cs.surfaceContainerLow,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                          side: BorderSide(color: cs.outlineVariant),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  CircleAvatar(
                                    radius: 18,
                                    backgroundColor: cs.surfaceContainerHighest,
                                    child: Icon(
                                      Icons.inbox_outlined,
                                      size: 20,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Belum Dialokasikan (Saldo Bebas)',
                                          style: tt.titleSmall?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        Text(
                                          'Otomatis menampung sisa persentase yang belum ditentukan posnya',
                                          style: tt.bodySmall?.copyWith(
                                            color: cs.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        '${calc.unallocatedPercent}%',
                                        style: tt.titleMedium?.copyWith(
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      Text(
                                        '+${CurrencyFormatter.format(calc.unallocatedAmount)}',
                                        style: tt.labelMedium?.copyWith(
                                          color: cs.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          'Ingat persentase ini untuk ${widget.walletName}',
                        ),
                        subtitle: const Text(
                          'Otomatis terisi saat ada pemasukan berikutnya di saku ini',
                        ),
                        value: _rememberTemplate,
                        onChanged: (v) => setState(() => _rememberTemplate = v),
                      ),
                    ],
                  ),
                ),

                // Sticky Bottom Bar
                SafeArea(
                  top: false,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                    decoration: BoxDecoration(
                      color: Theme.of(context).scaffoldBackgroundColor,
                      border: Border(
                        top: BorderSide(
                          color: cs.outlineVariant.withValues(alpha: 0.4),
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        OutlinedButton(
                          onPressed: _saving
                              ? null
                              : () => Navigator.of(context).pop(false),
                          child: const Text('Lewati'),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _saving ? null : _apply,
                            icon: _saving
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.pie_chart_rounded, size: 18),
                            label: Text(_applyButtonLabel(deficitPlan, calc)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildAutoTambalCard(
    BuildContext context, {
    required List<PocketWithBalance> negativePockets,
    required DeficitTopUpPlan plan,
  }) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final expenseColor = AppColors.expense(context);
    final bgColor = _autoTambal
        ? AppColors.warningContainer(context).withValues(alpha: 0.55)
        : cs.surfaceContainerLow;
    final borderColor = _autoTambal
        ? AppColors.warning(context).withValues(alpha: 0.45)
        : cs.outlineVariant;

    return Card(
      color: bgColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: borderColor),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 17,
                  backgroundColor:
                      (_autoTambal
                              ? AppColors.warning(context)
                              : cs.onSurfaceVariant)
                          .withValues(alpha: 0.16),
                  child: Icon(
                    Icons.healing_rounded,
                    size: 19,
                    color: _autoTambal
                        ? AppColors.warning(context)
                        : cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Tambal pos minus dulu (${CurrencyFormatter.format(plan.totalDeficit)})',
                        style: tt.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        _autoTambal
                            ? (plan.distributableAmount > 0
                                  ? 'Sisa ${CurrencyFormatter.format(plan.distributableAmount)} lalu dibagi sesuai %'
                                  : 'Seluruh pemasukan dipakai menutup pos minus')
                            : 'Nonaktif — pemasukan langsung dibagi sesuai %',
                        style: tt.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: _autoTambal,
                  onChanged: (v) {
                    AppHaptics.selection(
                      ref.read(settingsProvider).hapticsEnabled,
                    );
                    setState(() => _autoTambal = v);
                  },
                ),
              ],
            ),
            if (_autoTambal) ...[
              const SizedBox(height: 8),
              Divider(
                height: 1,
                color: cs.outlineVariant.withValues(alpha: 0.5),
              ),
              const SizedBox(height: 8),
              for (final p in negativePockets) ...[
                Builder(
                  builder: (_) {
                    final give = plan.tambalByPocketId[p.pocket.id] ?? 0;
                    final after = p.balance + give;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: Color(p.pocket.color),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${p.pocket.name} (${CurrencyFormatter.format(p.balance)})',
                              style: tt.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            give > 0
                                ? '+${CurrencyFormatter.format(give)} → ${CurrencyFormatter.format(after)}'
                                : 'Belum tertambal',
                            style: tt.labelSmall?.copyWith(
                              color: give > 0 && after == 0
                                  ? AppColors.income(context)
                                  : expenseColor,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
              if (plan.isCapped) ...[
                const SizedBox(height: 6),
                Text(
                  'Pemasukan belum cukup menutup seluruh minus; ditambal sebagian dulu sesuai urutan pos.',
                  style: tt.labelSmall?.copyWith(color: expenseColor),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSweepBannerCard(
    BuildContext context, {
    required List<PocketWithBalance> activePockets,
    required List<PocketWithBalance> sweepableSources,
  }) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final incomeColor = AppColors.income(context);
    final totalLeftover = sweepableSources.fold<int>(
      0,
      (sum, p) => sum + p.balance,
    );
    final previewNames = sweepableSources
        .take(2)
        .map((p) => p.pocket.name)
        .join(', ');
    final moreSuffix = sweepableSources.length > 2
        ? ' +${sweepableSources.length - 2} pos'
        : '';

    return Card(
      color: AppColors.incomeContainer(context).withValues(alpha: 0.45),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: incomeColor.withValues(alpha: 0.35)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: _saving ? null : () => _openSweepDialog(activePockets),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
          child: Row(
            children: [
              CircleAvatar(
                radius: 17,
                backgroundColor: incomeColor.withValues(alpha: 0.16),
                child: Icon(
                  Icons.cleaning_services_rounded,
                  size: 18,
                  color: incomeColor,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sapu Sisa Bulan Lalu ke Tabungan',
                      style: tt.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Sisa ${CurrencyFormatter.format(totalLeftover)} di $previewNames$moreSuffix',
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonal(
                onPressed: _saving
                    ? null
                    : () => _openSweepDialog(activePockets),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                child: const Text('Sapu'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPocketRowCard(
    BuildContext context,
    PocketWithBalance pocketItem,
    IncomeAllocationResult calc, {
    int tambalAmt = 0,
  }) {
    final id = pocketItem.pocket.id;
    final pct = _percents[id] ?? 0;
    final maxAllowed = _maxAllowedFor(id);
    final amt = calc.amountByPocketId[id] ?? 0;
    final totalAdded = tambalAmt + amt;
    final nextBalance = pocketItem.balance + totalAdded;
    final color = Color(pocketItem.pocket.color);
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: color.withValues(alpha: 0.16),
                  child: Icon(
                    AppIcons.fromKey(pocketItem.pocket.icon),
                    size: 20,
                    color: color,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              pocketItem.pocket.name,
                              style: tt.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (tambalAmt > 0) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.warningContainer(context),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'Tambal +${CurrencyFormatter.formatCompact(tambalAmt)}',
                                style: tt.labelSmall?.copyWith(
                                  color: AppColors.warning(context),
                                  fontWeight: FontWeight.w700,
                                  fontSize: 10,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      Text(
                        'Saldo: ${CurrencyFormatter.format(pocketItem.balance)} → ${CurrencyFormatter.format(nextBalance)}',
                        style: tt.bodySmall?.copyWith(
                          color: nextBalance < 0
                              ? AppColors.expense(context)
                              : cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 72,
                  child: TextField(
                    controller: _pctCtrls[id],
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(3),
                    ],
                    decoration: const InputDecoration(
                      suffixText: '%',
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                    ),
                    onChanged: (raw) {
                      final parsed = int.tryParse(raw) ?? 0;
                      _setPercent(
                        id,
                        parsed,
                        updateController: parsed > maxAllowed,
                      );
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: color,
                      thumbColor: color,
                      overlayColor: color.withValues(alpha: 0.16),
                    ),
                    child: Slider(
                      value: pct.toDouble(),
                      min: 0,
                      max: 100,
                      divisions: 100,
                      onChanged: (v) {
                        _setPercent(id, v.round());
                      },
                    ),
                  ),
                ),
                SizedBox(
                  width: 96,
                  child: Text(
                    '+${CurrencyFormatter.formatCompact(amt)}',
                    textAlign: TextAlign.end,
                    style: tt.labelLarge?.copyWith(
                      color: amt > 0 ? color : cs.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final preset in const [10, 20, 30, 50])
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: Text('$preset%', style: tt.labelSmall),
                    onPressed: () {
                      AppHaptics.selection(
                        ref.read(settingsProvider).hapticsEnabled,
                      );
                      _setPercent(id, preset);
                    },
                  ),
                if (calc.unallocatedPercent > 0)
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      'Isi sisa (${pct + calc.unallocatedPercent}%)',
                      style: tt.labelSmall,
                    ),
                    onPressed: () {
                      AppHaptics.selection(
                        ref.read(settingsProvider).hapticsEnabled,
                      );
                      _setPercent(id, pct + calc.unallocatedPercent);
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SweepLeftoverDialog extends ConsumerStatefulWidget {
  const _SweepLeftoverDialog({required this.pockets});

  final List<PocketWithBalance> pockets;

  @override
  ConsumerState<_SweepLeftoverDialog> createState() =>
      _SweepLeftoverDialogState();
}

class _SweepLeftoverDialogState extends ConsumerState<_SweepLeftoverDialog> {
  final _amountCtrl = TextEditingController();
  late int _sourceId;
  late int _targetId;
  bool _submitting = false;

  List<PocketWithBalance> get _positiveSources =>
      widget.pockets.where((p) => p.balance > 0).toList();

  PocketWithBalance get _sourcePocket => widget.pockets.firstWhere(
    (p) => p.pocket.id == _sourceId,
    orElse: () => _positiveSources.first,
  );

  PocketWithBalance get _targetPocket => widget.pockets.firstWhere(
    (p) => p.pocket.id == _targetId,
    orElse: () => widget.pockets.firstWhere((p) => p.pocket.id != _sourceId),
  );

  @override
  void initState() {
    super.initState();
    final nonSavingsPositive =
        _positiveSources.where((p) => !_isSavingsPocket(p)).toList()
          ..sort((a, b) => b.balance.compareTo(a.balance));
    final defaultSource = nonSavingsPositive.isNotEmpty
        ? nonSavingsPositive.first
        : _positiveSources.first;
    _sourceId = defaultSource.pocket.id;
    final defaultTarget = _suggestSweepTarget(
      widget.pockets,
      excludePocketId: _sourceId,
    );
    _targetId = defaultTarget!.pocket.id;
    _setAmount(defaultSource.balance);
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  void _setAmount(int amount) {
    final safe = amount < 0 ? 0 : amount;
    _amountCtrl.text = safe == 0
        ? ''
        : CurrencyFormatter.format(safe, withSymbol: false);
    _amountCtrl.selection = TextSelection.collapsed(
      offset: _amountCtrl.text.length,
    );
  }

  void _onSourceChanged(int? newId) {
    if (newId == null || newId == _sourceId) return;
    setState(() {
      _sourceId = newId;
      if (_targetId == _sourceId) {
        final nextTarget = _suggestSweepTarget(
          widget.pockets,
          excludePocketId: _sourceId,
        );
        if (nextTarget != null) {
          _targetId = nextTarget.pocket.id;
        }
      }
      _setAmount(_sourcePocket.balance);
    });
  }

  Future<void> _confirm() async {
    if (_submitting) return;
    final source = _sourcePocket;
    final target = _targetPocket;
    final amount = AmountParser.parse(_amountCtrl.text) ?? 0;
    if (amount <= 0 || amount > source.balance || _sourceId == _targetId) {
      return;
    }

    setState(() => _submitting = true);
    await ref
        .read(walletActionsProvider)
        .sweepPocketToPocket(
          fromPocketId: _sourceId,
          toPocketId: _targetId,
          amount: amount,
          note: 'Sapu sisa ${source.pocket.name} ke ${target.pocket.name}',
        );
    AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);
    if (mounted) {
      Navigator.of(context).pop((
        amount: amount,
        fromName: source.pocket.name,
        toName: target.pocket.name,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final source = _sourcePocket;
    final target = _targetPocket;
    final targetChoices = widget.pockets
        .where((p) => p.pocket.id != _sourceId)
        .toList();
    final parsedAmount = AmountParser.parse(_amountCtrl.text) ?? 0;
    final exceeds = parsedAmount > source.balance;
    final canConfirm =
        !_submitting && parsedAmount > 0 && !exceeds && _sourceId != _targetId;

    final keep100Amt = source.balance - 100000;
    final keep200Amt = source.balance - 200000;

    return AlertDialog(
      title: Row(
        children: [
          Icon(
            Icons.cleaning_services_rounded,
            size: 22,
            color: AppColors.income(context),
          ),
          const SizedBox(width: 8),
          const Expanded(child: Text('Sapu Sisa ke Tabungan')),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Pindahkan sisa budget bulan lalu sebelum membagi pemasukan baru.',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            Text('Dari Pos (Sumber)', style: tt.labelMedium),
            const SizedBox(height: 6),
            DropdownButtonFormField<int>(
              key: ValueKey('sweep_src_$_sourceId'),
              initialValue: _sourceId,
              isExpanded: true,
              items: [
                for (final p in _positiveSources)
                  DropdownMenuItem(
                    value: p.pocket.id,
                    child: Row(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: Color(p.pocket.color),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            p.pocket.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          CurrencyFormatter.format(p.balance),
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              onChanged: _submitting ? null : _onSourceChanged,
            ),
            const SizedBox(height: 12),
            Text('Ke Pos (Tujuan)', style: tt.labelMedium),
            const SizedBox(height: 6),
            DropdownButtonFormField<int>(
              key: ValueKey('sweep_dst_${_sourceId}_$_targetId'),
              initialValue: _targetId,
              isExpanded: true,
              items: [
                for (final p in targetChoices)
                  DropdownMenuItem(
                    value: p.pocket.id,
                    child: Row(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: Color(p.pocket.color),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            p.pocket.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          CurrencyFormatter.format(p.balance),
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              onChanged: _submitting
                  ? null
                  : (v) {
                      if (v != null) setState(() => _targetId = v);
                    },
            ),
            const SizedBox(height: 12),
            Text('Nominal yang Disapu', style: tt.labelMedium),
            const SizedBox(height: 6),
            TextField(
              controller: _amountCtrl,
              enabled: !_submitting,
              keyboardType: TextInputType.number,
              inputFormatters: [ThousandsSeparatorInputFormatter()],
              decoration: InputDecoration(
                prefixText: 'Rp ',
                hintText: '0',
                errorText: exceeds
                    ? 'Melebihi saldo ${CurrencyFormatter.format(source.balance)}'
                    : null,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: const Text('Semua'),
                  selected: parsedAmount == source.balance,
                  onSelected: _submitting
                      ? null
                      : (_) {
                          AppHaptics.selection(
                            ref.read(settingsProvider).hapticsEnabled,
                          );
                          setState(() => _setAmount(source.balance));
                        },
                ),
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: const Text('Sisakan 100rb'),
                  selected: keep100Amt > 0 && parsedAmount == keep100Amt,
                  onSelected: _submitting || keep100Amt <= 0
                      ? null
                      : (_) {
                          AppHaptics.selection(
                            ref.read(settingsProvider).hapticsEnabled,
                          );
                          setState(() => _setAmount(keep100Amt));
                        },
                ),
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: const Text('Sisakan 200rb'),
                  selected: keep200Amt > 0 && parsedAmount == keep200Amt,
                  onSelected: _submitting || keep200Amt <= 0
                      ? null
                      : (_) {
                          AppHaptics.selection(
                            ref.read(settingsProvider).hapticsEnabled,
                          );
                          setState(() => _setAmount(keep200Amt));
                        },
                ),
              ],
            ),
            if (parsedAmount > 0 && !exceeds) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${source.pocket.name}: ${CurrencyFormatter.format(source.balance)} → ${CurrencyFormatter.format(source.balance - parsedAmount)}',
                      style: tt.bodySmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${target.pocket.name}: ${CurrencyFormatter.format(target.balance)} → ${CurrencyFormatter.format(target.balance + parsedAmount)}',
                      style: tt.bodySmall?.copyWith(
                        color: AppColors.income(context),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: canConfirm ? _confirm : null,
          child: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Sapu Sekarang'),
        ),
      ],
    );
  }
}
