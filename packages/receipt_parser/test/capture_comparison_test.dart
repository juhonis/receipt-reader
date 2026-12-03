import 'package:test/test.dart';

import '../bin/src/capture_comparison.dart';

// Invented capture and independently specified expected fields.
Map<String, dynamic> capture({bool inline = false, double slope = 0}) => {
  'imageWidth': 600,
  'imageHeight': 500,
  'baselineSlope': slope,
  'sourceSha256': 'synthetic-source',
  'words': [
    for (final (text, x, y, width) in <(String, int, int, int)>[
      ('TEST MARKET', 20, 10, 160),
      ('20.11.2026 09:20', 20, 40, 200),
      ('TEST DRINK', 20, 100, 200),
      ('1,60', 500, 100, 50),
      ('PANTTI', 20, 150, 100),
      if (inline) ...[('0,20', 140, 150, 50), ('EUR TÖLKKI', 200, 150, 120)],
      ('0,80', 500, 150, 50),
      ('YHTEENSÄ', 20, 210, 160),
      ('2,40', 500, 210, 50),
    ])
      {'text': text, 'left': x, 'top': y, 'right': x + width, 'bottom': y + 16},
  ],
};

Map<String, dynamic> expectation({bool parent = false}) => {
  'schemaVersion': 1,
  'sourceSha256': 'synthetic-source',
  'date': '20.11.2026 09:20',
  'branch': 'TEST MARKET',
  'totalCents': '240',
  'rows': [
    {'name': 'TEST DRINK', 'kind': 'product', 'cents': '160'},
    {
      'name': 'PANTTI',
      'kind': 'deposit',
      'cents': '80',
      if (parent) 'parentIndex': 0,
    },
  ],
};

void main() {
  test(
    'automatic comparison checks fields independently and retains slope',
    () {
      final report = compareCapture(capture(slope: .001), expectation());
      expect(report['automaticPass'], isTrue);
      expect(report['baselineSlope'], .001);
      expect(report['requiresFinalUserApproval'], isTrue);
      expect((report['reviewEffort'] as Map).values, everyElement(isNull));
    },
  );
  test(
    'matching totals cannot conceal spelling, quantities or missing links',
    () {
      final expected = expectation(parent: true);
      expected['rows'][0]['name'] = 'OTHER DRINK';
      expected['rows'][0]['quantity'] = '4';
      expected['rows'][0]['unit'] = 'piece';
      expected['rows'][0]['rateMicros'] = '400000';
      final report = compareCapture(capture(), expected);
      final checks = report['checks'] as Map;
      expect(checks['reconciled'], isTrue);
      expect(checks['rows.name'], isFalse);
      expect(checks['rows.quantity'], isFalse);
      expect(checks['rows.parentIndex'], isFalse);
      expect(report['automaticPass'], isFalse);
    },
  );
  test('unrecognized inline amount remains ambiguous without fallback', () {
    final input = capture(inline: true);
    input['words'][4]['text'] = 'UNKNOWN';
    final report = compareCapture(input, expectation());
    expect((report['layout'] as Map)['issues'], ['ambiguousColumn']);
    expect(report['appliedLayout'], isNull);
    expect(report['actualRowCount'], 0);
    expect(report['automaticPass'], isFalse);
  });
  test('complete deposit denomination is not a second posted price', () {
    final expected = expectation();
    expected['rows'][1]['name'] = 'PANTTI 0,20 EUR TÖLKKI';
    expect(
      compareCapture(capture(inline: true), expected)['automaticPass'],
      isTrue,
    );
  });
  test('manual diagnostic can never count as an automatic pass', () {
    final report = compareCapture(
      capture(),
      expectation(),
      itemTop: 70,
      priceColumnLeft: 470,
    );
    expect(report['mode'], 'manualLayoutDiagnostic');
    expect((report['checks'] as Map).values, everyElement(isTrue));
    expect(report['automaticPass'], isFalse);
  });
  test(
    'invalid references, source mismatch and partial hints are rejected',
    () {
      final badSum = expectation()..['totalCents'] = '241';
      final wrongSource = expectation()..['sourceSha256'] = 'another-source';
      final badQuantity = expectation();
      badQuantity['rows'][0]['quantity'] = 'I';
      for (final expected in [badSum, wrongSource, badQuantity]) {
        expect(
          () => compareCapture(capture(), expected),
          throwsFormatException,
        );
      }
      expect(
        () => compareCapture(capture(), expectation(), itemTop: 70),
        throwsFormatException,
      );
    },
  );
}
