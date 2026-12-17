import 'package:sakuin/core/utils/date_utils.dart';

/// Hasil perhitungan Kalkulator Target Tabungan pada Pos Budget Global.
class SavingsGoalProjection {
  const SavingsGoalProjection({
    required this.currentBalance,
    required this.targetAmount,
    required this.remainingAmount,
    required this.progress,
    required this.isAchieved,
    this.targetDate,
    this.daysRemaining,
    this.monthsRemaining,
    this.requiredPerDay,
    this.requiredPerMonth,
  });

  final int currentBalance;
  final int targetAmount;
  final int remainingAmount;
  final double progress;
  final bool isAchieved;
  final DateTime? targetDate;
  final int? daysRemaining;
  final double? monthsRemaining;
  final int? requiredPerDay;
  final int? requiredPerMonth;
}

class SavingsGoalCalculator {
  SavingsGoalCalculator._();

  /// Hitung progres & rekomendasi setoran harian/bulanan menuju [targetDateDayKey].
  static SavingsGoalProjection calculate({
    required int currentBalance,
    required int targetAmount,
    int? targetDateDayKey,
    DateTime? now,
  }) {
    final safeTarget = targetAmount <= 0 ? 1 : targetAmount;
    final remaining = (targetAmount - currentBalance).clamp(0, targetAmount);
    final progress = (currentBalance / safeTarget).clamp(0.0, 1.0);
    final achieved = targetAmount > 0 && currentBalance >= targetAmount;

    DateTime? targetDate;
    int? daysRemaining;
    double? monthsRemaining;
    int? requiredPerDay;
    int? requiredPerMonth;

    if (targetDateDayKey != null && targetDateDayKey > 0) {
      targetDate = AppDateUtils.fromDayKey(targetDateDayKey);
      final ref = now ?? DateTime.now();
      final today = DateTime(ref.year, ref.month, ref.day);
      final diffDays = targetDate.difference(today).inDays;
      daysRemaining = diffDays < 0 ? 0 : diffDays;
      monthsRemaining = daysRemaining / 30.0;
      if (!achieved) {
        final effectiveDays = daysRemaining <= 0 ? 1 : daysRemaining;
        requiredPerDay = (remaining / effectiveDays).ceil();
        final effectiveMonths = monthsRemaining < 1.0 ? 1.0 : monthsRemaining;
        requiredPerMonth = (remaining / effectiveMonths).ceil();
      } else {
        requiredPerDay = 0;
        requiredPerMonth = 0;
      }
    }

    return SavingsGoalProjection(
      currentBalance: currentBalance,
      targetAmount: targetAmount,
      remainingAmount: remaining,
      progress: progress,
      isAchieved: achieved,
      targetDate: targetDate,
      daysRemaining: daysRemaining,
      monthsRemaining: monthsRemaining,
      requiredPerDay: requiredPerDay,
      requiredPerMonth: requiredPerMonth,
    );
  }

  /// Simulator: jika menabung [monthlyContribution] per bulan, butuh berapa bulan & kapan tercapai?
  static ({int monthsNeeded, DateTime estimatedDate})? estimateCompletion({
    required int remainingAmount,
    required int monthlyContribution,
    DateTime? now,
  }) {
    if (remainingAmount <= 0) {
      final ref = now ?? DateTime.now();
      return (
        monthsNeeded: 0,
        estimatedDate: DateTime(ref.year, ref.month, ref.day),
      );
    }
    if (monthlyContribution <= 0) return null;
    final months = (remainingAmount / monthlyContribution).ceil();
    final ref = now ?? DateTime.now();
    final estimated = DateTime(ref.year, ref.month + months, ref.day);
    return (monthsNeeded: months, estimatedDate: estimated);
  }
}
