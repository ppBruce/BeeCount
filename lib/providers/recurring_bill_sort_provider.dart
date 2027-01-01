import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum RecurringBillSortMode { nextDate, manual }

final recurringBillSortModeProvider =
    AsyncNotifierProvider<RecurringBillSortModeNotifier, RecurringBillSortMode>(
  RecurringBillSortModeNotifier.new,
);

class RecurringBillSortModeNotifier
    extends AsyncNotifier<RecurringBillSortMode> {
  static const preferenceKey = 'recurring_bill_sort_mode';

  Future<void> _pendingWrite = Future<void>.value();

  @override
  Future<RecurringBillSortMode> build() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getString(preferenceKey) == 'manual'
        ? RecurringBillSortMode.manual
        : RecurringBillSortMode.nextDate;
  }

  Future<void> setMode(RecurringBillSortMode mode) {
    final write = _pendingWrite.then((_) async {
      final preferences = await SharedPreferences.getInstance();
      try {
        if (!await preferences.setString(preferenceKey, mode.name)) {
          throw StateError('Could not save recurring bill sort mode');
        }
      } catch (_) {
        await preferences.reload();
        rethrow;
      }
      state = AsyncData(mode);
    });
    _pendingWrite =
        write.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return write;
  }
}

final recurringBillManualOrderProvider =
    AsyncNotifierProvider<RecurringBillManualOrderNotifier, List<int>>(
  RecurringBillManualOrderNotifier.new,
);

class RecurringBillManualOrderNotifier extends AsyncNotifier<List<int>> {
  static const preferenceKey = 'recurring_bill_manual_order';

  Future<void> _pendingWrite = Future<void>.value();

  @override
  Future<List<int>> build() async {
    final preferences = await SharedPreferences.getInstance();
    final saved = preferences.getStringList(preferenceKey) ?? const <String>[];
    return [
      for (final value in saved)
        if (int.tryParse(value) != null) int.parse(value),
    ];
  }

  Future<void> setOrder(List<int> ids) {
    final next = List<int>.unmodifiable(ids);
    final write = _pendingWrite.then((_) async {
      final preferences = await SharedPreferences.getInstance();
      try {
        if (!await preferences.setStringList(
            preferenceKey, [for (final id in next) '$id'])) {
          throw StateError('Could not save recurring bill manual order');
        }
      } catch (_) {
        await preferences.reload();
        rethrow;
      }
      state = AsyncData(next);
    });
    _pendingWrite =
        write.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return write;
  }
}
