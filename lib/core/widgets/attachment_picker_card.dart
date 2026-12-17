import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/services/attachment_storage_service.dart';
import 'package:sakuin/core/services/receipt_scanner_service.dart';

/// Tampilkan foto lampiran struk / bukti transfer secara fullscreen (bisa pinch-zoom & bagikan).
Future<void> showAttachmentViewerDialog(
  BuildContext context, {
  required String path,
  String? caption,
}) {
  final file = File(path);
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text(
            caption?.trim().isNotEmpty == true ? caption! : 'Bukti / Struk',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            if (file.existsSync())
              IconButton(
                tooltip: 'Bagikan gambar',
                icon: const Icon(Icons.share_rounded),
                onPressed: () => const AttachmentStorageService()
                    .shareAttachment(path, caption: caption),
              ),
          ],
        ),
        body: Center(
          child: file.existsSync()
              ? InteractiveViewer(
                  minScale: 0.8,
                  maxScale: 4.0,
                  child: Image.file(file, fit: BoxFit.contain),
                )
              : const Text(
                  'File gambar sudah tidak tersedia di perangkat.',
                  style: TextStyle(color: Colors.white70),
                ),
        ),
      ),
    ),
  );
}

/// Kartu ringkas untuk melampirkan foto struk / bukti transfer dari Kamera atau Galeri.
class AttachmentPickerCard extends ConsumerStatefulWidget {
  const AttachmentPickerCard({
    super.key,
    required this.attachmentPath,
    required this.onChanged,
    this.caption,
  });

  final String? attachmentPath;
  final ValueChanged<String?> onChanged;
  final String? caption;

  @override
  ConsumerState<AttachmentPickerCard> createState() =>
      _AttachmentPickerCardState();
}

class _AttachmentPickerCardState extends ConsumerState<AttachmentPickerCard> {
  bool _busy = false;

  Future<void> _pick({required bool fromCamera}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final scanner = ref.read(receiptScannerServiceProvider);
      final rawPath = fromCamera
          ? await scanner.captureReceiptPhoto()
          : await scanner.pickReceiptImage();
      if (rawPath == null || rawPath.isEmpty) return;
      final saved = await ref
          .read(attachmentStorageServiceProvider)
          .persistImageFromPath(rawPath);
      widget.onChanged(saved);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Gagal melampirkan foto: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final path = widget.attachmentPath;
    final hasFile = path != null && path.isNotEmpty && File(path).existsSync();

    if (!hasFile) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Icon(
              Icons.attach_file_rounded,
              size: 18,
              color: cs.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Lampiran struk / bukti (opsional)',
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
            if (_busy)
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else ...[
              IconButton(
                tooltip: 'Foto kamera',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.photo_camera_outlined, size: 20),
                onPressed: () => _pick(fromCamera: true),
              ),
              IconButton(
                tooltip: 'Pilih dari galeri',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.photo_library_outlined, size: 20),
                onPressed: () => _pick(fromCamera: false),
              ),
            ],
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cs.primaryContainer.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.primary.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => showAttachmentViewerDialog(
              context,
              path: path,
              caption: widget.caption,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.file(
                File(path),
                width: 52,
                height: 52,
                fit: BoxFit.cover,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: InkWell(
              onTap: () => showAttachmentViewerDialog(
                context,
                path: path,
                caption: widget.caption,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Foto bukti terlampir',
                    style: tt.labelLarge?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    'Ketuk untuk perbesar atau bagikan',
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Ganti foto',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.photo_library_outlined, size: 18),
            onPressed: _busy ? null : () => _pick(fromCamera: false),
          ),
          IconButton(
            tooltip: 'Hapus lampiran',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.close_rounded, size: 18, color: cs.error),
            onPressed: () => widget.onChanged(null),
          ),
        ],
      ),
    );
  }
}
