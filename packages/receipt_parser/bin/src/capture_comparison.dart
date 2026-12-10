import 'dart:convert';

import 'package:receipt_parser/receipt_parser.dart';

/// Development-only replay. Expectations never supply parsing/layout hints.
Map<String, Object?> compareCapture(
  Map<String, dynamic> capture,
  Map<String, dynamic> expected, {
  double? itemTop,
  double? priceColumnLeft,
}) {
  if ((itemTop == null) != (priceColumnLeft == null)) {
    throw const FormatException('Both diagnostic boundaries are required');
  }
  if (expected['schemaVersion'] != 1 ||
      expected['rows'] is! List ||
      (expected['rows'] as List).isEmpty) {
    throw const FormatException('Invalid expectation contract');
  }
  final wanted = (expected['rows'] as List).cast<Map<String, dynamic>>();
  BigInt integer(Object? value) {
    final result = BigInt.tryParse(value.toString());
    if (result == null) throw const FormatException('Invalid expected integer');
    return result;
  }

  final total = integer(expected['totalCents']);
  if (wanted.fold(BigInt.zero, (sum, row) => sum + integer(row['cents'])) !=
      total) {
    throw const FormatException('Expected rows do not reconcile');
  }
  final date = parseReceiptDate(expected['date'] as String);
  if (date.state != ReceiptDateState.valid) {
    throw const FormatException('Invalid expected date');
  }
  for (final (index, row) in wanted.indexed) {
    if (row['name'] is! String ||
        (row['name'] as String).trim().isEmpty ||
        !LineKind.values.any((kind) => kind.name == row['kind'])) {
      throw const FormatException('Invalid expected row');
    }
    final quantityFields = [
      'quantity',
      'unit',
      'rateMicros',
    ].where((field) => row[field] != null).length;
    if (quantityFields != 0) {
      final quantity = parseFixed(row['quantity'].toString(), 6);
      final rate = BigInt.tryParse(row['rateMicros'].toString());
      final units = QuantityUnit.values.where((u) => u.name == row['unit']);
      if (quantityFields != 3 ||
          quantity == null ||
          quantity == BigInt.zero ||
          rate == null ||
          rate.isNegative ||
          units.length != 1 ||
          units.single == QuantityUnit.unknown ||
          extendedCents(Quantity(quantity, 6, units.single), rate) !=
              integer(row['cents'])) {
        throw const FormatException('Invalid expected quantity/rate');
      }
    }
    final parent = row['parentIndex'];
    if (parent != null &&
        (row['kind'] != 'deposit' ||
            parent is! int ||
            parent < 0 ||
            parent >= wanted.length ||
            parent == index ||
            wanted[parent]['kind'] != 'product')) {
      throw const FormatException('Invalid expected deposit parent');
    }
  }
  final sourceHash = capture['sourceSha256'] ?? capture['inputSha256'];
  if (expected['sourceSha256'] != null &&
      expected['sourceSha256'] != sourceHash) {
    throw const FormatException('Capture and expectation source differ');
  }
  final page = capture['blocks'] != null
      ? OcrPage.fromJson(capture, clipToImage: capture['platform'] == 'android')
      : OcrPage(
          capture['imageWidth'] as int,
          capture['imageHeight'] as int,
          [
            for (final word in capture['words'] as List)
              OcrWord(
                word['text'] as String,
                PixelBox(
                  (word['left'] as num).toDouble(),
                  (word['top'] as num).toDouble(),
                  (word['right'] as num).toDouble(),
                  (word['bottom'] as num).toDouble(),
                ),
                sourceBox: word['sourceBox'] == null
                    ? null
                    : (
                        left: (word['sourceBox']['left'] as num).toDouble(),
                        top: (word['sourceBox']['top'] as num).toDouble(),
                        right: (word['sourceBox']['right'] as num).toDouble(),
                        bottom: (word['sourceBox']['bottom'] as num).toDouble(),
                      ),
              ),
          ],
          baselineSlope: (capture['baselineSlope'] as num?)?.toDouble() ?? 0,
          lineSlopes: [
            for (final sample in capture['lineSlopes'] as List? ?? [])
              OcrLineSlope(
                (sample['y'] as num).toDouble(),
                (sample['height'] as num).toDouble(),
                (sample['slope'] as num).toDouble(),
              ),
          ],
          headerReadings: [
            for (final reading in capture['headerReadings'] as List? ?? [])
              [
                for (final word in reading as List)
                  OcrWord(
                    word['text'] as String,
                    PixelBox(
                      (word['left'] as num).toDouble(),
                      (word['top'] as num).toDouble(),
                      (word['right'] as num).toDouble(),
                      (word['bottom'] as num).toDouble(),
                    ),
                  ),
              ],
          ],
          alternativeDates: [
            for (final reading in capture['alternativeDates'] as List? ?? [])
              [
                for (final word in reading as List)
                  OcrWord(
                    word['text'] as String,
                    PixelBox(
                      (word['left'] as num).toDouble(),
                      (word['top'] as num).toDouble(),
                      (word['right'] as num).toDouble(),
                      (word['bottom'] as num).toDouble(),
                    ),
                  ),
              ],
          ],
        );
  final proposal = proposeLayout(page);
  final manual = itemTop != null;
  final draft = manual || proposal.available
      ? parseReceipt(
          page,
          itemTop: itemTop ?? proposal.itemTop!,
          priceColumnLeft: priceColumnLeft ?? proposal.priceColumnLeft!,
        )
      : null;
  Map<String, Object?> rowJson(FinancialRow row) => {
    'name': row.name,
    'kind': row.kind.name,
    'cents': row.cents.toString(),
    'quantity': row.quantity == null
        ? null
        : formatFixed(row.quantity!.value, row.quantity!.scale),
    'unit': row.quantity?.unit.name,
    'rateMicros': row.rateMicros?.toString(),
    'parentIndex': null,
  };
  final actual = draft?.rows.map(rowJson).toList() ?? [];
  if (draft != null) {
    for (final proposal in proposeDepositParents(draft)) {
      actual[proposal.depositIndex]['parentIndex'] = proposal.productIndex;
    }
  }
  String normalizedName(Object? text) =>
      text.toString().trim().replaceAll(RegExp(r'\s+'), ' ').toUpperCase();
  final rowChecks = [
    for (var index = 0; index < wanted.length; index++)
      {
        'index': index,
        'present': index < actual.length,
        for (final field in [
          'name',
          'kind',
          'cents',
          'quantity',
          'unit',
          'rateMicros',
          'parentIndex',
        ])
          field:
              index < actual.length &&
              (field == 'name'
                  ? normalizedName(actual[index][field]) ==
                        normalizedName(wanted[index][field])
                  : field == 'quantity'
                  ? parseFixed(actual[index][field]?.toString() ?? '', 6) ==
                        parseFixed(wanted[index][field]?.toString() ?? '', 6)
                  : actual[index][field]?.toString() ==
                        wanted[index][field]?.toString()),
      },
  ];
  final printed = draft?.date.printed, wantedDate = date.printed!;
  final dateMatches =
      printed != null &&
      (
            printed.year,
            printed.month,
            printed.day,
            printed.hour,
            printed.minute,
            printed.second,
          ) ==
          (
            wantedDate.year,
            wantedDate.month,
            wantedDate.day,
            wantedDate.hour,
            wantedDate.minute,
            wantedDate.second,
          );
  final branches = draft?.branchCandidates.map((b) => b.name).toList() ?? [];
  final checks = <String, bool>{
    'automaticLayout': proposal.available,
    'rowCount': actual.length == wanted.length,
    'date': dateMatches,
    'total': draft?.printedTotal == total,
    'reconciled': draft?.totals.state == TotalState.matched,
    if (expected['branch'] != null)
      'branchCandidate': branches.any(
        (name) => normalizedName(name) == normalizedName(expected['branch']),
      ),
    for (final field in [
      'name',
      'kind',
      'cents',
      'quantity',
      'unit',
      'rateMicros',
      'parentIndex',
    ])
      'rows.$field': rowChecks.every((row) => row[field] == true),
  };
  return {
    'schemaVersion': 1,
    'mode': manual ? 'manualLayoutDiagnostic' : 'automaticReplay',
    'sourceSha256': sourceHash,
    'engine': capture['engine'] ?? capture['platform'],
    'baselineSlope': page.baselineSlope,
    'localSlopeObservations': page.lineSlopes.length,
    'parentLinkSource':
        'sourceBackedProposals; UI/persistence checked separately',
    'layout': {
      'available': proposal.available,
      'issues': proposal.issues.map((issue) => issue.name).toList(),
      'itemTop': proposal.itemTop,
      'priceColumnLeft': proposal.priceColumnLeft,
    },
    'appliedLayout': draft == null
        ? null
        : {
            'itemTop': draft.parseContext!.itemTop,
            'priceColumnLeft': draft.parseContext!.priceColumnLeft,
          },
    'automaticPass': !manual && checks.values.every((value) => value),
    'checks': checks,
    'expectedRowCount': wanted.length,
    'actualRowCount': actual.length,
    'printedTotalCents': draft?.printedTotal?.toString(),
    'rowSumCents': draft?.totals.rowSum.toString(),
    'differenceCents': draft?.totals.difference?.toString(),
    'branchCandidates': branches,
    'rows': actual,
    'rowChecks': rowChecks,
    'findings': [
      for (final finding in draft?.findings ?? <ParseFinding>[])
        {
          'issue': finding.issue.name,
          'rowIndex': finding.rowIndex,
          'scope': finding.scope.name,
          'geometryKind': finding.geometryKind?.name,
          'words': finding.words.map((word) => word.text).toList(),
        },
    ],
    'reviewEffort': {
      // These require observation of the UI; finding count is not action count.
      'manualCorrections': null,
      'layoutSelections': null,
      'relationshipSelections': null,
      'avoidableConfirmations': null,
    },
    'requiresFinalUserApproval': true,
  };
}

String comparisonJson(Map<String, Object?> report) =>
    const JsonEncoder.withIndent('  ').convert(report);
