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

    // Default dompet: dompet setoran titipan terakhir jika masih aktif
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

    // Default kategori: Hadiah jika ada, lalu kategori pemasukan pertama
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
              final cs = Theme.of(ctx).colorScheme;
              final tt = Theme.of(ctx).textTheme;
              return Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  4,
                  20,
                  MediaQuery.of(ctx).viewInsets.bottom + 24,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Klaim Sisa Jadi Uang Saya', style: tt.titleLarge),
                      const SizedBox(height: 4),
                      Text(
                        'Sisa dana titipan (${CurrencyFormatter.format(summary.balance)}) yang diberikan ${summary.fund.ownerName} akan dicatat sebagai Pemasukan Pribadi & menambah Saldo Bebas Global. Saldo fisik dompet tetap (nol dobel hitung).',
                        style: tt.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 14),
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
                      const SizedBox(height: 10),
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
                        const SizedBox(height: 10),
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
                      const SizedBox(height: 10),
                      TextField(
                        controller: noteCtrl,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          labelText: 'Catatan (opsional)',
                          hintText: 'Mis. Sisa uang liburan dikasih Bunda',
                        ),
                      ),
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () async {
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
                          icon: const Icon(
                            Icons.calendar_today_rounded,
                            size: 16,
                          ),
                          label: Text(
                            'Tanggal klaim: ${AppDateUtils.formatDayDate(occurredAt)}',
                          ),
                        ),
                      ),
                      if (pockets.isNotEmpty)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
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
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: const Text(
                          'Tandai Dana Titipan selesai jika sisa menjadi Rp 0',
                        ),
                        value: autoCloseIfZero,
                        onChanged: (v) =>
                            setModalState(() => autoCloseIfZero = v ?? true),
                      ),
                      const SizedBox(height: 12),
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
                          icon: const Icon(Icons.volunteer_activism_rounded),
                          label: const Text('Klaim Jadi Pemasukan Pribadi'),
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
        title: const Text('Jadikan Nombok Sebagai Piutang?'),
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
            child: const Text('Jadikan Piutang'),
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
    final cs = Theme.of(context).colorScheme;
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
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          // 1. Kartu Ringkasan Utama
          Card(
            color: isOverdrawn
                ? AppColors.expenseContainer(context).withValues(alpha: 0.45)
                : fundColor.withValues(alpha: 0.14),
            child: Padding(
              padding: const EdgeInsets.all(18),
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
                              style: tt.labelLarge?.copyWith(
                                color: cs.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (fund.note.isNotEmpty)
                              Text(
                                fund.note,
                                style: tt.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: isOverdrawn
                              ? AppColors.expense(context)
                              : (isClosed
                                    ? cs.secondaryContainer
                                    : cs.primaryContainer),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          isOverdrawn
                              ? 'Nombok'
                              : (isClosed ? 'Selesai' : 'Aktif'),
                          style: tt.labelSmall?.copyWith(
                            color: isOverdrawn
                                ? Colors.white
                                : (isClosed
                                      ? cs.onSecondaryContainer
                                      : cs.onPrimaryContainer),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    isOverdrawn ? 'Nombok (Kurang)' : 'Sisa Dana Titipan',
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 2),
                  AmountText(
                    amount: isOverdrawn
                        ? summary.balance.abs()
                        : summary.balance,
                    type: isOverdrawn ? 'expense' : null,
                    style: tt.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (summary.depositTotal > 0) ...[
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: spendRatio,
                        minHeight: 7,
                        backgroundColor: cs.surface.withValues(alpha: 0.6),
                        color: isOverdrawn
                            ? AppColors.expense(context)
                            : fundColor,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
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
          ),
          const SizedBox(height: 12),

          // 2. Tombol Catat Cepat (+ Dana Masuk & - Pemakaian)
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
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Dana Masuk'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => showRecordToTrustFundSheet(
                    context,
                    initialFundId: fund.id,
                    initialEntryType: 'spend',
                    lockEntryType: true,
                  ),
                  icon: const Icon(Icons.shopping_bag_outlined),
                  label: const Text('Catat Pakai'),
                ),
              ),
            ],
          ),

          // 3. Penyelesaian Sisa Dana (Opsional: Kembalikan / Klaim / Jadikan Piutang)
          if (summary.balance > 0) ...[
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.auto_awesome_rounded,
                          size: 18,
                          color: cs.primary,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Selesaikan Sisa Dana (Opsional)',
                          style: tt.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Jika acara sudah selesai dan ada sisa, kembalikan ke ${fund.ownerName} atau klaim jadi uang pribadimu (bisa langsung dibagi ke Pos Budget!).',
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                    const SizedBox(height: 12),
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
                            icon: const Icon(Icons.reply_rounded, size: 18),
                            label: const Text('Kembalikan'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.tonalIcon(
                            onPressed: () =>
                                _showClaimSheet(context, ref, summary, entries),
                            icon: const Icon(
                              Icons.volunteer_activism_rounded,
                              size: 18,
                            ),
                            label: const Text('Klaim Jadi Uangku'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ] else if (summary.balance < 0) ...[
            const SizedBox(height: 14),
            Card(
              color: AppColors.warningContainer(context)
                  .withValues(alpha: 0.55),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          color: AppColors.warning(context),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Kamu nombok ${CurrencyFormatter.format(summary.balance.abs())}',
                            style: tt.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Pemakaian melebihi dana titipan masuk. Kamu bisa catat tambahan dana masuk saat diganti, atau langsung alihkan ke Piutang ${fund.ownerName}.',
                      style: tt.bodySmall,
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () =>
                            _convertOverdrawToDebt(context, ref, summary),
                        icon: const Icon(Icons.handshake_outlined),
                        label: Text('Jadikan Piutang ke ${fund.ownerName}'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],

          // 4. Riwayat Mutasi Dana Titipan
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Riwayat Mutasi (${entries.length})', style: tt.titleMedium),
              if (entries.isNotEmpty)
                TextButton.icon(
                  onPressed: () => ref
                      .read(trustActionsProvider)
                      .shareReport(summary, entries),
                  icon: const Icon(Icons.share_outlined, size: 16),
                  label: const Text('Kirim Rekap'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          entriesAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => Text('Gagal memuat riwayat: $e'),
            data: (list) {
              if (list.isEmpty) {
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: Text(
                        'Belum ada catatan mutasi. Ketuk "Dana Masuk" saat uang ditransfer, lalu "Catat Pakai" setiap dibelanjakan.',
                        textAlign: TextAlign.center,
                        style: tt.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                );
              }
              return Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (var i = 0; i < list.length; i++) ...[
                      if (i > 0) const Divider(height: 1),
                      _TrustEntryTile(
                        detail: list[i],
                        icon: _iconForEntryType(list[i].entry.entryType),
                        typeLabel: _labelForEntryType(list[i].entry.entryType),
                        onDelete: () =>
                            _confirmDeleteEntry(context, ref, list[i]),
                      ),
                    ],
                  ],
                ),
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
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
        const SizedBox(height: 2),
        Text(
          CurrencyFormatter.formatCompact(amount),
          style: tt.titleSmall?.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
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
    final cs = Theme.of(context).colorScheme;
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
        accent = cs.primary;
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

    return ListTile(
      onTap: hasAttachment
          ? () => showAttachmentViewerDialog(
              context,
              path: e.attachmentPath!,
              caption: e.title,
            )
          : null,
      leading: CircleAvatar(
        backgroundColor: accent.withValues(alpha: 0.14),
        child: Icon(icon, color: accent, size: 20),
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(
              e.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          if (hasAttachment) ...[
            const SizedBox(width: 4),
            Icon(Icons.attach_file_rounded, size: 15, color: cs.primary),
          ],
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            subParts.join(' • '),
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
          if (e.note.isNotEmpty)
            Text(
              e.note,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
            ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${isPositive ? '+' : '-'}${CurrencyFormatter.format(e.amount)}',
            style: tt.titleSmall?.copyWith(
              color: accent,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          IconButton(
            tooltip: 'Hapus',
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 18,
              color: cs.onSurfaceVariant,
            ),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}
