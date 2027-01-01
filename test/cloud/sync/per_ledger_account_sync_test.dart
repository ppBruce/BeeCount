import 'package:beecount/cloud/sync/change_tracker.dart';
import 'package:beecount/cloud/sync/sync_engine.dart';
import 'package:beecount/data/db.dart';
import 'package:beecount/data/repositories/local/local_repository.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '_fakes/fake_beecount_cloud_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late BeeDatabase db;
  late ChangeTracker tracker;
  late LocalRepository repo;
  late FakeBeeCountCloudProvider provider;
  late SyncEngine engine;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = BeeDatabase.forTesting(NativeDatabase.memory());
    tracker = ChangeTracker(db);
    repo = LocalRepository(db, changeTracker: tracker);
    provider = FakeBeeCountCloudProvider();
    engine = SyncEngine(
      db: db,
      provider: provider,
      changeTracker: tracker,
      repo: repo,
    );
  });

  tearDown(() async {
    await engine.dispose();
    await db.close();
  });

  Future<int> insertLedger(String name, String syncId) =>
      db.into(db.ledgers).insert(LedgersCompanion.insert(
            name: name,
            syncId: Value(syncId),
          ));

  test('push 账户携带所属账本 ledgerSyncId 且保持 user-global 外层通道', () async {
    await insertLedger('L1', 'l-sync-1');
    final l2 = await insertLedger('L2', 'l-sync-2');
    await repo.createAccount(
      ledgerId: l2,
      name: '独立钱包',
      syncId: 'acc-push-1',
    );

    await engine.pushUserGlobalEntities();

    final pushed = provider.pushedBatches
        .expand((b) => b)
        .where((c) => c['entity_type'] == 'account')
        .toList();
    expect(pushed, hasLength(1));
    final wire = pushed.single;
    expect(wire['entity_sync_id'], 'acc-push-1');
    expect(wire['ledger_id'], isNull);
    expect(wire['scope'], 'user');
    expect((wire['payload'] as Map)['ledgerSyncId'], 'l-sync-2');
  });

  test('pull 账户按 payload.ledgerSyncId 归属对应账本', () async {
    final l1 = await insertLedger('L1', 'l-sync-1');
    final l2 = await insertLedger('L2', 'l-sync-2');

    provider.pushFakeChange(
      entityType: 'account',
      entitySyncId: 'acc-remote-1',
      ledgerId: '__user_global__',
      payload: {
        'syncId': 'acc-remote-1',
        'name': '云端钱包',
        'type': 'cash',
        'currency': 'CNY',
        'ledgerSyncId': 'l-sync-2',
      },
    );
    await engine.pull('');

    final rows = await db.select(db.accounts).get();
    expect(rows, hasLength(1));
    expect(rows.single.ledgerId, l2);
    expect(rows.single.ledgerId, isNot(l1));

    // 旧版 payload 无 ledgerSyncId 更新该账户时保留已有归属账本
    provider.pushFakeChange(
      entityType: 'account',
      entitySyncId: 'acc-remote-1',
      ledgerId: '',
      payload: {
        'syncId': 'acc-remote-1',
        'name': '云端钱包改名',
        'type': 'cash',
        'currency': 'CNY',
      },
    );
    await engine.pull('');

    final updated = await db.select(db.accounts).get();
    expect(updated, hasLength(1));
    expect(updated.single.name, '云端钱包改名');
    expect(updated.single.ledgerId, l2);
  });

  test('pull 收编本地无 syncId 账户时限定在目标账本内，不误收其它账本同名账户', () async {
    final l1 = await insertLedger('L1', 'l-sync-1');
    final l2 = await insertLedger('L2', 'l-sync-2');
    await db.into(db.accounts).insert(AccountsCompanion.insert(
      ledgerId: l1,
      name: '现金',
      syncId: const Value(null),
    ));

    provider.pushFakeChange(
      entityType: 'account',
      entitySyncId: 'acc-l2-cash',
      ledgerId: '__user_global__',
      payload: {
        'syncId': 'acc-l2-cash',
        'name': '现金',
        'type': 'cash',
        'currency': 'CNY',
        'ledgerSyncId': 'l-sync-2',
      },
    );
    await engine.pull('');

    final all = await db.select(db.accounts).get();
    expect(all, hasLength(2));
    final inL1 = all.singleWhere((a) => a.ledgerId == l1);
    final inL2 = all.singleWhere((a) => a.ledgerId == l2);
    expect(inL1.syncId, isNull);
    expect(inL2.syncId, 'acc-l2-cash');
  });
}
