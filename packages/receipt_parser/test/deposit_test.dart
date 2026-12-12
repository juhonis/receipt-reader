import 'package:receipt_parser/receipt_parser.dart';
import 'package:receipt_parser/src/receipt_syntax.dart'
    show receiptDepositDenomination;
import 'package:test/test.dart';

import 'fixtures/deposit_receipt.dart';

void main() {
  test('an intact pack count is independent of OCR letters in its volume', () {
    for (final name in [
      'TEST COLA 4XO,25L TLK',
      'TEST COLA 4X0,O5L TLK',
      'TEST COLA 4X0,L TLK',
    ]) {
      final draft = depositDraft(
        depositReceipt(product: name, productQuantity: ''),
      );
      expect(
        proposeDepositParents(draft).map((p) => p.depositIndex),
        contains(1),
      );
      expect(draft.rows.first.name, name);
      expect(draft.rows.first.quantity, isNull);
      expect(draft.rows.first.cents, BigInt.from(160));
    }
    for (final name in [
      'TEST COLA OXO,25L TLK',
      'TEST COLA 1OXO,25L TLK',
      'TEST COLA 4XO,25. TLK',
      'TEST COLA 4XO,25G TLK',
      'TEST COLA 4X0,25L OXO,25L TLK',
    ]) {
      final draft = depositDraft(
        depositReceipt(product: name, productQuantity: ''),
      );
      expect(
        proposeDepositParents(draft).map((p) => p.depositIndex),
        isNot(contains(1)),
      );
    }
  });
  test(
    'a complete deposit-label OCR variant retains classification and source',
    () {
      final draft = depositDraft(
        depositReceipt(deposit: 'PAMTI 0,20 EUR TOLKKI'),
      );
      expect(draft.rows[1].kind, LineKind.deposit);
      expect(draft.rows[1].name, 'PAMTI 0,20 EUR TOLKKI');
      expect(
        proposeDepositParents(draft).map((p) => p.depositIndex),
        contains(1),
      );
      for (final label in [
        'PAMTI',
        'PAMTI 0,20',
        'PAMTI 0,2O EUR TOLKKI',
        'PAMTI 0,20 EUR FOOD',
      ]) {
        final other = depositDraft(depositReceipt(deposit: label));
        expect(other.rows[1].kind, LineKind.product);
        expect(
          proposeDepositParents(other).map((p) => p.depositIndex),
          isNot(contains(1)),
        );
      }
    },
  );
  test(
    'a final container glyph alias retains strict denomination digits and type',
    () {
      final d = depositDraft(depositReceipt(deposit: 'PANTTI 0,20 EUR TÖLKK!'));
      expect(proposeDepositParents(d).map((p) => p.depositIndex), contains(1));
      final bad = depositDraft(
        depositReceipt(deposit: 'PANTTI 0,2O EUR TÖLKK!'),
      );
      expect(receiptDepositDenomination(bad.rows[1].name), isNull);
    },
  );
  test('bounded energy-drink spelling still requires container and matching counts', () {
    final draft = depositDraft(
      depositReceipt(product: 'TEST ENERGIAJUONA 0,25L TLK'),
    );
    expect(
      proposeDepositParents(draft).map((p) => p.depositIndex),
      contains(1),
    );
    final contradictory = depositDraft(
      depositReceipt(deposit: 'PAMTI 0,30 EUR TOLKKI'),
    );
    expect(contradictory.rows[1].kind, LineKind.deposit);
    expect(
      proposeDepositParents(contradictory).map((p) => p.depositIndex),
      isNot(contains(1)),
    );
    expect(draft.rows.first.name, 'TEST ENERGIAJUONA 0,25L TLK');
    final alternate = depositDraft(
      depositReceipt(product: 'TEST ENERGIAJUOHA 0,25L TLK'),
    );
    expect(
      proposeDepositParents(alternate).map((pair) => pair.depositIndex),
      contains(1),
    );
    for (final name in [
      'TEST ENERGIAJUOHA 0,25L',
      'TEST ENERGIAJUOHALAATIKKO 0,25L TLK',
      'TEST ENERGIAJUONA 0,25L',
      'TEST ENERGIAJUONALAATIKKO 0,25L TLK',
    ]) {
      expect(
        proposeDepositParents(depositDraft(depositReceipt(product: name)))
            .map((p) => p.depositIndex),
        isNot(contains(1)),
      );
    }
    expect(
      proposeDepositParents(
        depositDraft(
          depositReceipt(
            product: 'TEST ENERGIAJUONA 0,25L TLK',
            productQuantity: '3 KPL 0,40 EUR/KPL',
          ),
        ),
      ).map((p) => p.depositIndex),
      isNot(contains(1)),
    );
  });
  test(
    'retaining a proposal requires valid current fields and matching counts',
    () {
      const product = ReviewRowInput(
        'TEST DRINK 0,25L TLK',
        '1,60',
        LineKind.product,
        quantity: '4',
        rate: '0,40',
        unit: QuantityUnit.piece,
      );
      const deposit = ReviewRowInput(
        'PANTTI 0,20 EUR TÖLKKI',
        '0,80',
        LineKind.deposit,
        quantity: '4',
        rate: '0,20',
        unit: QuantityUnit.piece,
      );
      expect(canRetainDepositParent(product, deposit), isTrue);
      for (final changed in [
        const ReviewRowInput('TEST DRINK 0,25L TLK', 'I,60', LineKind.product),
        const ReviewRowInput(
          'TEST FOOD TLK',
          '1,60',
          LineKind.product,
          quantity: '4',
          rate: '0,40',
          unit: QuantityUnit.piece,
        ),
        const ReviewRowInput(
          'TEST DRINK 0,25L TLK',
          '1,60',
          LineKind.product,
          quantity: '3',
          rate: '0,40',
          unit: QuantityUnit.piece,
        ),
        const ReviewRowInput(
          'TEST DRINK 0,25L TLK',
          '1,60',
          LineKind.product,
          quantity: '1e2',
          rate: '0,40',
          unit: QuantityUnit.piece,
        ),
      ]) {
        expect(canRetainDepositParent(changed, deposit), isFalse);
      }
    },
  );
  test(
    'two deposits retain independent quantities, charges and source parents',
    () {
      final draft = depositDraft();
      expect(draft.rows.map((r) => r.cents), [
        BigInt.from(160),
        BigInt.from(80),
        BigInt.from(150),
        BigInt.from(60),
        BigInt.from(200),
      ]);
      expect(draft.totals.state, TotalState.matched);
      expect(draft.rows[0].quantity!.value, BigInt.from(4000000));
      expect(draft.rows[0].rateMicros, BigInt.from(400000));
      expect(draft.rows[1].quantity!.value, BigInt.from(4000000));
      expect(draft.rows[1].rateMicros, BigInt.from(200000));
      expect(draft.rows[3].quantity!.value, BigInt.from(3000000));
      expect(draft.rows[3].quantityMatches, isTrue);
      expect(draft.rows[2].quantity, isNull); // A posted pack, not three packs.
      expect(draft.rows[2].rateMicros, isNull);
      expect(draft.issues, isEmpty);
      final proposals = proposeDepositParents(draft);
      expect(proposals.map((p) => (p.depositIndex, p.productIndex)), [
        (1, 0),
        (3, 2),
      ]);
      expect(proposals.first.evidence, containsAll(draft.rowEvidence[1]));
      expect(() => proposals.clear(), throwsUnsupportedError);
      expect(() => proposals.first.evidence.clear(), throwsUnsupportedError);
    },
  );
  test(
    'explicit purchased packs multiply container count without altering price',
    () {
      final draft = depositDraft(
        depositReceipt(
          product: 'TEST DRINK 3X250ML TLK',
          productQuantity: '2 KPL 0,80 EUR/KPL',
          depositQuantity: '6 KPL 0,20 EUR/KPL',
          depositAmount: '1,20',
        ),
      );
      expect(proposeDepositParents(draft).first.productIndex, 0);
      expect(draft.rows[0].quantity!.value, BigInt.from(2000000));
      expect(draft.rows[0].cents, BigInt.from(160));
    },
  );
  test('intact continuation supports a damaged duplicate label without rewriting it', () {
    final draft = depositDraft(
      depositReceipt(deposit: 'PANTTI O,2O EUR TÕLKKI'),
    );
    expect(proposeDepositParents(draft).first.depositIndex, 1);
    expect(draft.rows[1].name, 'PANTTI O,2O EUR TÕLKKI');
    expect(draft.rows[1].rateMicros, BigInt.from(200000));
  });
  test('explicit multipack count survives a missing volume unit without name or financial repair', () {
    for (final name in [
      'TEST COLA 4X0,25. TLK',
      'TEST COLA CAFF. 4X0, 25. TLK',
      'TEST COLA 4X0, 25 TLK',
      'TEST COLA 4 X 250 TLK',
    ]) {
      final draft = depositDraft(
        depositReceipt(product: name, productQuantity: ''),
      );
      expect(
        proposeDepositParents(draft)
            .map((p) => (p.depositIndex, p.productIndex)),
        [(1, 0), (3, 2)],
      );
      expect(draft.rows.first.name, name);
      expect(draft.rows.first.cents, BigInt.from(160));
      expect(draft.rows.first.quantity, isNull);
      expect(draft.rows.first.rateMicros, isNull);
      expect(draft.rows[1].quantity!.value, BigInt.from(4000000));
      expect(draft.rows[1].cents, BigInt.from(80));
      expect(draft.findings, isEmpty);
    }
  });
  test('a missing volume unit still requires matching purchased pack and deposit counts', () {
    final draft = depositDraft(
      depositReceipt(
        product: 'TEST COLA 2X0,25. TLK',
        productQuantity: '2 KPL 0,80 EUR/KPL',
      ),
    );
    expect(
      proposeDepositParents(draft).map((p) => p.depositIndex),
      contains(1),
    );
    expect(draft.rows.first.quantity!.value, BigInt.from(2000000));
    expect(draft.rows[1].quantity!.value, BigInt.from(4000000));
  });
  test('incomplete or conflicting multipacks cannot use a partial or default count', () {
    for (final name in [
      'TEST COLA 4X0,25. OTHER TLK',
      'TEST COLA 4X0,O5. TLK',
      'TEST COLA 4X0,25G TLK',
      'TEST COLA 4X TLK',
      'TEST COLA OX0,25. TLK',
      'TEST COLA 1OX0,25. TLK',
      'TEST COLA 1,4X0,25. TLK',
      'TEST COLA 1, 4X0,25. TLK',
      'TEST COLA 1 . 4X0,25. TLK',
      'TEST COLA .4X0,25. TLK',
      'TEST COLA 2X0,25L 4X0,25. TLK',
      'TEST COLA 4X0,25L OX0,50. TLK',
      'TEST COLA 4X0,25. TLK PULLO',
    ]) {
      for (final (quantity, amount) in [('4', '0,80'), ('1', '0,20')]) {
        final draft = depositDraft(
          depositReceipt(
            product: name,
            productQuantity: '',
            depositQuantity: '$quantity KPL 0,20 EUR/KPL',
            depositAmount: amount,
          ),
        );
        expect(
          proposeDepositParents(draft).map((p) => p.depositIndex),
          isNot(contains(1)),
          reason: name,
        );
      }
    }
  });
  test(
    'unsupported or contradictory pairs remain manual, not proximity matches',
    () {
      for (final page in [
        depositReceipt(product: 'TEST TUNA 0,25L TLK'),
        depositReceipt(product: 'TEST DRINK 0,25L'),
        depositReceipt(product: 'TEST DRINK 0,25L PULLO'),
        depositReceipt(product: 'TEST DRINK 0,25L TLK PULLO'),
        depositReceipt(productQuantity: ''),
        depositReceipt(productQuantity: '3 KPL 0,40 EUR/KPL'),
        depositReceipt(deposit: 'PANTTI 0,30 EUR TÖLKKI'),
        depositReceipt(deposit: 'PANTTI 0,20 EUR TÖLKKI PULLO'),
        depositReceipt(deposit: 'PANTTI ERILLINEN'),
        depositReceipt(deposit: 'PANTTI PALAUTUS'),
        depositReceipt(depositQuantity: '3 KPL 0,20 EUR/KPL'),
        depositReceipt(depositQuantity: '4 KG 0,20 EUR/KG'),
        depositReceipt(
          depositQuantity: '4,5 KPL 0,20 EUR/KPL',
          depositAmount: '0,90',
        ),
        depositReceipt(
          depositQuantity: '-4 KPL 0,20 EUR/KPL',
          depositAmount: '-0,80',
        ),
        depositReceipt(
          product: 'TEST DRINK 4X0,25L 2X0,50L TLK',
          productQuantity: '',
        ),
        depositReceipt(interrupted: true),
      ]) {
        final draft = depositDraft(page);
        expect(
          proposeDepositParents(draft).map((p) => p.depositIndex),
          isNot(contains(1)),
          reason: draft.rows.first.name,
        );
      }
    },
  );
  test('overlapping product source prevents an automatic relationship', () {
    final original = depositReceipt();
    final draft = depositDraft(
      OcrPage(original.width, original.height, [
        ...original.words,
        OcrWord('OTHER', PixelBox(100, 100, 200, 116)),
      ]),
    );
    expect(
      proposeDepositParents(draft).map((p) => p.depositIndex),
      isNot(contains(1)),
    );
  });
  test(
    'mismatched and orphan deposit quantities retain their review findings',
    () {
      final mismatch = depositDraft(
        depositReceipt(depositQuantity: '3 KPL 0,20 EUR/KPL'),
      );
      expect(mismatch.rows[1].cents, BigInt.from(80));
      expect(
        mismatch.findings.any(
          (f) => f.issue == ParseIssue.quantityMismatch && f.rowIndex == 1,
        ),
        isTrue,
      );
      final source = depositReceipt();
      final orphan = depositDraft(
        OcrPage(source.width, source.height, [
          ...source.words,
          OcrWord('2 KPL 0,20 EUR/KPL', PixelBox(30, 238, 370, 254)),
        ]),
      );
      expect(orphan.issues, contains(ParseIssue.quantityWithoutProduct));
      expect(orphan.rows[1].quantity!.value, BigInt.from(4000000));
    },
  );
}
