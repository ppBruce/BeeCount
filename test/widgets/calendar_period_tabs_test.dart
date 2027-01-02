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

  Finder rowWithTitle(String title) => find.byWidgetPredicate(
      (w) => w is TransactionListItem && w.title == title);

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

  Future<void> pumpFrames(WidgetTester t,
      {int frames = 20,
      Duration step = const Duration(milliseconds: 50)}) async {
    for (var i = 0; i < frames; i++) {
      await t.pump(step);
      if (i % 3 == 2) {
        await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)));
      }
    }
  }

  Future<void> waitFor(WidgetTester t, Finder finder) async {
    for (var i = 0; i < 60; i++) {
      await t.pump(const Duration(milliseconds: 50));
      if (finder.evaluate().isNotEmpty) {
        await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await pumpFrames(t, frames: 8);
        return;
      }
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    expect(finder, findsWidgets);
  }

  Future<void> expectRows(WidgetTester t, List<String> present,
      List<String> absent) async {
    for (final title in present) {
      await waitFor(t, rowWithTitle(title));
    }
    await pumpFrames(t, frames: 6);
    for (final title in absent) {
      expect(rowWithTitle(title), findsNothing);
    }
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
    await waitFor(t, find.byKey(const ValueKey('calendar-tab-calendar')));
    await waitFor(t, find.byType(TransactionListItem));
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 2));
  }

  Element visibleMonthDayElement(WidgetTester t, String dayText) {
    final table = find.byWidgetPredicate((w) => w is TableCalendar);
    final pageView = find
        .descendant(of: table, matching: find.byType(PageView))
        .evaluate()
        .first
        .renderObject! as RenderBox;
    final topLeft = pageView.localToGlobal(Offset.zero);
    final pvRect = topLeft & pageView.size;
    final matches = find
        .descendant(of: table, matching: find.text(dayText))
        .evaluate()
        .where((e) {
          final r = e.renderObject! as RenderBox;
          return pvRect.contains(r.localToGlobal(r.size.center(Offset.zero)));
        })
        .toList();
    expect(matches, hasLength(1));
    return matches.first;
  }

  Offset visibleMonthDayCenter(WidgetTester t, String dayText) {
    final r = visibleMonthDayElement(t, dayText).renderObject! as RenderBox;
    return r.localToGlobal(r.size.center(Offset.zero));
  }

  Future<void> openTab(WidgetTester t, String name) async {
    await t.tap(find.byKey(ValueKey('calendar-tab-$name')));
    await pumpFrames(t, frames: 16);
    final label = find.byKey(const ValueKey('calendar-period-label'));
    if (label.evaluate().isNotEmpty) {
      await t.tap(label);
      await pumpFrames(t, frames: 12);
    }
  }

  testWidgets('默认不显示历日表且无左上角日历标题，6个顶部tab与今天流水直接展示', (t) async {
    await pumpPage(t);
    expect(find.byType(TableCalendar), findsNothing);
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

    await t.fling(find.byKey(const ValueKey('calendar-period-swipe')),
        const Offset(-200, 0), 1200);
    await expectRows(t, ['明天流水'], ['今天早餐']);
    await t.tap(find.byKey(const ValueKey('calendar-period-prev')));
    await expectRows(t, ['今天早餐'], ['明天流水']);

    await openTab(t, 'week');
    await expectRows(t, ['本周内流水'], ['上周日流水']);

    await t.fling(find.byKey(const ValueKey('calendar-period-swipe')),
        const Offset(-200, 0), 1200);
    await expectRows(t, ['下周流水'], ['本周内流水']);
    await t.fling(find.byKey(const ValueKey('calendar-period-swipe')),
        const Offset(200, 0), 1200);
    await pumpFrames(t, frames: 8);
    await t.fling(find.byKey(const ValueKey('calendar-period-swipe')),
        const Offset(200, 0), 1200);
    await expectRows(t, ['上周日流水'], ['本周内流水', '下周流水']);

    await openTab(t, 'month');
    await expectRows(t, ['今天早餐'], ['上月流水']);
    await t.tap(find.byKey(const ValueKey('calendar-period-next')));
    await expectRows(t, ['下月流水'], ['今天早餐']);

    await openTab(t, 'year');
    await expectRows(t, ['今天早餐'], ['去年流水', '明年流水']);
    await t.tap(find.byKey(const ValueKey('calendar-period-prev')));
    await expectRows(t, ['去年流水'], ['今天早餐']);

    await openTab(t, 'all');
    await expectRows(t, ['明年流水'], []);
    final allRows = await c.read(transactionsInRangeProvider(
            (ledgerId: 1, start: null, end: null))
        .future);
    expect(allRows.length, 12);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('今天tab点击流水进入编辑器且日历tab压缩20%并默认显示当月交易', (t) async {
    await pumpPage(t);
    await t.tap(rowWithTitle('今天早餐'));
    await waitFor(t, find.byType(TransactionEditorPage));
    expect(find.byType(TransactionEditorPage), findsOneWidget);
    Navigator.of(t.element(find.byType(TransactionEditorPage))).pop();
    await pumpFrames(t, frames: 24);
    await waitFor(t, rowWithTitle('今天早餐'));

    await openTab(t, 'calendar');
    await waitFor(t, find.byType(CalendarMonthView));
    expect(c.read(calendarSelectedDateProvider), isNull);
    expect(find.byType(BeeCalendarDayHeading), findsNothing);
    await expectRows(t, ['今天早餐'], ['上月流水']);

    final table = t.widget<TableCalendar>(
        find.byWidgetPredicate((w) => w is TableCalendar));
    expect(table.rowHeight, closeTo(64 * 0.8, 0.001));
    expect(table.daysOfWeekHeight, closeTo(30 * 0.8, 0.001));
    expect(t.takeException(), isNull);

    await t.tapAt(visibleMonthDayCenter(t, '15'));
    await waitFor(t, find.byType(BeeCalendarDayHeading));
    expect(visibleTitles(t), containsAll(['月中支出', '月中收入']));
    expect(visibleTitles(t), isNot(contains('上月流水')));
    expect(t.takeException(), isNull);

    final nextMonth = DateTime(now.year, now.month + 1, 1);
    await t.tap(find.byTooltip(DateFormat.yMMMM('zh').format(nextMonth)));
    await expectRows(t, ['下月流水'], ['今天早餐']);
    expect(find.byType(BeeCalendarDayHeading), findsNothing);
    expect(c.read(calendarSelectedDateProvider), isNull);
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
      await pumpFrames(t, frames: 16);
      expect(t.takeException(), isNull, reason: 'tab $name overflow');
    }
    await openTab(t, 'calendar');
    await waitFor(t, find.byType(CalendarMonthView));
    await pumpFrames(t, frames: 8);
    await t.tapAt(visibleMonthDayCenter(t, '15'));
    await waitFor(t, find.byType(BeeCalendarDayHeading));
    final sel = c.read(calendarSelectedDateProvider);
    expect(sel, isNotNull);
    expect(sel!.year, now.year);
    expect(sel.month, now.month);
    expect(sel.day, 15);
    expect(t.takeException(), isNull);
    await close(t);
  });
}
