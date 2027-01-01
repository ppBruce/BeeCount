import 'package:beecount/data/db.dart';
import 'package:beecount/data/repositories/local/local_repository.dart';
import 'package:beecount/l10n/app_localizations.dart';
import 'package:beecount/pages/transaction/recurring_transaction_page.dart';
import 'package:beecount/providers.dart';
import 'package:beecount/providers/recurring_bill_sort_provider.dart';
import 'package:beecount_business_ui/beecount_business_ui.dart';
import 'package:beecount_ui/beecount_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late BeeDatabase db;
  late LocalRepository repo;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'auto_sync': false});
    db = BeeDatabase.forTesting(NativeDatabase.memory());
    repo = LocalRepository(db);
    await db.customStatement(
        "INSERT INTO ledgers(id,name,currency) VALUES(1,'周期排序账本','CNY')");
    await db.customStatement(
        "INSERT INTO categories(id,name,kind,icon) VALUES(9,'餐饮','expense','restaurant')");
    await _insertRule(db, id: 1, offsetDays: 5, note: '五天后再记账');
    await _insertRule(db, id: 2, offsetDays: 2, note: '两天后再记账');
    await _insertRule(db, id: 3, offsetDays: 1, note: '暂停的账单', enabled: false);
  });

  tearDown(() async => db.close());

  Widget host(Widget child) => ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          repositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          theme: beeTheme(),
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: child,
        ),
      );

  double yOf(WidgetTester tester, int ruleId) =>
      tester.getTopLeft(find.byKey(ValueKey('recurring-rule-$ruleId'))).dy;

  Future<void> settle(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pumpAndSettle();
  }

  testWidgets('默认按下次记账日期升序，暂停无日期排最后', (tester) async {
    tester.view.physicalSize = const Size(420, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(host(const RecurringTransactionPage()));
    await settle(tester);

    expect(find.byType(ReorderableListView), findsNothing);
    expect(yOf(tester, 2), lessThan(yOf(tester, 1)));
    expect(yOf(tester, 1), lessThan(yOf(tester, 3)));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('手动排序模式拖拽调整顺序并持久化，切回下次日期恢复默认排序', (tester) async {
    tester.view.physicalSize = const Size(420, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(host(const RecurringTransactionPage()));
    await settle(tester);

    await tester.tap(find.byKey(const ValueKey('recurring-sort-button')));
    await settle(tester);
    expect(find.text('下次记账日期'), findsOneWidget);
    expect(find.text('手动排序'), findsOneWidget);
    await tester.tap(find.text('手动排序').last);
    await settle(tester);

    expect(find.byType(ReorderableListView), findsOneWidget);
    expect(find.text('拖动右侧把手调整顺序'), findsOneWidget);
    expect(yOf(tester, 2), lessThan(yOf(tester, 1)));
    expect(yOf(tester, 1), lessThan(yOf(tester, 3)));

    final handles = find.byType(ReorderableDragStartListener);
    expect(handles, findsNWidgets(3));
    await tester.drag(handles.at(2), const Offset(0, -700));
    await settle(tester);

    expect(yOf(tester, 3), lessThan(yOf(tester, 2)));
    expect(yOf(tester, 2), lessThan(yOf(tester, 1)));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('recurring_bill_manual_order'), ['3', '2', '1']);
    expect(prefs.getString('recurring_bill_sort_mode'), 'manual');

    await tester.tap(find.byKey(const ValueKey('recurring-sort-button')));
    await settle(tester);
    await tester.tap(find.text('下次记账日期').last);
    await settle(tester);
    expect(find.byType(ReorderableListView), findsNothing);
    expect(yOf(tester, 2), lessThan(yOf(tester, 1)));
    expect(yOf(tester, 1), lessThan(yOf(tester, 3)));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });
}

Future<void> _insertRule(BeeDatabase db,
    {required int id,
    required int offsetDays,
    required String note,
    bool enabled = true}) async {
  final raw = DateTime.now().add(Duration(days: offsetDays));
  final start = DateTime(raw.year, raw.month, raw.day);
  await db.customStatement(
      'INSERT INTO recurring_transactions'
      '(id,ledger_id,type,amount,category_id,frequency,interval,start_date,note,enabled) '
      'VALUES(?,?,?,?,?,?,?,?,?,?)',
      [
        id,
        1,
        'expense',
        50.0,
        9,
        'daily',
        1,
        start.millisecondsSinceEpoch ~/ 1000,
        note,
        enabled ? 1 : 0,
      ]);
}
