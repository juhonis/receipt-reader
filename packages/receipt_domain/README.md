# receipt_domain

Pure Dart durable receipt/catalog values, canonical codecs and source-specific
reviewed commands. It also owns spending, category and price-comparison values/rules.
It depends on the parser's exact finance/Helsinki-date rules, without Flutter,
SQLite, native OCR or image integration.

[Receipt review](../../docs/receipt-review.md) explains quick/guided approval;
[manual](../../docs/manual-saving.md), [OCR](../../docs/ocr-saving.md) and
[saved-link](../../docs/saved-product-links.md) references define distinct commands.
The [storage contract](../../docs/local-storage-contract.md) specifies how the
repository revalidates commands, preserves historical assertions and commits events.
Decoded historical documents never authorize a new local mutation.

Run `dart pub get`, `dart analyze` and `dart test` here using Windows-native Dart.
See [testing](../../docs/testing.md) for shared/native checks.
