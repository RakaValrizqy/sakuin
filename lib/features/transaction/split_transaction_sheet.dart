import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/utils/amount_parser.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/haptics.dart';
import 'package:sakuin/core/utils/template_adjustment_helper.dart';
import 'package:sakuin/core/utils/thousands_input_formatter.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/features/category/category_providers.dart';
import 'package:sakuin/features/template/template_picker_sheet.dart';
import 'package:sakuin/features/template/template_providers.dart';
import 'package:sakuin/features/transaction/transaction_providers.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

/// Buka sheet Pecah Transaksi dari transaksi yang sudah ada (atau grup pecahan yang sudah ada).
Future<bool?> showSplitExistingTransactionSheet(
  BuildContext context, {
  required TransactionDetail detail,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.92,
      child: SplitTransactionSheet(existingDetail: detail),
    ),
  );
}

/// Buka sheet Pecah Transaksi langsung dari antrean QRIS (sebelum disimpan ke transaksi).
Future<bool?> showSplitNewTransactionSheet(
  BuildContext context, {
  required int totalAmount,
  required int walletId,
  required DateTime occurredAt,
  required String merchantName,
  String? externalRef,
  String type = 'expense',
  TransactionTemplateWithItems? initialTemplate,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.92,
      child: SplitTransactionSheet(
        newTotalAmount: totalAmount,
        newWalletId: walletId,
        newOccurredAt: occurredAt,
        newMerchantName: merchantName,
        newExternalRef: externalRef,
        newType: type,
        initialTemplate: initialTemplate,
      ),
    ),
  );
}

class _SplitRowData {
  _SplitRowData({
    String name = '',
    int quantity = 1,
    String unitPriceText = '',
    String amountText = '',
    this.categoryId,
    this.pocketId,
    String note = '',
  }) : quantity = quantity < 1 ? 1 : quantity,
       nameCtrl = TextEditingController(text: name),
       unitPriceCtrl = TextEditingController(text: unitPriceText),
       amountCtrl = TextEditingController(text: amountText),
       noteCtrl = TextEditingController(text: note),
       nameFocus = FocusNode();

  final TextEditingController nameCtrl;
  final TextEditingController unitPriceCtrl;
  final TextEditingController amountCtrl;
  final TextEditingController noteCtrl;
  final FocusNode nameFocus;
  int quantity;
  int? categoryId;
  int? pocketId;

  int get parsedAmount => AmountParser.parse(amountCtrl.text) ?? 0;
  int? get parsedUnitPrice {
    final u = AmountParser.parse(unitPriceCtrl.text);
    if (u != null && u > 0) return u;
    final total = parsedAmount;
    return quantity > 1 && total > 0 ? (total ~/ quantity) : null;
  }

  void setQuantity(int nextQty) {
    final safe = nextQty.clamp(1, 999);
    final unit =
        AmountParser.parse(unitPriceCtrl.text) ??
        (parsedAmount > 0 ? (parsedAmount ~/ quantity) : 0);
    quantity = safe;
    if (unit > 0) {
      unitPriceCtrl.text = CurrencyFormatter.format(unit, withSymbol: false);
      amountCtrl.text = CurrencyFormatter.format(
        unit * quantity,
        withSymbol: false,
      );
    }
  }

  void syncFromUnitPrice() {
    final unit = AmountParser.parse(unitPriceCtrl.text) ?? 0;
    if (unit > 0) {
      amountCtrl.text = CurrencyFormatter.format(
        unit * quantity,
        withSymbol: false,
      );
    }
  }

  void syncFromTotal() {
    final total = parsedAmount;
    if (quantity > 1 && total > 0) {
      unitPriceCtrl.text = CurrencyFormatter.format(
        total ~/ quantity,
        withSymbol: false,
      );
    }
  }

  void dispose() {
    nameCtrl.dispose();
    unitPriceCtrl.dispose();
    amountCtrl.dispose();
    noteCtrl.dispose();
    nameFocus.dispose();
  }
}

class SplitTransactionSheet extends ConsumerStatefulWidget {
  const SplitTransactionSheet({
    super.key,
    this.existingDetail,
    this.newTotalAmount,
    this.newWalletId,
    this.newOccurredAt,
    this.newMerchantName,
    this.newExternalRef,
    this.newType = 'expense',
    this.initialTemplate,
  });

  final TransactionDetail? existingDetail;
  final int? newTotalAmount;
  final int? newWalletId;
  final DateTime? newOccurredAt;
  final String? newMerchantName;
  final String? newExternalRef;
  final String newType;
  final TransactionTemplateWithItems? initialTemplate;

