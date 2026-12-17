import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/features/template/template_providers.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('v2.4.0 — Integrasi Paket Transaksi Lintas Fitur', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    Future<
      ({
        int gopayId,
        int bniId,
        int harianId,
        int foodCatId,
        int transCatId,
        int tplId,
      })
    >
    seedEnv() async {
      final gopayId = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'GoPay',
              type: 'ewallet',
              icon: 'ewallet',
              color: 0xFF00AA13,
              initialBalance: const Value(500000),
            ),
          );
      final bniId = await db
          .into(db.wallets)
          .insert(
            WalletsCompanion.insert(
              name: 'BNI',
              type: 'bank',
              icon: 'bank',
              color: 0xFFE65100,
              initialBalance: const Value(1000000),
            ),
          );
      final harianId = await db
          .into(db.walletPockets)
          .insert(
            WalletPocketsCompanion.insert(
              name: 'Uang Harian',
              icon: 'daily',
              color: 0xFF2E7D32,
            ),
          );
      await db
          .into(db.pocketAllocations)
          .insert(
            PocketAllocationsCompanion.insert(
              fromPocketId: const Value(null),
              toPocketId: Value(harianId),
              amount: 400000,
              note: const Value('Alokasi awal'),
              createdAt: DateTime(2026, 12, 1).toUtc().millisecondsSinceEpoch,
            ),
          );
      final foodCatId =
          await db.findCategoryIdByName('Makanan & Minuman', 'expense') ?? 1;
      final transCatId =
          await db.findCategoryIdByName('Transportasi', 'expense') ?? 2;

      final tplId = await db.saveTransactionTemplate(
        name: 'sarapan rutin',
        type: 'expense',
        merchantName: 'warung bunderan',
        defaultWalletId: gopayId,
        note: 'sarapan pagi',
        items: [
          TemplateItemInput(
            itemName: 'bubur ayam',
            quantity: 1,
            unitPrice: 13000,
            categoryId: foodCatId,
            pocketId: harianId,
          ),
          TemplateItemInput(
            itemName: 'es teh manis',
            quantity: 1,
            unitPrice: 5000,
            categoryId: foodCatId,
            pocketId: harianId,
          ),
          TemplateItemInput(
            itemName: 'parkir',
            quantity: 1,
            unitPrice: 2000,
            categoryId: transCatId,
            pocketId: harianId,
          ),
        ],
      );

      return (
        gopayId: gopayId,
        bniId: bniId,
        harianId: harianId,
        foodCatId: foodCatId,
        transCatId: transCatId,
        tplId: tplId,
      );
    }

    test('#1 — TemplateMatcher otomatis mengenali paket cocok untuk antrean QRIS & Notifikasi HP', () async {
      final env = await seedEnv();
      await db.saveTransactionTemplate(
        name: 'Kopi Sore',
        type: 'expense',
        merchantName: 'Fore Coffee',
        defaultWalletId: env.gopayId,
        items: [
          TemplateItemInput(
            itemName: 'Kopi Susu',
            quantity: 1,
            unitPrice: 22000,
            categoryId: env.foodCatId,
          ),
        ],
      );
      final all = await db.getTransactionTemplatesWithItems();

      // 1a. Cocok persis nominal (20.000) + merchant ("Warung Bunderan")
      final best1 = TemplateMatcher.findBestMatch(
        all,
        amount: 20000,
        merchantName: 'QRIS WARUNG BUNDERAN',
        type: 'expense',
      );
      expect(best1, isNotNull);
      expect(best1!.template.name, 'Sarapan Rutin');
      expect(
        TemplateMatcher.matchScore(
          best1,
          targetAmount: 20000,
          merchantHint: 'QRIS WARUNG BUNDERAN',
          filterType: 'expense',
        ),
        3,
      );

      // 1b. Nominal cocok meski merchant generik ("Pembayaran QRIS")
      final best2 = TemplateMatcher.findBestMatch(
        all,
        amount: 22000,
        merchantName: 'Pembayaran QRIS',
        type: 'expense',
      );
      expect(best2, isNotNull);
      expect(best2!.template.name, 'Kopi Sore');

      // 1c. Merchant cocok meski nominal sedikit berbeda
      final best3 = TemplateMatcher.findBestMatch(
        all,
        amount: 25000,
        merchantName: 'Fore Coffee Mall',
        type: 'expense',
      );
      expect(best3, isNotNull);
      expect(best3!.template.name, 'Kopi Sore');

      // 1d. Tidak cocok untuk tipe berbeda (income)
      final bestIncome = TemplateMatcher.findBestMatch(
        all,
        amount: 20000,
        merchantName: 'Warung Bunderan',
        type: 'income',
      );
      expect(bestIncome, isNull);
    });

    test('#2 — Terapkan Paket Transaksi langsung dari draft QRIS/Notifikasi dengan externalRef & pembaruan saldo tepat 1x', () async {
      final env = await seedEnv();
      final draftDate = DateTime(2026, 12, 17, 8, 15);
      final draftId = await db.insertQrisDraftIfNew(
        emailUid: 'notif_bni_20000_001',
        sender: 'notifikasi@bni',
        subject: 'Transaksi QRIS Berhasil',
        bankName: 'BNI',
        merchantName: 'Warung Bunderan',
        amount: 20000,
        occurredAt: draftDate,
        suggestedWalletId: env.bniId,
      );
      expect(draftId, isNotNull);

      final groupId = await db.applyTransactionTemplate(
        templateId: env.tplId,
        walletId: env.bniId,
        occurredAt: draftDate,
        externalRef: 'notif_bni_20000_001',
      );
      await db.markQrisDraftStatus(draftId!, 'confirmed');

      // Saldo BNI berkurang 20.000 (1.000.000 -> 980.000), Pos Harian berkurang 20.000
      expect((await db.getWalletWithBalance(env.bniId))!.balance, 980000);
      final harianBal = (await db.getActivePockets())
          .firstWhere((p) => p.pocket.id == env.harianId)
          .balance;
      expect(harianBal, 380000);

      final saved = await db.getTransactionsBySplitGroup(groupId);
      expect(saved.length, 3);
      expect(
        saved.every((t) => t.externalRef == 'notif_bni_20000_001'),
        isTrue,
      );
      expect(saved.map((t) => t.itemName).toList(), [
        'Bubur Ayam',
        'Es Teh Manis',
        'Parkir',
      ]);

      // useCount paket meningkat
      final tpls = await db.getTransactionTemplatesWithItems();
      expect(tpls.single.template.useCount, 1);
    });

    test('#3 — Buat Hutang/Piutang dari Paket Transaksi (mode pisah per item + mode gabungan) & integrasi dengan Bayar Sekaligus', () async {
      final env = await seedEnv();

      // 3a. Mode pisah per item: buat 3 hutang (13k, 5k, 2k) ke Biyu
      final splitDebtIds = await db.createDebtsFromTemplate(
        templateId: env.tplId,
        personName: 'biyu',
        direction: 'i_owe',
        createdAt: DateTime(2026, 12, 17, 9, 0),
        splitPerItem: true,
      );
      expect(splitDebtIds.length, 3);

      final allDebts = await db.getDebtsWithSummary();
      expect(allDebts.length, 3);
      expect(allDebts.every((d) => d.person.name == 'Biyu'), isTrue);
      final principals = allDebts.map((d) => d.debt.principal).toList()..sort();
      expect(principals, [2000, 5000, 13000]);

      // Lunasi 2 item pertama (13k + 5k) sekaligus pakai batchSettleDebts!
      await db.batchSettleDebts(
        items: [
          BatchSettleDebtItemInput(
            debtId: splitDebtIds[0],
            amount: 13000,
            categoryId: env.foodCatId,
          ),
          BatchSettleDebtItemInput(
            debtId: splitDebtIds[1],
            amount: 5000,
            categoryId: env.foodCatId,
          ),
        ],
        paidAt: DateTime(2026, 12, 17, 12, 0),
        walletId: env.gopayId,
        pocketId: env.harianId,
        recordAsExpense: true,
      );
      expect((await db.getWalletWithBalance(env.gopayId))!.balance, 482000);
      final openAfter = (await db.getDebtsWithSummary())
          .where((d) => d.debt.status == 'open')
          .toList();
      expect(openAfter.length, 1);
      expect(openAfter.single.remaining, 2000);

      // 3b. Mode gabungan (splitPerItem: false): 1 piutang total 20.000 ke Caldera dari BNI
      final combinedIds = await db.createDebtsFromTemplate(
        templateId: env.tplId,
        personName: 'caldera',
        direction: 'they_owe',
        createdAt: DateTime(2026, 12, 17, 10, 0),
        walletId: env.bniId,
        pocketId: env.harianId,
        splitPerItem: false,
      );
      expect(combinedIds.length, 1);
      expect((await db.getWalletWithBalance(env.bniId))!.balance, 980000);
      final combinedDebt = (await db.getDebtsWithSummary()).firstWhere(
        (d) => d.debt.id == combinedIds.single,
      );
      expect(combinedDebt.debt.principal, 20000);
      expect(combinedDebt.debt.note, contains('Sarapan Rutin'));
      expect(combinedDebt.debt.note, contains('Bubur Ayam'));
    });

    test('#4 — Terapkan Paket Transaksi ke Dana Titipan: potong saldo dompet & dana titipan tanpa menyentuh Laporan Pribadi', () async {
      final env = await seedEnv();
      final fundId = await db.saveTrustFund(
        title: 'liburan bandung bunda',
        ownerName: 'bunda',
        color: 0xFF009688,
        initialDepositAmount: 200000,
        initialWalletId: env.bniId,
        occurredAt: DateTime(2026, 12, 16),
      );
      // Saldo BNI sekarang 1.000.000 + 200.000 = 1.200.000
      expect((await db.getWalletWithBalance(env.bniId))!.balance, 1200000);

      final entryIds = await db.applyTemplateToTrustFund(
        templateId: env.tplId,
        trustFundId: fundId,
        walletId: env.bniId,
        occurredAt: DateTime(2026, 12, 17, 8, 30),
        attachmentPath: '/storage/sakuin/attachments/struk_titipan.jpg',
      );
      expect(entryIds.length, 3);

      // Saldo fisik BNI berkurang 20.000 -> 1.180.000
      expect((await db.getWalletWithBalance(env.bniId))!.balance, 1180000);
      // Sisa Dana Titipan berkurang 20.000 -> 180.000
      final fundSummary = await db.getTrustFundWithSummary(fundId);
      expect(fundSummary!.balance, 180000);
      // Laporan Pengeluaran Pribadi tetap Rp 0 (terpisah penuh!)
      final startKey = AppDateUtils.toDayKey(DateTime(2026, 12, 1));
      final endKey = AppDateUtils.toDayKey(DateTime(2026, 12, 31));
      expect((await db.getPeriodSummary(startKey, endKey)).expense, 0);
      // Semua entri mewarisi lampiran foto & merchant
      final entries = await db.getTrustEntriesForFund(fundId);
      final spends = entries
          .where((e) => e.entry.entryType == 'spend')
          .toList();
      expect(spends.length, 3);
      expect(
        spends.every(
          (e) =>
              e.entry.attachmentPath ==
                  '/storage/sakuin/attachments/struk_titipan.jpg' &&
              e.entry.merchantName == 'Warung Bunderan',
        ),
        isTrue,
      );
    });
  });
}
