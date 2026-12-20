import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/services/receipt_scanner_service.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/utils/amount_parser.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/haptics.dart';
import 'package:sakuin/core/utils/text_formatter.dart';
import 'package:sakuin/core/utils/thousands_input_formatter.dart';
import 'package:sakuin/core/widgets/amount_text.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/features/category/category_providers.dart';
import 'package:sakuin/features/template/template_picker_sheet.dart';
import 'package:sakuin/features/template/template_providers.dart';
import 'package:sakuin/features/transaction/split_transaction_sheet.dart';
import 'package:sakuin/features/transaction/transaction_providers.dart';
import 'package:sakuin/features/trust/trust_form_sheet.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

/// Status penyelesaian tiap baris hasil scan screenshot mutasi.
enum _ImportRowStatus { pending, savedSplit, savedTrust, savedNormal }

class _StatementReviewRow {
  _StatementReviewRow({
    required this.id,
    required this.type,
    required this.amount,
    required this.title,
    this.merchantName,
    required this.occurredAt,
    required this.walletId,
    this.pocketId,
    this.categoryId,
    this.selected = true,
    this.isPossibleDuplicate = false,
    this.autoFilledFromMemory = false,
    this.sourceBank,
    this.attachedTemplate,
    this.note = '',
  }) : status = _ImportRowStatus.pending;

  final String id;
  String type; // 'expense' | 'income'
  int amount;
  String title;
  String? merchantName;
  DateTime occurredAt;
  int? walletId;
  int? pocketId;
  int? categoryId;
  bool selected;
  bool isPossibleDuplicate;
  bool autoFilledFromMemory;
  String? sourceBank;
  TransactionTemplateWithItems? attachedTemplate;
  _ImportRowStatus status;
  String note;

  bool get isPending => status == _ImportRowStatus.pending;
}

/// Layar deteksi transaksi otomatis dari screenshot riwayat/mutasi m-Banking & E-Wallet
/// (Livin' by Mandiri, wondr by BNI, DANA, GoPay, BCA, OVO, ShopeePay, SeaBank, BRImo, dll.).
/// Setiap transaksi memiliki Kategori, Pos Budget, & Dompet independen, serta bisa
/// langsung dipecah item atau memakai Paket Transaksi.
class StatementImportScreen extends ConsumerStatefulWidget {
  const StatementImportScreen({super.key, this.initialImagePath});

  final String? initialImagePath;

  @override
  ConsumerState<StatementImportScreen> createState() =>
      _StatementImportScreenState();
}

class _StatementImportScreenState extends ConsumerState<StatementImportScreen> {
  final List<_StatementReviewRow> _rows = [];
  final List<String> _scannedImagePaths = [];

  bool _scanning = false;
  bool _saving = false;
  String? _engineUsed;
  String? _fallbackNotice;
  String? _detectedBank;
  int? _defaultWalletId;

