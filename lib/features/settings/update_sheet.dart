import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/services/update_service.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';

Future<void> showUpdateAvailableSheet(
  BuildContext context, {
  required String currentVersion,
  required ReleaseUpdateInfo update,
  bool allowSkip = true,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _UpdateAvailableSheet(
      currentVersion: currentVersion,
      update: update,
      allowSkip: allowSkip,
    ),
  );
}

class _UpdateAvailableSheet extends ConsumerStatefulWidget {
  const _UpdateAvailableSheet({
    required this.currentVersion,
    required this.update,
    required this.allowSkip,
  });

  final String currentVersion;
  final ReleaseUpdateInfo update;
  final bool allowSkip;

  @override
  ConsumerState<_UpdateAvailableSheet> createState() =>
      _UpdateAvailableSheetState();
}

class _UpdateAvailableSheetState extends ConsumerState<_UpdateAvailableSheet> {
  bool _downloading = false;
  double _progress = 0;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  File? _downloadedFile;
  bool _waitingInstallPermission = false;
  String? _error;

  Future<void> _startDownloadAndInstall() async {
    if (_downloading) return;
    setState(() {
      _downloading = true;
      _error = null;
      _progress = 0;
      _receivedBytes = 0;
      _totalBytes = widget.update.apkSizeBytes;
    });

    final updater = ref.read(updateServiceProvider);
    try {
      final file = await updater.downloadUpdateApk(
        widget.update,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _receivedBytes = received;
            _totalBytes = total;
            _progress = total > 0 ? (received / total).clamp(0.0, 1.0) : 0;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _downloadedFile = file;
        _downloading = false;
        _progress = 1.0;
      });
      await _triggerInstall(file);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _error = 'Gagal mengunduh pembaruan: $e';
      });
    }
  }

  Future<void> _triggerInstall(File file) async {
    final updater = ref.read(updateServiceProvider);
    final canInstall = await updater.canRequestPackageInstalls();
    if (!canInstall) {
      if (!mounted) return;
      setState(() => _waitingInstallPermission = true);
      await updater.openInstallPermissionSettings();
      return;
    }
    try {
      await updater.installApk(file.path);
      if (mounted) {
        setState(() => _waitingInstallPermission = false);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Gagal membuka pemasang APK: $e');
    }
  }

  String _formatMb(int bytes) =>
      '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final accent = AppColors.accent(context);
    final muted = AppColors.textMuted(context);
    final u = widget.update;

    final versionSummary =
        'v${widget.currentVersion} → v${u.versionName}${u.formattedSize.isNotEmpty ? ' • ${u.formattedSize}' : ''}';

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NeobankSheetHeader(
              title: 'Pembaruan Tersedia',
              subtitle: u.publishedAt != null
                  ? 'Dirilis ${AppDateUtils.formatDayDate(u.publishedAt!)} • Update tanpa uninstall'
                  : 'Update langsung tanpa uninstall (data aman)',
              showDivider: true,
            ),
            Flexible(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: AppColors.accentSoft(context),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.system_update_rounded,
                            color: accent,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: NeobankStatusPill(
                            label: versionSummary,
                            icon: Icons.new_releases_outlined,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    Text('Apa yang Baru & Berubah', style: tt.titleSmall),
                    const SizedBox(height: 10),
                    Flexible(
                      child: NeobankCard(
                        color: AppColors.surfaceSubtle(context),
                        padding: const EdgeInsets.all(14),
                        radius: 16,
                        child: SingleChildScrollView(
                          child: _ChangelogView(markdown: u.changelog),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    if (_downloading) ...[
                      if (_progress > 0)
                        NeobankProgressBar(value: _progress, height: 6)
                      else
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            minHeight: 6,
                            backgroundColor: AppColors.surfaceSubtle(context),
                            color: accent,
                          ),
                        ),
                      const SizedBox(height: 8),
                      Text(
                        _totalBytes > 0
                            ? 'Mengunduh ${(_progress * 100).round()}% (${_formatMb(_receivedBytes)} / ${_formatMb(_totalBytes)})'
                            : 'Mengunduh pembaruan...',
                        style: tt.bodySmall?.copyWith(
                          color: muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],

                    if (_waitingInstallPermission) ...[
                      NeobankCard(
                        color: AppColors.warningContainer(context),
                        borderColor: AppColors.warning(context)
                            .withValues(alpha: 0.3),
                        padding: const EdgeInsets.all(14),
                        radius: 14,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              size: 18,
                              color: AppColors.warning(context),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Aktifkan izin "Izinkan dari sumber ini" untuk Sakuin di Pengaturan Android, lalu ketuk Pasang Sekarang di bawah.',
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

                    if (_error != null) ...[
                      Text(
                        _error!,
                        style: tt.bodySmall?.copyWith(
                          color: AppColors.expense(context),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],

                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _downloading
                            ? null
                            : () {
                                if (_downloadedFile != null) {
                                  _triggerInstall(_downloadedFile!);
                                } else {
                                  _startDownloadAndInstall();
                                }
                              },
                        icon: Icon(
                          _downloadedFile != null
                              ? Icons.install_mobile_rounded
                              : Icons.download_rounded,
                        ),
                        label: Text(
                          _downloading
                              ? 'Mengunduh...'
                              : (_downloadedFile != null
                                    ? 'Pasang Sekarang'
                                    : 'Perbarui Sekarang'),
                        ),
                      ),
                    ),
                    if (!_downloading) ...[
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          if (widget.allowSkip)
                            TextButton(
                              onPressed: () async {
                                await ref
                                    .read(settingsProvider.notifier)
                                    .setSkippedUpdateTag(u.tagName);
                                if (context.mounted) {
                                  Navigator.of(context).pop();
                                }
                              },
                              child: const Text('Lewati versi ini'),
                            )
                          else
                            const SizedBox.shrink(),
                          TextButton(
                            onPressed: () => Navigator.of(context).pop(),
                            child: const Text('Nanti saja'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Renderer ringan untuk rangkuman markdown release notes (tanpa library eksternal).
class _ChangelogView extends StatelessWidget {
  const _ChangelogView({required this.markdown});

  final String markdown;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final accent = AppColors.accent(context);
    final lines = markdown
        .split('\n')
        .map((l) => l.trimRight())
        .where((l) => l.trim().isNotEmpty)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final raw in lines) _buildLine(raw.trim(), tt, accent)],
    );
  }

  Widget _buildLine(String line, TextTheme tt, Color accent) {
    if (line.startsWith('### ') || line.startsWith('## ')) {
      final clean = line.replaceFirst(RegExp(r'^#+\s*'), '');
      return Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 4),
        child: Text(clean, style: tt.titleSmall?.copyWith(color: accent)),
      );
    }
    if (line.startsWith('- ') || line.startsWith('* ')) {
      final clean = line.substring(2).replaceAll('**', '').replaceAll('`', '');
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('•  '),
            Expanded(child: Text(clean, style: tt.bodyMedium)),
          ],
        ),
      );
    }
    final clean = line.replaceAll('**', '').replaceAll('`', '');
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(clean, style: tt.bodyMedium),
    );
  }
}
