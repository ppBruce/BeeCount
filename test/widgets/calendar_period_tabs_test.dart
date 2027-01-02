import 'package:beecount/cloud/sync_service.dart';
import 'package:beecount/data/db.dart';
import 'package:beecount/data/repositories/local/local_repository.dart';
import 'package:beecount/l10n/app_localizations.dart';
import 'package:beecount/pages/calendar/calendar_page.dart';
import 'package:beecount/pages/calendar/widgets/calendar_month_view.dart';
import 'package:beecount/pages/transaction/transaction_editor_page.dart';
import 'package:beecount/providers.dart';
import 'package:beecount/providers/calendar_providers.dart';
import 'package:beecount/pages/shared/transactions/transaction_list_item.dart';
import 'package:beecount_ui/beecount_ui.dart';
import 'package:beecount_business_ui/beecount_business_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:table_calendar/table_calendar.dart';

void main() {
  late BeeDatabase db;
  late LocalRepository repo;
  late ProviderContainer c;

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final monday = DateTime(now.year, now.month, now.day - (now.weekday - 1));

  Set<String> visibleTitles(WidgetTester t) => t
      .widgetList<TransactionListItem>(find.byType(TransactionListItem))
      .map((w) => w.title)
      .toSet();

  Future<void> insertTx(String note, DateTime at, double amount,
          {String type = 'expense'}) =>
      db.customStatement(
          'INSERT INTO transactions(ledger_id,type,amount,happened_at,note,exclude_from_stats,exclude_from_budget) VALUES(1,?,?,?,?,0,0)',
          [type, amount, at.millisecondsSinceEpoch ~/ 1000, note]);

  setUp(() async {
    SharedPreferences.setMockInitialValues({'auto_sync': false});
    db = BeeDatabase.forTesting(NativeDatabase.memory());
    repo = LocalRepository(db);
    await db.customStatement(
        "INSERT INTO ledgers(id,name,currency) VALUES(1,'时段测试账本','CNY')");
    await insertTx('今天早餐', DateTime(now.year, now.month, now.day, 9), 10);
    await insertTx(
        '昨天流水', DateTime(today.year, today.month, today.day - 1, 10), 20);
    await insertTx(
        '明天流水', DateTime(today.year, today.month, today.day + 1, 11), 25);
    await insertTx('本周内流水', DateTime(monday.year, monday.month, monday.day, 8), 30);
    await insertTx(
        '上周日流水',
        DateTime(today.year, today.month,
            today.day - (now.weekday - 1) - 1, 20),
        40);
    await insertTx('下周流水',
        DateTime(monday.year, monday.month, monday.day + 7, 8), 50);
    await insertTx('上月流水', DateTime(now.year, now.month - 1, 15, 10), 60);
    await insertTx('下月流水', DateTime(now.year, now.month + 1, 15, 10), 70);
    await insertTx('去年流水', DateTime(now.year - 1, 6, 15, 10), 80);
    await insertTx('明年流水', DateTime(now.year + 1, 6, 15, 10), 90);
    await insertTx(
        '月中支出', DateTime(now.year, now.month, 15, 11), 25);
    await insertTx('月中收入', DateTime(now.year, now.month, 15, 15), 300,
        type: 'income');

    c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      repositoryProvider.overrideWithValue(repo),
      currentLedgerIdProvider.overrideWith((ref) => 1),
      syncServiceProvider.overrideWithValue(LocalOnlySyncService())
    ]);
  });

  tearDown(() async {
    c.dispose();
    await db.close();
  });

  Future<void> ready(WidgetTester t, Finder finder) async {
    for (var i = 0; i < 80; i++) {
      await t.pump(const Duration(milliseconds: 30));
      if (finder.evaluate().isNotEmpty) {
        await t.pump(const Duration(milliseconds: 200));
        return;
      }
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    expect(finder, findsWidgets);
  }

  Future<void> pumpPage(WidgetTester t,
      {bool narrow = false, Size size = const Size(400, 1600)}) async {
    t.view.physicalSize = narrow ? const Size(320, 568) : size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
            theme: beeTheme(
                brightness: narrow ? Brightness.dark : Brightness.light),
            locale: Locale(narrow ? 'en' : 'zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(narrow ? 1.4 : 1)),
                child: child!),
            home: const CalendarPage())));
    await ready(t, find.byKey(const ValueKey('calendar-tab-calendar')));
    await ready(t, find.byType(TransactionListItem));
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 2));
  }

  Future<void> openTab(WidgetTester t, String name) async {
    await t.tap(find.byKey(ValueKey('calendar-tab-$name')));
    await t.pumpAndSettle();
    await t.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 20; i++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('默认不显示历日表且无左上角日历标题，6个顶部tab与今天流水直接展示', (t) async {
    await pumpPage(t);
    final calPredicate = find.byWidgetPredicate((w) => w is TableCalendar);
    expect(calPredicate, findsNothing);
    expect(find.byType(CalendarMonthView), findsNothing);
    expect(find.text('日历'), findsOneWidget);
    expect(find.text('今天'), findsOneWidget);
    for (final label in ['本周', '本月', '本年', '全部']) {
      expect(find.text(label), findsOneWidget);
    }
    final titles = visibleTitles(t);
    expect(titles, contains('今天早餐'));
    expect(titles, isNot(contains('昨天流水')));
    expect(titles, isNot(contains('上周日流水')));
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('今天/本周/本月/本年时段范围正确并支持左右滑动或按钮切换周期', (t) async {
    await pumpPage(t);

    await t.drag(find.byKey(const ValueKey('calendar-period-swipe')),
        const Offset(-260, 0));
    await t.pumpAndSettle();
    for (var i = 0; i < 20; i++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump(const Duration(milliseconds: 30));
    }
    expect(visibleTitles(t), contains('明天流水'));
    expect(visibleTitles(t), isNot(contains('今天早餐')));
    await t.tap(find.byKey(const ValueKey('calendar-period-prev')));
    await t.pumpAndSettle();
    for (var i = 0; i < 20; i++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump(const Duration(milliseconds: 30));
    }
    expect(visibleTitles(t), contains('今天早餐'));
    expect(visibleTitles(t), isNot(contains('明天流水')));

    await openTab(t, 'week');
    expect(visibleTitles(t), contains('本周内流水'));
    expect(visibleTitles(t), isNot(contains('上周日流水')));

    await t.drag(find.byKey(const ValueKey('calendar-period-swipe')),
        const Offset(-260, 0));
    await t.pumpAndSettle();
    await ready(t, find.byType(TransactionListItem));
    expect(visibleTitles(t), contains('下周流水'));
    expect(visibleTitles(t), isNot(contains('本周内流水')));

    for (var i = 0; i < 2; i++) {
      await t.drag(find.byKey(const ValueKey('calendar-period-swipe')),
          const Offset(260, 0));
      await t.pumpAndSettle();
      for (var j = 0; j < 20; j++) {
        await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await t.pump(const Duration(milliseconds: 30));
      }
    }
    expect(visibleTitles(t), contains('上周日流水'));
    expect(visibleTitles(t), isNot(contains('本周内流水')));

    await openTab(t, 'month');
    expect(visibleTitles(t), contains('今天早餐'));
    expect(visibleTitles(t), isNot(contains('上月流水')));
    await t.tap(find.byKey(const ValueKey('calendar-period-next')));
    await t.pumpAndSettle();
    for (var i = 0; i < 20; i++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump(const Duration(milliseconds: 30));
    }
    expect(visibleTitles(t), contains('下月流水'));
    expect(visibleTitles(t), isNot(contains('今天早餐')));

    await openTab(t, 'year');
    expect(visibleTitles(t), contains('今天早餐'));
    expect(visibleTitles(t), isNot(contains('去年流水')));
    expect(visibleTitles(t), isNot(contains('明年流水')));
    await t.tap(find.byKey(const ValueKey('calendar-period-prev')));
    await t.pumpAndSettle();
    for (var i = 0; i < 20; i++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump(const Duration(milliseconds: 30));
    }
    expect(visibleTitles(t), contains('去年流水'));
    expect(visibleTitles(t), isNot(contains('今天早餐')));

    await openTab(t, 'all');
    expect(visibleTitles(t), contains('今天早餐'));
    final allRows = await c.read(transactionsInRangeProvider(
            (ledgerId: 1, start: null, end: null))
        .future);
    expect(allRows.length, 12);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('今天tab点击流水进入编辑器且日历tab压缩20%并默认显示当月交易', (t) async {
    await pumpPage(t);
    final todayRow = find.byWidgetPredicate(
        (w) => w is TransactionListItem && w.title == '今天早餐');
    await t.tap(todayRow);
    await t.pumpAndSettle();
    expect(find.byType(TransactionEditorPage), findsOneWidget);
    Navigator.of(t.element(find.byType(TransactionEditorPage))).pop();
    await t.pumpAndSettle();

    await openTab(t, 'calendar');
    await ready(t, find.byType(CalendarMonthView));
    expect(c.read(calendarSelectedDateProvider), isNull);
    expect(find.byType(BeeCalendarDayHeading), findsNothing);
    expect(visibleTitles(t), contains('今天早餐'));
    expect(visibleTitles(t), isNot(contains('上月流水')));

    final table = t.widget<TableCalendar>(find.byWidgetPredicate(
        (w) => w is TableCalendar));
    expect(table.rowHeight, closeTo(64 * 0.8, 0.001));
    expect(table.daysOfWeekHeight, closeTo(30 * 0.8, 0.001));
    expect(t.takeException(), isNull);

    final day15 = find.descendant(
        of: find.byWidgetPredicate((w) => w is TableCalendar),
        matching: find.text('15'));
    await t.tap(day15);
    await t.pumpAndSettle();
    await ready(t, find.byType(BeeCalendarDayHeading));
    expect(visibleTitles(t), containsAll(['月中支出', '月中收入']));
    expect(visibleTitles(t), isNot(contains('上月流水')));
    expect(t.takeException(), isNull);

    final nextMonth = DateTime(now.year, now.month + 1, 1);
    await t.tap(find.byTooltip(DateFormat.yMMMM('zh').format(nextMonth)));
    await t.pumpAndSettle();
    for (var i = 0; i < 20; i++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump(const Duration(milliseconds: 30));
    }
    expect(find.byType(BeeCalendarDayHeading), findsNothing);
    expect(c.read(calendarSelectedDateProvider), isNull);
    expect(visibleTitles(t), contains('下月流水'));
    expect(visibleTitles(t), isNot(contains('今天早餐')));
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('320英文深色140%下6个tab与压缩日历双金额行均无溢出', (t) async {
    await pumpPage(t, narrow: true);
    for (final label in ['Today', 'Week', 'Month', 'Year', 'All', 'Calendar']) {
      expect(find.text(label), findsOneWidget);
    }
    for (final name in ['week', 'month', 'year', 'all', 'calendar', 'today']) {
      await openTab(t, name);
      expect(t.takeException(), isNull, reason: 'tab $name overflow');
    }
    await openTab(t, 'calendar');
    await ready(t, find.byType(CalendarMonthView));
    final day15 = find.descendant(
        of: find.byWidgetPredicate((w) => w is TableCalendar),
        matching: find.text('15'));
    await t.ensureVisible(day15);
    await t.pumpAndSettle();
    await t.tap(day15);
    await ready(t, find.byType(BeeCalendarDayHeading));
    expect(t.takeException(), isNull);
    await close(t);
  });
}
