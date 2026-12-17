import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/constants/app_icons.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/widgets/category_icon.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/features/category/category_providers.dart';

Future<int?> showCategoryFormSheet(
  BuildContext context, {
  Category? existing,
  String initialType = 'expense',
}) {
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) =>
        CategoryFormSheet(existing: existing, initialType: initialType),
  );
}

class CategoryFormSheet extends ConsumerStatefulWidget {
  const CategoryFormSheet({
    super.key,
    this.existing,
    this.initialType = 'expense',
  });

  final Category? existing;
  final String initialType;

  @override
  ConsumerState<CategoryFormSheet> createState() => _CategoryFormSheetState();
}

class _CategoryFormSheetState extends ConsumerState<CategoryFormSheet> {
  final _nameCtrl = TextEditingController();
  late String _type;
  late String _icon;
  late int _color;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final c = widget.existing;
    _nameCtrl.text = c?.name ?? '';
    _type = c?.type ?? widget.initialType;
    _icon = c?.icon ?? (_type == 'income' ? 'salary' : 'food');
    _color = c?.color ?? AppColors.pickerPalette.first;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_nameCtrl.text.trim().isEmpty || _saving) return;
    setState(() => _saving = true);
    final id = await ref
        .read(categoryActionsProvider)
        .saveCategory(
          id: widget.existing?.id,
          name: _nameCtrl.text.trim(),
          type: _type,
          icon: _icon,
          color: _color,
        );
    if (mounted) Navigator.of(context).pop(id);
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final isEdit = widget.existing != null;
    final previewName = _nameCtrl.text.trim().isEmpty
        ? 'Nama Kategori'
        : _nameCtrl.text.trim();

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            NeobankSheetHeader(
              title: isEdit ? 'Edit Kategori' : 'Tambah Kategori',
              subtitle: 'Pilih nama, warna, dan ikon kategori',
              showDivider: true,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  NeobankCard(
                    color: AppColors.surfaceSubtle(context),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    radius: 16,
                    child: Row(
                      children: [
                        CategoryIconBadge(iconKey: _icon, colorValue: _color),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            previewName,
                            style: tt.titleSmall?.copyWith(
                              color: _nameCtrl.text.trim().isEmpty
                                  ? AppColors.textMuted(context)
                                  : null,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        NeobankStatusPill(
                          label: _type == 'income'
                              ? 'Pemasukan'
                              : 'Pengeluaran',
                          color: _type == 'income'
                              ? AppColors.income(context)
                              : AppColors.expense(context),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (!isEdit) ...[
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(
                            value: 'expense',
                            label: Text('Pengeluaran'),
                          ),
                          ButtonSegment(
                            value: 'income',
                            label: Text('Pemasukan'),
                          ),
                        ],
                        selected: {_type},
                        onSelectionChanged: (s) =>
                            setState(() => _type = s.first),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  TextField(
                    controller: _nameCtrl,
                    textCapitalization: TextCapitalization.words,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Nama kategori',
                      hintText: 'Contoh: Kopi, Parkir, Freelance',
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text('Warna', style: tt.labelMedium),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final c in AppColors.pickerPalette)
                        InkWell(
                          onTap: () => setState(() => _color = c),
                          borderRadius: BorderRadius.circular(24),
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: Color(c),
                              shape: BoxShape.circle,
                              border: _color == c
                                  ? Border.all(
                                      color: AppColors.textPrimary(context),
                                      width: 2.5,
                                    )
                                  : null,
                            ),
                            child: _color == c
                                ? const Icon(
                                    Icons.check_rounded,
                                    color: Colors.white,
                                    size: 18,
                                  )
                                : null,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Text('Ikon', style: tt.labelMedium),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final key in AppIcons.categoryIconKeys)
                        InkWell(
                          onTap: () => setState(() => _icon = key),
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: _icon == key
                                  ? Color(_color).withValues(alpha: 0.18)
                                  : AppColors.surfaceSubtle(context),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: _icon == key
                                    ? Color(_color)
                                    : AppColors.border(context),
                                width: _icon == key ? 1.5 : 1,
                              ),
                            ),
                            child: Icon(
                              AppIcons.fromKey(key),
                              size: 21,
                              color: _icon == key
                                  ? Color(_color)
                                  : AppColors.textMuted(context),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(
                        isEdit ? 'Simpan Perubahan' : 'Simpan Kategori',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
