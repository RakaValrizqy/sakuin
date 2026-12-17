import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/widgets/category_icon.dart';
import 'package:sakuin/core/widgets/empty_state.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/features/category/category_form_sheet.dart';
import 'package:sakuin/features/category/category_providers.dart';

class CategoryListScreen extends ConsumerStatefulWidget {
  const CategoryListScreen({super.key});

  @override
  ConsumerState<CategoryListScreen> createState() => _CategoryListScreenState();
}

class _CategoryListScreenState extends ConsumerState<CategoryListScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final allAsync = ref.watch(allCategoriesProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Kelola Kategori'),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: 'Pengeluaran'),
            Tab(text: 'Pemasukan'),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          final type = _tabController.index == 0 ? 'expense' : 'income';
          showCategoryFormSheet(context, initialType: type);
        },
        icon: const Icon(Icons.add_rounded),
        label: const Text('Kategori'),
      ),
      body: allAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Gagal memuat kategori: $e')),
        data: (all) {
          final expenses = all.where((c) => c.type == 'expense').toList();
          final incomes = all.where((c) => c.type == 'income').toList();
          return TabBarView(
            controller: _tabController,
            children: [
              _CategoryTab(items: expenses, type: 'expense'),
              _CategoryTab(items: incomes, type: 'income'),
            ],
          );
        },
      ),
    );
  }
}

class _CategoryTab extends ConsumerWidget {
  const _CategoryTab({required this.items, required this.type});

  final List<Category> items;
  final String type;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (items.isEmpty) {
      return EmptyState(
        icon: Icons.category_outlined,
        title: 'Belum ada kategori',
        subtitle: 'Tambah kategori khusus agar pencatatan lebih rapi.',
        actionLabel: 'Tambah Kategori',
        onAction: () => showCategoryFormSheet(context, initialType: type),
      );
    }

    final active = items.where((c) => !c.isArchived).toList();
    final archived = items.where((c) => c.isArchived).toList();
    final muted = AppColors.textMuted(context);

    Widget buildRow(Category cat) {
      return ListTile(
        onTap: () => showCategoryFormSheet(context, existing: cat),
        leading: Opacity(
          opacity: cat.isArchived ? 0.5 : 1,
          child: CategoryIconBadge(iconKey: cat.icon, colorValue: cat.color),
        ),
        title: Text(
          cat.name,
          style: TextStyle(
            decoration: cat.isArchived ? TextDecoration.lineThrough : null,
            color: cat.isArchived ? muted : null,
          ),
        ),
        subtitle: cat.isArchived ? const Text('Diarsipkan') : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Edit',
              icon: const Icon(Icons.edit_outlined, size: 20),
              onPressed: () => showCategoryFormSheet(context, existing: cat),
            ),
            IconButton(
              tooltip: cat.isArchived ? 'Aktifkan' : 'Arsipkan',
              icon: Icon(
                cat.isArchived
                    ? Icons.unarchive_outlined
                    : Icons.archive_outlined,
                size: 20,
              ),
              onPressed: () => ref
                  .read(categoryActionsProvider)
                  .setArchived(cat.id, !cat.isArchived),
            ),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 96),
      children: [
        if (active.isNotEmpty) ...[
          NeobankSectionHeader(
            title: 'Kategori Aktif',
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 12),
            trailing: NeobankStatusPill(
              label: '${active.length}',
              color: muted,
              backgroundColor: AppColors.surfaceSubtle(context),
            ),
          ),
          NeobankGroupedCard(
            dividerIndent: 68,
            children: [for (final cat in active) buildRow(cat)],
          ),
        ],
        if (archived.isNotEmpty) ...[
          NeobankSectionHeader(
            title: 'Diarsipkan',
            trailing: NeobankStatusPill(
              label: '${archived.length}',
              color: muted,
              backgroundColor: AppColors.surfaceSubtle(context),
            ),
          ),
          NeobankGroupedCard(
            dividerIndent: 68,
            children: [for (final cat in archived) buildRow(cat)],
          ),
        ],
      ],
    );
  }
}
