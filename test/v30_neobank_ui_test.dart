import 'package:drift/drift.dart' hide Column, isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakuin/core/constants/app_colors.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/db/db_provider.dart';
import 'package:sakuin/core/services/settings_service.dart';
import 'package:sakuin/core/theme/app_theme.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/widgets/neobank_components.dart';
import 'package:sakuin/core/widgets/spotlight_tour.dart';
import 'package:sakuin/features/home/navigation_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('v3.0.0 — AppTheme Neobank Modern Tokens', () {
    test('darkTheme exposes Neobank Dark canvas, Hijau Tenang accent, flat cards, and tabular numerals', () {
      final theme = AppTheme.darkTheme;

      expect(theme.brightness, Brightness.dark);
      expect(theme.useMaterial3, isTrue);
      expect(theme.scaffoldBackgroundColor, const Color(0xFF0E1217));
      expect(theme.colorScheme.primary, const Color(0xFF34D399));
      expect(theme.colorScheme.onPrimary, const Color(0xFF042F2E));
      expect(theme.colorScheme.surface, const Color(0xFF171D26));
      expect(theme.colorScheme.onSurface, const Color(0xFFF8FAFC));
      expect(theme.colorScheme.onSurfaceVariant, const Color(0xFF94A3B8));

      // Flat 0-elevation cards with 20px radius & hairline border
      expect(theme.cardTheme.elevation, 0);
      expect(theme.cardTheme.color, AppColors.surfaceDark);
      final shape = theme.cardTheme.shape! as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(20));
      expect(shape.side.color, AppColors.borderDark);
      expect(shape.side.width, 1);

      // Tabular numerals on display & headline metrics
      expect(
        theme.textTheme.displaySmall?.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
      expect(
        theme.textTheme.headlineMedium?.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
    });

    test('lightTheme exposes crisp Light canvas, Hijau Tenang accent, and flat 0-elevation cards', () {
      final theme = AppTheme.lightTheme;

      expect(theme.brightness, Brightness.light);
      expect(theme.useMaterial3, isTrue);
      expect(theme.scaffoldBackgroundColor, const Color(0xFFF3F5F8));
      expect(theme.colorScheme.primary, const Color(0xFF0F766E));
      expect(theme.colorScheme.onPrimary, Colors.white);
      expect(theme.colorScheme.surface, const Color(0xFFFFFFFF));
      expect(theme.colorScheme.onSurface, const Color(0xFF0F172A));
      expect(theme.colorScheme.onSurfaceVariant, const Color(0xFF64748B));

      expect(theme.cardTheme.elevation, 0);
      expect(theme.cardTheme.color, AppColors.surfaceLight);
      final shape = theme.cardTheme.shape! as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(20));
      expect(shape.side.color, AppColors.borderLight);
      expect(shape.side.width, 1);
    });

    test('brand-new AppSettings defaults to Dark-first ThemeMode.dark', () {
      const settings = AppSettings();
      expect(settings.themeMode, ThemeMode.dark);
    });
  });

  group('v3.0.0 — Neobank Shared UI Components at 360px Width', () {
    Widget buildShowcase(ThemeData theme, {required VoidCallback onTap}) {
      return MaterialApp(
        theme: theme,
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              NeobankSectionHeader(
                title: 'Ringkasan Pos Budget Sangat Panjang Untuk Tes Ellipsis',
                subtitle: 'Update otomatis dari seluruh dompet',
                trailingLabel: 'Lihat semua',
                onTrailingTap: onTap,
              ),
              NeobankCard(
                onTap: onTap,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: const [
                        Expanded(
                          child: Text(
                            'Saldo Pribadi',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        SizedBox(width: 8),
                        NeobankStatusPill(label: 'Hijau Tenang', showDot: true),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const NeobankProgressBar(value: 0.65, animate: false),
                    const SizedBox(height: 8),
                    const NeobankProgressBar(value: 1.5, animate: false),
                    const SizedBox(height: 8),
                    const NeobankProgressBar(value: -0.2, animate: false),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: NeobankQuickAction(
                      icon: Icons.bolt_rounded,
                      label: 'Catat Cepat',
                      accent: true,
                      onTap: onTap,
                    ),
                  ),
                  Expanded(
                    child: NeobankQuickAction(
                      icon: Icons.document_scanner_outlined,
                      label: 'Scan Struk',
                      onTap: onTap,
                    ),
                  ),
                  Expanded(
                    child: NeobankQuickAction(
                      icon: Icons.qr_code_2_rounded,
                      label: 'Auto-Catat',
                      badgeCount: 120,
                      onTap: onTap,
                    ),
                  ),
                  Expanded(
                    child: NeobankQuickAction(
                      icon: Icons.handshake_outlined,
                      label: 'Hutang',
                      showBadgeDot: true,
                      onTap: onTap,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              NeobankGroupedCard(
                children: const [
                  ListTile(title: Text('Item Pertama')),
                  ListTile(title: Text('Item Kedua')),
                  ListTile(title: Text('Item Ketiga')),
                ],
              ),
              const SizedBox(height: 16),
              const NeobankCard(
                padding: EdgeInsets.zero,
                child: NeobankSheetHeader(
                  title: 'Judul Sheet Neobank',
                  subtitle: 'Subjudul informatif tanpa emoji',
                  showDivider: true,
                ),
              ),
            ],
          ),
        ),
      );
    }

    for (final entry in <String, ThemeData>{
      'Dark theme': AppTheme.darkTheme,
      'Light theme': AppTheme.lightTheme,
    }.entries) {
      testWidgets(
        'renders all Neobank components cleanly at 360x780 in ${entry.key}',
        (tester) async {
          tester.view.physicalSize = const Size(360, 780);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          var tapCount = 0;
          await tester.pumpWidget(
            buildShowcase(entry.value, onTap: () => tapCount++),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.byType(NeobankCard), findsAtLeastNWidgets(3));
          expect(find.byType(NeobankGroupedCard), findsOneWidget);
          expect(find.byType(NeobankSectionHeader), findsOneWidget);
          expect(find.byType(NeobankQuickAction), findsNWidgets(4));
          expect(find.byType(NeobankProgressBar), findsNWidgets(3));
          expect(find.byType(NeobankStatusPill), findsOneWidget);
          expect(find.byType(NeobankSheetHeader), findsOneWidget);

          // Badge count > 99 clamps to 99+
          expect(find.text('99+'), findsOneWidget);

          // Grouped card with 3 children renders 2 internal hairline dividers
          final groupedDividers = find.descendant(
            of: find.byType(NeobankGroupedCard),
            matching: find.byType(Divider),
          );
          expect(groupedDividers, findsNWidgets(2));

          // Interactive taps fire cleanly
          await tester.tap(find.text('Lihat semua'));
          await tester.tap(find.text('Catat Cepat'));
          await tester.pump();
          expect(tapCount, 2);
        },
      );
    }
  });

  group('v3.0.0 — NavigationShell Opsi A (4 Tabs + Center +) at 360x780', () {
    late AppDatabase db;

    Future<void> seedSampleData(AppDatabase database) async {
      final walletId = await database
          .into(database.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'Bank Jago',
              type: 'bank',
              icon: 'bank',
              color: 0xFF0F766E,
              initialBalance: const Value(2500000),
            ),
          );
      final pocketId = await database
          .into(database.walletPockets)
          .insert(
            WalletPocketsCompanion.insert(
              name: 'Uang Harian',
              icon: 'daily',
              color: 0xFF0F766E,
              sortOrder: const Value(0),
            ),
          );
      await database.allocateOrMovePocket(
        fromPocketId: null,
        toPocketId: pocketId,
        amount: 1000000,
        note: 'Alokasi awal',
      );
      final foodCatId =
          await database.findCategoryIdByName('Makanan & Minuman', 'expense') ??
          await database
              .into(database.categories)
              .insert(
                CategoriesCompanion.insert(
                  name: 'Makanan & Minuman',
                  type: 'expense',
                  icon: 'food',
                  color: 0xFFEA580C,
                ),
              );
      final now = DateTime.now();
      await database
          .into(database.transactions)
          .insert(
            TransactionsCompanion.insert(
              type: 'expense',
              amount: 35000,
              walletId: walletId,
              pocketId: Value(pocketId),
              categoryId: Value(foodCatId),
              itemName: const Value('Kopi Susu'),
              merchantName: const Value('Kedai Kopi'),
              occurredAt: now.millisecondsSinceEpoch,
              dayKey: AppDateUtils.toDayKey(now),
              createdAt: now.millisecondsSinceEpoch,
              updatedAt: now.millisecondsSinceEpoch,
            ),
          );
    }

    setUp(() {
      SharedPreferences.setMockInitialValues({
        'auto_check_update': false,
        'onboarding_completed': true,
        'v3_tour_seen': true,
      });
      db = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets(
      'renders Beranda, Transaksi, Dompet, Laporan + Center + cleanly at 360x780 and switches tabs without overflow',
      (tester) async {
        await seedSampleData(db);

        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final container = ProviderContainer(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        final errors = <String>[];
        void collectErrors(String stage) {
          final dynamic err = tester.takeException();
          if (err != null) {
            errors.add('[$stage] $err');
          }
        }

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: ThemeMode.dark,
              home: const NavigationShell(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        collectErrors('Beranda');

        // Verify all 4 Nav Opsi A tab labels + Center '+' button
        expect(find.text('Beranda'), findsOneWidget);
        expect(find.text('Transaksi'), findsAtLeastNWidgets(1));
        expect(find.text('Dompet'), findsOneWidget);
        expect(find.text('Laporan'), findsAtLeastNWidgets(1));
        expect(find.byTooltip('Catat transaksi'), findsOneWidget);
        expect(find.byIcon(Icons.add_rounded), findsAtLeastNWidgets(1));
        expect(container.read(navigationIndexProvider), NavTab.home);

        // Switch to Transaksi tab (index 1)
        await tester.tap(find.text('Transaksi').last);
        await tester.pump(const Duration(milliseconds: 300));
        expect(container.read(navigationIndexProvider), NavTab.transactions);
        collectErrors('Transaksi');

        // Switch to Dompet tab (index 2)
        await tester.tap(find.text('Dompet'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(container.read(navigationIndexProvider), NavTab.wallets);
        collectErrors('Dompet');

        // Switch to Laporan tab (index 3)
        await tester.tap(find.text('Laporan').last);
        await tester.pump(const Duration(milliseconds: 300));
        expect(container.read(navigationIndexProvider), NavTab.report);
        collectErrors('Laporan');

        // Switch back to Beranda tab (index 0) and open Menu & Fitur Hub via AppBar
        await tester.tap(find.text('Beranda'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(container.read(navigationIndexProvider), NavTab.home);
        collectErrors('Beranda-return');

        await tester.tap(find.byIcon(Icons.grid_view_rounded));
        await tester.pumpAndSettle();
        expect(find.text('Menu & Fitur'), findsOneWidget);
        collectErrors('MoreHub');

        expect(errors, isEmpty);
      },
    );

    testWidgets(
      'renders NavigationShell Opsi A cleanly at 360x780 in Light theme without overflow',
      (tester) async {
        await seedSampleData(db);

        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final container = ProviderContainer(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: ThemeMode.light,
              home: const NavigationShell(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull);

        expect(find.text('Beranda'), findsOneWidget);
        expect(find.text('Transaksi'), findsAtLeastNWidgets(1));
        expect(find.text('Dompet'), findsOneWidget);
        expect(find.text('Laporan'), findsAtLeastNWidgets(1));
        expect(find.byTooltip('Catat transaksi'), findsOneWidget);
      },
    );

    testWidgets(
      'auto-triggers 6-step Spotlight Tour when v3_tour_seen is false and persists v3TourSeen on skip',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'auto_check_update': false,
          'onboarding_completed': true,
          'v3_tour_seen': false,
        });
        await seedSampleData(db);

        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final container = ProviderContainer(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: ThemeMode.dark,
              home: const NavigationShell(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull);

        // Tour Step 1 should be displayed automatically
        expect(find.text('1 / 6'), findsOneWidget);
        expect(find.text('Lanjut'), findsOneWidget);
        expect(find.text('Lewati'), findsOneWidget);

        // Advance to Step 2 via Lanjut button
        await tester.tap(find.text('Lanjut'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('2 / 6'), findsOneWidget);
        expect(find.text('4 Aksi Cepat'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Skip tour and confirm overlay closes + v3TourSeen persisted
        await tester.tap(find.text('Lewati'));
        await tester.pumpAndSettle();
        expect(find.text('Lewati'), findsNothing);
        expect(container.read(settingsProvider).v3TourSeen, isTrue);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool('v3_tour_seen'), isTrue);
      },
    );
  });

  group('v3.0.0 — Spotlight Coach Marks Tour', () {
    test(
      'SettingsNotifier.setV3TourSeen persists v3TourSeen across reload',
      () async {
        SharedPreferences.setMockInitialValues({});

        final notifier1 = SettingsNotifier();
        final initial = await notifier1.ensureLoaded();
        expect(notifier1.isLoaded, isTrue);
        expect(initial.v3TourSeen, isFalse);

        await notifier1.setV3TourSeen(true);
        expect(notifier1.state.v3TourSeen, isTrue);

        final notifier2 = SettingsNotifier();
        final reloaded = await notifier2.ensureLoaded();
        expect(reloaded.v3TourSeen, isTrue);
        notifier1.dispose();
        notifier2.dispose();
      },
    );

    testWidgets(
      'showSpotlightTour renders at 360x780 with 0 overflows, advances on Lanjut & target tap, and calls onFinish on Lewati',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final key1 = GlobalKey();
        final key2 = GlobalKey();
        final key3 = GlobalKey();
        var finishCalls = 0;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      NeobankCard(key: key1, child: const Text('Target Satu')),
                      const SizedBox(height: 24),
                      NeobankCard(key: key2, child: const Text('Target Dua')),
                      const SizedBox(height: 24),
                      NeobankCard(key: key3, child: const Text('Target Tiga')),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final ctx = tester.element(find.byType(Scaffold));
        final tourFuture = showSpotlightTour(
          ctx,
          steps: [
            SpotlightStep(
              targetKey: key1,
              title: 'Langkah Pertama',
              description: 'Deskripsi singkat langkah pertama di layar 360px.',
            ),
            SpotlightStep(
              targetKey: key2,
              title: 'Langkah Kedua',
              description:
                  'Ketuk area sorotan target untuk maju ke langkah berikutnya.',
            ),
            SpotlightStep(
              targetKey: key3,
              title: 'Langkah Ketiga',
              description: 'Langkah terakhir dapat dilewati atau diselesaikan.',
            ),
          ],
          onFinish: () => finishCalls++,
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(tester.takeException(), isNull);

        // Step 1 visible
        expect(find.text('1 / 3'), findsOneWidget);
        expect(find.text('Langkah Pertama'), findsOneWidget);

        // Advance Step 1 -> Step 2 by tapping Lanjut
        await tester.tap(find.text('Lanjut'));
        await tester.pump(const Duration(milliseconds: 250));
        expect(tester.takeException(), isNull);
        expect(find.text('2 / 3'), findsOneWidget);
        expect(find.text('Langkah Kedua'), findsOneWidget);

        // Advance Step 2 -> Step 3 by tapping inside highlighted target cutout
        await tester.tap(find.byKey(const ValueKey('spotlight_target_cutout')));
        await tester.pump(const Duration(milliseconds: 250));
        expect(tester.takeException(), isNull);
        expect(find.text('3 / 3'), findsOneWidget);
        expect(find.text('Langkah Ketiga'), findsOneWidget);
        expect(find.text('Selesai'), findsOneWidget);

        // Dismiss on Lewati and verify onFinish callback + Future completion
        await tester.tap(find.text('Lewati'));
        await tester.pumpAndSettle();
        await tourFuture;
        expect(tester.takeException(), isNull);
        expect(find.text('Langkah Ketiga'), findsNothing);
        expect(finishCalls, 1);
      },
    );
  });
}
