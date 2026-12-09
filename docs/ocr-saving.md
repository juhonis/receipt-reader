# Reviewed OCR saving and correction

Bundled Android ML Kit and [Windows Tesseract](windows-ocr.md) use the same reviewed
save boundary. [Receipt review](receipt-review.md) describes the everyday UI,
automatic preparation and focused problem queue; this document specifies approval,
correction identity and retention. [Manual receipts](manual-saving.md) keep their
own source policy.

## Approval and save

A straightforward new receipt uses one **Hyväksy ja tallenna** action. The optional
four-part guide does not save, override errors or require a note. Edits rerun
validation without requiring the guide again. Comments on findings, geometry,
relationships and page review are optional; typed decisions and image-backed
approval remain required where applicable. Matching totals alone cannot approve OCR.

Resolve supported source omissions, removed rows, quantity relationships, discount
scopes and actionable geometry. Deposits need a parent or standalone status;
adjustments need a reason. Unsupported conversions/new discount rows remain blocked.
Safe formatting and successfully supported skew correction are informational
[parser diagnostics](parser-foundations.md#validation-and-review), not extra approvals.

The immutable command binds exact content, row/evidence identities, typed decisions,
branch/catalog dependencies and expected heads. Domain validation independently
checks ranges, dates, quantity arithmetic, relationships and reconciliation.
The repository validates again and atomically commits projections and history.
Only commit is success. New receipts also undergo
[duplicate comparison](receipt-review.md#possible-duplicate-receipts).

## OCR corrections

1. Open a saved OCR receipt and choose **Korjaa kuvasta tallennettua kuittia**.
   Confirm that the selected JPEG/PNG will be this receipt's original. No retained
   image/hash exists to verify that automatically.
2. Recognition and supported draft preparation start automatically. This is a fresh
   evidence review: saved names, quantities and relationships are not reconstructed
   from the historical audit. Compare and correct values against the image again.
3. Explicitly map every current row to a saved row or **Uusi rivi**. Position/name
   similarity never selects an identity. A saved row can be assigned once; retained
   rows keep IDs even after reordering, new rows get new IDs, unmatched saved rows
   are removals. Choose product links again; changed identity clears its selection.
4. Resolve supported findings and relationships, choose the branch and review data.
   The final dialog lists row matches and saved rows being removed. Confirm these
   identity changes and current values; cancelling writes nothing.

Saving appends a source-`ocr` revision with the opened receipt head as its expected
base. A fresh fully reviewed image may create a revision even if financial fields
are unchanged, because the evidence review is new. No automatic merge or one-click
revert exists. Manual receipts cannot enter this flow; runtime and repository guards
reject source changes or use of the wrong save API.

Re-parsing changed boundaries opens an independent fresh review with empty approvals
and row matching. Back returns to the previous review. Success returns to refreshed
history with the active filters retained.

## Evidence, identity and retries

The command captures evidence, row mapping and values before final confirmation;
all are checked again afterwards. Decoded historical assertions cannot authorize
another save. Each revision records its own scan's source-row identities and typed
decisions. Retained rows may carry prior durable IDs into the new scan. Removed IDs
stay reserved and cannot be recycled. Current `raw_name` comes from the fresh scan
for source rows; previous names remain in history. Added rows have no raw name.

Changed receipt heads or catalog dependencies reject the entire write and require
fresh review. An uncertain failure freezes the identical command/mutation for retry
or explicit exit to refreshed history, since commit may already have happened.
Committed retries remain valid after reopen/later edits without adding events.

## Retained metadata and compatibility

Current OCR policy 3 records source, app/parser/timezone versions, review time,
expected heads, row/source identities, receipt confirmation, quick/guided method,
finding counts, zero unresolved findings and typed decisions. It does not fabricate
policy-2 row comparisons or four separate section checks. Historical policy-2
assertions and all old canonical bytes remain unchanged. Policy 4 separately supports
[saved product-link changes](saved-product-links.md) without a new financial review.
See [compatibility](local-storage-contract.md#compatibility) for database and formats.

The snapshot retains quantities, posted amounts, necessary original/corrected names,
product/discount/deposit links and adjustment reasons. It retains no image, thumbnail,
full OCR, word geometry, source path/hash or free-text evidence explanation. Structured
assertions cannot reconstruct source or prove OCR accuracy. Temporary pixels are
released on review exit, including cancellation, late picker disposal and uncertain
exit; imported originals remain untouched.

New typed nonfinancial orphan-information dispositions and accepted boundary
decisions require compatible readers even without changing an outer format number.
Keep compatible software for opening/restoring those histories.

## Verification

Follow [test ownership and shared checks](testing.md). Focused widget suites cover
[save](../test/ocr_save_test.dart), [correction](../test/ocr_correction_test.dart) and
[evidence](../test/ocr_evidence_review_test.dart), including absent/stale approval,
row mapping/removal, provenance, immutable retries and narrow layouts. Storage
[OCR saving](../packages/receipt_storage/test/ocr_save_test.dart) and
[receipt approval](../packages/receipt_storage/test/receipt_approval_test.dart) cover
SQL reopen and recovery. The [workspace adapter](../test/workspace_store_test.dart)
checks the active app-to-storage boundary.

Selected native [recognition/save/reopen](../integration_test/ocr_save_test.dart) and
[first-install OCR](../integration_test/ocr_first_install_test.dart) exercise bundled
engines separately from seeded-geometry widget tests. Neither proves broad real-photo
accuracy or clean-machine readiness. Migration checks remain
[separate](migration-recovery.md).
