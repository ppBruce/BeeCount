import 'package:beecount_business_ui/beecount_business_ui.dart';
import 'package:beecount_ui/beecount_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../providers.dart';
import '../../main/ledgers_page_new.dart';
import 'ledger_picker_sheet.dart';

final GlobalKey<ScaffoldState> mainLedgerDrawerScaffoldKey =
    GlobalKey<ScaffoldState>();

void openMainLedgerDrawer(BuildContext fallbackContext) {
  final state = mainLedgerDrawerScaffoldKey.currentState;
  if (state != null && state.mounted) {
    state.openDrawer();
  } else {
    showLedgerPicker(fallbackContext);
  }
}

class LedgerPickerDrawer extends ConsumerWidget {
  const LedgerPickerDrawer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final ledgers = ref.watch(localLedgersProvider);
    final id = ref.watch(currentLedgerIdProvider);
    final theme = Theme.of(context);
    final width = MediaQuery.sizeOf(context).width * 0.84;
    return Drawer(
      width: width < 300 ? width : 320,
      backgroundColor: BeeCardTheme.of(context).canvas,
      child: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 8, 6),
            child: Row(children: [
              Expanded(
                  child: Text(l.homeSwitchLedger,
                      style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: theme.colorScheme.onSurface))),
              IconButton(
                  tooltip: l.commonClose,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close)),
            ]),
          ),
          Expanded(
              child: ledgers.when(
                  skipLoadingOnReload: true,
                  data: (items) => Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: BeeLedgerPicker(
                            ledgers: items
                                .map((ledger) => BeeLedgerChoice(
                                    id: '${ledger.id}',
                                    name: ledger.name,
                                    currency: ledger.currency,
                                    detail:
                                        l.tagTransactionCount(ledger.transactionCount)))
                                .toList(),
                            currentId: '$id',
                            searchLabel: l.commonSearch,
                            emptyLabel: l.ledgersEmpty,
                            currentLabel: l.commonCurrent,
                            onSelected: (value) {
                              final selected = int.parse(value);
                              if (selected != id) {
                                ref
                                    .read(currentLedgerIdProvider.notifier)
                                    .state = selected;
                              }
                              Navigator.of(context).pop();
                            }),
                      ),
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, __) => BeeEmptyState(
                      title: l.commonError,
                      action: BeeButton(
                          label: l.v4RecordingRetry,
                          onPressed: () =>
                              ref.invalidate(localLedgersProvider))))),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(children: [
              Expanded(
                  child: BeeButton(
                      label: l.homeManageLedgers,
                      kind: BeeButtonKind.secondary,
                      icon: const BeeLineIcon('Settings2', size: 18),
                      onPressed: () {
                        final navigator = Navigator.of(context);
                        navigator.pop();
                        navigator.push(MaterialPageRoute(
                            builder: (_) => const LedgersPageNew()));
                      })),
            ]),
          ),
        ]),
      ),
    );
  }
}
