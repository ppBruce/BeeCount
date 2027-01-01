import 'package:beecount/data/db.dart';
import 'package:beecount/providers/recurring_bill_sort_provider.dart';
import 'package:beecount/utils/recurring_bill_sort.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<List<RecurringTransaction>> _seedRules(
  BeeDatabase db, {
  required List<(int, int, bool)> specs,
}) async {
  await db.customStatement(
      "INSERT INTO ledgers(id,name,currency) VALUES(1,'排序测试账本','CNY')");
  for (final (id, offsetDays, enabled) in specs) {
    final start = DateTime.now()
        .add(Duration(days: offsetDays));
    final startDate = DateTime(start.year, start.month, start.day);
    await db.customStatement(
      'INSERT INTO recurring_transactions'
      '(id,ledger_id,type,amount,frequency,interval,start_date,enabled) '
      'VALUES(?,?,?,?,?,?,?,?)',
      [
        id,
        1,
        'expense',
        10.0,
        'daily',
        1,
        startDate.millisecondsSinceEpoch ~/ 1000,
        enabled ? 1 : 0,
      ],
    );
  }
  return db.select(db.recurringTransactions).get();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('recurring bill sort helpers', () {
    late BeeDatabase db;
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      db = BeeDatabase.forTesting(NativeDatabase.memory());
    });
    tearDown(() async => db.close());

    test('next billing date ascending, null dates last, id tie-break', () async {
      final records = await _seedRules(db, specs: [
        (1, 5, true),
        (2, 2, true),
        (3, 2, true),
        (4, 1, false),
        (5, 1, false),
      ]);
      final sorted = sortRecurringByNextDate(records);
      expect(sorted.map((r) => r.id).toList(), [2, 3, 1, 4, 5]);

      final reversedInput = records.reversed.toList();
      final sortedAgain = sortRecurringByNextDate(reversedInput);
      expect(sortedAgain.map((r) => r.id).toList(), [2, 3, 1, 4, 5]);

      final map = computeRecurringNextDateMap(records);
      expect(map[4], isNull);
      expect(map[1], isNotNull);
    });

    test('manual order keeps saved ids first and appends new ones by id', () async {
      final records = await _seedRules(db, specs: [
        (1, 5, true),
        (2, 2, true),
        (3, 3, true),
        (4, 4, true),
      ]);
      final manual = applyManualRecurringOrder(records, [4, 99, 4, 2]);
      expect(manual.map((r) => r.id).toList(), [4, 2, 1, 3]);

      final emptySaved = applyManualRecurringOrder(records, const []);
      expect(emptySaved.map((r) => r.id).toList(), [1, 2, 3, 4]);
    });
  });

  test('sort mode and manual order providers persist locally', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(
        await container.read(recurringBillSortModeProvider.future),
        RecurringBillSortMode.nextDate);
    expect(
        await container.read(recurringBillManualOrderProvider.future), isEmpty);

    await container
        .read(recurringBillSortModeProvider.notifier)
        .setMode(RecurringBillSortMode.manual);
    await container
        .read(recurringBillManualOrderProvider.notifier)
        .setOrder([3, 1, 2]);

    expect(container.read(recurringBillSortModeProvider).valueOrNull,
        RecurringBillSortMode.manual);
    expect(container.read(recurringBillManualOrderProvider).valueOrNull,
        [3, 1, 2]);
  });
}
