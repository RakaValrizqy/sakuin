import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/services/notification_service.dart';
import 'package:sakuin/core/services/receipt_scanner_service.dart';
import 'package:sakuin/core/services/security_service.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/services/update_service.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/core/widgets/spotlight_tour.dart';
import 'package:sakuin/features/home/navigation_shell.dart';
import 'package:sakuin/features/settings/pin_lock_screen.dart';
import 'package:sakuin/features/settings/update_sheet.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  String _themeLabel(ThemeMode m) => switch (m) {
    ThemeMode.light => 'Terang',
    ThemeMode.dark => 'Gelap',
    ThemeMode.system => 'Ikuti sistem',
  };

  String _autoLockLabel(int sec) => switch (sec) {
    0 => 'Langsung saat keluar',
    60 => 'Setelah 1 menit',
    300 => 'Setelah 5 menit',
    _ => 'Langsung saat keluar',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final appVersion = ref.watch(appVersionInfoProvider).valueOrNull;
    final hasToken = ref.watch(hasGitHubTokenProvider).valueOrNull ?? false;
    final hasGeminiKey =
        ref.watch(hasGeminiApiKeyProvider).valueOrNull ?? false;
    final tt = Theme.of(context).textTheme;
    final accent = AppColors.accent(context);
    final subtle = AppColors.textSubtle(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan Aplikasi')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
        children: [
          const NeobankSectionHeader(
            title: 'Periode & Input Cepat',
            padding: EdgeInsets.fromLTRB(4, 8, 4, 12),
          ),
          NeobankGroupedCard(
            children: [
              ListTile(
                leading: const _SettingsIconBadge(Icons.calendar_month_rounded),
                title: const Text('Tanggal mulai periode'),
                subtitle: Text(
                  'Tanggal ${settings.periodStartDay} tiap bulan (mis. tgl gajian)',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    NeobankStatusPill(label: 'Tgl ${settings.periodStartDay}'),
                    const SizedBox(width: 4),
                    Icon(Icons.chevron_right_rounded, size: 20, color: subtle),
                  ],
                ),
                onTap: () async {
                  final picked = await showDialog<int>(
                    context: context,
                    builder: (ctx) => SimpleDialog(
                      title: const Text('Pilih Tanggal Mulai (1–28)'),
                      children: [
                        SizedBox(
                          width: double.maxFinite,
                          height: 312,
                          child: GridView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 7,
                                  mainAxisSpacing: 8,
                                  crossAxisSpacing: 8,
                                ),
                            itemCount: 28,
                            itemBuilder: (_, idx) {
                              final day = idx + 1;
                              final selected = day == settings.periodStartDay;
                              return InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => Navigator.pop(ctx, day),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? AppColors.accent(ctx)
                                        : AppColors.surfaceSubtle(ctx),
                                    borderRadius: BorderRadius.circular(10),
                                    border: selected
                                        ? null
                                        : Border.all(
                                            color: AppColors.border(ctx),
                                          ),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    '$day',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                      color: selected
                                          ? AppColors.onAccent(ctx)
                                          : AppColors.textPrimary(ctx),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  );
                  if (picked != null) {
                    await notifier.setPeriodStartDay(picked);
                  }
                },
              ),
              SwitchListTile(
                secondary: const _SettingsIconBadge(Icons.flash_on_rounded),
                title: const Text('Mode Simpan Langsung'),
                subtitle: const Text(
                  'Ketuk chip Item Cepat di Beranda langsung menyimpan + tombol Urungkan',
                ),
                value: settings.quickSaveMode,
                onChanged: notifier.setQuickSaveMode,
              ),
            ],
          ),

          const NeobankSectionHeader(title: 'Tampilan & Interaksi'),
          NeobankGroupedCard(
            children: [
              ListTile(
                leading: const _SettingsIconBadge(Icons.palette_outlined),
                title: const Text('Tema aplikasi'),
                subtitle: Text(_themeLabel(settings.themeMode)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    NeobankStatusPill(
                      label: _themeLabel(settings.themeMode),
                      color: AppColors.textMuted(context),
                      backgroundColor: AppColors.surfaceSubtle(context),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.chevron_right_rounded, size: 20, color: subtle),
                  ],
                ),
                onTap: () async {
                  final picked = await showDialog<ThemeMode>(
                    context: context,
                    builder: (ctx) => SimpleDialog(
                      title: const Text('Pilih Tema'),
                      children: [
                        for (final mode in ThemeMode.values)
                          SimpleDialogOption(
                            onPressed: () => Navigator.pop(ctx, mode),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      _themeLabel(mode),
                                      style: tt.bodyLarge,
                                    ),
                                  ),
                                  if (mode == settings.themeMode)
                                    Icon(
                                      Icons.check_rounded,
                                      size: 20,
                                      color: accent,
                                    ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                  if (picked != null) await notifier.setThemeMode(picked);
                },
              ),
              SwitchListTile(
                secondary: const _SettingsIconBadge(Icons.vibration_rounded),
                title: const Text('Getaran sentuh (Haptic)'),
                subtitle: const Text(
                  'Getaran halus saat tekan keypad, simpan, dan hapus',
                ),
                value: settings.hapticsEnabled,
                onChanged: notifier.setHapticsEnabled,
              ),
              ListTile(
                leading: const _SettingsIconBadge(Icons.explore_outlined),
                title: const Text('Putar Ulang Panduan Tampilan'),
                subtitle: const Text(
                  'Lihat kembali tur singkat 6 fitur utama tampilan baru',
                ),
                trailing: Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: subtle,
                ),
                onTap: () {
                  ref.read(navigationIndexProvider.notifier).state =
                      NavTab.home;
                  ref.read(replayTourTriggerProvider.notifier).state++;
                  Navigator.of(context).popUntil((route) => route.isFirst);
                },
              ),
            ],
          ),

          const NeobankSectionHeader(title: 'Pengingat Harian'),
          NeobankGroupedCard(
            children: [
              SwitchListTile(
                secondary: const _SettingsIconBadge(
                  Icons.notifications_outlined,
                ),
                title: const Text('Ingatkan catat transaksi'),
                subtitle: const Text('Sudah catat pengeluaran hari ini?'),
                value: settings.reminderEnabled,
                onChanged: (v) async {
                  await notifier.setReminder(enabled: v);
                  await ref
                      .read(notificationServiceProvider)
                      .scheduleDailyReminder(
                        enabled: v,
                        hour: settings.reminderHour,
                        minute: settings.reminderMinute,
                      );
                },
              ),
              if (settings.reminderEnabled)
                ListTile(
                  leading: const _SettingsIconBadge(Icons.access_time_rounded),
                  title: const Text('Jam pengingat'),
                  trailing: NeobankStatusPill(
                    label:
                        '${settings.reminderHour.toString().padLeft(2, '0')}:${settings.reminderMinute.toString().padLeft(2, '0')}',
                  ),
                  onTap: () async {
                    final picked = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(
                        hour: settings.reminderHour,
                        minute: settings.reminderMinute,
                      ),
                    );
                    if (picked != null) {
                      await notifier.setReminder(
                        enabled: true,
                        hour: picked.hour,
                        minute: picked.minute,
                      );
                      await ref
                          .read(notificationServiceProvider)
                          .scheduleDailyReminder(
                            enabled: true,
                            hour: picked.hour,
                            minute: picked.minute,
                          );
                    }
                  },
                ),
            ],
          ),

          const NeobankSectionHeader(title: 'Keamanan & Privasi'),
          NeobankGroupedCard(
            children: [
              SwitchListTile(
                secondary: const _SettingsIconBadge(Icons.lock_outline_rounded),
                title: const Text('Kunci PIN (4–6 digit)'),
                subtitle: const Text(
                  'Lindungi aplikasi dengan PIN terenkripsi lokal',
                ),
                value: settings.pinEnabled,
                onChanged: (enable) async {
                  if (enable) {
                    await Navigator.of(context).push<bool>(
                      MaterialPageRoute(
                        builder: (_) =>
                            const PinLockScreen(mode: PinScreenMode.setup),
                      ),
                    );
                  } else {
                    await ref.read(securityServiceProvider).clearPin();
                    await notifier.setPinEnabled(false);
                    await notifier.setBiometricEnabled(false);
                  }
                },
              ),
              if (settings.pinEnabled) ...[
                SwitchListTile(
                  secondary: const _SettingsIconBadge(
                    Icons.fingerprint_rounded,
                  ),
                  title: const Text('Buka dengan Sidik Jari / Biometrik'),
                  value: settings.biometricEnabled,
                  onChanged: (v) async {
                    if (v) {
                      final can = await ref
                          .read(securityServiceProvider)
                          .canCheckBiometrics();
                      if (!can && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Biometrik tidak tersedia di perangkat ini',
                            ),
                          ),
                        );
                        return;
                      }
                    }
                    await notifier.setBiometricEnabled(v);
                  },
                ),
                ListTile(
                  leading: const _SettingsIconBadge(Icons.timer_outlined),
                  title: const Text('Kunci otomatis di background'),
                  subtitle: Text(_autoLockLabel(settings.autoLockSeconds)),
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: subtle,
                  ),
                  onTap: () async {
                    final picked = await showDialog<int>(
                      context: context,
                      builder: (ctx) => SimpleDialog(
                        title: const Text('Waktu Kunci Otomatis'),
                        children: [
                          for (final sec in const [0, 60, 300])
                            SimpleDialogOption(
                              onPressed: () => Navigator.pop(ctx, sec),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 6,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        _autoLockLabel(sec),
                                        style: tt.bodyLarge,
                                      ),
                                    ),
                                    if (sec == settings.autoLockSeconds)
                                      Icon(
                                        Icons.check_rounded,
                                        size: 20,
                                        color: accent,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                    if (picked != null) {
                      await notifier.setAutoLockSeconds(picked);
                    }
                  },
                ),
              ],
              SwitchListTile(
                secondary: const _SettingsIconBadge(
                  Icons.visibility_off_outlined,
                ),
                title: const Text('Sembunyikan saldo'),
                subtitle: const Text('Tampilkan angka sebagai Rp ••••••'),
                value: settings.hideBalances,
                onChanged: notifier.setHideBalances,
              ),
              SwitchListTile(
                secondary: const _SettingsIconBadge(
                  Icons.screenshot_monitor_outlined,
                ),
                title: const Text('Blokir screenshot & blur recent apps'),
                subtitle: const Text('Aktifkan perlindungan layar FLAG_SECURE'),
                value: settings.secureScreen,
                onChanged: (v) async {
                  await notifier.setSecureScreen(v);
                  await ref
                      .read(securityServiceProvider)
                      .setSecureScreenFlag(v);
                },
              ),
            ],
          ),

          const NeobankSectionHeader(title: 'Scan Struk & AI Vision'),
          NeobankCard(
            padding: EdgeInsets.zero,
            child: ListTile(
              leading: _SettingsIconBadge(
                Icons.document_scanner_outlined,
                highlighted: hasGeminiKey,
              ),
              title: const Text('Gemini API Key (Opsional)'),
              subtitle: Text(
                hasGeminiKey
                    ? 'Terpasang — Scan struk memakai AI Vision + fallback OCR Offline'
                    : 'Opsional — tanpa key, Scan Struk tetap jalan 100% offline (ML Kit)',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  NeobankStatusPill(
                    label: hasGeminiKey ? 'Hybrid' : 'Offline',
                    color: hasGeminiKey ? accent : AppColors.textMuted(context),
                    backgroundColor: hasGeminiKey
                        ? null
                        : AppColors.surfaceSubtle(context),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right_rounded, size: 20, color: subtle),
                ],
              ),
              onTap: () => _showGeminiApiKeyDialog(context, ref, hasGeminiKey),
            ),
          ),

          const NeobankSectionHeader(title: 'Pembaruan Aplikasi'),
          NeobankGroupedCard(
            children: [
              ListTile(
                leading: const _SettingsIconBadge(Icons.info_outline_rounded),
                title: const Text('Versi Aplikasi'),
                subtitle: Text(
                  appVersion != null
                      ? 'v${appVersion.versionName} (Build ${appVersion.versionCode})'
                      : 'Memuat versi...',
                ),
              ),
              SwitchListTile(
                secondary: const _SettingsIconBadge(
                  Icons.system_update_rounded,
                ),
                title: const Text('Cek pembaruan & notifikasi rilis baru'),
                subtitle: const Text(
                  'Cek saat aplikasi dibuka + notifikasi 1x/hari saat ada internet & rilis baru',
                ),
                value: settings.autoCheckUpdate,
                onChanged: (v) async {
                  await notifier.setAutoCheckUpdate(v);
                  await ref
                      .read(updateServiceProvider)
                      .syncBackgroundUpdateWorker(enabled: v);
                },
              ),
              ListTile(
                leading: _SettingsIconBadge(
                  Icons.key_rounded,
                  highlighted: hasToken,
                ),
                title: const Text('Token GitHub (repo Private)'),
                subtitle: Text(
                  hasToken
                      ? 'Terpasang (tersimpan terenkripsi di perangkat)'
                      : 'Opsional — kosongkan jika repo GitHub bersifat Public',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (hasToken) const NeobankStatusPill(label: 'Aktif'),
                    const SizedBox(width: 4),
                    Icon(Icons.chevron_right_rounded, size: 20, color: subtle),
                  ],
                ),
                onTap: () => _showGitHubTokenDialog(context, ref, hasToken),
              ),
              ListTile(
                leading: const _SettingsIconBadge(Icons.refresh_rounded),
                title: const Text('Cek Pembaruan Sekarang'),
                subtitle: const Text(
                  'Unduh & pasang versi terbaru langsung dari aplikasi',
                ),
                trailing: Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: subtle,
                ),
                onTap: () async {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Memeriksa pembaruan dari GitHub...'),
                      duration: Duration(seconds: 2),
                    ),
                  );
                  final result = await ref
                      .read(updateServiceProvider)
                      .checkForUpdate();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).hideCurrentSnackBar();
                  if (result.errorMessage != null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(result.errorMessage!),
                        duration: const Duration(seconds: 6),
                      ),
                    );
                    return;
                  }
                  if (result.availableUpdate != null) {
                    await showUpdateAvailableSheet(
                      context,
                      currentVersion: result.currentVersion,
                      update: result.availableUpdate!,
                      allowSkip: false,
                    );
                  } else {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Sakuin v${result.currentVersion} sudah versi terbaru',
                        ),
                      ),
                    );
                  }
                },
              ),
            ],
          ),

          const SizedBox(height: 28),
          Center(
            child: Text(
              appVersion != null
                  ? 'Sakuin v${appVersion.versionName} (Build ${appVersion.versionCode}) • Offline-first'
                  : 'Sakuin • Offline-first • Tanpa server & tanpa iklan',
              style: tt.bodySmall?.copyWith(
                color: subtle,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showGitHubTokenDialog(
    BuildContext context,
    WidgetRef ref,
    bool hasToken,
  ) async {
    final controller = TextEditingController();
    final saved = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Token GitHub (Opsional)'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Diperlukan hanya jika repositori GitHub RakaValrizqy/sakuin bersifat Private.\n\n'
                'Cara buat:\n'
                '1. Buka GitHub → Settings → Developer settings → Personal access tokens → Fine-grained tokens.\n'
                '2. Pilih repo sakuin.\n'
                '3. Repository permissions → Contents: Read-only.\n'
                '4. Salin token lalu tempel di bawah.',
              ),
              const SizedBox(height: 14),
              TextField(
                controller: controller,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: hasToken
                      ? 'Tempel token baru untuk mengganti'
                      : 'github_pat_...',
                  hintText: 'github_pat_...',
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (hasToken)
            TextButton(
              onPressed: () => Navigator.pop(ctx, '__DELETE__'),
              child: Text(
                'Hapus Token',
                style: TextStyle(color: AppColors.expense(ctx)),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (saved == null) return;
    final service = ref.read(updateServiceProvider);
    final autoCheck = ref.read(settingsProvider).autoCheckUpdate;
    if (saved == '__DELETE__') {
      await service.saveGitHubToken(null);
      await service.syncBackgroundUpdateWorker(enabled: autoCheck);
      ref.invalidate(hasGitHubTokenProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Token GitHub dihapus')));
      }
      return;
    }
    if (saved.isEmpty) return;
    await service.saveGitHubToken(saved);
    await service.syncBackgroundUpdateWorker(enabled: autoCheck);
    ref.invalidate(hasGitHubTokenProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Token GitHub disimpan terenkripsi. Silakan cek pembaruan.',
          ),
        ),
      );
    }
  }

  Future<void> _showGeminiApiKeyDialog(
    BuildContext context,
    WidgetRef ref,
    bool hasKey,
  ) async {
    final controller = TextEditingController();
    var testing = false;
    String? testStatus;
    var testOk = false;

    final saved = await showDialog<String?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Gemini API Key (Opsional)'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Tanpa API key, Scan Struk tetap berjalan 100% offline dengan Google ML Kit.\n\n'
                  'Jika ingin hasil pecah item & deteksi diskon/PPN lebih akurat:\n'
                  '1. Buka aistudio.google.com/apikey dengan akun Google.\n'
                  '2. Klik "Create API key" (gratis).\n'
                  '3. Salin API key lalu tempel di bawah (tersimpan terenkripsi lokal di HP).',
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: controller,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: hasKey
                        ? 'Tempel API key baru untuk mengganti'
                        : 'AIza...',
                    hintText: 'AIza...',
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: testing
                      ? null
                      : () async {
                          final svc = ref.read(receiptScannerServiceProvider);
                          final candidate = controller.text.trim().isNotEmpty
                              ? controller.text.trim()
                              : (await svc.getGeminiApiKey() ?? '');
                          if (candidate.isEmpty) {
                            setDialogState(() {
                              testOk = false;
                              testStatus =
                                  'Tempel API key terlebih dahulu untuk diuji.';
                            });
                            return;
                          }
                          setDialogState(() {
                            testing = true;
                            testStatus = 'Menguji koneksi ke Gemini...';
                            testOk = false;
                          });
                          final res = await svc.testGeminiApiKey(candidate);
                          if (!ctx.mounted) return;
                          setDialogState(() {
                            testing = false;
                            testOk = res.ok;
                            testStatus = res.ok
                                ? res.message
                                : 'Gagal: ${res.message}';
                          });
                        },
                  icon: testing
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.network_check_rounded, size: 18),
                  label: Text(testing ? 'Menguji...' : 'Uji Koneksi Gemini'),
                ),
                if (testStatus != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    testStatus!,
                    style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                      color: testOk
                          ? AppColors.income(ctx)
                          : AppColors.expense(ctx),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            if (hasKey)
              TextButton(
                onPressed: () => Navigator.pop(ctx, '__DELETE__'),
                child: Text(
                  'Hapus Key',
                  style: TextStyle(color: AppColors.expense(ctx)),
                ),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text.trim()),
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (saved == null) return;
    final svc = ref.read(receiptScannerServiceProvider);
    if (saved == '__DELETE__') {
      await svc.saveGeminiApiKey(null);
      ref.invalidate(hasGeminiApiKeyProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Gemini API Key dihapus (kembali ke mode 100% Offline)',
            ),
          ),
        );
      }
      return;
    }
    if (saved.isEmpty) return;
    await svc.saveGeminiApiKey(saved);
    ref.invalidate(hasGeminiApiKeyProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Gemini API Key tersimpan terenkripsi. Mode Hybrid aktif.',
          ),
        ),
      );
    }
  }
}

class _SettingsIconBadge extends StatelessWidget {
  const _SettingsIconBadge(this.icon, {this.highlighted = false});

  final IconData icon;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: highlighted
            ? AppColors.accentSoft(context)
            : AppColors.surfaceSubtle(context),
        borderRadius: BorderRadius.circular(11),
      ),
      alignment: Alignment.center,
      child: Icon(
        icon,
        size: 19,
        color: highlighted
            ? AppColors.accent(context)
            : AppColors.textPrimary(context),
      ),
    );
  }
}
