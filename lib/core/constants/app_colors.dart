import 'package:flutter/material.dart';

/// Sistem warna Neobank Modern (Dark-first • Hijau Tenang) untuk Sakuin v3.
///
/// Menjaga satu ramp netral tenang per tema, satu aksen utama (Hijau Tenang),
/// dan warna semantik non-neon: pemasukan = hijau, pengeluaran = merah,
/// transfer = biru, peringatan = kuning hangat.
class AppColors {
  AppColors._();

  // Brand accent seed (kompatibilitas)
  static const Color seed = Color(0xFF0F766E);

  // Neutral ramp — Dark
  static const Color canvasDark = Color(0xFF0E1217);
  static const Color surfaceDark = Color(0xFF171D26);
  static const Color surfaceSubtleDark = Color(0xFF1F2733);
  static const Color surfaceElevatedDark = Color(0xFF263040);
  static const Color borderDark = Color(0x14FFFFFF); // rgba(255,255,255,0.08)
  static const Color borderStrongDark = Color(0x24FFFFFF);
  static const Color textPrimaryDark = Color(0xFFF8FAFC);
  static const Color textMutedDark = Color(0xFF94A3B8);
  static const Color textSubtleDark = Color(0xFF64748B);

  // Neutral ramp — Light
  static const Color canvasLight = Color(0xFFF3F5F8);
  static const Color surfaceLight = Color(0xFFFFFFFF);
  static const Color surfaceSubtleLight = Color(0xFFEEF2F6);
  static const Color surfaceElevatedLight = Color(0xFFE4EAF1);
  static const Color borderLight = Color(0x120F172A); // rgba(15,23,42,0.07)
  static const Color borderStrongLight = Color(0x210F172A);
  static const Color textPrimaryLight = Color(0xFF0F172A);
  static const Color textMutedLight = Color(0xFF64748B);
  static const Color textSubtleLight = Color(0xFF94A3B8);

  // Primary Accent — Hijau Tenang
  static const Color accentDark = Color(0xFF34D399);
  static const Color onAccentDark = Color(0xFF042F2E);
  static const Color accentSoftDark = Color(
    0x2134D399,
  ); // rgba(52,211,153,0.13)
  static const Color accentContainerDark = Color(0xFF13332B);

  static const Color accentLight = Color(0xFF0F766E);
  static const Color onAccentLight = Color(0xFFFFFFFF);
  static const Color accentSoftLight = Color(
    0x1A0F766E,
  ); // rgba(15,118,110,0.10)
  static const Color accentContainerLight = Color(0xFFD9F3EE);

  // Semantic colors — Light (tenang, non-neon)
  static const Color incomeLight = Color(0xFF059669);
  static const Color incomeContainerLight = Color(0x1A059669);
  static const Color expenseLight = Color(0xFFE11D48);
  static const Color expenseContainerLight = Color(0x1AE11D48);
  static const Color transferLight = Color(0xFF2563EB);
  static const Color transferContainerLight = Color(0x1A2563EB);
  static const Color warningLight = Color(0xFFD97706);
  static const Color warningContainerLight = Color(0x1AD97706);

  // Semantic colors — Dark (tenang, non-neon)
  static const Color incomeDark = Color(0xFF34D399);
  static const Color incomeContainerDark = Color(0x2134D399);
  static const Color expenseDark = Color(0xFFFB7185);
  static const Color expenseContainerDark = Color(0x21FB7185);
  static const Color transferDark = Color(0xFF60A5FA);
  static const Color transferContainerDark = Color(0x2160A5FA);
  static const Color warningDark = Color(0xFFFBBF24);
  static const Color warningContainerDark = Color(0x21FBBF24);

  // Context helpers — Brightness
  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  // Context helpers — Neutral surfaces & text
  static Color canvas(BuildContext context) =>
      isDark(context) ? canvasDark : canvasLight;

  static Color surface(BuildContext context) =>
      isDark(context) ? surfaceDark : surfaceLight;

  static Color surfaceSubtle(BuildContext context) =>
      isDark(context) ? surfaceSubtleDark : surfaceSubtleLight;

  static Color surfaceElevated(BuildContext context) =>
      isDark(context) ? surfaceElevatedDark : surfaceElevatedLight;

  static Color border(BuildContext context) =>
      isDark(context) ? borderDark : borderLight;

  static Color borderStrong(BuildContext context) =>
      isDark(context) ? borderStrongDark : borderStrongLight;

  static Color textPrimary(BuildContext context) =>
      isDark(context) ? textPrimaryDark : textPrimaryLight;

  static Color textMuted(BuildContext context) =>
      isDark(context) ? textMutedDark : textMutedLight;

  static Color textSubtle(BuildContext context) =>
      isDark(context) ? textSubtleDark : textSubtleLight;

  // Context helpers — Accent (Hijau Tenang)
  static Color accent(BuildContext context) =>
      isDark(context) ? accentDark : accentLight;

  static Color onAccent(BuildContext context) =>
      isDark(context) ? onAccentDark : onAccentLight;

  static Color accentSoft(BuildContext context) =>
      isDark(context) ? accentSoftDark : accentSoftLight;

  static Color accentContainer(BuildContext context) =>
      isDark(context) ? accentContainerDark : accentContainerLight;

  // Context helpers — Semantic (backward-compatible)
  static Color expense(BuildContext context) =>
      isDark(context) ? expenseDark : expenseLight;

  static Color expenseContainer(BuildContext context) =>
      isDark(context) ? expenseContainerDark : expenseContainerLight;

  static Color income(BuildContext context) =>
      isDark(context) ? incomeDark : incomeLight;

  static Color incomeContainer(BuildContext context) =>
      isDark(context) ? incomeContainerDark : incomeContainerLight;

  static Color transfer(BuildContext context) =>
      isDark(context) ? transferDark : transferLight;

  static Color transferContainer(BuildContext context) =>
      isDark(context) ? transferContainerDark : transferContainerLight;

  static Color warning(BuildContext context) =>
      isDark(context) ? warningDark : warningLight;

  static Color warningContainer(BuildContext context) =>
      isDark(context) ? warningContainerDark : warningContainerLight;

  /// Palet warna pilihan untuk dompet & kategori.
  static const List<int> pickerPalette = [
    0xFF0F766E, // Teal
    0xFF15803D, // Hijau
    0xFF0284C7, // Biru Langit
    0xFF1D4ED8, // Biru Bank
    0xFF4F46E5, // Indigo
    0xFF7C3AED, // Ungu
    0xFFDB2777, // Pink
    0xFFDC2626, // Merah
    0xFFEA580C, // Oranye
    0xFFD97706, // Kuning Emas
    0xFF65A30D, // Lime
    0xFF475569, // Abu Slate
  ];
}
