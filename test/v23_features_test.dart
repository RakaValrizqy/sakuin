import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakuin/core/db/app_database.dart';
import 'package:sakuin/core/services/backup_service.dart';
import 'package:sakuin/core/utils/date_utils.dart';
import 'package:sakuin/core/utils/text_formatter.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('v2.3.0 — Ikhlaskan Utang, Lunasi Gabungan, & Smart Title Case', () {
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
        int giftExpCatId,
        int giftIncCatId,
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
              amount: 600000,
              note: const Value('Alokasi awal'),
              createdAt: DateTime(2026, 12, 1).toUtc().millisecondsSinceEpoch,
            ),
          );
      final foodCatId =
          await db.findCategoryIdByName('Makanan & Minuman', 'expense') ?? 1;
      final transCatId =
          await db.findCategoryIdByName('Transportasi', 'expense') ?? 2;
      final giftExpCatId =
          await db.findCategoryIdByName('Hadiah & Sedekah', 'expense') ??
          await db
              .into(db.categories)
              .insert(
                CategoriesCompanion.insert(
                  name: 'Hadiah & Sedekah',
                  type: 'expense',
                  icon: 'gift',
                  color: 0xFFE91E63,
                ),
              );
      final giftIncCatId =
          await db.findCategoryIdByName('Hadiah', 'income') ??
          await db
              .into(db.categories)
              .insert(
                CategoriesCompanion.insert(
                  name: 'Hadiah',
                  type: 'income',
                  icon: 'gift',
                  color: 0xFF10B981,
                ),
              );

      return (
        gopayId: gopayId,
        bniId: bniId,
        harianId: harianId,
        foodCatId: foodCatId,
        transCatId: transCatId,
        giftExpCatId: giftExpCatId,
        giftIncCatId: giftIncCatId,
      );
    }

    // -----------------------------------------------------------------------
    // 1. Ikhlaskan Utang / Anggap Lunas
    // -----------------------------------------------------------------------

    test('#1a — Ikhlaskan Piutang (they_owe, Opsi 1): Masuk Laporan Pengeluaran, saldo dompet & pos TETAP NETRAL (0 perubahan), mutasi bank & audit bersih, & hapus simetris', () async {
      final env = await seedEnv();
      final biyu = await db.findOrCreatePerson('biyu');
      expect(biyu.name, 'Biyu');

      // Pinjamkan Rp 50.000 ke Biyu dari GoPay + Pos Uang Harian
      final debtId = await db
          .into(db.debts)
          .insert(
            DebtsCompanion.insert(
              personId: biyu.id,
              direction: 'they_owe',
              principal: 50000,
              note: const Value('talangan makan siang'),
              createdAt: DateTime(2026, 12, 10).toUtc().millisecondsSinceEpoch,
              walletId: Value(env.gopayId),
              pocketId: Value(env.harianId),
            ),
          );

      // Setelah meminjamkan: GoPay 500k - 50k = 450k, Pos Harian 600k - 50k = 550k
      expect((await db.getWalletWithBalance(env.gopayId))!.balance, 450000);
      final harianBefore = (await db.getActivePockets())
          .firstWhere((p) => p.pocket.id == env.harianId)
          .balance;
      expect(harianBefore, 550000);
      final unallocBefore = await db.getGlobalUnallocatedBalance();

      // Ikhlaskan piutang (Opsi 1: recordInReport = true, kategori Hadiah & Sedekah)
      final res = await db.forgiveDebt(
        debtId: debtId,
        occurredAt: DateTime(2026, 12, 15, 14, 0),
        recordInReport: true,
        categoryId: env.giftExpCatId,
        note: 'traktir aja deh',
      );
      expect(res.transactionId, isNotNull);

      // 1) Status piutang jadi settled & sisa = 0
      final debtAfter = (await (db.select(
        db.debts,
      )..where((d) => d.id.equals(debtId))).getSingle());
      expect(debtAfter.status, 'settled');

      // 2) Saldo dompet, pos budget, & saldo bebas TETAP 100% NETRAL (0 perubahan!)
      expect((await db.getWalletWithBalance(env.gopayId))!.balance, 450000);
      final harianAfter = (await db.getActivePockets())
          .firstWhere((p) => p.pocket.id == env.harianId)
          .balance;
      expect(harianAfter, 550000);
      expect(await db.getGlobalUnallocatedBalance(), unallocBefore);

      // 3) Laporan Pengeluaran bertambah +Rp 50.000 di kategori Hadiah & Sedekah
      final startKey = AppDateUtils.toDayKey(DateTime(2026, 12, 1));
      final endKey = AppDateUtils.toDayKey(DateTime(2026, 12, 31));
      final summary = await db.getPeriodSummary(startKey, endKey);
      expect(summary.expense, 50000);
      expect(summary.income, 0);

      // 4) Buku Besar Dompet (getWalletFullLedger) cocok 1:1 dengan saldo dompet (tanpa baris mirror)
      final ledger = await db.getWalletFullLedger(env.gopayId);
      expect(ledger.first.runningBalanceAfter, 450000);
      // Hanya ada Saldo Awal (+500k) dan Piutang ke Biyu (-50k), tidak ada mirror forgive!
      expect(ledger.length, 2);

      // 5) Audit Saldo Bebas Global juga 100% cocok dengan SQL
      final audit = await db.getGlobalUnallocatedAuditEvents();
      expect(audit.first.runningBalanceAfter, unallocBefore);

      // 6) Hapus transaksi forgive -> otomatis hapus debt_payment & buka kembali piutang!
      await db.deleteTransactionsByIds([res.transactionId!]);
      final debtReopened = await (db.select(
        db.debts,
      )..where((d) => d.id.equals(debtId))).getSingle();
      expect(debtReopened.status, 'open');
      expect((await db.getWalletWithBalance(env.gopayId))!.balance, 450000);
      expect((await db.getPeriodSummary(startKey, endKey)).expense, 0);
    });

    test('#1b — Ikhlaskan Piutang (walletId == null) & Hutang Saya (i_owe) dengan recordInReport OFF/ON', () async {
      final env = await seedEnv();
      final caldera = await db.findOrCreatePerson('caldera');

      // Piutang tanpa dompet awal (walletId == null) -> tetap netral 0 saat diikhlaskan ke laporan!
      final piutangNoWallet = await db
          .into(db.debts)
          .insert(
            DebtsCompanion.insert(
              personId: caldera.id,
              direction: 'they_owe',
              principal: 25000,
              note: const Value('titip beli kopi'),
              createdAt: DateTime(2026, 12, 11).toUtc().millisecondsSinceEpoch,
              walletId: const Value(null),
            ),
          );
      await db.forgiveDebt(
        debtId: piutangNoWallet,
        occurredAt: DateTime(2026, 12, 16),
        recordInReport: true,
        categoryId: env.giftExpCatId,
        fallbackWalletId: env.gopayId,
      );
      expect((await db.getWalletWithBalance(env.gopayId))!.balance, 500000);
      final startKey = AppDateUtils.toDayKey(DateTime(2026, 12, 1));
      final endKey = AppDateUtils.toDayKey(DateTime(2026, 12, 31));
      expect((await db.getPeriodSummary(startKey, endKey)).expense, 25000);

      // Hutang Saya (i_owe) diikhlaskan/dibebaskan tanpa masuk laporan (default OFF)
      final iOwe1 = await db
          .into(db.debts)
          .insert(
            DebtsCompanion.insert(
              personId: caldera.id,
              direction: 'i_owe',
              principal: 15000,
              note: const Value('mie ayam'),
              createdAt: DateTime(2026, 12, 12).toUtc().millisecondsSinceEpoch,
            ),
          );
      final r1 = await db.forgiveDebt(
        debtId: iOwe1,
        occurredAt: DateTime(2026, 12, 16),
        recordInReport: false,
      );
      expect(r1.transactionId, isNull);
      expect((await db.getWalletWithBalance(env.gopayId))!.balance, 500000);
      expect((await db.getPeriodSummary(startKey, endKey)).income, 0);

      // Hutang Saya (i_owe) dibebaskan & dicatat sebagai Pemasukan Hadiah (opsional ON)
      final iOwe2 = await db
          .into(db.debts)
          .insert(
            DebtsCompanion.insert(
              personId: caldera.id,
              direction: 'i_owe',
              principal: 30000,
              note: const Value('pinjam bensin'),
              createdAt: DateTime(2026, 12, 12).toUtc().millisecondsSinceEpoch,
              walletId: Value(env.gopayId),
            ),
          );
      // GoPay kini 500k + 30k = 530k
      expect((await db.getWalletWithBalance(env.gopayId))!.balance, 530000);

      final r2 = await db.forgiveDebt(
        debtId: iOwe2,
        occurredAt: DateTime(2026, 12, 16),
        recordInReport: true,
        categoryId: env.giftIncCatId,
      );
      expect(r2.transactionId, isNotNull);
      // Dompet tetap 530k (netral 0), laporan pemasukan +30k!
      expect((await db.getWalletWithBalance(env.gopayId))!.balance, 530000);
      expect((await db.getPeriodSummary(startKey, endKey)).income, 30000);
    });

    // -----------------------------------------------------------------------
    // 2. Lunasi Beberapa Utang Sekaligus (Skenario Biyu: 13rb + 5rb dari 13k, 5k, 2k)
    // -----------------------------------------------------------------------

    test('#2a — Batch Settle Opsi B (Biyu 13rb + 5rb dari 13k, 5k, 2k): 1 bukti transaksi bersama, 1 splitGroupId, dompet terpotong 1x (Rp 18.000), item 2rb tetap aktif', () async {
      final env = await seedEnv();
      final biyu = await db.findOrCreatePerson('biyu');

      final d13 = await db
          .into(db.debts)
          .insert(
            DebtsCompanion.insert(
              personId: biyu.id,
              direction: 'i_owe',
              principal: 13000,
              note: const Value('bubur ayam'),
              createdAt: DateTime(2026, 12, 14).toUtc().millisecondsSinceEpoch,
            ),
          );
      final d5 = await db
          .into(db.debts)
          .insert(
            DebtsCompanion.insert(
              personId: biyu.id,
              direction: 'i_owe',
              principal: 5000,
              note: const Value('es teh manis'),
              createdAt: DateTime(2026, 12, 14).toUtc().millisecondsSinceEpoch,
            ),
          );
      final d2 = await db
          .into(db.debts)
          .insert(
            DebtsCompanion.insert(
              personId: biyu.id,
              direction: 'i_owe',
              principal: 2000,
              note: const Value('parkir'),
              createdAt: DateTime(2026, 12, 14).toUtc().millisecondsSinceEpoch,
            ),
          );

      const sharedProof = '/storage/sakuin/attachments/tf_biyu_18rb.jpg';

      // Pilih bayar 2 item: 13.000 + 5.000 = 18.000 pakai GoPay & Pos Uang Harian
      final res = await db.batchSettleDebts(
        items: [
          BatchSettleDebtItemInput(
            debtId: d13,
            amount: 13000,
            categoryId: env.foodCatId,
            itemName: 'bubur ayam',
          ),
          BatchSettleDebtItemInput(
            debtId: d5,
            amount: 5000,
            categoryId: env.foodCatId,
            itemName: 'es teh manis',
          ),
        ],
        paidAt: DateTime(2026, 12, 16, 19, 0),
        walletId: env.gopayId,
        pocketId: env.harianId,
        recordAsExpense: true,
        defaultCategoryId: env.foodCatId,
        note: 'Transfer gabungan 18rb ke Biyu',
        attachmentPath: sharedProof,
      );

      expect(res.paymentIds.length, 2);
      expect(res.splitGroupId, isNotNull);

      // 1) Dompet & Pos terpotong SEKALI sebesar 18.000 (bukan 36.000!)
      expect((await db.getWalletWithBalance(env.gopayId))!.balance, 482000);
      final harianBal = (await db.getActivePockets())
          .firstWhere((p) => p.pocket.id == env.harianId)
          .balance;
      expect(harianBal, 582000);

      // 2) Status hutang: d13 & d5 LUNAS, d2 masih AKTIF!
      final s13 = await (db.select(
        db.debts,
      )..where((d) => d.id.equals(d13))).getSingle();
      final s5 = await (db.select(
        db.debts,
      )..where((d) => d.id.equals(d5))).getSingle();
      final s2 = await (db.select(
        db.debts,
      )..where((d) => d.id.equals(d2))).getSingle();
      expect(s13.status, 'settled');
      expect(s5.status, 'settled');
      expect(s2.status, 'open');

      // 3) Transaksi pengeluaran berupa 2 pecahan dalam 1 splitGroupId, Title Case, & bukti foto sama
      final groupTxs = await db.getTransactionsBySplitGroup(res.splitGroupId!);
      expect(groupTxs.length, 2);
      expect(groupTxs[0].itemName, 'Bubur Ayam');
      expect(groupTxs[0].merchantName, 'Biyu');
      expect(groupTxs[0].amount, 13000);
      expect(groupTxs[0].attachmentPath, sharedProof);
      expect(groupTxs[1].itemName, 'Es Teh Manis');
      expect(groupTxs[1].amount, 5000);
      expect(groupTxs[1].attachmentPath, sharedProof);

      // 4) Kedua debt_payments menyimpan attachmentPath yang sama & walletId == null
      final pays = await db.select(db.debtPayments).get();
      expect(pays.length, 2);
      for (final p in pays) {
        expect(p.attachmentPath, sharedProof);
        expect(p.walletId, isNull);
      }

      // 5) Laporan pengeluaran = 18.000 tepat
      final startKey = AppDateUtils.toDayKey(DateTime(2026, 12, 1));
      final endKey = AppDateUtils.toDayKey(DateTime(2026, 12, 31));
      expect((await db.getPeriodSummary(startKey, endKey)).expense, 18000);
    });

    test('#2b — Batch Settle Piutang (they_owe): menambah saldo dompet penerima sekali per item tanpa masuk Laporan Pemasukan', () async {
      final env = await seedEnv();
      final biyu = await db.findOrCreatePerson('Biyu');

      final p1 = await db
          .into(db.debts)
          .insert(
            DebtsCompanion.insert(
              personId: biyu.id,
              direction: 'they_owe',
              principal: 20000,
              note: const Value('tiket bioskop'),
              createdAt: DateTime(2026, 12, 10).toUtc().millisecondsSinceEpoch,
            ),
          );
      final p2 = await db
          .into(db.debts)
          .insert(
            DebtsCompanion.insert(
              personId: biyu.id,
              direction: 'they_owe',
              principal: 15000,
              note: const Value('popcorn'),
              createdAt: DateTime(2026, 12, 10).toUtc().millisecondsSinceEpoch,
            ),
          );

      const proof = '/storage/sakuin/attachments/tf_masuk_35rb.jpg';
      final res = await db.batchSettleDebts(
        items: [
          BatchSettleDebtItemInput(debtId: p1, amount: 20000),
          BatchSettleDebtItemInput(debtId: p2, amount: 15000),
        ],
        paidAt: DateTime(2026, 12, 16),
        walletId: env.bniId,
        recordAsExpense: true, // diabaikan untuk they_owe!
        attachmentPath: proof,
      );

      expect(res.splitGroupId, isNull);
      expect((await db.getWalletWithBalance(env.bniId))!.balance, 1035000);

      final startKey = AppDateUtils.toDayKey(DateTime(2026, 12, 1));
      final endKey = AppDateUtils.toDayKey(DateTime(2026, 12, 31));
      expect((await db.getPeriodSummary(startKey, endKey)).income, 0);
      expect((await db.getPeriodSummary(startKey, endKey)).expense, 0);
    });

    // -----------------------------------------------------------------------
    // 3. Smart Title Case Formatter + Migrasi Data Lama (tanpa ubah note!)
    // -----------------------------------------------------------------------

    test('#3a — TextFormatter.toSmartTitleCase handles Indonesian words, acronyms, brands, punctuation, & qty', () {
      expect(TextFormatter.toSmartTitleCase('bubur ayam'), 'Bubur Ayam');
      expect(
        TextFormatter.toSmartTitleCase('  nasi   goreng   spesial  '),
        'Nasi Goreng Spesial',
      );
      expect(
        TextFormatter.toSmartTitleCase('pembayaran qris bni'),
        'Pembayaran QRIS BNI',
      );
      expect(
        TextFormatter.toSmartTitleCase('topup gopay via shopeepay'),
        'Topup GoPay Via ShopeePay',
      );
      expect(
        TextFormatter.toSmartTitleCase('mcd ayam goreng'),
        'McD Ayam Goreng',
      );
      expect(
        TextFormatter.toSmartTitleCase('tagihan pln & bpjs'),
        'Tagihan PLN & BPJS',
      );
      expect(
        TextFormatter.toSmartTitleCase('ayam-goreng (telur)'),
        'Ayam-Goreng (Telur)',
      );
      expect(
        TextFormatter.toSmartTitleCase('2x kopi susu 500ml'),
        '2x Kopi Susu 500ml',
      );
      expect(
        TextFormatter.toSmartTitleCase('BUBUR AYAM KANG ASEP'),
        'Bubur Ayam Kang Asep',
      );
      expect(TextFormatter.toSmartTitleCaseOrNull('   '), isNull);
    });

    test('#3b — normalizeAllExistingNamesToTitleCase menyeragamkan seluruh nama lama & MEMBIARKAN catatan (note) apa adanya', () async {
      final env = await seedEnv();
      final now = DateTime(2026, 12, 16).toUtc().millisecondsSinceEpoch;
      final dayKey = AppDateUtils.toDayKey(DateTime(2026, 12, 16));

      // Insert raw lowercase rows langsung ke DB (simulasi data lama v8 sebelum migrasi v9)
      const rawNote = 'beli pagi-pagi biar ga kehabisan sama temen kosan';
      final txId = await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              type: 'expense',
              amount: 15000,
              walletId: env.gopayId,
              itemName: const Value('bubur ayam komplit'),
              merchantName: const Value('warung pak kumis qris'),
              note: const Value(rawNote),
              occurredAt: now,
              dayKey: dayKey,
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db
          .into(db.itemMemory)
          .insert(
            ItemMemoryCompanion.insert(
              nameNormalized: 'bubur ayam komplit',
              displayName: 'bubur ayam komplit',
              type: 'expense',
              lastAmount: 15000,
              lastMerchantName: const Value('warung pak kumis'),
              lastNote: const Value(rawNote),
              lastUsedAt: now,
            ),
          );
      await db
          .into(db.merchantMemory)
          .insert(
            MerchantMemoryCompanion.insert(
              merchantNormalized: 'warung pak kumis',
              displayMerchant: 'warung pak kumis',
              lastItemName: const Value('bubur ayam'),
              lastAmount: 15000,
              lastNote: const Value(rawNote),
              lastUsedAt: now,
            ),
          );
      final personId = await db
          .into(db.people)
          .insert(
            PeopleCompanion.insert(
              name: 'biyu pratama',
              note: const Value('teman sekamar di bandung'),
            ),
          );
      final fundId = await db
          .into(db.trustFunds)
          .insert(
            TrustFundsCompanion.insert(
              title: 'liburan bandung bunda',
              ownerName: 'bunda tersayang',
              note: const Value('uang titipan selama 3 hari'),
              color: 0xFF009688,
              createdAt: now,
            ),
          );
      await db
          .into(db.trustEntries)
          .insert(
            TrustEntriesCompanion.insert(
              trustFundId: fundId,
              entryType: 'spend',
              amount: 45000,
              walletId: Value(env.gopayId),
              title: 'sate maranggi',
              merchantName: const Value('rm sunda'),
              note: const Value('pesen tanpa lemak ya'),
              occurredAt: now,
              dayKey: dayKey,
              createdAt: now,
            ),
          );
      final tplId = await db
          .into(db.transactionTemplates)
          .insert(
            TransactionTemplatesCompanion.insert(
              name: 'sarapan rutin',
              merchantName: const Value('kantin depan'),
              note: const Value('paket hemat setiap senin'),
              createdAt: now,
            ),
          );
      await db
          .into(db.transactionTemplateItems)
          .insert(
            TransactionTemplateItemsCompanion.insert(
              templateId: tplId,
              itemName: 'nasi uduk telur',
              unitPrice: 12000,
              amount: 12000,
              note: const Value('sambal dipisah'),
            ),
          );
      await db
          .into(db.recurringRules)
          .insert(
            RecurringRulesCompanion.insert(
              title: 'bayar wifi indihome',
              type: 'expense',
              amount: 350000,
              walletId: env.bniId,
              note: const Value('jatuh tempo tiap tanggal 20'),
              frequency: 'monthly',
              nextDue: dayKey,
            ),
          );

      // Jalankan migrasi normalisasi v9
      final count = await db.normalizeAllExistingNamesToTitleCase();
      expect(count, greaterThanOrEqualTo(9));

      // Verifikasi semua nama jadi Title Case, TAPI seluruh `note` TIDAK BERUBAH!
      final tx = await (db.select(
        db.transactions,
      )..where((t) => t.id.equals(txId))).getSingle();
      expect(tx.itemName, 'Bubur Ayam Komplit');
      expect(tx.merchantName, 'Warung Pak Kumis QRIS');
      expect(tx.note, rawNote);

      final im = (await db.select(db.itemMemory).get()).single;
      expect(im.displayName, 'Bubur Ayam Komplit');
      expect(im.lastMerchantName, 'Warung Pak Kumis');
      expect(im.lastNote, rawNote);

      final mm = (await db.select(db.merchantMemory).get()).single;
      expect(mm.displayMerchant, 'Warung Pak Kumis');
      expect(mm.lastItemName, 'Bubur Ayam');
      expect(mm.lastNote, rawNote);

      final person = await (db.select(
        db.people,
      )..where((p) => p.id.equals(personId))).getSingle();
      expect(person.name, 'Biyu Pratama');
      expect(person.note, 'teman sekamar di bandung');

      final fund = await (db.select(
        db.trustFunds,
      )..where((f) => f.id.equals(fundId))).getSingle();
      expect(fund.title, 'Liburan Bandung Bunda');
      expect(fund.ownerName, 'Bunda Tersayang');
      expect(fund.note, 'uang titipan selama 3 hari');

      final te = (await db.select(db.trustEntries).get()).single;
      expect(te.title, 'Sate Maranggi');
      expect(te.merchantName, 'Rm Sunda');
      expect(te.note, 'pesen tanpa lemak ya');

      final tpl = (await db.select(db.transactionTemplates).get()).single;
      expect(tpl.name, 'Sarapan Rutin');
      expect(tpl.merchantName, 'Kantin Depan');
      expect(tpl.note, 'paket hemat setiap senin');

      final ti = (await db.select(db.transactionTemplateItems).get()).single;
      expect(ti.itemName, 'Nasi Uduk Telur');
      expect(ti.note, 'sambal dipisah');

      final rec = (await db.select(db.recurringRules).get()).single;
      expect(rec.title, 'Bayar WIFI IndiHome');
      expect(rec.note, 'jatuh tempo tiap tanggal 20');
    });

    // -----------------------------------------------------------------------
    // 4. Backup & Restore v9 (Preserve DebtPayment.attachmentPath + Title Case)
    // -----------------------------------------------------------------------

    test('#4 — Backup & Restore v9 mempertahankan DebtPayment.attachmentPath & kompatibel dengan backup v8', () async {
      final env = await seedEnv();
      final biyu = await db.findOrCreatePerson('biyu');
      final d1 = await db
          .into(db.debts)
          .insert(
            DebtsCompanion.insert(
              personId: biyu.id,
              direction: 'i_owe',
              principal: 13000,
              note: const Value('bubur ayam'),
              createdAt: DateTime(2026, 12, 15).toUtc().millisecondsSinceEpoch,
            ),
          );
      await db.addDebtPaymentAsExpense(
        debtId: d1,
        amount: 13000,
        paidAt: DateTime(2026, 12, 16),
        walletId: env.gopayId,
        categoryId: env.foodCatId,
        itemName: 'bubur ayam',
        merchantName: 'biyu',
        attachmentPath: '/storage/sakuin/attachments/proof_13k.jpg',
      );

      final svc = BackupService(db);
      final jsonStr = await svc.buildJsonBackup();
      final preview = svc.parseBackupJson(jsonStr);
      expect(preview.schemaVersion, BackupService.currentBackupVersion);
      expect(preview.schemaVersion, 9);

      // Restore ke DB baru (overwrite)
      final db2 = AppDatabase(NativeDatabase.memory());
      addTearDown(db2.close);
      final svc2 = BackupService(db2);
      await svc2.restoreBackup(preview, replaceExisting: true);

      final restoredPay = (await db2.select(db2.debtPayments).get()).single;
      expect(
        restoredPay.attachmentPath,
        '/storage/sakuin/attachments/proof_13k.jpg',
      );
      final restoredTx = (await db2.select(db2.transactions).get()).single;
      expect(restoredTx.itemName, 'Bubur Ayam');
      expect(restoredTx.merchantName, 'Biyu');

      // Simulasi restore JSON lama v8 (tanpa field attachmentPath pada debt_payments & nama lowercase)
      final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
      decoded['backup_version'] = 8;
      final data = decoded['data'] as Map<String, dynamic>;
      final dpList = (data['debt_payments'] as List)
          .cast<Map<String, dynamic>>();
      for (final dp in dpList) {
        dp.remove('attachmentPath');
      }
      final txList = (data['transactions'] as List)
          .cast<Map<String, dynamic>>();
      txList.first['itemName'] = 'bubur ayam lama';
      txList.first['note'] = 'catatan huruf kecil tetap';

      final db3 = AppDatabase(NativeDatabase.memory());
      addTearDown(db3.close);
      final svc3 = BackupService(db3);
      final previewV8 = svc3.parseBackupJson(jsonEncode(decoded));
      await svc3.restoreBackup(previewV8, replaceExisting: true);

      final migratedTx = (await db3.select(db3.transactions).get()).single;
      expect(migratedTx.itemName, 'Bubur Ayam Lama');
      expect(migratedTx.note, 'catatan huruf kecil tetap');
    });
  });
}
