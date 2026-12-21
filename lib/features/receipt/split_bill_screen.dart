import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/utils/amount_parser.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/haptics.dart';
import 'package:sakuin/core/utils/receipt_parser.dart';
import 'package:sakuin/core/utils/split_bill_calculator.dart';
import 'package:sakuin/core/utils/thousands_input_formatter.dart';
import 'package:sakuin/core/widgets/amount_text.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/features/category/category_providers.dart';
import 'package:sakuin/features/debt/debt_providers.dart';
import 'package:sakuin/features/template/template_apply_sheet.dart';
import 'package:sakuin/features/template/template_picker_sheet.dart';
import 'package:sakuin/features/template/template_providers.dart';
import 'package:sakuin/features/transaction/transaction_providers.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';
import 'package:share_plus/share_plus.dart';

enum _SplitSaveMode { debtAndTransaction, regularTransaction, checkOnly }

class SplitBillScreen extends ConsumerStatefulWidget {
  const SplitBillScreen({
    super.key,
    required this.merchantName,
    required this.occurredAt,
    required this.initialItems,
    this.tax = 0,
    this.serviceCharge = 0,
    this.discount = 0,
    this.initialWalletId,
    this.expectedTotal,
  });

  final String merchantName;
  final DateTime occurredAt;
  final List<ParsedReceiptItem> initialItems;
  final int tax;
  final int serviceCharge;
  final int discount;
  final int? initialWalletId;

  /// Opsional: total asli transaksi (mis. dari email QRIS) sebagai acuan saat memecah item di Split Bill.
  final int? expectedTotal;

  @override
  ConsumerState<SplitBillScreen> createState() => _SplitBillScreenState();
}

class _SplitBillScreenState extends ConsumerState<SplitBillScreen> {
  static const _selfId = 'self';

  late List<SplitBillParticipant> _participants;
  late List<SplitBillItem> _items;
  String _payerId = _selfId;
  bool _proportionalExtras = true;
  _SplitSaveMode _saveMode = _SplitSaveMode.debtAndTransaction;
  bool _recordSelfExpense = true;
  bool _splitRegularPerItem = false;
  int? _walletId;
  int? _pocketId;
  int? _categoryId;
  bool _saving = false;
  int _nextIdCounter = 1;

  @override
  void initState() {
    super.initState();
    _walletId = widget.initialWalletId;
    _participants = const [
      SplitBillParticipant(id: _selfId, name: 'Saya', isSelf: true),
    ];
    _items = [
      for (var i = 0; i < widget.initialItems.length; i++)
        SplitBillItem(
          id: 'item_$i',
          name: widget.initialItems[i].name,
          amount: widget.initialItems[i].totalPrice,
          assignedPersonIds: const {_selfId},
        ),
    ];
    _nextIdCounter = widget.initialItems.length + 1;
  }

  SplitBillParticipant get _payer => _participants.firstWhere(
    (p) => p.id == _payerId,
    orElse: () => _participants.first,
  );

  SplitBillResult get _result => SplitBillCalculator.calculate(
    participants: _participants,
    items: _items,
    tax: widget.tax,
    serviceCharge: widget.serviceCharge,
    discount: widget.discount,
    proportionalExtras: _proportionalExtras,
  );

