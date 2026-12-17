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
import 'package:sakuin/core/utils/quick_input_parser.dart';
import 'package:sakuin/core/utils/thousands_input_formatter.dart';
import 'package:sakuin/core/widgets/amount_text.dart';
import 'package:sakuin/core/widgets/attachment_picker_card.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/core/widgets/nominal_shortcut_bar.dart';
import 'package:sakuin/features/category/category_providers.dart';
import 'package:sakuin/features/debt/debt_form_sheet.dart';
import 'package:sakuin/features/debt/debt_providers.dart';
import 'package:sakuin/features/transaction/split_transaction_sheet.dart';
import 'package:sakuin/features/transaction/transaction_form_sheet.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

class DebtDetailScreen extends ConsumerWidget {
  const DebtDetailScreen({super.key, required this.debtId});

  final int debtId;

  Future<List<WalletWithBalance>> _loadActiveWallets(WidgetRef ref) async {
    final cached = ref.read(walletsWithBalancesProvider).valueOrNull;
    if (cached != null && cached.isNotEmpty) return cached;
    return ref.read(appDatabaseProvider).getWalletsWithBalances();
  }

  Future<List<PocketWithBalance>> _loadActivePockets(
    WidgetRef ref,
    List<WalletWithBalance> wallets,
  ) async {
    final cached = ref.read(allActivePocketsProvider).valueOrNull;
    if (cached != null && cached.isNotEmpty) return cached;
    return ref.read(appDatabaseProvider).getActivePockets();
  }

  Future<List<Category>> _loadExpenseCategories(WidgetRef ref) async {
    final cached = ref.read(expenseCategoriesProvider).valueOrNull;
    if (cached != null && cached.isNotEmpty) return cached;
    return ref.read(appDatabaseProvider).getCategoriesByRecentUsage('expense');
  }

  Future<List<Category>> _loadIncomeCategories(WidgetRef ref) async {
    final cached = ref.read(incomeCategoriesProvider).valueOrNull;
    if (cached != null && cached.isNotEmpty) return cached;
    return ref.read(appDatabaseProvider).getCategoriesByRecentUsage('income');
  }