  @override
  void initState() {
    super.initState();
    if (widget.initialImagePath != null &&
        widget.initialImagePath!.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scanFiles([widget.initialImagePath!]);
      });
    }
  }

  int? _matchWalletIdByBank(String? bankName, List<WalletWithBalance> wallets) {
    if (wallets.isEmpty) return null;
    if (bankName != null && bankName.trim().isNotEmpty) {
      final key = bankName.trim().toLowerCase();
      for (final wb in wallets) {
        final wn = wb.wallet.name.toLowerCase();
        if (wn == key || wn.contains(key) || key.contains(wn)) {
          return wb.wallet.id;
        }
      }
    }
    return _defaultWalletId ?? wallets.first.wallet.id;
  }

  int? _matchCategoryIdByName(String? name, List<Category> cats) {
    if (cats.isEmpty) return null;
    if (name != null && name.trim().isNotEmpty) {
      final lower = name.trim().toLowerCase();
      for (final c in cats) {
        if (c.name.toLowerCase() == lower) return c.id;
      }
      for (final c in cats) {
        if (c.name.toLowerCase().contains(lower) ||
            lower.contains(c.name.toLowerCase())) {
          return c.id;
        }
      }
    }
    return cats
            .where((c) => c.name.toLowerCase() == 'lainnya')
            .firstOrNull
            ?.id ??
        cats.first.id;
  }

  Future<void> _pickScreenshots({bool append = false}) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Pilih Screenshot Riwayat m-Banking / E-Wallet',
        type: FileType.image,
        allowMultiple: true,
      );
      final paths =
          result?.files
              .map((f) => f.path)
              .whereType<String>()
              .where((p) => p.trim().isNotEmpty)
              .toList() ??
          const <String>[];
      if (paths.isEmpty) return;
      await _scanFiles(paths, append: append);
    } catch (e) {
      // Fallback ke picker galeri tunggal native Android
      try {
        final single = await ref
            .read(receiptScannerServiceProvider)
            .pickReceiptImage();
        if (single != null && single.isNotEmpty) {
          await _scanFiles([single], append: append);
        }
      } catch (e2) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('Gagal memilih gambar: $e2')));
        }
      }
    }
  }

  Future<void> _scanFiles(
    List<String> paths, {
    bool append = false,
    bool forceOffline = false,
  }) async {
    if (_scanning || paths.isEmpty) return;
    setState(() {
      _scanning = true;
      _fallbackNotice = null;
      if (!append) {
        _rows.clear();
        _scannedImagePaths.clear();
      }
    });

    try {
      final scanner = ref.read(receiptScannerServiceProvider);
      final db = ref.read(appDatabaseProvider);
      final wallets =
          ref.read(walletsWithBalancesProvider).valueOrNull ??
          await db.getWalletsWithBalances();
      final pockets =
          ref.read(allActivePocketsProvider).valueOrNull ??
          await db.getActivePockets();
      final expenseCats =
          ref.read(expenseCategoriesProvider).valueOrNull ??
          await db.getCategoriesByRecentUsage('expense');
      final incomeCats =
          ref.read(incomeCategoriesProvider).valueOrNull ??
          await db.getCategoriesByRecentUsage('income');
      final templates =
          ref.read(transactionTemplatesProvider).valueOrNull ??
          await db.getTransactionTemplatesWithItems();

      final newRows = <_StatementReviewRow>[];
      String? lastEngine = _engineUsed;
      String? lastNotice;
      String? lastBank = _detectedBank;

      for (final path in paths) {
        if (!_scannedImagePaths.contains(path)) {
          _scannedImagePaths.add(path);
        }
        final res = await scanner.scanStatementScreenshot(
          path,
          forceOffline: forceOffline,
        );
        lastEngine = res.engineUsed;
        if (res.fallbackNotice != null && res.fallbackNotice!.isNotEmpty) {
          lastNotice = res.fallbackNotice;
        }
        if (res.sourceBank != null && res.sourceBank!.isNotEmpty) {
          lastBank = res.sourceBank;
        }

        final matchedWalletId = _matchWalletIdByBank(res.sourceBank, wallets);
        _defaultWalletId ??= matchedWalletId;

        for (final tx in res.transactions) {
          final isIncome = tx.type == 'income';
          final cats = isIncome ? incomeCats : expenseCats;

          // 1. Cek MerchantMemory & ItemMemory untuk auto-isi Kategori, Pos Budget, & Nama Item
          MerchantMemoryData? merchMem;
          if (tx.merchantName != null && tx.merchantName!.isNotEmpty) {
            merchMem = await db.findMerchantMemoryForName(
              tx.merchantName!,
              type: tx.type,
            );
          }
          final itemHits = await db.searchItemMemory(
            tx.title,
            type: tx.type,
            limit: 1,
          );
          final exactItemMem = itemHits
              .where(
                (m) =>
                    m.nameNormalized == AppDatabase.normalizeItemName(tx.title),
              )
              .firstOrNull;

          int? catId = exactItemMem?.lastCategoryId ?? merchMem?.lastCategoryId;
          if (catId == null || !cats.any((c) => c.id == catId)) {
            catId = _matchCategoryIdByName(tx.suggestedCategoryName, cats);
          }

          int? pocketId = exactItemMem?.lastPocketId ?? merchMem?.lastPocketId;
          if (pocketId != null &&
              !pockets.any((p) => p.pocket.id == pocketId)) {
            pocketId = null;
          }

          final autoTitle =
              (merchMem?.lastItemName != null &&
                  merchMem!.lastItemName!.trim().isNotEmpty &&
                  tx.title.toLowerCase() ==
                      (tx.merchantName ?? '').toLowerCase())
              ? merchMem.lastItemName!
              : tx.title;

          // 2. Anti-dobel: cek apakah sudah ada transaksi dengan tanggal + nominal + tipe sama di DB
          final dayKey = AppDateUtils.toDayKey(tx.occurredAt);
          final sameDayTxs = await db.fetchTransactionsPage(
            limit: 60,
            startDayKey: dayKey,
            endDayKey: dayKey,
            type: tx.type,
          );
          final isDup = sameDayTxs.any(
            (d) => d.transaction.amount == tx.amount,
          );

          // 3. Cek apakah cocok persis dengan Paket Transaksi tersimpan
          final bestTpl = TemplateMatcher.findBestMatch(
            templates,
            amount: tx.amount,
            merchantName: tx.merchantName ?? tx.title,
            type: tx.type,
          );
          final exactTpl = (bestTpl != null && bestTpl.totalAmount == tx.amount)
              ? bestTpl
              : null;

          newRows.add(
            _StatementReviewRow(
              id: tx.id,
              type: tx.type,
              amount: tx.amount,
              title: TextFormatter.toSmartTitleCase(autoTitle),
              merchantName: tx.merchantName,
              occurredAt: tx.occurredAt,
              walletId: matchedWalletId,
              pocketId: pocketId,
              categoryId: catId,
              selected: !isDup,
              isPossibleDuplicate: isDup,
              autoFilledFromMemory: merchMem != null || exactItemMem != null,
              sourceBank: res.sourceBank,
              attachedTemplate: exactTpl,
              note: res.sourceBank != null
                  ? 'Import mutasi ${res.sourceBank}'
                  : 'Import screenshot mutasi',
            ),
          );
        }
      }

      if (!mounted) return;
      setState(() {
        _rows.addAll(newRows);
        _engineUsed = lastEngine;
        _fallbackNotice = lastNotice;
        _detectedBank = lastBank;
        _scanning = false;
      });
      AppHaptics.selection(ref.read(settingsProvider).hapticsEnabled);

      if (newRows.isEmpty && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Tidak ada baris transaksi yang terbaca. Pastikan screenshot jelas & menampilkan nominal Rupiah.',
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _scanning = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Gagal memindai screenshot: $e')));
    }
  }

  Future<void> _splitRow(
    _StatementReviewRow row,
    List<WalletWithBalance> wallets, {
    TransactionTemplateWithItems? initialTemplate,
  }) async {
    final wId =
        row.walletId ??
        _defaultWalletId ??
        (wallets.isNotEmpty ? wallets.first.wallet.id : null);
    if (wId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Buat minimal 1 dompet terlebih dahulu')),
      );
      return;
    }

    final saved = await showSplitNewTransactionSheet(
      context,
      totalAmount: row.amount,
      walletId: wId,
      occurredAt: row.occurredAt,
      merchantName: row.merchantName ?? row.title,
      type: row.type,
      initialTemplate: initialTemplate,
    );
    if (saved == true && mounted) {
      setState(() {
        row.status = _ImportRowStatus.savedSplit;
        row.selected = false;
      });
      AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '"${row.title}" berhasil dipecah & disimpan ke riwayat transaksi!',
          ),
        ),
      );
    }
  }

  Future<void> _pickTemplateForRow(
    _StatementReviewRow row,
    List<WalletWithBalance> wallets, {
    TransactionTemplateWithItems? preselected,
  }) async {
    final chosen =
        preselected ??
        await showTemplatePickerSheet(
          context,
          filterType: row.type,
          targetAmount: row.amount,
          merchantHint: row.merchantName ?? row.title,
          title: 'Pilih Paket untuk "${row.title}"',
          subtitle:
              'Nominal mutasi ${CurrencyFormatter.format(row.amount)} — setiap item paket membawa kategori & pos budget masing-masing.',
        );
    if (chosen == null || !mounted) return;

    final isExact = chosen.totalAmount == row.amount;
    final action = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NeobankSheetHeader(
              title: 'Paket "${chosen.template.name}"',
              subtitle:
                  '${chosen.items.length} item (${chosen.totalQuantity} qty) • Total ${CurrencyFormatter.format(chosen.totalAmount)}',
              padding: const EdgeInsets.fromLTRB(0, 4, 0, 12),
            ),
            if (!isExact) ...[
              NeobankCard(
                padding: const EdgeInsets.all(12),
                radius: 14,
                color: AppColors.warningContainer(ctx),
                borderColor: AppColors.warning(ctx).withValues(alpha: 0.35),
                child: Text(
                  'Nominal mutasi (${CurrencyFormatter.format(row.amount)}) berbeda dengan total paket (${CurrencyFormatter.format(chosen.totalAmount)}). Pilih "Sesuaikan Item" untuk ubah rincian agar pas.',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
              ),
              const SizedBox(height: 12),
            ],
            NeobankGroupedCard(
              radius: 14,
              children: [
                for (final it in chosen.items)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            it.quantity > 1
                                ? '${it.quantity}x ${it.itemName}'
                                : it.itemName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        AmountText(
                          amount: it.amount,
                          type: row.type,
                          style: Theme.of(ctx).textTheme.labelLarge,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.pop(ctx, 'customize'),
                    icon: const Icon(Icons.call_split_rounded, size: 18),
                    label: const Text('Sesuaikan Item'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => Navigator.pop(ctx, 'attach'),
                    icon: const Icon(Icons.layers_rounded, size: 18),
                    label: const Text('Pakai Paket Ini'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    if (action == null || !mounted) return;
    if (action == 'customize') {
      await _splitRow(row, wallets, initialTemplate: chosen);
      return;
    }

    setState(() {
      row.attachedTemplate = chosen;
      row.selected = true;
    });
    AppHaptics.selection(ref.read(settingsProvider).hapticsEnabled);
  }

  Future<void> _sendRowToTrustFund(
    _StatementReviewRow row,
    List<WalletWithBalance> wallets,
  ) async {
    final wId =
        row.walletId ??
        _defaultWalletId ??
        (wallets.isNotEmpty ? wallets.first.wallet.id : null);
    if (wId == null) return;
    final saved = await showRecordToTrustFundSheet(
      context,
      initialEntryType: row.type == 'income' ? 'deposit' : 'spend',
      initialAmount: row.amount,
      initialWalletId: wId,
      initialTitle: row.title,
      initialMerchantName: row.merchantName,
      initialNote: row.note,
      initialOccurredAt: row.occurredAt,
    );
    if (saved == true && mounted) {
      setState(() {
        row.status = _ImportRowStatus.savedTrust;
        row.selected = false;
      });
      AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);
    }
  }

  Future<void> _editRowDialog(
    _StatementReviewRow row,
    List<Category> expenseCats,
    List<Category> incomeCats,
  ) async {
    final titleCtrl = TextEditingController(text: row.title);
    final merchCtrl = TextEditingController(text: row.merchantName ?? '');
    final amtCtrl = TextEditingController(
      text: CurrencyFormatter.format(row.amount, withSymbol: false),
    );
    var editType = row.type;
    var editDate = row.occurredAt;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            4,
            20,
            MediaQuery.viewInsetsOf(ctx).bottom + 24,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const NeobankSheetHeader(
                  title: 'Edit Baris Mutasi',
                  padding: EdgeInsets.fromLTRB(0, 4, 0, 12),
                ),
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 'expense', label: Text('Pengeluaran')),
                    ButtonSegment(value: 'income', label: Text('Pemasukan')),
                  ],
                  selected: {editType},
                  onSelectionChanged: (s) =>
                      setModalState(() => editType = s.first),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: titleCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Nama item / transaksi',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: merchCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Merchant / pengirim / penerima (opsional)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amtCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [ThousandsSeparatorInputFormatter()],
                  decoration: const InputDecoration(
                    labelText: 'Nominal',
                    prefixText: 'Rp ',
                  ),
                ),
                const SizedBox(height: 8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.calendar_today_rounded, size: 20),
                  title: const Text('Tanggal transaksi'),
                  trailing: Text(AppDateUtils.formatShortDate(editDate)),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: editDate,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                    );
                    if (picked != null) {
                      setModalState(() {
                        editDate = DateTime(
                          picked.year,
                          picked.month,
                          picked.day,
                          editDate.hour,
                          editDate.minute,
                        );
                      });
                    }
                  },
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () {
                      final amt = AmountParser.parse(amtCtrl.text) ?? 0;
                      if (amt <= 0) return;
                      Navigator.pop(ctx, true);
                    },
                    child: const Text('Simpan Perubahan'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (saved == true && mounted) {
      final newAmt = AmountParser.parse(amtCtrl.text) ?? row.amount;
      final newCats = editType == 'income' ? incomeCats : expenseCats;
      setState(() {
        if (editType != row.type) {
          row.type = editType;
          row.attachedTemplate = null;
          if (row.categoryId == null ||
              !newCats.any((c) => c.id == row.categoryId)) {
            row.categoryId = newCats.isNotEmpty ? newCats.first.id : null;
          }
        }
        row.title = titleCtrl.text.trim().isEmpty
            ? row.title
            : TextFormatter.toSmartTitleCase(titleCtrl.text);
        row.merchantName = TextFormatter.toSmartTitleCaseOrNull(merchCtrl.text);
        row.amount = newAmt;
        row.occurredAt = editDate;
      });
    }
    titleCtrl.dispose();
    merchCtrl.dispose();
    amtCtrl.dispose();
  }

  Future<void> _pickCategoryForRow(
    _StatementReviewRow row,
    List<Category> cats,
  ) async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          NeobankSheetHeader(
            title: 'Kategori untuk "${row.title}"',
            padding: const EdgeInsets.fromLTRB(0, 4, 0, 12),
          ),
          NeobankGroupedCard(
            radius: 16,
            children: [
              for (final c in cats)
                ListTile(
                  title: Text(c.name),
                  trailing: c.id == row.categoryId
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
      setState(() => row.categoryId = picked);
    }
  }

  Future<void> _pickPocketForRow(
    _StatementReviewRow row,
    List<PocketWithBalance> pockets,
  ) async {
    final picked = await showModalBottomSheet<({int? id})>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          NeobankSheetHeader(
            title: 'Pos Budget untuk "${row.title}"',
            subtitle: 'Tiap transaksi bisa diarahkan ke Pos Budget berbeda.',
            padding: const EdgeInsets.fromLTRB(0, 4, 0, 12),
          ),
          NeobankGroupedCard(
            radius: 16,
            children: [
              ListTile(
                title: const Text('Saldo Bebas (Tanpa Pos)'),
                trailing: row.pocketId == null
                    ? Icon(Icons.check_rounded, color: AppColors.accent(ctx))
                    : null,
                onTap: () => Navigator.pop(ctx, (id: null)),
              ),
              for (final p in pockets)
                ListTile(
                  title: Text(p.pocket.name),
                  subtitle: Text(
                    'Saldo ${CurrencyFormatter.format(p.balance)}',
                  ),
                  trailing: p.pocket.id == row.pocketId
                      ? Icon(Icons.check_rounded, color: AppColors.accent(ctx))
                      : null,
                  onTap: () => Navigator.pop(ctx, (id: p.pocket.id)),
                ),
            ],
          ),
        ],
      ),
    );
    if (picked != null && mounted) {
      setState(() => row.pocketId = picked.id);
    }
  }

  Future<void> _pickWalletForRow(
    _StatementReviewRow row,
    List<WalletWithBalance> wallets,
  ) async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          NeobankSheetHeader(
            title: 'Dompet untuk "${row.title}"',
            padding: const EdgeInsets.fromLTRB(0, 4, 0, 12),
          ),
          NeobankGroupedCard(
            radius: 16,
            children: [
              for (final wb in wallets)
                ListTile(
                  title: Text(wb.wallet.name),
                  subtitle: Text(
                    'Saldo ${CurrencyFormatter.format(wb.balance)}',
                  ),
                  trailing: wb.wallet.id == row.walletId
                      ? Icon(Icons.check_rounded, color: AppColors.accent(ctx))
                      : null,
                  onTap: () => Navigator.pop(ctx, wb.wallet.id),
                ),
            ],
          ),
        ],
      ),
    );
    if (picked != null && mounted) {
      setState(() => row.walletId = picked);
    }
  }

  Future<void> _applyBulkPocketToUnassigned(
    List<PocketWithBalance> pockets,
  ) async {
    if (pockets.isEmpty) return;
    final picked = await showModalBottomSheet<({int? id, bool overwriteAll})>(
      context: context,
      useSafeArea: true,
      builder: (ctx) {
        var overwriteAll = false;
        return StatefulBuilder(
          builder: (ctx, setModalState) => ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
              const NeobankSheetHeader(
                title: 'Atur Pos Budget Massal',
                subtitle: 'Bantu isi cepat — tiap baris tetap bisa diubah satu-satu setelahnya.',
                padding: EdgeInsets.fromLTRB(0, 4, 0, 8),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Timpa pos yang sudah terisi'),
                value: overwriteAll,
                onChanged: (v) => setModalState(() => overwriteAll = v),
              ),
              const SizedBox(height: 6),
              NeobankGroupedCard(
                radius: 16,
                children: [
                  ListTile(
                    title: const Text('Saldo Bebas (Tanpa Pos)'),
                    onTap: () => Navigator.pop(ctx, (
                      id: null,
                      overwriteAll: overwriteAll,
                    )),
                  ),
                  for (final p in pockets)
                    ListTile(
                      title: Text(p.pocket.name),
                      subtitle: Text(
                        'Saldo ${CurrencyFormatter.format(p.balance)}',
                      ),
                      onTap: () => Navigator.pop(ctx, (
                        id: p.pocket.id,
                        overwriteAll: overwriteAll,
                      )),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
    if (picked != null && mounted) {
      setState(() {
        for (final r in _rows) {
          if (!r.isPending || r.attachedTemplate != null) continue;
          if (picked.overwriteAll || r.pocketId == null) {
            r.pocketId = picked.id;
          }
        }
      });
    }
  }

  Future<void> _saveSelected(List<WalletWithBalance> wallets) async {
    final toSave = _rows.where((r) => r.isPending && r.selected).toList();
    if (toSave.isEmpty) return;
    if (wallets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Buat minimal 1 dompet terlebih dahulu')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final db = ref.read(appDatabaseProvider);
      var savedTxCount = 0;
      var savedTemplateCount = 0;

      for (final row in toSave) {
        final wId = row.walletId ?? _defaultWalletId ?? wallets.first.wallet.id;
        if (row.attachedTemplate != null) {
          await db.applyTransactionTemplate(
            templateId: row.attachedTemplate!.template.id,
            walletId: wId,
            occurredAt: row.occurredAt,
            merchantNameOverride:
                row.attachedTemplate!.template.merchantName == null
                ? row.merchantName
                : null,
          );
          savedTemplateCount++;
        } else {
          await db.saveTransactionWithMemory(
            type: row.type,
            amount: row.amount,
            walletId: wId,
            pocketId: row.pocketId,
            categoryId: row.categoryId,
            itemName: row.title,
            merchantName: row.merchantName,
            note: row.note,
            occurredAt: row.occurredAt,
          );
          savedTxCount++;
        }
        row.status = _ImportRowStatus.savedNormal;
        row.selected = false;
      }

      ref.read(transactionRevisionProvider.notifier).state++;
      AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);

      if (!mounted) return;
      final totalSaved = savedTxCount + savedTemplateCount;
      final hasRemainingPending = _rows.any((r) => r.isPending);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            savedTemplateCount > 0
                ? '$totalSaved baris tersimpan ($savedTemplateCount pakai Paket Transaksi)!'
                : '$totalSaved transaksi mutasi berhasil disimpan!',
          ),
        ),
      );
      if (!hasRemainingPending) {
        Navigator.of(context).pop(true);
      } else {
        setState(() {});
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final wallets =
        ref.watch(walletsWithBalancesProvider).valueOrNull ?? const [];
    final pockets = ref.watch(allActivePocketsProvider).valueOrNull ?? const [];
    final expenseCats =
        ref.watch(expenseCategoriesProvider).valueOrNull ?? const [];
    final incomeCats =
        ref.watch(incomeCategoriesProvider).valueOrNull ?? const [];
    final templates =
        ref.watch(transactionTemplatesProvider).valueOrNull ?? const [];
    final hasGemini = ref.watch(hasGeminiApiKeyProvider).valueOrNull ?? false;

    final tt = Theme.of(context).textTheme;
    final accent = AppColors.accent(context);
    final muted = AppColors.textMuted(context);

    final walletById = {for (final w in wallets) w.wallet.id: w.wallet.name};
    final pocketById = {for (final p in pockets) p.pocket.id: p.pocket.name};
    final catById = {
      for (final c in expenseCats) c.id: c.name,
      for (final c in incomeCats) c.id: c.name,
    };

    final pendingRows = _rows.where((r) => r.isPending).toList();
    final selectedRows = pendingRows.where((r) => r.selected).toList();
    final totalSelectedExpense = selectedRows
        .where((r) => r.type == 'expense')
        .fold<int>(
          0,
          (s, r) => s + (r.attachedTemplate?.totalAmount ?? r.amount),
        );
    final totalSelectedIncome = selectedRows
        .where((r) => r.type == 'income')
        .fold<int>(
          0,
          (s, r) => s + (r.attachedTemplate?.totalAmount ?? r.amount),
        );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Import Screenshot Mutasi'),
        actions: [
          if (_rows.isNotEmpty)
            IconButton(
              tooltip: 'Tambah screenshot lagi',
              icon: const Icon(Icons.add_photo_alternate_outlined),
              onPressed: _scanning
                  ? null
                  : () => _pickScreenshots(append: true),
            ),
        ],
      ),
      body: _scanning
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 16),
                    Text(
                      'Mendeteksi transaksi dari screenshot...',
                      style: tt.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Mengenali bank/e-wallet, nominal, tanggal, & menebak kategori otomatis.',
                      textAlign: TextAlign.center,
                      style: tt.bodySmall?.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
            )
          : _rows.isEmpty
          ? _buildLanding(context, hasGemini)
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 140),
              children: [
                // Ringkasan hasil scan + pilih ulang / ubah dompet default
                NeobankCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (_scannedImagePaths.isNotEmpty &&
                              File(_scannedImagePaths.last).existsSync())
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.file(
                                File(_scannedImagePaths.last),
                                width: 44,
                                height: 44,
                                fit: BoxFit.cover,
                              ),
                            )
                          else
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: AppColors.accentSoft(context),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                Icons.receipt_long_rounded,
                                color: accent,
                              ),
                            ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${_rows.length} transaksi terdeteksi',
                                  style: tt.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    NeobankStatusPill(
                                      label: _engineUsed == 'gemini_vision'
                                          ? 'AI Vision'
                                          : 'OCR Offline',
                                      showDot: true,
                                    ),
                                    if (_detectedBank != null)
                                      NeobankStatusPill(
                                        label: _detectedBank!,
                                        color: AppColors.transfer(context),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () => _pickScreenshots(append: false),
                            child: const Text('Ganti'),
                          ),
                        ],
                      ),
                      if (_fallbackNotice != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          _fallbackNotice!,
                          style: tt.bodySmall?.copyWith(color: muted),
                        ),
                      ],
                      if (wallets.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<int>(
                                key: ValueKey('stmt_def_w_$_defaultWalletId'),
                                initialValue:
                                    wallets.any(
                                      (w) => w.wallet.id == _defaultWalletId,
                                    )
                                    ? _defaultWalletId
                                    : wallets.first.wallet.id,
                                decoration: const InputDecoration(
                                  labelText: 'Dompet sumber default',
                                  isDense: true,
                                ),
                                items: [
                                  for (final wb in wallets)
                                    DropdownMenuItem(
                                      value: wb.wallet.id,
                                      child: Text(wb.wallet.name),
                                    ),
                                ],
                                onChanged: (v) {
                                  if (v == null) return;
                                  setState(() {
                                    _defaultWalletId = v;
                                    for (final r in _rows) {
                                      if (r.isPending) r.walletId = v;
                                    }
                                  });
                                },
                              ),
                            ),
                            if (pockets.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                onPressed: () =>
                                    _applyBulkPocketToUnassigned(pockets),
                                icon: const Icon(
                                  Icons.account_balance_wallet_outlined,
                                  size: 16,
                                ),
                                label: const Text('Pos Massal'),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Atur per Transaksi (${selectedRows.length}/${pendingRows.length} dipilih)',
                        style: tt.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (pendingRows.isNotEmpty)
                      TextButton(
                        onPressed: () {
                          final selectAll =
                              selectedRows.length < pendingRows.length;
                          setState(() {
                            for (final r in pendingRows) {
                              r.selected = selectAll;
                            }
                          });
                        },
                        child: Text(
                          selectedRows.length < pendingRows.length
                              ? 'Pilih semua'
                              : 'Batal semua',
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),

                // Daftar kartu transaksi independen
                for (final row in _rows) ...[
                  _buildRowCard(
                    context,
                    row: row,
                    wallets: wallets,
                    pockets: pockets,
                    expenseCats: expenseCats,
                    incomeCats: incomeCats,
                    templates: templates,
                    walletById: walletById,
                    pocketById: pocketById,
                    catById: catById,
                  ),
                  const SizedBox(height: 12),
                ],
              ],
            ),
      bottomNavigationBar: selectedRows.isNotEmpty
          ? SafeArea(
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                decoration: BoxDecoration(
                  color: AppColors.surface(context),
                  border: Border(
                    top: BorderSide(color: AppColors.border(context)),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${selectedRows.length} transaksi siap disimpan',
                          style: tt.bodySmall?.copyWith(color: muted),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (totalSelectedExpense > 0)
                              AmountText(
                                amount: totalSelectedExpense,
                                type: 'expense',
                                signed: true,
                                style: tt.labelLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            if (totalSelectedExpense > 0 &&
                                totalSelectedIncome > 0)
                              Text(' • ', style: tt.bodySmall),
                            if (totalSelectedIncome > 0)
                              AmountText(
                                amount: totalSelectedIncome,
                                type: 'income',
                                signed: true,
                                style: tt.labelLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _saving
                            ? null
                            : () => _saveSelected(wallets),
                        icon: _saving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.check_rounded),
                        label: Text(
                          _saving
                              ? 'Menyimpan...'
                              : 'Simpan ${selectedRows.length} Transaksi',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
    );
  }

  Widget _buildLanding(BuildContext context, bool hasGemini) {
    final tt = Theme.of(context).textTheme;
    final accent = AppColors.accent(context);
    final muted = AppColors.textMuted(context);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: [
        NeobankCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: AppColors.accentSoft(context),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.photo_filter_outlined,
                      size: 22,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Deteksi Mutasi m-Banking & E-Wallet',
                          style: tt.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        NeobankStatusPill(
                          label: hasGemini
                              ? 'AI Vision + OCR Offline'
                              : '100% Offline (ML Kit)',
                          showDot: true,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'Unggah 1 atau beberapa screenshot riwayat transaksi dari Livin\' by Mandiri, wondr by BNI, DANA, GoPay, BCA, OVO, ShopeePay, SeaBank, atau BRImo.',
                style: tt.bodySmall?.copyWith(color: muted, height: 1.45),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: const [
                  NeobankStatusPill(label: 'Pos & Kategori per Baris'),
                  NeobankStatusPill(label: 'Bisa Pecah Item'),
                  NeobankStatusPill(label: 'Bisa Pakai Paket'),
                  NeobankStatusPill(label: 'Anti Dobel Catat'),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: () => _pickScreenshots(append: false),
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('Pilih Screenshot Mutasi (Bisa Lebih dari 1)'),
          ),
        ),
      ],
    );
  }

  Widget _buildRowCard(
    BuildContext context, {
    required _StatementReviewRow row,
    required List<WalletWithBalance> wallets,
    required List<PocketWithBalance> pockets,
    required List<Category> expenseCats,
    required List<Category> incomeCats,
    required List<TransactionTemplateWithItems> templates,
    required Map<int, String> walletById,
    required Map<int, String> pocketById,
    required Map<int, String> catById,
  }) {
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);
    final accent = AppColors.accent(context);
    final cats = row.type == 'income' ? incomeCats : expenseCats;

    final matchedTemplate = row.isPending && row.attachedTemplate == null
        ? TemplateMatcher.findBestMatch(
            templates,
            amount: row.amount,
            merchantName: row.merchantName ?? row.title,
            type: row.type,
          )
        : null;

    final statusLabel = switch (row.status) {
      _ImportRowStatus.savedSplit => 'Dipecah & Tersimpan',
      _ImportRowStatus.savedTrust => 'Masuk Dana Titipan',
      _ImportRowStatus.savedNormal => 'Tersimpan',
      _ImportRowStatus.pending => null,
    };

    return NeobankCard(
      padding: const EdgeInsets.all(14),
      borderColor: !row.isPending
          ? accent.withValues(alpha: 0.35)
          : (row.selected ? accent.withValues(alpha: 0.25) : null),
      child: Opacity(
        opacity: row.isPending ? 1.0 : 0.65,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Baris atas: Checkbox + Nama + Nominal + Edit
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (row.isPending)
                  SizedBox(
                    width: 28,
                    height: 28,
                    child: Checkbox(
                      value: row.selected,
                      onChanged: (v) =>
                          setState(() => row.selected = v ?? false),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(right: 6, top: 2),
                    child: Icon(
                      Icons.check_circle_rounded,
                      size: 20,
                      color: accent,
                    ),
                  ),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tt.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          if (row.merchantName != null &&
                              row.merchantName!.toLowerCase() !=
                                  row.title.toLowerCase())
                            row.merchantName!,
                          AppDateUtils.formatShortDate(row.occurredAt),
                        ].join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tt.bodySmall?.copyWith(color: muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    AmountText(
                      amount: row.attachedTemplate?.totalAmount ?? row.amount,
                      type: row.type,
                      signed: true,
                      style: tt.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (row.isPending)
                      InkWell(
                        onTap: () =>
                            _editRowDialog(row, expenseCats, incomeCats),
                        child: Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            'Edit',
                            style: tt.labelSmall?.copyWith(color: accent),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),

            // Status / Peringatan duplikat / Badge auto-fill
            if (statusLabel != null ||
                row.isPossibleDuplicate ||
                row.autoFilledFromMemory) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  if (statusLabel != null)
                    NeobankStatusPill(label: statusLabel, showDot: true),
                  if (row.isPending && row.isPossibleDuplicate)
                    NeobankStatusPill(
                      label: 'Mungkin sudah tercatat (lewatkan?)',
                      color: AppColors.warning(context),
                    ),
                  if (row.isPending && row.autoFilledFromMemory)
                    NeobankStatusPill(
                      label: 'Tebakan otomatis dari riwayat',
                      color: accent,
                    ),
                ],
              ),
            ],

            if (row.isPending) ...[
              // Jika Paket Transaksi sudah terpasang pada baris ini
              if (row.attachedTemplate != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.accentSoft(context),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.layers_rounded, size: 16, color: accent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Paket: ${row.attachedTemplate!.template.name} (${row.attachedTemplate!.items.length} item)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tt.labelMedium?.copyWith(
                            color: accent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: () =>
                            setState(() => row.attachedTemplate = null),
                        child: Icon(
                          Icons.close_rounded,
                          size: 16,
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ] else ...[
                // Rekomendasi Paket jika cocok
                if (matchedTemplate != null) ...[
                  const SizedBox(height: 10),
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _pickTemplateForRow(
                      row,
                      wallets,
                      preselected: matchedTemplate,
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.accentSoft(context),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.layers_rounded, size: 15, color: accent),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Cocok Paket: ${matchedTemplate.template.name} (${CurrencyFormatter.format(matchedTemplate.totalAmount)})',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tt.labelSmall?.copyWith(
                                color: accent,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 16,
                            color: accent,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],

                // Pemilih independen per transaksi: Kategori, Pos Budget, & Dompet!
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _InlineSelectorPill(
                      icon: Icons.category_outlined,
                      label: catById[row.categoryId] ?? 'Pilih Kategori',
                      onTap: () => _pickCategoryForRow(row, cats),
                    ),
                    if (pockets.isNotEmpty)
                      _InlineSelectorPill(
                        icon: Icons.account_balance_wallet_outlined,
                        label: row.pocketId != null
                            ? (pocketById[row.pocketId] ?? 'Pos Budget')
                            : 'Saldo Bebas',
                        highlighted: row.pocketId != null,
                        onTap: () => _pickPocketForRow(row, pockets),
                      ),
                    if (wallets.length > 1)
                      _InlineSelectorPill(
                        icon: Icons.credit_card_outlined,
                        label: walletById[row.walletId] ?? 'Dompet',
                        onTap: () => _pickWalletForRow(row, wallets),
                      ),
                  ],
                ),
              ],

              // Aksi per transaksi: Pecah Item, Pakai Paket, Dana Titipan
              const SizedBox(height: 10),
              Divider(height: 1, color: AppColors.border(context)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _splitRow(row, wallets),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                    ),
                    icon: const Icon(Icons.call_split_rounded, size: 15),
                    label: const Text('Pecah Item'),
                  ),
                  if (templates.any((t) => t.template.type == row.type))
                    OutlinedButton.icon(
                      onPressed: () => _pickTemplateForRow(row, wallets),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                      ),
                      icon: const Icon(Icons.layers_outlined, size: 15),
                      label: Text(
                        row.attachedTemplate != null
                            ? 'Ganti Paket'
                            : 'Pakai Paket',
                      ),
                    ),
                  TextButton.icon(
                    onPressed: () => _sendRowToTrustFund(row, wallets),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                    ),
                    icon: const Icon(Icons.card_travel_rounded, size: 15),
                    label: const Text('Titipan'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _InlineSelectorPill extends StatelessWidget {
  const _InlineSelectorPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.highlighted = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accent(context);
    final fg = highlighted ? accent : AppColors.textPrimary(context);
    final bg = highlighted
        ? AppColors.accentSoft(context)
        : AppColors.surfaceSubtle(context);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: highlighted
                ? accent.withValues(alpha: 0.35)
                : AppColors.border(context),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 5),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 140),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: fg, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 2),
            Icon(Icons.keyboard_arrow_down_rounded, size: 15, color: fg),
          ],
        ),
      ),
    );
  }
}