  @override
  ConsumerState<SplitTransactionSheet> createState() =>
      _SplitTransactionSheetState();
}

class _SplitTransactionSheetState extends ConsumerState<SplitTransactionSheet> {
  final List<_SplitRowData> _rows = [];
  final _merchantCtrl = TextEditingController();
  final _merchantFocus = FocusNode();
  late String _type;
  late int _targetTotal;
  int? _walletId;
  late DateTime _occurredAt;
  String? _merchantNote;
  String? _existingSplitGroupId;
  int? _replaceSingleTxId;
  bool _loading = true;
  bool _saving = false;
  List<ItemMemoryData> _allItemHistory = const [];
  List<MerchantMemoryData> _allMerchantHistory = const [];
  int? _focusedRowIndex;
  bool _merchantFocused = false;

  @override
  void initState() {
    super.initState();
    _merchantFocus.addListener(() {
      if (mounted) setState(() => _merchantFocused = _merchantFocus.hasFocus);
    });
    _initData();
  }

  static bool _isGenericMerchant(String? raw) {
    final lower = (raw ?? '').trim().toLowerCase();
    return lower.isEmpty ||
        lower == 'pembayaran qris' ||
        lower.startsWith('transaksi ') ||
        lower.startsWith('dana masuk ');
  }

  Future<void> _initData() async {
    final detail = widget.existingDetail;
    if (detail != null) {
      final tx = detail.transaction;
      _type = tx.type == 'income' ? 'income' : 'expense';
      _walletId = tx.walletId;
      _occurredAt = DateTime.fromMillisecondsSinceEpoch(tx.occurredAt)
          .toLocal();
      _merchantNote = tx.note.isNotEmpty
          ? tx.note
          : (tx.itemName ?? detail.category?.name ?? '');
      if (!_isGenericMerchant(tx.merchantName)) {
        _merchantCtrl.text = tx.merchantName!.trim();
      }

      if (tx.splitGroupId != null) {
        _existingSplitGroupId = tx.splitGroupId;
        final siblings = await ref
            .read(appDatabaseProvider)
            .getTransactionsBySplitGroup(tx.splitGroupId!);
        var sum = 0;
        for (final s in siblings) {
          sum += s.amount;
          if (_merchantCtrl.text.isEmpty &&
              !_isGenericMerchant(s.merchantName)) {
            _merchantCtrl.text = s.merchantName!.trim();
          }
          final sQty = s.quantity < 1 ? 1 : s.quantity;
          final sUnit =
              s.unitPrice ?? (sQty > 1 ? (s.amount ~/ sQty) : s.amount);
          _rows.add(
            _SplitRowData(
              name: s.itemName ?? '',
              quantity: sQty,
              unitPriceText: sUnit > 0
                  ? CurrencyFormatter.format(sUnit, withSymbol: false)
                  : '',
              amountText: CurrencyFormatter.format(s.amount, withSymbol: false),
              categoryId: s.categoryId,
              pocketId: s.pocketId,
              note: s.note,
            ),
          );
        }
        _targetTotal = sum;
      } else {
        _replaceSingleTxId = tx.id;
        _targetTotal = tx.amount;
        _rows.add(
          _SplitRowData(
            name: '',
            amountText: '',
            categoryId: tx.categoryId,
            pocketId: tx.pocketId,
            note: tx.note.isNotEmpty
                ? tx.note
                : (tx.itemName != null ? 'Dari: ${tx.itemName}' : ''),
          ),
        );
        _rows.add(
          _SplitRowData(
            name: '',
            amountText: '',
            categoryId: tx.categoryId,
            pocketId: tx.pocketId,
            note: tx.note.isNotEmpty
                ? tx.note
                : (tx.itemName != null ? 'Dari: ${tx.itemName}' : ''),
          ),
        );
      }
    } else {
      _type = widget.newType;
      _targetTotal = widget.newTotalAmount ?? 0;
      _walletId = widget.newWalletId;
      _occurredAt = widget.newOccurredAt ?? DateTime.now();
      _merchantNote = widget.newMerchantName;
      if (!_isGenericMerchant(widget.newMerchantName)) {
        _merchantCtrl.text = widget.newMerchantName!.trim();
      }
      final defaultCatId = await ref
          .read(appDatabaseProvider)
          .findCategoryIdByName('Makanan & Minuman', _type);
      final noteStr = (widget.newMerchantName ?? '').isNotEmpty
          ? 'QRIS • ${widget.newMerchantName}'
          : '';
      if (widget.initialTemplate != null &&
          widget.initialTemplate!.items.isNotEmpty) {
        final tpl = widget.initialTemplate!;
        if (_merchantCtrl.text.trim().isEmpty &&
            tpl.template.merchantName != null &&
            tpl.template.merchantName!.trim().isNotEmpty) {
          _merchantCtrl.text = tpl.template.merchantName!.trim();
        }
        final mode = TemplateAdjustmentHelper.defaultModeFor(
          templateTotal: tpl.totalAmount,
          actualTotal: _targetTotal,
        );
        final preparedItems = TemplateAdjustmentHelper.adjustTemplateItems(
          tpl.items,
          actualTotal: _targetTotal,
          mode: mode,
        );
        for (final it in preparedItems) {
          _rows.add(
            _SplitRowData(
              name: it.itemName,
              quantity: it.quantity,
              unitPriceText: it.unitPrice > 0
                  ? CurrencyFormatter.format(it.unitPrice, withSymbol: false)
                  : '',
              amountText: CurrencyFormatter.format(
                it.amount,
                withSymbol: false,
              ),
              categoryId: it.categoryId ?? defaultCatId,
              pocketId: it.pocketId,
              note: it.note.isNotEmpty ? it.note : noteStr,
            ),
          );
        }
      } else {
        _rows.add(_SplitRowData(categoryId: defaultCatId, note: noteStr));
        _rows.add(_SplitRowData(categoryId: defaultCatId, note: noteStr));
      }
    }

    final db = ref.read(appDatabaseProvider);
    _allItemHistory = await db.searchItemMemory('', type: _type, limit: 40);
    _allMerchantHistory = await db.searchMerchantMemory(
      '',
      type: _type,
      limit: 30,
    );

    for (var i = 0; i < _rows.length; i++) {
      _attachFocusListener(_rows[i]);
    }

    if (mounted) setState(() => _loading = false);
  }

