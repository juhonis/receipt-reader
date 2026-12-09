# Finnish OCR regression corpus

The corpus uses invented Finnish receipts to exercise parsing, evidence review
and native OCR. Current expected findings and diagnostics live in the parser/app
suites. Bounded decimal-whitespace recovery, recognized complete total-label
variants and successful slope correction are informational; actual geometry
uncertainty, inferred dash signs, missing digits, conflicting totals and quantity
mismatches still require review.

## Scope and provenance

[finnish_receipts.dart](../packages/receipt_parser/test/fixtures/finnish_receipts.dart)
contains hand-annotated source text, signed cents, quantities, rates, findings and
unsupported outcomes. No receipt photographs, private OCR exports or ignored
`localreceipts/` files supply these fixtures.

The parser suite replays every annotated receipt once; focused parser/geometry
regressions separately check word-order independence instead of doubling the corpus.
It checks ordered rows (including duplicates), amounts, kinds, quantities, rounding, totals,
exact finding scopes, source coverage, layout proposals and evidence readiness.
Matching sums never approve a receipt. Branch identity, deposit relationships and
final human approval remain separate prerequisites.

Coverage includes euro suffixes, annotated totals, card/cash/VAT boundaries,
weighed/counted multiplication, negative returns, deposit charges/refunds, posted
discounts and price explanations. Cases also exercise ambiguous wrapping,
missing/corrupt prices, orphan quantities, quantity mismatches, competing totals,
decimal whitespace, independent digit runs, unknown footer text, unsupported
package units/currencies and an ambiguous Helsinki autumn clock time.

## Supported notation and review gates

- Posted amounts may end in `€` or `EUR`. A final standalone currency token may
  have a wider gap; this never permits joining independent numeric runs.
- Exact total labels may have a colon/euro annotation, including `YHTEENSÄ:`,
  `YHTEENSÄ EUR` and `YHTEENSÄ (EUR)`. Recognized complete diacritic aliases
  are informational. Parser/layout share payment, VAT and footer vocabulary.
- Quantity/rate lines accept optional `x` or `×`, explicit matching `kg`, `kpl`
  or `l` units, and Unicode minus on returned quantities. Attachment is only to
  the immediately preceding product/deposit. Printed cents remain authoritative;
  quantity arithmetic is an independent check.
- A leading OCR en/em dash can propose a negative amount, retaining
  `normalizedOcrAmount` as a review finding on the original evidence.
- Decimal-adjacent whitespace in a complete quantity/rate line can be recovered
  as an informational diagnostic. Separate word fragments must be no farther
  apart than the smaller word height. Independent numeric runs and distant
  decimal fragments remain unparsed and blocked for review.

Strict manual `parseCents`/`parseFixed` grammar is unchanged. The shared app
prepares uppercase receipt names with bounded Finnish glyph repair while
preserving original OCR words. Catalog identities and package digits are not
rewritten. Missing digits, unknown units, foreign currencies, competing totals
and financial adjustments are not guessed.

[finnish_receipt_review_test.dart](../test/finnish_receipt_review_test.dart)
checks exact typed saving through policy-3 quick review and blocks unresolved
quantity mismatches, footer evidence, discounts and inferred dash signs even
when totals match. Deposits require valid parent/standalone metadata approved
with the receipt; supported parent relationships can be prefilled.

## Native checks and captured inputs

[finnish_ocr_corpus_test.dart](../integration_test/finnish_ocr_corpus_test.dart)
renders source fixtures to in-memory PNGs, runs the native engine, and checks
names, signed cents, quantities/rates/units, date, total, coverage and unchanged
source bytes. Platform monospace fonts produce platform-rendered versions of
the source, not identical Windows/Android pixels. This is recognition/parser
coverage; native saving for every corpus case is not implied.

| Case | Expected financial result | Captured-input behavior under current policy |
| --- | --- | --- |
| Repeated euro-priced products | MAITO 1.29 twice + LEIPÄ 2.49 = 5.07 | Both engines parse without findings |
| Weighed purchase | 0.750 kg × 1.89 = 1.42; total 2.81 | Both engines parse without findings |
| Weighed return | −0.500 kg × 2.00 = −1.00; total 1.40 | Tesseract's inferred dash remains a finding; ML Kit's bounded split decimal is informational |

The retained November 22 captures exposed a wider currency-symbol gap, a Windows
minus read as `—1,00`, and Android's rate split into `2,` and `00`. At capture
time both normalizations required review. Under current policy only the inferred
dash sign remains a blocking finding; bounded decimal recovery is recorded in
diagnostics and does not itself prevent quick review. Expected financial values
were not changed to fit engine output. These captures record specific engine
runs, not guaranteed outputs for future fonts/builds.

[native_tesseract.json](../packages/receipt_parser/test/fixtures/native_tesseract.json)
and [native_mlkit.json](../packages/receipt_parser/test/fixtures/native_mlkit.json)
contain only invented words, geometry, backend and source PNG hashes, without
parser-generated expected financial results.
[native_finnish_corpus_test.dart](../packages/receipt_parser/test/native_finnish_corpus_test.dart)
compares them with hand annotations, checks current finding scopes, rejects a
deliberately widened decimal gap and preserves strict manual parsing. Its replay
also checks automatic layout. The live native corpus harness uses explicit
fixture boundaries; it is not an end-to-end automatic-preparation/save test.
`SYNTHETIC_CORPUS` logging is limited to these invented inputs.

## Reproduction and limits

Use the [Windows toolchain](windows-development.md). Run parser checks from their
package and app/native checks from the repository root:

```powershell
Push-Location packages/receipt_parser
dart analyze
dart test
Pop-Location
flutter analyze
flutter test
flutter test integration_test/finnish_ocr_corpus_test.dart -d windows
flutter test integration_test/finnish_ocr_corpus_test.dart -d emulator-5554 --no-uninstall
```

Record the emulator's airplane setting, test offline, then restore it. Follow
[testing](testing.md#restore-normal-entry-points-after-integration-tests) to rebuild
normal entry points and upgrade-install Android without uninstalling/clearing
data. See [Windows OCR](windows-ocr.md) for bundle preparation/packaging.

This corpus does not establish accuracy on real photographs, lighting, folds,
perspective, long/incomplete receipts, arbitrary store formats or other devices.
Unsupported units, complex offers and ambiguous source material remain review
work. A unique matching saved branch can be selected automatically, but its
identity still needs user verification. Representative photo evaluation must
remain local or use explicitly anonymized inputs. Apply the separate
[release acceptance procedures](releases.md) to actual distributed artifacts.
