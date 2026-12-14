# Quick and guided receipt review

The normal Android and Windows OCR workflow uses quick or optional guided review.
The receipt image remains beside the editable form on wide screens and above it
in a collapsible **Alkuperäinen kuitti** section on phones after recognition.
Recognition and parsing still run locally.

On phones, the summary shows the row count, printed total and reconciliation
status before the first outstanding problem. Tap a compact product to expand its
editor. Incomplete rows open automatically. **Tarkista seuraava** jumps to a
remaining problem or field; the bottom action becomes **Hyväksy ja tallenna**
only when the regular save checks pass. The bottom action hides while typing.

## Everyday workflow

1. Import a JPEG/PNG or capture a photo. Recognition starts automatically and
   prepares an editable draft when the layout is supported.
2. Check the suggested branch, choose a stored branch or enter a new branch's
   name/location. There is no extra branch-confirmation checkbox.
3. Compare the displayed data to the original and edit anything incorrect. Field
   errors and the summary highlight missing/invalid fields and mismatched totals.
   Summary links return to the branch, date, total or affected row.
4. Choose **Hyväksy ja tallenna**. For a new receipt this one action approves the
   current branch, date, rows and total and saves them without another modal.

**Automaattiset tarkistukset läpäisty** means the implemented validation found no
remaining blocker. It does not promise OCR accuracy: a wrong product name, omitted
text the engine never recognized, or compensating amount errors can escape these
checks. Every field remains editable even when the totals match.

Recognition shows progress and **Peruuta**. Cancellation leaves the image and
form available; retry starts a new request and ignores the cancelled result.
Branch choices and edits made while recognition runs are preserved. Financial
edits prevent later recognition from replacing the form. Leaving review cancels
the request and releases the route's image; native work may finish shutting down
before a retry can start.

When layout detection abstains, **Aseta rajat käsin** opens explicit manual
boundaries. On phones tap the first product and then a posted price on the
zoomable image. Check the proposed lines, fine-tune with the sliders and preview
before applying. Initial slider positions are examples, not detected boundaries.
After draft preparation, **Tarkista kuitin asettelu** keeps layout inspection
and adjustment available. Original OCR words and image evidence remain accessible.
Recognition failure offers retry or manual entry; it never saves automatically.

The parser can reconnect a detached day or total label to a uniquely adjacent,
overlapping line without modifying OCR words. A complete customer notice can
anchor the product section when the date is unreadable; a valid date is still
required to save. A single clearly priced product can stand alone between a
date and total. On Android a targeted field crop is tried before a full enlarged
read. If no draft is available, a retry can supply alignment from another read
while preserving the original words and checking the observed rows and total.

Automatic price-column detection follows locally aligned amount edges upwards
from the printed total, allowing gentle perspective/curvature drift across a long
receipt. The boundary stays left of complete amounts in the connected column.
Local alignment remains bounded by word height; competing columns and unresolved source
geometry still require review. Financial sums never choose the column or supply
missing digits.

When a local slope estimate alternates between two neighbouring text profiles,
automatic layout can retain a small projection interval (at most one fifth of
the word height). Every possible position must agree on row membership. Larger
oscillations, contradictory slope observations and intervals that could change
row assignments still require geometry review. Original words and boxes remain
unchanged; totals do not guide this correction.

Android OCR rectangles can extend slightly beyond a cropped photo. The adapter
retains the original rectangle and uses its visible intersection for overlays.
Clipped purchase/header/total evidence still needs layout review. A clipped payment
footer after a supported total and footer marker does not reject the entire image.

For supported retail item-block receipts, a conflicting footer-date reread leaves
the date field empty and offers the observed dates as selectable chips. A displayed
total that differs from the card payment gets a separate check showing both values.
The proposed total uses the observed payment; compare both against the image.
Unreadable quantity/rate text still needs correction and acceptance, even when the
posted amount and payment already reconcile.

## Possible duplicate receipts

New OCR drafts and manual entries show a tappable warning as soon as enough
header fields are available, without requiring valid product rows. **Vertaa tietoja**
opens a comparison with the saved receipt(s). Continue reviewing or discard the
unsaved draft. Editing the date, branch or total refreshes the warning. This
preliminary check never replaces a saved receipt. Saving always checks live
history again, even if the preliminary lookup failed or found no matches.

A matching printed calendar date and minute raises a possible-duplicate
warning even if branch, total or seconds differ, so a corrected rescan can replace
a bad earlier reading. If either time is missing, the warning requires the same
day, branch (identity or complete normalized name) and total. Different known
minutes do not match. These are candidates, not proof that two purchases are equal.

The comparison shows the new and saved branch, date/time, total and expandable
item lists. Choose explicitly:

