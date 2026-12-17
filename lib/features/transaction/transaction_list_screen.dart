import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/haptics.dart';
import 'package:sakuin/core/widgets/amount_text.dart';
import 'package:sakuin/core/widgets/attachment_picker_card.dart';
import 'package:sakuin/core/widgets/category_icon.dart';
import 'package:sakuin/core/widgets/empty_state.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/features/category/category_providers.dart';
import 'package:sakuin/features/report/item_price_analytics_screen.dart';
import 'package:sakuin/features/transaction/split_transaction_sheet.dart';
import 'package:sakuin/features/transaction/transaction_form_sheet.dart';
import 'package:sakuin/features/transaction/transaction_providers.dart';
import 'package:sakuin/features/transaction/widgets/transaction_tile.dart';
import 'package:sakuin/features/wallet/wallet_ledger_screen.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

class TransactionListScreen extends ConsumerStatefulWidget {
  const TransactionListScreen({super.key, this.embeddedInTab = false});

  /// True saat tampil sebagai tab utama di NavigationShell (Opsi A) agar
  /// tombol kembali & FAB bawah tidak duplikat dengan tombol + tengah.
  final bool embeddedInTab;

  @override
  ConsumerState<TransactionListScreen> createState() =>
      _TransactionListScreenState();
}

class _TransactionListScreenState extends ConsumerState<TransactionListScreen> {
  final _searchCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final Set<int> _selectedIds = {};

