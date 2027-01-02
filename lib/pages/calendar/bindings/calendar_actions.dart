part of '../calendar_page.dart';

mixin _CalendarActions on ConsumerState<CalendarPage> {
  CalendarTab _tab = CalendarTab.today;
  late DateTime _focusedMonth;
  DateTime? _selectedDay;
  late DateTime _periodAnchor;

  // 日历可浏览范围。下界与 WheelDatePicker 默认 minDate 对齐(2000-01-01),
  // 导入了 2020 年前账单的用户也能翻到(#429:此前硬编码 2020-01-01);
  // 上界沿用「今天 + 1 年」以覆盖未来记账/周期记账。
  //
  // TableCalendar 与年月选择器必须绑同一份边界 —— focusedDay 落到界外会踩
  // table_calendar 内部 assert(table_calendar_base.dart:77)。
  static final DateTime _calFirstDay = DateTime(2000, 1, 1);

  // 取整到「日」:同一天内多次读取结果恒等,避免 TableCalendar 与选择器
  // 各自 DateTime.now() 差出微秒级不一致。
  DateTime get _calLastDay {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day)
        .add(const Duration(days: 365));
  }

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _focusedMonth = DateTime(now.year, now.month, 1);
    _selectedDay = null;
    _periodAnchor = DateTime(now.year, now.month, now.day);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(calendarSelectedMonthProvider.notifier).state = _focusedMonth;
      ref.read(calendarSelectedDateProvider.notifier).state = _selectedDay;
    });
  }

  void _selectTab(CalendarTab next) {
    if (_tab == next) return;
    setState(() => _tab = next);
  }

  DateTime get _todayOnly {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  ({DateTime start, DateTime end}) get _periodRange {
    final day = _periodAnchor;
    switch (_tab) {
      case CalendarTab.week:
        final monday =
            DateTime(day.year, day.month, day.day - (day.weekday - 1));
        return (start: monday, end: DateTime(monday.year, monday.month, monday.day + 7));
      case CalendarTab.month:
        return (
          start: DateTime(day.year, day.month, 1),
          end: DateTime(day.year, day.month + 1, 1)
        );
      case CalendarTab.year:
        return (
          start: DateTime(day.year, 1, 1),
          end: DateTime(day.year + 1, 1, 1)
        );
      case CalendarTab.today:
      case CalendarTab.all:
      case CalendarTab.calendar:
        return (
          start: day,
          end: DateTime(day.year, day.month, day.day + 1)
        );
    }
  }

  void _shiftPeriod(int delta) {
    final d = _periodAnchor;
    final next = switch (_tab) {
      CalendarTab.week =>
        DateTime(d.year, d.month, d.day + 7 * delta),
      CalendarTab.month =>
        DateTime(d.year, d.month + delta, d.day > 28 ? 28 : d.day),
      CalendarTab.year =>
        DateTime(d.year + delta, d.month, d.day > 28 ? 28 : d.day),
      _ => DateTime(d.year, d.month, d.day + delta),
    };
    setState(() => _periodAnchor = next);
  }

  void _resetPeriodAnchor() => setState(() => _periodAnchor = _todayOnly);

  void _onPeriodSwipe(DragEndDetails details) {
    final dx =
        details.primaryVelocity ?? details.velocity.pixelsPerSecond.dx;
    if (dx > 120) {
      _shiftPeriod(-1);
    } else if (dx < -120) {
      _shiftPeriod(1);
    }
  }

  String _periodTitle(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    final range = _periodRange, start = range.start;
    switch (_tab) {
      case CalendarTab.week:
        final last = range.end.subtract(const Duration(days: 1));
        return '${DateFormat.Md(locale).format(start)} - ${DateFormat.Md(locale).format(last)}';
      case CalendarTab.month:
        return DateFormat.yMMMM(locale).format(start);
      case CalendarTab.year:
        return DateFormat.y(locale).format(start);
      case CalendarTab.today:
      case CalendarTab.all:
      case CalendarTab.calendar:
        return '${DateFormat.yMMMd(locale).format(start)}  ${DateFormat.E(locale).format(start)}';
    }
  }

  void _onDaySelected(DateTime selectedDay, DateTime focusedDay) {
    setState(() {
      _selectedDay = selectedDay;
    });
    ref.read(calendarSelectedDateProvider.notifier).state = selectedDay;
  }

  void _onPageChanged(DateTime focusedMonth) {
    if (focusedMonth.year == _focusedMonth.year &&
        focusedMonth.month == _focusedMonth.month) {
      return;
    }
    setState(() {
      _focusedMonth = DateTime(focusedMonth.year, focusedMonth.month, 1);
      // 切换月份时清空选中日，下方回落为当月交易列表
      _selectedDay = null;
    });
    ref.read(calendarSelectedMonthProvider.notifier).state = _focusedMonth;
    ref.read(calendarSelectedDateProvider.notifier).state = null;
  }

  Future<void> _showMonthJumpPicker() async {
    final picked = await showWheelDatePicker(
      context,
      initial: _focusedMonth,
      mode: WheelDatePickerMode.ym,
      minDate: _calFirstDay,
      maxDate: _calLastDay,
    );
    if (picked == null || !mounted) return;
    _jumpToMonth(picked);
  }

  void _jumpToMonth(DateTime target) {
    var month = DateTime(target.year, target.month, 1);
    if (month.isBefore(_calFirstDay)) {
      month = DateTime(_calFirstDay.year, _calFirstDay.month, 1);
    }
    final lastDay = _calLastDay;
    if (month.isAfter(lastDay)) {
      month = DateTime(lastDay.year, lastDay.month, 1);
    }

    setState(() {
      _focusedMonth = month;
      _selectedDay = null;
    });
    ref.read(calendarSelectedMonthProvider.notifier).state = month;
    ref.read(calendarSelectedDateProvider.notifier).state = null;
  }

  Future<void> _addTransactionForSelectedDate() async {
    final base = _selectedDay ?? DateTime.now();
    final initialDate = DateTime(base.year, base.month, base.day, 12, 0, 0);

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TransactionEditorPage(
          initialKind: 'expense',
          quickAdd: true,
          initialDate: initialDate,
        ),
      ),
    );

    if (mounted) {
      ref.read(calendarRefreshProvider.notifier).state++;
    }
  }
}
