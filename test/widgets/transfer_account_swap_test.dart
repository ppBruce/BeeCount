import 'package:beecount/cloud/sync_service.dart';
import 'package:beecount/data/db.dart';
import 'package:beecount/data/repositories/local/local_repository.dart';
import 'package:beecount/l10n/app_localizations.dart';
import 'package:beecount/pages/transaction/transaction_editor_page.dart';
import 'package:beecount/pages/transaction/recording/bindings/amount_editor_sheet.dart';
import 'package:beecount/providers.dart';
import 'package:beecount/services/currency/exchange_rate_service.dart';
import 'package:beecount_business_ui/beecount_business_ui.dart';
import 'package:beecount_ui/beecount_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SwapNoNetworkRates extends ExchangeRateService {
  @override
  Future<RateFetchResult> fetch(String base) async =>
      throw StateError('no rate network in tests');
}

void main() {
  late BeeDatabase db;
  late LocalRepository repo;
  late int cashId, bankId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'auto_sync': false});
    db = BeeDatabase.forTesting(NativeDatabase.memory());
    repo = LocalRepository(db);
    await db.customStatement(
        "INSERT INTO ledgers(id,name,currency)VALUES(1,'互换测试账本','CNY')");
    cashId = await repo.createAccount(
        ledgerId: 1, name: '互换现金', currency: 'CNY', initialBalance: 1000);
    bankId = await repo.createAccount(
        ledgerId: 1, name: '互换银行卡', currency: 'CNY', initialBalance: 200);
  });

  tearDown(() async => db.close());

  Future<void> openTransfer(WidgetTester tester,
      {int? fromId, int? toId}) async {
    tester.view.physicalSize = const Size(398, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          databaseProvider.overrideWithValue(db),
          currentLedgerProvider.overrideWith(
              (ref) => repo.watchLedger(ref.watch(currentLedgerIdProvider))),
          beecountCloudProviderInstance.overrideWith((ref) async => null),
          syncServiceProvider.overrideWithValue(LocalOnlySyncService()),
          exchangeRateServiceProvider.overrideWithValue(_SwapNoNetworkRates()),
        ],
        child: MaterialApp(
            theme: beeTheme(),
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: TransactionEditorPage(
                initialKind: 'transfer',
                initialAccountId: fromId,
                initialToAccountId: toId))));
    await tester.pumpAndSettle();
  }

  Finder fromRow() => find
      .descendant(
          of: find.byType(BeeTransferAccountPair),
          matching: find.byType(BeeMenuRow))
      .first;

  Future<void> selectAccount(
      WidgetTester tester, int rowIndex, String name) async {
    final row = find
        .descendant(
            of: find.byType(BeeTransferAccountPair),
            matching: find.byType(BeeMenuRow))
        .at(rowIndex);
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.text(name).last);
    await tester.pumpAndSettle();
  }

  testWidgets('转账一键互换账户位置并可再次换回', (tester) async {
    await openTransfer(tester, fromId: cashId, toId: bankId);

    BeeTransferAccountPair pair() =>
        tester.widget<BeeTransferAccountPair>(find.byType(BeeTransferAccountPair));

    expect(pair().fromName, '互换现金');
    expect(pair().toName, '互换银行卡');
    final swapButton = find.byKey(const ValueKey('transfer-swap-accounts'));
    expect(swapButton, findsOneWidget);
    expect(find.byTooltip('互换账户'), findsOneWidget);

    await tester.ensureVisible(swapButton);
    await tester.tap(swapButton);
    await tester.pumpAndSettle();
    expect(pair().fromName, '互换银行卡');
    expect(pair().toName, '互换现金');

    await tester.tap(swapButton);
    await tester.pumpAndSettle();
    expect(pair().fromName, '互换现金');
    expect(pair().toName, '互换银行卡');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('互换后保留金额与备注草稿并按互换后的方向保存', (tester) async {
    await openTransfer(tester, fromId: cashId, toId: bankId);

    await tester.tap(find.byKey(const ValueKey('recording-key-1')));
    await tester.tap(find.byKey(const ValueKey('recording-key-0')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('recording-note')), '互换方向验证');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();

    final swapButton = find.byKey(const ValueKey('transfer-swap-accounts'));
    await tester.ensureVisible(swapButton);
    await tester.tap(swapButton);
    await tester.pumpAndSettle();

    expect(pairNames(tester), ('互换银行卡', '互换现金'));
    expect(find.text('互换方向验证'), findsOneWidget);
    expect(find.text('10.00'), findsOneWidget);
    expect(
        tester.widget<AmountEditorSheet>(find.byType(AmountEditorSheet)).canSubmit,
        isTrue);

    await tester.tap(find.byKey(const ValueKey('recording-save')));
    await tester.pumpAndSettle();

    final tx = (await db.select(db.transactions).get()).single;
    expect(tx.type, 'transfer');
    expect(tx.accountId, bankId);
    expect(tx.toAccountId, cashId);
    expect(tx.amount, 10);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('手动分别选好转账账户后互换也能生效', (tester) async {
    await openTransfer(tester);
    await selectAccount(tester, 0, '互换现金');
    await selectAccount(tester, 1, '互换银行卡');

    await tester.tap(find.byKey(const ValueKey('transfer-swap-accounts')));
    await tester.pumpAndSettle();
    expect(pairNames(tester), ('互换银行卡', '互换现金'));

    await tester.tap(fromRow());
    await tester.pumpAndSettle();
    await tester.tap(find.text('互换银行卡').last);
    await tester.pumpAndSettle();
    expect(pairNames(tester), ('互换银行卡', '互换现金'));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });
}

(String, String) pairNames(WidgetTester tester) {
  final pair =
      tester.widget<BeeTransferAccountPair>(find.byType(BeeTransferAccountPair));
  return (pair.fromName, pair.toName);
}
