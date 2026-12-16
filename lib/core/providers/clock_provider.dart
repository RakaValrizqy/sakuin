import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/utils/date_utils.dart';

/// Menyimpan `dayKey` (`yyyymmdd` lokal) untuk "hari ini" secara reaktif.
///
/// Diperbarui otomatis oleh [SakuinApp] setiap kali aplikasi kembali dibuka
/// dari background (`AppLifecycleState.resumed`) dan tepat saat pergantian
/// tengah malam (`00:00`), sehingga seluruh provider berbasis tanggal hari ini
/// (Safe-to-Spend, ringkasan periode Beranda, anggaran, laporan, & berulang)
/// selalu segar tanpa perlu force-close aplikasi.
final currentDayKeyProvider = StateProvider<int>(
  (ref) => AppDateUtils.toDayKey(DateTime.now()),
);