  Future<void> _showForgiveDebtSheet(
    BuildContext context,
    WidgetRef ref,
    DebtWithSummary item,
  ) async {
    final isTheyOwe = item.debt.direction == 'they_owe';
    final wallets = await _loadActiveWallets(ref);
    final categories = isTheyOwe
        ? await _loadExpenseCategories(ref)
        : await _loadIncomeCategories(ref);
    if (!context.mounted) return;

    final haptics = ref.read(settingsProvider).hapticsEnabled;
    final amountCtrl = TextEditingController(
      text: CurrencyFormatter.format(item.remaining, withSymbol: false),
    );
    final noteCtrl = TextEditingController();
    var occurredAt = DateTime.now();

    // Piutang default catat ke Laporan Pengeluaran (saldo dompet tetap 0).
    // Hutang Saya default tutup saja tanpa masuk laporan (opsional catat sebagai Pemasukan Hadiah).
    var recordInReport = isTheyOwe;

    int? categoryId;
    if (categories.isNotEmpty) {
      categoryId =
          categories
              .where(
                (c) =>
                    c.name.toLowerCase().contains('hadiah') ||
                    c.name.toLowerCase().contains('sedekah') ||
                    c.name.toLowerCase().contains('sosial') ||
                    c.name.toLowerCase().contains('donasi'),
              )
              .firstOrNull
              ?.id ??
          categories
              .where((c) => c.name.toLowerCase() == 'lainnya')
              .firstOrNull
              ?.id ??
          categories.first.id;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final tt = Theme.of(ctx).textTheme;
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(ctx).bottom,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  NeobankSheetHeader(
                    title: isTheyOwe
                        ? 'Ikhlaskan Piutang'
                        : 'Anggap Lunas / Dibebaskan',
                    padding: const EdgeInsets.fromLTRB(0, 4, 0, 14),
                  ),
                  NeobankCard(
                    padding: const EdgeInsets.all(14),
                    radius: 14,
                    color: AppColors.surfaceSubtle(ctx),
                    child: Text(
                      isTheyOwe
                          ? 'Piutang ke ${item.person.name} akan ditandai lunas. Saldo fisik dompet & pos budget tidak berubah.'
                          : 'Hutang ke ${item.person.name} akan ditutup sebagai lunas atau dibebaskan. Saldo fisik dompet & pos budget tidak berubah.',
                      style: tt.bodySmall?.copyWith(
                        color: AppColors.textMuted(ctx),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: amountCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [ThousandsSeparatorInputFormatter()],
                    onChanged: (_) => setModalState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Nominal yang diikhlaskan',
                      prefixText: 'Rp ',
                    ),
                  ),
                  const SizedBox(height: 8),
                  NominalShortcutBar(
                    controller: amountCtrl,
                    hapticsEnabled: haptics,
                    onChanged: () => setModalState(() {}),
                  ),
                  const SizedBox(height: 12),
                  NeobankGroupedCard(
                    radius: 16,
                    children: [
                      ListTile(
                        leading: const Icon(
                          Icons.calendar_today_rounded,
                          size: 20,
                        ),
                        title: const Text('Tanggal'),
                        trailing: Text(
                          AppDateUtils.formatShortDate(occurredAt),
                          style: tt.bodyMedium?.copyWith(
                            color: AppColors.textMuted(ctx),
                          ),
                        ),
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: occurredAt,
                            firstDate: DateTime(2000),
                            lastDate: DateTime(2100),
                          );
                          if (picked != null) {
                            setModalState(() => occurredAt = picked);
                          }
                        },
                      ),
                      SwitchListTile(
                        title: Text(
                          isTheyOwe
                              ? 'Catat sebagai Pengeluaran'
                              : 'Catat sebagai Pemasukan Hadiah',
                        ),
                        subtitle: Text(
                          isTheyOwe
                              ? 'Masuk ke Laporan Pengeluaran tanpa memotong dompet lagi'
                              : 'Opsional: masukkan ke Laporan Pemasukan tanpa mengubah saldo dompet',
                        ),
                        value: recordInReport,
                        onChanged: wallets.isEmpty
                            ? null
                            : (v) => setModalState(() => recordInReport = v),
                      ),
                    ],
                  ),
                  if (recordInReport && categories.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      key: ValueKey('forgive_cat_$categoryId'),
                      initialValue: categoryId,
                      decoration: InputDecoration(
                        labelText: isTheyOwe
                            ? 'Kategori Pengeluaran'
                            : 'Kategori Pemasukan',
                      ),
                      items: [
                        for (final c in categories)
                          DropdownMenuItem(value: c.id, child: Text(c.name)),
                      ],
                      onChanged: (v) => setModalState(() => categoryId = v),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: noteCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Catatan (opsional)',
                      hintText: 'Contoh: Diikhlaskan / traktir teman',
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () async {
                        final amt = AmountParser.parse(amountCtrl.text) ?? 0;
                        if (amt <= 0) return;
                        await ref
                            .read(debtActionsProvider)
                            .forgiveDebt(
                              debtSummary: item,
                              amount: amt,
                              occurredAt: occurredAt,
                              recordInReport: recordInReport,
                              categoryId: recordInReport ? categoryId : null,
                              fallbackWalletId: wallets.isNotEmpty
                                  ? wallets.first.wallet.id
                                  : null,
                              note: noteCtrl.text.trim(),
                            );
                        AppHaptics.medium(haptics);
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                recordInReport
                                    ? '${CurrencyFormatter.format(amt)} diikhlaskan & dicatat ke laporan (saldo dompet tetap)'
                                    : '${CurrencyFormatter.format(amt)} dianggap lunas tanpa mengubah dompet',
                              ),
                            ),
                          );
                        }
                      },
                      icon: const Icon(
                        Icons.volunteer_activism_rounded,
                        size: 18,
                      ),
                      label: Text(
                        isTheyOwe
                            ? 'Ikhlaskan Sekarang'
                            : 'Tandai Lunas / Dibebaskan',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    amountCtrl.dispose();
    noteCtrl.dispose();
  }

  Future<void> _showAddPaymentSheet(
    BuildContext context,
    WidgetRef ref,
    DebtWithSummary item,
  ) async {
    final wallets = await _loadActiveWallets(ref);
    final allPockets = await _loadActivePockets(ref, wallets);
    final expenseCategories = await _loadExpenseCategories(ref);
    if (!context.mounted) return;

    final isIOwe = item.debt.direction == 'i_owe';
    final amountCtrl = TextEditingController(
      text: CurrencyFormatter.format(item.remaining, withSymbol: false),
    );
    final itemNameCtrl = TextEditingController(
      text: item.debt.note.trim().isNotEmpty
          ? item.debt.note.trim()
          : 'Bayar hutang ${item.person.name}',
    );
    final noteCtrl = TextEditingController();
    final haptics = ref.read(settingsProvider).hapticsEnabled;

    // Tidak auto-ON jika hutang awal tidak terkait dompet
    var affectWallet = item.debt.walletId != null && wallets.isNotEmpty;
    int? walletId =
        (item.debt.walletId != null &&
            wallets.any((w) => w.wallet.id == item.debt.walletId))
        ? item.debt.walletId
        : (wallets.isNotEmpty ? wallets.first.wallet.id : null);
    int? pocketId = item.debt.pocketId;

    var recordAsExpense = isIOwe;
    int? categoryId =
        expenseCategories
            .where((c) => c.name.toLowerCase().contains('makanan'))
            .firstOrNull
            ?.id ??
        (expenseCategories.isNotEmpty ? expenseCategories.first.id : null);
    var paidAt = DateTime.now();
    String? attachmentPath;

    Future<void> launchSplitFromPayment(
      BuildContext sheetCtx, {
      required int amount,
      required int chosenWalletId,
      required DateTime chosenDate,
      required String chosenNote,
    }) async {
      Navigator.pop(sheetCtx);
      final tempRef =
          'debt_split_tmp_${item.debt.id}_${DateTime.now().microsecondsSinceEpoch}';
      final saved = await showSplitNewTransactionSheet(
        context,
        totalAmount: amount,
        walletId: chosenWalletId,
        occurredAt: chosenDate,
        merchantName: item.person.name,
        externalRef: tempRef,
        type: 'expense',
      );
      if (saved == true) {
        final paymentId = await ref
            .read(debtActionsProvider)
            .addPayment(
              debtSummary: item,
              amount: amount,
              paidAt: chosenDate,
              walletId: null,
              pocketId: null,
              note: chosenNote.isNotEmpty ? chosenNote : 'Pelunasan pecah item',
            );
        await ref
            .read(appDatabaseProvider)
            .retagTransactionExternalRef(tempRef, 'debt_payment:$paymentId');
        if (context.mounted) {
          final wName =
              wallets
                  .where((w) => w.wallet.id == chosenWalletId)
                  .firstOrNull
                  ?.wallet
                  .name ??
              'dompet';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Cicilan ${CurrencyFormatter.format(amount)} lunas & dipecah jadi transaksi pengeluaran ($wName)',
              ),
            ),
          );
        }
      }
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final tt = Theme.of(ctx).textTheme;
          final parsedAmt = AmountParser.parse(amountCtrl.text) ?? 0;
          final selectedWallet = wallets
              .where((w) => w.wallet.id == walletId)
              .firstOrNull;
          final walletPockets = allPockets;
          if (pocketId != null &&
              !walletPockets.any((p) => p.pocket.id == pocketId)) {
            pocketId = null;
          }

          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(ctx).bottom,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  NeobankSheetHeader(
                    title: 'Catat Pembayaran / Cicilan',
                    subtitle:
                        'Sisa saat ini: ${CurrencyFormatter.format(item.remaining)}',
                    padding: const EdgeInsets.fromLTRB(0, 4, 0, 14),
                  ),
                  TextField(
                    controller: amountCtrl,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    inputFormatters: [ThousandsSeparatorInputFormatter()],
                    onChanged: (_) => setModalState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Nominal bayar',
                      prefixText: 'Rp ',
                    ),
                  ),
                  const SizedBox(height: 8),
                  NominalShortcutBar(
                    controller: amountCtrl,
                    hapticsEnabled: haptics,
                    onChanged: () => setModalState(() {}),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      ActionChip(
                        label: const Text('Lunas penuh'),
                        onPressed: () {
                          setModalState(() {
                            amountCtrl.text = CurrencyFormatter.format(
                              item.remaining,
                              withSymbol: false,
                            );
                          });
                        },
                      ),
                      if (item.remaining >= 2)
                        ActionChip(
                          label: const Text('50%'),
                          onPressed: () {
                            setModalState(() {
                              amountCtrl.text = CurrencyFormatter.format(
                                item.remaining ~/ 2,
                                withSymbol: false,
                              );
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  NeobankGroupedCard(
                    radius: 16,
                    children: [
                      ListTile(
                        leading: const Icon(
                          Icons.calendar_today_rounded,
                          size: 20,
                        ),
                        title: const Text('Tanggal bayar'),
                        trailing: Text(
                          AppDateUtils.formatShortDate(paidAt),
                          style: tt.bodyMedium?.copyWith(
                            color: AppColors.textMuted(ctx),
                          ),
                        ),
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: paidAt,
                            firstDate: DateTime(2000),
                            lastDate: DateTime(2100),
                          );
                          if (picked != null) {
                            setModalState(() => paidAt = picked);
                          }
                        },
                      ),
                      SwitchListTile(
                        title: const Text('Catat ke dompet'),
                        subtitle: Text(
                          isIOwe
                              ? 'Mengurangi saldo dompet yang kamu pakai bayar'
                              : 'Menambah saldo dompet penerima (tidak dihitung pemasukan)',
                        ),
                        value: affectWallet,
                        onChanged: wallets.isEmpty
                            ? null
                            : (v) => setModalState(() {
                                affectWallet = v;
                                if (v &&
                                    walletId == null &&
                                    wallets.isNotEmpty) {
                                  walletId = wallets.first.wallet.id;
                                }
                              }),
                      ),
                    ],
                  ),
                  if (affectWallet && wallets.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      key: ValueKey('pay_wallet_$walletId'),
                      initialValue: walletId,
                      decoration: const InputDecoration(labelText: 'Dompet'),
                      items: [
                        for (final wb in wallets)
                          DropdownMenuItem(
                            value: wb.wallet.id,
                            child: Text(
                              '${wb.wallet.name} (${CurrencyFormatter.formatCompact(wb.balance)})',
                            ),
                          ),
                      ],
                      onChanged: (v) => setModalState(() {
                        walletId = v;
                        pocketId = null;
                      }),
                    ),
                    if (selectedWallet != null && parsedAmt > 0) ...[
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSubtle(ctx),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.border(ctx)),
                        ),
                        child: Text(
                          isIOwe
                              ? 'Saldo ${selectedWallet.wallet.name}: ${CurrencyFormatter.format(selectedWallet.balance)} → ${CurrencyFormatter.format(selectedWallet.balance - parsedAmt)}'
                              : 'Saldo ${selectedWallet.wallet.name}: ${CurrencyFormatter.format(selectedWallet.balance)} → ${CurrencyFormatter.format(selectedWallet.balance + parsedAmt)}',
                          style: tt.bodySmall?.copyWith(
                            color: isIOwe
                                ? AppColors.expense(ctx)
                                : AppColors.income(ctx),
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                    if (walletPockets.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<int?>(
                        key: ValueKey('pay_pocket_${walletId}_$pocketId'),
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
                              child: Text(
                                '${p.pocket.name} (${CurrencyFormatter.formatCompact(p.balance)})',
                              ),
                            ),
                        ],
                        onChanged: (v) => setModalState(() => pocketId = v),
                      ),
                    ],
                    if (isIOwe) ...[
                      const SizedBox(height: 12),
                      NeobankCard(
                        padding: EdgeInsets.zero,
                        radius: 16,
                        child: SwitchListTile(
                          title: const Text('Catat sebagai Pengeluaran'),
                          subtitle: const Text(
                            'Muncul di Transaksi & Laporan Pengeluaran (saldo hanya dipotong 1x)',
                          ),
                          value: recordAsExpense,
                          onChanged: (v) =>
                              setModalState(() => recordAsExpense = v),
                        ),
                      ),
                      if (recordAsExpense && expenseCategories.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<int>(
                          key: ValueKey('pay_cat_$categoryId'),
                          initialValue: categoryId,
                          decoration: const InputDecoration(
                            labelText: 'Kategori Pengeluaran',
                          ),
                          items: [
                            for (final cat in expenseCategories)
                              DropdownMenuItem(
                                value: cat.id,
                                child: Text(cat.name),
                              ),
                          ],
                          onChanged: (v) => setModalState(() => categoryId = v),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: itemNameCtrl,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(
                            labelText: 'Nama item pengeluaran',
                            hintText: 'Contoh: Makan siang / Kopi',
                          ),
                        ),
                      ],
                    ],
                  ],
                  const SizedBox(height: 12),
                  AttachmentPickerCard(
                    attachmentPath: attachmentPath,
                    caption: 'Bukti Pembayaran ${item.person.name}',
                    onChanged: (path) =>
                        setModalState(() => attachmentPath = path),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: noteCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Catatan (opsional)',
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () async {
                        final amount = AmountParser.parse(amountCtrl.text) ?? 0;
                        if (amount <= 0) return;
                        final chosenWalletId = affectWallet ? walletId : null;
                        final chosenPocketId = affectWallet ? pocketId : null;
                        await ref
                            .read(debtActionsProvider)
                            .addPayment(
                              debtSummary: item,
                              amount: amount,
                              paidAt: paidAt,
                              walletId: chosenWalletId,
                              pocketId: chosenPocketId,
                              recordAsExpense:
                                  isIOwe && affectWallet && recordAsExpense,
                              categoryId: categoryId,
                              itemName: itemNameCtrl.text.trim(),
                              note: noteCtrl.text.trim(),
                              attachmentPath: attachmentPath,
                            );
                        AppHaptics.medium(haptics);
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (context.mounted) {
                          final wName = selectedWallet?.wallet.name;
                          final msg = chosenWalletId == null
                              ? 'Pembayaran ${CurrencyFormatter.format(amount)} dicatat (tanpa ubah dompet)'
                              : (isIOwe
                                    ? (recordAsExpense
                                          ? 'Pelunasan ${CurrencyFormatter.format(amount)} dicatat ke Pengeluaran • Saldo $wName berkurang'
                                          : 'Pelunasan ${CurrencyFormatter.format(amount)} dicatat • Saldo $wName berkurang')
                                    : 'Pelunasan ${CurrencyFormatter.format(amount)} dicatat • Saldo $wName bertambah');
                          ScaffoldMessenger.of(context)
                              .showSnackBar(SnackBar(content: Text(msg)));
                        }
                      },
                      child: const Text('Simpan Pembayaran'),
                    ),
                  ),
                  if (isIOwe && affectWallet && walletId != null) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () {
                          final amount =
                              AmountParser.parse(amountCtrl.text) ?? 0;
                          if (amount <= 0 || walletId == null) return;
                          launchSplitFromPayment(
                            ctx,
                            amount: amount,
                            chosenWalletId: walletId!,
                            chosenDate: paidAt,
                            chosenNote: noteCtrl.text.trim(),
                          );
                        },
                        icon: const Icon(Icons.call_split_rounded, size: 18),
                        label: const Text('Pecah Jadi Beberapa Item'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
    amountCtrl.dispose();
    itemNameCtrl.dispose();
    noteCtrl.dispose();
  }

  Future<void> _showBreakdownSheet(
    BuildContext context,
    WidgetRef ref,
    DebtWithSummary item,
    List<DebtPaymentDetail> payments,
  ) async {
    final wallets = await _loadActiveWallets(ref);
    if (!context.mounted) return;
    if (wallets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Buat minimal 1 dompet terlebih dahulu')),
      );
      return;
    }

    final isIOwe = item.debt.direction == 'i_owe';
    final hasRemaining = item.remaining > 0;
    final defaultAmount = hasRemaining ? item.remaining : item.debt.principal;
    final hasDirectWalletPayment = payments.any(
      (p) => p.payment.walletId != null,
    );
    final hasLinkedTx = payments.any((p) => p.recordedAsTransaction);

    int walletId =
        (item.debt.walletId != null &&
            wallets.any((w) => w.wallet.id == item.debt.walletId))
        ? item.debt.walletId!
        : wallets.first.wallet.id;
    bool alsoSettle = hasRemaining && isIOwe;

    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final tt = Theme.of(ctx).textTheme;
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NeobankSheetHeader(
                  title: 'Jadikan Transaksi / Pecah Item',
                  subtitle:
                      'Nominal: ${CurrencyFormatter.format(defaultAmount)} • ${item.person.name}',
                  padding: const EdgeInsets.fromLTRB(0, 4, 0, 14),
                ),
                if (hasLinkedTx) ...[
                  NeobankCard(
                    padding: const EdgeInsets.all(12),
                    radius: 14,
                    color: AppColors.warningContainer(ctx),
                    borderColor: AppColors.warning(ctx).withValues(alpha: 0.3),
                    child: Text(
                      'Catatan: Hutang ini sudah memiliki transaksi pengeluaran tertaut. Pastikan tidak menduplikasi pencatatan.',
                      style: tt.bodySmall?.copyWith(
                        color: AppColors.textPrimary(ctx),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ] else if (hasDirectWalletPayment) ...[
                  NeobankCard(
                    padding: const EdgeInsets.all(12),
                    radius: 14,
                    color: AppColors.surfaceSubtle(ctx),
                    child: Text(
                      'Pembayaran dompet lama akan otomatis dialihkan ke transaksi breakdown ini agar saldo dompet tidak terpotong 2 kali.',
                      style: tt.bodySmall?.copyWith(
                        color: AppColors.textMuted(ctx),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                DropdownButtonFormField<int>(
                  key: ValueKey('bd_wallet_$walletId'),
                  initialValue: walletId,
                  decoration: const InputDecoration(labelText: 'Dompet'),
                  items: [
                    for (final wb in wallets)
                      DropdownMenuItem(
                        value: wb.wallet.id,
                        child: Text(
                          '${wb.wallet.name} (${CurrencyFormatter.formatCompact(wb.balance)})',
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) setModalState(() => walletId = v);
                  },
                ),
                if (hasRemaining) ...[
                  const SizedBox(height: 12),
                  NeobankCard(
                    padding: EdgeInsets.zero,
                    radius: 16,
                    child: SwitchListTile(
                      title: const Text('Sekaligus catat pelunasan hutang ini'),
                      subtitle: const Text(
                        'Hutang otomatis berstatus Lunas & saldo dompet hanya dipotong 1x dari transaksi',
                      ),
                      value: alsoSettle,
                      onChanged: (v) => setModalState(() => alsoSettle = v),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                NeobankGroupedCard(
                  radius: 16,
                  children: [
                    ListTile(
                      leading: Icon(
                        Icons.receipt_long_rounded,
                        color: AppColors.accent(ctx),
                      ),
                      title: const Text('Jadikan 1 Transaksi Biasa'),
                      subtitle: const Text(
                        'Buka form transaksi dengan nominal & catatan terisi otomatis',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.pop(ctx, 'single'),
                    ),
                    ListTile(
                      leading: Icon(
                        Icons.call_split_rounded,
                        color: AppColors.accent(ctx),
                      ),
                      title: const Text('Pecah Jadi Beberapa Item'),
                      subtitle: const Text(
                        'Bagi rincian hutang ke beberapa item, kategori, & pos budget berbeda',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.pop(ctx, 'split'),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );

    if (choice == null || !context.mounted) return;

    final tempRef =
        'debt_breakdown_tmp_${item.debt.id}_${DateTime.now().microsecondsSinceEpoch}';
    final now = DateTime.now();
    bool? saved;

    if (choice == 'single') {
      final defaultItem = item.debt.note.trim().isNotEmpty
          ? item.debt.note.trim()
          : (isIOwe
                ? 'Bayar hutang ${item.person.name}'
                : 'Piutang ${item.person.name}');
      saved = await showTransactionFormSheet(
        context,
        initialType: 'expense',
        externalRef: tempRef,
        prefillParsed: QuickParsedTransaction(
          type: 'expense',
          amount: defaultAmount,
          itemName: defaultItem,
          merchantName: item.person.name,
          walletId: walletId,
          pocketId: item.debt.walletId == walletId ? item.debt.pocketId : null,
          note: 'Breakdown hutang ${item.person.name}',
        ),
      );
    } else {
      saved = await showSplitNewTransactionSheet(
        context,
        totalAmount: defaultAmount,
        walletId: walletId,
        occurredAt: now,
        merchantName: item.person.name,
        externalRef: tempRef,
        type: 'expense',
      );
    }

    if (saved != true) return;

    final db = ref.read(appDatabaseProvider);
    final debtActions = ref.read(debtActionsProvider);

    if (hasDirectWalletPayment) {
      await debtActions.clearDirectWalletLinksOnDebtPayments(item.debt.id);
    }

    if (alsoSettle && hasRemaining) {
      final paymentId = await debtActions.addPayment(
        debtSummary: item,
        amount: defaultAmount,
        paidAt: now,
        walletId: null,
        pocketId: null,
        note: choice == 'split'
            ? 'Pelunasan pecah item'
            : 'Pelunasan ke transaksi biasa',
      );
      await db.retagTransactionExternalRef(tempRef, 'debt_payment:$paymentId');
    } else {
      await db.retagTransactionExternalRef(
        tempRef,
        'debt_breakdown:${item.debt.id}',
      );
    }

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            alsoSettle && hasRemaining
                ? 'Berhasil di-breakdown ke transaksi & hutang ditandai lunas'
                : 'Berhasil di-breakdown ke transaksi biasa',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final debts = ref.watch(allDebtsProvider).valueOrNull ?? const [];
    final item = debts.where((d) => d.debt.id == debtId).firstOrNull;
    final paymentsAsync = ref.watch(debtPaymentDetailsProvider(debtId));
    final tt = Theme.of(context).textTheme;

    if (item == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Detail Hutang')),
        body: const Center(child: Text('Catatan tidak ditemukan')),
      );
    }

    final isTheyOwe = item.debt.direction == 'they_owe';
    final statusColor = item.debt.status == 'settled'
        ? AppColors.income(context)
        : (isTheyOwe ? AppColors.income(context) : AppColors.expense(context));
    final paymentsList =
        paymentsAsync.valueOrNull ?? const <DebtPaymentDetail>[];

    return Scaffold(
      appBar: AppBar(
        title: Text(item.person.name),
        actions: [
          if (item.remaining > 0)
            IconButton(
              tooltip: 'Bagikan pengingat penagihan',
              icon: const Icon(Icons.share_rounded),
              onPressed: () =>
                  ref.read(debtActionsProvider).shareBillingReminder(item),
            ),
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => showDebtFormSheet(context, existing: item),
          ),
          IconButton(
            tooltip: 'Hapus',
            icon: Icon(
              Icons.delete_outline_rounded,
              color: AppColors.expense(context),
            ),
            onPressed: () async {
              await ref.read(debtActionsProvider).deleteDebt(item.debt.id);
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
        ],
      ),
      floatingActionButton: item.remaining > 0
          ? FloatingActionButton.extended(
              onPressed: () => _showAddPaymentSheet(context, ref, item),
              icon: const Icon(Icons.payments_rounded),
              label: const Text('Catat Cicilan'),
            )
          : null,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
        children: [
          NeobankCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: NeobankStatusPill(
                        label: isTheyOwe
                            ? '${item.person.name} berutang'
                            : 'Kamu berutang ke ${item.person.name}',
                        color: AppColors.textMuted(context),
                        backgroundColor: AppColors.surfaceSubtle(context),
                      ),
                    ),
                    const SizedBox(width: 8),
                    NeobankStatusPill(
                      label: item.debt.status == 'settled'
                          ? 'Lunas'
                          : (item.isOverdue ? 'Jatuh Tempo' : 'Aktif'),
                      color: statusColor,
                      showDot: true,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Sisa Hutang',
                  style: tt.labelMedium?.copyWith(
                    color: AppColors.textMuted(context),
                  ),
                ),
                const SizedBox(height: 4),
                AmountText(
                  amount: item.remaining,
                  type: item.remaining == 0
                      ? 'income'
                      : (isTheyOwe ? 'income' : 'expense'),
                  style: tt.headlineMedium,
                ),
                const SizedBox(height: 14),
                NeobankProgressBar(
                  value: item.progress,
                  height: 6,
                  color: statusColor,
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Terbayar ${CurrencyFormatter.format(item.paidTotal)}',
                      style: tt.labelMedium?.copyWith(
                        color: AppColors.textMuted(context),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      'Pokok ${CurrencyFormatter.format(item.debt.principal)}',
                      style: tt.labelMedium?.copyWith(
                        color: AppColors.textMuted(context),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                Divider(
                  height: 28,
                  thickness: 1,
                  color: AppColors.border(context),
                ),
                _InfoLine(
                  label: 'Tanggal dicatat',
                  value: AppDateUtils.formatDayDate(
                    DateTime.fromMillisecondsSinceEpoch(item.debt.createdAt)
                        .toLocal(),
                  ),
                ),
                if (item.debt.dueDate != null)
                  _InfoLine(
                    label: 'Jatuh tempo',
                    value: AppDateUtils.formatDayDate(
                      DateTime.fromMillisecondsSinceEpoch(item.debt.dueDate!)
                          .toLocal(),
                    ),
                    valueColor: item.isOverdue
                        ? AppColors.expense(context)
                        : null,
                  ),
                if (item.walletName != null)
                  _InfoLine(label: 'Dompet terkait', value: item.walletName!),
                if (item.pocketName != null)
                  _InfoLine(
                    label: 'Pos budget terkait',
                    value: item.pocketName!,
                  ),
                if (item.debt.note.isNotEmpty)
                  _InfoLine(label: 'Catatan', value: item.debt.note),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed: () =>
                        _showBreakdownSheet(context, ref, item, paymentsList),
                    icon: const Icon(Icons.call_split_rounded, size: 18),
                    label: const Text('Jadikan Transaksi / Pecah Item'),
                  ),
                ),
                if (item.remaining > 0) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          _showForgiveDebtSheet(context, ref, item),
                      icon: const Icon(
                        Icons.volunteer_activism_outlined,
                        size: 18,
                      ),
                      label: Text(
                        isTheyOwe
                            ? 'Ikhlaskan / Anggap Lunas'
                            : 'Anggap Lunas / Dibebaskan',
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => ref
                          .read(debtActionsProvider)
                          .shareBillingReminder(item),
                      icon: const Icon(Icons.share_rounded, size: 18),
                      label: const Text('Bagikan Pengingat Penagihan'),
                    ),
                  ),
                ],
              ],
            ),
          ),
          NeobankSectionHeader(
            title: 'Riwayat Pembayaran',
            trailingLabel: paymentsList.isNotEmpty
                ? '${paymentsList.length} catatan'
                : null,
          ),
          paymentsAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => Text('Error: $e'),
            data: (payments) {
              if (payments.isEmpty) {
                return NeobankCard(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'Belum ada pembayaran atau cicilan dicatat.',
                    textAlign: TextAlign.center,
                    style: tt.bodyMedium?.copyWith(
                      color: AppColors.textMuted(context),
                    ),
                  ),
                );
              }
              return NeobankGroupedCard(
                dividerIndent: 68,
                children: [
                  for (final detail in payments)
                    _PaymentHistoryRow(
                      detail: detail,
                      item: item,
                      isTheyOwe: isTheyOwe,
                      onDelete: () => ref
                          .read(debtActionsProvider)
                          .deletePayment(detail.payment.id, debtId),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _PaymentHistoryRow extends StatelessWidget {
  const _PaymentHistoryRow({
    required this.detail,
    required this.item,
    required this.isTheyOwe,
    required this.onDelete,
  });

  final DebtPaymentDetail detail;
  final DebtWithSummary item;
  final bool isTheyOwe;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final p = detail.payment;
    final hasAttach =
        p.attachmentPath != null && p.attachmentPath!.trim().isNotEmpty;
    final iconColor = detail.isForgiven
        ? AppColors.transfer(context)
        : (isTheyOwe ? AppColors.income(context) : AppColors.expense(context));

    final subParts = <String>[
      AppDateUtils.formatShortDate(
        DateTime.fromMillisecondsSinceEpoch(p.paidAt).toLocal(),
      ),
      if (detail.isForgiven)
        detail.forgivenTxCount > 0
            ? (isTheyOwe
                  ? 'Diikhlaskan • Masuk Pengeluaran (dompet tetap)'
                  : 'Dibebaskan • Masuk Pemasukan (dompet tetap)')
            : 'Diikhlaskan (tanpa ubah dompet)'
      else if (detail.walletName != null)
        detail.pocketName != null
            ? '${detail.walletName} (${detail.pocketName})'
            : detail.walletName!
      else
        'Tanpa ubah dompet',
      if (detail.linkedTxCount > 1)
        'Pengeluaran (${detail.linkedTxCount} item)'
      else if (detail.linkedTxCount == 1)
        'Dicatat ke Pengeluaran',
      if (p.note.isNotEmpty) p.note,
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: iconColor.withValues(
                alpha: AppColors.isDark(context) ? 0.14 : 0.10,
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: Icon(
              detail.isForgiven
                  ? Icons.volunteer_activism_rounded
                  : (detail.affectsWallet
                        ? Icons.account_balance_wallet_rounded
                        : Icons.check_circle_outline_rounded),
              size: 20,
              color: iconColor,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AmountText(
                  amount: p.amount,
                  type: isTheyOwe ? 'income' : 'expense',
                  signed: true,
                  style: tt.titleSmall,
                ),
                const SizedBox(height: 2),
                Text(
                  subParts.join(' • '),
                  style: tt.bodySmall?.copyWith(
                    color: AppColors.textMuted(context),
                  ),
                ),
              ],
            ),
          ),
          if (hasAttach)
            IconButton(
              tooltip: 'Lihat foto bukti',
              icon: Icon(
                Icons.image_outlined,
                size: 20,
                color: AppColors.accent(context),
              ),
              onPressed: () => showAttachmentViewerDialog(
                context,
                path: p.attachmentPath!,
                caption:
                    'Bukti Bayar ${item.person.name} (${CurrencyFormatter.format(p.amount)})',
              ),
            ),
          IconButton(
            tooltip: 'Hapus pembayaran',
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 20,
              color: AppColors.textMuted(context),
            ),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.label, required this.value, this.valueColor});

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 132,
            child: Text(
              label,
              style: tt.bodySmall?.copyWith(
                color: AppColors.textMuted(context),
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: tt.bodyMedium?.copyWith(color: valueColor),
            ),
          ),
        ],
      ),
    );
  }
}