  void _attachFocusListener(_SplitRowData row) {
    row.nameFocus.addListener(() {
      if (!mounted) return;
      final idx = _rows.indexOf(row);
      if (row.nameFocus.hasFocus && idx >= 0) {
        setState(() => _focusedRowIndex = idx);
      } else if (!row.nameFocus.hasFocus && _focusedRowIndex == idx) {
        setState(() => _focusedRowIndex = null);
      }
    });
  }

  List<ItemMemoryData> _suggestionsForRow(_SplitRowData row) {
    if (_allItemHistory.isEmpty) return const [];
    final q = row.nameCtrl.text.trim().toLowerCase();
    if (q.isEmpty) {
      return _allItemHistory.take(6).toList();
    }
    return _allItemHistory
        .where(
          (m) =>
              m.displayName.toLowerCase().contains(q) &&
              m.displayName.toLowerCase() != q,
        )
        .take(6)
        .toList();
  }

  List<MerchantMemoryData> _merchantSuggestions() {
    if (_allMerchantHistory.isEmpty) return const [];
    final q = _merchantCtrl.text.trim().toLowerCase();
    if (q.isEmpty) {
      return _allMerchantHistory.take(6).toList();
    }
    return _allMerchantHistory
        .where(
          (m) =>
              m.displayMerchant.toLowerCase().contains(q) &&
              m.displayMerchant.toLowerCase() != q,
        )
        .take(6)
        .toList();
  }

  void _applySuggestion(
    _SplitRowData row,
    ItemMemoryData suggestion,
    List<PocketWithBalance> walletPockets,
  ) {
    AppHaptics.selection(ref.read(settingsProvider).hapticsEnabled);
    setState(() {
      row.nameCtrl.text = suggestion.displayName;
      row.nameCtrl.selection = TextSelection.collapsed(
        offset: suggestion.displayName.length,
      );
      if (_merchantCtrl.text.trim().isEmpty &&
          suggestion.lastMerchantName != null &&
          suggestion.lastMerchantName!.trim().isNotEmpty) {
        _merchantCtrl.text = suggestion.lastMerchantName!.trim();
      }
      if (row.amountCtrl.text.trim().isEmpty && suggestion.lastAmount > 0) {
        row.amountCtrl.text = CurrencyFormatter.format(
          suggestion.lastAmount,
          withSymbol: false,
        );
      }
      if (suggestion.lastCategoryId != null) {
        row.categoryId = suggestion.lastCategoryId;
      }
      if (suggestion.lastPocketId != null &&
          walletPockets.any((p) => p.pocket.id == suggestion.lastPocketId)) {
        row.pocketId = suggestion.lastPocketId;
      }
    });
  }

