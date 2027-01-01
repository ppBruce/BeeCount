import 'package:beecount/cloud/sync/change_tracker.dart';
import 'package:beecount/cloud/sync/entity_serializer.dart';
import 'package:beecount/data/db.dart';
import 'package:beecount/data/repositories/exceptions.dart';
import 'package:beecount/data/repositories/local/local_repository.dart';
import 'package:beecount/utils/default_account_prefs.dart';
import 'package:beecount/utils/shared_ledger_picker_filter.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late BeeDatabase db;
  late ChangeTracker tracker;
  late LocalRepository repo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = BeeDatabase.forTesting(NativeDatabase.memory());
    tracker = ChangeTracker(db);
    repo = LocalRepository(db, changeTracker: tracker);
  });

  tearDown(() async => db.close());

  test('createAccount 允许不同账本同名、同账本拒绝重名', () async {
    final l1 = await repo.createLedger(name: 'L1');
    final l2 = await repo.createLedger(name: 'L2');

    final a1 = await repo.createAccount(ledgerId: l1, name: '现金', currency: 'CNY');
    final a2 = await repo.createAccount(ledgerId: l2, name: '现金', currency: 'CNY');
    expect(a1, isNot(a2));

    await expectLater(
      repo.createAccount(ledgerId: l1, name: '现金', currency: 'CNY'),
      throwsA(isA<DuplicateNameException>()),
    );

    final list1 = await repo.watchAccountsForLedger(l1).first;
    final list2 = await repo.watchAccountsForLedger(l2).first;
    expect(list1.map((a) => a.id), [a1]);
    expect(list2.map((a) => a.id), [a2]);
  });

  test('upsertAccount 按 (ledgerId, name) 复用并支持不同账本各自创建', () async {
    final l1 = await repo.createLedger(name: 'L1');
    final l2 = await repo.createLedger(name: 'L2');

    final id1 = await repo.upsertAccount(ledgerId: l1, name: '钱包');
    final id1Again = await repo.upsertAccount(ledgerId: l1, name: '钱包');
    final id2 = await repo.upsertAccount(ledgerId: l2, name: '钱包');

    expect(id1Again, id1);
    expect(id2, isNot(id1));
    expect((await repo.getAccount(id2))!.ledgerId, l2);
  });

  test('净资产与资产构成按 ledgerId 过滤', () async {
    final l1 = await repo.createLedger(name: 'L1');
    final l2 = await repo.createLedger(name: 'L2');
    await repo.createAccount(
        ledgerId: l1, name: 'L1资产', initialBalance: 100, currency: 'CNY');
    await repo.createAccount(
        ledgerId: l2, name: 'L2资产', initialBalance: 500, currency: 'CNY');

    final n1 = await repo.getNetWorthBreakdown(ledgerId: l1);
    final n2 = await repo.getNetWorthBreakdown(ledgerId: l2);
    expect(n1.netWorth, closeTo(100, 0.001));
    expect(n2.netWorth, closeTo(500, 0.001));

    final comp1 = await repo.getAssetCompositionByType(ledgerId: l1);
    final total1 = comp1.fold<double>(0, (sum, e) => sum + e.totalBalance);
    expect(total1, closeTo(100, 0.001));
  });

  test('setAccountBalance 的调整流水落在账户归属账本而非传入账本', () async {
    final l1 = await repo.createLedger(name: 'L1');
    final l2 = await repo.createLedger(name: 'L2');
    final acc = await repo.createAccount(
        ledgerId: l1, name: '余额户', initialBalance: 100, currency: 'CNY');

    await repo.setAccountBalance(
      ledgerId: l2,
      accountId: acc,
      targetBalance: 150,
      createBalanceAdjustment: true,
    );

    final txsL1 = await (db.select(db.transactions)
          ..where((t) => t.ledgerId.equals(l1)))
        .get();
    final txsL2 = await (db.select(db.transactions)
          ..where((t) => t.ledgerId.equals(l2)))
        .get();
    expect(txsL1, hasLength(1));
    expect(txsL1.single.accountId, acc);
    expect(txsL2, isEmpty);
    expect(await repo.getAccountBalance(acc), closeTo(150, 0.001));
  });

  test('moveTransactionsLocally 重映射到目标账本同名同币种账户并保留 null', () async {
    final localRepo = LocalRepository(db);
    final l1 = await localRepo.createLedger(name: 'L1', currency: 'CNY');
    final l2 = await localRepo.createLedger(name: 'L2', currency: 'CNY');
    final cash1 = await localRepo.createAccount(
        ledgerId: l1, name: '现金', currency: 'CNY');
    final bank1 = await localRepo.createAccount(
        ledgerId: l1, name: '银行卡', type: 'bank_card', currency: 'CNY');
    final cash2 = await localRepo.createAccount(
        ledgerId: l2, name: '现金', currency: 'CNY');

    final now = DateTime(2026, 1, 10);
    final expenseId = await localRepo.addTransaction(
      ledgerId: l1,
      type: 'expense',
      amount: 20,
      currencyCode: 'CNY',
      nativeAmount: 20,
      accountId: cash1,
      happenedAt: now,
    );
    final transferId = await localRepo.addTransaction(
      ledgerId: l1,
      type: 'transfer',
      amount: 50,
      currencyCode: 'CNY',
      nativeAmount: 50,
      accountId: cash1,
      toAccountId: bank1,
      happenedAt: now,
    );
    final noAccountId = await localRepo.addTransaction(
      ledgerId: l1,
      type: 'expense',
      amount: 5,
      currencyCode: 'CNY',
      nativeAmount: 5,
      happenedAt: now,
    );

    final moved = await localRepo.moveTransactionsLocally(
      sourceLedgerId: l1,
      targetLedgerId: l2,
      transactionIds: {expenseId, transferId, noAccountId},
    );
    expect(moved, 3);

    final tExpense = (await localRepo.getTransactionById(expenseId))!;
    expect(tExpense.ledgerId, l2);
    expect(tExpense.accountId, cash2);

    final tTransfer = (await localRepo.getTransactionById(transferId))!;
    expect(tTransfer.ledgerId, l2);
    expect(tTransfer.accountId, cash2);
    expect(tTransfer.toAccountId, isNotNull);
    expect(tTransfer.toAccountId, isNot(bank1));
    final newTo = (await localRepo.getAccount(tTransfer.toAccountId!))!;
    expect(newTo.ledgerId, l2);
    expect(newTo.name, '银行卡');
    expect(newTo.currency, 'CNY');

    final tNone = (await localRepo.getTransactionById(noAccountId))!;
    expect(tNone.ledgerId, l2);
    expect(tNone.accountId, isNull);

    // 源账本账户本身不被删除或改动
    expect((await localRepo.getAccount(cash1))!.ledgerId, l1);
    expect((await localRepo.getAccount(bank1))!.ledgerId, l1);
  });

  test('deleteLedger 只删除本账本账户并登记 user-global account 删除 outbox', () async {
    final l1 = await repo.createLedger(name: 'L1');
    final l2 = await repo.createLedger(name: 'L2');
    final a1 = await repo.createAccount(ledgerId: l1, name: '同名');
    final a2 = await repo.createAccount(ledgerId: l2, name: '同名');
    final sync1 = (await repo.getAccount(a1))!.syncId!;

    await repo.deleteLedger(l1);

    expect(await repo.getAccount(a1), isNull);
    expect(await repo.getAccount(a2), isNotNull);

    final changes = await db.select(db.localChanges).get();
    final accDeletes = changes
        .where((c) => c.entityType == 'account' && c.action == 'delete')
        .toList();
    expect(accDeletes.any((c) => c.entitySyncId == sync1 && c.ledgerId == 0),
        isTrue);
    expect(accDeletes.any((c) => c.entityId == a2), isFalse);
  });

  test('EntitySerializer.serializeAccount 按需携带 ledgerSyncId', () async {
    final l1 = await repo.createLedger(name: 'L1');
    final id = await repo.createAccount(ledgerId: l1, name: '序列化');
    final account = (await repo.getAccount(id))!;

    expect(EntitySerializer.serializeAccount(account)['ledgerSyncId'], isNull);
    expect(
      EntitySerializer.serializeAccount(account, ledgerSyncId: 'ledger-sync-x')
          ['ledgerSyncId'],
      'ledger-sync-x',
    );
  });

  test('filterAccountsForLedger 非 Editor 仅返回当前账本非隐藏账户', () async {
    final l1 = await repo.createLedger(name: 'L1');
    final l2 = await repo.createLedger(name: 'L2');
    final a1 = await repo.createAccount(ledgerId: l1, name: '可见');
    final a2 = await repo.createAccount(ledgerId: l2, name: '可见');
    final hidden1 = await repo.createAccount(ledgerId: l1, name: '隐藏');
    await repo.setAccountHidden(hidden1, true);
    final all = await repo.getAllAccounts();

    final ctx = LedgerPickerContext(
      ledgerSyncId: 'l1-sync',
      isShared: false,
      myRole: 'owner',
      ledgerId: l1,
    );
    final filtered = await db.filterAccountsForLedger(all, ctx);
    expect(filtered.map((a) => a.id), [a1]);
    expect(filtered.map((a) => a.id), isNot(contains(a2)));
  });

  test('默认账户偏好按账本隔离读写并校验归属', () async {
    final l1 = await repo.createLedger(name: 'L1');
    final l2 = await repo.createLedger(name: 'L2');
    final a1 = await repo.createAccount(ledgerId: l1, name: 'A1');
    final a2 = await repo.createAccount(ledgerId: l2, name: 'A2');

    final prefs = await SharedPreferences.getInstance();
    await writeDefaultAccountIdForLedger(prefs,
        isIncome: false, ledgerId: l1, accountId: a1);
    await writeDefaultAccountIdForLedger(prefs,
        isIncome: false, ledgerId: l2, accountId: a2);

    expect(
      await readDefaultAccountIdForLedger(prefs,
          isIncome: false, ledgerId: l1, loadAccount: repo.getAccount),
      a1,
    );
    expect(
      await readDefaultAccountIdForLedger(prefs,
          isIncome: false, ledgerId: l2, loadAccount: repo.getAccount),
      a2,
    );

    // 仅在全局 mirror 中残留的其它账本账户不会被当前账本采纳
    await prefs.setInt('default_income_account_id', a2);
    expect(
      await readDefaultAccountIdForLedger(prefs,
          isIncome: true, ledgerId: l1, loadAccount: repo.getAccount),
      isNull,
    );
  });
}
