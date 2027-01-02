import 'package:beecount_business_ui/beecount_business_ui.dart';
import 'package:beecount_ui/beecount_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../l10n/app_localizations.dart';
import 'widgets/calendar_month_view.dart';
import 'widgets/calendar_tabs.dart';
import 'widgets/calendar_range_sliver.dart';
import 'bindings/calendar_transactions.dart';
import '../shared/scaffold/widgets/page_scaffold.dart';
import '../../providers.dart';
import '../../providers/calendar_providers.dart';
import '../shared/pickers/wheel_date_picker.dart';
import '../transaction/transaction_editor_page.dart';
part 'bindings/calendar_actions.dart';

class CalendarPage extends ConsumerStatefulWidget {
  const CalendarPage({super.key});
  @override
  ConsumerState<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends ConsumerState<CalendarPage>
    with _CalendarActions {
  @override
  Widget build(BuildContext context) {
    final ledgerId = ref.watch(currentLedgerIdProvider);
    final range = _periodRange;
    return V4PageScaffold(
        body: Column(children: [
      SafeArea(
          bottom: false,
          child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 12, 2),
              child: Row(children: [
                IconButton(
                    key: const ValueKey('calendar-back'),
                    constraints:
                        const BoxConstraints.tightFor(width: 32, height: 40),
                    padding: EdgeInsets.zero,
                    icon: const BeeLineIcon('ChevronLeft', size: 22),
                    onPressed: () => Navigator.of(context).maybePop()),
                const SizedBox(width: 6),
                Expanded(
                    child: CalendarTabsBar(
                        value: _tab, onChanged: _selectTab))
              ]))),
      Expanded(
          child: _tab == CalendarTab.calendar
              ? _CalendarMonthTab(
                  ledgerId: ledgerId,
                  focusedMonth: _focusedMonth,
                  selectedDay: _selectedDay,
                  firstDay: _CalendarActions._calFirstDay,
                  lastDay: _calLastDay,
                  onSelect: _onDaySelected,
                  onPage: _onPageChanged,
                  onMonth: _showMonthJumpPicker,
                  onJump: _jumpToMonth,
                  onAdd: _addTransactionForSelectedDate)
              : _PeriodTabBody(
                  key: ValueKey('calendar-period-body-${_tab.name}'),
                  tab: _tab,
                  ledgerId: ledgerId,
                  start: _tab == CalendarTab.all ? null : range.start,
                  end: _tab == CalendarTab.all ? null : range.end,
                  title: _tab == CalendarTab.all ? null : _periodTitle(context),
                  onShift: _shiftPeriod,
                  onReset: _resetPeriodAnchor,
                  onSwipe: _onPeriodSwipe))
    ]));
  }
}

class _PeriodTabBody extends ConsumerWidget {
  const _PeriodTabBody(
      {super.key,
      required this.tab,
      required this.ledgerId,
      required this.start,
      required this.end,
      required this.title,
      required this.onShift,
      required this.onReset,
      required this.onSwipe});

  final CalendarTab tab;
  final int ledgerId;
  final DateTime? start, end;
  final String? title;
  final ValueChanged<int> onShift;
  final VoidCallback onReset;
  final ValueChanged<DragEndDetails> onSwipe;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    if (tab == CalendarTab.all) {
      return Padding(
          padding: const EdgeInsets.fromLTRB(17, 6, 17, 0),
          child: CustomScrollView(slivers: [
            CalendarRangeSliver(
                ledgerId: ledgerId,
                start: null,
                end: null,
                emptyTitle: l.widgetNoTransactions),
            const SliverToBoxAdapter(child: SizedBox(height: 24))
          ]));
    }
    return Column(children: [
      Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(children: [
            IconButton(
                key: const ValueKey('calendar-period-prev'),
                onPressed: () => onShift(-1),
                icon: const BeeLineIcon('ChevronLeft')),
            Expanded(
                child: InkWell(
                    onTap: onReset,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(title!,
                            key: const ValueKey('calendar-period-label'),
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600))))),
            IconButton(
                key: const ValueKey('calendar-period-next'),
                onPressed: () => onShift(1),
                icon: const BeeLineIcon('ChevronRight'))
          ])),
      Expanded(
          child: GestureDetector(
              key: const ValueKey('calendar-period-swipe'),
              behavior: HitTestBehavior.translucent,
              onHorizontalDragEnd: onSwipe,
              child: Padding(
                  padding: const EdgeInsets.fromLTRB(17, 4, 17, 0),
                  child: CustomScrollView(slivers: [
                    CalendarRangeSliver(
                        ledgerId: ledgerId,
                        start: start,
                        end: end,
                        showDayHeaders: tab != CalendarTab.today,
                        emptyTitle: tab == CalendarTab.today
                            ? l.calendarNoTransactions
                            : l.widgetNoTransactions),
                    const SliverToBoxAdapter(child: SizedBox(height: 24))
                  ]))))
    ]);
  }
}

