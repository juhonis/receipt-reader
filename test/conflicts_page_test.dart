import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_storage/receipt_storage.dart';
import 'package:receipt_reader/app.dart';
import 'package:receipt_reader/conflict_service.dart';
import 'package:receipt_reader/conflicts_page.dart';

import 'duplicate_receipt_review_test.dart' show seedDuplicate;
import 'support/fake_store.dart';

class ConflictTestStore extends FakeStore implements ConflictService {
  late ConflictCase conflict;
  final choices = <ReviewedConflictChoice>[];
  String? failure;
  bool committed = false;
  Future<void>? gate;
  Future<void> seed() async {
    final first = await seedDuplicate(this, name: 'PC MILK');
    final second = await seedDuplicate(this, name: 'PHONE MILK');
    conflict = ConflictCase(
      key: 'receipt:${first.document.snapshot.id.value}',
      kind: 'receipt',
      entities: [
        ConflictEntityHeads('receipt', first.document.snapshot.id, [
          first.revision,
          second.revision,
        ]),
      ],
      candidates: [
        for (final r in [first, second])
          ConflictCandidate(
            kind: 'receipt',
            id: first.document.snapshot.id,
            revision: r.revision,
            auditAtMs: BigInt.one,
            receipt: r.document,
          ),
      ],
    );
    documents.clear();
  }

  @override
  Future<ConflictStatus> conflictStatus() async =>
      ConflictStatus(committed ? 0 : 1, committed ? 0 : 1);
  @override
  Future<ConflictOverview> conflicts() async =>
      ConflictOverview(await conflictStatus(), committed ? [] : [conflict]);
  @override
  Future<SaveResult> resolveConflict(ReviewedConflictChoice choice) async {
    choices.add(choice);
    await gate;
    if (failure == 'staleConflict') throw const StorageFailure('staleConflict');
    committed = true;
    if (failure != null) throw StorageFailure(failure!);
    return SaveResult(
      RevisionId(branch.revision!.origin, BigInt.from(99)),
      replayed: choices.length > 1,
    );
  }
}

Future<void> openConflicts(WidgetTester t, ConflictService service) async {
  await t.pumpWidget(const ReceiptReaderApp());
  await t.pumpAndSettle();
  Navigator.of(t.element(find.text('Kokeile kuitin tarkistusta'))).push<void>(
    MaterialPageRoute(builder: (_) => ConflictsPage(service: service)),
  );
  await t.pumpAndSettle();
}

Future<void> conflictTap(WidgetTester t, String key) async {
  final finder = find.byKey(ValueKey(key));
  if (finder.evaluate().isEmpty) {
    await t.scrollUntilVisible(
      finder,
      200,
      scrollable: find.byType(Scrollable).last,
    );
  }
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
  await t.tap(finder);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'compact review compares receipts and resolves with one explicit choice',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final store = ConflictTestStore();
      await store.seed();
      await openConflicts(t, store);
      expect(store.choices, isEmpty);
      expect(find.text('PC MILK · 2,00 €'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(CheckboxListTile), findsNothing);
      await conflictTap(t, 'conflicts-choose-0');
      expect(
        store.choices.single.selected,
        store.conflict.candidates.first.revision,
      );
      expect(find.byKey(const Key('conflicts-empty')), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'uncertain result freezes and retries exactly the same approved choice',
    (t) async {
      final store = ConflictTestStore();
      await store.seed();
      store.failure = 'database';
      await openConflicts(t, store);
      await conflictTap(t, 'conflicts-choose-0');
      final original = store.choices.single;
      expect(
        t
            .widget<IconButton>(find.byKey(const Key('conflicts-refresh')))
            .onPressed,
        isNull,
      );
      store.failure = null;
      await conflictTap(t, 'conflicts-retry');
      expect(identical(store.choices.last, original), isTrue);
      expect(find.byKey(const Key('conflicts-empty')), findsOneWidget);
    },
  );

  testWidgets('stale choices reload and require a fresh explicit approval', (
    t,
  ) async {
    final store = ConflictTestStore();
    await store.seed();
    store.failure = 'staleConflict';
    await openConflicts(t, store);
    await conflictTap(t, 'conflicts-choose-0');
    expect(find.textContaining('Vaihtoehdot ovat muuttuneet.'), findsOneWidget);
    expect(find.byKey(const Key('conflicts-retry')), findsNothing);
    store.failure = null;
    await conflictTap(t, 'conflicts-choose-1');
    expect(
      store.choices.last.mutationId,
      isNot(store.choices.first.mutationId),
    );
    expect(store.choices.last.selected, store.conflict.candidates[1].revision);
  });

  testWidgets('back and extra choices are blocked during an active write', (
    t,
  ) async {
    final store = ConflictTestStore();
    await store.seed();
    final gate = Completer<void>();
    store.gate = gate.future;
    await openConflicts(t, store);
    final target = find.byKey(const Key('conflicts-choose-0'));
    await t.ensureVisible(target);
    await t.tap(target);
    await t.pump();
    expect(t.widget<PopScope>(find.byType(PopScope).last).canPop, isFalse);
    expect(
      t
          .widget<FilledButton>(find.byKey(const Key('conflicts-choose-1')))
          .onPressed,
      isNull,
    );
    gate.complete();
    await t.pumpAndSettle();
    expect(store.choices, hasLength(1));
  });

  testWidgets('delete asks once and does not require a comment', (t) async {
    final store = ConflictTestStore();
    await store.seed();
    await openConflicts(t, store);
    await conflictTap(t, 'conflicts-delete');
    expect(store.choices, isEmpty);
    expect(find.text('Säilytä tämä versio'), findsWidgets);
    await t.tap(find.widgetWithText(FilledButton, 'Poista kuitti'));
    await t.pumpAndSettle();
    expect(store.choices.single.deleteReceipt, isTrue);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('home notice shows omitted receipt count and opens review', (
    t,
  ) async {
    final store = ConflictTestStore();
    await store.seed();
    await t.pumpWidget(ReceiptReaderApp(storageOpener: () async => store));
    await t.pumpAndSettle();
    expect(
      find.textContaining('Koosteista puuttuvia kuitteja: 1.'),
      findsOneWidget,
    );
    await conflictTap(t, 'open-conflicts');
    await conflictTap(t, 'conflicts-choose-0');
    Navigator.of(t.element(find.byType(ConflictsPage))).pop();
    await t.pumpAndSettle();
    expect(find.byKey(const Key('conflict-notice')), findsNothing);
  });
}
