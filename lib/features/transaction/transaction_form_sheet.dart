import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/constants/app_icons.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/utils/amount_parser.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/haptics.dart';
import 'package:sakuin/core/utils/quick_input_parser.dart';
import 'package:sakuin/core/utils/thousands_input_formatter.dart';
import 'package:sakuin/core/widgets/attachment_picker_card.dart';
import 'package:sakuin/core/widgets/category_icon.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/core/widgets/nominal_shortcut_bar.dart';
import 'package:sakuin/features/category/category_form_sheet.dart';
import 'package:sakuin/features/debt/debt_providers.dart';
import 'package:sakuin/features/debt/settle_debt_from_income_sheet.dart';
import 'package:sakuin/features/template/template_picker_sheet.dart';
import 'package:sakuin/features/template/template_providers.dart';
import 'package:sakuin/features/transaction/split_transaction_sheet.dart';
import 'package:sakuin/features/transaction/transaction_providers.dart';
import 'package:sakuin/features/trust/trust_form_sheet.dart';
import 'package:sakuin/features/trust/trust_providers.dart';
import 'package:sakuin/features/wallet/income_allocation_sheet.dart';
import 'package:sakuin/features/wallet/wallet_form_sheet.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

Future<bool?> showTransactionFormSheet(
  BuildContext context, {
  TransactionDetail? existing,
  TransactionDetail? duplicateFrom,
  ItemMemoryData? prefillItem,
  QuickParsedTransaction? prefillParsed,
  String initialType = 'expense',
  String? externalRef,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.94,
      child: TransactionFormSheet(
        existing: existing,
        duplicateFrom: duplicateFrom,
        prefillItem: prefillItem,
        prefillParsed: prefillParsed,
        initialType: initialType,
        externalRef: externalRef,
      ),
    ),
  );
}

class TransactionFormSheet extends ConsumerStatefulWidget {
  const TransactionFormSheet({
    super.key,
    this.existing,
    this.duplicateFrom,
    this.prefillItem,
    this.prefillParsed,
    this.initialType = 'expense',
    this.externalRef,
  });

  final TransactionDetail? existing;
  final TransactionDetail? duplicateFrom;
  final ItemMemoryData? prefillItem;
  final QuickParsedTransaction? prefillParsed;
  final String initialType;
  final String? externalRef;

  @override
  ConsumerState<TransactionFormSheet> createState() =>
      _TransactionFormSheetState();
}

class _TransactionFormSheetState extends ConsumerState<TransactionFormSheet> {
  late String _type; // 'expense' | 'income' | 'transfer'
  final _amountCtrl = TextEditingController();
  final _unitPriceCtrl = TextEditingController();
  final _itemCtrl = TextEditingController();
  final _merchantCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _feeCtrl = TextEditingController();
  final _amountFocus = FocusNode();
  final _itemFocus = FocusNode();
  final _merchantFocus = FocusNode();

  int _quantity = 1;
  String? _attachmentPath;
  bool _attachmentCleared = false;
  int? _categoryId;
  int? _walletId;
  int? _toWalletId;
  int? _pocketId;
  int? _toPocketId;
  late DateTime _occurredAt;
  bool _showNoteField = false;
  bool _saving = false;

  /// Khusus pemasukan baru di saku yang punya pos budget: langsung buka opsi bagi persentase (%)
  /// setelah simpan, kecuali pengguna memilih 1 pos tertentu atau memilih Belum Dialokasikan.
  bool _splitIncomeByPercent = true;

  List<Category> _orderedCategories = [];
  List<ItemMemoryData> _suggestions = [];
  List<MerchantMemoryData> _merchantSuggestions = [];

  void _setAmountValue(int amount) {
    final text = amount > 0
        ? CurrencyFormatter.format(amount, withSymbol: false)
        : '';
    _amountCtrl.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _setUnitPriceValue(int unitPrice) {
    final text = unitPrice > 0
        ? CurrencyFormatter.format(unitPrice, withSymbol: false)
        : '';
    _unitPriceCtrl.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _changeQuantity(int newQty) {
    final safeQty = newQty.clamp(1, 999);
    if (safeQty == _quantity) return;
    final currentUnit =
        AmountParser.parse(_unitPriceCtrl.text) ??
        (_parsedAmount > 0 ? (_parsedAmount ~/ _quantity) : 0);
    setState(() {
      _quantity = safeQty;
      if (currentUnit > 0) {
        _setUnitPriceValue(currentUnit);
        _setAmountValue(currentUnit * _quantity);
      }
    });
  }

  void _onUnitPriceChanged() {
    final unit = AmountParser.parse(_unitPriceCtrl.text) ?? 0;
    setState(() {
      if (unit > 0) {
        _setAmountValue(unit * _quantity);
      }
    });
  }

  void _onTotalAmountChanged() {
    final total = _parsedAmount;
    setState(() {
      if (_quantity > 1 && total > 0) {
        _setUnitPriceValue(total ~/ _quantity);
      } else if (_quantity == 1 && _unitPriceCtrl.text.isNotEmpty) {
        _setUnitPriceValue(total);
      }
    });
  }

  Future<void> _applyTemplateFromForm() async {
    final picked = await showTemplatePickerSheet(
      context,
      filterType: _type == 'transfer' ? 'expense' : _type,
      targetAmount: _parsedAmount > 0 ? _parsedAmount : null,
      merchantHint: _merchantCtrl.text.trim(),
      title: 'Pakai Paket Transaksi',
      subtitle:
          'Pilih paket untuk mengisi form atau mencatat multi-item langsung.',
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
        _type = picked.template.type;
        _quantity = it.quantity < 1 ? 1 : it.quantity;
        _setUnitPriceValue(it.unitPrice);
        _setAmountValue(it.amount);
        _itemCtrl.text = it.itemName;
        if (picked.template.merchantName != null) {
          _merchantCtrl.text = picked.template.merchantName!;
        }
        if (it.categoryId != null) _categoryId = it.categoryId;
        if (it.pocketId != null) _pocketId = it.pocketId;
        if (picked.template.defaultWalletId != null) {
          _walletId = picked.template.defaultWalletId;
        }
        final itemNote = it.note.isNotEmpty ? it.note : picked.template.note;
        if (itemNote.isNotEmpty) {
          _noteCtrl.text = itemNote;
          _showNoteField = true;
        }
      });
      await _loadCategories();
      return;
    }

    final wallets =
        ref.read(walletsWithBalancesProvider).valueOrNull ?? const [];
    final effectiveWalletId =
        _walletId ??
        picked.template.defaultWalletId ??
        (wallets.isNotEmpty ? wallets.first.wallet.id : null);
    if (effectiveWalletId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih dompet terlebih dahulu')),
      );
      return;
    }

