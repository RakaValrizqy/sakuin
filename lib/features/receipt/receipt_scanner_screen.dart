import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/services/attachment_storage_service.dart';
import 'package:sakuin/core/services/receipt_scanner_service.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/utils/amount_parser.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/haptics.dart';
import 'package:sakuin/core/utils/receipt_parser.dart';
import 'package:sakuin/core/utils/thousands_input_formatter.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/features/category/category_providers.dart';
import 'package:sakuin/features/receipt/split_bill_screen.dart';
import 'package:sakuin/features/receipt/statement_import_screen.dart';
import 'package:sakuin/features/transaction/transaction_providers.dart';
import 'package:sakuin/features/wallet/wallet_providers.dart';

class ReceiptScannerScreen extends ConsumerStatefulWidget {
  const ReceiptScannerScreen({
    super.key,
    this.initialImagePath,
    this.startManualSplit = false,
  });

  final String? initialImagePath;
  final bool startManualSplit;

  @override
  ConsumerState<ReceiptScannerScreen> createState() =>
      _ReceiptScannerScreenState();
}

class _ReceiptScannerScreenState extends ConsumerState<ReceiptScannerScreen> {
  final _merchantCtrl = TextEditingController();
  final _taxCtrl = TextEditingController();
  final _serviceCtrl = TextEditingController();
  final _discountCtrl = TextEditingController();

  String? _imagePath;
  bool _scanning = false;
  bool _hasScannedOrManual = false;
  DateTime _occurredAt = DateTime.now();
  String _engineUsed = 'mlkit_offline';
  String? _fallbackNotice;
  String _rawOcrText = '';
  List<ParsedReceiptItem> _items = [];

