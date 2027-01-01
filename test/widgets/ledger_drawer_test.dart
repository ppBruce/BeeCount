import 'package:beecount/cloud/sync_service.dart';
import 'package:beecount/data/db.dart';
import 'package:beecount/data/repositories/local/local_repository.dart';
import 'package:beecount/l10n/app_localizations.dart';
import 'package:beecount/pages/shared/selectors/ledger_picker_drawer.dart';
import 'package:beecount/providers.dart';
import 'package:beecount_ui/beecount_ui.dart';
import 'package:beecount_business_ui/beecount_business_ui.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BeeDatabase db;
  late LocalRepository repo;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'auto_sync': false});
    db = BeeDatabase.forTesting(NativeDatabase.memory());
    repo = LocalRepository(db);
    await db.customStatement(
        "INSERT INTO ledgers (id, name, currency) VALUES (1, '日常账本', 'CNY')");
    await db.customStatement(
        "INSERT INTO ledgers (id, name, currency) VALUES (2, '旅行账本', 'CNY')");
  });

  tearDown(() async => db.close());

  Future<ProviderContainer> pumpHost(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 860);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      repositoryProvider.overrideWithValue(repo),
      beecountCloudProviderInstance.overrideWith((ref) async => null),
      syncServiceProvider.overrideWithValue(LocalOnlySyncService()),
      accountFeatureEnabledProvider.overrideWith((ref) async => false),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
                key: mainLedgerDrawerScaffoldKey,
                drawer: const LedgerPickerDrawer(),
                drawerEnableOpenDragGesture: true,
                drawerEdgeDragWidth: 40,
                body: Builder(
                    builder: (context) => Center(
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                              Consumer(
                                  builder: (_, ref, __) => Text(
                                      '当前:${ref.watch(currentLedgerIdProvider)}')),
                              ElevatedButton(
                                  onPressed: () =>
                                      openMainLedgerDrawer(context),
                                  child: const Text('打开抽屉')),
                            ])))))));
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('左缘右滑打开账本抽屉，点选账本后切换并自动关闭', (tester) async {
    try {
      final container = await pumpHost(tester);
      final scaffold =
          tester.state<ScaffoldState>(find.byType(Scaffold).first);
      expect(scaffold.isDrawerOpen, isFalse);

      await tester.dragFrom(const Offset(4, 300), const Offset(280, 0));
      await tester.pumpAndSettle();
      expect(scaffold.isDrawerOpen, isTrue);
      expect(find.text('选择账本'), findsOneWidget);
      expect(find.text('日常账本'), findsOneWidget);
      expect(find.text('旅行账本'), findsOneWidget);
      expect(find.text('管理账本'), findsOneWidget);

      await tester.tap(find.text('旅行账本'));
      await tester.pumpAndSettle();
      expect(container.read(currentLedgerIdProvider), 2);
      expect(scaffold.isDrawerOpen, isFalse);
      expect(find.text('当前:2'), findsOneWidget);
    } finally {
      await cleanup(tester);
    }
  });

  testWidgets('点击入口调用 openMainLedgerDrawer 可滑出抽屉并支持返回关闭', (tester) async {
    try {
      await pumpHost(tester);
      final scaffold =
          tester.state<ScaffoldState>(find.byType(Scaffold).first);

      await tester.tap(find.text('打开抽屉'));
      await tester.pumpAndSettle();
      expect(scaffold.isDrawerOpen, isTrue);
      expect(find.text('旅行账本'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(scaffold.isDrawerOpen, isFalse);
    } finally {
      await cleanup(tester);
    }
  });

  testWidgets('BeeHomeIdentity 支持三横线 leading 并隐藏下拉小三角', (tester) async {
    var tapped = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: BeeHomeIdentity(
                name: '蜜蜂记账',
                ledger: '日常账本',
                logo: const SizedBox(width: 26, height: 32),
                onLedgerTap: () => tapped++,
                actions: const [],
                leading: IconButton(
                    key: const ValueKey('home-ledger-drawer-button'),
                    onPressed: () => tapped++,
                    icon: const Icon(Icons.menu_rounded)),
                showLedgerChevron: false))));
    await tester.pump();

    expect(find.byIcon(Icons.menu_rounded), findsOneWidget);
    final chevrons = tester
        .widgetList<BeeLineIcon>(find.byType(BeeLineIcon))
        .where((icon) => icon.name == 'ChevronDown');
    expect(chevrons, isEmpty);

    await tester.tap(find.byKey(const ValueKey('home-ledger-drawer-button')));
    await tester.tap(find.text('日常账本'));
    expect(tapped, 2);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
