import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/utils/amount_parser.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/haptics.dart';
import 'package:sakuin/core/utils/thousands_input_formatter.dart';
import 'package:sakuin/core/widgets/amount_text.dart';
import 'package:sakuin/core/widgets/attachment_picker_card.dart';
import 'package:sakuin/core/widgets/category_icon.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/core/widgets/nominal_shortcut_bar.dart';
import 'package:sakuin/features/category/category_providers.dart';
import 'package:sakuin/features/debt/debt_detail_screen.dart';
import 'package:sakuin/features/trust/trust_form_sheet.dart';
import 'package:sakuin/features/trust/trust_providers.dart';
import 'package:sakuin/features/wallet/income_allocation_sheet.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

class TrustDetailScreen extends ConsumerWidget {
  const TrustDetailScreen({super.key, required this.fundId});

  final int fundId;

  Future<void> _showClaimSheet(
    BuildContext context,
    WidgetRef ref,
    TrustFundWithSummary summary,
    List<TrustEntryDetail> entries,
  ) async {
    final wallets =
        ref.read(walletsWithBalancesProvider).valueOrNull ?? const [];
    if (wallets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Buat minimal 1 dompet terlebih dahulu')),
      );
      return;
    }
    final incomeCats =
        ref.read(incomeCategoriesProvider).valueOrNull ?? const [];
    final pockets = ref.read(allActivePocketsProvider).valueOrNull ?? const [];
    final haptics = ref.read(settingsProvider).hapticsEnabled;

    final latestDepositWalletId = entries
        .where(
          (e) => e.entry.entryType == 'deposit' && e.entry.walletId != null,
        )
        .firstOrNull
        ?.entry
        .walletId;
    var walletId =
        (latestDepositWalletId != null &&
            wallets.any((w) => w.wallet.id == latestDepositWalletId))
        ? latestDepositWalletId
        : wallets.first.wallet.id;

    int? categoryId =
        incomeCats
            .where((c) => c.name.toLowerCase().contains('hadiah'))
            .firstOrNull
            ?.id ??
        (incomeCats.isNotEmpty ? incomeCats.first.id : null);

    final amountCtrl = TextEditingController(
      text: CurrencyFormatter.format(summary.balance, withSymbol: false),
    );
    final itemCtrl = TextEditingController(
      text: 'Sisa titipan: ${summary.fund.title}',
    );
    final noteCtrl = TextEditingController();
    var occurredAt = DateTime.now();
    var splitPercentAfter = pockets.isNotEmpty;
    var autoCloseIfZero = true;

