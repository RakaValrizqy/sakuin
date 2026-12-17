import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/haptics.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/features/category/category_providers.dart';
import 'package:sakuin/features/debt/debt_providers.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

/// Tampilkan bottom sheet untuk memotong silang (mengimbangkan) Piutang (`they_owe`)
/// dan Hutang Saya (`i_owe`) pada satu orang yang sama.
Future<bool?> showDebtOffsetSheet(
  BuildContext context, {
  required Person person,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _DebtOffsetSheet(person: person),
  );
}

class _DebtOffsetSheet extends ConsumerStatefulWidget {
  const _DebtOffsetSheet({required this.person});

  final Person person;

  @override
  ConsumerState<_DebtOffsetSheet> createState() => _DebtOffsetSheetState();
}

class _DebtOffsetSheetState extends ConsumerState<_DebtOffsetSheet> {
  final Set<int> _selectedTheyOweIds = {};
  final Set<int> _selectedIOweIds = {};
  bool _initializedSelection = false;

  bool _recordIOweAsExpense = true;
  int? _expenseCategoryId;
  int? _expensePocketId;

  bool _settleRemainder = false;
  int? _settleWalletId;
  int? _settlePocketId;

  DateTime _occurredAt = DateTime.now();
  final _noteCtrl = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit({
    required List<DebtWithSummary> selectedTheyOwe,
    required List<DebtWithSummary> selectedIOwe,
    required int selectedTheyOweTotal,
    required int selectedIOweTotal,
    required List<WalletWithBalance> wallets,
  }) async {
    final offsetAmount = math.min(selectedTheyOweTotal, selectedIOweTotal);
    if (offsetAmount <= 0 || selectedTheyOwe.isEmpty || selectedIOwe.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Pilih minimal 1 piutang dan 1 hutang untuk potong silang',
          ),
        ),
      );
      return;
    }

    final netAfterOffset = selectedTheyOweTotal - selectedIOweTotal;
    final remainder = netAfterOffset.abs();
    final willSettleRemainder = _settleRemainder && remainder > 0;
    if (willSettleRemainder && (_settleWalletId == null || wallets.isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih dompet untuk pelunasan selisih')),
      );
      return;
    }

    final effectiveRecordExpense = _recordIOweAsExpense && wallets.isNotEmpty;
    final noteText = _noteCtrl.text.trim();

    setState(() => _saving = true);
    try {
      final actions = ref.read(debtActionsProvider);
      final result = await actions.offsetPersonDebts(
        personId: widget.person.id,
        iOweDebtIds: selectedIOwe.map((d) => d.debt.id).toList(),
        theyOweDebtIds: selectedTheyOwe.map((d) => d.debt.id).toList(),
        occurredAt: _occurredAt,
        recordIOweAsExpense: effectiveRecordExpense,
        categoryId: effectiveRecordExpense ? _expenseCategoryId : null,
        expensePocketId: effectiveRecordExpense ? _expensePocketId : null,
        fallbackWalletId: wallets.isNotEmpty ? wallets.first.wallet.id : null,
        note: noteText,
      );

      var settledRemainderAmount = 0;
      if (willSettleRemainder && _settleWalletId != null) {
        final theyOweMore = netAfterOffset > 0;
        final remDirection = theyOweMore ? 'they_owe' : 'i_owe';
        final targetIds = theyOweMore
            ? selectedTheyOwe.map((d) => d.debt.id).toSet()
            : selectedIOwe.map((d) => d.debt.id).toSet();

        final freshDebts = await ref
            .read(appDatabaseProvider)
            .getDebtsWithSummary(personId: widget.person.id);
        final remainingDebts =
            freshDebts
                .where(
                  (d) =>
                      d.debt.status == 'open' &&
                      d.remaining > 0 &&
                      d.debt.direction == remDirection &&
                      targetIds.contains(d.debt.id),
                )
                .toList()
              ..sort((a, b) {
                final cmp = a.debt.createdAt.compareTo(b.debt.createdAt);
                return cmp != 0 ? cmp : a.debt.id.compareTo(b.debt.id);
              });

        final settleDebts = <DebtWithSummary>[];
        final settleItems = <BatchSettleDebtItemInput>[];
        var remLeft = remainder;
        for (final d in remainingDebts) {
          if (remLeft <= 0) break;
          final take = math.min(d.remaining, remLeft);
          if (take <= 0) continue;
          settleDebts.add(d);
          settleItems.add(
            BatchSettleDebtItemInput(
              debtId: d.debt.id,
              amount: take,
              categoryId: remDirection == 'i_owe' ? _expenseCategoryId : null,
              itemName: d.debt.note.trim().isNotEmpty
                  ? d.debt.note.trim()
                  : (remDirection == 'i_owe'
                        ? 'Bayar Hutang ${widget.person.name}'
                        : 'Pelunasan Piutang ${widget.person.name}'),
            ),
          );
          settledRemainderAmount += take;
          remLeft -= take;
        }

        if (settleItems.isNotEmpty) {
          await actions.batchSettleDebts(
            selectedDebts: settleDebts,
            items: settleItems,
            paidAt: _occurredAt,
            walletId: _settleWalletId,
            pocketId: _settlePocketId,
            recordAsExpense: remDirection == 'i_owe' && effectiveRecordExpense,
            defaultCategoryId: _expenseCategoryId,
            note: noteText.isNotEmpty
                ? noteText
                : 'Pelunasan selisih potong silang dengan ${widget.person.name}',
          );
        }
      }

      final haptics = ref.read(settingsProvider).hapticsEnabled;
      AppHaptics.medium(haptics);

      if (mounted) {
        Navigator.of(context).pop(true);
        final msg = settledRemainderAmount > 0
            ? 'Potong silang ${CurrencyFormatter.format(result.offsetAmount)} & lunasi selisih ${CurrencyFormatter.format(settledRemainderAmount)} berhasil'
            : 'Potong silang ${CurrencyFormatter.format(result.offsetAmount)} berhasil';
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(msg)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal memproses potong silang: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _buildDebtSection({
    required BuildContext context,
    required String title,
    required bool isTheyOwe,
    required List<DebtWithSummary> items,
    required Set<int> selectedIds,
    required int selectedTotal,
  }) {
    final tt = Theme.of(context).textTheme;
    final accent = isTheyOwe
        ? AppColors.income(context)
        : AppColors.expense(context);
    final selectedCount = items
        .where((d) => selectedIds.contains(d.debt.id))
        .length;
    final allSelected = items.isNotEmpty && selectedCount == items.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                '$title ($selectedCount/${items.length})',
                style: tt.titleSmall,
              ),
            ),
            if (items.length > 1)
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () {
                  setState(() {
                    if (allSelected) {
                      selectedIds.clear();
                    } else {
                      selectedIds.addAll(items.map((d) => d.debt.id));
                    }
                  });
                },
                child: Text(allSelected ? 'Batal semua' : 'Pilih semua'),
              )
            else
              Text(
                CurrencyFormatter.format(selectedTotal),
                style: tt.labelLarge?.copyWith(
                  color: accent,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        NeobankGroupedCard(
          radius: 16,
          dividerIndent: 12,
          dividerEndIndent: 12,
          children: [
            for (final item in items)
              CheckboxListTile(
                value: selectedIds.contains(item.debt.id),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 2,
                ),
                onChanged: (v) {
                  setState(() {
                    if (v == true) {
                      selectedIds.add(item.debt.id);
                    } else {
                      selectedIds.remove(item.debt.id);
                    }
                  });
                },
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.debt.note.isNotEmpty
                            ? item.debt.note
                            : (isTheyOwe
                                  ? 'Piutang dari ${widget.person.name}'
                                  : 'Hutang ke ${widget.person.name}'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tt.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      CurrencyFormatter.format(item.remaining),
                      style: tt.labelLarge?.copyWith(
                        color: accent,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                subtitle: Text(
                  AppDateUtils.formatShortDate(
                    DateTime.fromMillisecondsSinceEpoch(item.debt.createdAt)
                        .toLocal(),
                  ),
                  style: tt.bodySmall?.copyWith(
                    color: AppColors.textMuted(context),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final allDebts = ref.watch(allDebtsProvider).valueOrNull ?? const [];
    final wallets =
        ref.watch(walletsWithBalancesProvider).valueOrNull ?? const [];
    final pockets = ref.watch(allActivePocketsProvider).valueOrNull ?? const [];
    final expenseCategories =
        ref.watch(expenseCategoriesProvider).valueOrNull ?? const [];

    if (_settleWalletId == null && wallets.isNotEmpty) {
      _settleWalletId = wallets.first.wallet.id;
    }
    if (_expenseCategoryId == null && expenseCategories.isNotEmpty) {
      _expenseCategoryId =
          expenseCategories
              .where((c) => c.name.toLowerCase().contains('makanan'))
              .firstOrNull
              ?.id ??
          expenseCategories
              .where((c) => c.name.toLowerCase() == 'lainnya')
              .firstOrNull
              ?.id ??
          expenseCategories.first.id;
    }

    final personOpenDebts =
        allDebts
            .where(
              (d) =>
                  d.person.id == widget.person.id &&
                  d.debt.status == 'open' &&
                  d.remaining > 0,
            )
            .toList()
          ..sort((a, b) {
            final cmp = a.debt.createdAt.compareTo(b.debt.createdAt);
            return cmp != 0 ? cmp : a.debt.id.compareTo(b.debt.id);
          });

    final theyOweDebts = personOpenDebts
        .where((d) => d.debt.direction == 'they_owe')
        .toList();
    final iOweDebts = personOpenDebts
        .where((d) => d.debt.direction == 'i_owe')
        .toList();

    if (!_initializedSelection &&
        (theyOweDebts.isNotEmpty || iOweDebts.isNotEmpty)) {
      _initializedSelection = true;
      _selectedTheyOweIds.addAll(theyOweDebts.map((d) => d.debt.id));
      _selectedIOweIds.addAll(iOweDebts.map((d) => d.debt.id));
    }

    final selectedTheyOwe = theyOweDebts
        .where((d) => _selectedTheyOweIds.contains(d.debt.id))
        .toList();
    final selectedIOwe = iOweDebts
        .where((d) => _selectedIOweIds.contains(d.debt.id))
        .toList();

    final selectedTheyOweTotal = selectedTheyOwe.fold<int>(
      0,
      (sum, d) => sum + d.remaining,
    );
    final selectedIOweTotal = selectedIOwe.fold<int>(
      0,
      (sum, d) => sum + d.remaining,
    );
    final offsetAmount = math.min(selectedTheyOweTotal, selectedIOweTotal);
    final netAfterOffset = selectedTheyOweTotal - selectedIOweTotal;
    final remainder = netAfterOffset.abs();
    final theyOweMore = netAfterOffset > 0;
    final iOweMore = netAfterOffset < 0;

    final selectedSettleWallet = wallets
        .where((w) => w.wallet.id == _settleWalletId)
        .firstOrNull;

    final tt = Theme.of(context).textTheme;

    String netSummaryText;
    Color netSummaryColor;
    if (offsetAmount <= 0) {
      netSummaryText = 'Pilih minimal 1 piutang & 1 hutang saya';
      netSummaryColor = AppColors.textMuted(context);
    } else if (remainder == 0) {
      netSummaryText = 'Impas Rp 0';
      netSummaryColor = AppColors.income(context);
    } else if (theyOweMore) {
      netSummaryText =
          '${widget.person.name} masih berutang ${CurrencyFormatter.format(remainder)}';
      netSummaryColor = AppColors.income(context);
    } else {
      netSummaryText =
          'Kamu masih berutang ${CurrencyFormatter.format(remainder)}';
      netSummaryColor = AppColors.expense(context);
    }

    final canOffset = theyOweDebts.isNotEmpty && iOweDebts.isNotEmpty;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            NeobankSheetHeader(
              title: 'Potong Silang • ${widget.person.name}',
              subtitle: 'Imbangkan piutang dan hutang saya secara otomatis tanpa mengubah saldo dompet fisik.',
              padding: const EdgeInsets.fromLTRB(0, 4, 0, 14),
            ),
            if (!canOffset)
              NeobankCard(
                padding: const EdgeInsets.all(20),
                radius: 16,
                color: AppColors.surfaceSubtle(context),
                child: Text(
                  'Potong silang memerlukan minimal 1 piutang aktif dan 1 hutang aktif dengan ${widget.person.name}.',
                  style: tt.bodyMedium?.copyWith(
                    color: AppColors.textMuted(context),
                  ),
                ),
              )
            else ...[
              _buildDebtSection(
                context: context,
                title: 'Piutang dari ${widget.person.name}',
                isTheyOwe: true,
                items: theyOweDebts,
                selectedIds: _selectedTheyOweIds,
                selectedTotal: selectedTheyOweTotal,
              ),
              const SizedBox(height: 16),
              _buildDebtSection(
                context: context,
                title: 'Hutang Saya ke ${widget.person.name}',
                isTheyOwe: false,
                items: iOweDebts,
                selectedIds: _selectedIOweIds,
                selectedTotal: selectedIOweTotal,
              ),
              const SizedBox(height: 16),

              // Live Summary Card
              NeobankCard(
                padding: const EdgeInsets.all(16),
                radius: 16,
                color: AppColors.surfaceSubtle(context),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Piutang Terpilih',
                                style: tt.labelSmall?.copyWith(
                                  color: AppColors.textMuted(context),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                CurrencyFormatter.format(selectedTheyOweTotal),
                                style: tt.titleSmall?.copyWith(
                                  color: AppColors.income(context),
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.compare_arrows_rounded,
                          color: AppColors.accent(context),
                          size: 20,
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                'Hutang Saya',
                                style: tt.labelSmall?.copyWith(
                                  color: AppColors.textMuted(context),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                CurrencyFormatter.format(selectedIOweTotal),
                                style: tt.titleSmall?.copyWith(
                                  color: AppColors.expense(context),
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Divider(
                      height: 24,
                      thickness: 1,
                      color: AppColors.border(context),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Nilai Potong Silang', style: tt.titleSmall),
                        Text(
                          CurrencyFormatter.format(offsetAmount),
                          style: tt.titleMedium?.copyWith(
                            color: AppColors.accent(context),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sisa Bersih: ',
                          style: tt.bodySmall?.copyWith(
                            color: AppColors.textMuted(context),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            netSummaryText,
                            style: tt.bodySmall?.copyWith(
                              color: netSummaryColor,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Switch Catat Hutang Saya sebagai Pengeluaran (dompet tetap)
              NeobankCard(
                padding: EdgeInsets.zero,
                radius: 16,
                child: SwitchListTile(
                  title: const Text(
                    'Catat Hutang Saya sebagai Pengeluaran (dompet tetap)',
                  ),
                  subtitle: Text(
                    wallets.isEmpty
                        ? 'Tambahkan dompet terlebih dahulu untuk mencatat ke Laporan Pengeluaran.'
                        : 'Saldo fisik dompet tidak berubah, sementara Laporan Pengeluaran mencatat belanja ${CurrencyFormatter.format(offsetAmount)}.',
                  ),
                  value: _recordIOweAsExpense && wallets.isNotEmpty,
                  onChanged: wallets.isEmpty
                      ? null
                      : (v) => setState(() => _recordIOweAsExpense = v),
                ),
              ),
              if (_recordIOweAsExpense && wallets.isNotEmpty) ...[
                if (expenseCategories.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    key: ValueKey('offset_exp_cat_$_expenseCategoryId'),
                    initialValue: _expenseCategoryId,
                    decoration: const InputDecoration(
                      labelText: 'Kategori Pengeluaran',
                    ),
                    items: [
                      for (final c in expenseCategories)
                        DropdownMenuItem(value: c.id, child: Text(c.name)),
                    ],
                    onChanged: (v) => setState(() => _expenseCategoryId = v),
                  ),
                ],
                if (pockets.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int?>(
                    key: ValueKey('offset_exp_pocket_$_expensePocketId'),
                    initialValue: _expensePocketId,
                    decoration: const InputDecoration(
                      labelText: 'Pos Budget Pengeluaran (opsional)',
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
                            '${p.pocket.name} (${CurrencyFormatter.formatCompact(p.balance)})',
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() => _expensePocketId = v),
                  ),
                ],
              ],

              // Opsi sekaligus lunasi selisih bila remainder > 0
              if (remainder > 0 && offsetAmount > 0) ...[
                const SizedBox(height: 12),
                NeobankCard(
                  padding: EdgeInsets.zero,
                  radius: 16,
                  child: SwitchListTile(
                    title: Text(
                      'Sekaligus lunasi selisih ${CurrencyFormatter.format(remainder)} sekarang',
                    ),
                    subtitle: Text(
                      wallets.isEmpty
                          ? 'Tambahkan dompet terlebih dahulu untuk melunasi selisih.'
                          : (theyOweMore
                                ? '${widget.person.name} melunasi sisa ${CurrencyFormatter.format(remainder)} masuk ke dompet pilihan.'
                                : 'Kamu membayar sisa ${CurrencyFormatter.format(remainder)} ke ${widget.person.name} dari dompet pilihan.'),
                    ),
                    value: _settleRemainder && wallets.isNotEmpty,
                    onChanged: wallets.isEmpty
                        ? null
                        : (v) => setState(() => _settleRemainder = v),
                  ),
                ),
                if (_settleRemainder && wallets.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    key: ValueKey('offset_settle_wallet_$_settleWalletId'),
                    initialValue: _settleWalletId,
                    decoration: InputDecoration(
                      labelText: theyOweMore
                          ? 'Dompet Penerima Selisih'
                          : 'Dompet Pembayar Selisih',
                    ),
                    items: [
                      for (final wb in wallets)
                        DropdownMenuItem(
                          value: wb.wallet.id,
                          child: Text(
                            '${wb.wallet.name} (${CurrencyFormatter.formatCompact(wb.balance)})',
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() => _settleWalletId = v),
                  ),
                  if (selectedSettleWallet != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSubtle(context),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.border(context)),
                      ),
                      child: Text(
                        theyOweMore
                            ? 'Saldo ${selectedSettleWallet.wallet.name}: ${CurrencyFormatter.format(selectedSettleWallet.balance)} → ${CurrencyFormatter.format(selectedSettleWallet.balance + remainder)}'
                            : 'Saldo ${selectedSettleWallet.wallet.name}: ${CurrencyFormatter.format(selectedSettleWallet.balance)} → ${CurrencyFormatter.format(selectedSettleWallet.balance - remainder)}',
                        style: tt.bodySmall?.copyWith(
                          color: theyOweMore
                              ? AppColors.income(context)
                              : AppColors.expense(context),
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                  if (pockets.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int?>(
                      key: ValueKey('offset_settle_pocket_$_settlePocketId'),
                      initialValue: _settlePocketId,
                      decoration: const InputDecoration(
                        labelText: 'Pos Budget Selisih (opsional)',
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
                              '${p.pocket.name} (${CurrencyFormatter.formatCompact(p.balance)})',
                            ),
                          ),
                      ],
                      onChanged: (v) => setState(() => _settlePocketId = v),
                    ),
                  ],
                ],
              ],
              const SizedBox(height: 12),

              NeobankCard(
                padding: EdgeInsets.zero,
                radius: 16,
                child: ListTile(
                  leading: const Icon(Icons.calendar_today_rounded, size: 20),
                  title: const Text('Tanggal potong silang'),
                  trailing: Text(
                    AppDateUtils.formatShortDate(_occurredAt),
                    style: tt.bodyMedium?.copyWith(
                      color: AppColors.textMuted(context),
                    ),
                  ),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _occurredAt,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                    );
                    if (picked != null) setState(() => _occurredAt = picked);
                  },
                ),
              ),
              const SizedBox(height: 12),

              TextField(
                controller: _noteCtrl,
                decoration: InputDecoration(
                  labelText: 'Catatan (opsional)',
                  hintText: iOweMore
                      ? 'Contoh: Potong silang & cicil sisa ke ${widget.person.name}'
                      : 'Contoh: Imbang patungan dengan ${widget.person.name}',
                ),
              ),
              const SizedBox(height: 20),

              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: (_saving || offsetAmount <= 0)
                      ? null
                      : () => _submit(
                          selectedTheyOwe: selectedTheyOwe,
                          selectedIOwe: selectedIOwe,
                          selectedTheyOweTotal: selectedTheyOweTotal,
                          selectedIOweTotal: selectedIOweTotal,
                          wallets: wallets,
                        ),
                  icon: const Icon(Icons.compare_arrows_rounded, size: 18),
                  label: Text(
                    _saving
                        ? 'Menyimpan...'
                        : (_settleRemainder &&
                              remainder > 0 &&
                              offsetAmount > 0)
                        ? 'Potong Silang ${CurrencyFormatter.format(offsetAmount)} & Lunasi Selisih'
                        : 'Potong Silang ${CurrencyFormatter.format(offsetAmount)}',
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
