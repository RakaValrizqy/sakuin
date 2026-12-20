import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/services/qris_sync_service.dart';
import 'package:sakuin/core/services/update_service.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/features/budget/budget_screen.dart';
import 'package:sakuin/features/category/category_list_screen.dart';
import 'package:sakuin/features/debt/debt_list_screen.dart';
import 'package:sakuin/features/qris/qris_inbox_screen.dart';
import 'package:sakuin/features/receipt/receipt_scanner_screen.dart';
import 'package:sakuin/features/receipt/statement_import_screen.dart';
import 'package:sakuin/features/recurring/recurring_screen.dart';
import 'package:sakuin/features/report/item_price_analytics_screen.dart';
import 'package:sakuin/features/settings/backup_screen.dart';
import 'package:sakuin/features/settings/settings_screen.dart';
import 'package:sakuin/features/template/template_list_screen.dart';
import 'package:sakuin/features/trust/trust_list_screen.dart';
import 'package:sakuin/features/trust/trust_providers.dart';

class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pendingQrisCount =
        ref.watch(pendingQrisDraftsProvider).valueOrNull?.length ?? 0;
    final openTrustCount = ref.watch(openTrustFundsProvider).length;
    final appVersion = ref.watch(appVersionInfoProvider).valueOrNull;
    final tt = Theme.of(context).textTheme;

    void push(Widget screen) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Menu & Fitur')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
        children: [
          const NeobankSectionHeader(
            title: 'Keuangan Bersama & Khusus',
            padding: EdgeInsets.fromLTRB(4, 8, 4, 12),
          ),
          NeobankGroupedCard(
            dividerIndent: 68,
            children: [
              _MoreHubTile(
                icon: Icons.handshake_outlined,
                title: 'Hutang & Piutang',
                subtitle: 'Pinjaman, cicilan, & saldo bersih per teman',
                onTap: () => push(const DebtListScreen()),
              ),
              _MoreHubTile(
                icon: Icons.account_balance_outlined,
                title: 'Dana Titipan',
                subtitle: 'Kelola uang titipan terpisah dari saldo pribadi',
                badge: openTrustCount > 0
                    ? NeobankStatusPill(
                        label: '$openTrustCount aktif',
                        color: AppColors.transfer(context),
                      )
                    : null,
                onTap: () => push(const TrustListScreen()),
              ),
            ],
          ),
          const NeobankSectionHeader(title: 'Otomatisasi & Cepat'),
          NeobankGroupedCard(
            dividerIndent: 68,
            children: [
              _MoreHubTile(
                icon: Icons.qr_code_2_rounded,
                title: 'Auto-Catat (Gmail & Notifikasi HP)',
                subtitle: 'Tarik transaksi QRIS, bank, & e-wallet otomatis',
                accentIcon: pendingQrisCount > 0,
                badge: pendingQrisCount > 0
                    ? NeobankStatusPill(
                        label: '$pendingQrisCount baru',
                        showDot: true,
                      )
                    : null,
                onTap: () => push(const QrisInboxScreen()),
              ),
              _MoreHubTile(
                icon: Icons.photo_filter_outlined,
                title: 'Import Screenshot Mutasi',
                subtitle: 'Deteksi riwayat Livin\', wondr, DANA, GoPay, dll.',
                onTap: () => push(const StatementImportScreen()),
              ),
              _MoreHubTile(
                icon: Icons.layers_outlined,
                title: 'Paket Transaksi',
                subtitle: 'Catat kombinasi belanja rutin dalam 1 ketukan',
                onTap: () => push(const TemplateListScreen()),
              ),
              _MoreHubTile(
                icon: Icons.document_scanner_outlined,
                title: 'Scan Struk & Split Bill',
                subtitle: 'Foto struk, bagi item per orang, & catat piutang',
                onTap: () => push(const ReceiptScannerScreen()),
              ),
              _MoreHubTile(
                icon: Icons.event_repeat_rounded,
                title: 'Transaksi Berulang',
                subtitle: 'Gaji, langganan, & cicilan terjadwal otomatis',
                onTap: () => push(const RecurringScreen()),
              ),
            ],
          ),
          const NeobankSectionHeader(title: 'Analitik & Master Data'),
          NeobankGroupedCard(
            dividerIndent: 68,
            children: [
              _MoreHubTile(
                icon: Icons.insights_rounded,
                title: 'Analitik Harga per Item',
                subtitle: 'Tren harga satuan, total qty, & perbandingan toko',
                onTap: () => push(const ItemPriceAnalyticsScreen()),
              ),
              _MoreHubTile(
                icon: Icons.pie_chart_outline_rounded,
                title: 'Anggaran Kategori',
                subtitle: 'Batas belanja bulanan & peringatan pemakaian',
                onTap: () => push(const BudgetScreen()),
              ),
              _MoreHubTile(
                icon: Icons.category_outlined,
                title: 'Kelola Kategori',
                subtitle: 'Ubah, arsipkan, atau tambah kategori kustom',
                onTap: () => push(const CategoryListScreen()),
              ),
            ],
          ),
          const NeobankSectionHeader(title: 'Pengaturan & Data'),
          NeobankGroupedCard(
            dividerIndent: 68,
            children: [
              _MoreHubTile(
                icon: Icons.settings_outlined,
                title: 'Pengaturan Aplikasi',
                subtitle: 'Periode gajian, tema, PIN & biometrik, pembaruan',
                onTap: () => push(const SettingsScreen()),
              ),
              _MoreHubTile(
                icon: Icons.backup_outlined,
                title: 'Cadangkan & Pulihkan',
                subtitle: 'Backup lokal berkala, ekspor JSON, & restore data',
                onTap: () => push(const BackupScreen()),
              ),
            ],
          ),
          const SizedBox(height: 28),
          Center(
            child: Text(
              appVersion != null
                  ? 'Sakuin v${appVersion.versionName} (Build ${appVersion.versionCode}) • 100% Offline'
                  : 'Sakuin • 100% Offline & Privat',
              style: tt.bodySmall?.copyWith(
                color: AppColors.textSubtle(context),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MoreHubTile extends StatelessWidget {
  const _MoreHubTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.badge,
    this.accentIcon = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? badge;
  final bool accentIcon;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final iconBg = accentIcon
        ? AppColors.accentSoft(context)
        : AppColors.surfaceSubtle(context);
    final iconFg = accentIcon
        ? AppColors.accent(context)
        : AppColors.textPrimary(context);

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(12),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 20, color: iconFg),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: tt.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: tt.bodySmall?.copyWith(
                      color: AppColors.textMuted(context),
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (badge != null) ...[const SizedBox(width: 10), badge!],
            const SizedBox(width: 6),
            Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: AppColors.textSubtle(context),
            ),
          ],
        ),
      ),
    );
  }
}
