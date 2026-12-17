import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/utils/amount_parser.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/haptics.dart';
import 'package:sakuin/core/utils/thousands_input_formatter.dart';
import 'package:sakuin/core/widgets/category_icon.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/core/widgets/nominal_shortcut_bar.dart';
import 'package:sakuin/features/transaction/transaction_providers.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

Future<bool?> showTransferSheet(
  BuildContext context, {
  int? initialFromWalletId,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => TransferSheet(initialFromWalletId: initialFromWalletId),
  );
}

class TransferSheet extends ConsumerStatefulWidget {
  const TransferSheet({super.key, this.initialFromWalletId});

  final int? initialFromWalletId;

  @override
  ConsumerState<TransferSheet> createState() => _TransferSheetState();
}

class _TransferSheetState extends ConsumerState<TransferSheet> {
  final _amountCtrl = TextEditingController();
  final _feeCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  int? _fromWalletId;
  int? _toWalletId;
  int?
  _feePocketId; // Opsional: pos global yang menanggung biaya admin transfer
  DateTime _date = DateTime.now();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _fromWalletId = widget.initialFromWalletId;
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _feeCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = AmountParser.parse(_amountCtrl.text) ?? 0;
    final fee = _feeCtrl.text.trim().isEmpty
        ? 0
        : (AmountParser.parse(_feeCtrl.text) ?? 0);

