import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/db.dart';
import '../providers.dart';

/// 当前选中的日历月份（默认当前月）
final calendarSelectedMonthProvider = StateProvider<DateTime>((ref) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, 1);
});

/// 当前选中的日期（默认 null，未选中任何日期）
final calendarSelectedDateProvider = StateProvider<DateTime?>((ref) => null);

/// 获取指定月份的每日统计
/// 参数: (ledgerId, month)
final dailyTotalsByMonthProvider = FutureProvider.autoDispose
    .family<Map<String, (double, double)>, ({int ledgerId, DateTime month})>(
  (ref, params) async {
    // 监听日历与全局统计刷新触发器，保证保活缓存随首页记账/云同步及时更新
    ref.watch(calendarRefreshProvider);
    ref.watch(statsRefreshProvider);

    final repo = ref.watch(repositoryProvider);
    final link = ref.keepAlive();
    ref.onDispose(link.close);
    return repo.getDailyTotalsByMonth(
      ledgerId: params.ledgerId,
      month: params.month,
    );
  },
);

/// 获取选中日期的交易详情
/// 参数: (ledgerId, date)
final transactionsByDateProvider = FutureProvider.autoDispose.family<
    List<({
      Transaction t,
      Category? category,
      List<Tag> tags,
      List<TransactionAttachment> attachments,
      Account? account,
    })>,
    ({int ledgerId, DateTime date})>(
  (ref, params) async {
    // 监听日历与全局统计刷新触发器，保证保活缓存随首页记账/云同步及时更新
    ref.watch(calendarRefreshProvider);
    ref.watch(statsRefreshProvider);

    final repo = ref.watch(repositoryProvider);
    final link = ref.keepAlive();
    ref.onDispose(link.close);
    return repo.getTransactionsByDate(
      ledgerId: params.ledgerId,
      date: params.date,
    );
  },
);

/// 获取指定月份有交易的日期列表
/// 参数: (ledgerId, month)
final transactionDatesByMonthProvider = FutureProvider.autoDispose
    .family<List<String>, ({int ledgerId, DateTime month})>(
  (ref, params) async {
    // 监听日历与全局统计刷新触发器，保证保活缓存随首页记账/云同步及时更新
    ref.watch(calendarRefreshProvider);
    ref.watch(statsRefreshProvider);

    final repo = ref.watch(repositoryProvider);
    final link = ref.keepAlive();
    ref.onDispose(link.close);
    return repo.getTransactionDatesByMonth(
      ledgerId: params.ledgerId,
      month: params.month,
    );
  },
);

/// 日历刷新触发器（添加/删除交易后触发）
final calendarRefreshProvider = StateProvider<int>((ref) => 0);

typedef CalendarRangeQuery = ({int ledgerId, DateTime? start, DateTime? end});

typedef CalendarRangeItem = ({
  Transaction t,
  Category? category,
  Account? account,
  Account? toAccount
});

final _rangeTransactionCountProvider = StreamProvider.autoDispose
    .family<int, CalendarRangeQuery>((ref, params) {
  final repo = ref.watch(repositoryProvider);
  final range = params.start != null && params.end != null
      ? (start: params.start!, endExclusive: params.end!)
      : null;
  return repo.watchTransactionCount(ledgerId: params.ledgerId, range: range);
});

/// 按半开区间 [start, end) 查询时段流水；start/end 为 null 时返回当前账本全部流水。
final transactionsInRangeProvider = FutureProvider.autoDispose
    .family<List<CalendarRangeItem>, CalendarRangeQuery>((ref, params) async {
  ref.watch(calendarRefreshProvider);
  ref.watch(statsRefreshProvider);
  ref.watch(_rangeTransactionCountProvider(params));

  final repo = ref.watch(repositoryProvider);
  final link = ref.keepAlive();
  ref.onDispose(link.close);
  final start = params.start, end = params.end;
  if (start != null && end != null) {
    return repo.getTransactionsWithCategoryInRange(
      ledgerId: params.ledgerId,
      start: start,
      end: end,
    );
  }
  return repo.watchTransactionsWithCategoryAll(ledgerId: params.ledgerId).first;
});
