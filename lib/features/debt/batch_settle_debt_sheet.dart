import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/utils/amount_parser.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/haptics.dart';
import 'package:sakuin/core/utils/thousands_input_formatter.dart';
import 'package:sakuin/core/widgets/attachment_picker_card.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/core/widgets/nominal_shortcut_bar.dart';
import 'package:sakuin/features/category/category_providers.dart';
import 'package:sakuin/features/debt/debt_providers.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

/// Tampilkan bottom sheet untuk melunasi beberapa catatan hutang/piutang sekaligus
/// dalam 1 transaksi atomik dengan 1 lampiran bukti transfer yang sama.
Future<bool?> showBatchSettleDebtSheet(
  BuildContext context, {
  String initialDirection = 'i_owe',
  int? personId,
  String? personName,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _BatchSettleDebtSheet(
      initialDirection: initialDirection,
      lockedPersonId: personId,
      lockedPersonName: personName,
    ),
  );
}

class _BatchSettleDebtSheet extends ConsumerStatefulWidget {
  const _BatchSettleDebtSheet({
    required this.initialDirection,
    this.lockedPersonId,
    this.lockedPersonName,
  });

  final String initialDirection;
  final int? lockedPersonId;
  final String? lockedPersonName;

  @override
  ConsumerState<_BatchSettleDebtSheet> createState() =>
      _BatchSettleDebtSheetState();
}

class _BatchSettleDebtSheetState extends ConsumerState<_BatchSettleDebtSheet> {
  late String _direction;
  int? _filterPersonId;
  final Set<int> _selectedIds = {};
  final Map<int, int> _customAmounts = {};
  final Map<int, int?> _customCategoryIds = {};

  bool _affectWallet = true;
  int? _walletId;
  int? _pocketId;
  bool _recordAsExpense = true;
  int? _defaultCategoryId;
  DateTime _paidAt = DateTime.now();
  String? _attachmentPath;
  bool _saving = false;
  bool _initializedSelection = false;

  final _noteCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _direction = widget.initialDirection;
    _filterPersonId = widget.lockedPersonId;
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  int _amountFor(DebtWithSummary item) =>
      _customAmounts[item.debt.id] ?? item.remaining;

