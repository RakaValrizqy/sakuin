import 'package:flutter/material.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/widgets/amount_text.dart';
import 'package:sakuin/core/widgets/category_icon.dart';

class TransactionTile extends StatelessWidget {
  const TransactionTile({
    super.key,
    required this.detail,
    this.onTap,
    this.onLongPress,
    this.onDelete,
    this.onDuplicate,
    this.onPinQuickItem,
    this.isSelected = false,
    this.selectionMode = false,
    this.enableSwipe = true,
    this.showDate = false,
  });

  final TransactionDetail detail;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onDelete;
  final VoidCallback? onDuplicate;
  final VoidCallback? onPinQuickItem;
  final bool isSelected;
  final bool selectionMode;
  final bool enableSwipe;
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final tx = detail.transaction;
    final tt = Theme.of(context).textTheme;
    final muted = AppColors.textMuted(context);
    final subtle = AppColors.textSubtle(context);
    final accent = AppColors.accent(context);
    final time = DateTime.fromMillisecondsSinceEpoch(tx.occurredAt).toLocal();

    final isTransfer = tx.type == 'transfer';
    final fromLabel = detail.pocketName != null
        ? '${detail.wallet.name} (${detail.pocketName})'
        : detail.wallet.name;
    final toLabel = detail.toPocketName != null
        ? '${detail.toWallet?.name ?? "-"} (${detail.toPocketName})'
        : (detail.toWallet?.name ?? '-');
    final title = isTransfer
        ? '$fromLabel → $toLabel'
        : (tx.itemName != null && tx.itemName!.trim().isNotEmpty
              ? tx.itemName!.trim()
              : (detail.category?.name ?? 'Transaksi'));

    final subtitleParts = <String>[];
    if (!isTransfer &&
        tx.merchantName != null &&
        tx.merchantName!.trim().isNotEmpty &&
        tx.merchantName!.trim().toLowerCase() != title.toLowerCase()) {
      subtitleParts.add(tx.merchantName!.trim());
    }
    if (!isTransfer) {
      subtitleParts.add(fromLabel);
    }
    if (!isTransfer &&
        detail.category != null &&
        tx.itemName != null &&
        tx.itemName!.trim().isNotEmpty &&
        subtitleParts.length < 2) {
      subtitleParts.add(detail.category!.name);
    }
    if (tx.note.isNotEmpty) {
      subtitleParts.add(tx.note);
    }
    subtitleParts.add(
      showDate
          ? '${AppDateUtils.formatShortDate(time)}, ${AppDateUtils.formatTime(time)}'
          : AppDateUtils.formatTime(time),
    );

    final hasQty = !isTransfer && tx.quantity > 1;
    final hasSplit = tx.splitGroupId != null;
    final hasAttachment =
        tx.attachmentPath != null && tx.attachmentPath!.isNotEmpty;
    final hasIndicators = hasQty || hasSplit || hasAttachment;
    final unitPrice = hasQty ? (tx.unitPrice ?? (tx.amount ~/ tx.quantity)) : 0;

    final tileContent = Material(
      color: isSelected ? AppColors.accentSoft(context) : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (selectionMode)
                Padding(
                  padding: const EdgeInsets.only(right: 14),
                  child: SizedBox(
                    width: 42,
                    height: 42,
                    child: Center(
                      child: Icon(
                        isSelected
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        color: isSelected ? accent : muted,
                        size: 24,
                      ),
                    ),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(right: 14),
                  child: CategoryIconBadge(
                    iconKey: isTransfer
                        ? 'admin_fee'
                        : (detail.category?.icon ?? 'other'),
                    colorValue: isTransfer
                        ? AppColors.transfer(context).toARGB32()
                        : (detail.category?.color ?? 0xFF64748B),
                    size: 42,
                    iconSize: 20,
                  ),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.titleSmall?.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitleParts.join(' • '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodySmall?.copyWith(
                        fontSize: 12.5,
                        color: muted,
                      ),
                    ),
                    if (hasIndicators) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (hasQty)
                            _MetaIndicatorPill(
                              label:
                                  '${tx.quantity}x @${CurrencyFormatter.formatCompact(unitPrice)}',
                            ),
                          if (hasSplit)
                            const _MetaIndicatorPill(
                              icon: Icons.call_split_rounded,
                              label: 'Pecahan',
                            ),
                          if (hasAttachment)
                            const _MetaIndicatorPill(
                              icon: Icons.attach_file_rounded,
                              label: 'Bukti',
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AmountText(
                    amount: tx.amount,
                    type: tx.type,
                    signed: !isTransfer,
                    style: tt.titleSmall?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (isTransfer && tx.fee > 0) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Admin ${CurrencyFormatter.formatCompact(tx.fee)}',
                      style: tt.labelSmall?.copyWith(
                        color: subtle,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ] else if (onPinQuickItem != null &&
                      !isTransfer &&
                      !selectionMode)
                    const SizedBox(height: 2),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (!enableSwipe || selectionMode) return tileContent;

    final transferColor = AppColors.transfer(context);
    final expenseColor = AppColors.expense(context);

    return Dismissible(
      key: ValueKey('tx_dismiss_${tx.id}'),
      background: Container(
        color: AppColors.transferContainer(context),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(
          children: [
            Icon(Icons.copy_rounded, color: transferColor, size: 20),
            const SizedBox(width: 8),
            Text(
              'Duplikat',
              style: tt.labelLarge?.copyWith(
                color: transferColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
      secondaryBackground: Container(
        color: AppColors.expenseContainer(context),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Text(
              'Hapus',
              style: tt.labelLarge?.copyWith(
                color: expenseColor,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.delete_outline_rounded, color: expenseColor, size: 20),
          ],
        ),
      ),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          onDuplicate?.call();
          return false;
        }
        if (direction == DismissDirection.endToStart) {
          onDelete?.call();
          return false;
        }
        return false;
      },
      child: tileContent,
    );
  }
}

class _MetaIndicatorPill extends StatelessWidget {
  const _MetaIndicatorPill({required this.label, this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final muted = AppColors.textMuted(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle(context),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11.5, color: muted),
            const SizedBox(width: 3),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: muted,
              height: 1.25,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
