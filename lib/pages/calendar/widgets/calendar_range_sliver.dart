import 'package:beecount_business_ui/beecount_business_ui.dart';
import 'package:beecount_ui/beecount_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../data/db.dart';
import '../../../l10n/app_localizations.dart';
import '../../../providers/calendar_providers.dart';
import '../../../utils/transaction_edit_utils.dart';
import '../../shared/resources/category_icon_adapter.dart';
import '../../shared/transactions/transaction_list_item.dart';
import 'calendar_month_view.dart';

class CalendarRangeSliver extends ConsumerWidget {
  const CalendarRangeSliver(
      {super.key,
      required this.ledgerId,
      required this.start,
      required this.end,
      required this.emptyTitle,
      this.showDayHeaders = true});

  final int ledgerId;
  final DateTime? start, end;
  final String emptyTitle;
  final bool showDayHeaders;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context),
        query = (ledgerId: ledgerId, start: start, end: end),
        rows = ref.watch(transactionsInRangeProvider(query));
    return rows.when(
        skipLoadingOnReload: true,
        loading: () => const SliverToBoxAdapter(
            child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()))),
        error: (error, _) => SliverToBoxAdapter(
            child: BeeEmptyState(
                title: 'Error: $error',
                action: BeeButton(
                    label: l.v4RecordingRetry,
                    onPressed: () =>
                        ref.invalidate(transactionsInRangeProvider(query))))),
        data: (items) {
          if (items.isEmpty) {
            return SliverToBoxAdapter(
                child: BeeSurface(
                    child: BeeEmptyState(title: emptyTitle)));
          }
          final groups = <String, List<CalendarRangeItem>>{};
          for (final item in items) {
            groups
                .putIfAbsent(calendarDateKey(item.t.happenedAt), () => [])
                .add(item);
          }
          final buckets = groups.values.toList(growable: false);
          return SliverList.builder(
              itemCount: buckets.length,
              itemBuilder: (context, index) {
                final bucket = buckets[index];
                final children = <Widget>[
                  for (final item in bucket)
                    _buildItem(context, ref, item)
                ];
                return Padding(
                    padding: EdgeInsets.only(
                        bottom: index < buckets.length - 1 ? 10 : 0),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (showDayHeaders)
                            Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(4, 0, 4, 6),
                                child: Text(_dayLabel(context, bucket.first.t),
                                    style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                        color: Theme.of(context).hintColor))),
                          BeeSurface(
                              padding: EdgeInsets.zero,
                              child: Column(children: children))
                        ]));
              });
        });
  }

  String _dayLabel(BuildContext context, Transaction t) {
    final locale = Localizations.localeOf(context).toString();
    final d = t.happenedAt;
    return '${DateFormat.yMMMd(locale).format(d)}  ${DateFormat.E(locale).format(d)}';
  }

  Widget _buildItem(
      BuildContext context, WidgetRef ref, CalendarRangeItem item) {
    final l = AppLocalizations.of(context);
    final t = item.t, transfer = t.type == 'transfer';
    final categoryName = item.category?.name ?? l.commonUncategorized;
    final title = t.note?.isNotEmpty == true
        ? t.note!
        : transfer
            ? l.transferTitle
            : categoryName;
    final accountName = transfer
        ? [item.account?.name, item.toAccount?.name]
            .whereType<String>()
            .join(' → ')
        : item.account?.name;
    return TransactionListItem(
        icon: getCategoryIconData(
            category: item.category, categoryName: categoryName),
        category: item.category,
        title: title,
        categoryName: !transfer && t.note?.isNotEmpty == true
            ? categoryName
            : null,
        amount: t.amount,
        currencyCode: t.currencyCode,
        nativeAmount: t.nativeAmount,
        isExpense: t.type == 'expense',
        isTransfer: transfer,
        happenedAt: t.happenedAt,
        accountName:
            accountName != null && accountName.isNotEmpty ? accountName : null,
        excludeFromStats: t.excludeFromStats,
        excludeFromBudget: t.excludeFromBudget,
        onTap: () async {
          await TransactionEditUtils.editTransaction(
              context, ref, t, item.category);
          if (context.mounted) {
            ref.read(calendarRefreshProvider.notifier).state++;
          }
        });
  }
}
