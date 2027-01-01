import 'package:shared_preferences/shared_preferences.dart';

import '../data/db.dart';

String defaultAccountBaseKey(bool isIncome) =>
    isIncome ? 'default_income_account_id' : 'default_expense_account_id';

String scopedDefaultAccountKey(bool isIncome, int ledgerId) =>
    '${defaultAccountBaseKey(isIncome)}_$ledgerId';

Future<int?> readDefaultAccountIdForLedger(
  SharedPreferences prefs, {
  required bool isIncome,
  required int ledgerId,
  Future<Account?> Function(int id)? loadAccount,
}) async {
  final base = defaultAccountBaseKey(isIncome);
  if (ledgerId > 0) {
    final scopedKey = '${base}_$ledgerId';
    final scopedId = prefs.getInt(scopedKey);
    if (scopedId != null) {
      if (loadAccount == null) return scopedId;
      final account = await loadAccount(scopedId);
      if (account != null &&
          (account.ledgerId == ledgerId || account.ledgerId == 0)) {
        return scopedId;
      }
      await prefs.remove(scopedKey);
    }
  }
  final legacyId = prefs.getInt(base);
  if (legacyId == null) return null;
  if (ledgerId <= 0 || loadAccount == null) return legacyId;
  final account = await loadAccount(legacyId);
  if (account != null &&
      (account.ledgerId == ledgerId || account.ledgerId == 0)) {
    return legacyId;
  }
  return null;
}

Future<void> writeDefaultAccountIdForLedger(
  SharedPreferences prefs, {
  required bool isIncome,
  required int ledgerId,
  required int? accountId,
}) async {
  final base = defaultAccountBaseKey(isIncome);
  final scopedKey =
      ledgerId > 0 ? '${base}_$ledgerId' : null;
  if (accountId == null) {
    if (scopedKey != null) await prefs.remove(scopedKey);
    await prefs.remove(base);
  } else {
    if (scopedKey != null) await prefs.setInt(scopedKey, accountId);
    await prefs.setInt(base, accountId);
  }
}
