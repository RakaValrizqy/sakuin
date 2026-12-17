import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/haptics.dart';
import 'package:sakuin/core/utils/quick_input_parser.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/features/transaction/transaction_form_sheet.dart';
import 'package:sakuin/features/transaction/transaction_providers.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

/// Membuka modal Catat Cepat 1 baris (100% offline) dari aksi cepat Beranda.
Future<void> showQuickNaturalInputSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) {
      final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
      final tt = Theme.of(ctx).textTheme;
      return Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const NeobankSheetHeader(
                title: 'Catat Cepat',
                subtitle:
                    'Ketik satu baris untuk catat transaksi secara offline',
                padding: EdgeInsets.fromLTRB(0, 4, 0, 16),
              ),
              QuickNaturalInputCard(
                autofocus: true,
                embedded: true,
                onSaved: () {
                  if (Navigator.of(ctx).canPop()) {
                    Navigator.of(ctx).pop();
                  }
                },
              ),
              const SizedBox(height: 12),
              Text(
                'Contoh: "2x kopi 18rb @kenangan gopay harian" atau "gaji 5jt bca"',
                style: tt.bodySmall?.copyWith(color: AppColors.textMuted(ctx)),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Kartu input cepat 1 baris (100% offline).
/// Contoh: "kopi susu 18rb @kopi kenangan gopay harian"
class QuickNaturalInputCard extends ConsumerStatefulWidget {
  const QuickNaturalInputCard({
    super.key,
    this.autofocus = false,
    this.embedded = false,
    this.onSaved,
  });

  final bool autofocus;
  final bool embedded;
  final VoidCallback? onSaved;

  @override
  ConsumerState<QuickNaturalInputCard> createState() =>
      _QuickNaturalInputCardState();
}

class _QuickNaturalInputCardState extends ConsumerState<QuickNaturalInputCard> {
  final _ctrl = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _quickSave(QuickParsedTransaction parsed) async {
    if (!parsed.canQuickSave || _saving) return;
    setState(() => _saving = true);
    try {
      final db = ref.read(appDatabaseProvider);
      final haptics = ref.read(settingsProvider).hapticsEnabled;
      final actions = ref.read(transactionActionsProvider);

      int? categoryId = parsed.categoryId;
      if (categoryId == null) {
        final cats = await db.getCategoriesByRecentUsage(parsed.type);
        if (cats.isNotEmpty) categoryId = cats.first.id;
      }

      final id = await actions.saveTransaction(
        type: parsed.type,
        amount: parsed.amount,
        quantity: parsed.quantity,
        unitPrice: parsed.unitPrice,
        walletId: parsed.walletId!,
        categoryId: categoryId,
        pocketId: parsed.pocketId,
        itemName: parsed.itemName,
        merchantName: parsed.merchantName,
        note: parsed.note,
        occurredAt: DateTime.now(),
      );
      final savedTx = await (db.select(
        db.transactions,
      )..where((t) => t.id.equals(id))).getSingleOrNull();

      AppHaptics.medium(haptics);
      _ctrl.clear();
      if (mounted) {
        FocusScope.of(context).unfocus();
        final label =
            parsed.itemName ?? parsed.merchantName ?? 'Transaksi Cepat';
        final messenger = ScaffoldMessenger.of(context);
        widget.onSaved?.call();
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                'Tersimpan: $label (${CurrencyFormatter.format(parsed.amount)})',
              ),
              action: savedTx == null
                  ? null
                  : SnackBarAction(
                      label: 'Urungkan',
                      onPressed: () => actions.deleteTransaction(savedTx),
                    ),
            ),
          );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openInForm(QuickParsedTransaction parsed) async {
    FocusScope.of(context).unfocus();
    final saved = await showTransactionFormSheet(
      context,
      prefillParsed: parsed,
    );
    if (saved == true && mounted) {
      _ctrl.clear();
      setState(() {});
      widget.onSaved?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final wallets =
        ref.watch(walletsWithBalancesProvider).valueOrNull ?? const [];
    final pockets = ref.watch(allActivePocketsProvider).valueOrNull ?? const [];
    final itemMemories = ref.watch(quickItemsProvider).valueOrNull ?? const [];
    final merchantMemories =
        ref.watch(merchantMemoryListProvider).valueOrNull ?? const [];
    final lastWalletId = ref.watch(
      settingsProvider.select((s) => s.lastWalletId),
    );

    final raw = _ctrl.text.trim();
    final parsed = raw.isEmpty
        ? null
        : QuickInputParser.parse(
            rawInput: raw,
            wallets: wallets,
            pockets: pockets,
            itemMemories: itemMemories,
            merchantMemories: merchantMemories,
            defaultWalletId: lastWalletId,
          );

    final tt = Theme.of(context).textTheme;
    final accent = AppColors.accent(context);
    final muted = AppColors.textMuted(context);

    final inputField = TextField(
      controller: _ctrl,
      autofocus: widget.autofocus,
      textInputAction: TextInputAction.done,
      style: tt.bodyMedium?.copyWith(color: AppColors.textPrimary(context)),
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) {
        if (parsed != null && parsed.canQuickSave) {
          _quickSave(parsed);
        }
      },
      decoration: InputDecoration(
        isDense: true,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        filled: false,
        contentPadding: const EdgeInsets.symmetric(vertical: 8),
        prefixIcon: Icon(Icons.bolt_rounded, color: accent, size: 20),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 32,
          minHeight: 32,
        ),
        hintText: 'Ketik: "2x kopi 18rb gopay harian"',
        hintStyle: tt.bodyMedium?.copyWith(color: muted),
        suffixIcon: raw.isNotEmpty
            ? IconButton(
                tooltip: 'Bersihkan',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close_rounded, size: 18, color: muted),
                onPressed: () {
                  _ctrl.clear();
                  setState(() {});
                },
              )
            : null,
      ),
    );

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.embedded)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.surfaceSubtle(context),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border(context), width: 1),
            ),
            child: inputField,
          )
        else
          inputField,
        if (parsed != null) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              NeobankStatusPill(
                icon: parsed.type == 'income'
                    ? Icons.south_west_rounded
                    : Icons.north_east_rounded,
                color: parsed.type == 'income'
                    ? AppColors.income(context)
                    : AppColors.expense(context),
                label: parsed.amount > 0
                    ? (parsed.quantity > 1 && parsed.unitPrice != null
                          ? '${parsed.quantity}x @${CurrencyFormatter.formatCompact(parsed.unitPrice!)} = ${CurrencyFormatter.format(parsed.amount)}'
                          : CurrencyFormatter.format(parsed.amount))
                    : 'Nominal belum terdeteksi',
              ),
              if (parsed.itemName != null)
                NeobankStatusPill(
                  icon: Icons.label_outline_rounded,
                  color: accent,
                  label: parsed.itemName!,
                ),
              if (parsed.merchantName != null)
                NeobankStatusPill(
                  icon: Icons.storefront_outlined,
                  color: AppColors.transfer(context),
                  label: parsed.merchantName!,
                ),
              if (parsed.walletName != null)
                NeobankStatusPill(
                  icon: Icons.account_balance_wallet_outlined,
                  color: AppColors.textPrimary(context),
                  backgroundColor: AppColors.surfaceSubtle(context),
                  label: parsed.pocketName != null
                      ? '${parsed.walletName} (${parsed.pocketName})'
                      : parsed.walletName!,
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _openInForm(parsed),
                  icon: const Icon(Icons.tune_rounded, size: 16),
                  label: const Text('Edit Form'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: parsed.canQuickSave && !_saving
                      ? () => _quickSave(parsed)
                      : null,
                  icon: _saving
                      ? SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.onAccent(context),
                          ),
                        )
                      : const Icon(Icons.check_rounded, size: 16),
                  label: const Text('Simpan'),
                ),
              ),
            ],
          ),
        ],
      ],
    );

    if (widget.embedded) return content;

    return NeobankCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: content,
    );
  }
}
