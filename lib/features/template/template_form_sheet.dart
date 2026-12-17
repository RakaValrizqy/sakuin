import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/utils/amount_parser.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/haptics.dart';
import 'package:sakuin/core/utils/thousands_input_formatter.dart';
import 'package:sakuin/core/widgets/amount_text.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/features/category/category_providers.dart';
import 'package:sakuin/features/template/template_providers.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

class _TplItemRow {
  _TplItemRow({
    String name = '',
    this.quantity = 1,
    int unitPrice = 0,
    this.categoryId,
    this.pocketId,
    String note = '',
  }) : nameCtrl = TextEditingController(text: name),
       unitPriceCtrl = TextEditingController(
         text: unitPrice > 0
             ? CurrencyFormatter.format(unitPrice, withSymbol: false)
             : '',
       ),
       noteCtrl = TextEditingController(text: note);

  final TextEditingController nameCtrl;
  final TextEditingController unitPriceCtrl;
  final TextEditingController noteCtrl;
  int quantity;
  int? categoryId;
  int? pocketId;

  int get parsedUnitPrice => AmountParser.parse(unitPriceCtrl.text) ?? 0;
  int get subtotal => parsedUnitPrice * (quantity < 1 ? 1 : quantity);

  void dispose() {
    nameCtrl.dispose();
    unitPriceCtrl.dispose();
    noteCtrl.dispose();
  }
}

/// Bottom sheet untuk membuat atau mengedit Paket Transaksi Multi-Item (mis. Sarapan Rutin).
Future<int?> showTemplateFormSheet(
  BuildContext context, {
  TransactionTemplateWithItems? existing,
}) {
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.92,
      child: _TemplateFormSheet(existing: existing),
    ),
  );
}

class _TemplateFormSheet extends ConsumerStatefulWidget {
  const _TemplateFormSheet({this.existing});

  final TransactionTemplateWithItems? existing;

  @override
  ConsumerState<_TemplateFormSheet> createState() => _TemplateFormSheetState();
}

class _TemplateFormSheetState extends ConsumerState<_TemplateFormSheet> {
  final _nameCtrl = TextEditingController();
  final _merchantCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final List<_TplItemRow> _rows = [];

