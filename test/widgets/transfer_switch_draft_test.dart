import 'package:beecount/cloud/sync_service.dart';
import 'package:beecount/data/db.dart';
import 'package:beecount/data/repositories/local/local_repository.dart';
import 'package:beecount/l10n/app_localizations.dart';
import 'package:beecount/pages/transaction/recording/bindings/amount_editor_sheet.dart';
import 'package:beecount/pages/transaction/recording/bindings/transfer_form.dart';
import 'package:beecount/pages/transaction/transaction_editor_page.dart';
import 'package:beecount/providers.dart';
import 'package:beecount/services/currency/exchange_rate_service.dart';
import 'package:beecount_business_ui/beecount_business_ui.dart';
import 'package:beecount_ui/beecount_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoNetworkRates extends ExchangeRateService {
  @override
  Future<RateFetchResult> fetch(String base) async =>
      throw StateError('no rate network in tests');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BeeDatabase db;
  late LocalRepository repo;
  late int salaryId;
  late int pocketId;
  final customDate = DateTime(2026, 10, 20, 9, 30, 0);

  setUp(() async {
    SharedPreferences.setMockInitialValues({'auto_sync': false});
    db = BeeDatabase.forTesting(NativeDatabase.memory());
    repo = LocalRepository(db);
    await db.customStatement(
        "INSERT INTO ledgers (id, name, currency) VALUES (1, '日常账本', 'CNY')");
    salaryId = await repo.createAccount(
        ledgerId: 1, name: '工资卡', currency: 'CNY', initialBalance: 1000);
    pocketId = await repo.createAccount(
        ledgerId: 1, name: '零钱通', currency: 'CNY', initialBalance: 200);
  });

  tearDown(() async => db.close());

  Future<void> open(WidgetTester tester, TransactionEditorPage page) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(398, 880);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
        overrides: [
          headerSkinsEnabledProvider.overrideWith((_) => true),
          headerSkinProvider.overrideWith((ref) => 'none'),
          skinAnimationEnabledProvider.overrideWith((ref) => false),
          databaseProvider.overrideWithValue(db),
          repositoryProvider.overrideWithValue(repo),
          currentLedgerProvider.overrideWith(
              (ref) => repo.watchLedger(ref.watch(currentLedgerIdProvider))),
          beecountCloudProviderInstance.overrideWith((ref) async => null),
          syncServiceProvider.overrideWithValue(LocalOnlySyncService()),
          exchangeRateServiceProvider.overrideWithValue(_NoNetworkRates()),
          accountFeatureEnabledProvider.overrideWith((ref) async => true),
        ],
        child: MaterialApp(
            theme: beeTheme(),
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: page)));
    await tester.pumpAndSettle();
  }

  Future<void> switchTo(WidgetTester tester, String label) async {
    await tester.tap(find.text(label).first);
    await tester.pumpAndSettle();
    expect(find.text('放弃本次记账？'), findsNothing);
    expect(tester.takeException(), isNull);
  }

  AmountEditorSheetState cardState(WidgetTester tester) =>
      tester.state<AmountEditorSheetState>(find.byType(AmountEditorSheet));

  TransferFormState transferState(WidgetTester tester) =>
      tester.state<TransferFormState>(find.byType(TransferForm));

  Future<void> enterNote(WidgetTester tester, String text) async {
    final field = find.byKey(const ValueKey('recording-note'));
    await tester.ensureVisible(field);
    await tester.enterText(field, text);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  }

  testWidgets('支出与收入、转账互切保留金额备注时间，账户自动对应转出账户并可保存', (tester) async {
    try {
      await open(
          tester,
          TransactionEditorPage(
            initialKind: 'expense',
            quickAdd: true,
            initialAccountId: salaryId,
            initialToAccountId: pocketId,
            initialDate: customDate,
          ));

      await tester.tap(find.byKey(const ValueKey('recording-key-2')));
      await tester.tap(find.byKey(const ValueKey('recording-key-5')));
      await tester.pump();
      await enterNote(tester, '午餐报销');
      expect(cardState(tester).draftAmountValue, 25);

      await switchTo(tester, '收入');
      expect(cardState(tester).draftAmountValue, 25);
      expect(cardState(tester).draftNote, '午餐报销');
      expect(cardState(tester).draftDate, customDate);

      await switchTo(tester, '转账');
      expect(transferState(tester).fromAccountId, salaryId);
      expect(transferState(tester).toAccountId, pocketId);
      expect(cardState(tester).draftAmountValue, 25);
      expect(cardState(tester).draftNote, '午餐报销');
      expect(cardState(tester).draftDate, customDate);
      expect(
          tester
              .widget<BeeTransferAccountPair>(
                  find.byType(BeeTransferAccountPair))
              .fromName,
          '工资卡');
      expect(
          tester.widget<Text>(find.byKey(const ValueKey('recording-amount'))).data,
          '25.00');

      await enterNote(tester, '转账改的备注');
      await switchTo(tester, '支出');
      expect(cardState(tester).draftAccountId, salaryId);
      expect(cardState(tester).draftAmountValue, 25);
      expect(cardState(tester).draftNote, '转账改的备注');
      expect(cardState(tester).draftDate, customDate);

      await switchTo(tester, '转账');
      expect(transferState(tester).fromAccountId, salaryId);
      expect(transferState(tester).toAccountId, pocketId);
      expect(cardState(tester).draftAmountValue, 25);
      expect(cardState(tester).draftNote, '转账改的备注');
      expect(cardState(tester).draftDate, customDate);

      final saveButton = find.byKey(const ValueKey('recording-save'));
      await tester.ensureVisible(saveButton);
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      final saved = (await db.select(db.transactions).get()).single;
      expect(saved.type, 'transfer');
      expect(saved.accountId, salaryId);
      expect(saved.toAccountId, pocketId);
      expect(saved.amount, 25);
      expect(saved.note, '转账改的备注');
      expect(saved.happenedAt.difference(customDate).inSeconds.abs(), lessThan(2));
    } finally {
      await cleanup(tester);
    }
  });

  testWidgets('转账转出账户与互换结果切回收入支出时自动作为选中账户', (tester) async {
    try {
      await open(
          tester,
          TransactionEditorPage(
            initialKind: 'income',
            quickAdd: true,
            initialAccountId: salaryId,
            initialToAccountId: pocketId,
            initialDate: customDate,
          ));
      await tester.tap(find.byKey(const ValueKey('recording-key-6')));
      await tester.pump();
      await enterNote(tester, '报销入账');

      await switchTo(tester, '转账');
      expect(transferState(tester).fromAccountId, salaryId);

      final swap = find.byKey(const ValueKey('transfer-swap-accounts'));
      await tester.ensureVisible(swap);
      await tester.tap(swap);
      await tester.pumpAndSettle();
      expect(transferState(tester).fromAccountId, pocketId);
      expect(transferState(tester).toAccountId, salaryId);

      await switchTo(tester, '收入');
      expect(cardState(tester).draftAccountId, pocketId);
      expect(cardState(tester).draftAmountValue, 6);
      expect(cardState(tester).draftNote, '报销入账');
      expect(cardState(tester).draftDate, customDate);

      await switchTo(tester, '转账');
      expect(transferState(tester).fromAccountId, pocketId);
      expect(transferState(tester).toAccountId, salaryId);
      expect(cardState(tester).draftNote, '报销入账');
      expect(cardState(tester).draftDate, customDate);
      expect(await db.select(db.transactions).get(), isEmpty);
    } finally {
      await cleanup(tester);
    }
  });
}