    if (amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Masukkan nominal transfer lebih dari 0')),
      );
      return;
    }
    if (_fromWalletId == null || _toWalletId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih dompet asal dan tujuan')),
      );
      return;
    }
    if (_fromWalletId == _toWalletId) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Dompet asal & tujuan harus berbeda. Untuk pindah jatah amplop, gunakan menu "Pindah Pos" di Pos Budget.',
          ),
        ),
      );
      return;
    }

    setState(() => _saving = true);
    // Saat transfer antar dompet dengan Pos Global:
    // - Pokok transfer hanya memindahkan lokasi uang (tidak mengubah jatah Pos Global).
    // - Jika ada biaya admin > 0 & pengguna memilih Pos penanggung admin, set pocketId & toPocketId
    //   ke pos yang sama sehingga -(amount+fee) + amount = -fee (hanya biaya admin memotong pos!).
    final effectiveFeePocketId = fee > 0 ? _feePocketId : null;
    final db = ref.read(appDatabaseProvider);
    await db.saveTransactionWithMemory(
      type: 'transfer',
      amount: amount,
      walletId: _fromWalletId!,
      toWalletId: _toWalletId!,
      pocketId: effectiveFeePocketId,
      toPocketId: effectiveFeePocketId,
      fee: fee,
      note: _noteCtrl.text.trim(),
      occurredAt: _date,
      updateItemMemory: false,
    );
    ref.read(transactionRevisionProvider.notifier).state++;
    await ref.read(settingsProvider.notifier).setLastWalletId(_fromWalletId!);
    AppHaptics.light(ref.read(settingsProvider).hapticsEnabled);

    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final wallets =
        ref.watch(walletsWithBalancesProvider).valueOrNull ?? const [];
    final allPockets =
        ref.watch(allActivePocketsProvider).valueOrNull ?? const [];
    final haptics = ref.watch(settingsProvider.select((s) => s.hapticsEnabled));

    if (_fromWalletId == null && wallets.isNotEmpty) {
      _fromWalletId = wallets.first.wallet.id;
    } else if (_fromWalletId != null &&
        wallets.isNotEmpty &&
        !wallets.any((w) => w.wallet.id == _fromWalletId)) {
      _fromWalletId = wallets.first.wallet.id;
    }
    if (_toWalletId == null && wallets.isNotEmpty) {
      _toWalletId = wallets.length >= 2
          ? wallets
                .firstWhere(
                  (w) => w.wallet.id != _fromWalletId,
                  orElse: () => wallets.last,
                )
                .wallet
                .id
          : wallets.first.wallet.id;
    } else if (_toWalletId != null &&
        wallets.isNotEmpty &&
        !wallets.any((w) => w.wallet.id == _toWalletId)) {
      _toWalletId = wallets.first.wallet.id;
    }
    if (_feePocketId != null &&
        !allPockets.any((p) => p.pocket.id == _feePocketId)) {
      _feePocketId = null;
    }

    final parsedFee = AmountParser.parse(_feeCtrl.text) ?? 0;
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const NeobankSheetHeader(
              title: 'Transfer Antar Dompet',
              subtitle: 'Memindahkan lokasi uang antar dompet tanpa mengubah jatah Pos Budget',
              showDivider: true,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (wallets.length < 2) ...[
                    NeobankCard(
                      color: AppColors.expenseContainer(context),
                      borderColor: AppColors.expense(context)
                          .withValues(alpha: 0.30),
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            size: 20,
                            color: AppColors.expense(context),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Text(
                              'Minimal butuh 2 dompet aktif untuk melakukan transfer.',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    Text(
                      'Dari Dompet',
                      style: tt.labelMedium?.copyWith(color: muted),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<int>(
                      key: ValueKey('tr_from_$_fromWalletId'),
                      initialValue: _fromWalletId,
                      items: [
                        for (final wb in wallets)
                          DropdownMenuItem(
                            value: wb.wallet.id,
                            child: Row(
                              children: [
                                CategoryIconBadge(
                                  iconKey: wb.wallet.icon,
                                  colorValue: wb.wallet.color,
                                  size: 28,
                                  iconSize: 15,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    wb.wallet.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Text(
                                  CurrencyFormatter.format(wb.balance),
                                  style: tt.bodySmall?.copyWith(
                                    color: muted,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                      onChanged: (v) => setState(() => _fromWalletId = v),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Ke Dompet',
                      style: tt.labelMedium?.copyWith(color: muted),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<int>(
                      key: ValueKey('tr_to_$_toWalletId'),
                      initialValue: _toWalletId,
                      items: [
                        for (final wb in wallets)
                          DropdownMenuItem(
                            value: wb.wallet.id,
                            child: Row(
                              children: [
                                CategoryIconBadge(
                                  iconKey: wb.wallet.icon,
                                  colorValue: wb.wallet.color,
                                  size: 28,
                                  iconSize: 15,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    wb.wallet.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Text(
                                  CurrencyFormatter.format(wb.balance),
                                  style: tt.bodySmall?.copyWith(
                                    color: muted,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                      onChanged: (v) => setState(() => _toWalletId = v),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _amountCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [ThousandsSeparatorInputFormatter()],
                      decoration: const InputDecoration(
                        labelText: 'Nominal transfer',
                        prefixText: 'Rp ',
                        hintText: '500.000',
                      ),
                    ),
                    const SizedBox(height: 8),
                    NominalShortcutBar(
                      controller: _amountCtrl,
                      hapticsEnabled: haptics,
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _feeCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [ThousandsSeparatorInputFormatter()],
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Biaya admin (opsional)',
                        prefixText: 'Rp ',
                        hintText: '2.500',
                      ),
                    ),
                    if (parsedFee > 0 && allPockets.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<int?>(
                        key: ValueKey('tr_fee_pocket_$_feePocketId'),
                        initialValue: _feePocketId,
                        decoration: const InputDecoration(
                          labelText:
                              'Potong biaya admin dari Pos Budget (opsional)',
                        ),
                        items: [
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Text('Saldo Bebas Global'),
                          ),
                          for (final p in allPockets)
                            DropdownMenuItem<int?>(
                              value: p.pocket.id,
                              child: Text(
                                '${p.pocket.name} (${CurrencyFormatter.formatCompact(p.balance)})',
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(() => _feePocketId = v),
                      ),
                    ],
                    const SizedBox(height: 14),
                    TextField(
                      controller: _noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Catatan (opsional)',
                        hintText: 'Contoh: Top-up GoPay',
                      ),
                    ),
                    const SizedBox(height: 14),
                    NeobankCard(
                      color: AppColors.surfaceSubtle(context),
                      radius: 14,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _date,
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) {
                          setState(() {
                            _date = DateTime(
                              picked.year,
                              picked.month,
                              picked.day,
                              _date.hour,
                              _date.minute,
                            );
                          });
                        }
                      },
                      child: Row(
                        children: [
                          Icon(
                            Icons.calendar_today_rounded,
                            size: 18,
                            color: muted,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text('Tanggal', style: tt.bodyMedium),
                          ),
                          Text(
                            AppDateUtils.formatDayDate(_date),
                            style: tt.titleSmall,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _saving ? null : _save,
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: const Text('Simpan Transfer'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
