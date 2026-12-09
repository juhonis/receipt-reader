# receipt_parser

Pure Dart geometry-aware receipt parsing, exact financial/date validation and live
OCR evidence review. Native recognition and durable persistence live outside this
package. Broader photograph coverage remains open; arithmetic agreement cannot
establish transcription accuracy or permission to save.

Read [the OCR contract, supported layouts and limits](../../docs/parser-foundations.md).
Construct `OcrPage.fromJson`, obtain boundaries from `proposeLayout` or explicit
pixel hints, then call `parseReceipt`. Inspect `draft.totals`, actionable
`draft.issues`/`findings`, informational `draft.diagnostics`, independent `draft.date`
and name/relationship proposals. Bundled Helsinki rules work offline.

Run `dart pub get`, `dart analyze` and `dart test` here using Windows-native Dart.
See [testing](../../docs/testing.md) for private opt-in capture comparison and native
adapter checks.
