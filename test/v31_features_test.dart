import 'package:drift/drift.dart' hide Column, isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/services/home_widget_service.dart';
import 'package:sakuin/core/theme/app_theme.dart';
import 'package:sakuin/core/utils/spending_insights_calculator.dart';
import 'package:sakuin/core/utils/statement_screenshot_parser.dart';
import 'package:sakuin/features/receipt/statement_import_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('v3.1.0 — StatementScreenshotParser.detectSourceApp', () {
    test('detects major Indonesian m-Banking & E-Wallet apps accurately', () {
      expect(
        StatementScreenshotParser.detectSourceApp("Livin' by Mandiri\nMutasi"),
        'Mandiri',
      );
      expect(
        StatementScreenshotParser.detectSourceApp('wondr by BNI\nRiwayat'),
        'BNI',
      );
      expect(
        StatementScreenshotParser.detectSourceApp(
          'Riwayat DANA\nDANA Protection',
        ),
        'DANA',
      );
      expect(
        StatementScreenshotParser.detectSourceApp('GoPay Riwayat Transaksi'),
        'GoPay',
      );
      expect(
        StatementScreenshotParser.detectSourceApp('myBCA Mutasi Rekening'),
        'BCA',
      );
      expect(
        StatementScreenshotParser.detectSourceApp('OVO History Transaksi'),
        'OVO',
      );
      expect(
        StatementScreenshotParser.detectSourceApp('ShopeePay Riwayat'),
        'ShopeePay',
      );
      expect(
        StatementScreenshotParser.detectSourceApp('SeaBank Mutasi'),
        'SeaBank',
      );
      expect(
        StatementScreenshotParser.detectSourceApp('BRImo Mutasi Rekening'),
        'BRI',
      );
      expect(StatementScreenshotParser.detectSourceApp('BYOND by BSI'), 'BSI');
      expect(
        StatementScreenshotParser.detectSourceApp('Bank Jago Riwayat'),
        'Jago',
      );
      expect(
        StatementScreenshotParser.detectSourceApp('blu by BCA Digital'),
        'Blu',
      );
      expect(
        StatementScreenshotParser.detectSourceApp('Catatan pribadi acak'),
        isNull,
      );
    });
  });

  group('v3.1.0 — StatementScreenshotParser.parseOcrText', () {
    final refNow = DateTime(2026, 12, 20, 10, 30);

    test('parses Livin by Mandiri multi-row screenshot and skips balance summary & UI noise', () {
      const ocrText = '''
12:13
5G
84%
Livin' by Mandiri
Mutasi Rekening
Saldo Rekening
Rp 2.500.000,00
Hari ini
Pembayaran QRIS Warung Padang
14:20 WIB
-Rp 25.000,00
Transfer Masuk dari Bunda
+Rp 500.000,00
Kemarin
Indomaret Buah Batu
-Rp 18.500,00
''';

      final result = StatementScreenshotParser.parseOcrText(
        ocrText,
        referenceNow: refNow,
      );

      expect(result.sourceBank, 'Mandiri');
      expect(result.engineUsed, 'mlkit_offline');
      expect(result.transactions.length, 3);

      // Row 1: QRIS expense today
      final tx1 = result.transactions[0];
      expect(tx1.type, 'expense');
      expect(tx1.amount, 25000);
      expect(tx1.title, 'Warung Padang');
      expect(tx1.merchantName, 'Warung Padang');
      expect(tx1.occurredAt.year, 2026);
      expect(tx1.occurredAt.month, 12);
      expect(tx1.occurredAt.day, 20);
      expect(tx1.occurredAt.hour, 14);
      expect(tx1.occurredAt.minute, 20);
      expect(tx1.suggestedCategoryName, 'Makanan & Minuman');

      // Row 2: Income today
      final tx2 = result.transactions[1];
      expect(tx2.type, 'income');
      expect(tx2.amount, 500000);
      expect(tx2.merchantName, 'Bunda');
      expect(tx2.occurredAt.day, 20);

      // Row 3: Yesterday expense
      final tx3 = result.transactions[2];
      expect(tx3.type, 'expense');
      expect(tx3.amount, 18500);
      expect(tx3.title, 'Indomaret Buah Batu');
      expect(tx3.occurredAt.day, 19);
      expect(tx3.suggestedCategoryName, 'Makanan & Minuman');
    });

    test(
      'parses GoPay & DANA style screenshots with Indonesian named dates',
      () {
        const ocrText = '''
GoPay
Riwayat Transaksi
17 Des 2026
GoFood - Ayam Geprek
-Rp18.500
Top Up DANA
+Rp 200.000
16 Des 2026
Parkir
-Rp 3.000
''';

        final result = StatementScreenshotParser.parseOcrText(
          ocrText,
          referenceNow: refNow,
        );

        expect(result.sourceBank, 'GoPay');
        expect(result.transactions.length, 3);

        expect(result.transactions[0].type, 'expense');
        expect(result.transactions[0].amount, 18500);
        expect(result.transactions[0].occurredAt.day, 17);
        expect(result.transactions[0].occurredAt.month, 12);
        expect(
          result.transactions[0].suggestedCategoryName,
          'Makanan & Minuman',
        );

        expect(result.transactions[1].type, 'income');
        expect(result.transactions[1].amount, 200000);
        expect(result.transactions[1].occurredAt.day, 17);

        expect(result.transactions[2].type, 'expense');
        expect(result.transactions[2].amount, 3000);
        expect(result.transactions[2].occurredAt.day, 16);
        expect(result.transactions[2].suggestedCategoryName, 'Transportasi');
      },
    );

    test('parses BCA / myBCA DB and CR mutasi format', () {
      const ocrText = '''
myBCA
18/12/2026
QRIS Kopi Kenangan
45.000,00 DB
Transfer Gaji Bulanan
1.000.000,00 CR
''';

      final result = StatementScreenshotParser.parseOcrText(
        ocrText,
        referenceNow: refNow,
      );

      expect(result.sourceBank, 'BCA');
      expect(result.transactions.length, 2);

      expect(result.transactions[0].type, 'expense');
      expect(result.transactions[0].amount, 45000);
      expect(result.transactions[0].merchantName, 'Kopi Kenangan');
      expect(result.transactions[0].occurredAt.day, 18);
      expect(result.transactions[0].suggestedCategoryName, 'Makanan & Minuman');

      expect(result.transactions[1].type, 'income');
      expect(result.transactions[1].amount, 1000000);
      expect(result.transactions[1].suggestedCategoryName, 'Gaji');
    });
  });

  group('v3.1.0 — StatementScreenshotParser.parseGeminiJson', () {
    final refNow = DateTime(2026, 12, 20, 9, 0);

    test('parses fenced Gemini Vision JSON with Smart Title Case & category fallback', () {
      const rawJson = '''
```json
{
  "sourceBank": "wondr by BNI",
  "transactions": [
    {
      "type": "expense",
      "amount": 32500,
      "title": "mie gacoan bandung",
      "merchantName": "mie gacoan",
      "date": "2026-12-19",
      "time": "19:45",
      "category": ""
    },
    {
      "type": "income",
      "amount": "250000",
      "title": "transfer dari bunda",
      "merchantName": "bunda",
      "date": "2026-12-20",
      "time": "08:15",
      "category": "Hadiah"
    }
  ]
}
```
''';

      final result = StatementScreenshotParser.parseGeminiJson(
        rawJson,
        referenceNow: refNow,
      );

      expect(result, isNotNull);
      expect(result!.sourceBank, 'BNI');
      expect(result.engineUsed, 'gemini_vision');
      expect(result.transactions.length, 2);

      final first = result.transactions[0];
      expect(first.type, 'expense');
      expect(first.amount, 32500);
      expect(first.title, 'Mie Gacoan Bandung');
      expect(first.merchantName, 'Mie Gacoan');
      expect(first.occurredAt, DateTime(2026, 12, 19, 19, 45));
      expect(first.suggestedCategoryName, 'Makanan & Minuman');

      final second = result.transactions[1];
      expect(second.type, 'income');
      expect(second.amount, 250000);
      expect(second.title, 'Transfer Dari Bunda');
      expect(second.merchantName, 'Bunda');
      expect(second.occurredAt, DateTime(2026, 12, 20, 8, 15));
      expect(second.suggestedCategoryName, 'Hadiah');
    });

    test('returns null for malformed or empty Gemini JSON', () {
      expect(StatementScreenshotParser.parseGeminiJson(''), isNull);
      expect(StatementScreenshotParser.parseGeminiJson('not json'), isNull);
      expect(
        StatementScreenshotParser.parseGeminiJson('{"transactions": []}'),
        isNull,
      );
    });
  });

  group('v3.1.0 — HomeWidgetService Midnight Snapshot Payload', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    const channel = MethodChannel('id.rakavalrizqy.sakuin/widget');
    late List<MethodCall> calls;

    setUp(() {
      calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return true;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test(
      'sends full snapshot metadata and re-syncs when snapshotDayKey changes',
      () async {
        final service = HomeWidgetService();
        const result = SafeToSpendResult(
          remainingPool: 500000,
          daysRemaining: 10,
          dailyAllowance: 50000,
          spentToday: 15000,
          remainingToday: 35000,
          sourceLabel: 'Pos Uang Harian',
        );

        await service.syncSafeToSpendSnapshot(
          result: result,
          personalBalance: 1200000,
          hideBalances: false,
          snapshotDayKey: 20261219,
          periodEndDayKey: 20261231,
          periodStartDay: 1,
        );

        expect(calls.length, 1);
        expect(calls.first.method, 'updateWidget');
        final args = Map<String, dynamic>.from(calls.first.arguments as Map);
        expect(args['snapshotDayKey'], 20261219);
        expect(args['periodEndDayKey'], 20261231);
        expect(args['periodStartDay'], 1);
        expect(args['remainingPool'], 500000);
        expect(args['sourceLabel'], 'Pos Uang Harian');
        expect(args['hideBalances'], isFalse);
        expect(args['isOverLimit'], isFalse);
        expect(args['daysText'], '10 hari lagi');

        // Duplicate snapshot on the same day should be deduplicated
        await service.syncSafeToSpendSnapshot(
          result: result,
          personalBalance: 1200000,
          hideBalances: false,
          snapshotDayKey: 20261219,
          periodEndDayKey: 20261231,
          periodStartDay: 1,
        );
        expect(calls.length, 1);

        // Day rollover (snapshotDayKey changes) MUST trigger a new updateWidget call
        await service.syncSafeToSpendSnapshot(
          result: result,
          personalBalance: 1200000,
          hideBalances: false,
          snapshotDayKey: 20261220,
          periodEndDayKey: 20261231,
          periodStartDay: 1,
        );
        expect(calls.length, 2);
        final argsDay2 = Map<String, dynamic>.from(calls.last.arguments as Map);
        expect(argsDay2['snapshotDayKey'], 20261220);
      },
    );
  });

  group('v3.1.0 — StatementImportScreen Smoke Tests (360px Dark & Light)', () {
    late AppDatabase db;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase(NativeDatabase.memory());
      await db.customSelect('SELECT 1').get();
    });

    tearDown(() async {
      await db.close();
    });

    for (final mode in [ThemeMode.dark, ThemeMode.light]) {
      testWidgets(
        'renders landing screen without overflow in $mode at 360x780',
        (tester) async {
          tester.view.physicalSize = const Size(360, 780);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          await tester.pumpWidget(
            ProviderScope(
              overrides: [appDatabaseProvider.overrideWithValue(db)],
              child: MaterialApp(
                theme: AppTheme.lightTheme,
                darkTheme: AppTheme.darkTheme,
                themeMode: mode,
                home: const StatementImportScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Import Screenshot Mutasi'), findsOneWidget);
          expect(
            find.text('Pilih Screenshot Mutasi (Bisa Lebih dari 1)'),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);

          // Drain Drift StreamQueryStore 0ms close timers before teardown
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 50));
        },
      );
    }
  });
}
