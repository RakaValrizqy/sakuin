import 'package:flutter/material.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/utils/amount_parser.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/template_adjustment_helper.dart';
import 'package:sakuin/core/utils/thousands_input_formatter.dart';
import 'package:sakuin/core/widgets/amount_text.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';

class TemplateApplyResult {
  const TemplateApplyResult({
    required this.action, // 'apply' | 'customize'
    required this.walletId,
    required this.actualAmount,
    required this.adjustedItems,
    required this.wasAdjusted,
  });

  final String action;
  final int walletId;
  final int actualAmount;
  final List<TemplateItemInput> adjustedItems;
  final bool wasAdjusted;
}

/// Bottom sheet konfirmasi penerapan Paket Transaksi yang mendukung
/// penyesuaian nominal sekali pakai (mis. diskon/GoPay Coins Rp 20 atau tambahan ongkir)
/// tanpa pernah mengubah isi paket permanen di database.
Future<TemplateApplyResult?> showApplyTemplateSheet(
  BuildContext context, {
  required TransactionTemplateWithItems template,
  required List<WalletWithBalance> wallets,
  required int initialWalletId,
  int? initialActualAmount,
  bool showWalletPicker = true,
  bool showCustomizeButton = true,
  String primaryLabel = 'Simpan',
  String customizeLabel = 'Edit Item',
}) {
  return showModalBottomSheet<TemplateApplyResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _ApplyTemplateSheetBody(
      template: template,
      wallets: wallets,
      initialWalletId: initialWalletId,
      initialActualAmount: initialActualAmount,
      showWalletPicker: showWalletPicker,
      showCustomizeButton: showCustomizeButton,
      primaryLabel: primaryLabel,
      customizeLabel: customizeLabel,
    ),
  );
}

class _ApplyTemplateSheetBody extends StatefulWidget {
  const _ApplyTemplateSheetBody({
    required this.template,
    required this.wallets,
    required this.initialWalletId,
    this.initialActualAmount,
    required this.showWalletPicker,
    required this.showCustomizeButton,
    required this.primaryLabel,
    required this.customizeLabel,
  });

  final TransactionTemplateWithItems template;
  final List<WalletWithBalance> wallets;
  final int initialWalletId;
  final int? initialActualAmount;
  final bool showWalletPicker;
  final bool showCustomizeButton;
  final String primaryLabel;
  final String customizeLabel;

  @override
  State<_ApplyTemplateSheetBody> createState() =>
      _ApplyTemplateSheetBodyState();
}

class _ApplyTemplateSheetBodyState extends State<_ApplyTemplateSheetBody> {
  late int _walletId;
  late TextEditingController _actualAmountCtrl;
  final _quickDeltaCtrl = TextEditingController();
  late TemplateAdjustmentMode _mode;
  bool _userPickedMode = false;
  // null | 'discount' | 'extra'
  String? _quickDeltaKind;

  int get _templateTotal => widget.template.totalAmount;

  int get _parsedActual {
    final v = AmountParser.parse(_actualAmountCtrl.text);
    return (v != null && v > 0) ? v : _templateTotal;
  }

  @override
  void initState() {
    super.initState();
    _walletId = widget.initialWalletId;
    final startAmt =
        (widget.initialActualAmount != null && widget.initialActualAmount! > 0)
        ? widget.initialActualAmount!
        : _templateTotal;
    _actualAmountCtrl = TextEditingController(
      text: CurrencyFormatter.format(startAmt, withSymbol: false),
    );
    _mode = TemplateAdjustmentHelper.defaultModeFor(
      templateTotal: _templateTotal,
      actualTotal: startAmt,
    );
  }

  @override
  void dispose() {
    _actualAmountCtrl.dispose();
    _quickDeltaCtrl.dispose();
    super.dispose();
  }

  void _applyQuickDelta(String raw) {
    final deltaVal = AmountParser.parse(raw) ?? 0;
    final target = _quickDeltaKind == 'discount'
        ? (_templateTotal - deltaVal).clamp(1, _templateTotal)
        : (_templateTotal + deltaVal);
    _actualAmountCtrl.text = CurrencyFormatter.format(
      target,
      withSymbol: false,
    );
    _onActualAmountChanged(_actualAmountCtrl.text);
  }

