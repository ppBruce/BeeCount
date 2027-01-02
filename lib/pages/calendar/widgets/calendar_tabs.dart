import 'package:beecount_ui/beecount_ui.dart';
import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';

enum CalendarTab { today, week, month, year, all, calendar }

class CalendarTabsBar extends StatelessWidget {
  const CalendarTabsBar(
      {super.key, required this.value, required this.onChanged});

  final CalendarTab value;
  final ValueChanged<CalendarTab> onChanged;

  String labelFor(CalendarTab tab, AppLocalizations l) => switch (tab) {
        CalendarTab.today => l.calendarToday,
        CalendarTab.week => l.calendarWeek,
        CalendarTab.month => l.v4DetailMonth,
        CalendarTab.year => l.v4DetailYear,
        CalendarTab.all => l.analyticsAll,
        CalendarTab.calendar => l.calendarTitle,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), colors = BeeCardTheme.of(context);
    final l = AppLocalizations.of(context);
    return SizedBox(
        height: 42,
        child: Stack(alignment: Alignment.center, children: [
          Positioned.fill(
              child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 5),
                  decoration: BoxDecoration(
                      color: colors.soft,
                      borderRadius: BorderRadius.circular(11)))),
          Row(children: [
            for (final tab in CalendarTab.values)
              Expanded(
                  child: Semantics(
                      selected: tab == value,
                      inMutuallyExclusiveGroup: true,
                      child: Tooltip(
                          message: labelFor(tab, l),
                          child: InkWell(
                              key: ValueKey('calendar-tab-${tab.name}'),
                              splashFactory: NoSplash.splashFactory,
                              highlightColor: Colors.transparent,
                              borderRadius: BorderRadius.circular(9),
                              onTap: () => onChanged(tab),
                              child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 2, vertical: 6),
                                  child: Container(
                                      height: 30,
                                      alignment: Alignment.center,
                                      decoration: tab == value
                                          ? BoxDecoration(
                                              color: colors.surface,
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              boxShadow: const [
                                                BoxShadow(
                                                    color: Color(0x14202a36),
                                                    blurRadius: 4,
                                                    offset: Offset(0, 1))
                                              ])
                                          : null,
                                      child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 2),
                                          child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: Text(labelFor(tab, l),
                                                  maxLines: 1,
                                                  softWrap: false,
                                                  overflow:
                                                      TextOverflow.visible,
                                                  style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight: tab == value
                                                          ? FontWeight.w600
                                                          : FontWeight.w400,
                                                      color: tab == value
                                                          ? theme.colorScheme
                                                              .onSurface
                                                          : theme
                                                              .hintColor))))))))))
          ])
        ]));
  }
}
