import 'dart:io';
import 'dart:math';

import 'package:receipt_domain/receipt_domain.dart';
import 'package:receipt_parser/receipt_parser.dart';
import 'package:receipt_storage/receipt_storage.dart';

import 'demo_data.dart' show demoDataId;

const _version = 'showcase/1';
const _catalogSize = 34;
const _stores = [
  'Market Keskusta',
  'Ruokatori Etelä',
  'Lähikauppa Puisto',
  'Supermarket Rantala',
  'Tori Pohjoinen',
];
const _produce = 'Hedelmät ja vihannekset';
const _food = 'Ruoka ja juoma';
const _home = 'Kodinhoito';
const _care = 'Hygienia ja terveys';
const _leisure = 'Vapaa-aika';
const _items = [
  ('Kevytmaito 1 l', 119, _food),
  ('Ruisleipä 500 g', 239, _food),
  ('Banaani', 179, _produce),
  ('Suodatinkahvi 500 g', 649, _food),
  ('Kivennäisvesi 500 ml', 109, _food),
  ('Tomaatti', 359, _produce),
  ('Kurkku', 299, _produce),
  ('Omena', 219, _produce),
  ('Päärynä', 269, _produce),
  ('Paprika', 489, _produce),
  ('Porkkana', 149, _produce),
  ('Peruna', 129, _produce),
  ('Kaurahiutaleet 1 kg', 175, _food),
  ('Kananmunat 10 kpl', 289, _food),
  ('Maustamaton jogurtti 1 kg', 259, _food),
  ('Kermajuusto 500 g', 469, _food),
  ('Jauheliha 400 g', 489, _food),
  ('Pasta 500 g', 159, _food),
  ('Kaurajuoma 1 l', 209, _food),
  ('Mustikkarahka 200 g', 139, _food),
  ('Täysjyväriisi 1 kg', 339, _food),
  ('Tomaattimurska 400 g', 119, _food),
  ('Lohta 300 g', 795, _food),
  ('Pakastemansikat 200 g', 389, _food),
  ('Käsisaippua 300 ml', 239, _care),
  ('Hammastahna 75 ml', 319, _care),
  ('Sampoo 250 ml', 449, _care),
  ('Suihkusaippua 250 ml', 299, _care),
  ('Talouspaperi 4 rll', 379, _home),
  ('Pyykinpesuaine 1 l', 695, _home),
  ('Astianpesuaine 500 ml', 289, _home),
  ('Roskakassit 20 kpl', 199, _home),
  ('Paristot AA 4 kpl', 449, 'Muut'),
  ('Muistivihko A5', 269, _leisure),
  ('Ristikkolehti', 495, _leisure),
  ('Värikynät 12 kpl', 549, _leisure),
  ('Suklaalevy 200 g', 349, _food),
  ('Marjamehu 1 l', 279, _food),
  ('Jäätelö 1 l', 395, _food),
  ('Piparkakut 300 g', 229, _food),
];

final showcaseDate = DateTime(2026, 12, 31);

Future<ReceiptRepository> openShowcase() async {
  final folder = await Directory.systemTemp.createTemp('receipt-showcase-');
  final repository = await ReceiptRepository.open(
    File('${folder.path}/demo.sqlite'),
  );
  try {
    await _populate(repository);
    await repository.verifyIntegrity();
    return repository;
  } catch (_) {
    await repository.close();
    rethrow;
  }
}

