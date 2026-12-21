import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/constants/app_icons.dart';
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
import 'package:sakuin/features/debt/debt_providers.dart';
import 'package:sakuin/features/template/template_apply_sheet.dart';
import 'package:sakuin/features/template/template_picker_sheet.dart';
import 'package:sakuin/features/template/template_providers.dart';
import 'package:sakuin/features/trust/trust_providers.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

const List<String> _trustIconKeys = [
  'travel',
  'family',
  'shopping',
  'gift',
  'food',
  'home',
  'health',
  'education',
  'charity',
  'briefcase',
  'wallet',
  'other',
];

/// Bottom sheet untuk membuat atau mengedit amplop Dana Titipan (mis. Liburan Bunda ke Bandung).
Future<int?> showTrustFundFormSheet(
  BuildContext context, {
  TrustFund? existing,
}) {
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _TrustFundFormSheet(existing: existing),
  );
}

class _TrustFundFormSheet extends ConsumerStatefulWidget {
  const _TrustFundFormSheet({this.existing});

  final TrustFund? existing;

  @override
  ConsumerState<_TrustFundFormSheet> createState() =>
      _TrustFundFormSheetState();
}

class _TrustFundFormSheetState extends ConsumerState<_TrustFundFormSheet> {
  final _titleCtrl = TextEditingController();
  final _ownerCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _initialAmountCtrl = TextEditingController();

