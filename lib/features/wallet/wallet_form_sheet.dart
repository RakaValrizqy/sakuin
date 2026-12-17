import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/constants/app_icons.dart';
import 'package:sakuin/core/constants/default_categories.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/utils/amount_parser.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/haptics.dart';
import 'package:sakuin/core/utils/thousands_input_formatter.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

Future<int?> showWalletFormSheet(BuildContext context, {Wallet? existing}) {
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => WalletFormSheet(existing: existing),
  );
}

class WalletFormSheet extends ConsumerStatefulWidget {
  const WalletFormSheet({super.key, this.existing});

  final Wallet? existing;

  @override
  ConsumerState<WalletFormSheet> createState() => _WalletFormSheetState();
}

class _WalletFormSheetState extends ConsumerState<WalletFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _balanceCtrl;

  late String _type;
  late String _icon;
  late int _color;
  late bool _includeInTotal;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final w = widget.existing;
    _nameCtrl = TextEditingController(text: w?.name ?? '');
    _balanceCtrl = TextEditingController(
      text: w != null && w.initialBalance != 0
          ? CurrencyFormatter.format(w.initialBalance, withSymbol: false)
          : '',
    );
    _type = w?.type ?? 'cash';
    _icon = w?.icon ?? 'cash';
    _color = w?.color ?? AppColors.pickerPalette.first;
    _includeInTotal = w?.includeInTotal ?? true;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _balanceCtrl.dispose();
    super.dispose();
  }

  void _applyPreset(WalletPreset preset) {
    final haptics = ref.read(settingsProvider).hapticsEnabled;
    AppHaptics.selection(haptics);
    setState(() {
      _nameCtrl.text = preset.name;
      _type = preset.type;
      _icon = preset.icon;
      _color = preset.color;
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _saving) return;
    setState(() => _saving = true);

    final rawBalance = _balanceCtrl.text.trim();
    final parsedBalance = rawBalance.isEmpty
        ? 0
        : (AmountParser.parse(rawBalance) ?? 0);

    final id = await ref
        .read(walletActionsProvider)
        .saveWallet(
          id: widget.existing?.id,
          name: _nameCtrl.text.trim(),
          type: _type,
          icon: _icon,
          color: _color,
          initialBalance: parsedBalance,
          includeInTotal: _includeInTotal,
        );

    final haptics = ref.read(settingsProvider).hapticsEnabled;
    AppHaptics.light(haptics);

    if (mounted) Navigator.of(context).pop(id);
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);
    final isEdit = widget.existing != null;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(0, 0, 0, 24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              NeobankSheetHeader(
                title: isEdit ? 'Edit Dompet' : 'Tambah Dompet',
                subtitle:
                    'Lokasi fisik uang seperti Tunai, Bank, atau E-Wallet',
                showDivider: true,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!isEdit) ...[
                      Text(
                        'Pintasan cepat',
                        style: tt.labelMedium?.copyWith(color: muted),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final preset in DefaultSeeds.walletPresets)
                            ActionChip(
                              avatar: Icon(
                                AppIcons.fromKey(preset.icon),
                                size: 16,
                                color: Color(preset.color),
                              ),
                              label: Text(preset.name),
                              onPressed: () => _applyPreset(preset),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                    ],

                    TextFormField(
                      controller: _nameCtrl,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Nama dompet',
                        hintText: 'Contoh: Tunai, BCA, GoPay',
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Nama wajib diisi'
                          : null,
                    ),
                    const SizedBox(height: 16),

                    Text(
                      'Jenis dompet',
                      style: tt.labelMedium?.copyWith(color: muted),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<String>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(value: 'cash', label: Text('Tunai')),
                          ButtonSegment(value: 'bank', label: Text('Bank')),
                          ButtonSegment(
                            value: 'ewallet',
                            label: Text('E-Wallet'),
                          ),
                          ButtonSegment(value: 'other', label: Text('Lainnya')),
                        ],
                        selected: {_type},
                        onSelectionChanged: (set) {
                          setState(() {
                            _type = set.first;
                            if (_type == 'cash') _icon = 'cash';
                            if (_type == 'bank') _icon = 'bank';
                            if (_type == 'ewallet') _icon = 'ewallet';
                            if (_type == 'other') _icon = 'wallet';
                          });
                        },
                      ),
                    ),
                    const SizedBox(height: 16),

                    TextFormField(
                      controller: _balanceCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [ThousandsSeparatorInputFormatter()],
                      decoration: const InputDecoration(
                        labelText: 'Saldo awal (opsional)',
                        prefixText: 'Rp ',
                        hintText: '0',
                      ),
                    ),
                    const SizedBox(height: 16),

                    Text('Ikon', style: tt.labelMedium?.copyWith(color: muted)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final key in AppIcons.walletIconKeys)
                          InkWell(
                            onTap: () => setState(() => _icon = key),
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: _icon == key
                                    ? Color(_color).withValues(alpha: 0.18)
                                    : AppColors.surfaceSubtle(context),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: _icon == key
                                      ? Color(_color)
                                      : AppColors.border(context),
                                  width: _icon == key ? 1.5 : 1,
                                ),
                              ),
                              child: Icon(
                                AppIcons.fromKey(key),
                                size: 22,
                                color: _icon == key ? Color(_color) : muted,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    Text(
                      'Warna',
                      style: tt.labelMedium?.copyWith(color: muted),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final c in AppColors.pickerPalette)
                          InkWell(
                            onTap: () => setState(() => _color = c),
                            borderRadius: BorderRadius.circular(24),
                            child: Container(
                              width: 38,
                              height: 38,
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
                                      color: Colors.white,
                                      size: 18,
                                    )
                                  : null,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    NeobankCard(
                      color: AppColors.surfaceSubtle(context),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 4,
                      ),
                      radius: 14,
                      child: SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          'Ikut hitung total saldo',
                          style: tt.titleSmall,
                        ),
                        subtitle: Text(
                          'Nonaktifkan jika dompet ini tidak masuk total saldo Beranda',
                          style: tt.bodySmall?.copyWith(color: muted),
                        ),
                        value: _includeInTotal,
                        onChanged: (v) => setState(() => _includeInTotal = v),
                      ),
                    ),
                    const SizedBox(height: 20),

                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _saving ? null : _save,
                        child: Text(
                          isEdit ? 'Simpan Perubahan' : 'Buat Dompet',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
