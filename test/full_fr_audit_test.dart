import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/services/backup_service.dart';
import 'package:sakuin/core/services/receipt_scanner_service.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/notification_tx_parser.dart';
import 'package:sakuin/core/utils/quick_input_parser.dart';
import 'package:sakuin/core/utils/receipt_parser.dart';
import 'package:sakuin/core/utils/spending_insights_calculator.dart';
import 'package:sakuin/core/utils/split_bill_calculator.dart';
import 'package:sakuin/features/recurring/recurring_service.dart';

AppDatabase _openMemoryDb() => AppDatabase(NativeDatabase.memory());

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('FR1 & FR4 — Wallets, Pockets, & FK-Safe Delete/Archive', () {
    late AppDatabase db;

    setUp(() => db = _openMemoryDb());
    tearDown(() => db.close());

    test('deleteOrArchiveWalletSafe clears itemMemory, merchantMemory, & qrisDrafts FKs before hard-deleting unused wallet', () async {
      final wId = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'Dompet Sementara',
              type: 'ewallet',
              icon: 'ewallet',
              color: 0xFF00AA55,
            ),
          );
      final pId = await db
          .into(db.walletPockets)
          .insert(
            WalletPocketsCompanion.insert(
              walletId: wId,
              name: 'Pos Test',
              icon: 'wallet',
              color: 0xFF00AA55,
            ),
          );

      await db.upsertItemMemory(
        displayName: 'Kopi',
        type: 'expense',
        amount: 15000,
        walletId: wId,
        pocketId: pId,
      );
      await db.upsertMerchantMemory(
        displayMerchant: 'Kopi Kenangan',
        type: 'expense',
        amount: 15000,
        walletId: wId,
        pocketId: pId,
      );
      await db.insertQrisDraftIfNew(
        emailUid: 'qris_fk_test_1',
        sender: 'bank@example.com',
        subject: 'QRIS',
        bankName: 'BNI',
        merchantName: 'Kopi Kenangan',
        amount: 15000,
        occurredAt: DateTime.now(),
        suggestedWalletId: wId,
      );

      final deleted = await db.deleteOrArchiveWalletSafe(wId);
      expect(deleted, isTrue);

      final remainingWallets = await db.getWalletsWithBalances(
        includeArchived: true,
      );
      expect(remainingWallets.where((w) => w.wallet.id == wId), isEmpty);

      final drafts = await db.select(db.importedQrisDrafts).get();
      expect(drafts.single.suggestedWalletId, isNull);
    });

    test('deleteOrArchivePocket archives pocket referenced by debt/payment & hard-deletes pocket referenced only by merchantMemory', () async {
      final wId = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'GoPay',
              type: 'ewallet',
              icon: 'ewallet',
              color: 0xFF00AA55,
              initialBalance: const Value(200000),
            ),
          );
      final pocketWithDebt = await db
          .into(db.walletPockets)
          .insert(
            WalletPocketsCompanion.insert(
              walletId: wId,
              name: 'Uang Harian',
              icon: 'wallet',
              color: 0xFF00AA55,
            ),
          );
      final pocketWithMemoryOnly = await db
          .into(db.walletPockets)
          .insert(
            WalletPocketsCompanion.insert(
              walletId: wId,
              name: 'Jajan',
              icon: 'food',
              color: 0xFFFF9900,
            ),
          );

      // Link pocketWithDebt to a debt
      final person = await db.findOrCreatePerson('Caldera');
      await db
          .into(db.debts)
          .insert(
            DebtsCompanion.insert(
              personId: person.id,
              direction: 'they_owe',
              principal: 10000,
              createdAt: DateTime.now().toUtc().millisecondsSinceEpoch,
              walletId: Value(wId),
              pocketId: Value(pocketWithDebt),
            ),
          );

      // Link pocketWithMemoryOnly only to merchantMemory
      await db.upsertMerchantMemory(
        displayMerchant: 'Warteg',
        type: 'expense',
        amount: 12000,
        walletId: wId,
        pocketId: pocketWithMemoryOnly,
      );

      final archivedResult = await db.deleteOrArchivePocket(
        wId,
        pocketWithDebt,
      );
      expect(archivedResult, isFalse); // diarsipkan, tidak crash FK

      final deletedResult = await db.deleteOrArchivePocket(
        wId,
        pocketWithMemoryOnly,
      );
      expect(deletedResult, isTrue); // dihapus permanen tanpa crash FK
    });
  });

  group('FR7 — Debts, Caldera GoPay Settlement, Expense Link & Breakdown', () {
    late AppDatabase db;

    setUp(() => db = _openMemoryDb());
    tearDown(() => db.close());

    test('Caldera Rp 7.000 (i_owe): unpaid debt keeps GoPay unchanged; paying as expense deducts GoPay & pocket EXACTLY ONCE and records expense', () async {
      final gopayId = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'GoPay',
              type: 'ewallet',
              icon: 'ewallet',
              color: 0xFF00AA55,
              initialBalance: const Value(100000),
            ),
          );
      final pocketId = await db
          .into(db.walletPockets)
          .insert(
            WalletPocketsCompanion.insert(
              walletId: gopayId,
              name: 'Uang Harian',
              icon: 'wallet',
              color: 0xFF00AA55,
            ),
          );
      await db.allocateOrMovePocket(
        walletId: gopayId,
        fromPocketId: null,
        toPocketId: pocketId,
        amount: 50000,
      );

      final now = DateTime.now();
      final todayKey = AppDateUtils.toDayKey(now);
      final person = await db.findOrCreatePerson('Caldera');

      // 1. Catat hutang awal ke Caldera Rp 7.000 tanpa ubah dompet (default OFF)
      final debtId = await db
          .into(db.debts)
          .insert(
            DebtsCompanion.insert(
              personId: person.id,
              direction: 'i_owe',
              principal: 7000,
              note: const Value('Es teh & parkir'),
              createdAt: now.toUtc().millisecondsSinceEpoch,
              walletId: const Value(null),
              pocketId: const Value(null),
            ),
          );

      expect((await db.getWalletWithBalance(gopayId))!.balance, 100000);

      // 2. Pelunasan lewat Catat Cicilan -> GoPay + Uang Harian + Catat sebagai Pengeluaran
      final foodCatId = await db.findCategoryIdByName(
        'Makanan & Minuman',
        'expense',
      );
      final paymentId = await db.addDebtPaymentAsExpense(
        debtId: debtId,
        amount: 7000,
        paidAt: now,
        walletId: gopayId,
        pocketId: pocketId,
        categoryId: foodCatId,
        itemName: 'Es teh & parkir',
        merchantName: 'Caldera',
        note: 'Lunas ke Caldera',
      );

      // Verifikasi saldo GoPay berkurang TEPAT 1x (100.000 -> 93.000, BUKAN 86.000!)
      final gopayAfter = await db.getWalletWithBalance(gopayId);
      expect(gopayAfter!.balance, 93000);

      // Verifikasi Pos Uang Harian berkurang TEPAT 1x (50.000 -> 43.000)
      final pocketsAfter = await db.getPocketsForWallet(gopayId);
      expect(pocketsAfter.single.balance, 43000);

      // Verifikasi Saldo Bebas tetap utuh 50.000 (tidak jadi negatif)
      expect(await db.getWalletUnallocatedBalance(gopayId), 50000);

      // Verifikasi masuk ke Laporan Pengeluaran
      final summary = await db.getPeriodSummary(todayKey, todayKey);
      expect(summary.expense, 7000);
      expect(summary.income, 0);

      // Verifikasi status hutang otomatis 'settled'
      final debtList = await db.watchDebtsWithSummary().first;
      expect(debtList.single.debt.status, 'settled');
      expect(debtList.single.remaining, 0);

      // Verifikasi detail pembayaran menampilkan nama dompet, pos, & linkedTxCount
      final payDetails = await db.watchDebtPaymentsWithDetails(debtId).first;
      expect(payDetails.length, 1);
      expect(payDetails.single.walletName, 'GoPay');
      expect(payDetails.single.pocketName, 'Uang Harian');
      expect(payDetails.single.linkedTxCount, 1);

      // 3. Hapus pembayaran -> transaksi pengeluaran tertaut ikut terhapus & saldo GoPay balik 100.000!
      await db.deleteDebtPayment(paymentId, debtId);
      expect((await db.getWalletWithBalance(gopayId))!.balance, 100000);
      expect((await db.getPocketsForWallet(gopayId)).single.balance, 50000);
      expect((await db.getPeriodSummary(todayKey, todayKey)).expense, 0);
      final debtReopened = await db.watchDebtsWithSummary().first;
      expect(debtReopened.single.debt.status, 'open');
    });

    test('Piutang (they_owe) settlement increases wallet balance without counting as income; direct i_owe settlement decreases wallet via stream', () async {
      final bniId = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'BNI',
              type: 'bank',
              icon: 'bank',
              color: 0xFFEA580C,
              initialBalance: const Value(500000),
            ),
          );
      final now = DateTime.now();
      final todayKey = AppDateUtils.toDayKey(now);
      final friend = await db.findOrCreatePerson('Budi');

      // Piutang (Budi berutang 50.000 dari BNI)
      final receivableId = await db
          .into(db.debts)
          .insert(
            DebtsCompanion.insert(
              personId: friend.id,
              direction: 'they_owe',
              principal: 50000,
              createdAt: now.toUtc().millisecondsSinceEpoch,
              walletId: Value(bniId),
            ),
          );
      expect((await db.getWalletWithBalance(bniId))!.balance, 450000);

      // Budi bayar lunas 50.000 ke BNI (tidak jadi pemasukan!)
      await db.addDebtPayment(
        debtId: receivableId,
        amount: 50000,
        paidAt: now,
        walletId: bniId,
      );
      expect((await db.getWalletWithBalance(bniId))!.balance, 500000);
      expect((await db.getPeriodSummary(todayKey, todayKey)).income, 0);

      // Stream watchWalletsWithBalances memancarkan perubahan saldo saat i_owe dilunasi langsung
      final iOweId = await db
          .into(db.debts)
          .insert(
            DebtsCompanion.insert(
              personId: friend.id,
              direction: 'i_owe',
              principal: 20000,
              createdAt: now.toUtc().millisecondsSinceEpoch,
            ),
          );
      await db.addDebtPayment(
        debtId: iOweId,
        amount: 20000,
        paidAt: now,
        walletId: bniId,
      );
      final streamedWallets = await db.watchWalletsWithBalances().first;
      expect(
        streamedWallets.firstWhere((w) => w.wallet.id == bniId).balance,
        480000,
      );
    });

    test('Debt breakdown into split items clears old direct wallet link to guarantee zero double deduction & recalculates status on principal edit', () async {
      final gopayId = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'GoPay',
              type: 'ewallet',
              icon: 'ewallet',
              color: 0xFF00AA55,
              initialBalance: const Value(100000),
            ),
          );
      final now = DateTime.now();
      final person = await db.findOrCreatePerson('Dina');
      final debtId = await db
          .into(db.debts)
          .insert(
            DebtsCompanion.insert(
              personId: person.id,
              direction: 'i_owe',
              principal: 25000,
              note: const Value('Makan bareng'),
              createdAt: now.toUtc().millisecondsSinceEpoch,
            ),
          );

      // Pelunasan langsung dulu (-25.000)
      await db.addDebtPayment(
        debtId: debtId,
        amount: 25000,
        paidAt: now,
        walletId: gopayId,
      );
      expect((await db.getWalletWithBalance(gopayId))!.balance, 75000);

      // Breakdown menjadi 2 item pecahan + clearDirectWalletLinksOnDebtPayments
      final foodCat = await db.findCategoryIdByName(
        'Makanan & Minuman',
        'expense',
      );
      await db.saveSplitTransactions(
        type: 'expense',
        walletId: gopayId,
        occurredAt: now,
        merchantName: 'Dina',
        externalRef: 'debt_breakdown:$debtId',
        components: [
          SplitComponentInput(
            itemName: 'Mie Ayam',
            amount: 15000,
            categoryId: foodCat,
          ),
          SplitComponentInput(
            itemName: 'Es Teh',
            amount: 10000,
            categoryId: foodCat,
          ),
        ],
      );
      await db.clearDirectWalletLinksOnDebtPayments(debtId);

      // Saldo GoPay tetap 75.000 (ZERO double deduction!)
      expect((await db.getWalletWithBalance(gopayId))!.balance, 75000);

      // Mutasi lengkap berjalan tetap akurat = 75.000
      final ledger = await db.getWalletFullLedger(gopayId);
      expect(ledger.first.runningBalanceAfter, 75000);

      // Edit principal naik jadi 40.000 -> recalculateDebtStatus mengembalikan status jadi 'open'
      await (db.update(db.debts)..where((d) => d.id.equals(debtId))).write(
        const DebtsCompanion(principal: Value(40000)),
      );
      await db.recalculateDebtStatus(debtId);
      final updatedDebt = (await db.watchDebtsWithSummary().first).single;
      expect(updatedDebt.debt.status, 'open');
      expect(updatedDebt.remaining, 15000);

      // Hapus hutang -> transaksi breakdown tertaut ikut bersih
      await db.deleteDebtWithLinkedTransactions(debtId);
      expect((await db.getWalletWithBalance(gopayId))!.balance, 100000);
    });
  });

  group('FR2, FR3, FR5, FR8, FR9, FR10 — Reports, Income Drilldown, Budgets & Recurring', () {
    late AppDatabase db;

    setUp(() => db = _openMemoryDb());
    tearDown(() => db.close());

    test('Income category breakdown & drilldown preserves exact dates (dayKey & occurredAt) across multiple days', () async {
      final mandiriId = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'Mandiri',
              type: 'bank',
              icon: 'bank',
              color: 0xFF1D4ED8,
            ),
          );
      final gajiCat = await db.findCategoryIdByName('Gaji', 'income');
      final d1 = DateTime(2026, 11, 5, 9, 30);
      final d2 = DateTime(2026, 11, 20, 14, 15);

      await db.saveTransactionWithMemory(
        type: 'income',
        amount: 2000000,
        walletId: mandiriId,
        categoryId: gajiCat,
        itemName: 'Gaji Part 1',
        occurredAt: d1,
      );
      await db.saveTransactionWithMemory(
        type: 'income',
        amount: 1500000,
        walletId: mandiriId,
        categoryId: gajiCat,
        itemName: 'Gaji Part 2',
        occurredAt: d2,
      );

      final breakdown = await db.getCategoryBreakdown(
        startDayKey: 20261101,
        endDayKey: 20261130,
        type: 'income',
      );
      expect(breakdown.single.total, 3500000);
      expect(breakdown.single.count, 2);

      final drilldownTxs = await db.fetchTransactionsPage(
        limit: 50,
        startDayKey: 20261101,
        endDayKey: 20261130,
        type: 'income',
        categoryId: gajiCat,
      );
      expect(drilldownTxs.length, 2);
      expect(drilldownTxs[0].transaction.dayKey, 20261120);
      expect(drilldownTxs[1].transaction.dayKey, 20261105);
    });

    test('Recurring computeNextDue handles daily, weekly, and monthly rollovers cleanly', () {
      expect(
        RecurringService.computeNextDue(
          currentDueDayKey: 20261130,
          frequency: 'daily',
        ),
        20261201,
      );
      expect(
        RecurringService.computeNextDue(
          currentDueDayKey: 20261125,
          frequency: 'weekly',
        ),
        20261202,
      );
      expect(
        RecurringService.computeNextDue(
          currentDueDayKey: 20260128,
          frequency: 'monthly',
          dayOfMonth: 28,
        ),
        20260228,
      );
    });

    test(
      'Budgets, Transfer Admin Fee, & SafeToSpend calculations stay exact',
      () async {
        final bniId = await db
            .into(db.wallets)
            .insert(
              WalletsCompanion.insert(
                name: 'BNI',
                type: 'bank',
                icon: 'bank',
                color: 0xFFEA580C,
                initialBalance: const Value(500000),
              ),
            );
        final gopayId = await db
            .into(db.wallets)
            .insert(
              WalletsCompanion.insert(
                name: 'GoPay',
                type: 'ewallet',
                icon: 'ewallet',
                color: 0xFF00AA55,
              ),
            );
        final now = DateTime(2026, 11, 20, 10, 0);
        await db.saveTransactionWithMemory(
          type: 'transfer',
          amount: 100000,
          fee: 2500,
          walletId: bniId,
          toWalletId: gopayId,
          occurredAt: now,
        );

        final adminCatId = await db.findCategoryIdByName(
          'Biaya Admin',
          'expense',
        );
        final adminSpent = await db.getCategorySpentInPeriod(
          categoryId: adminCatId,
          startDayKey: 20261101,
          endDayKey: 20261130,
        );
        expect(adminSpent, 2500);
        expect((await db.getWalletWithBalance(bniId))!.balance, 397500);
        expect((await db.getWalletWithBalance(gopayId))!.balance, 100000);

        final sts = SpendingInsightsCalculator.calculateSafeToSpend(
          remainingPool: 300000,
          spentToday: 30000,
          now: DateTime(2026, 11, 21),
          period: DatePeriod(
            start: DateTime(2026, 11, 1),
            end: DateTime(2026, 11, 30),
            label: 'November 2026',
          ),
          sourceLabel: 'Pos Uang Harian',
        );
        expect(sts.daysRemaining, 10);
        expect(sts.dailyAllowance, 33000);
        expect(sts.remainingToday, 3000);
      },
    );
  });

  group('FR6, FR11, FR12 — Gemini Vision Parsing, Notification Parser, QuickInput & SplitBill', () {
    test('ReceiptScannerService.extractGeminiText skips thought:true parts from Gemini 2.5 thinking models & detects MIME types', () {
      final thinkingResponse = {
        'candidates': [
          {
            'content': {
              'parts': [
                {
                  'thought': true,
                  'text': 'Let me analyze the receipt items step by step...',
                },
                {
                  'text': jsonEncode({
                    'merchantName': 'Indomaret',
                    'date': '2026-11-26',
                    'items': [
                      {
                        'name': 'Aqua 600ml',
                        'quantity': 2,
                        'totalPrice': 8000,
                        'category': 'Makanan & Minuman',
                      },
                    ],
                    'tax': 0,
                    'serviceCharge': 0,
                    'discount': 1000,
                    'total': 7000,
                  }),
                },
              ],
            },
          },
        ],
      };

      final extracted = ReceiptScannerService.extractGeminiText(
        thinkingResponse,
      );
      expect(extracted, isNotNull);
      final parsed = ReceiptParser.parseGeminiJson(extracted!);
      expect(parsed, isNotNull);
      expect(parsed!.merchantName, 'Indomaret');
      expect(parsed.items.single.name, 'Aqua 600ml');
      expect(parsed.computedTotal, 7000);

      expect(
        ReceiptScannerService.detectImageMimeType(
          Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D]),
        ),
        'image/png',
      );
      expect(
        ReceiptScannerService.detectImageMimeType(
          Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]),
        ),
        'image/jpeg',
      );

      // Verifikasi auto-discovery memilih model Flash aktif terbaru & membuang 2.0/embedding/tts
      final discovered = ReceiptScannerService.selectBestFlashModelsFromList({
        'models': [
          {
            'name': 'models/gemini-2.0-flash',
            'supportedGenerationMethods': ['generateContent'],
          },
          {
            'name': 'models/gemini-2.5-flash-lite',
            'supportedGenerationMethods': ['generateContent'],
          },
          {
            'name': 'models/gemini-3.5-flash-lite',
            'supportedGenerationMethods': ['generateContent'],
          },
          {
            'name': 'models/gemini-3.8-flash',
            'supportedGenerationMethods': ['generateContent'],
          },
          {
            'name': 'models/gemini-flash-latest',
            'supportedGenerationMethods': ['generateContent'],
          },
          {
            'name': 'models/gemini-2.5-flash-preview-tts',
            'supportedGenerationMethods': ['generateContent'],
          },
          {
            'name': 'models/text-embedding-004',
            'supportedGenerationMethods': ['embedContent'],
          },
        ],
      });
      expect(discovered.first, 'gemini-flash-latest');
      expect(discovered[1], 'gemini-3.8-flash');
      expect(discovered[2], 'gemini-3.5-flash-lite');
      expect(discovered, isNot(contains('gemini-2.0-flash')));
      expect(discovered, isNot(contains('gemini-2.5-flash-preview-tts')));
      expect(discovered, isNot(contains('text-embedding-004')));
    });

    test('SplitBillCalculator, NotificationTxParser, & QuickInputParser work seamlessly end-to-end', () {
      final participants = [
        const SplitBillParticipant(id: 'self', name: 'Saya', isSelf: true),
        const SplitBillParticipant(id: 'f1', name: 'Caldera'),
      ];
      final bill = SplitBillCalculator.calculate(
        participants: participants,
        items: const [
          SplitBillItem(
            id: '1',
            name: 'Nasi Goreng',
            amount: 20000,
            assignedPersonIds: {'self'},
          ),
          SplitBillItem(
            id: '2',
            name: 'Es Teh',
            amount: 7000,
            assignedPersonIds: {'f1'},
          ),
        ],
        tax: 2700,
      );
      expect(bill.grandTotal, 29700);
      expect(bill.personResults.fold<int>(0, (s, p) => s + p.total), 29700);

      final notif = NotificationTxParser.parse(
        packageName: 'src.com.bni',
        title: 'Transaksi QRIS Berhasil',
        text: 'Pembayaran QRIS di Warung Kopi sebesar Rp 18.000 berhasil',
        timestamp: DateTime(2026, 11, 27, 10, 0),
      );
      expect(notif, isNotNull);
      expect(notif!.amount, 18000);
      expect(notif.txType, 'expense');

      final parsedQuick = QuickInputParser.parse(
        rawInput: 'kopi susu 18rb @fore',
        wallets: const [],
        pockets: const [],
      );
      expect(parsedQuick, isNotNull);
      expect(parsedQuick.amount, 18000);
      expect(parsedQuick.merchantName, 'fore');
    });
  });

  group(
    'FR13 — Backup & Restore v5 (Replace Mode FK Safety with QRIS Drafts)',
    () {
      late AppDatabase db;

      setUp(() => db = _openMemoryDb());
      tearDown(() => db.close());

      test('Backup & Restore replaceExisting=true succeeds without FK crash even when imported_qris_drafts references a wallet', () async {
        final wId = await db
            .into(db.wallets)
            .insert(
              WalletsCompanion.insert(
                name: 'Mandiri',
                type: 'bank',
                icon: 'bank',
                color: 0xFF1D4ED8,
                initialBalance: const Value(250000),
              ),
            );
        await db.insertQrisDraftIfNew(
          emailUid: 'qris_backup_fk_1',
          sender: 'livin@bankmandiri.co.id',
          subject: 'QRIS',
          bankName: 'Mandiri',
          merchantName: 'Alfamart',
          amount: 12000,
          occurredAt: DateTime.now(),
          suggestedWalletId: wId,
        );

        final backupSvc = BackupService(db);
        final jsonStr = await backupSvc.buildJsonBackup();
        final preview = backupSvc.parseBackupJson(jsonStr);

        // Restore mode Ganti Semua tidak boleh crash FK pada imported_qris_drafts!
        await backupSvc.restoreBackup(preview, replaceExisting: true);

        final restoredWallets = await db.getWalletsWithBalances();
        expect(restoredWallets.single.wallet.name, 'Mandiri');
        expect(restoredWallets.single.balance, 250000);
      });
    },
  );
}