  late String _icon;
  late int _color;
  int? _initialWalletId;
  DateTime _occurredAt = DateTime.now();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _titleCtrl.text = e.title;
      _ownerCtrl.text = e.ownerName;
      _noteCtrl.text = e.note;
      _icon = e.icon;
      _color = e.color;
    } else {
      _icon = 'travel';
      _color = AppColors.pickerPalette[2]; // Biru Langit
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _ownerCtrl.dispose();
    _noteCtrl.dispose();
    _initialAmountCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final title = _titleCtrl.text.trim();
    final owner = _ownerCtrl.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Isi nama keperluan dana titipan dulu')),
      );
      return;
    }
    if (owner.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Isi nama pemilik dana (mis. Bunda)')),
      );
      return;
    }

    final initialAmt = AmountParser.parse(_initialAmountCtrl.text) ?? 0;
    if (widget.existing == null && initialAmt > 0 && _initialWalletId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pilih dompet tujuan untuk dana titipan awal'),
        ),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final id = await ref
          .read(trustActionsProvider)
          .saveFund(
            id: widget.existing?.id,
            title: title,
            ownerName: owner,
            note: _noteCtrl.text.trim(),
            icon: _icon,
            color: _color,
            initialDepositAmount: widget.existing == null && initialAmt > 0
                ? initialAmt
                : null,
            initialWalletId: widget.existing == null && initialAmt > 0
                ? _initialWalletId
                : null,
            occurredAt: _occurredAt,
          );
      AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);
      if (mounted) Navigator.of(context).pop(id);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final wallets =
        ref.watch(walletsWithBalancesProvider).valueOrNull ?? const [];
    final people = ref.watch(peopleProvider).valueOrNull ?? const [];
    final haptics = ref.watch(settingsProvider.select((s) => s.hapticsEnabled));
    final tt = Theme.of(context).textTheme;
    final isEdit = widget.existing != null;

    if (!isEdit && _initialWalletId == null && wallets.isNotEmpty) {
      _initialWalletId = wallets.first.wallet.id;
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NeobankSheetHeader(
              title: isEdit ? 'Edit Dana Titipan' : 'Dana Titipan Baru',
              subtitle: 'Memperbarui saldo fisik dompetmu, tapi terpisah penuh dari saldo & laporan pribadimu.',
              padding: const EdgeInsets.fromLTRB(0, 4, 0, 12),
            ),
            const NeobankStatusPill(
              label: 'Terpisah dari saldo pribadi',
              icon: Icons.shield_outlined,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _titleCtrl,
              autofocus: !isEdit,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Nama keperluan / acara',
                hintText: 'Contoh: Liburan Bunda ke Bandung, Jastip, Kas Kelas',
                prefixIcon: Icon(Icons.card_travel_rounded),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _ownerCtrl,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Pemilik dana',
                hintText: 'Contoh: Bunda, Ayah, Tim Kampus',
                prefixIcon: Icon(Icons.person_outline_rounded),
              ),
            ),
            if (people.isNotEmpty) ...[
              const SizedBox(height: 8),
              SizedBox(
                height: 36,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: people.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (_, idx) {
                    final p = people[idx];
                    return ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(p.name),
                      onPressed: () {
                        AppHaptics.selection(haptics);
                        setState(() => _ownerCtrl.text = p.name);
                      },
                    );
                  },
                ),
              ),
            ],
            if (!isEdit) ...[
              const SizedBox(height: 16),
              NeobankCard(
                padding: const EdgeInsets.all(16),
                radius: 16,
                color: AppColors.surfaceSubtle(context),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Dana titipan awal yang sudah masuk (opsional)',
                      style: tt.labelLarge,
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _initialAmountCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [ThousandsSeparatorInputFormatter()],
                      decoration: const InputDecoration(
                        labelText: 'Nominal transfer masuk',
                        prefixText: 'Rp ',
                        hintText: '0 (bisa diisi nanti)',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 8),
                    NominalShortcutBar(
                      controller: _initialAmountCtrl,
                      hapticsEnabled: haptics,
                      onChanged: () => setState(() {}),
                    ),
                    if ((AmountParser.parse(_initialAmountCtrl.text) ?? 0) >
                            0 &&
                        wallets.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<int>(
                        initialValue: _initialWalletId,
                        decoration: const InputDecoration(
                          labelText: 'Masuk ke dompet / rekening',
                        ),
                        items: [
                          for (final wb in wallets)
                            DropdownMenuItem(
                              value: wb.wallet.id,
                              child: Text(
                                '${wb.wallet.name} (${CurrencyFormatter.formatCompact(wb.balance)})',
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(() => _initialWalletId = v),
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: _occurredAt,
                              firstDate: DateTime(2020),
                              lastDate: DateTime.now().add(
                                const Duration(days: 365),
                              ),
                            );
                            if (picked != null) {
                              setState(() {
                                _occurredAt = DateTime(
                                  picked.year,
                                  picked.month,
                                  picked.day,
                                  _occurredAt.hour,
                                  _occurredAt.minute,
                                );
                              });
                            }
                          },
                          icon: const Icon(
                            Icons.calendar_today_rounded,
                            size: 16,
                          ),
                          label: Text(
                            'Tanggal masuk: ${AppDateUtils.formatDayDate(_occurredAt)}',
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            Text('Ikon', style: tt.labelMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final key in _trustIconKeys)
                  ChoiceChip(
                    label: Icon(
                      AppIcons.fromKey(key),
                      size: 20,
                      color: _icon == key
                          ? Color(_color)
                          : AppColors.textMuted(context),
                    ),
                    selected: _icon == key,
                    showCheckmark: false,
                    onSelected: (_) {
                      AppHaptics.selection(haptics);
                      setState(() => _icon = key);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text('Warna', style: tt.labelMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final c in AppColors.pickerPalette)
                  GestureDetector(
                    onTap: () {
                      AppHaptics.selection(haptics);
                      setState(() => _color = c);
                    },
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: Color(c),
                        shape: BoxShape.circle,
                        border: _color == c
                            ? Border.all(
                                color: AppColors.textPrimary(context),
                                width: 2.5,
                              )
                            : null,
                      ),
                      child: _color == c
                          ? const Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: Colors.white,
                            )
                          : null,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _noteCtrl,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Catatan (opsional)',
                hintText: 'Mis. Untuk booking hotel, makan, & tiket kereta',
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check_rounded, size: 18),
                label: Text(isEdit ? 'Simpan Perubahan' : 'Buat Dana Titipan'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bottom sheet serbaguna untuk mencatat mutasi Dana Titipan (`deposit`, `spend`, atau `refund`).
/// Bisa dipanggil dari Detail Titipan, Antrean Auto-Catat (QRIS/Notif), maupun Form Transaksi.
Future<bool?> showRecordToTrustFundSheet(
  BuildContext context, {
  int? initialFundId,
  String initialEntryType = 'spend', // 'deposit' | 'spend' | 'refund'
  int? initialAmount,
  int? initialWalletId,
  String? initialTitle,
  String? initialMerchantName,
  String? initialNote,
  String? externalRef,
  DateTime? initialOccurredAt,
  bool lockEntryType = false,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _RecordToTrustFundSheet(
      initialFundId: initialFundId,
      initialEntryType: initialEntryType,
      initialAmount: initialAmount,
      initialWalletId: initialWalletId,
      initialTitle: initialTitle,
      initialMerchantName: initialMerchantName,
      initialNote: initialNote,
      externalRef: externalRef,
      initialOccurredAt: initialOccurredAt,
      lockEntryType: lockEntryType,
    ),
  );
}

class _RecordToTrustFundSheet extends ConsumerStatefulWidget {
  const _RecordToTrustFundSheet({
    this.initialFundId,
    required this.initialEntryType,
    this.initialAmount,
    this.initialWalletId,
    this.initialTitle,
    this.initialMerchantName,
    this.initialNote,
    this.externalRef,
    this.initialOccurredAt,
    required this.lockEntryType,
  });

  final int? initialFundId;
  final String initialEntryType;
  final int? initialAmount;
  final int? initialWalletId;
  final String? initialTitle;
  final String? initialMerchantName;
  final String? initialNote;
  final String? externalRef;
  final DateTime? initialOccurredAt;
  final bool lockEntryType;

  @override
  ConsumerState<_RecordToTrustFundSheet> createState() =>
      _RecordToTrustFundSheetState();
}

class _RecordToTrustFundSheetState
    extends ConsumerState<_RecordToTrustFundSheet> {
  final _amountCtrl = TextEditingController();
  final _unitPriceCtrl = TextEditingController();
  final _titleCtrl = TextEditingController();
  final _merchantCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  late String _entryType;
  int _quantity = 1;
  String? _attachmentPath;
  int? _fundId;
  int? _walletId;
  late DateTime _occurredAt;
  bool _autoCloseIfZero = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _entryType = widget.initialEntryType;
    _fundId = widget.initialFundId;
    _walletId = widget.initialWalletId;
    _occurredAt = widget.initialOccurredAt ?? DateTime.now();
    if (widget.initialAmount != null && widget.initialAmount! > 0) {
      _amountCtrl.text = CurrencyFormatter.format(
        widget.initialAmount!,
        withSymbol: false,
      );
    }
    if (widget.initialTitle != null && widget.initialTitle!.trim().isNotEmpty) {
      _titleCtrl.text = widget.initialTitle!.trim();
    }
    if (widget.initialMerchantName != null &&
        widget.initialMerchantName!.trim().isNotEmpty) {
      _merchantCtrl.text = widget.initialMerchantName!.trim();
    }
    if (widget.initialNote != null && widget.initialNote!.trim().isNotEmpty) {
      _noteCtrl.text = widget.initialNote!.trim();
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _unitPriceCtrl.dispose();
    _titleCtrl.dispose();
    _merchantCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _changeTrustQty(int nextQty) {
    final safe = nextQty.clamp(1, 999);
    final total = AmountParser.parse(_amountCtrl.text) ?? 0;
    final unit =
        AmountParser.parse(_unitPriceCtrl.text) ??
        (total > 0 ? (total ~/ _quantity) : 0);
    setState(() {
      _quantity = safe;
      if (unit > 0) {
        _unitPriceCtrl.text = CurrencyFormatter.format(unit, withSymbol: false);
        _amountCtrl.text = CurrencyFormatter.format(
          unit * _quantity,
          withSymbol: false,
        );
      }
    });
  }

  Future<void> _createFundInline() async {
    final newId = await showTrustFundFormSheet(context);
    if (newId != null && mounted) {
      setState(() => _fundId = newId);
    }
  }

  Future<void> _pickTemplateForTrust() async {
    final picked = await showTemplatePickerSheet(
      context,
      filterType: 'expense',
      targetAmount: AmountParser.parse(_amountCtrl.text),
      merchantHint: _merchantCtrl.text.trim(),
      title: 'Pakai Paket Transaksi',
      subtitle: 'Catat seluruh item paket langsung ke amplop Dana Titipan ini.',
    );
    if (picked == null || !mounted) return;
    final haptics = ref.read(settingsProvider).hapticsEnabled;

    if (picked.items.length == 1) {
      final it = picked.items.single;
      AppHaptics.selection(haptics);
      await ref
          .read(templateActionsProvider)
          .markTemplateUsed(picked.template.id);
      if (!mounted) return;
      setState(() {
        _quantity = it.quantity < 1 ? 1 : it.quantity;
        _unitPriceCtrl.text = it.unitPrice > 0
            ? CurrencyFormatter.format(it.unitPrice, withSymbol: false)
            : '';
        _amountCtrl.text = CurrencyFormatter.format(
          it.amount,
          withSymbol: false,
        );
        _titleCtrl.text = it.itemName;
        if (picked.template.merchantName != null &&
            picked.template.merchantName!.trim().isNotEmpty) {
          _merchantCtrl.text = picked.template.merchantName!.trim();
        }
        if (_noteCtrl.text.trim().isEmpty && it.note.isNotEmpty) {
          _noteCtrl.text = it.note;
        }
      });
      return;
    }

    if (_fundId == null || _walletId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pilih Dana Titipan dan Dompet terlebih dahulu'),
        ),
      );
      return;
    }

    final wallets =
        ref.read(walletsWithBalancesProvider).valueOrNull ?? const [];
    final typedAmt = AmountParser.parse(_amountCtrl.text);
    final res = await showApplyTemplateSheet(
      context,
      template: picked,
      wallets: wallets,
      initialWalletId: _walletId!,
      initialActualAmount: (typedAmt != null && typedAmt > 0)
          ? typedAmt
          : picked.totalAmount,
      showWalletPicker: false,
      showCustomizeButton: false,
      primaryLabel: 'Catat ke Titipan',
    );
    if (res == null || !mounted) return;

    setState(() => _saving = true);
    try {
      await ref
          .read(templateActionsProvider)
          .applyTemplateToTrustFund(
            templateId: picked.template.id,
            trustFundId: _fundId!,
            walletId: _walletId!,
            occurredAt: _occurredAt,
            attachmentPath: _attachmentPath,
            externalRef: widget.externalRef,
            note: _noteCtrl.text.trim(),
            overrideItems: res.wasAdjusted ? res.adjustedItems : null,
          );
      AppHaptics.medium(haptics);
      if (mounted) {
        Navigator.of(context).pop(true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              res.wasAdjusted
                  ? 'Paket "${picked.template.name}" disesuaikan & dicatat ke Dana Titipan (${CurrencyFormatter.format(res.actualAmount)})'
                  : 'Paket "${picked.template.name}" (${picked.items.length} item) dicatat ke Dana Titipan',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save() async {
    final amount = AmountParser.parse(_amountCtrl.text) ?? 0;
    if (amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Masukkan nominal yang lebih dari 0')),
      );
      return;
    }
    if (_fundId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih atau buat Dana Titipan dulu')),
      );
      return;
    }
    if (_walletId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih dompet yang dipakai')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final parsedUnit = AmountParser.parse(_unitPriceCtrl.text);
      final effectiveQty = _entryType == 'spend' ? _quantity : 1;
      final effectiveUnit = _entryType == 'spend'
          ? (parsedUnit != null && parsedUnit > 0
                ? parsedUnit
                : (effectiveQty > 1 ? (amount ~/ effectiveQty) : null))
          : null;
      await ref
          .read(trustActionsProvider)
          .addEntry(
            trustFundId: _fundId!,
            entryType: _entryType,
            amount: amount,
            quantity: effectiveQty,
            unitPrice: effectiveUnit,
            attachmentPath: _attachmentPath,
            walletId: _walletId!,
            title: _titleCtrl.text.trim(),
            merchantName: _merchantCtrl.text.trim(),
            note: _noteCtrl.text.trim(),
            externalRef: widget.externalRef,
            occurredAt: _occurredAt,
            autoCloseIfZero: _entryType == 'refund' && _autoCloseIfZero,
          );
      AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);
      if (mounted) Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final allFunds = ref.watch(allTrustFundsProvider).valueOrNull ?? const [];
    final openFunds = allFunds.where((f) => f.fund.status == 'open').toList();
    final selectableFunds = openFunds.isNotEmpty ? openFunds : allFunds;
    final wallets =
        ref.watch(walletsWithBalancesProvider).valueOrNull ?? const [];
    final hasExpenseTemplates =
        (ref.watch(transactionTemplatesProvider).valueOrNull ?? const []).any(
          (t) => t.template.type == 'expense',
        );
    final haptics = ref.watch(settingsProvider.select((s) => s.hapticsEnabled));
    final tt = Theme.of(context).textTheme;

    if (_fundId == null && selectableFunds.isNotEmpty) {
      _fundId = selectableFunds.first.fund.id;
    } else if (_fundId != null &&
        allFunds.isNotEmpty &&
        !allFunds.any((f) => f.fund.id == _fundId)) {
      _fundId = selectableFunds.isNotEmpty
          ? selectableFunds.first.fund.id
          : null;
    }

    if (_walletId == null && wallets.isNotEmpty) {
      _walletId = wallets.first.wallet.id;
    } else if (_walletId != null &&
        wallets.isNotEmpty &&
        !wallets.any((w) => w.wallet.id == _walletId)) {
      _walletId = wallets.first.wallet.id;
    }

    final isDeposit = _entryType == 'deposit';
    final isRefund = _entryType == 'refund';
    final accentColor = isDeposit
        ? AppColors.income(context)
        : (isRefund ? AppColors.transfer(context) : AppColors.expense(context));

    final sheetTitle = isDeposit
        ? 'Tambah Dana'
        : (isRefund ? 'Kembalikan Sisa' : 'Catat Pemakaian');

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NeobankSheetHeader(
              title: sheetTitle,
              subtitle: isDeposit
                  ? 'Saldo fisik dompet bertambah, tanpa masuk pemasukan pribadi.'
                  : (isRefund
                        ? 'Saldo fisik dompet berkurang karena ditransfer balik ke pemilik, bukan pengeluaran pribadi.'
                        : 'Saldo fisik dompet berkurang, tanpa masuk pengeluaran pribadi atau memotong pos budget.'),
              padding: const EdgeInsets.fromLTRB(0, 4, 0, 14),
            ),
            if (!widget.lockEntryType && !isRefund) ...[
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 'spend', label: Text('Pemakaian')),
                    ButtonSegment(value: 'deposit', label: Text('Dana Masuk')),
                  ],
                  selected: {_entryType},
                  onSelectionChanged: (s) {
                    AppHaptics.selection(haptics);
                    setState(() => _entryType = s.first);
                  },
                ),
              ),
              const SizedBox(height: 14),
            ],

            // Pilih amplop Dana Titipan
            if (widget.initialFundId == null) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Amplop Dana Titipan', style: tt.labelMedium),
                  TextButton.icon(
                    onPressed: _createFundInline,
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('Buat Baru'),
                  ),
                ],
              ),
              if (selectableFunds.isEmpty)
                NeobankCard(
                  padding: EdgeInsets.zero,
                  radius: 16,
                  color: AppColors.surfaceSubtle(context),
                  child: ListTile(
                    leading: const Icon(Icons.card_travel_rounded),
                    title: const Text('Belum ada Dana Titipan'),
                    subtitle: const Text('Ketuk untuk buat baru sekarang'),
                    trailing: const Icon(Icons.add_circle_outline_rounded),
                    onTap: _createFundInline,
                  ),
                )
              else
                DropdownButtonFormField<int>(
                  initialValue: _fundId,
                  decoration: const InputDecoration(
                    labelText: 'Pilih Dana Titipan',
                  ),
                  items: [
                    for (final item in allFunds)
                      DropdownMenuItem(
                        value: item.fund.id,
                        child: Text(
                          '${item.fund.title} (${item.fund.ownerName}) • Sisa ${CurrencyFormatter.formatCompact(item.balance)}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _fundId = v),
                ),
              const SizedBox(height: 12),
            ],

            if (_entryType == 'spend' && hasExpenseTemplates) ...[
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _saving ? null : _pickTemplateForTrust,
                  icon: const Icon(Icons.layers_outlined, size: 18),
                  label: const Text('Pakai Paket Transaksi'),
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Nominal + shortcut
            NeobankCard(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              radius: 16,
              color: AppColors.surfaceSubtle(context),
              borderColor: accentColor.withValues(alpha: 0.35),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Nominal',
                    style: tt.labelMedium?.copyWith(color: accentColor),
                  ),
                  TextField(
                    controller: _amountCtrl,
                    autofocus: widget.initialAmount == null,
                    keyboardType: TextInputType.number,
                    inputFormatters: [ThousandsSeparatorInputFormatter()],
                    textAlign: TextAlign.right,
                    style: tt.headlineSmall?.copyWith(
                      color: accentColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                    decoration: InputDecoration(
                      prefixText: 'Rp ',
                      prefixStyle: tt.titleMedium?.copyWith(
                        color: accentColor.withValues(alpha: 0.8),
                      ),
                      hintText: '0',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      isDense: true,
                    ),
                    onChanged: (_) => setState(() {
                      final total = AmountParser.parse(_amountCtrl.text) ?? 0;
                      if (_quantity > 1 && total > 0) {
                        _unitPriceCtrl.text = CurrencyFormatter.format(
                          total ~/ _quantity,
                          withSymbol: false,
                        );
                      }
                    }),
                  ),
                  const SizedBox(height: 6),
                  NominalShortcutBar(
                    controller: _amountCtrl,
                    hapticsEnabled: haptics,
                    onChanged: () => setState(() {
                      final total = AmountParser.parse(_amountCtrl.text) ?? 0;
                      if (_quantity > 1 && total > 0) {
                        _unitPriceCtrl.text = CurrencyFormatter.format(
                          total ~/ _quantity,
                          withSymbol: false,
                        );
                      }
                    }),
                  ),
                  if (!isDeposit && !isRefund) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Container(
                          decoration: BoxDecoration(
                            color: AppColors.surface(context),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppColors.border(context),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Kurangi qty',
                                visualDensity: VisualDensity.compact,
                                constraints: const BoxConstraints(
                                  minWidth: 32,
                                  minHeight: 32,
                                ),
                                icon: const Icon(
                                  Icons.remove_rounded,
                                  size: 16,
                                ),
                                onPressed: _quantity > 1
                                    ? () => _changeTrustQty(_quantity - 1)
                                    : null,
                              ),
                              Text(
                                '${_quantity}x',
                                style: tt.labelLarge?.copyWith(
                                  color: accentColor,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Tambah qty',
                                visualDensity: VisualDensity.compact,
                                constraints: const BoxConstraints(
                                  minWidth: 32,
                                  minHeight: 32,
                                ),
                                icon: const Icon(Icons.add_rounded, size: 16),
                                onPressed: () => _changeTrustQty(_quantity + 1),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: _unitPriceCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              ThousandsSeparatorInputFormatter(),
                            ],
                            onChanged: (_) => setState(() {
                              final u =
                                  AmountParser.parse(_unitPriceCtrl.text) ?? 0;
                              if (u > 0) {
                                _amountCtrl.text = CurrencyFormatter.format(
                                  u * _quantity,
                                  withSymbol: false,
                                );
                              }
                            }),
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'Harga / item',
                              prefixText: 'Rp ',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),

            TextField(
              controller: _titleCtrl,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: isDeposit
                    ? 'Keterangan dana masuk'
                    : (isRefund
                          ? 'Keterangan pengembalian'
                          : 'Keperluan / nama item'),
                hintText: isDeposit
                    ? 'Contoh: Tambahan dana dari Bunda'
                    : (isRefund
                          ? 'Contoh: Transfer sisa dana ke rekening Bunda'
                          : 'Contoh: Booking hotel, Tiket Whoosh, Makan siang'),
                prefixIcon: const Icon(Icons.edit_note_rounded),
              ),
            ),
            if (!isDeposit && !isRefund) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _merchantCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Merchant / tempat (opsional)',
                  hintText: 'Contoh: Traveloka, Hotel Pullman, Gojek',
                  prefixIcon: Icon(Icons.storefront_rounded),
                ),
              ),
            ],
            const SizedBox(height: 12),

            if (wallets.isNotEmpty) ...[
              DropdownButtonFormField<int>(
                initialValue: _walletId,
                decoration: InputDecoration(
                  labelText: isDeposit
                      ? 'Masuk ke dompet / rekening'
                      : 'Keluar dari dompet / rekening',
                ),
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
              const SizedBox(height: 12),
            ],

            TextField(
              controller: _noteCtrl,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Catatan (opsional)',
                prefixIcon: Icon(Icons.notes_rounded),
              ),
            ),
            const SizedBox(height: 12),
            AttachmentPickerCard(
              attachmentPath: _attachmentPath,
              caption: _titleCtrl.text.trim().isNotEmpty
                  ? _titleCtrl.text.trim()
                  : 'Bukti Dana Titipan',
              onChanged: (p) => setState(() => _attachmentPath = p),
            ),
            const SizedBox(height: 12),

            NeobankGroupedCard(
              radius: 16,
              children: [
                ListTile(
                  leading: const Icon(Icons.calendar_today_rounded, size: 20),
                  title: const Text('Tanggal'),
                  trailing: Text(
                    AppDateUtils.formatDayDate(_occurredAt),
                    style: tt.bodyMedium?.copyWith(
                      color: AppColors.textMuted(context),
                    ),
                  ),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _occurredAt,
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now().add(const Duration(days: 365)),
                    );
                    if (picked != null) {
                      setState(() {
                        _occurredAt = DateTime(
                          picked.year,
                          picked.month,
                          picked.day,
                          _occurredAt.hour,
                          _occurredAt.minute,
                        );
                      });
                    }
                  },
                ),
                if (isRefund)
                  CheckboxListTile(
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text(
                      'Tandai Dana Titipan selesai jika sisa menjadi Rp 0',
                    ),
                    value: _autoCloseIfZero,
                    onChanged: (v) =>
                        setState(() => _autoCloseIfZero = v ?? true),
                  ),
              ],
            ),

            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check_rounded, size: 18),
                label: Text(
                  isDeposit
                      ? 'Simpan Tambah Dana'
                      : (isRefund ? 'Simpan Pengembalian' : 'Simpan Pemakaian'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
