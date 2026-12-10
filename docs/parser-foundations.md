# Receipt parser and OCR contract

`packages/receipt_parser` is pure Dart, without Flutter, native OCR, database or
network dependencies. Native adapters supply geometry; the app uses shared draft,
financial/date and live evidence rules in the [review/save flow](ocr-saving.md).
The pinned `timezone` 0.11.2 supplies bundled IANA 2026e rules through its local
database, not loading APIs. Committed fixtures are invented; private capture
replay and independent photo references remain ignored.

## Normalized OCR geometry contract

`OcrPage.fromJson` reads version 1:

```text
schemaVersion: 1
image: { width, height, orientation: "upright" }
blocks: [
  { text, box, lines: [
    { text, box, words: [ { text, box, corners } ] }
  ] }
]
```

A box is `{left, top, right, bottom}` in pixels of the supplied upright image:
origin top-left, x rightward, y downward, half-open bounds with finite coordinates
and `0 <= left < right <= width`, `0 <= top < bottom <= height`. Do not mix 0..1
coordinates or boxes from differently prepared variants.

Adapters may supply four clockwise native corner points from top-left, or null
when unavailable. ML Kit can supply native word corners; Tesseract TSV provides
axis-aligned boxes and unioned line/block rectangles, not invented quadrilaterals.
The parser consumes original word text/boxes. Blocks/lines are engine groupings,
not canonical rows or guaranteed reading order; native lines supply only geometric
slope evidence. Confidence values cannot establish financial accuracy/identity.