  Future<void> _loadItemsFromTemplate() async {
    final picked = await showTemplatePickerSheet(
      context,
      filterType: 'expense',
      targetAmount: widget.expectedTotal,
      merchantHint: widget.merchantName,
      title: 'Muat Item Split Bill dari Paket',
      subtitle: 'Pilih paket untuk mengisi daftar item Split Bill otomatis.',
    );
    if (picked == null || !mounted) return;

    final wallets =
        ref.read(walletsWithBalancesProvider).valueOrNull ?? const [];
    final initialWId =
        widget.initialWalletId ??
        picked.template.defaultWalletId ??
        (wallets.isNotEmpty ? wallets.first.wallet.id : 0);
    final res = await showApplyTemplateSheet(
      context,
      template: picked,
      wallets: wallets,
      initialWalletId: initialWId,
      initialActualAmount:
          (widget.expectedTotal != null && widget.expectedTotal! > 0)
          ? widget.expectedTotal!
          : picked.totalAmount,
      showWalletPicker: false,
      showCustomizeButton: false,
      primaryLabel: 'Muat ke Split Bill',
    );
    if (res == null || !mounted) return;

    AppHaptics.selection(ref.read(settingsProvider).hapticsEnabled);
    await ref
        .read(templateActionsProvider)
        .markTemplateUsed(picked.template.id);
    if (!mounted) return;

    final loaded = <SplitBillItem>[
      for (final it in res.adjustedItems)
        SplitBillItem(
          id: 'item_${_nextIdCounter++}',
          name: it.quantity > 1
              ? '${it.quantity}x ${it.itemName}'
              : it.itemName,
          amount: it.amount,
          assignedPersonIds: const {_selfId},
        ),
    ];
    setState(() {
      _items = loaded;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res.wasAdjusted
              ? '${loaded.length} item disesuaikan & dimuat (${CurrencyFormatter.format(res.actualAmount)})'
              : '${loaded.length} item dimuat dari paket "${picked.template.name}"',
        ),
      ),
    );
  }

  Future<void> _addParticipantDialog(List<Person> existingPeople) async {
    final ctrl = TextEditingController();
    final existingNames = _participants
        .map((p) => p.name.toLowerCase())
        .toSet();
    final suggestions = existingPeople
        .where((p) => !existingNames.contains(p.name.toLowerCase()))
        .toList();

    final addedName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tambah Orang'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nama teman',
                  hintText: 'Contoh: Budi, Ani',
                ),
                onSubmitted: (v) {
                  if (v.trim().isNotEmpty) Navigator.pop(ctx, v.trim());
                },
              ),
              if (suggestions.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'Dari daftar kontak Hutang-Piutang:',
                  style: Theme.of(ctx).textTheme.labelMedium,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final person in suggestions.take(10))
                      ActionChip(
                        label: Text(person.name),
                        onPressed: () => Navigator.pop(ctx, person.name),
                      ),
                  ],
                ),
              ],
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
              final v = ctrl.text.trim();
              if (v.isNotEmpty) Navigator.pop(ctx, v);
            },
            child: const Text('Tambah'),
          ),
        ],
      ),
    );
    ctrl.dispose();

    if (addedName == null || addedName.isEmpty) return;
    if (_participants.any(
      (p) => p.name.toLowerCase() == addedName.toLowerCase(),
    )) {
      return;
    }

    setState(() {
      _participants = [
        ..._participants,
        SplitBillParticipant(id: 'p_${_nextIdCounter++}', name: addedName),
      ];
    });
  }

  void _removeParticipant(SplitBillParticipant person) {
    if (person.isSelf) return;
    setState(() {
      _participants = _participants.where((p) => p.id != person.id).toList();
      if (_payerId == person.id) _payerId = _selfId;
      _items = _items
          .map(
            (item) => item.copyWith(
              assignedPersonIds: item.assignedPersonIds
                  .where((id) => id != person.id)
                  .toSet(),
            ),
          )
          .toList();
    });
  }

  void _toggleAssignment(int itemIndex, String personId) {
    final item = _items[itemIndex];
    final next = Set<String>.from(item.assignedPersonIds);
    if (next.contains(personId)) {
      next.remove(personId);
    } else {
      next.add(personId);
    }
    setState(() {
      _items[itemIndex] = item.copyWith(assignedPersonIds: next);
    });
  }

  void _toggleAssignAll(int itemIndex) {
    final item = _items[itemIndex];
    final allIds = _participants.map((p) => p.id).toSet();
    final isAllSelected = allIds.every(item.assignedPersonIds.contains);
    setState(() {
      _items[itemIndex] = item.copyWith(
        assignedPersonIds: isAllSelected ? const {} : allIds,
      );
    });
  }

  Future<void> _addOrEditItemDialog({int? editIndex}) async {
    final existing = editIndex != null ? _items[editIndex] : null;
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final priceCtrl = TextEditingController(
      text: existing != null
          ? CurrencyFormatter.format(existing.amount, withSymbol: false)
          : '',
    );
    final quickItems = ref.read(quickItemsProvider).valueOrNull ?? const [];
    final othersTotal =
        _items.fold<int>(0, (s, e) => s + e.amount) - (existing?.amount ?? 0);
    final expectedRemaining = widget.expectedTotal != null
        ? (widget.expectedTotal! -
              widget.tax -
              widget.serviceCharge +
              widget.discount -
              othersTotal)
        : 0;

    final result = await showDialog<SplitBillItem>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Tambah Item' : 'Edit Item'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nama item',
                  hintText: 'Contoh: Es Teh, Nasi Goreng',
                ),
              ),
              if (quickItems.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final q in quickItems.take(6))
                      ActionChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          q.lastAmount > 0
                              ? '${q.displayName} • ${CurrencyFormatter.formatCompact(q.lastAmount)}'
                              : q.displayName,
                          style: Theme.of(ctx).textTheme.labelSmall,
                        ),
                        onPressed: () {
                          nameCtrl.text = q.displayName;
                          if (priceCtrl.text.trim().isEmpty &&
                              q.lastAmount > 0) {
                            priceCtrl.text = CurrencyFormatter.format(
                              q.lastAmount,
                              withSymbol: false,
                            );
                          }
                        },
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: priceCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [ThousandsSeparatorInputFormatter()],
                      decoration: const InputDecoration(
                        labelText: 'Harga',
                        prefixText: 'Rp ',
                      ),
                    ),
                  ),
                  if (expectedRemaining > 0) ...[
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () {
                        priceCtrl.text = CurrencyFormatter.format(
                          expectedRemaining,
                          withSymbol: false,
                        );
                      },
                      child: const Text('Isi sisa'),
                    ),
                  ],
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
              final n = nameCtrl.text.trim();
              final a = AmountParser.parse(priceCtrl.text) ?? 0;
              if (n.isEmpty || a <= 0) return;
              Navigator.pop(
                ctx,
                existing != null
                    ? existing.copyWith(name: n, amount: a)
                    : SplitBillItem(
                        id: 'item_${_nextIdCounter++}',
                        name: n,
                        amount: a,
                        assignedPersonIds: const {_selfId},
                      ),
              );
            },
            child: Text(existing == null ? 'Tambah' : 'Simpan'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    priceCtrl.dispose();
    if (result != null) {
      setState(() {
        if (editIndex != null) {
          final updated = List<SplitBillItem>.from(_items);
          updated[editIndex] = result;
          _items = updated;
        } else {
          _items = [..._items, result];
        }
      });
    }
  }

  Future<void> _copySummary() async {
    final text = SplitBillCalculator.formatShareText(
      merchantName: widget.merchantName,
      occurredAt: widget.occurredAt,
      payer: _payer,
      result: _result,
    );
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Rincian Split Bill disalin ke clipboard')),
    );
  }

  Future<void> _shareSummary() async {
    final text = SplitBillCalculator.formatShareText(
      merchantName: widget.merchantName,
      occurredAt: widget.occurredAt,
      payer: _payer,
      result: _result,
    );
    await SharePlus.instance.share(
      ShareParams(text: text, subject: 'Split Bill ${widget.merchantName}'),
    );
  }

  Future<void> _executeAction(
    List<WalletWithBalance> wallets,
    List<Category> categories,
  ) async {
    if (_saveMode == _SplitSaveMode.checkOnly) {
      Navigator.of(context).pop(false);
      return;
    }

    final res = _result;
    if (!res.allItemsAssigned) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Masih ada ${res.unassignedItems.length} item yang belum dipilih pembelinya',
          ),
        ),
      );
      return;
    }
    if (res.grandTotal <= 0) return;

    final effectiveWalletId =
        _walletId ?? (wallets.isNotEmpty ? wallets.first.wallet.id : null);
    final effectiveCategoryId =
        _categoryId ?? (categories.isNotEmpty ? categories.first.id : null);

    setState(() => _saving = true);
    try {
      final txActions = ref.read(transactionActionsProvider);
      final debtActions = ref.read(debtActionsProvider);

      if (_saveMode == _SplitSaveMode.regularTransaction) {
        if (effectiveWalletId == null) {
          throw Exception('Buat minimal 1 dompet terlebih dahulu');
        }
        if (_splitRegularPerItem && _items.length > 1) {
          final extras = widget.tax + widget.serviceCharge - widget.discount;
          final comps = <SplitComponentInput>[];
          for (var i = 0; i < _items.length; i++) {
            final item = _items[i];
            var amt = item.amount;
            if (i == _items.length - 1 && extras != 0 && amt + extras > 0) {
              amt += extras;
            }
            comps.add(
              SplitComponentInput(
                itemName: item.name,
                amount: amt,
                categoryId: effectiveCategoryId,
                pocketId: _pocketId,
                note: 'Split Bill ${widget.merchantName}',
              ),
            );
          }
          await txActions.saveSplitTransactions(
            type: 'expense',
            walletId: effectiveWalletId,
            occurredAt: widget.occurredAt,
            components: comps,
          );
        } else {
          await txActions.saveTransaction(
            type: 'expense',
            amount: res.grandTotal,
            walletId: effectiveWalletId,
            pocketId: _pocketId,
            categoryId: effectiveCategoryId,
            itemName: widget.merchantName,
            note: 'Split Bill (${_items.length} item)',
            occurredAt: widget.occurredAt,
          );
        }

        if (!mounted) return;
        AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Tersimpan sebagai transaksi biasa (${CurrencyFormatter.format(res.grandTotal)})',
            ),
          ),
        );
        Navigator.of(context).pop(true);
        return;
      }

      // Mode: Simpan Transaksi + Piutang / Hutang
      final selfResult = res.personResults.firstWhere(
        (p) => p.participant.isSelf,
      );

      if (_payer.isSelf) {
        if (effectiveWalletId == null) {
          throw Exception('Buat minimal 1 dompet terlebih dahulu');
        }

        // 1. Porsi Saya -> transaksi pengeluaran biasa (opsional, default aktif)
        if (_recordSelfExpense && selfResult.total > 0) {
          final selfItemsDesc = selfResult.itemShares
              .map((s) => s.itemName)
              .take(4)
              .join(', ');
          await txActions.saveTransaction(
            type: 'expense',
            amount: selfResult.total,
            walletId: effectiveWalletId,
            pocketId: _pocketId,
            categoryId: effectiveCategoryId,
            itemName: widget.merchantName,
            note: selfItemsDesc.isNotEmpty
                ? 'Split Bill (porsi saya): $selfItemsDesc'
                : 'Split Bill ${widget.merchantName} (porsi saya)',
            occurredAt: widget.occurredAt,
          );
        }

        // 2. Porsi tiap teman -> otomatis masuk Piutang (they_owe) dgn walletId dompet pembayar
        //    agar saldo dompet berkurang pas sejumlah talangan dan kembali otomatis saat dilunasi!
        var createdDebts = 0;
        for (final pr in res.personResults) {
          if (pr.participant.isSelf || pr.total <= 0) continue;
          final itemsDesc = pr.itemShares
              .map((s) => s.itemName)
              .take(5)
              .join(', ');
          await debtActions.saveDebt(
            personName: pr.participant.name,
            direction: 'they_owe',
            principal: pr.total,
            note: itemsDesc.isNotEmpty
                ? 'Split Bill ${widget.merchantName}: $itemsDesc'
                : 'Split Bill ${widget.merchantName}',
            createdAt: widget.occurredAt,
            walletId: effectiveWalletId,
            pocketId: _pocketId,
          );
          createdDebts++;
        }

        if (!mounted) return;
        AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              createdDebts > 0
                  ? 'Tersimpan! $createdDebts catatan piutang masuk menu Hutang-Piutang'
                  : 'Pengeluaran porsi saya tersimpan',
            ),
          ),
        );
        Navigator.of(context).pop(true);
      } else {
        // Teman yang bayar -> porsi Saya masuk Hutang (i_owe) ke pembayar
        if (selfResult.total <= 0) {
          throw Exception(
            'Porsi Saya Rp 0 — tidak ada hutang yang perlu dicatat',
          );
        }
        final selfItemsDesc = selfResult.itemShares
            .map((s) => s.itemName)
            .take(5)
            .join(', ');
        await debtActions.saveDebt(
          personName: _payer.name,
          direction: 'i_owe',
          principal: selfResult.total,
          note: selfItemsDesc.isNotEmpty
              ? 'Split Bill ${widget.merchantName}: $selfItemsDesc'
              : 'Split Bill ${widget.merchantName}',
          createdAt: widget.occurredAt,
          walletId: null,
        );

        if (!mounted) return;
        AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Hutang ${CurrencyFormatter.format(selfResult.total)} ke ${_payer.name} masuk menu Hutang-Piutang',
            ),
          ),
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final people = ref.watch(peopleProvider).valueOrNull ?? const [];
    final wallets =
        ref.watch(walletsWithBalancesProvider).valueOrNull ?? const [];
    final allPockets =
        ref.watch(allActivePocketsProvider).valueOrNull ?? const [];
    final categories =
        ref.watch(expenseCategoriesProvider).valueOrNull ?? const [];

    _walletId ??= wallets.isNotEmpty ? wallets.first.wallet.id : null;
    if (_categoryId == null && categories.isNotEmpty) {
      final food = categories
          .where((c) => c.name.toLowerCase().contains('makanan'))
          .firstOrNull;
      _categoryId = food?.id ?? categories.first.id;
    }

    final walletPockets = allPockets;
    if (_pocketId != null &&
        !walletPockets.any((p) => p.pocket.id == _pocketId)) {
      _pocketId = null;
    }

    final res = _result;
    final tt = Theme.of(context).textTheme;
    final accent = AppColors.accent(context);
    final muted = AppColors.textMuted(context);
    final errorColor = AppColors.expense(context);
    final hasExtras =
        widget.tax > 0 || widget.serviceCharge > 0 || widget.discount > 0;

    return Scaffold(
      appBar: AppBar(
        title: Text('Split Bill • ${widget.merchantName}'),
        actions: [
          IconButton(
            tooltip: 'Salin rincian',
            icon: const Icon(Icons.copy_rounded),
            onPressed: _copySummary,
          ),
          IconButton(
            tooltip: 'Bagikan rincian',
            icon: const Icon(Icons.share_rounded),
            onPressed: _shareSummary,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 120),
        children: [
          // 1. Daftar Peserta & Pembayar
          NeobankSectionHeader(
            title: 'Peserta (${_participants.length})',
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
            trailing: FilledButton.tonalIcon(
              onPressed: () => _addParticipantDialog(people),
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
              label: const Text('Tambah Orang'),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in _participants)
                InputChip(
                  avatar: Icon(
                    p.isSelf
                        ? Icons.person_rounded
                        : Icons.person_outline_rounded,
                    size: 17,
                  ),
                  label: Text(p.isSelf ? '${p.name} (Kamu)' : p.name),
                  onDeleted: p.isSelf ? null : () => _removeParticipant(p),
                ),
            ],
          ),
          const SizedBox(height: 14),
          NeobankCard(
            padding: const EdgeInsets.all(16),
            child: DropdownButtonFormField<String>(
              initialValue: _payerId,
              decoration: const InputDecoration(
                labelText: 'Siapa yang membayar struk ini?',
                prefixIcon: Icon(Icons.payments_outlined),
              ),
              items: [
                for (final p in _participants)
                  DropdownMenuItem(
                    value: p.id,
                    child: Text(
                      p.isSelf ? 'Saya (masuk Piutang teman)' : p.name,
                    ),
                  ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _payerId = v);
              },
            ),
          ),

          // 2. Pilih Pembeli Tiap Item
          NeobankSectionHeader(
            title: 'Pilih Item Tiap Orang',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton.icon(
                  onPressed: _loadItemsFromTemplate,
                  icon: const Icon(Icons.layers_outlined, size: 17),
                  label: const Text('Paket'),
                ),
                TextButton.icon(
                  onPressed: () => _addOrEditItemDialog(),
                  icon: const Icon(Icons.add_rounded, size: 17),
                  label: const Text('Item'),
                ),
              ],
            ),
          ),
          if (widget.expectedTotal != null) ...[
            Builder(
              builder: (_) {
                final diff = widget.expectedTotal! - res.grandTotal;
                final isMatch = diff == 0;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: NeobankCard(
                    color: isMatch
                        ? AppColors.accentSoft(context)
                        : AppColors.warningContainer(context),
                    borderColor: (isMatch ? accent : AppColors.warning(context))
                        .withValues(alpha: 0.3),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    radius: 14,
                    child: Row(
                      children: [
                        Icon(
                          isMatch
                              ? Icons.check_circle_outline_rounded
                              : Icons.info_outline_rounded,
                          size: 18,
                          color: isMatch ? accent : AppColors.warning(context),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            isMatch
                                ? 'Total item pas dengan QRIS (${CurrencyFormatter.format(widget.expectedTotal!)}). Ketuk item jika ingin dipecah/diedit.'
                                : (diff > 0
                                      ? 'Total QRIS ${CurrencyFormatter.format(widget.expectedTotal!)} • Sisa ${CurrencyFormatter.format(diff)} belum dimasukkan'
                                      : 'Total item melebihi QRIS sebesar ${CurrencyFormatter.format(diff.abs())}'),
                            style: tt.bodySmall?.copyWith(
                              color: AppColors.textPrimary(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
          if (!res.allItemsAssigned)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                '${res.unassignedItems.length} item belum dipilih pembelinya.',
                style: tt.bodySmall?.copyWith(color: errorColor),
              ),
            ),
          for (var i = 0; i < _items.length; i++) ...[
            NeobankCard(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => _addOrEditItemDialog(editIndex: i),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _items[i].name,
                                    style: tt.titleSmall,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  CurrencyFormatter.format(_items[i].amount),
                                  style: tt.titleSmall?.copyWith(
                                    color: accent,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.edit_outlined,
                                  size: 15,
                                  color: muted,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        onPressed: () => _toggleAssignAll(i),
                        child: const Text('Semua'),
                      ),
                      if (_items.length > 1)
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
                              final updated = List<SplitBillItem>.from(_items)
                                ..removeAt(i);
                              _items = updated;
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final p in _participants)
                        FilterChip(
                          label: Text(p.name),
                          selected: _items[i].assignedPersonIds.contains(p.id),
                          onSelected: (_) => _toggleAssignment(i, p.id),
                        ),
                    ],
                  ),
                  if (_items[i].assignedPersonIds.length > 1)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Patungan ${_items[i].assignedPersonIds.length} orang • ~${CurrencyFormatter.format(_items[i].amount ~/ _items[i].assignedPersonIds.length)}/orang',
                        style: tt.bodySmall?.copyWith(
                          color: muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    )
                  else if (_items[i].assignedPersonIds.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Pilih minimal 1 orang untuk item ini',
                        style: tt.bodySmall?.copyWith(color: errorColor),
                      ),
                    ),
                ],
              ),
            ),
          ],

          if (hasExtras) ...[
            const SizedBox(height: 4),
            NeobankCard(
              padding: EdgeInsets.zero,
              child: SwitchListTile(
                title: const Text(
                  'Bagi pajak/service/diskon secara proporsional',
                ),
                subtitle: Text(
                  _proportionalExtras
                      ? 'Sesuai porsi pesanan tiap orang'
                      : 'Dibagi rata ke semua peserta aktif',
                ),
                value: _proportionalExtras,
                onChanged: (v) => setState(() => _proportionalExtras = v),
              ),
            ),
          ],

          // 3. Ringkasan Pembagian Per Orang
          NeobankSectionHeader(
            title: 'Pembagian Per Orang',
            trailing: NeobankStatusPill(
              label: 'Total ${CurrencyFormatter.format(res.grandTotal)}',
            ),
          ),
          for (final pr in res.personResults) ...[
            NeobankCard(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(16),
              borderColor: pr.participant.id == _payer.id
                  ? accent.withValues(
                      alpha: AppColors.isDark(context) ? 0.35 : 0.25,
                    )
                  : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: pr.participant.id == _payer.id
                              ? AppColors.accentSoft(context)
                              : AppColors.surfaceSubtle(context),
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          pr.participant.name[0].toUpperCase(),
                          style: tt.labelLarge?.copyWith(
                            color: pr.participant.id == _payer.id
                                ? accent
                                : AppColors.textPrimary(context),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                pr.participant.name,
                                style: tt.titleMedium,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (pr.participant.id == _payer.id) ...[
                              const SizedBox(width: 8),
                              const NeobankStatusPill(label: 'Pembayar'),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      AmountText(
                        amount: pr.total,
                        style: tt.titleMedium?.copyWith(color: accent),
                      ),
                    ],
                  ),
                  if (pr.itemShares.isNotEmpty) ...[
                    Divider(height: 20, color: AppColors.border(context)),
                    for (final share in pr.itemShares)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                share.sharedByCount > 1
                                    ? '• ${share.itemName} (÷${share.sharedByCount})'
                                    : '• ${share.itemName}',
                                style: tt.bodySmall?.copyWith(
                                  color: AppColors.textPrimary(context),
                                ),
                              ),
                            ),
                            Text(
                              CurrencyFormatter.format(share.shareAmount),
                              style: tt.bodySmall?.copyWith(
                                color: AppColors.textPrimary(context),
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (pr.taxShare > 0) _ExtraRow('Pajak', pr.taxShare),
                    if (pr.serviceShare > 0)
                      _ExtraRow('Service / Layanan', pr.serviceShare),
                    if (pr.discountShare > 0)
                      _ExtraRow('Diskon', -pr.discountShare),
                  ] else
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Belum ada item dipilih',
                        style: tt.bodySmall?.copyWith(color: muted),
                      ),
                    ),
                ],
              ),
            ),
          ],

          // 4. Opsi Penyimpanan (3 pilihan eksplisit)
          const NeobankSectionHeader(title: 'Opsi Penyimpanan'),
          NeobankGroupedCard(
            children: [
              _SaveModeOption(
                selected: _saveMode == _SplitSaveMode.debtAndTransaction,
                icon: Icons.handshake_outlined,
                title: _payer.isSelf
                    ? 'Simpan ke Riwayat Transaksi & Piutang'
                    : 'Simpan sebagai Hutang ke ${_payer.name}',
                subtitle: _payer.isSelf
                    ? 'Porsi Saya masuk pengeluaran, porsi teman otomatis jadi Piutang di menu Hutang-Piutang'
                    : 'Porsi Saya otomatis tercatat sebagai Hutang ke ${_payer.name} di menu Hutang-Piutang',
                onTap: () => setState(
                  () => _saveMode = _SplitSaveMode.debtAndTransaction,
                ),
              ),
              _SaveModeOption(
                selected: _saveMode == _SplitSaveMode.regularTransaction,
                icon: Icons.receipt_long_outlined,
                title: 'Simpan ke Transaksi Biasa saja',
                subtitle: 'Catat total struk ke riwayat pengeluaran biasa tanpa membuat catatan hutang/piutang',
                onTap: () => setState(
                  () => _saveMode = _SplitSaveMode.regularTransaction,
                ),
              ),
              _SaveModeOption(
                selected: _saveMode == _SplitSaveMode.checkOnly,
                icon: Icons.calculate_outlined,
                title: 'Tidak Disimpan (Hanya Cek Pembagian)',
                subtitle: 'Hanya melihat & membagikan rincian per orang tanpa mengubah saldo/riwayat',
                onTap: () =>
                    setState(() => _saveMode = _SplitSaveMode.checkOnly),
              ),
            ],
          ),

          // Pengaturan Dompet & Kategori jika mode membutuhkan simpan
          if (_saveMode == _SplitSaveMode.regularTransaction ||
              (_saveMode == _SplitSaveMode.debtAndTransaction &&
                  _payer.isSelf)) ...[
            const SizedBox(height: 14),
            NeobankCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  if (wallets.isNotEmpty)
                    DropdownButtonFormField<int>(
                      initialValue: _walletId,
                      decoration: const InputDecoration(
                        labelText: 'Dompet / Saku Pembayar',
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
                        _pocketId = null;
                      }),
                    ),
                  if (walletPockets.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int?>(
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
                            child: Text(p.pocket.name),
                          ),
                      ],
                      onChanged: (v) => setState(() => _pocketId = v),
                    ),
                  ],
                  if (categories.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int?>(
                      initialValue: _categoryId,
                      decoration: const InputDecoration(
                        labelText: 'Kategori Pengeluaran',
                      ),
                      items: [
                        for (final c in categories)
                          DropdownMenuItem<int?>(
                            value: c.id,
                            child: Text(c.name),
                          ),
                      ],
                      onChanged: (v) => setState(() => _categoryId = v),
                    ),
                  ],
                  if (_saveMode == _SplitSaveMode.debtAndTransaction &&
                      _payer.isSelf) ...[
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Catat porsi Saya ke pengeluaran'),
                      subtitle: const Text(
                        'Matikan jika hanya ingin mencatat piutang teman saja',
                      ),
                      value: _recordSelfExpense,
                      onChanged: (v) => setState(() => _recordSelfExpense = v),
                    ),
                  ],
                  if (_saveMode == _SplitSaveMode.regularTransaction &&
                      _items.length > 1) ...[
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Pecah per item di riwayat'),
                      value: _splitRegularPerItem,
                      onChanged: (v) =>
                          setState(() => _splitRegularPerItem = v),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
          decoration: BoxDecoration(
            color: AppColors.surface(context),
            border: Border(top: BorderSide(color: AppColors.border(context))),
          ),
          child: Row(
            children: [
              OutlinedButton.icon(
                onPressed: _shareSummary,
                icon: const Icon(Icons.share_outlined, size: 18),
                label: const Text('Bagikan'),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _saving
                      ? null
                      : () => _executeAction(wallets, categories),
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          _saveMode == _SplitSaveMode.checkOnly
                              ? Icons.check_circle_outline_rounded
                              : Icons.save_outlined,
                        ),
                  label: Text(switch (_saveMode) {
                    _SplitSaveMode.debtAndTransaction =>
                      _payer.isSelf
                          ? 'Simpan Transaksi & Piutang'
                          : 'Simpan ke Hutang',
                    _SplitSaveMode.regularTransaction =>
                      'Simpan Transaksi Biasa',
                    _SplitSaveMode.checkOnly => 'Selesai (Tanpa Simpan)',
                  }),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExtraRow extends StatelessWidget {
  const _ExtraRow(this.label, this.amount);

  final String label;
  final int amount;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);
    final formatted = amount < 0
        ? '-${CurrencyFormatter.format(amount.abs())}'
        : CurrencyFormatter.format(amount);
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '  + $label',
              style: tt.bodySmall?.copyWith(color: muted),
            ),
          ),
          Text(
            formatted,
            style: tt.bodySmall?.copyWith(
              color: muted,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _SaveModeOption extends StatelessWidget {
  const _SaveModeOption({
    required this.selected,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final bool selected;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accent(context);
    final muted = AppColors.textMuted(context);
    return ListTile(
      leading: Icon(
        selected
            ? Icons.radio_button_checked_rounded
            : Icons.radio_button_off_rounded,
        color: selected ? accent : muted,
      ),
      title: Text(
        title,
        style: TextStyle(
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
        ),
      ),
      subtitle: Text(subtitle),
      trailing: Icon(icon, size: 20, color: selected ? accent : muted),
      onTap: onTap,
    );
  }
}
