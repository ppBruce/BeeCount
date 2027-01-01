import 'dart:io';

import 'package:beecount/data/db.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<BeeDatabase> openAt(File file) async =>
      BeeDatabase.forTesting(NativeDatabase(file));

  Future<void> seedV40(BeeDatabase db) async {
    await db.customStatement(
        "INSERT INTO ledgers(id,name,currency,sync_id) VALUES(1,'L1','CNY','l-sync-1')");
    await db.customStatement(
        "INSERT INTO ledgers(id,name,currency,sync_id) VALUES(2,'L2','CNY','l-sync-2')");

    // id=10: ledger_id=1，但被账本 1、2 共同引用
    await db.customStatement("INSERT INTO accounts"
        '(id,ledger_id,name,type,currency,initial_balance,sort_order,sync_id) '
        "VALUES(10,1,'SharedWallet','cash','CNY',100,0,'acc-sync-10')");
    // id=20: 旧全局账户 ledger_id=0 且 sync_id 为 NULL，账本 1、2 各引用一次
    await db.customStatement("INSERT INTO accounts"
        '(id,ledger_id,name,type,currency,initial_balance,sort_order,sync_id) '
        "VALUES(20,0,'LegacyShared','bank_card','CNY',50,0,NULL)");
    // id=30: 仅属于账本 2，无跨账本引用
    await db.customStatement("INSERT INTO accounts"
        '(id,ledger_id,name,type,currency,initial_balance,sort_order,sync_id) '
        "VALUES(30,2,'OnlyL2','cash','CNY',20,0,'acc-sync-30')");
    // id=40: 无引用的 ledger_id=0 账户
    await db.customStatement("INSERT INTO accounts"
        '(id,ledger_id,name,type,currency,initial_balance,sort_order,sync_id) '
        "VALUES(40,0,'Orphan','cash','CNY',5,0,'acc-sync-40')");

    // 账本 1: 支出引用 10, 收入引用 20, 转账 20 -> 10
    await db.customStatement('INSERT INTO transactions'
        '(id,ledger_id,type,amount,account_id,happened_at) '
        "VALUES(101,1,'expense',10,10,1792972800)");
    await db.customStatement('INSERT INTO transactions'
        '(id,ledger_id,type,amount,account_id,happened_at) '
        "VALUES(102,1,'income',10,20,1792972800)");
    await db.customStatement('INSERT INTO transactions'
        '(id,ledger_id,type,amount,account_id,to_account_id,happened_at) '
        "VALUES(103,1,'transfer',10,20,10,1792972800)");

    // 账本 2: 支出引用 10, 转账 20 -> 10, 周期账单引用 10, AI 草稿引用 20
    await db.customStatement('INSERT INTO transactions'
        '(id,ledger_id,type,amount,account_id,happened_at) '
        "VALUES(201,2,'expense',10,10,1792972800)");
    await db.customStatement('INSERT INTO transactions'
        '(id,ledger_id,type,amount,account_id,to_account_id,happened_at) '
        "VALUES(202,2,'transfer',10,20,10,1792972800)");
    await db.customStatement('INSERT INTO recurring_transactions'
        '(id,ledger_id,type,amount,account_id,frequency,start_date) '
        "VALUES(301,2,'expense',30,10,'monthly',1792972800)");
    await db.customStatement('INSERT INTO ai_recognition_drafts'
        '(id,task_id,status,type,amount,happened_at,ledger_id,account_id) '
        "VALUES('draft-1','task-1','pending','expense',5,1792972800,2,20)");
  }

  test('v40 -> v41 按引用账本拆分共用账户并重映射引用、记录 user-global outbox',
      () async {
    final dir = await Directory.systemTemp.createTemp('beecount-v41-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/v41.sqlite');

    var db = await openAt(file);
    await seedV40(db);
    await db.customStatement('PRAGMA user_version=40');
    await db.close();

    db = await openAt(file);
    try {
      expect(
          (await db.customSelect('PRAGMA user_version').getSingle())
              .read<int>('user_version'),
          41);
      expect(db.schemaVersion, 41);

      final all = await db.select(db.accounts).get();
      final byId = {for (final a in all) a.id: a};

      // 原 id=10 留在账本 1，账本 2 获得同名克隆
      expect(byId[10]!.ledgerId, 1);
      expect(byId[10]!.syncId, 'acc-sync-10');
      final clones10 = all
          .where((a) => a.ledgerId == 2 && a.name == 'SharedWallet')
          .toList();
      expect(clones10, hasLength(1));
      final clone10 = clones10.single;
      expect(clone10.id, isNot(10));
      expect(clone10.syncId, isNotEmpty);
      expect(clone10.syncId, isNot('acc-sync-10'));
      expect(clone10.initialBalance, 100);
      expect(clone10.currency, 'CNY');

      // id=20 主账本为 1（引用次数平局取最小 id），补齐 syncId，并在账本 2 建克隆
      final legacy20 = byId[20]!;
      expect(legacy20.ledgerId, 1);
      expect(legacy20.syncId, isNotNull);
      expect(legacy20.syncId, isNotEmpty);
      final clones20 = all
          .where((a) => a.ledgerId == 2 && a.name == 'LegacyShared')
          .toList();
      expect(clones20, hasLength(1));
      final clone20 = clones20.single;
      expect(clone20.syncId, isNot(legacy20.syncId));

      // id=30 保持不动；id=40 无引用归入首个账本 1
      expect(byId[30]!.ledgerId, 2);
      expect(byId[40]!.ledgerId, 1);

      // 所有账户 syncId 非空且全局唯一
      final syncIds = all.map((a) => a.syncId).toList();
      expect(syncIds.every((s) => s != null && s.isNotEmpty), isTrue);
      expect(syncIds.toSet(), hasLength(syncIds.length));

      // 账本 1 引用不变
      Future<Transaction> tx(int id) =>
          (db.select(db.transactions)..where((t) => t.id.equals(id)))
              .getSingle();
      expect((await tx(101)).accountId, 10);
      expect((await tx(102)).accountId, 20);
      expect((await tx(103)).accountId, 20);
      expect((await tx(103)).toAccountId, 10);

      // 账本 2 引用全部改指克隆
      expect((await tx(201)).accountId, clone10.id);
      expect((await tx(202)).accountId, clone20.id);
      expect((await tx(202)).toAccountId, clone10.id);

      final recurring =
          await (db.select(db.recurringTransactions)
                ..where((r) => r.id.equals(301)))
              .getSingle();
      expect(recurring.accountId, clone10.id);
      expect(recurring.ledgerId, 2);

      final draft = await (db.select(db.aiRecognitionDrafts)
            ..where((d) => d.id.equals('draft-1')))
          .getSingle();
      expect(draft.accountId, clone20.id);
      expect(draft.ledgerId, 2);

      // user-global outbox 记录（ledgerId 均为 0）
      final changes = await db.select(db.localChanges).get();
      final accountChanges =
          changes.where((c) => c.entityType == 'account').toList();
      expect(accountChanges, isNotEmpty);
      expect(accountChanges.every((c) => c.ledgerId == 0), isTrue);
      expect(
        accountChanges.any(
            (c) => c.action == 'create' && c.entitySyncId == clone10.syncId),
        isTrue,
      );
      expect(
        accountChanges.any(
            (c) => c.action == 'create' && c.entitySyncId == clone20.syncId),
        isTrue,
      );

      final changeCountBefore = accountChanges.length;
      await db.close();

      // 再次从 40 触发同一迁移：已完成拆分的数据保持幂等
      var db2 = await openAt(file);
      await db2.customStatement('PRAGMA user_version=40');
      await db2.close();

      db = await openAt(file);
      final afterAll = await db.select(db.accounts).get();
      expect(afterAll, hasLength(all.length));
      expect(
          afterAll.map((a) => a.syncId).toSet(), syncIds.toSet());
      final afterChanges = (await db.select(db.localChanges).get())
          .where((c) => c.entityType == 'account')
          .length;
      expect(afterChanges, changeCountBefore);
    } finally {
      await db.close();
    }
  });
}