  @override
  void initState() {
    super.initState();
    final initialQuery = ref.read(transactionFilterProvider).searchQuery;
    if (initialQuery.isNotEmpty) {
      _searchCtrl.text = initialQuery;
    }
    _scrollCtrl.addListener(_onScroll);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollCtrl.position.pixels >=
        _scrollCtrl.position.maxScrollExtent - 320) {
      ref.read(paginatedTransactionsProvider.notifier).loadMore();
    }
  }

  void _resetAllFilters() {
    _searchCtrl.clear();
    ref.read(transactionFilterProvider.notifier).state =
        const TransactionFilter();
  }

  Future<void> _deleteWithUndo(List<Transaction> txs) async {
    final actions = ref.read(transactionActionsProvider);
    final haptics = ref.read(settingsProvider).hapticsEnabled;
    AppHaptics.medium(haptics);
    await actions.deleteTransactions(txs);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            txs.length == 1
                ? 'Transaksi dihapus'
                : '${txs.length} transaksi dihapus',
          ),
          action: SnackBarAction(
            label: 'Urungkan',
            onPressed: () => actions.undoDelete(txs),
          ),
        ),
      );
  }

  Future<void> _showTransactionMenu(TransactionDetail detail) async {
    final tx = detail.transaction;
    final isTransfer = tx.type == 'transfer';
    final title = isTransfer
        ? '${detail.wallet.name} → ${detail.toWallet?.name ?? "-"}'
        : (tx.itemName != null && tx.itemName!.trim().isNotEmpty
              ? tx.itemName!.trim()
              : (detail.category?.name ?? 'Transaksi'));
    final time = DateTime.fromMillisecondsSinceEpoch(tx.occurredAt).toLocal();
    final subtitle =
        '${CurrencyFormatter.format(tx.amount)} • ${AppDateUtils.formatShortDate(time)}, ${AppDateUtils.formatTime(time)}';

    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) {
        final expenseColor = AppColors.expense(ctx);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                NeobankSheetHeader(
                  title: title,
                  subtitle: subtitle,
                  showDivider: true,
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: NeobankGroupedCard(
                    dividerIndent: 52,
                    children: [
                      ListTile(
                        leading: const Icon(Icons.edit_outlined),
                        title: const Text('Edit transaksi'),
                        onTap: () => Navigator.pop(ctx, 'edit'),
                      ),
                      if (!isTransfer)
                        ListTile(
                          leading: const Icon(Icons.call_split_rounded),
                          title: Text(
                            tx.splitGroupId != null
                                ? 'Edit pecahan item transaksi'
                                : 'Pecah jadi beberapa item',
                          ),
                          onTap: () => Navigator.pop(ctx, 'split'),
                        ),
                      ListTile(
                        leading: const Icon(Icons.copy_rounded),
                        title: const Text('Duplikat ke hari ini'),
                        onTap: () => Navigator.pop(ctx, 'duplicate'),
                      ),
                      if (tx.attachmentPath != null &&
                          tx.attachmentPath!.isNotEmpty)
                        ListTile(
                          leading: const Icon(Icons.image_outlined),
                          title: const Text('Lihat foto lampiran / struk'),
                          onTap: () => Navigator.pop(ctx, 'attachment'),
                        ),
                      if (!isTransfer &&
                          tx.itemName != null &&
                          tx.itemName!.trim().isNotEmpty)
                        ListTile(
                          leading: const Icon(Icons.insights_rounded),
                          title: const Text('Lihat riwayat harga item'),
                          onTap: () => Navigator.pop(ctx, 'price_history'),
                        ),
                      if (!isTransfer)
                        ListTile(
                          leading: const Icon(Icons.push_pin_outlined),
                          title: const Text('Jadikan Item Cepat di Beranda'),
                          onTap: () => Navigator.pop(ctx, 'pin'),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: NeobankCard(
                    padding: EdgeInsets.zero,
                    child: ListTile(
                      leading: Icon(
                        Icons.delete_outline_rounded,
                        color: expenseColor,
                      ),
                      title: Text(
                        'Hapus transaksi',
                        style: TextStyle(
                          color: expenseColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onTap: () => Navigator.pop(ctx, 'delete'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'edit':
        await showTransactionFormSheet(context, existing: detail);
      case 'attachment':
        if (tx.attachmentPath != null) {
          await showAttachmentViewerDialog(
            context,
            path: tx.attachmentPath!,
            caption: tx.itemName ?? detail.category?.name ?? 'Bukti Transaksi',
          );
        }
      case 'price_history':
        if (tx.itemName != null && tx.itemName!.trim().isNotEmpty) {
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => ItemPriceDetailScreen(
                normalizedName: AppDatabase.normalizeItemName(tx.itemName!),
                displayName: tx.itemName!.trim(),
                type: tx.type == 'income' ? 'income' : 'expense',
              ),
            ),
          );
        }
      case 'split':
        await showSplitExistingTransactionSheet(context, detail: detail);
      case 'duplicate':
        await showTransactionFormSheet(context, duplicateFrom: detail);
      case 'pin':
        await ref
            .read(transactionActionsProvider)
            .pinTransactionAsQuickItem(detail);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Disematkan ke Item Cepat di Beranda'),
            ),
          );
        }
      case 'delete':
        await _deleteWithUndo([tx]);
    }
  }

  Future<void> _pickDateRangeQuick() async {
    final current = ref.read(transactionFilterProvider);
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDateRange: current.startDayKey != null && current.endDayKey != null
          ? DateTimeRange(
              start: AppDateUtils.fromDayKey(current.startDayKey!),
              end: AppDateUtils.fromDayKey(current.endDayKey!),
            )
          : null,
    );
    if (range != null && mounted) {
      AppHaptics.selection(ref.read(settingsProvider).hapticsEnabled);
      ref.read(transactionFilterProvider.notifier).state = current.copyWith(
        startDayKey: AppDateUtils.toDayKey(range.start),
        endDayKey: AppDateUtils.toDayKey(range.end),
      );
    }
  }

  Future<void> _pickWalletQuick(List<WalletWithBalance> wallets) async {
    final current = ref.read(transactionFilterProvider);
    final picked = await showModalBottomSheet<int?>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const NeobankSheetHeader(title: 'Filter Dompet'),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: NeobankGroupedCard(
                    children: [
                      ListTile(
                        leading: Icon(
                          Icons.account_balance_wallet_outlined,
                          color: current.walletId == null
                              ? AppColors.accent(ctx)
                              : AppColors.textMuted(ctx),
                        ),
                        title: const Text('Semua dompet'),
                        trailing: current.walletId == null
                            ? Icon(
                                Icons.check_rounded,
                                color: AppColors.accent(ctx),
                              )
                            : null,
                        onTap: () => Navigator.pop(ctx, -1),
                      ),
                      for (final wb in wallets)
                        ListTile(
                          leading: CategoryIconBadge(
                            iconKey: wb.wallet.icon,
                            colorValue: wb.wallet.color,
                            size: 36,
                            iconSize: 18,
                          ),
                          title: Text(wb.wallet.name),
                          subtitle: AmountText(
                            amount: wb.balance,
                            style: Theme.of(ctx).textTheme.bodySmall,
                          ),
                          trailing: current.walletId == wb.wallet.id
                              ? Icon(
                                  Icons.check_rounded,
                                  color: AppColors.accent(ctx),
                                )
                              : null,
                          onTap: () => Navigator.pop(ctx, wb.wallet.id),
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
    if (picked == null || !mounted) return;
    AppHaptics.selection(ref.read(settingsProvider).hapticsEnabled);
    ref.read(transactionFilterProvider.notifier).state = picked == -1
        ? current.copyWith(clearWallet: true)
        : current.copyWith(walletId: picked);
  }

  Future<void> _pickCategoryQuick(List<Category> categories) async {
    final current = ref.read(transactionFilterProvider);
    final activeCategories = categories.where((e) => !e.isArchived).toList();
    final picked = await showModalBottomSheet<int?>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const NeobankSheetHeader(title: 'Filter Kategori'),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: NeobankGroupedCard(
                    children: [
                      ListTile(
                        leading: Icon(
                          Icons.apps_rounded,
                          color: current.categoryId == null
                              ? AppColors.accent(ctx)
                              : AppColors.textMuted(ctx),
                        ),
                        title: const Text('Semua kategori'),
                        trailing: current.categoryId == null
                            ? Icon(
                                Icons.check_rounded,
                                color: AppColors.accent(ctx),
                              )
                            : null,
                        onTap: () => Navigator.pop(ctx, -1),
                      ),
                      for (final cat in activeCategories)
                        ListTile(
                          leading: CategoryIconBadge(
                            iconKey: cat.icon,
                            colorValue: cat.color,
                            size: 36,
                            iconSize: 18,
                          ),
                          title: Text(cat.name),
                          trailing: current.categoryId == cat.id
                              ? Icon(
                                  Icons.check_rounded,
                                  color: AppColors.accent(ctx),
                                )
                              : null,
                          onTap: () => Navigator.pop(ctx, cat.id),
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
    if (picked == null || !mounted) return;
    AppHaptics.selection(ref.read(settingsProvider).hapticsEnabled);
    ref.read(transactionFilterProvider.notifier).state = picked == -1
        ? current.copyWith(clearCategory: true)
        : current.copyWith(categoryId: picked);
  }

  Future<void> _showFilterSheet() async {
    final current = ref.read(transactionFilterProvider);
    final wallets =
        ref.read(walletsWithBalancesProvider).valueOrNull ?? const [];
    final categories = ref.read(allCategoriesProvider).valueOrNull ?? const [];

    String? type = current.type;
    int? walletId = current.walletId;
    int? categoryId = current.categoryId;
    int? startDay = current.startDayKey;
    int? endDay = current.endDayKey;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final tt = Theme.of(ctx).textTheme;
          return SafeArea(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                20,
                4,
                20,
                20 + MediaQuery.of(ctx).viewInsets.bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NeobankSheetHeader(
                    title: 'Filter Transaksi',
                    padding: const EdgeInsets.only(bottom: 16),
                    trailing: TextButton(
                      onPressed: () {
                        setModalState(() {
                          type = null;
                          walletId = null;
                          categoryId = null;
                          startDay = null;
                          endDay = null;
                        });
                      },
                      child: const Text('Reset'),
                    ),
                  ),
                  Text('Tipe', style: tt.labelMedium),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('Semua'),
                        selected: type == null,
                        onSelected: (_) => setModalState(() => type = null),
                      ),
                      ChoiceChip(
                        label: const Text('Pengeluaran'),
                        selected: type == 'expense',
                        onSelected: (_) =>
                            setModalState(() => type = 'expense'),
                      ),
                      ChoiceChip(
                        label: const Text('Pemasukan'),
                        selected: type == 'income',
                        onSelected: (_) => setModalState(() => type = 'income'),
                      ),
                      ChoiceChip(
                        label: const Text('Transfer'),
                        selected: type == 'transfer',
                        onSelected: (_) =>
                            setModalState(() => type = 'transfer'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text('Rentang Tanggal', style: tt.labelMedium),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final range = await showDateRangePicker(
                              context: ctx,
                              firstDate: DateTime(2000),
                              lastDate: DateTime(2100),
                              initialDateRange:
                                  startDay != null && endDay != null
                                  ? DateTimeRange(
                                      start: AppDateUtils.fromDayKey(startDay!),
                                      end: AppDateUtils.fromDayKey(endDay!),
                                    )
                                  : null,
                            );
                            if (range != null) {
                              setModalState(() {
                                startDay = AppDateUtils.toDayKey(range.start);
                                endDay = AppDateUtils.toDayKey(range.end);
                              });
                            }
                          },
                          icon: const Icon(Icons.date_range_rounded, size: 18),
                          label: Text(
                            startDay != null && endDay != null
                                ? '${AppDateUtils.formatShortDate(AppDateUtils.fromDayKey(startDay!))} – ${AppDateUtils.formatShortDate(AppDateUtils.fromDayKey(endDay!))}'
                                : 'Pilih rentang tanggal',
                          ),
                        ),
                      ),
                      if (startDay != null && endDay != null) ...[
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Hapus tanggal',
                          onPressed: () => setModalState(() {
                            startDay = null;
                            endDay = null;
                          }),
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text('Dompet', style: tt.labelMedium),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<int?>(
                    initialValue: walletId,
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('Semua dompet'),
                      ),
                      for (final wb in wallets)
                        DropdownMenuItem<int?>(
                          value: wb.wallet.id,
                          child: Text(wb.wallet.name),
                        ),
                    ],
                    onChanged: (v) => setModalState(() => walletId = v),
                  ),
                  const SizedBox(height: 16),
                  Text('Kategori', style: tt.labelMedium),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<int?>(
                    initialValue: categoryId,
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('Semua kategori'),
                      ),
                      for (final c in categories.where((e) => !e.isArchived))
                        DropdownMenuItem<int?>(
                          value: c.id,
                          child: Text(c.name),
                        ),
                    ],
                    onChanged: (v) => setModalState(() => categoryId = v),
                  ),
                  const SizedBox(height: 22),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () {
                        ref
                            .read(transactionFilterProvider.notifier)
                            .state = TransactionFilter(
                          startDayKey: startDay,
                          endDayKey: endDay,
                          type: type,
                          categoryId: categoryId,
                          walletId: walletId,
                          searchQuery: current.searchQuery,
                        );
                        Navigator.pop(ctx);
                      },
                      child: const Text('Terapkan Filter'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(paginatedTransactionsProvider);
    final filter = ref.watch(transactionFilterProvider);
    final filteredSummary = ref
        .watch(filteredTransactionsSummaryProvider)
        .valueOrNull;
    final wallets =
        ref.watch(walletsWithBalancesProvider).valueOrNull ?? const [];
    final categories = ref.watch(allCategoriesProvider).valueOrNull ?? const [];
    final selectedWallet = filter.walletId == null
        ? null
        : wallets.where((w) => w.wallet.id == filter.walletId).firstOrNull;
    final selectedCategory = filter.categoryId == null
        ? null
        : categories.where((c) => c.id == filter.categoryId).firstOrNull;
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);
    final accent = AppColors.accent(context);
    final selectionMode = _selectedIds.isNotEmpty;
    final isTabMode = widget.embeddedInTab || !Navigator.of(context).canPop();
    final hasDateFilter =
        filter.startDayKey != null && filter.endDayKey != null;

    if (_searchCtrl.text != filter.searchQuery && filter.searchQuery.isEmpty) {
      _searchCtrl.clear();
    }

    // Kelompokkan transaksi per dayKey (pertahankan urutan terbaru -> terlama)
    final grouped = <int, List<TransactionDetail>>{};
    for (final item in state.items) {
      grouped.putIfAbsent(item.transaction.dayKey, () => []).add(item);
    }
    final dayKeys = grouped.keys.toList();

    return Scaffold(
      floatingActionButton: (selectionMode || isTabMode)
          ? null
          : FloatingActionButton.extended(
              tooltip: 'Tambah transaksi',
              onPressed: () {
                AppHaptics.light(ref.read(settingsProvider).hapticsEnabled);
                showTransactionFormSheet(context);
              },
              icon: const Icon(Icons.add_rounded),
              label: const Text('Catat'),
            ),
      appBar: selectionMode
          ? AppBar(
              leading: IconButton(
                tooltip: 'Batalkan pilihan',
                icon: const Icon(Icons.close_rounded),
                onPressed: () => setState(() => _selectedIds.clear()),
              ),
              title: Text('${_selectedIds.length} dipilih'),
              actions: [
                IconButton(
                  tooltip: 'Hapus terpilih',
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    color: AppColors.expense(context),
                  ),
                  onPressed: () async {
                    final toDelete = state.items
                        .where((e) => _selectedIds.contains(e.transaction.id))
                        .map((e) => e.transaction)
                        .toList();
                    setState(() => _selectedIds.clear());
                    await _deleteWithUndo(toDelete);
                  },
                ),
              ],
            )
          : AppBar(
              automaticallyImplyLeading: !isTabMode,
              title: const Text('Transaksi'),
              actions: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: IconButton(
                    tooltip: 'Filter lanjutan',
                    icon: Badge(
                      isLabelVisible: filter.hasActiveFilters,
                      backgroundColor: accent,
                      child: const Icon(Icons.tune_rounded),
                    ),
                    onPressed: _showFilterSheet,
                  ),
                ),
              ],
            ),
      body: Column(
        children: [
          // Search Bar lega (surfaceSubtle, radius 14, tanpa border berat)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: TextField(
              controller: _searchCtrl,
              textInputAction: TextInputAction.search,
              onChanged: (val) {
                ref.read(transactionFilterProvider.notifier).state = filter
                    .copyWith(searchQuery: val);
              },
              decoration: InputDecoration(
                hintText: 'Cari item, merchant, catatan...',
                filled: true,
                fillColor: AppColors.surfaceSubtle(context),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                prefixIcon: Icon(Icons.search_rounded, size: 20, color: muted),
                suffixIcon: filter.searchQuery.isNotEmpty
                    ? IconButton(
                        tooltip: 'Bersihkan pencarian',
                        icon: Icon(Icons.close_rounded, size: 18, color: muted),
                        onPressed: () {
                          _searchCtrl.clear();
                          ref.read(transactionFilterProvider.notifier).state =
                              filter.copyWith(searchQuery: '');
                        },
                      )
                    : null,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(
                    color: accent.withValues(alpha: 0.65),
                    width: 1.2,
                  ),
                ),
              ),
            ),
          ),

          // Filter Pills horizontal: Semua, Pengeluaran, Pemasukan, Transfer, Tanggal, Kategori, Dompet
          SizedBox(
            height: 36,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              children: [
                _FilterPill(
                  label: 'Semua',
                  selected: filter.type == null,
                  onTap: () {
                    AppHaptics.selection(
                      ref.read(settingsProvider).hapticsEnabled,
                    );
                    ref.read(transactionFilterProvider.notifier).state = filter
                        .copyWith(clearType: true);
                  },
                ),
                const SizedBox(width: 8),
                _FilterPill(
                  label: 'Pengeluaran',
                  selected: filter.type == 'expense',
                  activeColor: AppColors.expense(context),
                  activeBg: AppColors.expenseContainer(context),
                  onTap: () {
                    AppHaptics.selection(
                      ref.read(settingsProvider).hapticsEnabled,
                    );
                    ref
                        .read(transactionFilterProvider.notifier)
                        .state = filter.type == 'expense'
                        ? filter.copyWith(clearType: true)
                        : filter.copyWith(type: 'expense');
                  },
                ),
                const SizedBox(width: 8),
                _FilterPill(
                  label: 'Pemasukan',
                  selected: filter.type == 'income',
                  activeColor: AppColors.income(context),
                  activeBg: AppColors.incomeContainer(context),
                  onTap: () {
                    AppHaptics.selection(
                      ref.read(settingsProvider).hapticsEnabled,
                    );
                    ref
                        .read(transactionFilterProvider.notifier)
                        .state = filter.type == 'income'
                        ? filter.copyWith(clearType: true)
                        : filter.copyWith(type: 'income');
                  },
                ),
                const SizedBox(width: 8),
                _FilterPill(
                  label: 'Transfer',
                  selected: filter.type == 'transfer',
                  activeColor: AppColors.transfer(context),
                  activeBg: AppColors.transferContainer(context),
                  onTap: () {
                    AppHaptics.selection(
                      ref.read(settingsProvider).hapticsEnabled,
                    );
                    ref
                        .read(transactionFilterProvider.notifier)
                        .state = filter.type == 'transfer'
                        ? filter.copyWith(clearType: true)
                        : filter.copyWith(type: 'transfer');
                  },
                ),
                const SizedBox(width: 8),
                _FilterPill(
                  label: hasDateFilter
                      ? '${AppDateUtils.formatShortDate(AppDateUtils.fromDayKey(filter.startDayKey!))} – ${AppDateUtils.formatShortDate(AppDateUtils.fromDayKey(filter.endDayKey!))}'
                      : 'Tanggal',
                  icon: Icons.calendar_today_rounded,
                  selected: hasDateFilter,
                  onTap: _pickDateRangeQuick,
                ),
                const SizedBox(width: 8),
                _FilterPill(
                  label: selectedCategory != null
                      ? selectedCategory.name
                      : 'Kategori',
                  icon: Icons.grid_view_rounded,
                  selected: selectedCategory != null,
                  onTap: () => _pickCategoryQuick(categories),
                ),
                const SizedBox(width: 8),
                _FilterPill(
                  label: selectedWallet != null
                      ? selectedWallet.wallet.name
                      : 'Dompet',
                  icon: Icons.account_balance_wallet_outlined,
                  selected: selectedWallet != null,
                  onTap: () => _pickWalletQuick(wallets),
                ),
                if (filter.hasActiveFilters) ...[
                  const SizedBox(width: 8),
                  _FilterPill(
                    label: 'Reset',
                    icon: Icons.close_rounded,
                    selected: false,
                    onTap: () {
                      AppHaptics.selection(
                        ref.read(settingsProvider).hapticsEnabled,
                      );
                      _resetAllFilters();
                    },
                  ),
                ],
              ],
            ),
          ),

          // Banner saldo dompet terpilih + pintasan Cek Saldo Berjalan
          if (selectedWallet != null)
            NeobankCard(
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              radius: 16,
              child: Row(
                children: [
                  CategoryIconBadge(
                    iconKey: selectedWallet.wallet.icon,
                    colorValue: selectedWallet.wallet.color,
                    size: 34,
                    iconSize: 17,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          selectedWallet.wallet.name,
                          style: tt.labelMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        AmountText(
                          amount: selectedWallet.balance,
                          style: tt.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => WalletLedgerScreen(
                          walletId: selectedWallet.wallet.id,
                          walletName: selectedWallet.wallet.name,
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.receipt_long_rounded, size: 16),
                    label: const Text('Mutasi'),
                  ),
                ],
              ),
            ),

          // Ringkasan Total Hasil Filter dalam NeobankCard bersih
          if (filteredSummary != null &&
              filteredSummary.count > 0 &&
              (filter.hasActiveFilters || filter.searchQuery.trim().isNotEmpty))
            NeobankCard(
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 2),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              radius: 16,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${filteredSummary.count} transaksi • ${filteredSummary.totalQuantity} item',
                          style: tt.labelMedium?.copyWith(color: muted),
                        ),
                      ),
                      if (filter.searchQuery.trim().isNotEmpty)
                        NeobankStatusPill(
                          label: '"${filter.searchQuery.trim()}"',
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 14,
                    runSpacing: 6,
                    children: [
                      if (filteredSummary.expenseTotal > 0)
                        _SummaryMetric(
                          label: 'Keluar',
                          amount: filteredSummary.expenseTotal,
                          type: 'expense',
                        ),
                      if (filteredSummary.incomeTotal > 0)
                        _SummaryMetric(
                          label: 'Masuk',
                          amount: filteredSummary.incomeTotal,
                          type: 'income',
                        ),
                      if (filteredSummary.transferTotal > 0)
                        _SummaryMetric(
                          label: 'Transfer',
                          amount: filteredSummary.transferTotal,
                          type: 'transfer',
                        ),
                    ],
                  ),
                ],
              ),
            ),

          const SizedBox(height: 6),

          Expanded(
            child: state.isLoading && state.items.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : state.items.isEmpty
                ? EmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: filter.hasActiveFilters
                        ? 'Tidak ada transaksi yang cocok'
                        : 'Belum ada transaksi',
                    subtitle: filter.hasActiveFilters
                        ? 'Coba ubah atau hapus filter pencarian.'
                        : 'Ketuk tombol + untuk mencatat transaksi pertamamu.',
                    actionLabel: filter.hasActiveFilters
                        ? 'Reset Filter'
                        : 'Catat Transaksi',
                    onAction: () {
                      if (filter.hasActiveFilters) {
                        _resetAllFilters();
                      } else {
                        showTransactionFormSheet(context);
                      }
                    },
                  )
                : RefreshIndicator(
                    onRefresh: () => ref
                        .read(paginatedTransactionsProvider.notifier)
                        .refresh(),
                    child: ListView.builder(
                      controller: _scrollCtrl,
                      padding: EdgeInsets.only(bottom: isTabMode ? 28 : 96),
                      itemCount: dayKeys.length + (state.hasMore ? 1 : 0),
                      itemBuilder: (ctx, idx) {
                        if (idx >= dayKeys.length) {
                          return const Padding(
                            padding: EdgeInsets.all(20),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }

                        final dayKey = dayKeys[idx];
                        final dayItems = grouped[dayKey]!;
                        var dayIncome = 0;
                        var dayExpense = 0;
                        for (final d in dayItems) {
                          if (d.transaction.type == 'income') {
                            dayIncome += d.transaction.amount;
                          } else if (d.transaction.type == 'expense') {
                            dayExpense += d.transaction.amount;
                          } else if (d.transaction.type == 'transfer' &&
                              d.transaction.fee > 0) {
                            dayExpense += d.transaction.fee;
                          }
                        }
                        final dayNet = dayIncome - dayExpense;

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: EdgeInsets.fromLTRB(
                                20,
                                idx == 0 ? 12 : 20,
                                20,
                                8,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      AppDateUtils.formatRelativeHeader(dayKey),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: tt.labelLarge?.copyWith(
                                        color: muted,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  AmountText(
                                    amount: dayNet,
                                    type: dayNet < 0
                                        ? 'expense'
                                        : (dayNet > 0 ? 'income' : null),
                                    signed: true,
                                    style: tt.labelMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              child: NeobankGroupedCard(
                                dividerIndent: 72,
                                dividerEndIndent: 16,
                                children: [
                                  for (final item in dayItems)
                                    TransactionTile(
                                      detail: item,
                                      selectionMode: selectionMode,
                                      isSelected: _selectedIds.contains(
                                        item.transaction.id,
                                      ),
                                      onTap: () {
                                        final id = item.transaction.id;
                                        if (selectionMode) {
                                          setState(() {
                                            if (_selectedIds.contains(id)) {
                                              _selectedIds.remove(id);
                                            } else {
                                              _selectedIds.add(id);
                                            }
                                          });
                                        } else {
                                          _showTransactionMenu(item);
                                        }
                                      },
                                      onLongPress: () {
                                        AppHaptics.selection(
                                          ref
                                              .read(settingsProvider)
                                              .hapticsEnabled,
                                        );
                                        setState(() {
                                          _selectedIds.add(item.transaction.id);
                                        });
                                      },
                                      onDelete: () =>
                                          _deleteWithUndo([item.transaction]),
                                      onDuplicate: () =>
                                          showTransactionFormSheet(
                                            context,
                                            duplicateFrom: item,
                                          ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.activeColor,
    this.activeBg,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? activeColor;
  final Color? activeBg;

  @override
  Widget build(BuildContext context) {
    final fg = selected
        ? (activeColor ?? AppColors.accent(context))
        : AppColors.textMuted(context);
    final bg = selected
        ? (activeBg ?? AppColors.accentSoft(context))
        : AppColors.surfaceSubtle(context);
    final borderColor = selected
        ? fg.withValues(alpha: AppColors.isDark(context) ? 0.30 : 0.22)
        : Colors.transparent;

    return Material(
      color: bg,
      shape: StadiumBorder(side: BorderSide(color: borderColor, width: 1)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: fg),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: fg,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({
    required this.label,
    required this.amount,
    required this.type,
  });

  final String label;
  final int amount;
  final String type;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label ',
          style: tt.labelSmall?.copyWith(color: AppColors.textMuted(context)),
        ),
        AmountText(
          amount: amount,
          type: type,
          signed: type != 'transfer',
          style: tt.labelLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}