  @override
  void initState() {
    super.initState();
    if (widget.initialImagePath != null &&
        widget.initialImagePath!.isNotEmpty) {
      _imagePath = widget.initialImagePath;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _runScan(widget.initialImagePath!);
      });
    } else if (widget.startManualSplit) {
      _hasScannedOrManual = true;
      _merchantCtrl.text = 'Patungan';
    }
  }

  @override
  void dispose() {
    _merchantCtrl.dispose();
    _taxCtrl.dispose();
    _serviceCtrl.dispose();
    _discountCtrl.dispose();
    // Hapus file cache sementara foto struk agar penyimpanan tetap bersih & ringan
    ref.read(receiptScannerServiceProvider).cleanupReceiptCache();
    super.dispose();
  }

  int get _tax => AmountParser.parse(_taxCtrl.text) ?? 0;
  int get _service => AmountParser.parse(_serviceCtrl.text) ?? 0;
  int get _discount => AmountParser.parse(_discountCtrl.text) ?? 0;
  int get _itemsSubtotal => _items.fold(0, (s, e) => s + e.totalPrice);
  int get _grandTotal =>
      (_itemsSubtotal + _tax + _service - _discount).clamp(0, 1 << 60);

  Future<void> _captureFromCamera() async {
    try {
      final path = await ref
          .read(receiptScannerServiceProvider)
          .captureReceiptPhoto();
      if (path != null && mounted) {
        await _runScan(path);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Gagal membuka kamera: $e')));
      }
    }
  }

  Future<void> _pickFromGallery() async {
    try {
      final path = await ref
          .read(receiptScannerServiceProvider)
          .pickReceiptImage();
      if (path != null && mounted) {
        await _runScan(path);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Gagal memilih gambar: $e')));
      }
    }
  }

  Future<void> _runScan(String path, {bool forceOffline = false}) async {
    setState(() {
      _imagePath = path;
      _scanning = true;
      _fallbackNotice = null;
    });

    try {
      final parsed = await ref
          .read(receiptScannerServiceProvider)
          .scanReceipt(path, forceOffline: forceOffline);
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _hasScannedOrManual = true;
        _merchantCtrl.text = parsed.merchantName;
        _occurredAt = parsed.occurredAt ?? DateTime.now();
        _items = List<ParsedReceiptItem>.from(parsed.items);
        _taxCtrl.text = parsed.tax > 0
            ? CurrencyFormatter.format(parsed.tax, withSymbol: false)
            : '';
        _serviceCtrl.text = parsed.serviceCharge > 0
            ? CurrencyFormatter.format(parsed.serviceCharge, withSymbol: false)
            : '';
        _discountCtrl.text = parsed.discount > 0
            ? CurrencyFormatter.format(parsed.discount, withSymbol: false)
            : '';
        _engineUsed = parsed.engineUsed;
        _fallbackNotice = parsed.fallbackNotice;
        _rawOcrText = parsed.rawText;
      });
      AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);
    } catch (e) {
      if (!mounted) return;
      setState(() => _scanning = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Gagal memindai struk: $e')));
    }
  }

  Future<void> _addOrEditItem({int? index}) async {
    final existing = index != null ? _items[index] : null;
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    var qty = (existing?.quantity ?? 1) < 1 ? 1 : (existing?.quantity ?? 1);
    final initialUnit = existing != null ? (existing.totalPrice ~/ qty) : 0;
    final unitCtrl = TextEditingController(
      text: initialUnit > 0
          ? CurrencyFormatter.format(initialUnit, withSymbol: false)
          : '',
    );
    final priceCtrl = TextEditingController(
      text: existing != null
          ? CurrencyFormatter.format(existing.totalPrice, withSymbol: false)
          : '',
    );

    final result = await showDialog<ParsedReceiptItem>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(existing == null ? 'Tambah Item Struk' : 'Edit Item'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nama item / menu',
                  hintText: 'Contoh: Nasi Ayam Geprek',
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.remove_circle_outline_rounded),
                    onPressed: qty > 1
                        ? () => setDialogState(() {
                            qty--;
                            final u = AmountParser.parse(unitCtrl.text) ?? 0;
                            if (u > 0) {
                              priceCtrl.text = CurrencyFormatter.format(
                                u * qty,
                                withSymbol: false,
                              );
                            }
                          })
                        : null,
                  ),
                  Text(
                    '${qty}x',
                    style: Theme.of(ctx).textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  IconButton(
                    icon: const Icon(Icons.add_circle_outline_rounded),
                    onPressed: () => setDialogState(() {
                      qty++;
                      final u =
                          AmountParser.parse(unitCtrl.text) ??
                          ((AmountParser.parse(priceCtrl.text) ?? 0) ~/
                              (qty - 1));
                      if (u > 0) {
                        unitCtrl.text = CurrencyFormatter.format(
                          u,
                          withSymbol: false,
                        );
                        priceCtrl.text = CurrencyFormatter.format(
                          u * qty,
                          withSymbol: false,
                        );
                      }
                    }),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      controller: unitCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [ThousandsSeparatorInputFormatter()],
                      onChanged: (_) => setDialogState(() {
                        final u = AmountParser.parse(unitCtrl.text) ?? 0;
                        if (u > 0) {
                          priceCtrl.text = CurrencyFormatter.format(
                            u * qty,
                            withSymbol: false,
                          );
                        }
                      }),
                      decoration: const InputDecoration(
                        labelText: 'Harga / item',
                        prefixText: 'Rp ',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: priceCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [ThousandsSeparatorInputFormatter()],
                onChanged: (_) => setDialogState(() {
                  final t = AmountParser.parse(priceCtrl.text) ?? 0;
                  if (qty > 1 && t > 0) {
                    unitCtrl.text = CurrencyFormatter.format(
                      t ~/ qty,
                      withSymbol: false,
                    );
                  }
                }),
                decoration: const InputDecoration(
                  labelText: 'Total harga item',
                  prefixText: 'Rp ',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () {
                final name = nameCtrl.text.trim();
                final price = AmountParser.parse(priceCtrl.text) ?? 0;
                if (name.isEmpty || price <= 0) return;
                Navigator.pop(
                  ctx,
                  ParsedReceiptItem(
                    name: name,
                    totalPrice: price,
                    quantity: qty,
                    suggestedCategory: existing?.suggestedCategory,
                  ),
                );
              },
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    unitCtrl.dispose();
    priceCtrl.dispose();

    if (result != null) {
      setState(() {
        if (index != null) {
          _items[index] = result;
        } else {
          _items.add(result);
        }
      });
    }
  }

  Future<void> _saveAsRegularTransaction() async {
    final wallets =
        ref.read(walletsWithBalancesProvider).valueOrNull ?? const [];
    if (wallets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Buat minimal 1 dompet terlebih dahulu')),
      );
      return;
    }
    if (_grandTotal <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tambahkan minimal 1 item berharga > 0')),
      );
      return;
    }

    final allPockets =
        ref.read(allActivePocketsProvider).valueOrNull ?? const [];
    final categories =
        ref.read(expenseCategoriesProvider).valueOrNull ?? const [];

    int walletId = wallets.first.wallet.id;
    int? pocketId;
    int? categoryId = _guessDefaultCategoryId(categories);
    bool saveSplitItems = _items.length > 1;

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final walletPockets = allPockets;
          if (pocketId != null &&
              !walletPockets.any((p) => p.pocket.id == pocketId)) {
            pocketId = null;
          }

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NeobankSheetHeader(
                title: 'Simpan ke Transaksi Biasa',
                subtitle:
                    '${_merchantCtrl.text.trim().isEmpty ? "Struk Belanja" : _merchantCtrl.text.trim()} • ${CurrencyFormatter.format(_grandTotal)}',
                showDivider: true,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DropdownButtonFormField<int>(
                      initialValue: walletId,
                      decoration: const InputDecoration(
                        labelText: 'Dompet / Saku',
                      ),
                      items: [
                        for (final wb in wallets)
                          DropdownMenuItem(
                            value: wb.wallet.id,
                            child: Text(wb.wallet.name),
                          ),
                      ],
                      onChanged: (v) => setModalState(() {
                        if (v != null) {
                          walletId = v;
                          pocketId = null;
                        }
                      }),
                    ),
                    if (walletPockets.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<int?>(
                        initialValue: pocketId,
                        decoration: const InputDecoration(
                          labelText: 'Pos Budget Saku (opsional)',
                        ),
                        items: [
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Text('Saldo Bebas'),
                          ),
                          for (final p in walletPockets)
                            DropdownMenuItem<int?>(
                              value: p.pocket.id,
                              child: Text(p.pocket.name),
                            ),
                        ],
                        onChanged: (v) => setModalState(() => pocketId = v),
                      ),
                    ],
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int?>(
                      initialValue: categoryId,
                      decoration: const InputDecoration(labelText: 'Kategori'),
                      items: [
                        for (final c in categories)
                          DropdownMenuItem<int?>(
                            value: c.id,
                            child: Text(c.name),
                          ),
                      ],
                      onChanged: (v) => setModalState(() => categoryId = v),
                    ),
                    if (_items.length > 1) ...[
                      const SizedBox(height: 10),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Pecah per item di riwayat transaksi',
                        ),
                        subtitle: Text(
                          'Simpan ${_items.length} komponen item (termasuk pajak/service/diskon jika ada)',
                        ),
                        value: saveSplitItems,
                        onChanged: (v) =>
                            setModalState(() => saveSplitItems = v),
                      ),
                    ],
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () => Navigator.pop(ctx, true),
                        icon: const Icon(Icons.check_rounded),
                        label: const Text('Simpan Pengeluaran'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );

    if (confirmed != true || !mounted) return;
    final merchant = _merchantCtrl.text.trim().isEmpty
        ? 'Struk Belanja'
        : _merchantCtrl.text.trim();
    final actions = ref.read(transactionActionsProvider);
    String? persistedReceiptPath;
    if (_imagePath != null && _imagePath!.isNotEmpty) {
      try {
        persistedReceiptPath = await ref
            .read(attachmentStorageServiceProvider)
            .persistImageFromPath(_imagePath!);
      } catch (_) {}
    }

    if (saveSplitItems && _items.length > 1) {
      final components = <SplitComponentInput>[];
      final extras = _tax + _service - _discount;
      for (var i = 0; i < _items.length; i++) {
        final item = _items[i];
        final qty = item.quantity < 1 ? 1 : item.quantity;
        final unit = item.totalPrice ~/ qty;
        var amt = item.totalPrice;
        // Jika ada selisih pajak/service/diskon, gabungkan ke item tambahan atau distribusikan ke item terakhir
        if (i == _items.length - 1 && extras != 0 && amt + extras > 0) {
          amt += extras;
        }
        final itemCatId =
            _matchCategoryByName(categories, item.suggestedCategory) ??
            categoryId;
        components.add(
          SplitComponentInput(
            itemName: item.name,
            quantity: qty,
            unitPrice: unit,
            amount: amt,
            categoryId: itemCatId,
            pocketId: pocketId,
            note: 'Struk $merchant',
          ),
        );
      }
      await actions.saveSplitTransactions(
        type: 'expense',
        walletId: walletId,
        occurredAt: _occurredAt,
        merchantName: merchant,
        attachmentPath: persistedReceiptPath,
        components: components,
      );
    } else {
      final itemSummary = _items.map((e) => e.name).take(3).join(', ');
      final singleItem = _items.length == 1 ? _items.first : null;
      final singleQty = (singleItem != null && singleItem.quantity > 1)
          ? singleItem.quantity
          : 1;
      await actions.saveTransaction(
        type: 'expense',
        amount: _grandTotal,
        quantity: singleQty,
        unitPrice: singleQty > 1 ? (_grandTotal ~/ singleQty) : null,
        attachmentPath: persistedReceiptPath,
        walletId: walletId,
        pocketId: pocketId,
        categoryId: categoryId,
        itemName: singleItem != null ? singleItem.name : merchant,
        merchantName: merchant,
        note: itemSummary.isNotEmpty ? 'Struk: $itemSummary' : 'Scan struk',
        occurredAt: _occurredAt,
      );
    }

    if (!mounted) return;
    AppHaptics.medium(ref.read(settingsProvider).hapticsEnabled);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Pengeluaran $merchant (${CurrencyFormatter.format(_grandTotal)}) tersimpan',
        ),
      ),
    );
    Navigator.of(context).pop(true);
  }

  int? _guessDefaultCategoryId(List<Category> categories) {
    for (final item in _items) {
      final matched = _matchCategoryByName(categories, item.suggestedCategory);
      if (matched != null) return matched;
    }
    final food = _matchCategoryByName(categories, 'Makanan & Minuman');
    if (food != null) return food;
    return categories.isNotEmpty ? categories.first.id : null;
  }

  int? _matchCategoryByName(List<Category> categories, String? name) {
    if (name == null || name.trim().isEmpty) return null;
    final target = name.trim().toLowerCase();
    for (final c in categories) {
      if (c.name.toLowerCase() == target) return c.id;
    }
    return null;
  }

  Future<void> _openSplitBill() async {
    if (_items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tambahkan minimal 1 item untuk dibagi di Split Bill'),
        ),
      );
      return;
    }
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => SplitBillScreen(
          merchantName: _merchantCtrl.text.trim().isEmpty
              ? 'Struk Belanja'
              : _merchantCtrl.text.trim(),
          occurredAt: _occurredAt,
          initialItems: List<ParsedReceiptItem>.from(_items),
          tax: _tax,
          serviceCharge: _service,
          discount: _discount,
        ),
      ),
    );
    if (done == true && mounted) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasGemini = ref.watch(hasGeminiApiKeyProvider).valueOrNull ?? false;
    final tt = Theme.of(context).textTheme;
    final accent = AppColors.accent(context);
    final muted = AppColors.textMuted(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Scan Struk & Split Bill'),
        actions: [
          if (_hasScannedOrManual && _rawOcrText.isNotEmpty)
            IconButton(
              tooltip: 'Lihat teks mentah OCR',
              icon: const Icon(Icons.article_outlined),
              onPressed: () {
                showDialog<void>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Teks Hasil OCR'),
                    content: SingleChildScrollView(
                      child: SelectableText(_rawOcrText),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Tutup'),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
      body: _scanning
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 18),
                    Text(
                      hasGemini
                          ? 'Memindai struk dengan AI Vision (otomatis fallback offline)...'
                          : 'Membaca teks struk secara offline (ML Kit)...',
                      textAlign: TextAlign.center,
                      style: tt.titleSmall,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Mendeteksi nama toko, daftar item, pajak, diskon, dan total.',
                      textAlign: TextAlign.center,
                      style: tt.bodySmall?.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
            )
          : !_hasScannedOrManual
          ? _buildLandingView(context, hasGemini)
          : _buildReviewView(context, hasGemini),
      bottomNavigationBar: _hasScannedOrManual && !_scanning
          ? SafeArea(
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
                decoration: BoxDecoration(
                  color: AppColors.surface(context),
                  border: Border(
                    top: BorderSide(color: AppColors.border(context)),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Total Struk',
                          style: tt.labelLarge?.copyWith(color: muted),
                        ),
                        Text(
                          CurrencyFormatter.format(_grandTotal),
                          style: tt.titleLarge?.copyWith(
                            color: accent,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _saveAsRegularTransaction,
                            icon: const Icon(Icons.save_alt_rounded, size: 18),
                            label: const Text('Transaksi'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _openSplitBill,
                            icon: const Icon(Icons.groups_outlined, size: 18),
                            label: const Text('Split Bill'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            )
          : null,
    );
  }

  Widget _buildLandingView(BuildContext context, bool hasGemini) {
    final tt = Theme.of(context).textTheme;
    final accent = AppColors.accent(context);
    final muted = AppColors.textMuted(context);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: [
        NeobankCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppColors.accentSoft(context),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.document_scanner_outlined,
                      size: 22,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Scan Struk & Split Bill', style: tt.titleMedium),
                        const SizedBox(height: 4),
                        NeobankStatusPill(
                          label: hasGemini
                              ? 'AI Vision + Offline Fallback'
                              : '100% Offline (ML Kit)',
                          showDot: true,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                hasGemini
                    ? 'AI Vision Gemini aktif untuk memindai struk panjang dan otomatis beralih ke OCR Offline ML Kit saat tanpa internet.'
                    : 'OCR lokal 100% offline. Opsional: tambahkan API Key Gemini gratis di Pengaturan untuk deteksi struk panjang lebih akurat.',
                style: tt.bodySmall?.copyWith(color: muted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _captureFromCamera,
          icon: const Icon(Icons.camera_alt_outlined),
          label: const Text('Foto Struk dengan Kamera'),
        ),
        const SizedBox(height: 12),
        FilledButton.tonalIcon(
          onPressed: _pickFromGallery,
          icon: const Icon(Icons.photo_library_outlined),
          label: const Text('Pilih Foto / Screenshot dari Galeri'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const StatementImportScreen()),
          ),
          icon: const Icon(Icons.photo_filter_outlined),
          label: const Text('Import Screenshot Mutasi Bank / E-Wallet'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () {
            setState(() {
              _hasScannedOrManual = true;
              if (_merchantCtrl.text.isEmpty) {
                _merchantCtrl.text = 'Patungan';
              }
            });
          },
          icon: const Icon(Icons.edit_note_rounded),
          label: const Text('Input Item Manual (Langsung Split Bill)'),
        ),
        const SizedBox(height: 22),
        NeobankCard(
          color: AppColors.surfaceSubtle(context),
          padding: const EdgeInsets.all(14),
          radius: 16,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.share_outlined, size: 19, color: accent),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Tips cepat: tekan Bagikan (Share) pada foto struk atau screenshot di Galeri / WhatsApp lalu pilih Sakuin.',
                  style: tt.bodySmall?.copyWith(color: muted),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildReviewView(BuildContext context, bool hasGemini) {
    final tt = Theme.of(context).textTheme;
    final accent = AppColors.accent(context);
    final muted = AppColors.textMuted(context);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        // Preview gambar & engine badge
        if (_imagePath != null && File(_imagePath!).existsSync()) ...[
          NeobankCard(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.file(
                    File(_imagePath!),
                    width: 64,
                    height: 82,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      NeobankStatusPill(
                        label: _engineUsed == 'gemini'
                            ? 'AI Vision (Gemini)'
                            : 'OCR Offline (ML Kit)',
                        color: _engineUsed == 'gemini'
                            ? accent
                            : AppColors.transfer(context),
                        showDot: true,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            onPressed: _captureFromCamera,
                            icon: const Icon(
                              Icons.camera_alt_outlined,
                              size: 16,
                            ),
                            label: const Text('Foto Ulang'),
                          ),
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            onPressed: _pickFromGallery,
                            icon: const Icon(Icons.photo_outlined, size: 16),
                            label: const Text('Galeri'),
                          ),
                          if (hasGemini)
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                              ),
                              onPressed: () => _runScan(
                                _imagePath!,
                                forceOffline: _engineUsed == 'gemini',
                              ),
                              icon: const Icon(Icons.refresh_rounded, size: 16),
                              label: Text(
                                _engineUsed == 'gemini'
                                    ? 'Coba Offline'
                                    : 'Coba AI Vision',
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        if (_fallbackNotice != null) ...[
          NeobankCard(
            color: AppColors.warningContainer(context),
            borderColor: AppColors.warning(context).withValues(alpha: 0.3),
            padding: const EdgeInsets.all(14),
            radius: 14,
            child: Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 18,
                  color: AppColors.warning(context),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _fallbackNotice!,
                    style: tt.bodySmall?.copyWith(
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        // Info Toko & Tanggal
        NeobankCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              TextField(
                controller: _merchantCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nama toko / resto / acara',
                  prefixIcon: Icon(Icons.storefront_outlined),
                ),
              ),
              const SizedBox(height: 12),
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _occurredAt,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null) {
                    setState(() => _occurredAt = picked);
                  }
                },
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Tanggal transaksi',
                    prefixIcon: Icon(Icons.calendar_today_outlined),
                  ),
                  child: Text(AppDateUtils.formatShortDate(_occurredAt)),
                ),
              ),
            ],
          ),
        ),

        // Daftar Item Terdeteksi
        NeobankSectionHeader(
          title: 'Item Belanja (${_items.length})',
          trailing: TextButton.icon(
            onPressed: () => _addOrEditItem(),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Tambah Item'),
          ),
        ),
        if (_items.isEmpty)
          NeobankCard(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: Text(
                'Belum ada item. Ketuk "+ Tambah Item" untuk memasukkan item belanja.',
                style: tt.bodySmall?.copyWith(color: muted),
                textAlign: TextAlign.center,
              ),
            ),
          )
        else
          NeobankGroupedCard(
            children: [
              for (var i = 0; i < _items.length; i++)
                ListTile(
                  title: Text(_items[i].name),
                  subtitle: _items[i].quantity > 1
                      ? Text('Qty ${_items[i].quantity}')
                      : null,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        CurrencyFormatter.format(_items[i].totalPrice),
                        style: tt.titleSmall?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Hapus item',
                        icon: Icon(
                          Icons.delete_outline_rounded,
                          size: 20,
                          color: muted,
                        ),
                        onPressed: () => setState(() => _items.removeAt(i)),
                      ),
                    ],
                  ),
                  onTap: () => _addOrEditItem(index: i),
                ),
            ],
          ),

        // Pajak, Service, Diskon
        const NeobankSectionHeader(
          title: 'Pajak, Service & Diskon',
          subtitle: 'Opsional — ditambahkan ke total akhir',
        ),
        NeobankCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              TextField(
                controller: _taxCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [ThousandsSeparatorInputFormatter()],
                decoration: const InputDecoration(
                  labelText: 'Pajak (PPN / PB1)',
                  prefixText: 'Rp ',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _serviceCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [ThousandsSeparatorInputFormatter()],
                decoration: const InputDecoration(
                  labelText: 'Service / Biaya Layanan / Ongkir',
                  prefixText: 'Rp ',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _discountCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [ThousandsSeparatorInputFormatter()],
                decoration: const InputDecoration(
                  labelText: 'Diskon / Promo / Voucher',
                  prefixText: '- Rp ',
                ),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
