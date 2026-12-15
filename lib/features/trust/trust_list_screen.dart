import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/widgets/amount_text.dart';
import 'package:sakuin/core/widgets/category_icon.dart';
import 'package:sakuin/core/widgets/empty_state.dart';
import 'package:sakuin/features/trust/trust_detail_screen.dart';
import 'package:sakuin/features/trust/trust_form_sheet.dart';
import 'package:sakuin/features/trust/trust_providers.dart';

class TrustListScreen extends ConsumerStatefulWidget {
  const TrustListScreen({super.key});

  @override
  ConsumerState<TrustListScreen> createState() => _TrustListScreenState();
}

class _TrustListScreenState extends ConsumerState<TrustListScreen> {
  String _tab = 'open'; // 'open' | 'closed'

  Future<void> _openCreate() async {
    final createdId = await showTrustFundFormSheet(context);
    if (createdId != null && mounted) {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => TrustDetailScreen(fundId: createdId)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final allAsync = ref.watch(allTrustFundsProvider);
    final totalTrustBalance = ref.watch(totalTrustBalanceProvider);
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Dana Titipan')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCreate,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Titipan Baru'),
      ),
      body: allAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Gagal memuat dana titipan: $e')),
        data: (all) {
          final openFunds = all.where((f) => f.fund.status == 'open').toList();
          final closedFunds = all
              .where((f) => f.fund.status == 'closed')
              .toList();
          final shown = _tab == 'open' ? openFunds : closedFunds;

          if (all.isEmpty) {
            return EmptyState(
              icon: Icons.card_travel_rounded,
              title: 'Belum ada Dana Titipan',
              subtitle: 'Catat uang titipan orang lain (mis. liburan keluarga, jastip, kas bersama) agar saldo rekeningmu tetap akurat tanpa mencampuri laporan keuangan pribadimu.',
              actionLabel: 'Buat Dana Titipan',
              onAction: _openCreate,
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
            children: [
              // Ringkasan Total Dana Titipan yang sedang dipegang
              Card(
                color: totalTrustBalance < 0
                    ? AppColors.expenseContainer(context)
                          .withValues(alpha: 0.45)
                    : cs.secondaryContainer.withValues(alpha: 0.45),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        totalTrustBalance < 0
                            ? 'Total Dana Titipan (Nombok)'
                            : 'Total Sisa Dana Titipan Dipegang',
                        style: tt.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      AmountText(
                        amount: totalTrustBalance,
                        type: totalTrustBalance < 0 ? 'expense' : null,
                        style: tt.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${openFunds.length} titipan aktif • Dipisahkan otomatis dari Saldo Pribadi, Laporan, & Pos Budget Global.',
                        style: tt.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: 'open',
                    label: Text('Aktif (${openFunds.length})'),
                  ),
                  ButtonSegment(
                    value: 'closed',
                    label: Text('Selesai (${closedFunds.length})'),
                  ),
                ],
                selected: {_tab},
                onSelectionChanged: (s) => setState(() => _tab = s.first),
              ),
              const SizedBox(height: 12),

              if (shown.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: Text(
                        _tab == 'open'
                            ? 'Tidak ada dana titipan aktif saat ini.'
                            : 'Belum ada dana titipan yang selesai.',
                        style: tt.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                )
              else
                for (final item in shown)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _TrustFundCard(
                      summary: item,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              TrustDetailScreen(fundId: item.fund.id),
                        ),
                      ),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}

class _TrustFundCard extends StatelessWidget {
  const _TrustFundCard({required this.summary, required this.onTap});

  final TrustFundWithSummary summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fund = summary.fund;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final isOverdrawn = summary.balance < 0;
    final fundColor = Color(fund.color);
    final spendRatio = summary.depositTotal > 0
        ? (summary.spendTotal / summary.depositTotal).clamp(0.0, 1.0)
        : 0.0;

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CategoryIconBadge(
                    iconKey: fund.icon,
                    colorValue: fund.color,
                    size: 42,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          fund.title,
                          style: tt.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          'Milik ${fund.ownerName} • ${summary.entryCount} mutasi',
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        isOverdrawn ? 'Nombok' : 'Sisa',
                        style: tt.labelSmall?.copyWith(
                          color: isOverdrawn
                              ? AppColors.expense(context)
                              : cs.onSurfaceVariant,
                        ),
                      ),
                      AmountText(
                        amount: isOverdrawn
                            ? summary.balance.abs()
                            : summary.balance,
                        type: isOverdrawn ? 'expense' : null,
                        style: tt.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (summary.depositTotal > 0) ...[
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: LinearProgressIndicator(
                    value: spendRatio,
                    minHeight: 6,
                    backgroundColor: cs.surfaceContainerHighest,
                    color: isOverdrawn ? AppColors.expense(context) : fundColor,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Masuk: ${CurrencyFormatter.formatCompact(summary.depositTotal)}',
                      style: tt.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      'Terpakai: ${CurrencyFormatter.formatCompact(summary.spendTotal)}',
                      style: tt.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