  @override
  void dispose() {
    _merchantCtrl.dispose();
    _merchantFocus.dispose();
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  int get _allocatedSum {
    var s = 0;
    for (final r in _rows) {
      s += r.parsedAmount;
    }
    return s;
  }

  int get _remaining => _targetTotal - _allocatedSum;

  void _addRow() {
    final last = _rows.isNotEmpty ? _rows.last : null;
    final row = _SplitRowData(
      categoryId: last?.categoryId,
      pocketId: last?.pocketId,
      note: last?.noteCtrl.text ?? '',
    );
    _attachFocusListener(row);
    setState(() {
      _rows.add(row);
    });
  }

  void _fillRemaining(_SplitRowData row) {
    final othersSum = _allocatedSum - row.parsedAmount;
    final rem = _targetTotal - othersSum;
    if (rem <= 0) return;
    AppHaptics.selection(ref.read(settingsProvider).hapticsEnabled);
    setState(() {
      row.amountCtrl.text = CurrencyFormatter.format(rem, withSymbol: false);
    });
  }

  void _splitEqually() {
    if (_rows.isEmpty || _targetTotal <= 0) return;
    AppHaptics.selection(ref.read(settingsProvider).hapticsEnabled);
    final base = _targetTotal ~/ _rows.length;
    final remainder = _targetTotal - (base * _rows.length);
    setState(() {
      for (var i = 0; i < _rows.length; i++) {
        final val = base + (i == 0 ? remainder : 0);
        _rows[i].amountCtrl.text = CurrencyFormatter.format(
          val,
          withSymbol: false,
        );
      }
    });
  }

  Future<void> _loadFromTemplate() async {
    final picked = await showTemplatePickerSheet(
      context,
      filterType: _type,
      targetAmount: _targetTotal,
      merchantHint: _merchantCtrl.text.trim().isNotEmpty
          ? _merchantCtrl.text.trim()
          : _merchantNote,
      title: 'Isi Item dari Paket',
      subtitle: 'Semua item, qty, kategori, & pos dari paket akan mengisi daftar di bawah.',
    );
    if (picked == null || !mounted) return;
    AppHaptics.selection(ref.read(settingsProvider).hapticsEnabled);
    await ref
        .read(templateActionsProvider)
        .markTemplateUsed(picked.template.id);
    if (!mounted) return;

    final oldRows = List<_SplitRowData>.from(_rows);
    final mode = TemplateAdjustmentHelper.defaultModeFor(
      templateTotal: picked.totalAmount,
      actualTotal: _targetTotal,
    );
    final preparedItems = TemplateAdjustmentHelper.adjustTemplateItems(
      picked.items,
      actualTotal: _targetTotal,
      mode: mode,
    );
    final nextRows = <_SplitRowData>[];
    for (final it in preparedItems) {
      final row = _SplitRowData(
        name: it.itemName,
        quantity: it.quantity,
        unitPriceText: it.unitPrice > 0
            ? CurrencyFormatter.format(it.unitPrice, withSymbol: false)
            : '',
        amountText: CurrencyFormatter.format(it.amount, withSymbol: false),
        categoryId: it.categoryId,
        pocketId: it.pocketId,
        note: it.note.isNotEmpty ? it.note : picked.template.note,
      );
      _attachFocusListener(row);
      nextRows.add(row);
    }

    setState(() {
      _rows
        ..clear()
        ..addAll(nextRows);
      _focusedRowIndex = null;
      if (_merchantCtrl.text.trim().isEmpty &&
          picked.template.merchantName != null &&
          picked.template.merchantName!.trim().isNotEmpty) {
        _merchantCtrl.text = picked.template.merchantName!.trim();
      }
    });
    for (final r in oldRows) {
      r.dispose();
    }
  }

  void _autoAdjustRowsToTarget({
    required bool addExtraFeeLine,
    required bool proportional,
  }) {
    final rem = _remaining;
    if (rem == 0 || _targetTotal <= 0) return;

    if (addExtraFeeLine && rem > 0) {
      final first = _rows.isNotEmpty ? _rows.first : null;
      final row = _SplitRowData(
        name: TemplateAdjustmentHelper.defaultExtraFeeLabel,
        quantity: 1,
        unitPriceText: CurrencyFormatter.format(rem, withSymbol: false),
        amountText: CurrencyFormatter.format(rem, withSymbol: false),
        categoryId: first?.categoryId,
        pocketId: first?.pocketId,
        note: 'Penyesuaian selisih',
      );
      _attachFocusListener(row);
      setState(() => _rows.add(row));
      AppHaptics.selection(ref.read(settingsProvider).hapticsEnabled);
      return;
    }

    final activeIdx = <int>[];
    final amounts = <int>[];
    for (var i = 0; i < _rows.length; i++) {
      final a = _rows[i].parsedAmount;
      if (a > 0) {
        activeIdx.add(i);
        amounts.add(a);
      }
    }
    if (amounts.isEmpty) return;

    final adjusted = TemplateAdjustmentHelper.adjustAmounts(
      amounts,
      actualTotal: _targetTotal,
      proportional: proportional,
    );
    setState(() {
      for (var k = 0; k < activeIdx.length; k++) {
        final r = _rows[activeIdx[k]];
        final nextAmt = adjusted[k];
        r.amountCtrl.text = CurrencyFormatter.format(
          nextAmt,
          withSymbol: false,
        );
        if (r.quantity > 1) {
          r.unitPriceCtrl.text = CurrencyFormatter.format(
            (nextAmt ~/ r.quantity).clamp(1, nextAmt),
            withSymbol: false,
          );
        } else {
          r.unitPriceCtrl.text = CurrencyFormatter.format(
            nextAmt,
            withSymbol: false,
          );
        }
      }
    });
    AppHaptics.selection(ref.read(settingsProvider).hapticsEnabled);
  }

  Future<void> _saveCurrentAsTemplate() async {
    final validItems = <TemplateItemInput>[];
    for (var i = 0; i < _rows.length; i++) {
      final r = _rows[i];
      final amt = r.parsedAmount;
      if (amt <= 0) continue;
      final qty = r.quantity < 1 ? 1 : r.quantity;
      final unit = r.parsedUnitPrice ?? (amt ~/ qty);
      validItems.add(
        TemplateItemInput(
          itemName: r.nameCtrl.text.trim().isEmpty
              ? 'Item ${i + 1}'
              : r.nameCtrl.text.trim(),
          quantity: qty,
          unitPrice: unit > 0 ? unit : amt,
          amount: amt,
          categoryId: r.categoryId,
          pocketId: r.pocketId,
          note: r.noteCtrl.text.trim(),
        ),
      );
    }
    if (validItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Isi minimal 1 item dulu untuk dijadikan paket'),
        ),
      );
      return;
    }

