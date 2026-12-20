import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sakuin/core/utils/currency_formatter.dart';
import 'package:sakuin/core/utils/spending_insights_calculator.dart';

/// Sinkronisasi ringkasan Aman Dipakai Hari Ini & Saldo Pribadi ke Android Home Screen Widget,
/// serta menerima aksi cepat `+ Catat` dari tombol pada widget.
class HomeWidgetService {
  HomeWidgetService() {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  static const _channel = MethodChannel('id.rakavalrizqy.sakuin/widget');

  final _actionController = StreamController<String>.broadcast();
  String? _lastSignature;

  Stream<String> get actionStream => _actionController.stream;

  Future<void> _handleNativeCall(MethodCall call) async {
    if (call.method == 'onWidgetAction') {
      final action = call.arguments as String?;
      if (action != null && action.isNotEmpty) {
        _actionController.add(action);
      }
    }
  }

  Future<String?> consumePendingWidgetAction() async {
    try {
      return await _channel.invokeMethod<String>('consumePendingWidgetAction');
    } catch (_) {
      return null;
    }
  }

  Future<void> syncSafeToSpendSnapshot({
    required SafeToSpendResult result,
    required int personalBalance,
    required bool hideBalances,
    required int snapshotDayKey,
    required int periodEndDayKey,
    required int periodStartDay,
  }) async {
    final safeText = hideBalances
        ? CurrencyFormatter.masked
        : (result.isOverDailyLimit
              ? 'Lewat ${CurrencyFormatter.format(result.remainingToday.abs())}'
              : CurrencyFormatter.format(result.remainingToday));
    final daysText = '${result.daysRemaining} hari lagi';
    final subtitle = hideBalances
        ? '${result.sourceLabel} • Mode privat'
        : 'Jatah ${CurrencyFormatter.formatCompact(result.dailyAllowance)}/hari • ${result.sourceLabel}';
    final personalText = hideBalances
        ? 'Saldo Pribadi: ${CurrencyFormatter.masked}'
        : 'Saldo Pribadi: ${CurrencyFormatter.formatCompact(personalBalance)}';

    final sig =
        '$safeText|$daysText|$subtitle|$personalText|${result.isOverDailyLimit}|$snapshotDayKey|$periodEndDayKey|$periodStartDay|${result.remainingPool}|$hideBalances';
    if (_lastSignature == sig) return;
    _lastSignature = sig;

    try {
      await _channel.invokeMethod('updateWidget', {
        'safeText': safeText,
        'daysText': daysText,
        'subtitle': subtitle,
        'personalBalance': personalText,
        'isOverLimit': result.isOverDailyLimit,
        'snapshotDayKey': snapshotDayKey,
        'periodEndDayKey': periodEndDayKey,
        'periodStartDay': periodStartDay,
        'remainingPool': result.remainingPool,
        'sourceLabel': result.sourceLabel,
        'hideBalances': hideBalances,
      });
    } catch (_) {
      // Aman diabaikan di luar Android / saat unit test.
    }
  }
}

final homeWidgetServiceProvider = Provider<HomeWidgetService>(
  (ref) => HomeWidgetService(),
);