    final choice = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NeobankSheetHeader(
                title: 'Pakai Paket "${picked.template.name}"',
                subtitle:
                    '${picked.items.length} item (${picked.totalQuantity} qty) • Total ${CurrencyFormatter.format(picked.totalAmount)}',
                padding: const EdgeInsets.only(bottom: 16),
              ),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.pop(ctx, 'customize'),
                      icon: const Icon(Icons.tune_rounded, size: 18),
                      label: const Text('Sesuaikan'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => Navigator.pop(ctx, 'apply'),
                      icon: const Icon(Icons.bolt_rounded, size: 18),
                      label: const Text('Catat Langsung'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;

    if (choice == 'customize') {
      await ref
          .read(templateActionsProvider)
          .markTemplateUsed(picked.template.id);
      if (!mounted) return;
      final saved = await showSplitNewTransactionSheet(
        context,
        totalAmount: picked.totalAmount,
        walletId: effectiveWalletId,
        occurredAt: _occurredAt,
        merchantName: picked.template.merchantName ?? picked.template.name,
        externalRef: widget.externalRef,
        type: picked.template.type,
        initialTemplate: picked,
      );
      if (saved == true && mounted) {
        Navigator.of(context).pop(true);
      }
      return;
    }

    await ref
        .read(templateActionsProvider)
        .applyTemplate(
          templateId: picked.template.id,
          walletId: effectiveWalletId,
          occurredAt: _occurredAt,
          attachmentPath: _attachmentPath,
          externalRef: widget.externalRef,
        );
    AppHaptics.medium(haptics);
    if (mounted) {
      Navigator.of(context).pop(true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Paket "${picked.template.name}" (${CurrencyFormatter.format(picked.totalAmount)}) berhasil dicatat',
          ),
        ),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _occurredAt = DateTime.now();

    if (widget.existing != null) {
      final tx = widget.existing!.transaction;
      _type = tx.type;
      _quantity = tx.quantity < 1 ? 1 : tx.quantity;
      _setAmountValue(tx.amount);
      if (tx.unitPrice != null && tx.unitPrice! > 0) {
        _setUnitPriceValue(tx.unitPrice!);
      } else if (_quantity > 1 && tx.amount > 0) {
        _setUnitPriceValue(tx.amount ~/ _quantity);
      }
      _attachmentPath = tx.attachmentPath;
      _itemCtrl.text = tx.itemName ?? '';
      _merchantCtrl.text = tx.merchantName ?? '';
      _noteCtrl.text = tx.note;
      _feeCtrl.text = tx.fee > 0
          ? CurrencyFormatter.format(tx.fee, withSymbol: false)
          : '';
      _categoryId = tx.categoryId;
      _walletId = tx.walletId;
      _toWalletId = tx.toWalletId;
      _pocketId = tx.pocketId;
      _toPocketId = tx.toPocketId;
      _occurredAt = DateTime.fromMillisecondsSinceEpoch(tx.occurredAt)
          .toLocal();
      _showNoteField = tx.note.isNotEmpty;
    } else if (widget.duplicateFrom != null) {
      final tx = widget.duplicateFrom!.transaction;
      _type = tx.type;
      _quantity = tx.quantity < 1 ? 1 : tx.quantity;
      _setAmountValue(tx.amount);
      if (tx.unitPrice != null && tx.unitPrice! > 0) {
        _setUnitPriceValue(tx.unitPrice!);
      } else if (_quantity > 1 && tx.amount > 0) {
        _setUnitPriceValue(tx.amount ~/ _quantity);
      }
      _itemCtrl.text = tx.itemName ?? '';
      _merchantCtrl.text = tx.merchantName ?? '';
      _noteCtrl.text = tx.note;
      _feeCtrl.text = tx.fee > 0
          ? CurrencyFormatter.format(tx.fee, withSymbol: false)
          : '';
      _categoryId = tx.categoryId;
      _walletId = tx.walletId;
      _toWalletId = tx.toWalletId;
      _pocketId = tx.pocketId;
      _toPocketId = tx.toPocketId;
      _occurredAt = DateTime.now();
      _showNoteField = tx.note.isNotEmpty;
    } else if (widget.prefillItem != null) {
      final item = widget.prefillItem!;
      _type = item.type;
      _quantity = 1;
      final unit = item.lastUnitPrice ?? item.lastAmount;
      _setAmountValue(unit);
      if (unit > 0) _setUnitPriceValue(unit);
      _itemCtrl.text = item.displayName;
      _merchantCtrl.text = item.lastMerchantName ?? '';
      _noteCtrl.text = item.lastNote;
      _categoryId = item.lastCategoryId;
      _walletId = item.lastWalletId;
      _pocketId = item.lastPocketId;
      _occurredAt = DateTime.now();
      _showNoteField = item.lastNote.isNotEmpty;
    } else if (widget.prefillParsed != null) {
      final p = widget.prefillParsed!;
      _type = p.type;
      _quantity = p.quantity < 1 ? 1 : p.quantity;
      _setAmountValue(p.amount);
      if (p.unitPrice != null && p.unitPrice! > 0) {
        _setUnitPriceValue(p.unitPrice!);
      } else if (_quantity > 1 && p.amount > 0) {
        _setUnitPriceValue(p.amount ~/ _quantity);
      }
      _itemCtrl.text = p.itemName ?? '';
      _merchantCtrl.text = p.merchantName ?? '';
      _noteCtrl.text = p.note;
      _categoryId = p.categoryId;
      _walletId = p.walletId ?? ref.read(settingsProvider).lastWalletId;
      _pocketId = p.pocketId;
      _occurredAt = DateTime.now();
      _showNoteField = p.note.isNotEmpty;
    } else {
      _type = widget.initialType;
      _walletId = ref.read(settingsProvider).lastWalletId;
    }

    _loadCategories();
    _loadSuggestions('');
    _loadMerchantSuggestions('');
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _unitPriceCtrl.dispose();
    _itemCtrl.dispose();
    _merchantCtrl.dispose();
    _noteCtrl.dispose();
    _feeCtrl.dispose();
    _amountFocus.dispose();
    _itemFocus.dispose();
    _merchantFocus.dispose();
    super.dispose();
  }

  Future<void> _loadCategories() async {
    if (_type == 'transfer') {
      if (mounted) setState(() => _orderedCategories = []);
      return;
    }
    final db = ref.read(appDatabaseProvider);
    final cats = await db.getCategoriesByRecentUsage(_type);
    if (!mounted) return;
    setState(() {
      _orderedCategories = cats;
      if (_categoryId == null || !cats.any((c) => c.id == _categoryId)) {
        _categoryId = cats.isNotEmpty ? cats.first.id : null;
      }
    });
  }

  Future<void> _loadSuggestions(String query) async {
    if (_type == 'transfer') {
      if (mounted) setState(() => _suggestions = []);
      return;
    }
    final db = ref.read(appDatabaseProvider);
    final results = await db.searchItemMemory(query, type: _type, limit: 6);
    if (!mounted) return;
    setState(() => _suggestions = results);
  }

  Future<void> _loadMerchantSuggestions(String query) async {
    if (_type == 'transfer') {
      if (mounted) setState(() => _merchantSuggestions = []);
      return;
    }
    final db = ref.read(appDatabaseProvider);
    final results = await db.searchMerchantMemory(query, type: _type, limit: 6);
    if (!mounted) return;
    setState(() => _merchantSuggestions = results);
  }

  void _applyItemSuggestion(ItemMemoryData item) {
    final haptics = ref.read(settingsProvider).hapticsEnabled;
    AppHaptics.selection(haptics);
    FocusScope.of(context).unfocus();
    setState(() {
      _type = item.type;
      _itemCtrl.text = item.displayName;
      if (item.lastMerchantName != null &&
          item.lastMerchantName!.trim().isNotEmpty) {
        _merchantCtrl.text = item.lastMerchantName!.trim();
      }
      final unit = item.lastUnitPrice ?? item.lastAmount;
      if (_quantity > 1 && unit > 0) {
        _setUnitPriceValue(unit);
        _setAmountValue(unit * _quantity);
      } else {
        _setAmountValue(unit);
        if (unit > 0) _setUnitPriceValue(unit);
      }
      if (item.lastCategoryId != null) _categoryId = item.lastCategoryId;
      if (item.lastWalletId != null) _walletId = item.lastWalletId;
      _pocketId = item.lastPocketId;
      _noteCtrl.text = item.lastNote;
      if (item.lastNote.isNotEmpty) _showNoteField = true;
      _suggestions = [];
    });
  }

  void _applyMerchantSuggestion(MerchantMemoryData merchant) {
    final haptics = ref.read(settingsProvider).hapticsEnabled;
    AppHaptics.selection(haptics);
    FocusScope.of(context).unfocus();
    setState(() {
      _type = merchant.type;
      _merchantCtrl.text = merchant.displayMerchant;
      if (merchant.lastItemName != null &&
          merchant.lastItemName!.trim().isNotEmpty) {
        _itemCtrl.text = merchant.lastItemName!.trim();
      }
      if (merchant.lastAmount > 0) {
        _setAmountValue(merchant.lastAmount);
      }
      if (merchant.lastCategoryId != null) {
        _categoryId = merchant.lastCategoryId;
      }
      if (merchant.lastWalletId != null) {
        _walletId = merchant.lastWalletId;
      }
      _pocketId = merchant.lastPocketId;
      _noteCtrl.text = merchant.lastNote;
      if (merchant.lastNote.isNotEmpty) _showNoteField = true;
      _merchantSuggestions = [];
    });
  }

  Future<void> _repeatLastTransaction() async {
    final latest = await ref.read(appDatabaseProvider).getLatestTransaction();
    if (!mounted) return;
    if (latest == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Belum ada transaksi sebelumnya')),
      );
      return;
    }
    final tx = latest.transaction;
    AppHaptics.selection(ref.read(settingsProvider).hapticsEnabled);
    setState(() {
      _type = tx.type;
      _setAmountValue(tx.amount);
      _itemCtrl.text = tx.itemName ?? '';
      _merchantCtrl.text = tx.merchantName ?? '';
      _noteCtrl.text = tx.note;
      _feeCtrl.text = tx.fee > 0
          ? CurrencyFormatter.format(tx.fee, withSymbol: false)
          : '';
      _categoryId = tx.categoryId;
      _walletId = tx.walletId;
      _toWalletId = tx.toWalletId;
      _pocketId = tx.pocketId;
      _toPocketId = tx.toPocketId;
      _occurredAt = DateTime.now();
      _showNoteField = tx.note.isNotEmpty;
    });
    await _loadCategories();
  }