    final nameCtrl = TextEditingController(
      text: _merchantCtrl.text.trim().isNotEmpty
          ? 'Paket ${_merchantCtrl.text.trim()}'
          : 'Paket ${validItems.first.itemName}',
    );
    final tplName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Simpan Sebagai Paket'),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Nama Paket Transaksi',
            hintText: 'Contoh: Sarapan Rutin, Belanja Indomaret',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () {
              final v = nameCtrl.text.trim();
              if (v.isNotEmpty) Navigator.pop(ctx, v);
            },
            child: const Text('Simpan Paket'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    if (tplName == null || !mounted) return;

    await ref
        .read(templateActionsProvider)
        .saveTemplate(
          name: tplName,
          type: _type,
          merchantName: _merchantCtrl.text.trim().isEmpty
              ? null
              : _merchantCtrl.text.trim(),
          defaultWalletId: _walletId,
          items: validItems,
        );
    AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Paket "$tplName" (${validItems.length} item) tersimpan',
          ),
        ),
      );
    }
  }

  Future<void> _save() async {
    if (_saving || _walletId == null) return;
    final validComponents = <SplitComponentInput>[];
    for (var i = 0; i < _rows.length; i++) {
      final r = _rows[i];
      final amt = r.parsedAmount;
      if (amt <= 0) continue;
      final name = r.nameCtrl.text.trim().isEmpty
          ? 'Item ${i + 1}'
          : r.nameCtrl.text.trim();
      validComponents.add(
        SplitComponentInput(
          itemName: name,
          quantity: r.quantity,
          unitPrice: r.parsedUnitPrice,
          amount: amt,
          categoryId: r.categoryId,
          pocketId: r.pocketId,
          note: r.noteCtrl.text.trim(),
        ),
      );
    }

    if (validComponents.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Isi minimal 2 item dengan nominal lebih dari 0'),
        ),
      );
      return;
    }

    if (_remaining != 0) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Total Pecahan Berbeda'),
          content: Text(
            'Total item (${CurrencyFormatter.format(_allocatedSum)}) berbeda dengan nominal awal (${CurrencyFormatter.format(_targetTotal)}). Tetap simpan dengan total baru?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Perbaiki'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Tetap Simpan'),
            ),
          ],
        ),
      );
      if (proceed != true) return;
    }

    setState(() => _saving = true);
    final cleanMerchant = _merchantCtrl.text.trim();
    await ref
        .read(transactionActionsProvider)
        .saveSplitTransactions(
          type: _type,
          walletId: _walletId!,
          occurredAt: _occurredAt,
          components: validComponents,
          merchantName: cleanMerchant.isEmpty ? null : cleanMerchant,
          replaceSingleTransactionId: _replaceSingleTxId,
          existingSplitGroupId: _existingSplitGroupId,
          externalRef: widget.newExternalRef,
        );
    AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final wallets =
        ref.watch(walletsWithBalancesProvider).valueOrNull ?? const [];
    final allPockets =
        ref.watch(allActivePocketsProvider).valueOrNull ?? const [];
    final categories =
        (_type == 'income'
            ? ref.watch(incomeCategoriesProvider).valueOrNull
            : ref.watch(expenseCategoriesProvider).valueOrNull) ??
        const [];

    if (_walletId == null && wallets.isNotEmpty) {
      _walletId = wallets.first.wallet.id;
    }
    final walletPockets = allPockets;

    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);
    final accent = AppColors.accent(context);
    final rem = _remaining;
    final statusColor = rem == 0
        ? AppColors.income(context)
        : (rem > 0 ? AppColors.warning(context) : AppColors.expense(context));
    final statusBg = rem == 0
        ? AppColors.incomeContainer(context)
        : (rem > 0
              ? AppColors.warningContainer(context)
              : AppColors.expenseContainer(context));
    final progress = _targetTotal > 0 ? (_allocatedSum / _targetTotal) : 0.0;

    return Scaffold(
      backgroundColor: AppColors.surface(context),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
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
                  title: _existingSplitGroupId != null
                      ? 'Edit Pecahan Transaksi'
                      : 'Pecah Transaksi',
                  subtitle: _merchantNote != null && _merchantNote!.isNotEmpty
                      ? '$_merchantNote • ${AppDateUtils.formatShortDate(_occurredAt)}'
                      : AppDateUtils.formatShortDate(_occurredAt),
                  padding: const EdgeInsets.fromLTRB(20, 12, 14, 12),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        onPressed: _splitEqually,
                        child: const Text('Bagi rata'),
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
                            child: Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: muted,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Aksi cepat Paket Transaksi
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _loadFromTemplate,
                          icon: const Icon(Icons.layers_outlined, size: 17),
                          label: const Text('Isi dari Paket'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 40),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _saveCurrentAsTemplate,
                          icon: const Icon(
                            Icons.bookmark_add_outlined,
                            size: 17,
                          ),
                          label: const Text('Simpan Paket'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 40),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Ringkasan Total vs Sisa
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: NeobankCard(
                    color: statusBg,
                    borderColor: statusColor.withValues(alpha: 0.28),
                    padding: const EdgeInsets.all(14),
                    radius: 16,
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Total Target',
                                  style: tt.labelSmall?.copyWith(color: muted),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  CurrencyFormatter.format(_targetTotal),
                                  style: tt.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  rem == 0
                                      ? 'Status'
                                      : (rem > 0
                                            ? 'Sisa belum dibagi'
                                            : 'Melebihi target'),
                                  style: tt.labelSmall?.copyWith(
                                    color: statusColor,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                if (rem == 0)
                                  NeobankStatusPill(
                                    label: 'Pas 100%',
                                    color: statusColor,
                                    icon: Icons.check_circle_outline_rounded,
                                  )
                                else
                                  Text(
                                    CurrencyFormatter.format(rem.abs()),
                                    style: tt.titleMedium?.copyWith(
                                      color: statusColor,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                        if (rem != 0 && _allocatedSum > 0) ...[
                          const SizedBox(height: 10),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                if (rem > 0)
                                  ActionChip(
                                    visualDensity: VisualDensity.compact,
                                    avatar: const Icon(
                                      Icons.add_rounded,
                                      size: 16,
                                    ),
                                    label: Text(
                                      'Ongkir / Biaya (+${CurrencyFormatter.formatCompact(rem)})',
                                    ),
                                    onPressed: () => _autoAdjustRowsToTarget(
                                      addExtraFeeLine: true,
                                      proportional: false,
                                    ),
                                  ),
                                ActionChip(
                                  visualDensity: VisualDensity.compact,
                                  avatar: const Icon(
                                    Icons.auto_fix_high_rounded,
                                    size: 15,
                                  ),
                                  label: const Text('Sesuaikan proporsional'),
                                  onPressed: () => _autoAdjustRowsToTarget(
                                    addExtraFeeLine: false,
                                    proportional: true,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        NeobankProgressBar(
                          value: progress,
                          color: statusColor,
                          trackColor: AppColors.surface(context)
                              .withValues(alpha: 0.45),
                          height: 6,
                        ),
                      ],
                    ),
                  ),
                ),

                // Daftar scroll: Dompet, Merchant, Item Pecahan
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                    itemCount: _rows.length + 2,
                    itemBuilder: (ctx, idx) {
                      if (idx == 0) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (widget.existingDetail == null &&
                                wallets.isNotEmpty) ...[
                              DropdownButtonFormField<int>(
                                initialValue: _walletId,
                                decoration: const InputDecoration(
                                  labelText: 'Dompet / Saku',
                                  isDense: true,
                                ),
                                items: [
                                  for (final wb in wallets)
                                    DropdownMenuItem(
                                      value: wb.wallet.id,
                                      child: Text(wb.wallet.name),
                                    ),
                                ],
                                onChanged: (v) => setState(() {
                                  _walletId = v;
                                  for (final r in _rows) {
                                    r.pocketId = null;
                                  }
                                }),
                              ),
                              const SizedBox(height: 12),
                            ],
                            TextField(
                              controller: _merchantCtrl,
                              focusNode: _merchantFocus,
                              textCapitalization: TextCapitalization.words,
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(
                                labelText: 'Merchant / toko (opsional)',
                                hintText:
                                    'Contoh: Indomaret, Warteg Bahari, Gojek',
                                prefixIcon: const Icon(
                                  Icons.storefront_outlined,
                                  size: 20,
                                ),
                                isDense: true,
                                suffixIcon: _merchantCtrl.text.isNotEmpty
                                    ? IconButton(
                                        icon: const Icon(
                                          Icons.close_rounded,
                                          size: 18,
                                        ),
                                        onPressed: () {
                                          _merchantCtrl.clear();
                                          setState(() {});
                                        },
                                      )
                                    : null,
                              ),
                            ),
                            if (_merchantSuggestions().isNotEmpty &&
                                (_merchantFocused ||
                                    _merchantCtrl.text.trim().isEmpty)) ...[
                              const SizedBox(height: 8),
                              SizedBox(
                                height: 34,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: _merchantSuggestions().length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(width: 6),
                                  itemBuilder: (_, mIdx) {
                                    final m = _merchantSuggestions()[mIdx];
                                    return ActionChip(
                                      visualDensity: VisualDensity.compact,
                                      avatar: Icon(
                                        Icons.storefront_outlined,
                                        size: 14,
                                        color: accent,
                                      ),
                                      label: Text(
                                        m.displayMerchant,
                                        style: tt.labelSmall,
                                      ),
                                      onPressed: () {
                                        AppHaptics.selection(
                                          ref
                                              .read(settingsProvider)
                                              .hapticsEnabled,
                                        );
                                        setState(() {
                                          _merchantCtrl.text =
                                              m.displayMerchant;
                                          _merchantCtrl.selection =
                                              TextSelection.collapsed(
                                                offset:
                                                    m.displayMerchant.length,
                                              );
                                        });
                                      },
                                    );
                                  },
                                ),
                              ),
                            ],
                            const SizedBox(height: 14),
                          ],
                        );
                      }

                      if (idx == _rows.length + 1) {
                        return Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: OutlinedButton.icon(
                            onPressed: _addRow,
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('Tambah Item'),
                          ),
                        );
                      }

                      final rowIdx = idx - 1;
                      final row = _rows[rowIdx];
                      final suggestions = _suggestionsForRow(row);
                      final showSuggestions =
                          suggestions.isNotEmpty &&
                          (_focusedRowIndex == rowIdx ||
                              row.nameCtrl.text.trim().isEmpty);

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: NeobankCard(
                          padding: const EdgeInsets.all(14),
                          radius: 18,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  NeobankStatusPill(
                                    label: 'Item #${rowIdx + 1}',
                                  ),
                                  if (_rows.length > 2)
                                    IconButton(
                                      tooltip: 'Hapus item',
                                      visualDensity: VisualDensity.compact,
                                      icon: Icon(
                                        Icons.close_rounded,
                                        size: 18,
                                        color: muted,
                                      ),
                                      onPressed: () {
                                        setState(() {
                                          final removed = _rows.removeAt(
                                            rowIdx,
                                          );
                                          removed.dispose();
                                          if (_focusedRowIndex == rowIdx) {
                                            _focusedRowIndex = null;
                                          }
                                        });
                                      },
                                    ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              TextField(
                                controller: row.nameCtrl,
                                focusNode: row.nameFocus,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                onChanged: (_) => setState(() {}),
                                decoration: InputDecoration(
                                  labelText: 'Nama item / produk',
                                  hintText: rowIdx == 0
                                      ? 'Contoh: Es Teh'
                                      : 'Contoh: Nasi Ayam Geprek',
                                  isDense: true,
                                ),
                              ),
                              if (showSuggestions) ...[
                                const SizedBox(height: 8),
                                SizedBox(
                                  height: 34,
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    itemCount: suggestions.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(width: 6),
                                    itemBuilder: (_, sIdx) {
                                      final item = suggestions[sIdx];
                                      return ActionChip(
                                        visualDensity: VisualDensity.compact,
                                        label: Text(
                                          item.lastAmount > 0
                                              ? '${item.displayName} • ${CurrencyFormatter.formatCompact(item.lastAmount)}'
                                              : item.displayName,
                                          style: tt.labelSmall,
                                        ),
                                        onPressed: () => _applySuggestion(
                                          row,
                                          item,
                                          walletPockets,
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ],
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
                                          onPressed: row.quantity > 1
                                              ? () => setState(
                                                  () => row.setQuantity(
                                                    row.quantity - 1,
                                                  ),
                                                )
                                              : null,
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                          ),
                                          child: Text(
                                            '${row.quantity}x',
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
                                          tooltip: 'Tambah qty',
                                          visualDensity: VisualDensity.compact,
                                          constraints: const BoxConstraints(
                                            minWidth: 32,
                                            minHeight: 32,
                                          ),
                                          icon: const Icon(
                                            Icons.add_rounded,
                                            size: 16,
                                          ),
                                          onPressed: () => setState(
                                            () => row.setQuantity(
                                              row.quantity + 1,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      controller: row.unitPriceCtrl,
                                      keyboardType: TextInputType.number,
                                      inputFormatters: [
                                        ThousandsSeparatorInputFormatter(),
                                      ],
                                      onChanged: (_) =>
                                          setState(row.syncFromUnitPrice),
                                      decoration: const InputDecoration(
                                        labelText: 'Harga / item',
                                        prefixText: 'Rp ',
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: row.amountCtrl,
                                      keyboardType: TextInputType.number,
                                      inputFormatters: [
                                        ThousandsSeparatorInputFormatter(),
                                      ],
                                      onChanged: (_) =>
                                          setState(row.syncFromTotal),
                                      decoration: const InputDecoration(
                                        labelText: 'Total item',
                                        prefixText: 'Rp ',
                                        hintText: '15.000',
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                  if (rem > 0) ...[
                                    const SizedBox(width: 8),
                                    FilledButton.tonal(
                                      style: FilledButton.styleFrom(
                                        minimumSize: const Size(0, 44),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                        ),
                                      ),
                                      onPressed: () => _fillRemaining(row),
                                      child: const Text('Isi sisa'),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: DropdownButtonFormField<int?>(
                                      initialValue:
                                          categories.any(
                                            (c) => c.id == row.categoryId,
                                          )
                                          ? row.categoryId
                                          : (categories.isNotEmpty
                                                ? categories.first.id
                                                : null),
                                      isExpanded: true,
                                      decoration: const InputDecoration(
                                        labelText: 'Kategori',
                                        isDense: true,
                                      ),
                                      items: [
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
                                          setState(() => row.categoryId = v),
                                    ),
                                  ),
                                  if (walletPockets.isNotEmpty) ...[
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: DropdownButtonFormField<int?>(
                                        initialValue:
                                            walletPockets.any(
                                              (p) =>
                                                  p.pocket.id == row.pocketId,
                                            )
                                            ? row.pocketId
                                            : null,
                                        isExpanded: true,
                                        decoration: const InputDecoration(
                                          labelText: 'Pos Budget',
                                          isDense: true,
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
                                                p.pocket.name,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                        ],
                                        onChanged: (v) =>
                                            setState(() => row.pocketId = v),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),

                // Sticky Simpan Button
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
                        icon: const Icon(Icons.call_split_rounded, size: 19),
                        label: Text(
                          'Simpan Pecahan (${CurrencyFormatter.format(_allocatedSum)})',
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
