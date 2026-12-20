import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/services/notification_capture_service.dart';
import 'package:sakuin/core/services/qris_sync_service.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/haptics.dart';
import 'package:sakuin/core/utils/receipt_parser.dart';
import 'package:sakuin/core/widgets/amount_text.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/features/category/category_form_sheet.dart';
import 'package:sakuin/features/category/category_providers.dart';
import 'package:sakuin/features/debt/settle_debt_from_income_sheet.dart';
import 'package:sakuin/features/receipt/split_bill_screen.dart';
import 'package:sakuin/features/receipt/statement_import_screen.dart';
import 'package:sakuin/features/template/template_picker_sheet.dart';
import 'package:sakuin/features/template/template_providers.dart';
import 'package:sakuin/features/transaction/split_transaction_sheet.dart';
import 'package:sakuin/features/transaction/transaction_providers.dart';
import 'package:sakuin/features/trust/trust_form_sheet.dart';
import 'package:sakuin/features/wallet/income_allocation_sheet.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

class QrisInboxScreen extends ConsumerStatefulWidget {
  const QrisInboxScreen({super.key});

  @override
  ConsumerState<QrisInboxScreen> createState() => _QrisInboxScreenState();
}

class _QrisInboxScreenState extends ConsumerState<QrisInboxScreen> {
  final _emailCtrl = TextEditingController();
  final _appPassCtrl = TextEditingController();

  bool _loadingConfig = true;
  bool _connected = false;
  bool _autoSyncOnOpen = true;
  bool _autoSaveWithoutReview = false;
  int _lookbackDays = 14;
  int? _defaultWalletId;
  int? _ignoreOnOrBeforeDayKey;
  bool _obscurePass = true;
  bool _testingOrSaving = false;
  bool _syncing = false;
  bool _showSetupForm = false;

