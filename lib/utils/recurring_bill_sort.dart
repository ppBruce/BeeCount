import '../data/db.dart';
import '../services/data/recurring_transaction_service.dart';

DateTime? recurringNextBillingDate(RecurringTransaction recurring,
    {DateTime? now}) {
  final upcoming = RecurringTransactionService.previewUpcomingOccurrences(
    RecurringScheduleSpec.fromModel(recurring),
    count: 1,
    now: now,
  );
  return upcoming.isEmpty ? null : upcoming.first.date;
}

Map<int, DateTime?> computeRecurringNextDateMap(
  Iterable<RecurringTransaction> records, {
  DateTime? now,
}) {
  return {
    for (final record in records)
      record.id: recurringNextBillingDate(record, now: now),
  };
}

/// 按下次记账日期升序排列；无下次日期（暂停/已结束）排在末尾，同日期按 id 稳定排序。
List<RecurringTransaction> sortRecurringByNextDate(
  List<RecurringTransaction> records, {
  Map<int, DateTime?>? nextDates,
  DateTime? now,
}) {
  final dates =
      nextDates ?? computeRecurringNextDateMap(records, now: now);
  final sorted = List<RecurringTransaction>.of(records);
  sorted.sort((a, b) {
    final da = dates[a.id];
    final db = dates[b.id];
    if (da == null && db == null) return a.id.compareTo(b.id);
    if (da == null) return 1;
    if (db == null) return -1;
    final cmp = da.compareTo(db);
    return cmp != 0 ? cmp : a.id.compareTo(b.id);
  });
  return sorted;
}

/// 按已保存的手动顺序排列；未出现在顺序表中的规则按 id 追加到末尾。
List<RecurringTransaction> applyManualRecurringOrder(
  List<RecurringTransaction> records,
  List<int> savedIds,
) {
  final byId = {for (final record in records) record.id: record};
  final seen = <int>{};
  final ordered = <RecurringTransaction>[];
  for (final id in savedIds) {
    final item = byId[id];
    if (item != null && seen.add(id)) ordered.add(item);
  }
  final remaining = [
    for (final record in records)
      if (!seen.contains(record.id)) record,
  ]..sort((a, b) => a.id.compareTo(b.id));
  ordered.addAll(remaining);
  return ordered;
}
