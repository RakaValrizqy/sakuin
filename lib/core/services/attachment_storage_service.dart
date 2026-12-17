import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Mengelola penyimpanan lokal permanen untuk lampiran foto struk / bukti transfer.
/// File disimpan di `<appDocumentsDir>/attachments/` agar tidak terhapus oleh pembersihan cache Android.
class AttachmentStorageService {
  const AttachmentStorageService();

  Future<Directory> _attachmentsDir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/attachments');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Salin foto sementara (dari kamera/galeri) ke folder lampiran permanen.
  Future<String> persistImageFromPath(String sourcePath) async {
    final src = File(sourcePath);
    if (!await src.exists()) {
      throw FileSystemException('File gambar tidak ditemukan', sourcePath);
    }
    final dir = await _attachmentsDir();
    // Jika file sudah berada di dalam folder attachments, gunakan langsung.
    if (src.parent.path == dir.path) {
      return src.path;
    }
    final ext = sourcePath.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
    final fileName = 'att_${DateTime.now().microsecondsSinceEpoch}.$ext';
    final dest = File('${dir.path}/$fileName');
    await src.copy(dest.path);
    return dest.path;
  }

  Future<bool> exists(String? path) async {
    if (path == null || path.trim().isEmpty) return false;
    return File(path).exists();
  }

  Future<void> deleteIfLocalAttachment(String? path) async {
    if (path == null || path.trim().isEmpty) return;
    try {
      final dir = await _attachmentsDir();
      final f = File(path);
      if (f.parent.path == dir.path && await f.exists()) {
        await f.delete();
      }
    } catch (_) {
      // Abaikan error I/O saat pembersihan opsional.
    }
  }

  Future<void> shareAttachment(String path, {String? caption}) async {
    final file = File(path);
    if (!await file.exists()) return;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        text: caption,
        subject: caption ?? 'Lampiran Struk / Bukti Sakuin',
      ),
    );
  }
}

final attachmentStorageServiceProvider = Provider<AttachmentStorageService>(
  (ref) => const AttachmentStorageService(),
);