- **Säilytä vanhat ja hylkää uusi** closes the draft without writing anything.
- **Säilytä uusi ja poista tämä vanha** replaces only the selected saved receipt.
- **Säilytä molemmat** saves the new receipt alongside the old one.
- **Palaa muokkaukseen** keeps the draft editable without saving.

With multiple candidates, replacement targets one displayed receipt; other matches
remain untouched. No candidate means no additional dialog. Existing-receipt
corrections skip duplicate review. Lookup failures offer retry/cancel instead of
silently bypassing the check. Leaving during a pending lookup cannot trigger a
later dialog/save.

Replacement saves the approved new document and tombstones the exact reviewed
old revision in one transaction. Failure leaves both operations uncommitted;
uncertain retries reuse both original commands. Stale old data is not deleted.
The old receipt leaves ordinary history/statistics but its audit history remains.
Catalog entries and imported images are not deleted. See [deletion and atomic
replacement](receipt-deletion.md#duplicate-replacement) for the storage contract.

## Review problems one at a time

The normal receipt screen shows one problem at a time, a **Käsitelty n/total**
progress bar and a clear pending/done status. Separate source-word findings on
the same printed line share one review action. Overlap/band warnings no longer
require classifying every already-accounted word again; genuinely unassigned
text still needs an explicit disposition.

- **Ohita — ei ostosrivi** marks the displayed information as explanatory text,
  without adding/removing money or changing purchased rows. Alternatively choose
  **Selittävä teksti**, header metadata or payment/tax information directly.
- **Hyväksy nykyiset tiedot** confirms a valid field or image-backed geometry
  warning. Boundary warnings become acceptable after every cut word has been
  explicitly accounted for. Missing/invalid financial data remains blocked.
- **Muokkaa rivin tietoja**, **Tarkista rivien kohdistus** and **Tarkista kuitin
  asettelu** open the relevant editor. Unclassified content offers **Lisää, liitä
  riviin tai korjaa…** to create, attach or classify its source.

Accepting/classifying advances to the next unfinished problem. **Seuraava** alone
does not resolve anything. Previous/next navigation also lets you inspect completed
items and change their handling. **Jatka tallentamiseen** reaches the final save
action after the queue is complete; classification never saves by itself.

Row-specific problems show the current product name and separately labelled
quantity, price per kg/piece/litre, row amount and calculated amount. A mismatch
also shows calculated amount minus row amount. Calculations use exact decimal
arithmetic and the parser's cent rounding; the entered row amount is never
replaced automatically. The same summary updates while editing quantity/rate
fields or attaching a quantity continuation. Decimal keyboards support editing
these values on phones, and labels/long names wrap at enlarged text sizes.

Tap a displayed name, quantity, unit price or row total to open its focused editor.
Edits remain temporary until **Ota muutokset käyttöön**; cancellation preserves
the previous values and approvals. The editor shows the live calculation and
difference without changing the independently entered row total. Applying a change
reopens affected approvals, while unrelated decisions remain completed. An unchanged
apply leaves approvals intact. Editing never confirms a problem or saves a receipt.

Short source crops fit their content within a bounded viewport and retain zoom.
Where a row is known, the crop includes its product/continuation context. Duplicate
raw text is available under **Alkuperäinen OCR-teksti**, and comments remain optional.

Deposit confirmations name the currently linked product, or explicitly show a
standalone deposit or missing choice. Changing that relationship or the linked
product's name reopens the affected approval; unrelated edits preserve it. This
context adds no new confirmation step. The original source text and receipt crop
remain available for comparison with the current editable values.

Comments are optional for every finding, relationship, row-evidence, geometry and
page review. The quick flow uses the explicit action as confirmation, without a
second comparison checkbox. Optional comments remain temporary and are excluded
from saved receipt data. Completed text classifications survive unrelated edits;
field approvals reopen when their relevant values change, and geometry approvals
reopen after changes to their approved snapshot.

This does not automatically discard unknown content, create balancing amounts or
allow removing a parsed quantity to hide an inconsistency. Original row/source
accounting, valid dates and quantities, arithmetic reconciliation and final receipt
approval remain required. Review progress is temporary state for the current view.

## Toimipiste recommendations

After parsing, header text offers names to review. Exactly one existing branch
whose complete name matches a candidate is selected automatically, with a visible
reminder to check it. Matching trims/collapses whitespace and ignores case; it
preserves diacritics and punctuation and does not use substring or fuzzy matching.
Duplicate names or conflicting header matches require an explicit choice.
For an O/0 ambiguity, Android may reread the pixels and retain a second observed
header spelling. Both readings participate in exact matching; stored names never
provide a replacement character.

Header extraction separates names from explicit inline phone/tax labels and their
separator punctuation. Other metadata and text crossing the item boundary do not
become names. Closely spaced adjacent header lines can supply a combined name.
These are suggestions from OCR, not verified store identities or address lookup.

**Käytä uutena nimenä** explicitly fills a new branch's editable name. Recognition
never creates a stored branch by itself. Manual branch choices/edits take precedence
over later recognition, and correction screens do not automatically select a new
branch. The final save action approves the current branch along with the receipt.

## Product-name and catalog suggestions

Receipt item names are trimmed, whitespace-normalized and uppercased when prepared
or applied, without rewriting the field while typing. Older names display in
uppercase without rewriting historical events or curated catalog identities.
Known complete Finnish words and receipt labels receive bounded diacritic repair;
foreign/unknown accents, financial digits and package sizes are preserved. Original
OCR words remain available. Uncertain catalog-backed corrections are suggestions,
and never select or merge a product automatically.

On a new OCR or manual receipt, an exact active receipt-name alias in the
selected existing branch preselects the linked product and its current revision.
This does not rename the row, change amounts or add a confirmation step. Use
**Valitse tuote** to replace it or **Jätä ilman tuoteliitosta** to unlink.
Unrelated edits keep that choice. Changing the branch, product name or row kind
invalidates the previous match. Corrections and receipts already being confirmed
or saved never receive automatic links. A failed lookup does not block saving.

For a product row, **Ehdota nimeä tai tuotetta** looks in the selected existing
branch's catalog. It offers exact active receipt-name aliases, exact canonical
names and conservative close spellings. Compare the proposal to the product and
package on the receipt; even an exact name does not establish product identity.
Equal-name products remain separate choices. Canonical and similar names alone
never select a product automatically.

- **Käytä nimeä** changes the editable row name and clears an earlier product
  link. The original OCR row name and evidence remain available; prices,
  quantities/rates, date and total stay unchanged.
- **Liitä tuote** selects that product and its reviewed revision without changing
  the row name. Choose the name separately if both changes are wanted.
- Closing the dialog leaves the draft unchanged. Catalog/alias records are never
  created or edited by these suggestions. Final receipt saving still requires
  **Hyväksy ja tallenna**.

The broader suggestion list is read only on request. A product changed since loading
must be reviewed again before selection. A result cannot replace a row whose name,
branch or kind changed, or one removed while the dialog was open. The existing
**Valitse tuote** picker remains available for other products and catalog editing.

The first implementation scans at most 2,000 canonical product names in pages of
200 and shows up to five choices; exact active aliases are checked independently.
Close spelling allows one edit for names with 6–11 letters and two for longer
names, preserving token order, numbers, symbols and short variant/unit tokens.
Separate punctuation/spacing may differ. Names over 256 characters are excluded
from spelling comparison. These limits keep local work bounded; they do not imply
a confidence score, package equivalence or general spelling correction. Without
an appropriate catalog entry, correct the name manually. No image processing,
OCR engine, schema, saved payload or backup format changed.

## Informational cleanup and promotion explanations

Supported decimal-whitespace joining, recognized complete total-label variants
and successful slope correction appear as information without individual approval.
The same applies to a tiny overlap between alphabetic description fragments in a
complete row, and to supported unit notation (`E/KPL`, or a final unit period).
Overlaps involving item quantities, package values or prices remain blocking.
Missing digits, distant fragments, competing totals, quantity mismatches and actual
geometry uncertainty remain blocking. A complete supported leading loyalty notice
is header information and cannot also become a product-name continuation.

A tightly adjacent complete normal-price/campaign pair needs no extra check when
the printed reduction has a minus sign, its arithmetic explains exactly one net
row, and its source/quantity geometry is clear. Original explanation text remains
in the diagnostics and notes; the reduction is never deducted again.
An unsigned campaign amount can share one product-specific check with the normal
price when their magnitudes match that row. Confirmation records both original
explanation decisions, without inventing a negative posted charge. Contradictory
arithmetic, intervening unknown content and competing targets remain explicit.
Price/association edits reopen a manually approved explanation.

## Deposit recommendations

A complete negative `PULLOPANTTI` return with a matching negative piece quantity
and positive unit rate can preselect standalone status. Section headings are not
product names. Incompatible edits clear the automatic choice. A rounded cash refund
remains separate from the posted receipt total; no balancing row is invented.

A supported adjacent beverage/deposit pair now starts with its product relationship
selected and a visible automatic-selection reminder. The user can change it or
choose a standalone deposit. A valid deposit continuation retains its own quantity
and unit rate; it never replaces the drink's price or quantity.

Prefilling requires geometric adjacency without an intervening unknown row,
recognized beverage/container evidence and consistent counts/rates. An explicit
multipack can support the container count without assigning a missing purchased
pack quantity. An intact count such as `4X` still supports a pack when OCR drops
the volume unit, provided the numeric size is immediately followed by a recognized
can/bottle label. Abbreviation boundaries remain intact. The original size/name
is preserved; no volume unit or missing digit is supplied. Damaged, fractional,
multiple or mismatching pack counts remain manual.

With an explicit volume unit, an OCR `O` inside the size does not destroy an intact
pack multiplier: `4XO,25L TLK` still states four cans. The size text is preserved,
and neither its digits nor the purchased pack quantity are inferred. Supported
size text can also omit fractional volume digits (`4X0,L TLK`); the independent
count and explicit volume/container markers must remain intact. Supported
beverage wording includes the bounded OCR form `ENERGIAJUONA`; it still requires
container evidence and consistent independent quantity/rate continuations.

A readable conflicting denomination/container, quantity mismatch, uncertain row
geometry or unsupported beverage wording prevents automatic product linking.
Other refunds and standalone deposits require a choice. Intact continuation
evidence may supply a rate when duplicated label text is damaged; raw text and
financial digits are not rewritten.

Edits revalidate an inferred relationship: supported name corrections retain it;
contradictory fields, changed order or source assignments clear it. Unrelated
edits retain it, and explicit user choices are preserved.
The final receipt approval binds the actual current deposit relationships along
with the other displayed values. Prefilling never saves a receipt. The existing
policy-3 approval, snapshot encoding and SQLite representation remain unchanged;
proposal evidence and selection state are temporary.

## Optional guided review

**Tarkista vaiheittain** opens the four-part image checklist: header, footer,
layout and complete image. All four checks are required to mark the guide complete;
no review note is requested. Completing or closing this dialog never saves.
Closing an incomplete guide leaves quick saving available if validation passes.

The completed guide remains available after edits and reopens with its boxes
checked. It is assistance, not a preapproved saved snapshot. The final save action
always approves the exact current content. A new recognition/layout review starts
with its own guide state. There are no mandatory per-product comparison boxes or
separate date/total checkboxes in the normal OCR save workflow.

## Problems that still require attention

Missing/ambiguous dates, missing branches, malformed amounts, mismatched totals,
invalid quantities/rates and nonnegative discount rows block saving. Supported
parser findings, source omissions/removals and uncertain relationships still need
explicit resolution; unsupported cases remain blocked. Deposits require a valid
product relationship or standalone status; adjustments require a meaningful reason.
Issue-specific evidence decisions are retained; the optional checklist does not
resolve them or bypass validation. Ordinary parser notes remain informational.

OCR corrections use the same quick/guided review. They additionally require
explicit matching to saved row identities and a final review of retained/new/
removed identities. The existing-image selection confirmation remains necessary
because the app does not retain receipt images or source-image hashes.

## Recorded approval and migration

New OCR commands use review policy **3**, source `ocr`. They record a receipt-level
confirmation and method (`quick` or `guided`), along with existing structured
finding decisions and original row identities. They do not claim that individual
rows or all four image sections were checked separately. Policy **2** detailed
reviews and manual policy **1** remain readable with unchanged canonical bytes.
The separate no-save diagnostic prototype retains its detailed review controls.

Final approval binds the exact receipt values, row/evidence identities, branch,
relationships and expected revision heads. Edits after command preparation reject
the stale command. An uncertain write retries that identical immutable command.
Neither automatic readiness nor a historical decoded review authorizes a save.

Current database and policy compatibility is in the
[storage contract](local-storage-contract.md#compatibility). Migration preserves
historical assertions and event bytes; it never invents a new review. Unsupported
versions fail without resetting data.

Images, OCR dumps, geometry and free-text evidence notes are not retained. Imported
original files remain untouched. See [OCR saving](ocr-saving.md) and the
[storage contract](local-storage-contract.md) for the persistence boundary.

## Verification

Follow [test ownership and shared checks](testing.md). Focused widget suites include
[review](../test/review_page_test.dart),
[sequential problems](../test/sequential_problem_review_test.dart),
[promotions](../test/promotion_review_test.dart),
[deposits](../test/deposit_review_test.dart),
[duplicate choices](../test/duplicate_receipt_review_test.dart) and
[value editing](../test/review_value_editor_test.dart). Parser/storage suites own
financial and approval/recovery matrices, with real app-adapter checks in
[workspace integration](../test/workspace_store_test.dart). Native
[recognition/save](../integration_test/ocr_save_test.dart) and
[duplicate replacement](../integration_test/duplicate_receipt_review_test.dart)
retain selected complete workflows. They do not establish broad photo accuracy or
physical-phone acceptance of the exact artifact; use [phone testing](phone-testing.md).