    final result =
        await showModalBottomSheet<
          ({int claimedAmount, int walletId, String itemTitle, bool splitAfter})
        >(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, setModalState) {
              final tt = Theme.of(ctx).textTheme;
              return Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  0,
                  20,
                  MediaQuery.of(ctx).viewInsets.bottom + 24,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const NeobankSheetHeader(
                        title: 'Klaim jadi Pemasukan',
                        padding: EdgeInsets.fromLTRB(0, 4, 0, 14),
                      ),
                      NeobankCard(
                        padding: const EdgeInsets.all(14),
                        radius: 14,
                        color: AppColors.surfaceSubtle(ctx),
                        child: Text(
                          'Sisa dana titipan (${CurrencyFormatter.format(summary.balance)}) yang diberikan ${summary.fund.ownerName} akan dicatat sebagai Pemasukan Pribadi & menambah Saldo Bebas Global. Saldo fisik dompet tetap.',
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
                        decoration: const InputDecoration(
                          labelText: 'Nominal yang diklaim',
                          prefixText: 'Rp ',
                        ),
                        onChanged: (_) => setModalState(() {}),
                      ),
                      const SizedBox(height: 8),
                      NominalShortcutBar(
                        controller: amountCtrl,
                        hapticsEnabled: haptics,
                        onChanged: () => setModalState(() {}),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: itemCtrl,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          labelText: 'Nama pemasukan',
                          prefixIcon: Icon(Icons.card_giftcard_rounded),
                        ),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<int>(
                        initialValue: walletId,
                        decoration: const InputDecoration(
                          labelText: 'Dompet lokasi uang saat ini',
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
                      if (incomeCats.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<int?>(
                          initialValue: categoryId,
                          decoration: const InputDecoration(
                            labelText: 'Kategori Pemasukan',
                          ),
                          items: [
                            for (final c in incomeCats)
                              DropdownMenuItem<int?>(
                                value: c.id,
                                child: Text(c.name),
                              ),
                          ],
                          onChanged: (v) => setModalState(() => categoryId = v),
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextField(
                        controller: noteCtrl,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          labelText: 'Catatan (opsional)',
                          hintText: 'Mis. Sisa uang liburan dikasih Bunda',
                        ),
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
                            title: const Text('Tanggal klaim'),
                            trailing: Text(
                              AppDateUtils.formatDayDate(occurredAt),
                              style: tt.bodyMedium?.copyWith(
                                color: AppColors.textMuted(ctx),
                              ),
                            ),
                            onTap: () async {
                              final picked = await showDatePicker(
                                context: ctx,
                                initialDate: occurredAt,
                                firstDate: DateTime(2020),
                                lastDate: DateTime.now().add(
                                  const Duration(days: 365),
                                ),
                              );
                              if (picked != null) {
                                setModalState(() {
                                  occurredAt = DateTime(
                                    picked.year,
                                    picked.month,
                                    picked.day,
                                    occurredAt.hour,
                                    occurredAt.minute,
                                  );
                                });
                              }
                            },
                          ),
                          if (pockets.isNotEmpty)
                            CheckboxListTile(
                              controlAffinity: ListTileControlAffinity.leading,
                              title: const Text(
                                'Bagi pemasukan ini per persentase (%) ke Pos Budget Global',
                              ),
                              value: splitPercentAfter,
                              onChanged: (v) => setModalState(
                                () => splitPercentAfter = v ?? false,
                              ),
                            ),
                          CheckboxListTile(
                            controlAffinity: ListTileControlAffinity.leading,
                            title: const Text(
                              'Tandai Dana Titipan selesai jika sisa menjadi Rp 0',
                            ),
                            value: autoCloseIfZero,
                            onChanged: (v) => setModalState(
                              () => autoCloseIfZero = v ?? true,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: () async {
                            final amt =
                                AmountParser.parse(amountCtrl.text) ?? 0;
                            if (amt <= 0) {
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                const SnackBar(
                                  content: Text('Masukkan nominal klaim > 0'),
                                ),
                              );
                              return;
                            }
                            if (amt > summary.balance) {
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Nominal klaim melebihi sisa dana titipan (${CurrencyFormatter.format(summary.balance)})',
                                  ),
                                ),
                              );
                              return;
                            }
                            await ref
                                .read(trustActionsProvider)
                                .claimRemainderAsIncome(
                                  trustFundId: summary.fund.id,
                                  amount: amt,
                                  walletId: walletId,
                                  categoryId: categoryId,
                                  itemName: itemCtrl.text.trim(),
                                  note: noteCtrl.text.trim(),
                                  occurredAt: occurredAt,
                                  autoCloseIfZero: autoCloseIfZero,
                                );
                            AppHaptics.medium(haptics);
                            if (ctx.mounted) {
                              Navigator.pop(ctx, (
                                claimedAmount: amt,
                                walletId: walletId,
                                itemTitle: itemCtrl.text.trim(),
                                splitAfter: splitPercentAfter,
                              ));
                            }
                          },
                          icon: const Icon(
                            Icons.volunteer_activism_rounded,
                            size: 18,
                          ),
                          label: const Text('Klaim jadi Pemasukan Pribadi'),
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
    itemCtrl.dispose();
    noteCtrl.dispose();

    if (result != null && context.mounted) {
      final currentPockets =
          ref.read(allActivePocketsProvider).valueOrNull ?? const [];
      if (result.splitAfter && currentPockets.isNotEmpty) {
        final wName =
            wallets
                .where((w) => w.wallet.id == result.walletId)
                .firstOrNull
                ?.wallet
                .name ??
            'Dompet';
        await showIncomePercentageAllocationSheet(
          context,
          walletId: result.walletId,
          walletName: wName,
          incomeAmount: result.claimedAmount,
          pockets: currentPockets,
          incomeTitle: result.itemTitle,
        );
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Klaim ${CurrencyFormatter.format(result.claimedAmount)} tercatat sebagai Pemasukan Pribadi',
            ),
          ),
        );
      }
    }
  }

  Future<void> _convertOverdrawToDebt(
    BuildContext context,
    WidgetRef ref,
    TrustFundWithSummary summary,
  ) async {
    final nombok = summary.balance.abs();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Alihkan Nombok ke Piutang?'),
        content: Text(
          'Kekurangan sebesar ${CurrencyFormatter.format(nombok)} akan dicatat sebagai Piutang kepada ${summary.fund.ownerName} (mereka berutang kepadamu) tanpa memotong saldo dompet dua kali, dan saldo Dana Titipan ini menjadi Rp 0 (Selesai).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Alihkan ke Piutang'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;

    final res = await ref
        .read(trustActionsProvider)
        .convertOverdrawToDebt(trustFundId: summary.fund.id);
    AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Nombok ${CurrencyFormatter.format(nombok)} dialihkan ke Piutang ${summary.fund.ownerName}',
        ),
        action: SnackBarAction(
          label: 'Lihat Piutang',
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => DebtDetailScreen(debtId: res.debtId),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDeleteEntry(
    BuildContext context,
    WidgetRef ref,
    TrustEntryDetail item,
  ) async {
    final e = item.entry;
    String extra = '';
    if (e.entryType == 'claim') {
      extra = '\n\nTransaksi Pemasukan Pribadi yang terbentuk dari klaim ini juga akan ikut dihapus.';
    } else if (e.entryType == 'convert_debt') {
      extra = '\n\nCatatan Piutang yang terbentuk dari konversi nombok ini juga akan ikut dihapus.';
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Catatan Titipan?'),
        content: Text(
          'Hapus "${e.title}" sebesar ${CurrencyFormatter.format(e.amount)}? Saldo dompet dan sisa dana titipan akan disesuaikan otomatis.$extra',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(trustActionsProvider).deleteEntry(e.id);
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Catatan titipan dihapus')));
    }
  }

  Future<void> _confirmDeleteFund(
    BuildContext context,
    WidgetRef ref,
    TrustFundWithSummary summary,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Hapus "${summary.fund.title}"?'),
        content: const Text(
          'Seluruh catatan masuk/pakai/klaim pada dana titipan ini akan dihapus permanen dan saldo dompet yang terpengaruh akan dikembalikan seperti semula.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus Permanen'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(trustActionsProvider).deleteFund(summary.fund.id);
    if (context.mounted) {
      Navigator.of(context).pop();
    }
  }

  IconData _iconForEntryType(String type) {
    switch (type) {
      case 'deposit':
        return Icons.south_west_rounded;
      case 'spend':
        return Icons.north_east_rounded;
      case 'refund':
        return Icons.reply_rounded;
      case 'claim':
        return Icons.volunteer_activism_rounded;
      case 'convert_debt':
        return Icons.handshake_outlined;
      default:
        return Icons.receipt_long_rounded;
    }
  }

  String _labelForEntryType(String type) {
    switch (type) {
      case 'deposit':
        return 'Dana Masuk';
      case 'spend':
        return 'Pemakaian';
      case 'refund':
        return 'Dikembalikan';
      case 'claim':
        return 'Diklaim Jadi Pemasukan';
      case 'convert_debt':
        return 'Dialihkan ke Piutang';
      default:
        return 'Mutasi';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allFunds = ref.watch(allTrustFundsProvider).valueOrNull ?? const [];
    final summary = allFunds.where((f) => f.fund.id == fundId).firstOrNull;
    final entriesAsync = ref.watch(trustEntriesProvider(fundId));
    final tt = Theme.of(context).textTheme;

    if (summary == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Dana Titipan')),
        body: const Center(child: Text('Dana titipan tidak ditemukan')),
      );
    }

    final fund = summary.fund;
    final entries = entriesAsync.valueOrNull ?? const [];
    final isClosed = fund.status == 'closed';
    final isOverdrawn = summary.balance < 0;
    final fundColor = Color(fund.color);
    final settledTotal = summary.refundTotal + summary.claimTotal;
    final spendRatio = summary.depositTotal > 0
        ? (summary.spendTotal / summary.depositTotal).clamp(0.0, 1.0)
        : 0.0;

    return Scaffold(
      appBar: AppBar(
        title: Text(fund.title),
        actions: [
          IconButton(
            tooltip: 'Bagikan rekap ke WhatsApp',
            icon: const Icon(Icons.share_rounded),
            onPressed: () =>
                ref.read(trustActionsProvider).shareReport(summary, entries),
          ),
          PopupMenuButton<String>(
            onSelected: (value) async {
              if (value == 'edit') {
                await showTrustFundFormSheet(context, existing: fund);
              } else if (value == 'toggle_status') {
                await ref
                    .read(trustActionsProvider)
                    .setStatus(fund.id, isClosed ? 'open' : 'closed');
              } else if (value == 'delete') {
                await _confirmDeleteFund(context, ref, summary);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'edit',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.edit_outlined),
                  title: Text('Edit info titipan'),
                ),
              ),
              PopupMenuItem(
                value: 'toggle_status',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    isClosed
                        ? Icons.lock_open_rounded
                        : Icons.check_circle_outline_rounded,
                  ),
                  title: Text(
                    isClosed ? 'Buka kembali (Aktif)' : 'Tandai selesai',
                  ),
                ),
              ),
              const PopupMenuItem(
                value: 'delete',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.delete_outline_rounded),
                  title: Text('Hapus permanen'),
                ),
              ),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 48),
        children: [
          // 1. Kartu Ringkasan Utama
          NeobankCard(
            padding: const EdgeInsets.all(20),
            borderColor: isOverdrawn
                ? AppColors.expense(context).withValues(alpha: 0.35)
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CategoryIconBadge(
                      iconKey: fund.icon,
                      colorValue: fund.color,
                      size: 44,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Milik ${fund.ownerName}',
                            style: tt.titleSmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (fund.note.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              fund.note,
                              style: tt.bodySmall?.copyWith(
                                color: AppColors.textMuted(context),
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    NeobankStatusPill(
                      label: isOverdrawn
                          ? 'Nombok'
                          : (isClosed ? 'Selesai' : 'Aktif'),
                      color: isOverdrawn
                          ? AppColors.expense(context)
                          : (isClosed
                                ? AppColors.textMuted(context)
                                : AppColors.accent(context)),
                      showDot: true,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                NeobankStatusPill(
                  label: 'Terpisah dari saldo pribadi',
                  icon: Icons.shield_outlined,
                  color: AppColors.textMuted(context),
                  backgroundColor: AppColors.surfaceSubtle(context),
                ),
                const SizedBox(height: 18),
                Text(
                  isOverdrawn ? 'Nombok (Kurang)' : 'Sisa Dana Titipan',
                  style: tt.labelMedium?.copyWith(
                    color: AppColors.textMuted(context),
                  ),
                ),
                const SizedBox(height: 4),
                AmountText(
                  amount: isOverdrawn ? summary.balance.abs() : summary.balance,
                  type: isOverdrawn ? 'expense' : null,
                  style: tt.headlineMedium,
                ),
                if (summary.depositTotal > 0) ...[
                  const SizedBox(height: 14),
                  NeobankProgressBar(
                    value: spendRatio,
                    height: 6,
                    color: isOverdrawn ? AppColors.expense(context) : fundColor,
                  ),
                ],
                Divider(
                  height: 28,
                  thickness: 1,
                  color: AppColors.border(context),
                ),
                Row(
                  children: [
                    Expanded(
                      child: _MiniMetric(
                        label: 'Dana Masuk',
                        amount: summary.depositTotal,
                        color: AppColors.income(context),
                      ),
                    ),
                    Expanded(
                      child: _MiniMetric(
                        label: 'Terpakai',
                        amount: summary.spendTotal,
                        color: AppColors.expense(context),
                      ),
                    ),
                    Expanded(
                      child: _MiniMetric(
                        label: summary.convertDebtTotal > 0
                            ? 'Ke Piutang'
                            : 'Kembali/Klaim',
                        amount: summary.convertDebtTotal > 0
                            ? summary.convertDebtTotal
                            : settledTotal,
                        color: AppColors.transfer(context),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 2. Tombol Catat Cepat (Tambah Dana & Catat Pemakaian)
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: () => showRecordToTrustFundSheet(
                    context,
                    initialFundId: fund.id,
                    initialEntryType: 'deposit',
                    lockEntryType: true,
                  ),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Tambah Dana'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => showRecordToTrustFundSheet(
                    context,
                    initialFundId: fund.id,
                    initialEntryType: 'spend',
                    lockEntryType: true,
                  ),
                  icon: const Icon(Icons.shopping_bag_outlined, size: 18),
                  label: const Text('Catat Pemakaian'),
                ),
              ),
            ],
          ),

          // 3. Penyelesaian Sisa Dana (Kembalikan Sisa / Klaim jadi Pemasukan / Alihkan Nombok ke Piutang)
          if (summary.balance > 0) ...[
            const SizedBox(height: 16),
            NeobankCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.task_alt_rounded,
                        size: 18,
                        color: AppColors.accent(context),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Selesaikan Sisa Dana (Opsional)',
                        style: tt.titleSmall,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Jika acara sudah selesai dan ada sisa, kembalikan ke ${fund.ownerName} atau klaim jadi pemasukan pribadimu.',
                    style: tt.bodySmall?.copyWith(
                      color: AppColors.textMuted(context),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => showRecordToTrustFundSheet(
                            context,
                            initialFundId: fund.id,
                            initialEntryType: 'refund',
                            initialAmount: summary.balance,
                            initialTitle:
                                'Kembalikan sisa ke ${fund.ownerName}',
                            lockEntryType: true,
                          ),
                          icon: const Icon(Icons.reply_rounded, size: 17),
                          label: const Text('Kembalikan Sisa'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: () =>
                              _showClaimSheet(context, ref, summary, entries),
                          icon: const Icon(
                            Icons.volunteer_activism_rounded,
                            size: 17,
                          ),
                          label: const Text('Klaim jadi Pemasukan'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ] else if (summary.balance < 0) ...[
            const SizedBox(height: 16),
            NeobankCard(
              padding: const EdgeInsets.all(16),
              borderColor: AppColors.warning(context).withValues(alpha: 0.4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 20,
                        color: AppColors.warning(context),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Kamu nombok ${CurrencyFormatter.format(summary.balance.abs())}',
                          style: tt.titleSmall?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Pemakaian melebihi dana titipan masuk. Catat tambahan dana masuk saat diganti, atau alihkan ke Piutang ${fund.ownerName}.',
                    style: tt.bodySmall?.copyWith(
                      color: AppColors.textMuted(context),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () =>
                          _convertOverdrawToDebt(context, ref, summary),
                      icon: const Icon(Icons.handshake_outlined, size: 18),
                      label: const Text('Alihkan Nombok ke Piutang'),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // 4. Riwayat Mutasi Dana Titipan
          NeobankSectionHeader(
            title: 'Riwayat Mutasi (${entries.length})',
            trailingLabel: entries.isNotEmpty ? 'Kirim Rekap' : null,
            onTrailingTap: entries.isNotEmpty
                ? () => ref
                      .read(trustActionsProvider)
                      .shareReport(summary, entries)
                : null,
          ),
          entriesAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => Text('Gagal memuat riwayat: $e'),
            data: (list) {
              if (list.isEmpty) {
                return NeobankCard(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: Text(
                      'Belum ada catatan mutasi. Ketuk "Tambah Dana" saat uang ditransfer, lalu "Catat Pemakaian" setiap dibelanjakan.',
                      textAlign: TextAlign.center,
                      style: tt.bodyMedium?.copyWith(
                        color: AppColors.textMuted(context),
                      ),
                    ),
                  ),
                );
              }
              return NeobankGroupedCard(
                dividerIndent: 68,
                children: [
                  for (final detail in list)
                    _TrustEntryTile(
                      detail: detail,
                      icon: _iconForEntryType(detail.entry.entryType),
                      typeLabel: _labelForEntryType(detail.entry.entryType),
                      onDelete: () => _confirmDeleteEntry(context, ref, detail),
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

class _MiniMetric extends StatelessWidget {
  const _MiniMetric({
    required this.label,
    required this.amount,
    required this.color,
  });

  final String label;
  final int amount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: tt.labelSmall?.copyWith(color: AppColors.textMuted(context)),
        ),
        const SizedBox(height: 4),
        Text(
          CurrencyFormatter.formatCompact(amount),
          style: tt.titleSmall?.copyWith(
            color: color,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _TrustEntryTile extends StatelessWidget {
  const _TrustEntryTile({
    required this.detail,
    required this.icon,
    required this.typeLabel,
    required this.onDelete,
  });

  final TrustEntryDetail detail;
  final IconData icon;
  final String typeLabel;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final e = detail.entry;
    final tt = Theme.of(context).textTheme;
    final isPositive = detail.fundDelta >= 0;

    Color accent;
    switch (e.entryType) {
      case 'deposit':
        accent = AppColors.income(context);
        break;
      case 'spend':
        accent = AppColors.expense(context);
        break;
      case 'refund':
        accent = AppColors.transfer(context);
        break;
      case 'claim':
        accent = AppColors.accent(context);
        break;
      default:
        accent = AppColors.warning(context);
    }

    final dt = DateTime.fromMillisecondsSinceEpoch(e.occurredAt).toLocal();
    final subParts = <String>[
      typeLabel,
      if (e.quantity > 1)
        '${e.quantity}x @${CurrencyFormatter.format(e.unitPrice ?? (e.amount ~/ e.quantity))}',
      if (detail.walletName != null) detail.walletName!,
      if (e.merchantName != null &&
          e.merchantName!.trim().isNotEmpty &&
          e.merchantName!.trim().toLowerCase() != e.title.trim().toLowerCase())
        e.merchantName!.trim(),
      AppDateUtils.formatDayDate(dt),
    ];
    final hasAttachment =
        e.attachmentPath != null && e.attachmentPath!.trim().isNotEmpty;

    return InkWell(
      onTap: hasAttachment
          ? () => showAttachmentViewerDialog(
              context,
              path: e.attachmentPath!,
              caption: e.title,
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: accent.withValues(
                  alpha: AppColors.isDark(context) ? 0.14 : 0.10,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              alignment: Alignment.center,
              child: Icon(icon, color: accent, size: 19),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          e.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tt.titleSmall,
                        ),
                      ),
                      if (hasAttachment) ...[
                        const SizedBox(width: 4),
                        Icon(
                          Icons.attach_file_rounded,
                          size: 15,
                          color: AppColors.accent(context),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subParts.join(' • '),
                    style: tt.bodySmall?.copyWith(
                      color: AppColors.textMuted(context),
                    ),
                  ),
                  if (e.note.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      e.note,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.labelSmall?.copyWith(
                        color: AppColors.textMuted(context),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${isPositive ? '+' : '-'}${CurrencyFormatter.format(e.amount)}',
              style: tt.titleSmall?.copyWith(
                color: accent,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            IconButton(
              tooltip: 'Hapus',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.delete_outline_rounded,
                size: 18,
                color: AppColors.textMuted(context),
              ),
              onPressed: onDelete,
            ),
          ],
        ),
      ),
    );
  }
}
