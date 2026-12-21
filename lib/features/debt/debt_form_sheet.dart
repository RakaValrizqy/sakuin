import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/utils/amount_parser.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/haptics.dart';
import 'package:sakuin/core/utils/template_adjustment_helper.dart';
import 'package:sakuin/core/utils/thousands_input_formatter.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/features/debt/debt_providers.dart';
import 'package:sakuin/features/template/template_apply_sheet.dart';
import 'package:sakuin/features/template/template_picker_sheet.dart';
import 'package:sakuin/features/template/template_providers.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

Future<int?> showDebtFormSheet(
  BuildContext context, {
  DebtWithSummary? existing,
  String initialDirection = 'they_owe',
  String? prefillPersonName,
}) {
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => DebtFormSheet(
      existing: existing,
      initialDirection: initialDirection,
      prefillPersonName: prefillPersonName,
    ),
  );
}

class DebtFormSheet extends ConsumerStatefulWidget {
  const DebtFormSheet({
    super.key,
    this.existing,
    this.initialDirection = 'they_owe',
    this.prefillPersonName,
  });

  final DebtWithSummary? existing;
  final String initialDirection;
  final String? prefillPersonName;

  @override
  ConsumerState<DebtFormSheet> createState() => _DebtFormSheetState();
}

class _DebtFormSheetState extends ConsumerState<DebtFormSheet> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  late String _direction;
  late DateTime _createdAt;
  DateTime? _dueDate;
  late bool _affectWallet;
  int? _walletId;
  int? _pocketId;
  bool _saving = false;
  TransactionTemplateWithItems? _selectedTemplate;
  List<TemplateItemInput>? _adjustedTemplateItems;
  bool _splitTemplatePerItem = true;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _nameCtrl.text = e.person.name;
      _phoneCtrl.text = e.person.phone ?? '';
      _amountCtrl.text = CurrencyFormatter.format(
        e.debt.principal,
        withSymbol: false,
      );
      _noteCtrl.text = e.debt.note;
      _direction = e.debt.direction;
      _createdAt = DateTime.fromMillisecondsSinceEpoch(e.debt.createdAt)
          .toLocal();
      _dueDate = e.debt.dueDate != null
          ? DateTime.fromMillisecondsSinceEpoch(e.debt.dueDate!).toLocal()
          : null;
      _affectWallet = e.debt.walletId != null;
      _walletId = e.debt.walletId;
      _pocketId = e.debt.pocketId;
    } else {
      _nameCtrl.text = widget.prefillPersonName ?? '';
      _direction = widget.initialDirection;
      _createdAt = DateTime.now();
      _affectWallet = false;
      _walletId = ref.read(settingsProvider).lastWalletId;
      _pocketId = null;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickTemplate() async {
    final existingAmt = AmountParser.parse(_amountCtrl.text);
    final picked = await showTemplatePickerSheet(
      context,
      filterType: 'expense',
      targetAmount: (existingAmt != null && existingAmt > 0)
          ? existingAmt
          : null,
      title: 'Isi Hutang dari Paket Transaksi',
      subtitle: 'Bisa dicatat sebagai 1 hutang gabungan atau dipisah tiap item agar mudah dilunasi sebagian.',
    );
    if (picked == null || !mounted) return;

    final wallets =
        ref.read(walletsWithBalancesProvider).valueOrNull ?? const [];
    final initialWId =
        _walletId ??
        picked.template.defaultWalletId ??
        (wallets.isNotEmpty ? wallets.first.wallet.id : 0);
    final res = await showApplyTemplateSheet(
      context,
      template: picked,
      wallets: wallets,
      initialWalletId: initialWId,
      initialActualAmount: (existingAmt != null && existingAmt > 0)
          ? existingAmt
          : picked.totalAmount,
      showWalletPicker: false,
      showCustomizeButton: false,
      primaryLabel: 'Pakai Paket',
    );
    if (res == null || !mounted) return;

    AppHaptics.selection(ref.read(settingsProvider).hapticsEnabled);
    final effectiveItems = res.adjustedItems;
    final itemSummary = effectiveItems
        .map(
          (it) =>
              it.quantity > 1 ? '${it.quantity}x ${it.itemName}' : it.itemName,
        )
        .join(', ');
    setState(() {
      _selectedTemplate = picked;
      _adjustedTemplateItems = res.wasAdjusted ? res.adjustedItems : null;
      _splitTemplatePerItem = effectiveItems.length > 1;
      _amountCtrl.text = CurrencyFormatter.format(
        res.actualAmount,
        withSymbol: false,
      );
      if (_noteCtrl.text.trim().isEmpty) {
        _noteCtrl.text = '${picked.template.name}: $itemSummary';
      }
      if (picked.template.defaultWalletId != null) {
        _walletId = picked.template.defaultWalletId;
      }
    });
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final amount = AmountParser.parse(_amountCtrl.text) ?? 0;
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Masukkan nama teman / kontak')),
      );
      return;
    }
    if (_selectedTemplate == null && amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Masukkan nominal lebih dari Rp 0')),
      );
      return;
    }

    setState(() => _saving = true);
    if (widget.existing == null &&
        _selectedTemplate != null &&
        _splitTemplatePerItem &&
        ((_adjustedTemplateItems?.length ?? _selectedTemplate!.items.length) >
            1)) {
      List<TemplateItemInput>? overrideItems = _adjustedTemplateItems;
      final currentItemsTotal = overrideItems != null
          ? overrideItems.fold<int>(0, (s, i) => s + i.amount)
          : _selectedTemplate!.totalAmount;
      if (amount > 0 && amount != currentItemsTotal) {
        overrideItems = TemplateAdjustmentHelper.adjustTemplateItems(
          _selectedTemplate!.items,
          actualTotal: amount,
          mode: TemplateAdjustmentHelper.defaultModeFor(
            templateTotal: _selectedTemplate!.totalAmount,
            actualTotal: amount,
          ),
        );
      }
      final ids = await ref
          .read(templateActionsProvider)
          .createDebtsFromTemplate(
            templateId: _selectedTemplate!.template.id,
            personName: name,
            personPhone: _phoneCtrl.text.trim(),
            direction: _direction,
            createdAt: _createdAt,
            dueDate: _dueDate,
            walletId: _affectWallet ? _walletId : null,
            pocketId: _affectWallet ? _pocketId : null,
            splitPerItem: true,
            extraNote: '',
            overrideItems: overrideItems,
          );
      AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);
      if (mounted) {
        Navigator.of(context).pop(ids.isNotEmpty ? ids.first : null);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${ids.length} catatan hutang dari paket "${_selectedTemplate!.template.name}" tersimpan',
            ),
          ),
        );
      }
      return;
    }

    if (amount <= 0) {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Masukkan nominal lebih dari Rp 0')),
      );
      return;
    }

    final id = await ref
        .read(debtActionsProvider)
        .saveDebt(
          existingId: widget.existing?.debt.id,
          personName: name,
          personPhone: _phoneCtrl.text.trim(),
          direction: _direction,
          principal: amount,
          note: _noteCtrl.text.trim(),
          createdAt: _createdAt,
          dueDate: _dueDate,
          walletId: _affectWallet ? _walletId : null,
          pocketId: _affectWallet ? _pocketId : null,
        );
    if (_selectedTemplate != null) {
      await ref
          .read(templateActionsProvider)
          .markTemplateUsed(_selectedTemplate!.template.id);
    }
    AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);
    if (mounted) Navigator.of(context).pop(id);
  }

  @override
  Widget build(BuildContext context) {
    final people = ref.watch(peopleProvider).valueOrNull ?? const [];
    final wallets =
        ref.watch(walletsWithBalancesProvider).valueOrNull ?? const [];
    final allPockets =
        ref.watch(allActivePocketsProvider).valueOrNull ?? const [];
    final hasTemplates =
        (ref.watch(transactionTemplatesProvider).valueOrNull ?? const []).any(
          (t) => t.template.type == 'expense',
        );
    if (_walletId == null && wallets.isNotEmpty) {
      _walletId = wallets.first.wallet.id;
    } else if (_walletId != null &&
        wallets.isNotEmpty &&
        !wallets.any((w) => w.wallet.id == _walletId)) {
      _walletId = wallets.first.wallet.id;
    }
    final walletPockets = allPockets;
    if (_pocketId != null &&
        !walletPockets.any((p) => p.pocket.id == _pocketId)) {
      _pocketId = null;
    }

    final query = _nameCtrl.text.trim().toLowerCase();
    final matchingPeople = people
        .where((p) => query.isEmpty || p.name.toLowerCase().contains(query))
        .take(6)
        .toList();

    final tt = Theme.of(context).textTheme;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            NeobankSheetHeader(
              title: widget.existing == null
                  ? 'Catat Hutang / Piutang'
                  : 'Edit Hutang / Piutang',
              padding: const EdgeInsets.fromLTRB(0, 4, 0, 16),
            ),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: 'they_owe',
                    label: Text('Mereka Berutang'),
                  ),
                  ButtonSegment(value: 'i_owe', label: Text('Saya Berutang')),
                ],
                selected: {_direction},
                onSelectionChanged: (s) => setState(() => _direction = s.first),
              ),
            ),
            if (widget.existing == null && hasTemplates) ...[
              const SizedBox(height: 12),
              if (_selectedTemplate == null)
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _pickTemplate,
                    icon: const Icon(Icons.layers_outlined, size: 18),
                    label: const Text('Isi dari Paket Transaksi'),
                  ),
                )
              else
                NeobankCard(
                  padding: const EdgeInsets.all(14),
                  radius: 16,
                  color: AppColors.accentSoft(context),
                  borderColor: AppColors.accent(context)
                      .withValues(alpha: 0.28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.layers_rounded,
                            size: 18,
                            color: AppColors.accent(context),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _adjustedTemplateItems != null
                                  ? 'Paket: ${_selectedTemplate!.template.name} (${CurrencyFormatter.format(_adjustedTemplateItems!.fold<int>(0, (s, i) => s + i.amount))} • disesuaikan)'
                                  : 'Paket: ${_selectedTemplate!.template.name} (${CurrencyFormatter.format(_selectedTemplate!.totalAmount)})',
                              style: tt.labelLarge,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Ganti paket',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(
                              Icons.swap_horiz_rounded,
                              size: 18,
                            ),
                            onPressed: _pickTemplate,
                          ),
                          IconButton(
                            tooltip: 'Batalkan paket',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () => setState(() {
                              _selectedTemplate = null;
                              _adjustedTemplateItems = null;
                            }),
                          ),
                        ],
                      ),
                      if ((_adjustedTemplateItems?.length ??
                              _selectedTemplate!.items.length) >
                          1)
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'Pisah jadi ${_adjustedTemplateItems?.length ?? _selectedTemplate!.items.length} catatan hutang per item',
                          ),
                          subtitle: const Text(
                            'Memudahkan pelunasan sebagian nanti via Bayar Sekaligus',
                          ),
                          value: _splitTemplatePerItem,
                          onChanged: (v) =>
                              setState(() => _splitTemplatePerItem = v),
                        ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 16),

            TextField(
              controller: _nameCtrl,
              textCapitalization: TextCapitalization.words,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Nama teman',
                hintText: 'Ketik nama baru atau pilih kontak di bawah',
                prefixIcon: Icon(Icons.person_outline_rounded),
              ),
            ),
            if (matchingPeople.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final p in matchingPeople)
                    ActionChip(
                      label: Text(p.name),
                      onPressed: () {
                        setState(() {
                          _nameCtrl.text = p.name;
                          if (p.phone != null) _phoneCtrl.text = p.phone!;
                        });
                      },
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),

            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Nomor HP (opsional)',
                prefixIcon: Icon(Icons.phone_outlined),
              ),
            ),
            const SizedBox(height: 12),

            TextField(
              controller: _amountCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [ThousandsSeparatorInputFormatter()],
              decoration: const InputDecoration(
                labelText: 'Nominal',
                prefixText: 'Rp ',
                hintText: '150.000',
              ),
            ),
            const SizedBox(height: 12),

            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _createdAt,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null) setState(() => _createdAt = picked);
                    },
                    icon: const Icon(Icons.calendar_today_rounded, size: 17),
                    label: Text(AppDateUtils.formatShortDate(_createdAt)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate:
                            _dueDate ??
                            DateTime.now().add(const Duration(days: 7)),
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null) setState(() => _dueDate = picked);
                    },
                    icon: const Icon(Icons.alarm_rounded, size: 17),
                    label: Text(
                      _dueDate == null
                          ? 'Jatuh tempo'
                          : AppDateUtils.formatShortDate(_dueDate!),
                    ),
                  ),
                ),
              ],
            ),
            if (_dueDate != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => setState(() => _dueDate = null),
                  child: const Text('Hapus jatuh tempo'),
                ),
              ),
            const SizedBox(height: 12),

            NeobankCard(
              padding: EdgeInsets.zero,
              radius: 16,
              child: SwitchListTile(
                title: const Text('Catat ke dompet'),
                subtitle: Text(
                  _direction == 'i_owe'
                      ? 'Saldo dompet bertambah saat pinjam & berkurang saat bayar (bukan pemasukan)'
                      : 'Saldo dompet berkurang saat meminjamkan & bertambah saat dibayar (bukan pengeluaran)',
                ),
                value: _affectWallet,
                onChanged: wallets.isEmpty
                    ? null
                    : (v) => setState(() => _affectWallet = v),
              ),
            ),
            if (_affectWallet && wallets.isNotEmpty) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: _walletId,
                decoration: const InputDecoration(labelText: 'Dompet terkait'),
                items: [
                  for (final wb in wallets)
                    DropdownMenuItem(
                      value: wb.wallet.id,
                      child: Text(wb.wallet.name),
                    ),
                ],
                onChanged: (v) => setState(() {
                  _walletId = v;
                  _pocketId = null;
                }),
              ),
              if (walletPockets.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<int?>(
                  key: ValueKey('debt_pocket_${_walletId}_$_pocketId'),
                  initialValue: _pocketId,
                  decoration: const InputDecoration(
                    labelText: 'Pos Budget Saku (opsional)',
                  ),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('Saldo Bebas'),
                    ),
                    for (final p in walletPockets)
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
            ],
            const SizedBox(height: 12),

            TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                labelText: 'Catatan (opsional)',
                hintText: 'Contoh: Talangan makan siang',
              ),
            ),
            const SizedBox(height: 20),

            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: const Text('Simpan Catatan'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
