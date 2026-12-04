import 'package:flutter_test/flutter_test.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';
import 'package:receipt_parser/receipt_parser.dart';
import 'package:receipt_reader/l10n/generated/app_localizations.dart';
import 'package:receipt_reader/review_row_summary.dart';

void main() {
  Future<void> open(
    WidgetTester t,
    ReviewRowInput row, {
    String? parent,
    bool standalone = false,
    double scale = 1,
  }) async {
    t.view.physicalSize = const Size(360, 960);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        locale: const Locale('fi'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: ReviewRowSummary(
                row: row,
                depositProduct: parent,
                standaloneDeposit: standalone,
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets(
    'weight, unit rate and rounded total have separate labelled values',
    (t) async {
      await open(
        t,
        const ReviewRowInput(
          'TEST CUCUMBER',
          '1,88',
          LineKind.product,
          quantity: '0,629',
          rate: '2,99',
          unit: QuantityUnit.kg,
        ),
      );
      expect(find.text('0,629 kg'), findsOneWidget);
      expect(find.text('2,99 €/kg'), findsOneWidget);
      expect(find.text('1,88 €'), findsNWidgets(2));
      expect(find.text('Rivisumma'), findsOneWidget);
      expect(find.text('Määrä × yksikköhinta'), findsOneWidget);
      expect(find.text('Laskettu summa − rivisumma'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'mismatch compares calculated amount to current entered row total',
    (t) async {
      await open(
        t,
        const ReviewRowInput(
          'TEST CUCUMBER',
          '1,89',
          LineKind.product,
          quantity: '0,629',
          rate: '2,99',
          unit: QuantityUnit.kg,
        ),
      );
      expect(find.text('1,88 €'), findsOneWidget);
      expect(find.text('1,89 €'), findsOneWidget);
      expect(find.text('-0,01 €'), findsOneWidget);
    },
  );

  testWidgets('refunds retain signs and rates retain six decimal precision', (
    t,
  ) async {
    await open(
      t,
      const ReviewRowInput(
        'PANTTI',
        '-0,40',
        LineKind.deposit,
        quantity: '-2',
        rate: '0,200001',
        unit: QuantityUnit.piece,
      ),
      parent: 'TEST DRINK',
    );
    expect(find.text('-2 kpl'), findsOneWidget);
    expect(find.text('0,200001 €/kpl'), findsOneWidget);
    expect(find.text('-0,40 €'), findsNWidgets(2));
    expect(find.text('TEST DRINK'), findsOneWidget);
  });

  testWidgets(
    'invalid or absent inputs never display a successful calculation',
    (t) async {
      await open(
        t,
        const ReviewRowInput(
          'TEST',
          '1,00',
          LineKind.product,
          quantity: 'O,5',
          rate: '2',
          unit: QuantityUnit.kg,
        ),
      );
      expect(find.text('O,5 — Puuttuu tai virheellinen'), findsOneWidget);
      expect(find.text('Puuttuu tai virheellinen'), findsOneWidget);
      await open(t, const ReviewRowInput('TEST', '1,00', LineKind.product));
      expect(find.text('Määrä × yksikköhinta'), findsNothing);
    },
  );

  testWidgets('long deposit product names wrap at enlarged phone text sizes', (
    t,
  ) async {
    const parent =
        'TEST VERY LONG DRINK PRODUCT NAME WITH MULTIPACK 6 X 0,33 L';
    await open(
      t,
      const ReviewRowInput(
        'PANTTI',
        '0,90',
        LineKind.deposit,
        quantity: '6',
        rate: '0,15',
        unit: QuantityUnit.piece,
      ),
      parent: parent,
      scale: 2,
    );
    expect(find.text(parent), findsOneWidget);
    expect(t.takeException(), isNull);
    await open(t, const ReviewRowInput('PANTTI', '0,90', LineKind.deposit));
    expect(find.text('Tuotetta ei ole valittu'), findsOneWidget);
    await open(
      t,
      const ReviewRowInput('PANTTI', '0,90', LineKind.deposit),
      standalone: true,
    );
    expect(find.text('Tuotetta ei ole valittu'), findsNothing);
  });
}