class _CalendarMonthTab extends ConsumerWidget {
  const _CalendarMonthTab(
      {required this.ledgerId,
      required this.focusedMonth,
      required this.selectedDay,
      required this.firstDay,
      required this.lastDay,
      required this.onSelect,
      required this.onPage,
      required this.onMonth,
      required this.onJump,
      required this.onAdd});

  final int ledgerId;
  final DateTime focusedMonth, firstDay, lastDay;
  final DateTime? selectedDay;
  final void Function(DateTime, DateTime) onSelect;
  final ValueChanged<DateTime> onPage, onJump;
  final VoidCallback onMonth, onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context),
        locale = Localizations.localeOf(context).toString(),
        query = (ledgerId: ledgerId, month: focusedMonth),
        totals = ref.watch(dailyTotalsByMonthProvider(query));
    final monthStart = DateTime(focusedMonth.year, focusedMonth.month, 1);
    final monthEnd = DateTime(focusedMonth.year, focusedMonth.month + 1, 1);
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 17),
        child: CustomScrollView(slivers: [
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
          SliverToBoxAdapter(
              child: totals.when(
                  skipLoadingOnReload: true,
                  loading: () => const BeeSurface(
                      child: SizedBox(
                          height: 380,
                          child: Center(child: CircularProgressIndicator()))),
                  error: (error, _) => BeeEmptyState(
                      title: 'Error: $error',
                      action: BeeButton(
                          label: l.v4RecordingRetry,
                          onPressed: () =>
                              ref.invalidate(dailyTotalsByMonthProvider(query)))),
                  data: (values) => CalendarMonthView(
                      incomeLabel: l.homeIncome,
                      expenseLabel: l.homeExpense,
                      incomeColor: beeTransactionColor(
                          context, BeeTransactionKind.income,
                          incomeIsRed: ref.watch(
                              incomeExpenseColorSchemeProvider)),
                      expenseColor: beeTransactionColor(
                          context, BeeTransactionKind.expense,
                          incomeIsRed: ref.watch(
                              incomeExpenseColorSchemeProvider)),
                      rowHeightFactor: 0.8,
                      focusedMonth: focusedMonth,
                      firstDay: firstDay,
                      lastDay: lastDay,
                      selectedDay: selectedDay,
                      totals: values,
                      onSelect: onSelect,
                      onPage: onPage,
                      onMonth: onMonth,
                      onJump: onJump))),
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
          if (selectedDay != null)
            SliverToBoxAdapter(
                child: CalendarTransactions(
                    ledgerId: ledgerId, date: selectedDay!, onAdd: onAdd))
          else ...[
            SliverToBoxAdapter(
                child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                    child: Text(
                        DateFormat.MMMM(locale).format(focusedMonth),
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w600)))),
            CalendarRangeSliver(
                ledgerId: ledgerId,
                start: monthStart,
                end: monthEnd,
                emptyTitle: l.widgetNoTransactions)
          ],
          SliverToBoxAdapter(
              child: SizedBox(
                  height: 24 + MediaQuery.paddingOf(context).bottom))
        ]));
  }
}