Future<void> _populate(ReceiptRepository repository) async {
  final random = Random(1819);
  final branches = <int, ReceiptBranch>{};
  final catalogs = <int, List<ReceiptProductLink>>{};
  final stamp = BigInt.from(
    DateTime.utc(showcaseDate.year, 12, 31).millisecondsSinceEpoch,
  );
  for (var index = 0; index < 120; index++) {
    final month = index ~/ 10 + 1;
    final visit = index % 10;
    final shop = const [0, 1, 2, 3, 4, 0, 1, 0, 3, 0][(visit + month) % 10];
    final branch =
        branches[shop] ??
        ReceiptBranch(id: demoDataId(100 + shop), name: _stores[shop]);
    final day = 1 + visit * 3 + random.nextInt(visit == 9 ? 1 : 3);
    final date = StoredReceiptDate.parse(
      '${day.toString().padLeft(2, '0')}.${month.toString().padLeft(2, '0')}.${showcaseDate.year}',
    );
    final choices = <int>{
      0,
      1,
      2,
      if (visit.isEven || shop == 2) 3,
      if (visit % 3 == 0) 4,
      if (month >= 6 && month <= 8) 38,
      if (month == 12) 39,
    };
    final count = 8 + random.nextInt(7) + (shop == 0 ? 3 : 0);
    final pool = List.generate(38, (position) => position)..shuffle(random);
    choices.addAll(
      pool
          .where((item) => !choices.contains(item))
          .take(count - choices.length)
          .toList(),
    );
    final rows = <ReceiptItemSnapshot>[];
    DurableId nextRow() => demoDataId(10000 + index * 100 + rows.length);
    for (final item in choices) {
      final (name, cents, category) = _items[item];
      final weighed = category == _produce;
      final quantity = weighed
          ? Quantity(
              BigInt.from(350 + random.nextInt(1250)),
              3,
              QuantityUnit.kg,
            )
          : Quantity(
              BigInt.from(item < 2 || item == 4 ? 1 + random.nextInt(3) : 1),
              0,
              QuantityUnit.piece,
            );
      final percent =
          const [93, 98, 109, 96, 103][shop] + month + random.nextInt(9) - 4;
      final rate = BigInt.from((cents * percent / 100).round() * 10000);
      final amount = extendedCents(quantity, rate);
      final rowId = nextRow();
      rows.add(
        ReceiptItemSnapshot(
          id: rowId,
          name: name.toUpperCase(),
          kind: LineKind.product,
          cents: amount,
          quantityValue: quantity.value,
          quantityScale: quantity.scale,
          quantityUnit: quantity.unit,
          rateMicros: rate,
          product: item < _catalogSize ? (catalogs[shop]?[item]) : null,
        ),
      );
      if (random.nextInt(9) == 0) {
        rows.add(
          ReceiptItemSnapshot(
            id: nextRow(),
            name: 'Tarjous',
            kind: LineKind.discount,
            cents: -(amount ~/ BigInt.from(5)),
            parentItemId: rowId,
            discountScope: DiscountScope.item,
          ),
        );
      }
      if (item == 4) {
        rows.add(
          ReceiptItemSnapshot(
            id: nextRow(),
            name: 'Pullopantti',
            kind: LineKind.deposit,
            cents: quantity.value * BigInt.from(20),
            parentItemId: rowId,
          ),
        );
      }
    }
    if (visit == 3) {
      rows.add(
        ReceiptItemSnapshot(
          id: nextRow(),
          name: 'Pullonpalautus',
          kind: LineKind.deposit,
          cents: BigInt.from(-160),
        ),
      );
    }
    final receipt = ReceiptSnapshot(
      id: demoDataId(200 + index),
      branch: branch,
      date: date,
      items: rows,
      totalCents: rows.fold(BigInt.zero, (sum, row) => sum + row.cents),
    );
    await repository.saveManual(
      ReviewedReceipt.manual(
        current: receipt,
        expectedHeads: [],
        confirmation: ManualReviewChecks(
          snapshot: receipt,
          expectedHeads: [],
          mutationId: demoDataId(40000 + index),
          branchReviewed: true,
          dateReviewed: true,
          totalReviewed: true,
          reviewedRowIds: rows.map((row) => row.id),
        ).confirm(reviewedAtMs: stamp, appVersion: _version),
      ),
    );
    if (!branches.containsKey(shop)) {
      final saved = (await repository.branches()).singleWhere(
        (entry) => entry.id == branch.id,
      );
      branches[shop] = saved;
      catalogs[shop] = await _catalog(repository, saved, shop, stamp);
    }
  }
}

Future<List<ReceiptProductLink>> _catalog(
  ReceiptRepository repository,
  ReceiptBranch branch,
  int shop,
  BigInt stamp,
) async {
  final links = <ReceiptProductLink>[];
  for (var item = 0; item < _catalogSize; item++) {
    final (name, _, category) = _items[item];
    final key = shop * 100 + item;
    final productId = demoDataId(1000 + key);
    final size = RegExp(r'(\d+) (g|ml|kg|l|kpl)$').firstMatch(name);
    final unit = size?.group(2);
    final product = ProductSnapshot(
      id: productId,
      storeId: branch.id,
      canonicalName: name,
      category: category,
      comparisonKey: name,
      packageValue: size == null ? null : BigInt.parse(size.group(1)!),
      packageScale: size == null
          ? null
          : ['g', 'ml'].contains(unit)
          ? 3
          : 0,
      packageUnit: switch (unit) {
        'g' || 'kg' => QuantityUnit.kg,
        'ml' || 'l' => QuantityUnit.litre,
        'kpl' => QuantityUnit.piece,
        _ => null,
      },
    );
    final saved = await repository.saveProduct(
      ProductDocument(
        product: product,
        storeRevision: branch.revision!,
        expectedHead: null,
        reviewedAtMs: stamp,
        appVersion: _version,
      ),
      mutationId: demoDataId(50000 + key),
    );
    links.add((await repository.readProduct(productId))!.link);
    if (item < 5) {
      await repository.saveAlias(
        ProductAliasDocument(
          alias: ProductAliasSnapshot(
            id: demoDataId(2000 + key),
            storeId: branch.id,
            normalizedName: normalizeReceiptNameV1(name.toUpperCase()),
            productId: productId,
            isActive: true,
          ),
          storeRevision: branch.revision!,
          productRevision: saved.revision,
          expectedHead: null,
          reviewedAtMs: stamp,
          appVersion: _version,
        ),
        mutationId: demoDataId(60000 + key),
      );
    }
  }
  return links;
}