Development exports can additionally record engine/adapter versions, elapsed time,
anonymous sample ID, raw text, prepared-input SHA-256 and model/configuration hashes.
These are harness provenance, not required parser fields or production storage.
Preprocessing captures identify actual variant pixels and record source dimensions
and forward/inverse transforms. Map all four box corners for source overlays.
Private replay captures retain `baselineSlope` and optional local `lineSlopes`;
older flat captures cannot prove local-correction results. See
[capture comparison](testing.md#explicit-local-capture-comparison).

## Numeric rules

- Posted EUR amounts are signed integer cents. Parsing requires exactly two
  decimal digits, accepts comma or point and Unicode minus, and trims surrounding
  Unicode whitespace. It does not guess missing digits or replace OCR letters.
- Quantities carry an integer value, decimal scale, and explicit unit. Missing
  quantity remains null, rather than becoming one. Unit rates use millionths of
  EUR per unit. A returned product may have a negative quantity and amount.
- Arithmetic uses `BigInt` so intermediate multiplication cannot overflow.
  Domain codecs and repository range checks enforce serialization/storage bounds;
  parser values alone are not directly JSON/SQLite-ready.
- Quantity times rate is rounded once to cents, halfway away from zero. The
  result is a separate check; the printed amount is never overwritten.
- Every financial row contributes its signed cents once. Reconciliation is
  exact, with difference defined as row sum minus printed total. A missing or
  ambiguous total cannot reconcile. No tolerance or inferred adjustment exists.

## Geometry and supported layouts

`ReceiptBands` supplies shared row reconstruction for parsing/layout. It projects
word centers using supported slope evidence, groups within 45% of the smaller word
height and orders words left-to-right. Original words/boxes stay unchanged.

The Android adapter can intersect a native rectangle with the decoded image when
it crosses an edge. It retains the original coordinates in `OcrWord.sourceBox`;
nonfinite, reversed, empty and wholly outside rectangles still fail. Intersected
lines do not supply slope observations. Clipped header, purchase or total evidence
blocks automatic layout and remains an image-edge finding in manual parsing.
Only footer evidence after a unique readable total and a recognized footer marker
can be excluded from those findings. Strict v1 decoding remains the default for
other callers; flat private captures retain optional `sourceBox` coordinates.

Global slope estimates need native-line endpoint spans above 10% of image width,
absolute slope at most 0.15, at least five estimates and median absolute deviation
at most 0.025; otherwise global slope is zero. Valid nonoverlapping, locally linear
native lines also provide temporary local observations. At least three distinct
nearby baselines support a local median profile; sparse observations use global
fallback. Contradictory/unstable profiles retain geometric uncertainty.

A small alternating local profile can retain a projection interval no wider than
one fifth of word height. Every possible position must agree on row membership;
larger oscillations or competing memberships remain findings. This supports bounded
local curvature, not arbitrary perspective/fold correction. Exact thresholds and
regressions live in [geometry](../packages/receipt_parser/lib/src/geometry.dart).

### Conservative layout proposals

For receipts with a header date, `proposeLayout` requires a unique whole-label total
before recognized footer markers, one amount to its right on the baseline, a unique
reconstructed header date and at least two earlier posted amounts in a connected
column. It follows right edges upward from the total; neighboring steps are
bounded by the smaller amount height,
allowing gentle cumulative drift across a long receipt. Competing columns or
ambiguous baseline grouping cause abstention; amounts/sums never select a layout.

`recoverReceiptAlignment` can recover a failed layout or incomplete draft when native
text-line slopes miss the offset between description and price columns. It requires
a unique date/total, at least four geometrically unique row pairs, wide horizontal
spans, consistent local slopes and complete source coverage. Clipped header,
purchase or total evidence, competing partners and unresolved geometry abstain;
the anchored-footer exception above still applies. Original word identities and
boxes survive, already readable rows remain intact, and a mismatching sum remains
mismatching.

The item section starts after the complete date baseline so unpriced preceding
material is not discarded. The price boundary lies left of complete aligned amounts,
including the total. A complete supported `PANTTI` denomination is descriptive unit
price evidence, not a second posted-charge column. Unknown/damaged labels do not
receive a general numeric-column exemption. Failed proposals return explicit issues
and null boundaries. The app prepares usable drafts automatically; manual boundaries
are an explicit fallback and remain editable in [review](receipt-review.md).

The closed complete deposit label also accepts the OCR spelling `PAMTI`, with an
intact denomination, currency and container. A total label can have one duplicated
final diacritic glyph. These structural recognizers preserve the original text;
competing totals/columns still abstain and no financial digits are substituted.
The container's final `I` can read as `!` in a complete denomination label. The
complete bonus footer phrase also tolerates `5ONUSTA` and a doubled adjacent A
glyph; a bare damaged label never classifies unknown text as footer.

Layout/parsing share monetary-token joining. Nearby `1,` + `25`, `1` + `,25` or
`1` + `,` + `25` can form one field, but noncurrency gaps cannot exceed the smaller
adjacent word height and separate digit runs cannot be fused into a new number.
Signs stay with their amount. A final euro suffix can have a wider gap without
moving numeric alignment. Temporary joined boxes never replace source words.

### Supported rows, sections and proposals

- Product names and posted amounts on a shared visual baseline, even across engine
  blocks. Duplicate products remain separate rows. Wrapped/unpriced descriptions,
  malformed prices, orphan quantities and unsupported syntax remain reviewable.
- `PANTTI` charges/returns and explicit `ALE`/`ALENNUS` financial discounts.
- An immediately following complete quantity/rate line, such as `0,250 kg 2,00 €/kg`
  or `3 kpl × 1,00 €/kpl`, attaches only to the preceding eligible product/deposit,
  never across an intervening row. Deposit arithmetic is independent of its product.
  Package text does not become purchased quantity; split independent visual lines
  are not generally joined into quantity evidence.
  Within this complete grammar only, `E/unit` and a final unit period are supported
  structural notation with a cleanup diagnostic. Currency letters never repair
  quantity/rate digits, and mismatching multiplication still requires review.
- A unique pre-footer `YHTEENSÄ` total, supported whole-label diacritic variants and
  explicit colon/EUR annotations. Competing totals remain ambiguous even if one
  reconciles. Payment/VAT/bonus/member boundaries exclude their money from purchases.
- Adjacent wrapped-name proposals retain original notes and require an explicit
  choice. Numeric/rate-like text, explanations, large gaps and interrupted lines do
  not qualify. A missing price can resemble wrapping, so this is not silent joining.
- Leading `ASIAKASOMISTAJAN EDUT ON HUOMIOITU` boilerplate after the date can be
  classified as header, including the bounded `HUOMIO[I1L]TU` confusion. Unknown,
  added-price, interrupted or in-table content stays reviewable; classified header
  text cannot also become a wrapped-product proposal.
- With a unique total and known payment/VAT boundary, geometry wholly inside the
  anchored footer does not create product warnings. Mixed/cut/product/date/total
  geometry remains reviewable; missing/competing anchors retain conservative checks.

Header name candidates retain original word identities wholly above the item
boundary. Phone/tax metadata interrupts joining; nearby aligned name lines can form
a candidate. Existing branch matching is an app responsibility, never a financial
or product-identity inference.
An actual pixel reread can add an O/0 letter alternative in the same header region.
The original reading stays available; conflicting exact stored matches abstain.

`proposeDepositParents` supplies transient source-backed adjacent beverage/container
proposals; supported continuation/pack evidence can prefill a parent without
inventing purchased quantity or numeric package text. Relationships remain editable
and revalidated. See [deposit review](receipt-review.md#deposit-recommendations).
`NORM.`/`NORMAALIHINTA`/`KAMPANJA` explanations are nonfinancial evidence. A uniquely
supported, tightly adjacent signed normal/campaign pair is accounted for as
diagnostic source evidence when its arithmetic exactly explains the preceding net
row and no affected source is uncertain. An unsigned campaign magnitude may share
one explicit contextual check with its normal price; it is never auto-approved or
converted into a negative posted charge. No reduction is deducted twice.

## Bounded recovery and retail item blocks

### Android rereads

After alignment recovery, Android can make at most three additional readings of
the same pixels at 2x scale: the full image, an optional unresolved-field crop,
then an optional horizontal text crop. Each variant is checked against the
[import pixel/side limits](image-import.md#limits-and-lifetime) independently; an
oversized full-image variant does not prevent a smaller eligible crop. Retry
coordinates are mapped back to the original preview. Reads stay in memory, stop
when eligible source work is resolved, and cancellation waits for native completion.

Quantity/notice recovery must reduce unresolved source work while preserving
posted amounts, row kinds/positions, known quantities/rates, deposit proposals,
the total and printed date/time. Only unresolved bands adopt new observations;
readable words keep their original identities. Unknown product text and price
explanations must remain accounted for or unresolved. Clocks may become more
precise only from observed evidence.

A newly observed decimal separator may fill an invalid posted price only when all
original digits/signs agree. Only that invalid price region is replaced; readable
names and other financial fields remain intact. Header alternatives follow the
candidate rules above; conflicting retail dates follow the profile below. Failed
or unsafe retries retain the existing recognition. Neither receipt sums, expected
annotations nor stored names supply missing observations.

### Retail item blocks

A separate structural profile supports SKU/name blocks followed by quantity,
`@`, unit price and posted charge, an item-count marker, displayed total, card
payment and footer date. It does not match store names or expected amounts.
A complete parenthesized campaign-saving note is explanatory and is not deducted
again. Unknown body text remains uncovered. Fused quantity/rate digits remain
unresolved until a literal reread or an image-backed correction supplies them.

The observed card payment supplies the proposed editable total. If the displayed
sum differs or is unreadable, a total check retains both observations and requires
explicit acceptance of the payment amount. This never creates a rounding row.
The profile requires a second observed footer date: conflicting readings leave
the date empty and offer the observed alternatives for explicit selection.
These observations are transient; the existing saved metadata policy is unchanged.

## Printed dates and Helsinki time

`draft.date` is independent of financial reconciliation. `parseReceiptDate`
also supports direct parsing of a printed date string. Accepted syntax is
`d.m.yyyy`, optionally followed by `HH:mm` or `HH:mm:ss`; spaces around date
dots are allowed. Calendar values and times are checked without normalization.
Two-digit years, OCR letter substitutions, and years outside 1970..2099 are
rejected rather than guessed. Dot-separated clocks and times on a separate
baseline are not joined by generic string discovery. The parser can associate
one complete clock token with a date when their boxes overlap vertically and the
clock is directly to the right within two word heights. Other words between them,
clipped evidence, distant clocks or competing clock candidates prevent selection.
Invalid clocks and Helsinki transition ambiguity retain their existing states.

The stored candidate preserves printed year/month/day, nullable clock fields,
day/minute/second precision, and `Europe/Helsinki`. Date-only candidates have
no UTC instant. Header candidates are found only on reconstructed baselines
wholly above `itemTop`. Footer/payment timestamps never provide a fallback in
the header-date profile; the separate retail profile above uses its structurally
located footer date. Multiple candidates remain ambiguous; malformed recognized
candidates are invalid. Missing or unrecognized syntax produces a missing date
for review.

Timed candidates round-trip possible UTC offsets through the bundled IANA
rules. A spring clock gap is `nonexistent`; an autumn repeated hour is
`ambiguous`, with both possible UTC instants retained and neither selected.
Only a unique valid timed candidate exposes `utcInstant`. This does not depend
on the Windows/Android timezone setting.

Timezone lookup refuses years at or beyond the database's final explicit
Helsinki transition year, returning `unsupportedTimezone` while preserving
the printed fields. This conservative complete-year boundary avoids silently
extending the final fixed offset indefinitely. Date-only validation does not
need timezone transitions. Future rule changes require a reviewed timezone
dependency update and rerunning the transition tests.

## Validation and review

Drafts expose separate arithmetic state, actionable `issues`/`findings`, and
informational `diagnostics`. Supported decimal whitespace joining, complete total
label variants and successfully supported skew adjustment are diagnostics, not
individual approvals. OCR en/em dash sign normalization remains reviewable.
Missing/invalid digits, distant fragments, competing totals, quantity mismatches,
unassigned source and actual geometric ambiguity remain actionable. Manual amount
parsing stays strict; letters never supply financial digits.

Proposed/editable receipt names trim, collapse whitespace and uppercase separately
from versioned lowercase alias keys. Bounded complete-word Finnish glyph repair is
implemented in [receipt_name.dart](../packages/receipt_parser/lib/src/receipt_name.dart).
It preserves source words, foreign names, numbers/package tokens and user choices;
this is neither a global accent conversion nor automatic product matching.

`ReceiptParseContext` retains the source page/chosen boundaries.
`ReceiptEvidenceCoverage` inventories original source assignments and omissions;
structural coverage is not proof of correct classification or human review.
`reviewFindingsForDraft` adds independent unassigned-source tasks without mutating
the parser result. Streamlined presentation groups related words while retaining
every original identity and decision. Resolving unrelated geometry cannot clear
an omitted financial source.

The live `OcrEvidenceAudit` checks original evidence, current rows/relationships,
source dispositions and snapshot-bound approval independently of financial
reconciliation. It rejects stale targets, missing context, unsupported decisions,
unaccounted deletions and silently discarded quantities. Normal review can accept
supported boundary/overlap/band uncertainty once source and financial prerequisites
are accounted for; comments are optional. The no-save diagnostic prototype retains
its detailed row/page workflow. A ready audit and complete `ReviewValidation` are
inputs to the [source-specific domain command](ocr-saving.md), not save authority
on their own. Persistence validation and correction are implemented in that layer.

## Verification and limits

Use [testing](testing.md) and the [Finnish synthetic corpus](finnish-ocr-corpus.md).
Parser regressions cover exact finance/dates, split fields, footer exclusion,
changing/oscillating slopes, drifting columns, deposits/promotion evidence,
source omissions and stale approvals. Native-engine tests exercise normalized
adapter output separately from synthetic parser tests. One reconciled receipt is
not a general recognition-quality result. Arbitrary multi-column/folded/incomplete
captures, complex offers and unsupported units still need correction or abstention.