  String _type = 'expense';
  int? _defaultWalletId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _nameCtrl.text = e.template.name;
      _type = e.template.type;
      _merchantCtrl.text = e.template.merchantName ?? '';
      _defaultWalletId = e.template.defaultWalletId;
      _noteCtrl.text = e.template.note;
      for (final it in e.items) {
        _rows.add(
          _TplItemRow(
            name: it.itemName,
            quantity: it.quantity < 1 ? 1 : it.quantity,
            unitPrice: it.unitPrice,
            categoryId: it.categoryId,
            pocketId: it.pocketId,
            note: it.note,
          ),
        );
      }
    }
    if (_rows.isEmpty) {
      _rows.add(_TplItemRow());
      _rows.add(_TplItemRow());
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _merchantCtrl.dispose();
    _noteCtrl.dispose();
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  int get _grandTotal => _rows.fold(0, (s, r) => s + r.subtotal);

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Isi nama paket transaksi dulu')),
      );
      return;
    }
    final validItems = <TemplateItemInput>[];
    for (var i = 0; i < _rows.length; i++) {
      final r = _rows[i];
      final unit = r.parsedUnitPrice;
      if (unit <= 0) continue;
      validItems.add(
        TemplateItemInput(
          itemName: r.nameCtrl.text.trim().isEmpty
              ? 'Item ${i + 1}'
              : r.nameCtrl.text.trim(),
          quantity: r.quantity < 1 ? 1 : r.quantity,
          unitPrice: unit,
          amount: r.subtotal,
          categoryId: r.categoryId,
          pocketId: r.pocketId,
          note: r.noteCtrl.text.trim(),
        ),
      );
    }
    if (validItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Isi minimal 1 item dengan harga satuan > 0'),
        ),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final id = await ref
          .read(templateActionsProvider)
          .saveTemplate(
            id: widget.existing?.template.id,
            name: name,
            type: _type,
            merchantName: _merchantCtrl.text.trim(),
            defaultWalletId: _defaultWalletId,
            note: _noteCtrl.text.trim(),
            items: validItems,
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
    final pockets = ref.watch(allActivePocketsProvider).valueOrNull ?? const [];
    final categories =
        (_type == 'income'
            ? ref.watch(incomeCategoriesProvider).valueOrNull
            : ref.watch(expenseCategoriesProvider).valueOrNull) ??
        const [];
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);
    final accent = AppColors.accent(context);

    if (_defaultWalletId == null && wallets.isNotEmpty) {
      _defaultWalletId = wallets.first.wallet.id;
    }

    return Scaffold(
      backgroundColor: AppColors.surface(context),
      body: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.borderStrong(context),
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          NeobankSheetHeader(
            title: widget.existing == null
                ? 'Paket Transaksi Baru'
                : 'Edit Paket Transaksi',
            padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              children: [
                _TemplateTypeToggle(
                  selected: _type,
                  onChanged: (next) => setState(() => _type = next),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _nameCtrl,
                  autofocus: widget.existing == null,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Nama paket',
                    hintText:
                        'Contoh: Sarapan Bunderan Telkom, Belanja Bulanan',
                    prefixIcon: Icon(Icons.layers_outlined, size: 20),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _merchantCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Merchant / tempat (opsional)',
                    hintText: 'Contoh: Bunderan Telkom, Indomaret',
                    prefixIcon: Icon(Icons.storefront_outlined, size: 20),
                  ),
                ),
                const SizedBox(height: 12),
                if (wallets.isNotEmpty)
                  DropdownButtonFormField<int?>(
                    initialValue:
                        wallets.any((w) => w.wallet.id == _defaultWalletId)
                        ? _defaultWalletId
                        : null,
                    decoration: const InputDecoration(
                      labelText: 'Dompet default',
                    ),
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('Pilih saat dipakai'),
                      ),
                      for (final wb in wallets)
                        DropdownMenuItem<int?>(
                          value: wb.wallet.id,
                          child: Text(wb.wallet.name),
                        ),
                    ],
                    onChanged: (v) => setState(() => _defaultWalletId = v),
                  ),
                NeobankSectionHeader(
                  title: 'Daftar Item (${_rows.length})',
                  padding: const EdgeInsets.fromLTRB(2, 22, 2, 10),
                  trailing: AmountText(
                    amount: _grandTotal,
                    type: _type,
                    style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                for (var i = 0; i < _rows.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: NeobankCard(
                      padding: const EdgeInsets.all(14),
                      radius: 18,
                      child: Column(
                        children: [
                          Row(
                            children: [
                              NeobankStatusPill(label: 'Item #${i + 1}'),
                              const Spacer(),
                              AmountText(
                                amount: _rows[i].subtotal,
                                style: tt.labelLarge?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (_rows.length > 1)
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                    color: muted,
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      final rem = _rows.removeAt(i);
                                      rem.dispose();
                                    });
                                  },
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _rows[i].nameCtrl,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: InputDecoration(
                              isDense: true,
                              labelText: 'Nama item',
                              hintText: i == 0
                                  ? 'Contoh: Nasi Kuning'
                                  : 'Contoh: Telur',
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Container(
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceSubtle(context),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: AppColors.border(context),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      constraints: const BoxConstraints(
                                        minWidth: 32,
                                        minHeight: 32,
                                      ),
                                      icon: const Icon(
                                        Icons.remove_rounded,
                                        size: 16,
                                      ),
                                      onPressed: _rows[i].quantity > 1
                                          ? () => setState(
                                              () => _rows[i].quantity--,
                                            )
                                          : null,
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                      ),
                                      child: Text(
                                        '${_rows[i].quantity}x',
                                        style: tt.labelLarge?.copyWith(
                                          fontWeight: FontWeight.w600,
                                          color: accent,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      constraints: const BoxConstraints(
                                        minWidth: 32,
                                        minHeight: 32,
                                      ),
                                      icon: const Icon(
                                        Icons.add_rounded,
                                        size: 16,
                                      ),
                                      onPressed: () =>
                                          setState(() => _rows[i].quantity++),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _rows[i].unitPriceCtrl,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    ThousandsSeparatorInputFormatter(),
                                  ],
                                  onChanged: (_) => setState(() {}),
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    labelText: 'Harga / item',
                                    prefixText: 'Rp ',
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<int?>(
                                  initialValue:
                                      categories.any(
                                        (c) => c.id == _rows[i].categoryId,
                                      )
                                      ? _rows[i].categoryId
                                      : null,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    labelText: 'Kategori',
                                  ),
                                  items: [
                                    const DropdownMenuItem<int?>(
                                      value: null,
                                      child: Text('Otomatis'),
                                    ),
                                    for (final c in categories)
                                      DropdownMenuItem<int?>(
                                        value: c.id,
                                        child: Text(
                                          c.name,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                  onChanged: (v) =>
                                      setState(() => _rows[i].categoryId = v),
                                ),
                              ),
                              if (pockets.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                Expanded(
                                  child: DropdownButtonFormField<int?>(
                                    initialValue:
                                        pockets.any(
                                          (p) =>
                                              p.pocket.id == _rows[i].pocketId,
                                        )
                                        ? _rows[i].pocketId
                                        : null,
                                    isExpanded: true,
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      labelText: 'Pos Budget',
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
                                            p.pocket.name,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                    ],
                                    onChanged: (v) =>
                                        setState(() => _rows[i].pocketId = v),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: () => setState(() => _rows.add(_TplItemRow())),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Tambah Item'),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _noteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Catatan paket (opsional)',
                    prefixIcon: Icon(Icons.notes_rounded, size: 20),
                  ),
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
              decoration: BoxDecoration(
                color: AppColors.surface(context),
                border: Border(
                  top: BorderSide(color: AppColors.border(context)),
                ),
              ),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: const Icon(Icons.check_rounded, size: 20),
                  label: Text(
                    'Simpan Paket • ${CurrencyFormatter.format(_grandTotal)}',
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TemplateTypeToggle extends StatelessWidget {
  const _TemplateTypeToggle({required this.selected, required this.onChanged});

  final String selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final items = [
      (
        value: 'expense',
        label: 'Pengeluaran',
        fg: AppColors.expense(context),
        bg: AppColors.expenseContainer(context),
      ),
      (
        value: 'income',
        label: 'Pemasukan',
        fg: AppColors.income(context),
        bg: AppColors.incomeContainer(context),
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle(context),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          for (final item in items)
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(item.value),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: selected == item.value
                        ? item.bg
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    border: selected == item.value
                        ? Border.all(
                            color: item.fg.withValues(
                              alpha: AppColors.isDark(context) ? 0.30 : 0.22,
                            ),
                          )
                        : null,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    item.label,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: selected == item.value
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: selected == item.value
                          ? item.fg
                          : AppColors.textMuted(context),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