  int get _parsedAmount => AmountParser.parse(_amountCtrl.text) ?? 0;

  Future<void> _createCategory() async {
    FocusScope.of(context).unfocus();
    final newId = await showCategoryFormSheet(
      context,
      initialType: _type == 'income' ? 'income' : 'expense',
    );
    if (newId == null || !mounted) return;
    await _loadCategories();
    if (!mounted) return;
    if (_orderedCategories.any((c) => c.id == newId)) {
      AppHaptics.selection(ref.read(settingsProvider).hapticsEnabled);
      setState(() => _categoryId = newId);
    }
  }

  Future<void> _pickAllCategories() async {
    final selected = await showModalBottomSheet<int>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NeobankSheetHeader(
                title: 'Pilih Kategori',
                trailing: TextButton.icon(
                  onPressed: () => Navigator.pop(ctx, -1),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Tambah'),
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final cat in _orderedCategories)
                        ChoiceChip(
                          avatar: Icon(
                            AppIcons.fromKey(cat.icon),
                            size: 17,
                            color: Color(cat.color),
                          ),
                          label: Text(cat.name),
                          selected: _categoryId == cat.id,
                          onSelected: (_) => Navigator.pop(ctx, cat.id),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (selected == -1) {
      await _createCategory();
    } else if (selected != null) {
      setState(() => _categoryId = selected);
    }
  }

  Future<void> _save(List<WalletWithBalance> wallets) async {
    if (_saving) return;
    final amount = _parsedAmount;
    if (amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Masukkan nominal lebih dari Rp 0')),
      );
      return;
    }
    if (wallets.isEmpty || _walletId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Buat minimal satu dompet terlebih dahulu'),
        ),
      );
      return;
    }
    if (_type == 'transfer') {
      if (_toWalletId == null || _toWalletId == _walletId) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Pilih dompet asal & tujuan yang berbeda. Untuk pindah jatah pos, gunakan tombol "Pindah" di tab Dompet.',
            ),
          ),
        );
        return;
      }
    }

    setState(() => _saving = true);
    final fee = _type == 'transfer' && _feeCtrl.text.trim().isNotEmpty
        ? (AmountParser.parse(_feeCtrl.text) ?? 0)
        : 0;
    final effectiveTransferPocketId = (_type == 'transfer' && fee > 0)
        ? _pocketId
        : null;

    final unitParsed = AmountParser.parse(_unitPriceCtrl.text);
    final effectiveQty = _type == 'transfer' ? 1 : _quantity;
    final effectiveUnitPrice = _type == 'transfer'
        ? null
        : (unitParsed != null && unitParsed > 0
              ? unitParsed
              : (effectiveQty > 1 ? (amount ~/ effectiveQty) : null));

    await ref
        .read(transactionActionsProvider)
        .saveTransaction(
          existingId: widget.existing?.transaction.id,
          type: _type,
          amount: amount,
          quantity: effectiveQty,
          unitPrice: effectiveUnitPrice,
          attachmentPath: _attachmentPath,
          clearAttachment: _attachmentCleared && _attachmentPath == null,
          walletId: _walletId!,
          categoryId: _type == 'transfer' ? null : _categoryId,
          toWalletId: _type == 'transfer' ? _toWalletId : null,
          pocketId: _type == 'transfer' ? effectiveTransferPocketId : _pocketId,
          toPocketId: _type == 'transfer' ? effectiveTransferPocketId : null,
          fee: fee,
          note: _noteCtrl.text.trim(),
          itemName: _type == 'transfer' ? null : _itemCtrl.text.trim(),
          merchantName: _type == 'transfer' ? null : _merchantCtrl.text.trim(),
          externalRef: widget.externalRef,
          occurredAt: _occurredAt,
        );

    AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);

    // Jika pemasukan baru & ada Pos Budget Global & mode Bagi Persentase aktif,
    // langsung tampilkan sheet pembagian persentase ke tiap Pos Global + Belum Dialokasikan.
    if (mounted &&
        _type == 'income' &&
        widget.existing == null &&
        _pocketId == null &&
        _splitIncomeByPercent) {
      final globalPockets =
          ref.read(allActivePocketsProvider).valueOrNull ?? const [];
      if (globalPockets.isNotEmpty) {
        final walletName =
            wallets
                .where((w) => w.wallet.id == _walletId)
                .firstOrNull
                ?.wallet
                .name ??
            'Dompet';
        await showIncomePercentageAllocationSheet(
          context,
          walletId: _walletId,
          walletName: walletName,
          incomeAmount: amount,
          pockets: globalPockets,
          incomeTitle: _itemCtrl.text.trim(),
        );
      }
    }

    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final wallets =
        ref.watch(walletsWithBalancesProvider).valueOrNull ?? const [];
    final allPockets =
        ref.watch(allActivePocketsProvider).valueOrNull ?? const [];
    final openReceivablesCount =
        (ref.watch(allDebtsProvider).valueOrNull ?? const [])
            .where(
              (d) =>
                  d.debt.status == 'open' &&
                  d.debt.direction == 'they_owe' &&
                  d.remaining > 0,
            )
            .length;
    final openTrustFunds = ref.watch(openTrustFundsProvider);
    final hasTemplates =
        (ref.watch(transactionTemplatesProvider).valueOrNull ?? const [])
            .isNotEmpty;
    final haptics = ref.watch(settingsProvider.select((s) => s.hapticsEnabled));

    if (_walletId == null && wallets.isNotEmpty) {
      _walletId = wallets.first.wallet.id;
    } else if (_walletId != null &&
        wallets.isNotEmpty &&
        !wallets.any((w) => w.wallet.id == _walletId)) {
      _walletId = wallets.first.wallet.id;
    }
    if (_type == 'transfer' && wallets.isNotEmpty) {
      _toWalletId ??= wallets.length >= 2
          ? wallets
                .firstWhere(
                  (w) => w.wallet.id != _walletId,
                  orElse: () => wallets.last,
                )
                .wallet
                .id
          : wallets.first.wallet.id;
    }

    // Pos Budget bersifat Global: semua amplop aktif dapat dipakai dari dompet mana saja
    final walletPockets = allPockets;
    if (_pocketId != null &&
        !walletPockets.any((p) => p.pocket.id == _pocketId)) {
      _pocketId = null;
    }
    if (_toPocketId != null &&
        !walletPockets.any((p) => p.pocket.id == _toPocketId)) {
      _toPocketId = null;
    }

    final isDark = AppColors.isDark(context);
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);
    final primaryAccent = AppColors.accent(context);
    final accentColor = _type == 'expense'
        ? AppColors.expense(context)
        : (_type == 'income'
              ? AppColors.income(context)
              : AppColors.transfer(context));
    final accentTint = _type == 'expense'
        ? AppColors.expenseContainer(context)
        : (_type == 'income'
              ? AppColors.incomeContainer(context)
              : AppColors.transferContainer(context));
    final onActionButton = isDark
        ? (_type == 'income'
              ? AppColors.onAccentDark
              : (_type == 'expense'
                    ? const Color(0xFF28050D)
                    : const Color(0xFF071A38)))
        : Colors.white;

    final isEdit = widget.existing != null;
    final top5Categories = _orderedCategories.take(5).toList();
    if (_categoryId != null &&
        !top5Categories.any((c) => c.id == _categoryId)) {
      final selectedCat = _orderedCategories
          .where((c) => c.id == _categoryId)
          .firstOrNull;
      if (selectedCat != null) {
        top5Categories.add(selectedCat);
      }
    }

    final today = DateTime.now();
    final todayKey = AppDateUtils.toDayKey(today);
    final yesterday = today.subtract(const Duration(days: 1));
    final yesterdayKey = AppDateUtils.toDayKey(yesterday);
    final selectedKey = AppDateUtils.toDayKey(_occurredAt);

    return Scaffold(
      backgroundColor: AppColors.surface(context),
      body: Column(
        children: [
          // Drag handle halus + NeobankSheetHeader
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
            title: isEdit ? 'Edit Transaksi' : 'Catat Transaksi',
            padding: const EdgeInsets.fromLTRB(20, 12, 14, 12),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isEdit && hasTemplates)
                  IconButton(
                    tooltip: 'Pakai Paket Transaksi',
                    icon: Icon(
                      Icons.layers_outlined,
                      size: 20,
                      color: primaryAccent,
                    ),
                    onPressed: _applyTemplateFromForm,
                  ),
                if (!isEdit)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    onPressed: _repeatLastTransaction,
                    icon: const Icon(Icons.history_rounded, size: 17),
                    label: const Text('Ulangi'),
                  ),
                const SizedBox(width: 2),
                Material(
                  color: AppColors.surfaceSubtle(context),
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => Navigator.of(context).pop(),
                    child: SizedBox(
                      width: 34,
                      height: 34,
                      child: Icon(Icons.close_rounded, size: 18, color: muted),
                    ),
                  ),
                ),
              ],
            ),
          ),

          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              children: [
                // 1. Pemilih Tipe Transaksi (Neobank pill switcher)
                _TypeSegmentedBar(
                  selected: _type,
                  onChanged: (next) {
                    AppHaptics.selection(haptics);
                    setState(() => _type = next);
                    _loadCategories();
                    _loadSuggestions(_itemCtrl.text);
                    _loadMerchantSuggestions(_merchantCtrl.text);
                  },
                ),
                const SizedBox(height: 16),

                // 2. Kartu Nominal tenang dengan aksen semantik
                NeobankCard(
                  color: accentTint.withValues(alpha: isDark ? 0.65 : 0.72),
                  borderColor: accentColor.withValues(
                    alpha: isDark ? 0.30 : 0.22,
                  ),
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Nominal',
                        style: tt.labelMedium?.copyWith(
                          color: accentColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      TextField(
                        controller: _amountCtrl,
                        focusNode: _amountFocus,
                        autofocus:
                            !isEdit &&
                            widget.duplicateFrom == null &&
                            widget.prefillItem == null &&
                            widget.prefillParsed == null,
                        keyboardType: TextInputType.number,
                        inputFormatters: [ThousandsSeparatorInputFormatter()],
                        textAlign: TextAlign.right,
                        style: tt.displaySmall?.copyWith(
                          fontSize: 30,
                          fontWeight: FontWeight.w600,
                          color: accentColor,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                        decoration: InputDecoration(
                          prefixText: 'Rp ',
                          prefixStyle: tt.titleLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: accentColor.withValues(alpha: 0.75),
                          ),
                          hintText: '0',
                          hintStyle: tt.displaySmall?.copyWith(
                            fontSize: 30,
                            fontWeight: FontWeight.w600,
                            color: accentColor.withValues(alpha: 0.30),
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 6,
                          ),
                        ),
                        onChanged: (_) => _onTotalAmountChanged(),
                      ),
                      const SizedBox(height: 8),
                      NominalShortcutBar(
                        controller: _amountCtrl,
                        hapticsEnabled: haptics,
                        onChanged: _onTotalAmountChanged,
                      ),
                      if (_type != 'transfer') ...[
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Container(
                              decoration: BoxDecoration(
                                color: AppColors.surface(context)
                                    .withValues(alpha: 0.90),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: AppColors.border(context),
                                ),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                                vertical: 2,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'Kurangi qty',
                                    visualDensity: VisualDensity.compact,
                                    constraints: const BoxConstraints(
                                      minWidth: 34,
                                      minHeight: 34,
                                    ),
                                    icon: const Icon(
                                      Icons.remove_rounded,
                                      size: 17,
                                    ),
                                    onPressed: _quantity > 1
                                        ? () {
                                            AppHaptics.selection(haptics);
                                            _changeQuantity(_quantity - 1);
                                          }
                                        : null,
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                    ),
                                    child: Text(
                                      '${_quantity}x',
                                      style: tt.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: accentColor,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Tambah qty',
                                    visualDensity: VisualDensity.compact,
                                    constraints: const BoxConstraints(
                                      minWidth: 34,
                                      minHeight: 34,
                                    ),
                                    icon: const Icon(
                                      Icons.add_rounded,
                                      size: 17,
                                    ),
                                    onPressed: () {
                                      AppHaptics.selection(haptics);
                                      _changeQuantity(_quantity + 1);
                                    },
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
                                onChanged: (_) => _onUnitPriceChanged(),
                                style: tt.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                                decoration: InputDecoration(
                                  isDense: true,
                                  filled: true,
                                  fillColor: AppColors.surface(context)
                                      .withValues(alpha: 0.90),
                                  labelText: 'Harga / item',
                                  prefixText: 'Rp ',
                                  hintText: _parsedAmount > 0
                                      ? CurrencyFormatter.format(
                                          _parsedAmount ~/ _quantity,
                                          withSymbol: false,
                                        )
                                      : '0',
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 11,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                // 3. Nama Item + Autocomplete Item Memory (Pengeluaran / Pemasukan)
                if (_type != 'transfer') ...[
                  TextField(
                    controller: _itemCtrl,
                    focusNode: _itemFocus,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: _loadSuggestions,
                    decoration: InputDecoration(
                      labelText: 'Nama item (opsional)',
                      hintText: 'Contoh: Ayam goreng, Kopi susu, Bensin',
                      prefixIcon: const Icon(Icons.receipt_outlined, size: 20),
                      suffixIcon: _itemCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () {
                                _itemCtrl.clear();
                                _loadSuggestions('');
                                setState(() {});
                              },
                            )
                          : null,
                    ),
                  ),
                  if (_suggestions.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 36,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _suggestions.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (_, idx) {
                          final item = _suggestions[idx];
                          final label =
                              item.lastMerchantName != null &&
                                  item.lastMerchantName!.trim().isNotEmpty
                              ? '${item.displayName} • ${item.lastMerchantName} • ${CurrencyFormatter.formatCompact(item.lastAmount)}'
                              : '${item.displayName} • ${CurrencyFormatter.formatCompact(item.lastAmount)}';
                          return _SuggestionChip(
                            icon: item.isPinned
                                ? Icons.push_pin_rounded
                                : Icons.history_rounded,
                            label: label,
                            onTap: () => _applyItemSuggestion(item),
                          );
                        },
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),

                  // 3b. Nama Merchant / Toko + Autocomplete
                  TextField(
                    controller: _merchantCtrl,
                    focusNode: _merchantFocus,
                    textCapitalization: TextCapitalization.words,
                    onChanged: _loadMerchantSuggestions,
                    decoration: InputDecoration(
                      labelText: _type == 'expense'
                          ? 'Merchant / tempat (opsional)'
                          : 'Sumber / pengirim (opsional)',
                      hintText: _type == 'expense'
                          ? 'Contoh: Indomaret, Kopi Kenangan, Gojek'
                          : 'Contoh: Kantor, Orang tua, Klien',
                      prefixIcon: const Icon(
                        Icons.storefront_outlined,
                        size: 20,
                      ),
                      suffixIcon: _merchantCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () {
                                _merchantCtrl.clear();
                                _loadMerchantSuggestions('');
                                setState(() {});
                              },
                            )
                          : null,
                    ),
                  ),
                  if (_merchantSuggestions.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 36,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _merchantSuggestions.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (_, idx) {
                          final m = _merchantSuggestions[idx];
                          final parts = <String>[m.displayMerchant];
                          if (m.lastItemName != null &&
                              m.lastItemName!.trim().isNotEmpty) {
                            parts.add(m.lastItemName!.trim());
                          }
                          if (m.lastAmount > 0) {
                            parts.add(
                              CurrencyFormatter.formatCompact(m.lastAmount),
                            );
                          }
                          return _SuggestionChip(
                            icon: Icons.storefront_outlined,
                            label: parts.join(' • '),
                            onTap: () => _applyMerchantSuggestion(m),
                          );
                        },
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),

                  // 4. Kategori (Top 5 terbaru + Lainnya + Tambah)
                  Text('Kategori', style: tt.labelMedium),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final cat in top5Categories)
                        ChoiceChip(
                          avatar: Icon(
                            AppIcons.fromKey(cat.icon),
                            size: 17,
                            color: Color(cat.color),
                          ),
                          label: Text(cat.name),
                          selected: _categoryId == cat.id,
                          onSelected: (_) {
                            AppHaptics.selection(haptics);
                            setState(() => _categoryId = cat.id);
                          },
                        ),
                      if (_orderedCategories.length > 5)
                        ActionChip(
                          avatar: const Icon(Icons.apps_rounded, size: 17),
                          label: const Text('Lainnya'),
                          onPressed: _pickAllCategories,
                        ),
                      ActionChip(
                        avatar: Icon(
                          Icons.add_rounded,
                          size: 17,
                          color: primaryAccent,
                        ),
                        label: const Text('Tambah'),
                        onPressed: _createCategory,
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                ],

                // 5. Dompet / Saku — atau Dari/Ke Dompet + Biaya Admin untuk Transfer
                if (wallets.isEmpty)
                  NeobankCard(
                    padding: EdgeInsets.zero,
                    child: ListTile(
                      leading: const Icon(
                        Icons.account_balance_wallet_outlined,
                      ),
                      title: const Text('Belum ada dompet'),
                      trailing: FilledButton.tonal(
                        onPressed: () => showWalletFormSheet(context),
                        child: const Text('Buat'),
                      ),
                    ),
                  )
                else if (_type != 'transfer') ...[
                  Text('Dompet / Saku', style: tt.labelMedium),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final wb in wallets)
                        ChoiceChip(
                          avatar: CategoryIconBadge(
                            iconKey: wb.wallet.icon,
                            colorValue: wb.wallet.color,
                            size: 24,
                            iconSize: 13,
                          ),
                          label: Text(wb.wallet.name),
                          selected: _walletId == wb.wallet.id,
                          onSelected: (_) {
                            AppHaptics.selection(haptics);
                            setState(() {
                              _walletId = wb.wallet.id;
                            });
                          },
                        ),
                    ],
                  ),
                  if (_type == 'income' &&
                      !isEdit &&
                      openReceivablesCount > 0 &&
                      _walletId != null) ...[
                    const SizedBox(height: 14),
                    NeobankCard(
                      color: AppColors.accentSoft(context),
                      borderColor: primaryAccent.withValues(alpha: 0.25),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      radius: 16,
                      child: Row(
                        children: [
                          Icon(
                            Icons.handshake_outlined,
                            color: primaryAccent,
                            size: 20,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Pelunasan hutang orang lain?',
                                  style: tt.labelLarge?.copyWith(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '$openReceivablesCount piutang aktif — potong otomatis tanpa dobel pemasukan',
                                  style: tt.bodySmall?.copyWith(color: muted),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonal(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 38),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                            ),
                            onPressed: () async {
                              final amt = _parsedAmount;
                              if (amt <= 0) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Isi nominal transfer masuk dulu',
                                    ),
                                  ),
                                );
                                return;
                              }
                              final walletName = wallets
                                  .where((w) => w.wallet.id == _walletId)
                                  .firstOrNull
                                  ?.wallet
                                  .name;
                              final res = await showSettleDebtFromIncomeSheet(
                                context,
                                incomingAmount: amt,
                                initialWalletId: _walletId!,
                                occurredAt: _occurredAt,
                                senderHint: _merchantCtrl.text.trim().isNotEmpty
                                    ? _merchantCtrl.text.trim()
                                    : _itemCtrl.text.trim(),
                                bankName: walletName,
                              );
                              if (res != null && context.mounted) {
                                Navigator.of(context).pop(true);
                              }
                            },
                            child: const Text('Lunasin'),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (!isEdit &&
                      _type != 'transfer' &&
                      openTrustFunds.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    NeobankCard(
                      color: AppColors.surfaceSubtle(context),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      radius: 16,
                      child: Row(
                        children: [
                          Icon(
                            Icons.card_travel_rounded,
                            color: primaryAccent,
                            size: 20,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Transaksi Dana Titipan?',
                                  style: tt.labelLarge?.copyWith(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${openTrustFunds.length} titipan aktif — saldo dompet update tanpa masuk laporan pribadi',
                                  style: tt.bodySmall?.copyWith(color: muted),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonal(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 38),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                            ),
                            onPressed: () async {
                              final amt = _parsedAmount;
                              final saved = await showRecordToTrustFundSheet(
                                context,
                                initialEntryType: _type == 'income'
                                    ? 'deposit'
                                    : 'spend',
                                initialAmount: amt > 0 ? amt : null,
                                initialWalletId: _walletId,
                                initialTitle: _itemCtrl.text.trim(),
                                initialMerchantName: _merchantCtrl.text.trim(),
                                initialNote: _noteCtrl.text.trim(),
                                initialOccurredAt: _occurredAt,
                              );
                              if (saved == true && context.mounted) {
                                Navigator.of(context).pop(true);
                              }
                            },
                            child: Text(_type == 'income' ? 'Masuk' : 'Pakai'),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (walletPockets.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    Text(
                      _type == 'income' && !isEdit
                          ? 'Alokasi Pos Budget Global'
                          : 'Pos Budget Global (opsional)',
                      style: tt.labelMedium,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (_type == 'income' && !isEdit)
                          ChoiceChip(
                            avatar: Icon(
                              Icons.pie_chart_rounded,
                              size: 16,
                              color: primaryAccent,
                            ),
                            label: const Text('Bagi per Persentase (%)'),
                            selected:
                                _pocketId == null && _splitIncomeByPercent,
                            onSelected: (_) {
                              AppHaptics.selection(haptics);
                              setState(() {
                                _pocketId = null;
                                _splitIncomeByPercent = true;
                              });
                            },
                          ),
                        ChoiceChip(
                          label: Text(
                            _type == 'income' && !isEdit
                                ? 'Belum Dialokasikan'
                                : 'Saldo Bebas',
                          ),
                          selected:
                              _pocketId == null &&
                              !(_type == 'income' &&
                                  !isEdit &&
                                  _splitIncomeByPercent),
                          onSelected: (_) {
                            AppHaptics.selection(haptics);
                            setState(() {
                              _pocketId = null;
                              _splitIncomeByPercent = false;
                            });
                          },
                        ),
                        for (final p in walletPockets)
                          ChoiceChip(
                            avatar: Icon(
                              AppIcons.fromKey(p.pocket.icon),
                              size: 16,
                              color: Color(p.pocket.color),
                            ),
                            label: Text(
                              '${p.pocket.name} (${CurrencyFormatter.formatCompact(p.balance)})',
                            ),
                            selected: _pocketId == p.pocket.id,
                            onSelected: (_) {
                              AppHaptics.selection(haptics);
                              setState(() {
                                _pocketId = p.pocket.id;
                                _splitIncomeByPercent = false;
                              });
                            },
                          ),
                      ],
                    ),
                    if (_type == 'income' && isEdit && _parsedAmount > 0) ...[
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final walletName =
                              wallets
                                  .where((w) => w.wallet.id == _walletId)
                                  .firstOrNull
                                  ?.wallet
                                  .name ??
                              'Saku';
                          await showIncomePercentageAllocationSheet(
                            context,
                            walletId: _walletId!,
                            walletName: walletName,
                            incomeAmount: _parsedAmount,
                            pockets: walletPockets,
                            incomeTitle: _itemCtrl.text.trim(),
                          );
                        },
                        icon: const Icon(Icons.pie_chart_rounded, size: 18),
                        label: const Text(
                          'Bagi Pemasukan Ini per Persentase (%)',
                        ),
                      ),
                    ],
                  ],
                ] else ...[
                  Text('Dari Dompet', style: tt.labelMedium),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final wb in wallets)
                        ChoiceChip(
                          avatar: CategoryIconBadge(
                            iconKey: wb.wallet.icon,
                            colorValue: wb.wallet.color,
                            size: 24,
                            iconSize: 13,
                          ),
                          label: Text(wb.wallet.name),
                          selected: _walletId == wb.wallet.id,
                          onSelected: (_) {
                            AppHaptics.selection(haptics);
                            setState(() => _walletId = wb.wallet.id);
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text('Ke Dompet', style: tt.labelMedium),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final wb in wallets)
                        ChoiceChip(
                          avatar: CategoryIconBadge(
                            iconKey: wb.wallet.icon,
                            colorValue: wb.wallet.color,
                            size: 24,
                            iconSize: 13,
                          ),
                          label: Text(wb.wallet.name),
                          selected: _toWalletId == wb.wallet.id,
                          onSelected: (_) {
                            AppHaptics.selection(haptics);
                            setState(() => _toWalletId = wb.wallet.id);
                          },
                        ),
                    ],
                  ),
                  if (_toWalletId != _walletId) ...[
                    const SizedBox(height: 14),
                    TextField(
                      controller: _feeCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [ThousandsSeparatorInputFormatter()],
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Biaya admin transfer (opsional)',
                        prefixText: 'Rp ',
                        hintText: '2.500',
                      ),
                    ),
                    if ((AmountParser.parse(_feeCtrl.text) ?? 0) > 0 &&
                        walletPockets.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Potong biaya admin dari Pos Budget (opsional)',
                        style: tt.labelSmall,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          ChoiceChip(
                            label: const Text('Saldo Bebas Global'),
                            selected: _pocketId == null,
                            onSelected: (_) => setState(() => _pocketId = null),
                          ),
                          for (final p in walletPockets)
                            ChoiceChip(
                              label: Text(p.pocket.name),
                              selected: _pocketId == p.pocket.id,
                              onSelected: (_) =>
                                  setState(() => _pocketId = p.pocket.id),
                            ),
                        ],
                      ),
                    ],
                  ],
                ],
                const SizedBox(height: 20),

                // 6. Tanggal
                Text('Tanggal', style: tt.labelMedium),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Hari ini'),
                      selected: selectedKey == todayKey,
                      onSelected: (_) {
                        AppHaptics.selection(haptics);
                        setState(() => _occurredAt = DateTime.now());
                      },
                    ),
                    ChoiceChip(
                      label: const Text('Kemarin'),
                      selected: selectedKey == yesterdayKey,
                      onSelected: (_) {
                        AppHaptics.selection(haptics);
                        final y = DateTime.now().subtract(
                          const Duration(days: 1),
                        );
                        setState(() => _occurredAt = y);
                      },
                    ),
                    ActionChip(
                      avatar: const Icon(
                        Icons.calendar_today_rounded,
                        size: 16,
                      ),
                      label: Text(
                        selectedKey != todayKey && selectedKey != yesterdayKey
                            ? AppDateUtils.formatShortDate(_occurredAt)
                            : 'Pilih tanggal',
                      ),
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _occurredAt,
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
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
                  ],
                ),
                const SizedBox(height: 16),

                // 7. Lampiran Foto Struk / Bukti & Catatan
                AttachmentPickerCard(
                  attachmentPath: _attachmentPath,
                  caption: _itemCtrl.text.trim().isNotEmpty
                      ? _itemCtrl.text.trim()
                      : (_merchantCtrl.text.trim().isNotEmpty
                            ? _merchantCtrl.text.trim()
                            : 'Bukti Transaksi'),
                  onChanged: (newPath) {
                    setState(() {
                      _attachmentPath = newPath;
                      _attachmentCleared = newPath == null;
                    });
                  },
                ),
                const SizedBox(height: 12),
                if (!_showNoteField)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setState(() {
                        _showNoteField = true;
                      }),
                      icon: const Icon(Icons.notes_rounded, size: 18),
                      label: const Text('Tambah catatan'),
                    ),
                  )
                else
                  TextField(
                    controller: _noteCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Catatan (opsional)',
                      hintText: 'Tambahkan keterangan singkat',
                    ),
                  ),
              ],
            ),
          ),

          // 8. Sticky Save Button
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
                  style: FilledButton.styleFrom(
                    backgroundColor: accentColor,
                    foregroundColor: onActionButton,
                  ),
                  onPressed: _saving ? null : () => _save(wallets),
                  icon: const Icon(Icons.check_rounded, size: 20),
                  label: Text(
                    isEdit
                        ? 'Simpan Perubahan'
                        : 'Simpan • ${CurrencyFormatter.format(_parsedAmount)}',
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

class _TypeSegmentedBar extends StatelessWidget {
  const _TypeSegmentedBar({required this.selected, required this.onChanged});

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
      (
        value: 'transfer',
        label: 'Transfer',
        fg: AppColors.transfer(context),
        bg: AppColors.transferContainer(context),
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
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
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

class _SuggestionChip extends StatelessWidget {
  const _SuggestionChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accent(context);
    return Material(
      color: AppColors.surfaceSubtle(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(color: AppColors.border(context)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: accent),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textPrimary(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