  @override
  void initState() {
    super.initState();
    _loadConfig();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref
          .read(notificationCaptureServiceProvider)
          .importCapturedNotifications();
      ref.invalidate(notificationCaptureStatusProvider);
    });
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _appPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadConfig() async {
    final cfg = await ref.read(qrisSyncServiceProvider).loadConfig();
    if (!mounted) return;
    setState(() {
      _emailCtrl.text = cfg.email;
      _appPassCtrl.text = cfg.appPassword;
      _connected = cfg.isConfigured;
      _autoSyncOnOpen = cfg.autoSyncOnOpen;
      _autoSaveWithoutReview = cfg.autoSaveWithoutReview;
      _lookbackDays = cfg.lookbackDays;
      _defaultWalletId = cfg.defaultWalletId;
      _ignoreOnOrBeforeDayKey = cfg.ignoreOnOrBeforeDayKey;
      _showSetupForm = !cfg.isConfigured;
      _loadingConfig = false;
    });
  }

  Future<void> _connectAndTest() async {
    final email = _emailCtrl.text.trim();
    final pass = _appPassCtrl.text.replaceAll(' ', '').trim();
    if (email.isEmpty || !email.contains('@')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Masukkan alamat email Gmail yang valid')),
      );
      return;
    }
    if (pass.length < 12) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Masukkan 16 huruf App Password Google (bukan password utama)',
          ),
        ),
      );
      return;
    }

    setState(() => _testingOrSaving = true);
    final svc = ref.read(qrisSyncServiceProvider);
    try {
      await svc.testConnection(email, pass);
      await svc.saveConfig(
        GmailQrisConfig(
          email: email,
          appPassword: pass,
          enabled: true,
          autoSyncOnOpen: _autoSyncOnOpen,
          autoSaveWithoutReview: _autoSaveWithoutReview,
          lookbackDays: _lookbackDays,
          defaultWalletId: _defaultWalletId,
          ignoreOnOrBeforeDayKey: _ignoreOnOrBeforeDayKey,
        ),
      );
      if (!mounted) return;
      setState(() {
        _connected = true;
        _showSetupForm = false;
        _testingOrSaving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Gmail terhubung! Mulai menyinkronkan email QRIS...'),
        ),
      );
      await _syncNow();
    } catch (e) {
      if (!mounted) return;
      setState(() => _testingOrSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _savePreferencesOnly() async {
    await ref
        .read(qrisSyncServiceProvider)
        .saveConfig(
          GmailQrisConfig(
            email: _emailCtrl.text.trim(),
            appPassword: _appPassCtrl.text.trim(),
            enabled: _connected,
            autoSyncOnOpen: _autoSyncOnOpen,
            autoSaveWithoutReview: _autoSaveWithoutReview,
            lookbackDays: _lookbackDays,
            defaultWalletId: _defaultWalletId,
            ignoreOnOrBeforeDayKey: _ignoreOnOrBeforeDayKey,
          ),
        );
  }

  Future<void> _pickIgnoreCutoffDate() async {
    final now = DateTime.now();
    final initial = _ignoreOnOrBeforeDayKey != null
        ? AppDateUtils.fromDayKey(_ignoreOnOrBeforeDayKey!)
        : now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isAfter(now) ? now : initial,
      firstDate: DateTime(2020),
      lastDate: now,
      helpText: 'Abaikan transaksi pada & sebelum tanggal ini',
    );
    if (picked == null || !mounted) return;

    final prevCutoff = _ignoreOnOrBeforeDayKey;
    final dayKey = AppDateUtils.toDayKey(picked);
    setState(() => _ignoreOnOrBeforeDayKey = dayKey);
    await _savePreferencesOnly();

    if (!mounted) return;
    final dateLabel = AppDateUtils.formatShortDate(picked);

    // Jika batas tanggal dimundurkan (mis. dari 26 Nov -> 25 Nov), pulihkan draft yang
    // sempat ter-dismiss di rentang setelah batas baru lalu sinkron ulang otomatis.
    if (prevCutoff != null && dayKey < prevCutoff) {
      final restored = await ref
          .read(qrisSyncServiceProvider)
          .restoreDismissedDraftsAfter(dayKey);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              restored > 0
                  ? 'Batas dimundurkan ke $dateLabel • $restored transaksi dipulihkan ke antrean'
                  : 'Batas dimundurkan ke $dateLabel • menyinkronkan ulang email...',
            ),
          ),
        );
      }
      if (_connected) {
        await _syncNow();
      }
      return;
    }

    final pending = ref.read(pendingQrisDraftsProvider).valueOrNull ?? const [];
    final affectedCount = pending.where((d) {
      final dt = DateTime.fromMillisecondsSinceEpoch(d.occurredAt).toLocal();
      return QrisSyncService.shouldIgnoreTransactionDate(dt, dayKey);
    }).length;

    if (affectedCount > 0) {
      final cleanNow = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Bersihkan antrean lama?'),
          content: Text(
            'Ada $affectedCount transaksi di antrean review dari tanggal $dateLabel dan sebelumnya. '
            'Hapus dari antrean sekarang?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Biarkan'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Bersihkan'),
            ),
          ],
        ),
      );
      if (cleanNow == true) {
        final removed = await ref
            .read(qrisSyncServiceProvider)
            .dismissPendingDraftsOnOrBefore(dayKey);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Batas diatur ($dateLabel) & $removed antrean lama dibersihkan',
              ),
            ),
          );
        }
        return;
      }
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Transaksi pada $dateLabel dan sebelumnya tidak akan diperiksa',
          ),
        ),
      );
    }
  }

  Future<void> _clearIgnoreCutoffDate() async {
    setState(() => _ignoreOnOrBeforeDayKey = null);
    await _savePreferencesOnly();
    final restored = await ref
        .read(qrisSyncServiceProvider)
        .restoreDismissedDraftsAfter(null);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            restored > 0
                ? 'Batas tanggal dihapus & $restored transaksi dipulihkan'
                : 'Batas tanggal sinkron dihapus',
          ),
        ),
      );
    }
    if (_connected) {
      await _syncNow();
    }
  }

  Future<void> _restoreDismissedNow() async {
    final restored = await ref
        .read(qrisSyncServiceProvider)
        .restoreDismissedDraftsAfter(_ignoreOnOrBeforeDayKey);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          restored > 0
              ? '$restored transaksi QRIS dipulihkan ke antrean review'
              : 'Tidak ada transaksi diabaikan yang cocok dengan batas tanggal saat ini',
        ),
      ),
    );
    if (_connected) {
      await _syncNow();
    }
  }

  Future<void> _syncNow() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    final notifAdded = await ref
        .read(notificationCaptureServiceProvider)
        .importCapturedNotifications();
    ref.invalidate(notificationCaptureStatusProvider);

    QrisSyncResult res = const QrisSyncResult();
    if (_connected) {
      res = await ref.read(qrisSyncServiceProvider).syncNow();
    }
    if (!mounted) return;
    setState(() => _syncing = false);

    if (res.error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal sinkron Gmail: ${res.error}')),
      );
      return;
    }
    final totalFound = res.newDrafts + res.autoSaved + notifAdded;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          totalFound == 0
              ? 'Tidak ada transaksi baru dari Gmail atau Notifikasi'
              : (res.autoSaved > 0
                    ? '${res.autoSaved} transaksi otomatis tersimpan'
                    : '${res.newDrafts + notifAdded} transaksi baru masuk antrean review'),
        ),
      ),
    );
  }

  MerchantMemoryData? _findMemoryForDraft(
    ImportedQrisDraft draft,
    List<MerchantMemoryData> memories,
  ) {
    final norm = AppDatabase.normalizeItemName(draft.merchantName);
    if (norm.isEmpty ||
        norm == 'pembayaran qris' ||
        norm.startsWith('transaksi ') ||
        norm.startsWith('dana masuk ')) {
      return null;
    }
    final txType = draft.txType == 'income' ? 'income' : 'expense';
    final typed = memories.where((m) => m.type == txType).toList();
    for (final m in typed) {
      if (m.merchantNormalized == norm) return m;
    }
    for (final m in typed) {
      if (m.merchantNormalized.length >= 3 &&
          (norm.contains(m.merchantNormalized) ||
              m.merchantNormalized.contains(norm))) {
        return m;
      }
    }
    return null;
  }

  Future<void> _quickConfirmWithMemory(
    ImportedQrisDraft draft,
    MerchantMemoryData mem,
    List<WalletWithBalance> wallets,
    List<PocketWithBalance> allPockets,
  ) async {
    if (wallets.isEmpty) return;
    final walletId =
        (mem.lastWalletId != null &&
            wallets.any((w) => w.wallet.id == mem.lastWalletId))
        ? mem.lastWalletId!
        : ((draft.suggestedWalletId != null &&
                  wallets.any((w) => w.wallet.id == draft.suggestedWalletId))
              ? draft.suggestedWalletId!
              : wallets.first.wallet.id);
    final pocketId =
        (mem.lastPocketId != null &&
            allPockets.any((p) => p.pocket.id == mem.lastPocketId))
        ? mem.lastPocketId
        : null;

    await ref
        .read(qrisSyncServiceProvider)
        .confirmDraftAsSingle(
          draft,
          walletId: walletId,
          categoryId: mem.lastCategoryId,
          pocketId: pocketId,
          itemName: mem.lastItemName ?? draft.merchantName,
          merchantName: mem.displayMerchant,
        );
    AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Tersimpan cepat: ${mem.lastItemName ?? mem.displayMerchant} (${CurrencyFormatter.format(draft.amount)})',
          ),
        ),
      );
    }
  }

  Future<void> _confirmSingleDialog(
    ImportedQrisDraft draft,
    List<WalletWithBalance> wallets,
    List<PocketWithBalance> allPockets,
    List<Category> typeCategories,
    MerchantMemoryData? matchedMemory,
  ) async {
    if (wallets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Buat minimal 1 dompet terlebih dahulu')),
      );
      return;
    }

    final isIncome = draft.txType == 'income';
    int walletId =
        (matchedMemory?.lastWalletId != null &&
            wallets.any((w) => w.wallet.id == matchedMemory!.lastWalletId))
        ? matchedMemory!.lastWalletId!
        : ((draft.suggestedWalletId != null &&
                  wallets.any((w) => w.wallet.id == draft.suggestedWalletId))
              ? draft.suggestedWalletId!
              : wallets.first.wallet.id);
    int? pocketId =
        (matchedMemory?.lastPocketId != null &&
            allPockets.any((p) => p.pocket.id == matchedMemory!.lastPocketId))
        ? matchedMemory!.lastPocketId
        : null;
    var modalCategories = List<Category>.from(typeCategories);
    int? categoryId =
        (matchedMemory?.lastCategoryId != null &&
            modalCategories.any((c) => c.id == matchedMemory!.lastCategoryId))
        ? matchedMemory!.lastCategoryId
        : (modalCategories.isNotEmpty ? modalCategories.first.id : null);
    bool splitIncomeAfter = isIncome && pocketId == null;

    final isGenericMerchant =
        draft.merchantName.trim().toLowerCase() == 'pembayaran qris' ||
        draft.merchantName.trim().toLowerCase().startsWith('transaksi ') ||
        draft.merchantName.trim().toLowerCase().startsWith('dana masuk ');
    final itemCtrl = TextEditingController(
      text: matchedMemory?.lastItemName?.trim().isNotEmpty == true
          ? matchedMemory!.lastItemName!
          : (isGenericMerchant ? '' : draft.merchantName),
    );
    final merchantCtrl = TextEditingController(
      text:
          matchedMemory?.displayMerchant ??
          (isGenericMerchant ? '' : draft.merchantName),
    );
    final itemHistory = await ref
        .read(appDatabaseProvider)
        .searchItemMemory('', type: isIncome ? 'income' : 'expense', limit: 30);
    if (!mounted) {
      itemCtrl.dispose();
      merchantCtrl.dispose();
      return;
    }

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final walletPockets = allPockets;
          if (pocketId != null &&
              !walletPockets.any((p) => p.pocket.id == pocketId)) {
            pocketId = null;
          }

          final q = itemCtrl.text.trim().toLowerCase();
          final suggestions = q.isEmpty
              ? itemHistory.take(6).toList()
              : itemHistory
                    .where(
                      (m) =>
                          m.displayName.toLowerCase().contains(q) &&
                          m.displayName.toLowerCase() != q,
                    )
                    .take(6)
                    .toList();

          return SingleChildScrollView(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NeobankSheetHeader(
                  title: isIncome
                      ? 'Simpan Pemasukan Notifikasi'
                      : 'Simpan Pengeluaran QRIS',
                  subtitle: '${draft.merchantName} • ${draft.bankName}',
                  showDivider: true,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      NeobankCard(
                        color: AppColors.surfaceSubtle(ctx),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        radius: 16,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Nominal',
                              style: Theme.of(ctx).textTheme.bodySmall
                                  ?.copyWith(color: AppColors.textMuted(ctx)),
                            ),
                            AmountText(
                              amount: draft.amount,
                              type: isIncome ? 'income' : 'expense',
                              signed: isIncome,
                              style: Theme.of(ctx).textTheme.titleLarge,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: itemCtrl,
                        textCapitalization: TextCapitalization.sentences,
                        onChanged: (_) => setModalState(() {}),
                        decoration: InputDecoration(
                          labelText: 'Nama item / transaksi',
                          hintText: isIncome
                              ? 'Contoh: Gaji, Transfer teman, Reimburse'
                              : 'Contoh: Kopi susu, Makan siang, Parkir',
                          prefixIcon: const Icon(Icons.edit_note_rounded),
                          suffixIcon: itemCtrl.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear_rounded),
                                  onPressed: () => setModalState(() {
                                    itemCtrl.clear();
                                  }),
                                )
                              : null,
                        ),
                      ),
                      if (suggestions.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        SizedBox(
                          height: 36,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: suggestions.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 6),
                            itemBuilder: (_, idx) {
                              final item = suggestions[idx];
                              return ActionChip(
                                visualDensity: VisualDensity.compact,
                                label: Text(
                                  item.lastAmount > 0
                                      ? '${item.displayName} • ${CurrencyFormatter.formatCompact(item.lastAmount)}'
                                      : item.displayName,
                                  style: Theme.of(ctx).textTheme.labelSmall,
                                ),
                                onPressed: () => setModalState(() {
                                  itemCtrl.text = item.displayName;
                                  itemCtrl.selection = TextSelection.collapsed(
                                    offset: item.displayName.length,
                                  );
                                  if (item.lastMerchantName != null &&
                                      item.lastMerchantName!
                                          .trim()
                                          .isNotEmpty &&
                                      merchantCtrl.text.trim().isEmpty) {
                                    merchantCtrl.text = item.lastMerchantName!
                                        .trim();
                                  }
                                  if (item.lastCategoryId != null &&
                                      modalCategories.any(
                                        (c) => c.id == item.lastCategoryId,
                                      )) {
                                    categoryId = item.lastCategoryId;
                                  }
                                  if (item.lastPocketId != null &&
                                      walletPockets.any(
                                        (p) => p.pocket.id == item.lastPocketId,
                                      )) {
                                    pocketId = item.lastPocketId;
                                  }
                                }),
                              );
                            },
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextField(
                        controller: merchantCtrl,
                        textCapitalization: TextCapitalization.words,
                        decoration: InputDecoration(
                          labelText: isIncome
                              ? 'Pengirim / sumber (opsional)'
                              : 'Nama merchant / toko (diingat otomatis)',
                          hintText: isIncome
                              ? 'Contoh: Nama pengirim'
                              : 'Contoh: Kopi Kenangan, Indomaret',
                          prefixIcon: const Icon(Icons.storefront_rounded),
                        ),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<int>(
                        initialValue: walletId,
                        decoration: const InputDecoration(
                          labelText: 'Dompet / Saku',
                        ),
                        items: [
                          for (final wb in wallets)
                            DropdownMenuItem(
                              value: wb.wallet.id,
                              child: Text(wb.wallet.name),
                            ),
                        ],
                        onChanged: (v) => setModalState(() {
                          if (v != null) {
                            walletId = v;
                            pocketId = null;
                          }
                        }),
                      ),
                      if (walletPockets.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<int?>(
                          initialValue: pocketId,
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
                          onChanged: (v) => setModalState(() {
                            pocketId = v;
                            if (v != null) splitIncomeAfter = false;
                          }),
                        ),
                        if (isIncome && pocketId == null)
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: const Text(
                              'Bagi pemasukan per persentase (%) ke pos budget',
                            ),
                            value: splitIncomeAfter,
                            onChanged: (v) => setModalState(
                              () => splitIncomeAfter = v ?? false,
                            ),
                          ),
                      ],
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<int?>(
                              key: ValueKey(
                                'qris_cat_${modalCategories.length}_$categoryId',
                              ),
                              initialValue:
                                  modalCategories.any((c) => c.id == categoryId)
                                  ? categoryId
                                  : (modalCategories.isNotEmpty
                                        ? modalCategories.first.id
                                        : null),
                              decoration: const InputDecoration(
                                labelText: 'Kategori',
                              ),
                              items: [
                                for (final c in modalCategories)
                                  DropdownMenuItem<int?>(
                                    value: c.id,
                                    child: Text(c.name),
                                  ),
                              ],
                              onChanged: (v) =>
                                  setModalState(() => categoryId = v),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton.filledTonal(
                            tooltip: 'Tambah kategori',
                            icon: const Icon(Icons.add_rounded),
                            onPressed: () async {
                              final newId = await showCategoryFormSheet(
                                ctx,
                                initialType: isIncome ? 'income' : 'expense',
                              );
                              if (newId == null) return;
                              final refreshed = await ref
                                  .read(appDatabaseProvider)
                                  .getCategoriesByRecentUsage(
                                    isIncome ? 'income' : 'expense',
                                  );
                              setModalState(() {
                                modalCategories = refreshed;
                                if (modalCategories.any((c) => c.id == newId)) {
                                  categoryId = newId;
                                }
                              });
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: () => Navigator.pop(ctx, true),
                          icon: const Icon(Icons.check_rounded),
                          label: Text(
                            isIncome
                                ? 'Simpan Pemasukan'
                                : 'Simpan Pengeluaran',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );

    final chosenItemName = itemCtrl.text.trim();
    final chosenMerchant = merchantCtrl.text.trim();
    itemCtrl.dispose();
    merchantCtrl.dispose();

    if (confirmed == true) {
      await ref
          .read(qrisSyncServiceProvider)
          .confirmDraftAsSingle(
            draft,
            walletId: walletId,
            categoryId: categoryId,
            pocketId: pocketId,
            itemName: chosenItemName.isEmpty ? null : chosenItemName,
            merchantName: chosenMerchant.isEmpty ? null : chosenMerchant,
          );
      AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);

      if (mounted && isIncome && pocketId == null && splitIncomeAfter) {
        final walletPockets = allPockets;
        if (walletPockets.isNotEmpty) {
          final walletName =
              wallets
                  .where((w) => w.wallet.id == walletId)
                  .firstOrNull
                  ?.wallet
                  .name ??
              'Saku';
          await showIncomePercentageAllocationSheet(
            context,
            walletId: walletId,
            walletName: walletName,
            incomeAmount: draft.amount,
            pockets: walletPockets,
            incomeTitle: chosenItemName.isEmpty
                ? draft.merchantName
                : chosenItemName,
          );
        }
      }
    }
  }

  Future<void> _applyTemplateToDraft(
    ImportedQrisDraft draft,
    List<WalletWithBalance> wallets, {
    TransactionTemplateWithItems? preselectedTemplate,
  }) async {
    if (wallets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Buat minimal 1 dompet terlebih dahulu')),
      );
      return;
    }

    final chosen =
        preselectedTemplate ??
        await showTemplatePickerSheet(
          context,
          filterType: draft.txType,
          targetAmount: draft.amount,
          merchantHint: draft.merchantName,
          title: 'Pakai Paket untuk Transaksi Ini',
          subtitle:
              '${draft.merchantName} • ${CurrencyFormatter.format(draft.amount)}',
        );
    if (chosen == null || !mounted) return;

    int walletId =
        (draft.suggestedWalletId != null &&
            wallets.any((w) => w.wallet.id == draft.suggestedWalletId))
        ? draft.suggestedWalletId!
        : ((chosen.template.defaultWalletId != null &&
                  wallets.any(
                    (w) => w.wallet.id == chosen.template.defaultWalletId,
                  ))
              ? chosen.template.defaultWalletId!
              : wallets.first.wallet.id);

    final draftDate = DateTime.fromMillisecondsSinceEpoch(draft.occurredAt)
        .toLocal();
    final isExactTotal = chosen.totalAmount == draft.amount;

    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NeobankSheetHeader(
              title: 'Pakai Paket "${chosen.template.name}"',
              subtitle:
                  '${chosen.items.length} item (${chosen.totalQuantity} qty) • Total ${CurrencyFormatter.format(chosen.totalAmount)}',
              showDivider: true,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!isExactTotal) ...[
                    NeobankCard(
                      color: AppColors.warningContainer(ctx),
                      borderColor: AppColors.warning(ctx)
                          .withValues(alpha: 0.3),
                      padding: const EdgeInsets.all(12),
                      radius: 14,
                      child: Text(
                        'Nominal notifikasi/QRIS ${CurrencyFormatter.format(draft.amount)} berbeda dengan total paket ${CurrencyFormatter.format(chosen.totalAmount)}. Disarankan ketuk "Sesuaikan Item" agar pas.',
                        style: Theme.of(ctx).textTheme.bodySmall
                            ?.copyWith(color: AppColors.textPrimary(ctx)),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  NeobankCard(
                    color: AppColors.surfaceSubtle(ctx),
                    padding: const EdgeInsets.all(14),
                    radius: 16,
                    child: Column(
                      children: [
                        for (final it in chosen.items)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    it.quantity > 1
                                        ? '• ${it.quantity}x ${it.itemName}'
                                        : '• ${it.itemName}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  CurrencyFormatter.format(it.amount),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<int>(
                    initialValue: walletId,
                    decoration: const InputDecoration(
                      labelText: 'Dompet / Saku',
                    ),
                    items: [
                      for (final wb in wallets)
                        DropdownMenuItem(
                          value: wb.wallet.id,
                          child: Text(wb.wallet.name),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setModalState(() => walletId = v);
                    },
                  ),
                  const SizedBox(height: 18),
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
                          label: const Text('Simpan'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    if (action == null || !mounted) return;

    if (action == 'customize') {
      await ref
          .read(templateActionsProvider)
          .markTemplateUsed(chosen.template.id);
      if (!mounted) return;
      final saved = await showSplitNewTransactionSheet(
        context,
        totalAmount: draft.amount,
        walletId: walletId,
        occurredAt: draftDate,
        merchantName: draft.merchantName,
        externalRef: draft.emailUid,
        type: draft.txType,
        initialTemplate: chosen,
      );
      if (saved == true) {
        await ref.read(qrisSyncServiceProvider).markDraftConfirmed(draft.id);
      }
      return;
    }

    final lowerMerchant = draft.merchantName.trim().toLowerCase();
    final isGeneric =
        lowerMerchant == 'pembayaran qris' ||
        lowerMerchant.startsWith('transaksi ') ||
        lowerMerchant.startsWith('dana masuk ');
    await ref
        .read(templateActionsProvider)
        .applyTemplate(
          templateId: chosen.template.id,
          walletId: walletId,
          occurredAt: draftDate,
          externalRef: draft.emailUid,
          merchantNameOverride:
              (chosen.template.merchantName == null && !isGeneric)
              ? draft.merchantName
              : null,
        );
    await ref.read(qrisSyncServiceProvider).markDraftConfirmed(draft.id);
    AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Paket "${chosen.template.name}" (${chosen.items.length} item) tersimpan!',
          ),
        ),
      );
    }
  }

  Future<void> _splitDraft(
    ImportedQrisDraft draft,
    List<WalletWithBalance> wallets,
  ) async {
    if (wallets.isEmpty) return;
    final walletId =
        (draft.suggestedWalletId != null &&
            wallets.any((w) => w.wallet.id == draft.suggestedWalletId))
        ? draft.suggestedWalletId!
        : wallets.first.wallet.id;

    final saved = await showSplitNewTransactionSheet(
      context,
      totalAmount: draft.amount,
      walletId: walletId,
      occurredAt: DateTime.fromMillisecondsSinceEpoch(draft.occurredAt)
          .toLocal(),
      merchantName: draft.merchantName,
      externalRef: draft.emailUid,
    );
    if (saved == true) {
      await ref.read(qrisSyncServiceProvider).markDraftConfirmed(draft.id);
    }
  }

  Future<void> _settleDebtFromDraft(
    ImportedQrisDraft draft,
    List<WalletWithBalance> wallets,
  ) async {
    if (wallets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Buat minimal 1 dompet terlebih dahulu')),
      );
      return;
    }
    final walletId =
        (draft.suggestedWalletId != null &&
            wallets.any((w) => w.wallet.id == draft.suggestedWalletId))
        ? draft.suggestedWalletId!
        : wallets.first.wallet.id;

    final result = await showSettleDebtFromIncomeSheet(
      context,
      incomingAmount: draft.amount,
      initialWalletId: walletId,
      occurredAt: DateTime.fromMillisecondsSinceEpoch(draft.occurredAt)
          .toLocal(),
      senderHint: draft.merchantName,
      bankName: draft.bankName,
      externalRef: draft.emailUid,
    );
    if (result != null) {
      await ref.read(qrisSyncServiceProvider).markDraftConfirmed(draft.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result.excessRecordedAsIncome > 0
                  ? '${result.settledCount} piutang dibayar (${CurrencyFormatter.format(result.totalAllocatedToDebts)}) + sisa ${CurrencyFormatter.format(result.excessRecordedAsIncome)} masuk pemasukan'
                  : '${result.settledCount} piutang dibayar sebesar ${CurrencyFormatter.format(result.totalAllocatedToDebts)}',
            ),
          ),
        );
      }
    }
  }

  Future<void> _splitBillDraft(
    ImportedQrisDraft draft,
    List<WalletWithBalance> wallets,
  ) async {
    final walletId =
        (draft.suggestedWalletId != null &&
            wallets.any((w) => w.wallet.id == draft.suggestedWalletId))
        ? draft.suggestedWalletId
        : (wallets.isNotEmpty ? wallets.first.wallet.id : null);

    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => SplitBillScreen(
          merchantName: draft.merchantName,
          occurredAt: DateTime.fromMillisecondsSinceEpoch(draft.occurredAt)
              .toLocal(),
          initialItems: [
            ParsedReceiptItem(
              name: draft.merchantName,
              totalPrice: draft.amount,
            ),
          ],
          initialWalletId: walletId,
          expectedTotal: draft.amount,
        ),
      ),
    );
    if (saved == true) {
      await ref.read(qrisSyncServiceProvider).markDraftConfirmed(draft.id);
    }
  }

  Future<void> _recordDraftToTrustFund(
    ImportedQrisDraft draft,
    List<WalletWithBalance> wallets,
  ) async {
    if (wallets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Buat minimal 1 dompet terlebih dahulu')),
      );
      return;
    }
    final isIncome = draft.txType == 'income';
    final walletId =
        (draft.suggestedWalletId != null &&
            wallets.any((w) => w.wallet.id == draft.suggestedWalletId))
        ? draft.suggestedWalletId!
        : wallets.first.wallet.id;
    final lowerMerchant = draft.merchantName.trim().toLowerCase();
    final isGeneric =
        lowerMerchant == 'pembayaran qris' ||
        lowerMerchant.startsWith('transaksi ') ||
        lowerMerchant.startsWith('dana masuk ');

    final saved = await showRecordToTrustFundSheet(
      context,
      initialEntryType: isIncome ? 'deposit' : 'spend',
      initialAmount: draft.amount,
      initialWalletId: walletId,
      initialTitle: isGeneric ? null : draft.merchantName,
      initialMerchantName: isIncome || isGeneric ? null : draft.merchantName,
      initialNote: draft.bankName,
      externalRef: 'qris:${draft.emailUid}',
      initialOccurredAt: DateTime.fromMillisecondsSinceEpoch(draft.occurredAt)
          .toLocal(),
    );
    if (saved == true) {
      await ref.read(qrisSyncServiceProvider).markDraftConfirmed(draft.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isIncome
                  ? 'Dana masuk ${CurrencyFormatter.format(draft.amount)} dicatat ke Dana Titipan'
                  : 'Pemakaian ${CurrencyFormatter.format(draft.amount)} dicatat ke Dana Titipan',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final draftsAsync = ref.watch(pendingQrisDraftsProvider);
    final notifStatus = ref
        .watch(notificationCaptureStatusProvider)
        .valueOrNull;
    final wallets =
        ref.watch(walletsWithBalancesProvider).valueOrNull ?? const [];
    final allPockets =
        ref.watch(allActivePocketsProvider).valueOrNull ?? const [];
    final expenseCats =
        ref.watch(expenseCategoriesProvider).valueOrNull ?? const [];
    final incomeCats =
        ref.watch(incomeCategoriesProvider).valueOrNull ?? const [];
    final merchantMemories =
        ref.watch(merchantMemoryListProvider).valueOrNull ?? const [];
    final templates =
        ref.watch(transactionTemplatesProvider).valueOrNull ?? const [];

    final tt = Theme.of(context).textTheme;
    final accent = AppColors.accent(context);
    final muted = AppColors.textMuted(context);
    final notifActive = notifStatus?.isActive ?? false;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Auto-Catat (Gmail & Notif)'),
        actions: [
          if (_connected)
            IconButton(
              tooltip: 'Pulihkan antrean yang sempat dibersihkan/diabaikan',
              icon: const Icon(Icons.restore_rounded),
              onPressed: _syncing ? null : _restoreDismissedNow,
            ),
          if (_connected)
            IconButton(
              tooltip: 'Sinkron email sekarang',
              icon: _syncing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync_rounded),
              onPressed: _syncing ? null : _syncNow,
            ),
          if (_connected)
            IconButton(
              tooltip: 'Pengaturan Gmail',
              icon: Icon(
                _showSetupForm
                    ? Icons.expand_less_rounded
                    : Icons.settings_outlined,
              ),
              onPressed: () => setState(() => _showSetupForm = !_showSetupForm),
            ),
        ],
      ),
      body: _loadingConfig
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _syncNow,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
                children: [
                  const NeobankSectionHeader(
                    title: 'Sumber Otomatis',
                    padding: EdgeInsets.fromLTRB(4, 8, 4, 12),
                  ),
                  NeobankCard(
                    padding: const EdgeInsets.all(14),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const StatementImportScreen(),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: AppColors.accentSoft(context),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.photo_filter_outlined,
                            size: 20,
                            color: accent,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Import Screenshot Mutasi',
                                style: tt.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Scan riwayat Livin\', wondr, DANA, GoPay, BCA, dll. sekaligus',
                                style: tt.bodySmall?.copyWith(color: muted),
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded, color: muted),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Status Auto-Catat dari Notifikasi HP (100% Lokal, Opsional)
                  NeobankCard(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    borderColor: notifActive
                        ? accent.withValues(
                            alpha: AppColors.isDark(context) ? 0.35 : 0.25,
                          )
                        : null,
                    child: Column(
                      children: [
                        SwitchListTile(
                          secondary: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: notifActive
                                  ? AppColors.accentSoft(context)
                                  : AppColors.surfaceSubtle(context),
                              borderRadius: BorderRadius.circular(11),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.notifications_active_outlined,
                              size: 19,
                              color: notifActive ? accent : muted,
                            ),
                          ),
                          title: Row(
                            children: [
                              const Flexible(
                                child: Text('Notifikasi HP (Lokal)'),
                              ),
                              if (notifActive) ...[
                                const SizedBox(width: 8),
                                const NeobankStatusPill(
                                  label: 'Aktif',
                                  showDot: true,
                                ),
                              ],
                            ],
                          ),
                          subtitle: Text(
                            notifActive
                                ? 'Menangkap notifikasi bank & e-wallet secara lokal (GoPay, BCA, Mandiri, DANA, OVO, SeaBank, dll.)'
                                : (notifStatus?.enabledInApp == true &&
                                          !(notifStatus?.osPermissionGranted ??
                                              false)
                                      ? 'Izin Akses Notifikasi Android belum diaktifkan'
                                      : 'Opsional (100% lokal di HP) — tangkap transaksi yang tidak mengirim email'),
                          ),
                          value: notifStatus?.enabledInApp ?? false,
                          onChanged: (v) async {
                            final svc = ref.read(
                              notificationCaptureServiceProvider,
                            );
                            await svc.setEnabled(v);
                            ref.invalidate(notificationCaptureStatusProvider);
                            if (v) {
                              final granted = await svc.isOsPermissionGranted();
                              if (!granted && context.mounted) {
                                await svc.openOsListenerSettings();
                              }
                            }
                          },
                        ),
                        if (notifStatus?.isActive == true) ...[
                          Divider(
                            height: 1,
                            indent: 16,
                            endIndent: 16,
                            color: AppColors.border(context),
                          ),
                          SwitchListTile(
                            dense: true,
                            title: const Text(
                              'Tangkap juga notifikasi dana masuk',
                            ),
                            subtitle: const Text(
                              'Transfer masuk & top up ikut masuk antrean review sebagai pemasukan',
                            ),
                            value: notifStatus?.captureIncome ?? true,
                            onChanged: (v) async {
                              await ref
                                  .read(notificationCaptureServiceProvider)
                                  .setCaptureIncomeEnabled(v);
                              ref.invalidate(notificationCaptureStatusProvider);
                            },
                          ),
                        ],
                        if (notifStatus?.enabledInApp == true &&
                            !(notifStatus?.osPermissionGranted ?? false))
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                NeobankCard(
                                  color: AppColors.surfaceSubtle(context),
                                  padding: const EdgeInsets.all(12),
                                  radius: 12,
                                  child: Text(
                                    'Jika muncul "Restricted setting" (Android 13+/Xiaomi): buka Info Aplikasi dulu → ketuk titik 3 (⋮) kanan atas atau gulir paling bawah → aktifkan "Izinkan setelan terbatas / Allow restricted settings", baru aktifkan Akses Notifikasi.',
                                    style: tt.bodySmall?.copyWith(color: muted),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                OutlinedButton.icon(
                                  onPressed: () async {
                                    await ref
                                        .read(
                                          notificationCaptureServiceProvider,
                                        )
                                        .openAppInfoSettings();
                                  },
                                  icon: const Icon(
                                    Icons.admin_panel_settings_outlined,
                                    size: 18,
                                  ),
                                  label: const Text(
                                    '1. Buka Info Aplikasi (Setelan Terbatas)',
                                  ),
                                ),
                                const SizedBox(height: 8),
                                FilledButton.tonalIcon(
                                  onPressed: () async {
                                    await ref
                                        .read(
                                          notificationCaptureServiceProvider,
                                        )
                                        .openOsListenerSettings();
                                    ref.invalidate(
                                      notificationCaptureStatusProvider,
                                    );
                                  },
                                  icon: const Icon(
                                    Icons.settings_applications_outlined,
                                    size: 18,
                                  ),
                                  label: const Text(
                                    '2. Buka Izin Akses Notifikasi Android',
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Status Koneksi Gmail & Batas Tanggal
                  NeobankGroupedCard(
                    children: [
                      ListTile(
                        leading: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: _connected
                                ? AppColors.accentSoft(context)
                                : AppColors.surfaceSubtle(context),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            _connected
                                ? Icons.mark_email_read_outlined
                                : Icons.mail_outline_rounded,
                            size: 19,
                            color: _connected ? accent : muted,
                          ),
                        ),
                        title: Row(
                          children: [
                            Flexible(
                              child: Text(
                                _connected
                                    ? 'Gmail Terhubung'
                                    : 'Hubungkan Gmail (IMAP)',
                              ),
                            ),
                            if (_connected) ...[
                              const SizedBox(width: 8),
                              const NeobankStatusPill(
                                label: 'Aktif',
                                showDot: true,
                              ),
                            ],
                          ],
                        ),
                        subtitle: Text(
                          _connected ? '${_emailCtrl.text} • Mode read-only' : 'Deteksi email QRIS Mandiri, BCA, BRI, GoPay, DANA, dll.',
                        ),
                        trailing: _connected
                            ? FilledButton.tonal(
                                onPressed: _syncing ? null : _syncNow,
                                child: const Text('Sinkron'),
                              )
                            : null,
                      ),
                      ListTile(
                        leading: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: _ignoreOnOrBeforeDayKey != null
                                ? AppColors.accentSoft(context)
                                : AppColors.surfaceSubtle(context),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.event_busy_rounded,
                            size: 19,
                            color: _ignoreOnOrBeforeDayKey != null
                                ? accent
                                : muted,
                          ),
                        ),
                        title: const Text('Batas Tanggal Sinkron'),
                        subtitle: Text(
                          _ignoreOnOrBeforeDayKey != null
                              ? 'Abaikan transaksi pada ${AppDateUtils.formatShortDate(AppDateUtils.fromDayKey(_ignoreOnOrBeforeDayKey!))} & sebelumnya'
                              : 'Semua email dalam $_lookbackDays hari terakhir diperiksa',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_ignoreOnOrBeforeDayKey != null)
                              IconButton(
                                tooltip: 'Hapus batas tanggal',
                                icon: const Icon(Icons.close_rounded, size: 19),
                                onPressed: _clearIgnoreCutoffDate,
                              ),
                            TextButton(
                              onPressed: _pickIgnoreCutoffDate,
                              child: Text(
                                _ignoreOnOrBeforeDayKey != null
                                    ? 'Ubah'
                                    : 'Pilih',
                              ),
                            ),
                          ],
                        ),
                        onTap: _pickIgnoreCutoffDate,
                      ),
                    ],
                  ),

                  // Form Setup & Pengaturan Gmail
                  if (_showSetupForm) ...[
                    const SizedBox(height: 14),
                    NeobankCard(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Cara Buat App Password Google (1 Menit)',
                            style: tt.titleSmall?.copyWith(color: accent),
                          ),
                          const SizedBox(height: 8),
                          NeobankCard(
                            color: AppColors.surfaceSubtle(context),
                            padding: const EdgeInsets.all(12),
                            radius: 14,
                            child: Text(
                              '1. Aktifkan Verifikasi 2 Langkah di myaccount.google.com/security\n'
                              '2. Cari menu "Sandi Aplikasi / App Passwords" lalu buat nama "Sakuin"\n'
                              '3. Salin 16 huruf sandi dan tempel di bawah (tersimpan terenkripsi lokal di HP-mu)',
                              style: tt.bodySmall?.copyWith(color: muted),
                            ),
                          ),
                          const SizedBox(height: 16),
                          TextField(
                            controller: _emailCtrl,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                              labelText: 'Alamat Email Gmail',
                              hintText: 'nama@gmail.com',
                              prefixIcon: Icon(Icons.alternate_email_rounded),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _appPassCtrl,
                            obscureText: _obscurePass,
                            decoration: InputDecoration(
                              labelText: 'App Password (16 huruf)',
                              hintText: 'xxxx xxxx xxxx xxxx',
                              prefixIcon: const Icon(Icons.key_rounded),
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _obscurePass
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                                onPressed: () => setState(
                                  () => _obscurePass = !_obscurePass,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (wallets.isNotEmpty) ...[
                            DropdownButtonFormField<int?>(
                              initialValue:
                                  wallets.any(
                                    (w) => w.wallet.id == _defaultWalletId,
                                  )
                                  ? _defaultWalletId
                                  : null,
                              decoration: const InputDecoration(
                                labelText: 'Dompet cadangan (jika nama bank tak cocok)',
                              ),
                              items: [
                                const DropdownMenuItem<int?>(
                                  value: null,
                                  child: Text('Otomatis (dompet pertama)'),
                                ),
                                for (final wb in wallets)
                                  DropdownMenuItem<int?>(
                                    value: wb.wallet.id,
                                    child: Text(wb.wallet.name),
                                  ),
                              ],
                              onChanged: (v) {
                                setState(() => _defaultWalletId = v);
                                if (_connected) _savePreferencesOnly();
                              },
                            ),
                            const SizedBox(height: 12),
                          ],
                          DropdownButtonFormField<int>(
                            initialValue: _lookbackDays,
                            decoration: const InputDecoration(
                              labelText: 'Rentang scan email',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 7,
                                child: Text('7 hari terakhir'),
                              ),
                              DropdownMenuItem(
                                value: 14,
                                child: Text('14 hari terakhir'),
                              ),
                              DropdownMenuItem(
                                value: 30,
                                child: Text('30 hari terakhir'),
                              ),
                            ],
                            onChanged: (v) {
                              if (v != null) {
                                setState(() => _lookbackDays = v);
                                if (_connected) _savePreferencesOnly();
                              }
                            },
                          ),
                          const SizedBox(height: 8),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Sinkron otomatis saat aplikasi dibuka',
                            ),
                            value: _autoSyncOnOpen,
                            onChanged: (v) {
                              setState(() => _autoSyncOnOpen = v);
                              if (_connected) _savePreferencesOnly();
                            },
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Langsung simpan tanpa antrean review',
                            ),
                            subtitle: const Text(
                              'Jika mati (disarankan), transaksi QRIS masuk antrean Review agar bisa langsung dipecah itemnya',
                            ),
                            value: _autoSaveWithoutReview,
                            onChanged: (v) {
                              setState(() => _autoSaveWithoutReview = v);
                              if (_connected) _savePreferencesOnly();
                            },
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              if (_connected) ...[
                                OutlinedButton(
                                  onPressed: () async {
                                    await ref
                                        .read(qrisSyncServiceProvider)
                                        .disconnect();
                                    if (!mounted) return;
                                    setState(() {
                                      _connected = false;
                                      _appPassCtrl.clear();
                                    });
                                  },
                                  child: const Text('Putuskan'),
                                ),
                                const SizedBox(width: 10),
                              ],
                              Expanded(
                                child: FilledButton.icon(
                                  onPressed: _testingOrSaving
                                      ? null
                                      : _connectAndTest,
                                  icon: _testingOrSaving
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.link_rounded),
                                  label: Text(
                                    _connected
                                        ? 'Simpan & Tes Koneksi'
                                        : 'Tes & Hubungkan Gmail',
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],

                  // Daftar Antrean Review QRIS
                  draftsAsync.when(
                    loading: () => const Padding(
                      padding: EdgeInsets.only(top: 32),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                    error: (e, _) => Padding(
                      padding: const EdgeInsets.only(top: 24),
                      child: Text('Gagal memuat antrean: $e'),
                    ),
                    data: (drafts) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          NeobankSectionHeader(
                            title: 'Antrean Review',
                            trailing: NeobankStatusPill(
                              label: '${drafts.length} transaksi',
                              showDot: drafts.isNotEmpty,
                              color: drafts.isNotEmpty ? accent : muted,
                              backgroundColor: drafts.isNotEmpty
                                  ? null
                                  : AppColors.surfaceSubtle(context),
                            ),
                          ),
                          if (drafts.isEmpty)
                            NeobankCard(
                              padding: const EdgeInsets.all(28),
                              child: Column(
                                children: [
                                  Container(
                                    width: 48,
                                    height: 48,
                                    decoration: BoxDecoration(
                                      color: AppColors.surfaceSubtle(context),
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    alignment: Alignment.center,
                                    child: Icon(
                                      Icons.inbox_outlined,
                                      size: 24,
                                      color: muted,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    _connected || notifActive
                                        ? 'Antrean review bersih'
                                        : 'Belum ada sumber aktif',
                                    style: tt.titleSmall,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _connected || notifActive
                                        ? 'Tarik ke bawah atau ketuk ikon Sinkron untuk memeriksa transaksi terbaru.'
                                        : 'Aktifkan Notifikasi HP atau hubungkan Gmail di atas agar transaksi otomatis muncul di sini.',
                                    style: tt.bodySmall?.copyWith(color: muted),
                                    textAlign: TextAlign.center,
                                  ),
                                ],
                              ),
                            )
                          else
                            for (final draft in drafts)
                              Builder(
                                builder: (ctx) {
                                  final isIncome = draft.txType == 'income';
                                  final mem = _findMemoryForDraft(
                                    draft,
                                    merchantMemories,
                                  );
                                  final matchedTemplate =
                                      TemplateMatcher.findBestMatch(
                                        templates,
                                        amount: draft.amount,
                                        merchantName: draft.merchantName,
                                        type: draft.txType,
                                      );
                                  final hasTemplatesOfType = templates.any(
                                    (t) => t.template.type == draft.txType,
                                  );
                                  final typeCats = isIncome
                                      ? incomeCats
                                      : expenseCats;
                                  String? hintLabel;
                                  if (mem != null) {
                                    final parts = <String>[];
                                    if (mem.lastItemName != null &&
                                        mem.lastItemName!.isNotEmpty) {
                                      parts.add(mem.lastItemName!);
                                    }
                                    final cName = typeCats
                                        .where(
                                          (c) => c.id == mem.lastCategoryId,
                                        )
                                        .firstOrNull
                                        ?.name;
                                    if (cName != null) parts.add(cName);
                                    final wName = wallets
                                        .where(
                                          (w) =>
                                              w.wallet.id == mem.lastWalletId,
                                        )
                                        .firstOrNull
                                        ?.wallet
                                        .name;
                                    final pName = allPockets
                                        .where(
                                          (p) =>
                                              p.pocket.id == mem.lastPocketId,
                                        )
                                        .firstOrNull
                                        ?.pocket
                                        .name;
                                    if (wName != null) {
                                      parts.add(
                                        pName != null
                                            ? '$wName ($pName)'
                                            : wName,
                                      );
                                    }
                                    if (parts.isNotEmpty) {
                                      hintLabel = parts.join(' • ');
                                    }
                                  }

                                  return NeobankCard(
                                    margin: const EdgeInsets.only(bottom: 12),
                                    padding: const EdgeInsets.all(16),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            NeobankStatusPill(
                                              label: isIncome
                                                  ? '${draft.bankName} • Masuk'
                                                  : draft.bankName,
                                              color: isIncome
                                                  ? AppColors.income(ctx)
                                                  : AppColors.transfer(ctx),
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                AppDateUtils.formatDayDate(
                                                  DateTime.fromMillisecondsSinceEpoch(
                                                    draft.occurredAt,
                                                  ).toLocal(),
                                                ),
                                                style: tt.bodySmall?.copyWith(
                                                  color: muted,
                                                ),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            AmountText(
                                              amount: draft.amount,
                                              type: isIncome
                                                  ? 'income'
                                                  : 'expense',
                                              signed: isIncome,
                                              style: tt.titleMedium,
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 10),
                                        Text(
                                          draft.merchantName,
                                          style: tt.titleMedium,
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          draft.subject,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: tt.bodySmall?.copyWith(
                                            color: muted,
                                          ),
                                        ),
                                        if (matchedTemplate != null) ...[
                                          const SizedBox(height: 10),
                                          NeobankCard(
                                            color: AppColors.transferContainer(
                                              ctx,
                                            ),
                                            borderColor: AppColors.transfer(ctx)
                                                .withValues(alpha: 0.25),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 9,
                                            ),
                                            radius: 12,
                                            onTap: () => _applyTemplateToDraft(
                                              draft,
                                              wallets,
                                              preselectedTemplate:
                                                  matchedTemplate,
                                            ),
                                            child: Row(
                                              children: [
                                                Icon(
                                                  Icons.layers_outlined,
                                                  size: 16,
                                                  color: AppColors.transfer(
                                                    ctx,
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Expanded(
                                                  child: Text(
                                                    'Cocok Paket: ${matchedTemplate.template.name} (${matchedTemplate.items.length} item • ${CurrencyFormatter.format(matchedTemplate.totalAmount)})',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: tt.labelSmall
                                                        ?.copyWith(
                                                          color:
                                                              AppColors.transfer(
                                                                ctx,
                                                              ),
                                                          fontWeight:
                                                              FontWeight.w600,
                                                        ),
                                                  ),
                                                ),
                                                Icon(
                                                  Icons.chevron_right_rounded,
                                                  size: 16,
                                                  color: AppColors.transfer(
                                                    ctx,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                        if (hintLabel != null) ...[
                                          const SizedBox(height: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 8,
                                            ),
                                            decoration: BoxDecoration(
                                              color: AppColors.accentSoft(ctx),
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                            child: Row(
                                              children: [
                                                Icon(
                                                  Icons.bolt_rounded,
                                                  size: 15,
                                                  color: accent,
                                                ),
                                                const SizedBox(width: 6),
                                                Expanded(
                                                  child: Text(
                                                    'Riwayat merchant: $hintLabel',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: tt.labelSmall
                                                        ?.copyWith(
                                                          color: accent,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                        ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                        const SizedBox(height: 14),
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 8,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            TextButton(
                                              onPressed: () => ref
                                                  .read(qrisSyncServiceProvider)
                                                  .dismissDraft(draft.id),
                                              child: Text(
                                                'Abaikan',
                                                style: TextStyle(color: muted),
                                              ),
                                            ),
                                            if (isIncome) ...[
                                              OutlinedButton.icon(
                                                onPressed: () =>
                                                    _settleDebtFromDraft(
                                                      draft,
                                                      wallets,
                                                    ),
                                                icon: const Icon(
                                                  Icons.handshake_outlined,
                                                  size: 16,
                                                ),
                                                label: const Text(
                                                  'Lunasin Piutang',
                                                ),
                                              ),
                                              OutlinedButton.icon(
                                                onPressed: () =>
                                                    _recordDraftToTrustFund(
                                                      draft,
                                                      wallets,
                                                    ),
                                                icon: const Icon(
                                                  Icons
                                                      .account_balance_outlined,
                                                  size: 16,
                                                ),
                                                label: const Text(
                                                  'Masuk Titipan',
                                                ),
                                              ),
                                              if (hasTemplatesOfType)
                                                OutlinedButton.icon(
                                                  onPressed: () =>
                                                      _applyTemplateToDraft(
                                                        draft,
                                                        wallets,
                                                      ),
                                                  icon: const Icon(
                                                    Icons.layers_outlined,
                                                    size: 16,
                                                  ),
                                                  label: const Text(
                                                    'Pakai Paket',
                                                  ),
                                                ),
                                            ],
                                            if (!isIncome) ...[
                                              OutlinedButton.icon(
                                                onPressed: () =>
                                                    _recordDraftToTrustFund(
                                                      draft,
                                                      wallets,
                                                    ),
                                                icon: const Icon(
                                                  Icons
                                                      .account_balance_outlined,
                                                  size: 16,
                                                ),
                                                label: const Text(
                                                  'Pakai Titipan',
                                                ),
                                              ),
                                              OutlinedButton.icon(
                                                onPressed: () =>
                                                    _splitDraft(draft, wallets),
                                                icon: const Icon(
                                                  Icons.call_split_rounded,
                                                  size: 16,
                                                ),
                                                label: const Text('Pecah Item'),
                                              ),
                                              if (hasTemplatesOfType)
                                                OutlinedButton.icon(
                                                  onPressed: () =>
                                                      _applyTemplateToDraft(
                                                        draft,
                                                        wallets,
                                                      ),
                                                  icon: const Icon(
                                                    Icons.layers_outlined,
                                                    size: 16,
                                                  ),
                                                  label: const Text(
                                                    'Pakai Paket',
                                                  ),
                                                ),
                                              OutlinedButton.icon(
                                                onPressed: () =>
                                                    _splitBillDraft(
                                                      draft,
                                                      wallets,
                                                    ),
                                                icon: const Icon(
                                                  Icons.groups_outlined,
                                                  size: 16,
                                                ),
                                                label: const Text('Split Bill'),
                                              ),
                                            ],
                                            if (mem != null)
                                              FilledButton.tonalIcon(
                                                onPressed: () =>
                                                    _quickConfirmWithMemory(
                                                      draft,
                                                      mem,
                                                      wallets,
                                                      allPockets,
                                                    ),
                                                icon: const Icon(
                                                  Icons.bolt_rounded,
                                                  size: 16,
                                                ),
                                                label: const Text(
                                                  'Simpan Cepat',
                                                ),
                                              ),
                                            FilledButton(
                                              onPressed: () =>
                                                  _confirmSingleDialog(
                                                    draft,
                                                    wallets,
                                                    allPockets,
                                                    typeCats,
                                                    mem,
                                                  ),
                                              child: Text(
                                                mem != null ? 'Edit' : 'Simpan',
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
    );
  }
}