  void _onActualAmountChanged(String _) {
    final nextActual = _parsedActual;
    setState(() {
      if (!_userPickedMode ||
          (_mode == TemplateAdjustmentMode.extraFeeLine &&
              nextActual <= _templateTotal)) {
        _mode = TemplateAdjustmentHelper.defaultModeFor(
          templateTotal: _templateTotal,
          actualTotal: nextActual,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);
    final accent = AppColors.accent(context);
    final warning = AppColors.warning(context);

    final actualAmount = _parsedActual;
    final delta = actualAmount - _templateTotal;
    final isAdjusted = delta != 0;

    final adjustedItems = TemplateAdjustmentHelper.adjustTemplateItems(
      widget.template.items,
      actualTotal: actualAmount,
      mode: _mode,
    );

    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 16 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NeobankSheetHeader(
            title: 'Paket "${widget.template.template.name}"',
            subtitle:
                '${widget.template.items.length} item (${widget.template.totalQuantity} qty) • Paket asli ${CurrencyFormatter.format(_templateTotal)}',
            padding: const EdgeInsets.only(bottom: 12),
          ),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Input Total Bayar Aktual (sekali pakai)
                  TextField(
                    controller: _actualAmountCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [ThousandsSeparatorInputFormatter()],
                    onChanged: _onActualAmountChanged,
                    decoration: InputDecoration(
                      labelText: 'Total bayar aktual (sekali pakai)',
                      prefixText: 'Rp ',
                      helperText: isAdjusted
                          ? 'Selisih ${CurrencyFormatter.formatSigned(delta)} dari paket asli — paket permanen tidak berubah.'
                          : 'Ubah jika ada potongan koin/diskon atau tambahan ongkir.',
                      helperMaxLines: 2,
                      suffixIcon: isAdjusted
                          ? IconButton(
                              tooltip: 'Reset ke total paket',
                              icon: const Icon(
                                Icons.restart_alt_rounded,
                                size: 20,
                              ),
                              onPressed: () {
                                _actualAmountCtrl.text =
                                    CurrencyFormatter.format(
                                      _templateTotal,
                                      withSymbol: false,
                                    );
                                _quickDeltaCtrl.clear();
                                _quickDeltaKind = null;
                                _userPickedMode = false;
                                _onActualAmountChanged(_actualAmountCtrl.text);
                              },
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Aksi cepat potongan / biaya tambahan tanpa perlu hitung manual
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        avatar: Icon(
                          Icons.discount_outlined,
                          size: 16,
                          color: _quickDeltaKind == 'discount' ? accent : muted,
                        ),
                        label: const Text('- Potongan / Diskon'),
                        selected: _quickDeltaKind == 'discount',
                        onSelected: (sel) => setState(() {
                          _quickDeltaKind = sel ? 'discount' : null;
                          _quickDeltaCtrl.clear();
                          if (!sel) {
                            _actualAmountCtrl.text = CurrencyFormatter.format(
                              _templateTotal,
                              withSymbol: false,
                            );
                            _userPickedMode = false;
                            _onActualAmountChanged(_actualAmountCtrl.text);
                          }
                        }),
                      ),
                      ChoiceChip(
                        avatar: Icon(
                          Icons.local_shipping_outlined,
                          size: 16,
                          color: _quickDeltaKind == 'extra' ? warning : muted,
                        ),
                        label: const Text('+ Ongkir / Layanan'),
                        selected: _quickDeltaKind == 'extra',
                        onSelected: (sel) => setState(() {
                          _quickDeltaKind = sel ? 'extra' : null;
                          _quickDeltaCtrl.clear();
                          if (!sel) {
                            _actualAmountCtrl.text = CurrencyFormatter.format(
                              _templateTotal,
                              withSymbol: false,
                            );
                            _userPickedMode = false;
                            _onActualAmountChanged(_actualAmountCtrl.text);
                          }
                        }),
                      ),
                    ],
                  ),
                  if (_quickDeltaKind != null) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: _quickDeltaCtrl,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      inputFormatters: [ThousandsSeparatorInputFormatter()],
                      onChanged: _applyQuickDelta,
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: _quickDeltaKind == 'discount'
                            ? 'Nominal potongan / koin / diskon'
                            : 'Nominal ongkir / biaya tambahan',
                        hintText: _quickDeltaKind == 'discount'
                            ? 'Contoh: 20 atau 5.000'
                            : 'Contoh: 4.500',
                        prefixText: _quickDeltaKind == 'discount'
                            ? '- Rp '
                            : '+ Rp ',
                      ),
                    ),
                  ],
                  if (isAdjusted) ...[
                    const SizedBox(height: 12),
                    Text(
                      delta < 0
                          ? 'Cara potong selisih (${CurrencyFormatter.formatSigned(delta)}):'
                          : 'Cara catat tambahan (+${CurrencyFormatter.format(delta)}):',
                      style: tt.labelMedium?.copyWith(color: muted),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (delta > 0)
                          ChoiceChip(
                            label: const Text('+ Ongkir / Biaya Layanan'),
                            selected:
                                _mode == TemplateAdjustmentMode.extraFeeLine,
                            onSelected: (_) => setState(() {
                              _mode = TemplateAdjustmentMode.extraFeeLine;
                              _userPickedMode = true;
                            }),
                          ),
                        ChoiceChip(
                          label: const Text('Bagi proporsional'),
                          selected:
                              _mode == TemplateAdjustmentMode.proportional,
                          onSelected: (_) => setState(() {
                            _mode = TemplateAdjustmentMode.proportional;
                            _userPickedMode = true;
                          }),
                        ),
                        ChoiceChip(
                          label: Text(
                            delta < 0
                                ? 'Potong 1 item terbesar'
                                : 'Tambah ke 1 item',
                          ),
                          selected: _mode == TemplateAdjustmentMode.largestItem,
                          onSelected: (_) => setState(() {
                            _mode = TemplateAdjustmentMode.largestItem;
                            _userPickedMode = true;
                          }),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  NeobankGroupedCard(
                    color: AppColors.surfaceSubtle(context),
                    radius: 16,
                    children: [
                      for (var i = 0; i < adjustedItems.length; i++)
                        Builder(
                          builder: (context) {
                            final it = adjustedItems[i];
                            final orig = i < widget.template.items.length
                                ? widget.template.items[i]
                                : null;
                            final isNewFeeLine = orig == null;
                            final changed =
                                orig != null && orig.amount != it.amount;

                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          it.quantity > 1
                                              ? '${it.quantity}x ${it.itemName}'
                                              : it.itemName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: tt.bodyMedium?.copyWith(
                                            color: isNewFeeLine
                                                ? warning
                                                : null,
                                            fontWeight: isNewFeeLine
                                                ? FontWeight.w600
                                                : null,
                                          ),
                                        ),
                                        if (changed)
                                          Text(
                                            'Asli ${CurrencyFormatter.format(orig.amount)}',
                                            style: tt.labelSmall?.copyWith(
                                              color: muted,
                                              decoration:
                                                  TextDecoration.lineThrough,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  AmountText(
                                    amount: it.amount,
                                    type: widget.template.template.type,
                                    style: tt.labelLarge?.copyWith(
                                      fontWeight: FontWeight.w600,
                                      color: isNewFeeLine
                                          ? warning
                                          : (changed ? accent : null),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                  if (widget.showWalletPicker && widget.wallets.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    DropdownButtonFormField<int>(
                      key: ValueKey('apply_tpl_w_$_walletId'),
                      initialValue:
                          widget.wallets.any((w) => w.wallet.id == _walletId)
                          ? _walletId
                          : widget.wallets.first.wallet.id,
                      decoration: const InputDecoration(
                        labelText: 'Dompet / Saku',
                      ),
                      items: [
                        for (final wb in widget.wallets)
                          DropdownMenuItem(
                            value: wb.wallet.id,
                            child: Text(wb.wallet.name),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _walletId = v);
                      },
                    ),
                  ],
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (widget.showCustomizeButton) ...[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.pop(
                      context,
                      TemplateApplyResult(
                        action: 'customize',
                        walletId: _walletId,
                        actualAmount: actualAmount,
                        adjustedItems: adjustedItems,
                        wasAdjusted: isAdjusted,
                      ),
                    ),
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    label: Text(widget.customizeLabel),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                flex: widget.showCustomizeButton ? 2 : 1,
                child: FilledButton.icon(
                  onPressed: () => Navigator.pop(
                    context,
                    TemplateApplyResult(
                      action: 'apply',
                      walletId: _walletId,
                      actualAmount: actualAmount,
                      adjustedItems: adjustedItems,
                      wasAdjusted: isAdjusted,
                    ),
                  ),
                  icon: const Icon(Icons.bolt_rounded, size: 18),
                  label: Text(
                    '${widget.primaryLabel} • ${CurrencyFormatter.formatCompact(actualAmount)}',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