  Future<void> _editItemAmount(
    BuildContext context,
    DebtWithSummary item,
    bool haptics,
  ) async {
    final ctrl = TextEditingController(
      text: CurrencyFormatter.format(_amountFor(item), withSymbol: false),
    );
    final updated = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text(
            item.debt.note.isNotEmpty
                ? item.debt.note
                : '${item.person.name} (${CurrencyFormatter.format(item.remaining)})',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Sisa hutang: ${CurrencyFormatter.format(item.remaining)}',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                autofocus: true,
                keyboardType: TextInputType.number,
                inputFormatters: [ThousandsSeparatorInputFormatter()],
                decoration: const InputDecoration(
                  labelText: 'Nominal bayar untuk item ini',
                  prefixText: 'Rp ',
                ),
              ),
              const SizedBox(height: 8),
              NominalShortcutBar(
                controller: ctrl,
                hapticsEnabled: haptics,
                onChanged: () => setDlgState(() {}),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () {
                final val = AmountParser.parse(ctrl.text) ?? 0;
                if (val <= 0) return;
                Navigator.pop(ctx, val);
              },
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (updated != null && mounted) {
      setState(() {
        _customAmounts[item.debt.id] = updated;
        _selectedIds.add(item.debt.id);
      });
    }
  }

  Future<void> _pickItemCategory(
    BuildContext context,
    DebtWithSummary item,
    List<Category> categories,
  ) async {
    final current = _customCategoryIds[item.debt.id] ?? _defaultCategoryId;
    final picked = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          NeobankSheetHeader(
            title:
                'Kategori untuk "${item.debt.note.isNotEmpty ? item.debt.note : item.person.name}"',
            padding: const EdgeInsets.fromLTRB(4, 4, 0, 12),
          ),
          NeobankGroupedCard(
            radius: 16,
            children: [
              for (final c in categories)
                ListTile(
                  title: Text(c.name),
                  trailing: c.id == current
                      ? Icon(Icons.check_rounded, color: AppColors.accent(ctx))
                      : null,
                  onTap: () => Navigator.pop(ctx, c.id),
                ),
            ],
          ),
        ],
      ),
    );
    if (picked != null && mounted) {
      setState(() => _customCategoryIds[item.debt.id] = picked);
    }
  }

  Future<void> _submit(
    List<DebtWithSummary> candidates,
    List<WalletWithBalance> wallets,
  ) async {
    final selected = candidates
        .where((d) => _selectedIds.contains(d.debt.id) && _amountFor(d) > 0)
        .toList();
    if (selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih minimal 1 catatan untuk dilunasi')),
      );
      return;
    }

    final isIOwe = _direction == 'i_owe';
    final chosenWalletId = (_affectWallet && wallets.isNotEmpty)
        ? _walletId
        : null;
    if (_affectWallet && chosenWalletId == null && wallets.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih dompet terlebih dahulu')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final inputs = [
        for (final d in selected)
          BatchSettleDebtItemInput(
            debtId: d.debt.id,
            amount: _amountFor(d),
            categoryId: _customCategoryIds[d.debt.id] ?? _defaultCategoryId,
            itemName: d.debt.note.trim().isNotEmpty
                ? d.debt.note.trim()
                : 'Bayar Hutang ${d.person.name}',
          ),
      ];
      final total = inputs.fold<int>(0, (s, e) => s + e.amount);

      await ref
          .read(debtActionsProvider)
          .batchSettleDebts(
            selectedDebts: selected,
            items: inputs,
            paidAt: _paidAt,
            walletId: chosenWalletId,
            pocketId: chosenWalletId == null ? null : _pocketId,
            recordAsExpense:
                isIOwe && chosenWalletId != null && _recordAsExpense,
            defaultCategoryId: _defaultCategoryId,
            note: _noteCtrl.text.trim(),
            attachmentPath: _attachmentPath,
          );

      final haptics = ref.read(settingsProvider).hapticsEnabled;
      AppHaptics.medium(haptics);

      if (mounted) {
        Navigator.of(context).pop(true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Berhasil melunasi ${selected.length} catatan (${CurrencyFormatter.format(total)}) sekaligus',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final allDebts = ref.watch(allDebtsProvider).valueOrNull ?? const [];
    final wallets =
        ref.watch(walletsWithBalancesProvider).valueOrNull ?? const [];
    final pockets = ref.watch(allActivePocketsProvider).valueOrNull ?? const [];
    final expenseCategories =
        ref.watch(expenseCategoriesProvider).valueOrNull ?? const [];
    final haptics = ref.watch(settingsProvider).hapticsEnabled;

    if (_walletId == null && wallets.isNotEmpty) {
      _walletId = wallets.first.wallet.id;
    }
    if (_defaultCategoryId == null && expenseCategories.isNotEmpty) {
      _defaultCategoryId =
          expenseCategories
              .where((c) => c.name.toLowerCase().contains('makanan'))
              .firstOrNull
              ?.id ??
          expenseCategories.first.id;
    }

    final openInDirection = allDebts
        .where(
          (d) =>
              d.debt.status == 'open' &&
              d.remaining > 0 &&
              d.debt.direction == _direction,
        )
        .toList();

    final peopleMap = <int, Person>{};
    for (final d in openInDirection) {
      peopleMap[d.person.id] = d.person;
    }
    final uniquePeople = peopleMap.values.toList()
      ..sort((a, b) => a.name.compareTo(b.name));

    if (_filterPersonId != null &&
        widget.lockedPersonId == null &&
        !peopleMap.containsKey(_filterPersonId)) {
      _filterPersonId = null;
    }

    final candidates = _filterPersonId == null
        ? openInDirection
        : openInDirection.where((d) => d.person.id == _filterPersonId).toList();

    if (!_initializedSelection && candidates.isNotEmpty) {
      _initializedSelection = true;
      if (widget.lockedPersonId != null) {
        _selectedIds.addAll(candidates.map((d) => d.debt.id));
      }
    }

    final selectedCandidates = candidates
        .where((d) => _selectedIds.contains(d.debt.id))
        .toList();
    final totalSelected = selectedCandidates.fold<int>(
      0,
      (s, d) => s + _amountFor(d),
    );
    final isIOwe = _direction == 'i_owe';
    final selectedWallet = wallets
        .where((w) => w.wallet.id == _walletId)
        .firstOrNull;
    final categoryNameById = {for (final c in expenseCategories) c.id: c.name};

    final tt = Theme.of(context).textTheme;
    final directionAccent = isIOwe
        ? AppColors.expense(context)
        : AppColors.income(context);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            NeobankSheetHeader(
              title: widget.lockedPersonName != null
                  ? 'Lunasi Sekaligus • ${widget.lockedPersonName}'
                  : 'Bayar Sekaligus',
              subtitle: 'Pilih beberapa item untuk dibayar dalam 1 transaksi dengan 1 bukti yang sama.',
              padding: const EdgeInsets.fromLTRB(0, 4, 0, 14),
            ),

            // Pilih arah Hutang Saya / Piutang
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'i_owe', label: Text('Hutang Saya')),
                  ButtonSegment(value: 'they_owe', label: Text('Piutang')),
                ],
                selected: {_direction},
                onSelectionChanged: (s) => setState(() {
                  _direction = s.first;
                  _selectedIds.clear();
                  _customAmounts.clear();
                  _initializedSelection = false;
                }),
              ),
            ),

            if (widget.lockedPersonId == null && uniquePeople.length > 1) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<int?>(
                key: ValueKey('batch_person_$_filterPersonId'),
                initialValue: _filterPersonId,
                decoration: const InputDecoration(
                  labelText: 'Filter berdasarkan orang',
                  isDense: true,
                ),
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('Semua Orang'),
                  ),
                  for (final p in uniquePeople)
                    DropdownMenuItem<int?>(value: p.id, child: Text(p.name)),
                ],
                onChanged: (v) => setState(() {
                  _filterPersonId = v;
                  _selectedIds.clear();
                }),
              ),
            ],

            const SizedBox(height: 14),
            if (candidates.isEmpty)
              NeobankCard(
                padding: const EdgeInsets.all(20),
                radius: 16,
                color: AppColors.surfaceSubtle(context),
                child: Text(
                  isIOwe
                      ? 'Tidak ada hutang aktif yang bisa dipilih.'
                      : 'Tidak ada piutang aktif yang bisa dipilih.',
                  style: tt.bodyMedium?.copyWith(
                    color: AppColors.textMuted(context),
                  ),
                ),
              )
            else ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Pilih Item (${selectedCandidates.length}/${candidates.length})',
                    style: tt.titleSmall,
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        if (selectedCandidates.length == candidates.length) {
                          _selectedIds.clear();
                        } else {
                          _selectedIds.addAll(candidates.map((d) => d.debt.id));
                        }
                      });
                    },
                    child: Text(
                      selectedCandidates.length == candidates.length
                          ? 'Batal semua'
                          : 'Pilih semua',
                    ),
                  ),
                ],
              ),
              NeobankGroupedCard(
                radius: 16,
                dividerIndent: 12,
                dividerEndIndent: 12,
                children: [
                  for (final item in candidates)
                    Builder(
                      builder: (_) {
                        final checked = _selectedIds.contains(item.debt.id);
                        final payAmt = _amountFor(item);
                        final isPartial = payAmt != item.remaining;
                        final itemCatId =
                            _customCategoryIds[item.debt.id] ??
                            _defaultCategoryId;
                        final itemCatName = itemCatId != null
                            ? categoryNameById[itemCatId]
                            : null;

                        return CheckboxListTile(
                          value: checked,
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          onChanged: (v) {
                            setState(() {
                              if (v == true) {
                                _selectedIds.add(item.debt.id);
                              } else {
                                _selectedIds.remove(item.debt.id);
                              }
                            });
                          },
                          title: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.debt.note.isNotEmpty
                                      ? item.debt.note
                                      : (isIOwe
                                            ? 'Hutang ke ${item.person.name}'
                                            : 'Piutang dari ${item.person.name}'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: tt.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () =>
                                    _editItemAmount(context, item, haptics),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        CurrencyFormatter.format(payAmt),
                                        style: tt.labelLarge?.copyWith(
                                          color: directionAccent,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Icon(
                                        Icons.edit_outlined,
                                        size: 13,
                                        color: AppColors.textMuted(context),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          subtitle: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '${item.person.name} • ${AppDateUtils.formatShortDate(DateTime.fromMillisecondsSinceEpoch(item.debt.createdAt).toLocal())}${isPartial ? ' (sisa ${CurrencyFormatter.format(item.remaining)})' : ''}',
                                style: tt.bodySmall?.copyWith(
                                  color: AppColors.textMuted(context),
                                ),
                              ),
                              if (checked &&
                                  isIOwe &&
                                  _affectWallet &&
                                  _recordAsExpense &&
                                  expenseCategories.isNotEmpty)
                                InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () => _pickItemCategory(
                                    context,
                                    item,
                                    expenseCategories,
                                  ),
                                  child: NeobankStatusPill(
                                    label: itemCatName ?? 'Kategori',
                                    color: AppColors.accent(context),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                ],
              ),
              const SizedBox(height: 14),

              // Ringkasan Total Gabungan
              NeobankCard(
                padding: const EdgeInsets.all(16),
                radius: 16,
                color: AppColors.surfaceSubtle(context),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Total Bayar (${selectedCandidates.length} item)',
                      style: tt.titleSmall,
                    ),
                    Text(
                      CurrencyFormatter.format(totalSelected),
                      style: tt.titleLarge?.copyWith(
                        color: directionAccent,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              NeobankGroupedCard(
                radius: 16,
                children: [
                  ListTile(
                    leading: const Icon(Icons.calendar_today_rounded, size: 20),
                    title: const Text('Tanggal bayar'),
                    trailing: Text(
                      AppDateUtils.formatShortDate(_paidAt),
                      style: tt.bodyMedium?.copyWith(
                        color: AppColors.textMuted(context),
                      ),
                    ),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _paidAt,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null) setState(() => _paidAt = picked);
                    },
                  ),
                  SwitchListTile(
                    title: const Text('Catat ke dompet'),
                    subtitle: Text(
                      isIOwe
                          ? 'Saldo dompet hanya terpotong 1x sebesar total gabungan'
                          : 'Menambah saldo dompet penerima sebesar total gabungan',
                    ),
                    value: _affectWallet,
                    onChanged: wallets.isEmpty
                        ? null
                        : (v) => setState(() => _affectWallet = v),
                  ),
                ],
              ),
              if (_affectWallet && wallets.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  key: ValueKey('batch_wallet_$_walletId'),
                  initialValue: _walletId,
                  decoration: const InputDecoration(labelText: 'Dompet'),
                  items: [
                    for (final wb in wallets)
                      DropdownMenuItem(
                        value: wb.wallet.id,
                        child: Text(
                          '${wb.wallet.name} (${CurrencyFormatter.formatCompact(wb.balance)})',
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _walletId = v),
                ),
                if (selectedWallet != null && totalSelected > 0) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle(context),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border(context)),
                    ),
                    child: Text(
                      isIOwe
                          ? 'Saldo ${selectedWallet.wallet.name}: ${CurrencyFormatter.format(selectedWallet.balance)} → ${CurrencyFormatter.format(selectedWallet.balance - totalSelected)}'
                          : 'Saldo ${selectedWallet.wallet.name}: ${CurrencyFormatter.format(selectedWallet.balance)} → ${CurrencyFormatter.format(selectedWallet.balance + totalSelected)}',
                      style: tt.bodySmall?.copyWith(
                        color: directionAccent,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
                if (pockets.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int?>(
                    key: ValueKey('batch_pocket_$_pocketId'),
                    initialValue: _pocketId,
                    decoration: const InputDecoration(
                      labelText: 'Pos Budget (opsional)',
                    ),
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('Saldo Bebas'),
                      ),
                      for (final p in pockets)
                        DropdownMenuItem<int?>(
                          value: p.pocket.id,
                          child: Text(
                            '${p.pocket.name} (${CurrencyFormatter.formatCompact(p.balance)})',
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() => _pocketId = v),
                  ),
                ],
                if (isIOwe) ...[
                  const SizedBox(height: 12),
                  NeobankCard(
                    padding: EdgeInsets.zero,
                    radius: 16,
                    child: SwitchListTile(
                      title: const Text('Catat sebagai Pengeluaran per Item'),
                      subtitle: const Text(
                        'Disimpan dalam 1 grup transaksi pecahan dengan bukti yang sama (dompet dipotong 1x)',
                      ),
                      value: _recordAsExpense,
                      onChanged: (v) => setState(() => _recordAsExpense = v),
                    ),
                  ),
                  if (_recordAsExpense && expenseCategories.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      key: ValueKey('batch_def_cat_$_defaultCategoryId'),
                      initialValue: _defaultCategoryId,
                      decoration: const InputDecoration(
                        labelText:
                            'Kategori Default (bisa ubah per item di atas)',
                      ),
                      items: [
                        for (final cat in expenseCategories)
                          DropdownMenuItem(
                            value: cat.id,
                            child: Text(cat.name),
                          ),
                      ],
                      onChanged: (v) => setState(() => _defaultCategoryId = v),
                    ),
                  ],
                ],
              ],
              const SizedBox(height: 12),

              // Lampiran 1 bukti transaksi bersama
              AttachmentPickerCard(
                attachmentPath: _attachmentPath,
                caption: 'Bukti Pelunasan Gabungan',
                onChanged: (path) => setState(() => _attachmentPath = path),
              ),
              const SizedBox(height: 12),

              TextField(
                controller: _noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Catatan bersama (opsional)',
                  hintText: 'Contoh: Transfer BCA sekaligus',
                ),
              ),
              const SizedBox(height: 20),

              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: (_saving || selectedCandidates.isEmpty)
                      ? null
                      : () => _submit(candidates, wallets),
                  icon: const Icon(Icons.done_all_rounded, size: 18),
                  label: Text(
                    _saving
                        ? 'Menyimpan...'
                        : 'Lunasi ${selectedCandidates.length} Item (${CurrencyFormatter.format(totalSelected)})',
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
