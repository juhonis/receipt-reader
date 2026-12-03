# Project plan

Updated December 3, 2026. The immediate goal is a dependable personal-use alpha
on a real Android phone and Windows, distributed through versioned GitHub Releases.
[Documentation index](README.md) · [Architecture](architecture.md) · [Release plan](releases.md)

## Product scope

- One native Flutter app for Android and Windows, Finnish UI and EUR receipts.
- Import, offline OCR, review, storage, history and analytics remain usable offline.
- Seuranta is the main tab: week/month/year/custom ranges, branch filter, net
  spending versus the previous period, then graph-led breakdowns. Kuitit manages data.
- Review highlights detected problems; arithmetic agreement is not an accuracy
  guarantee. Saving requires reconciled amounts and an explicit user approval.
- Products remain branch-owned. Explicit equivalent-product groups support
  cross-store price comparison; category edits regroup earlier linked purchases.
- Password-protected backups remain essential. Manual local two-device sync is implemented in development
  and remains separate from software updates.
- GitHub distributes source and binaries, never receipt data or signing secrets.
  Making source public and publishing builds are separate actions.

## Current baseline

Implemented: JPEG/PNG import and bundled OCR on both platforms; Android in-app,
memory-only camera capture; reviewed receipt save/edit/delete and duplicate
comparison/atomic replacement; catalog and links;
receipt and product text search;
dashboard, categories, price histories and
cross-store comparisons; encrypted backup/recovery. See the [feature references](README.md#technical-reference).

The sync engine retains concurrent versions and provides explicit conflict review.
Manual pinned-HTTPS LAN exchange, QR/manual pairing, protected credentials and
revocation are implemented. Initial adoption uses a reviewed encrypted backup;
[PC/phone Wi-Fi acceptance](lan-sync.md) remains before release.

Current persistence: SQLite schema 10, product payload 3, inner backup up to 7
(selected from retained history), encrypted envelope 1. Supported older datasets
migrate forward; older apps cannot necessarily read newer databases or backups.
The [conflict contract](sync-conflicts.md) documents the latest format change.

The Windows development ZIP has a successful reported offline laptop save/reopen/
folder-move test. Broader photograph, privacy, native-picker and clean-machine checks
remain open. Native backup/image picker checks now pass on both platforms. Android
release builds require the permanent key. Versioned APK/ZIP and CI/draft workflows
are implemented. Alpha.5 passed all hosted jobs and created its draft; the owner
installed it on the OnePlus. Detailed phone acceptance and retained-data upgrades
remain open. Alpha.6 camera capture worked on the OnePlus, but release OCR startup
failed. Alpha.7 preserves ML Kit's reflected constructors and fixes failed-startup
cleanup. All three supplied private samples now recognize in an optimized offline
emulator probe. The owner now reports working camera capture on the OnePlus;
recognition quality and broader phone acceptance remain open. Manual sync now has its own toolbar entry; update checking remains deferred.

## Immediate priority: local PC/phone sync

The owner approved starting local two-device sync while release tags remain
deferred. Build it in reviewable stages:

1. **Implemented:** bounded incremental export/apply, prefix-checked cursors,
   atomic retries, dependency validation and explicit conflict detection. Native
   temporary databases exercise the same SQLite replay path as backup recovery.
   See the [core contract](architecture.md#implemented-storage-only-core-november-29-2026).
2. **Implemented:** durable conflict projections, retained candidates, explicit
   receipt/product/alias choices, analytics exclusions, and encrypted backup recovery
   of unresolved/resolved histories. Concurrent resolutions reopen for review.
3. **Implemented:** pinned HTTPS LAN transport, explicit PC reception, phone-initiated
   push/pull, QR/manual pairing, OS-protected credentials and revocation. Initial
   dataset choice uses reviewed encrypted-backup restore. The manual status screen
   binds every operation to the queued active dataset. Permission/disclosure and
   dependency notices are updated; real PC/phone Wi-Fi acceptance remains.

Valid competing events commit and advance acknowledgement cursors together.
Unresolved receipts and receipts blocked by catalog conflicts stay out of totals,
with notices linking to a one-at-a-time review screen. Malformed batches still
roll back completely. The [manual LAN flow](lan-sync.md) now exchanges these events between paired devices.

## Everyday phone use, duplicate protection and search

The owner now reports a consistent phone workflow for testing and adding receipts.
Possible-duplicate protection is implemented for new OCR/manual saves: compare
matching date/time candidates, explicitly keep old/new/both, and replace a selected
old receipt atomically. Verify these choices on the phone while everyday use
continues. See [duplicate review](receipt-review.md#possible-duplicate-receipts).

Receipt history now searches saved branch/item text alongside existing filters.
Product catalog and receipt product selection search canonical names and active
aliases within the selected branch. Matching runs before pagination; Unicode case,
partial words and explicit clear controls work offline. Validate search on the
phone while further development continues; the next release tags remain deferred.
See [receipt search](history-filters.md#text-search) and [product search](product-catalog.md#identity-and-matching-rules).

Phone feedback reports that important fields are recognized but false positives,
mandatory comments and unclear completion state make review too slow. The review
now uses a grouped, one-at-a-time queue with direct ignore/category/accept actions,
optional comments and retained progress for unaffected decisions. Broader receipt
coverage and formal recovery/upgrade acceptance remain open.

A confirmed private receipt now produces automatic boundaries, correct amounts,
date/time, total and both quantity lines in the optimized Android pipeline.
Header names support branch recommendations and exact existing-name matches.
Raw product-name errors remain; existing catalog names can now supply explicit
review suggestions.
Detailed evidence and the confirmed reference stay in the Git-ignored
`localreceipts/` folder; do not copy private data into public fixtures.

1. Completed the first slice: layout and parsing share geometry-aware joining for
   split amounts, preserving printed signs and original evidence. Invented
   regressions cover multiline products, wrapped names, unit-price continuation
   lines, weighed items, interrupted attachment and quantity mismatches. The
   confirmed private image now produces automatic boundaries and correct financial
   fields in an optimized emulator run. This does not remove its text errors or
   header/footer review findings, and does not establish general OCR accuracy.
2. Completed section-aware findings: exact leading header notices and geometry
   wholly within an anchored payment/footer region no longer create product
   warnings. Unknown/unpriced text, date/total/product geometry, section cuts and
   boxes extending into the total remain reviewable. Final approval is unchanged.
3. Completed Toimipiste recommendations from header text, with automatic selection
   of a unique normalized-name match among existing branches. Duplicate/conflicting
   matches remain user-selectable. New names need an explicit action, user choices
   take precedence and saving still requires approval. See [review](receipt-review.md).
4. Completed reviewable product-name/catalog suggestions from the selected
   branch: exact aliases/names and conservative spelling alternatives. Name and
   product-link actions are explicit, preserve OCR evidence and financial fields,
   and never create aliases or merge products. Unknown names still need manual
   correction. See [review behavior and limits](receipt-review.md#product-name-and-catalog-suggestions).

Validate each field against confirmed references, repeat on both native platforms
for shared-parser changes, and test fresh photos on the OnePlus. One successful
receipt or a reconciled total is not a general OCR accuracy result. The recognition
workstream below addresses the next observed failures. Duplicate handling on the
OnePlus and the existing phone/release acceptance checks remain open.

## Planned recognition improvements: layout, deposits and review effort

Implementation started December 3, 2026; uncompleted slices below remain planned. A second
visually confirmed private receipt fails automatic layout on both native engines.
Its Android OCR contains the financial digits, but inline deposit denominations
trigger an additional-column rejection and changing local text slopes detach
several prices from descriptions. Deposit quantities and product-parent choices
also require manual work. Windows additionally loses some digits at recognition.
Detailed source readings and captures remain in ignored local storage.

The target flow is import/capture, automatic recognition and draft preparation,
resolve genuine uncertainties, then one explicit save approval. Keep separate
deposit rows and their product links: receipt spending includes deposits once;
product-price comparisons exclude them. Use the existing storage representation
unless implementation uncovers a specific missing contract.

Deliver the following slices in order, with independent regression checks and a
private-reference comparison after each relevant parser change.

### 1. Repeatable comparison and regression cases

Implemented the explicit capture-replay comparator and independent field checks;
see [local comparison](testing.md#explicit-local-capture-comparison). Its invented
regressions distinguish inline-deposit denominations from unsupported columns and verify that matching
totals/manual boundaries cannot conceal missing quantities, names or links.
Geometric and relationship regression cases accompany their implementation slices.

- Make the private comparison helpers reusable with explicit input, engine,
  capture/replay mode and output arguments. Keep visual expected readings
  independent of application output and retain immutable baseline captures.
- Report automatic-layout success, ordered rows/kinds/amounts, quantities/rates,
  deposit links, date/time, branch matching and product-text differences
  separately. A failed automatic layout is a failure, even if a diagnostic with
  manual boundaries works.
- Add invented public fixtures for inline deposit unit amounts, changing local
  slope, split decimals, multiple drink/deposit pairs, multipacks, refunds and
  interrupted/ambiguous associations. Preserve private data outside source.
- Measure review effort as corrections and relationship/layout selections needed;
  record avoidable confirmations separately. Finding counts and matching totals
  are not accuracy or user-effort scores.

**Exit:** current failures reproduce deterministically; the other confirmed
receipt remains a regression reference; no database or reference is altered.

### 2. Shared row geometry and semantic layout detection

Implemented shared band reconstruction, bounded local slope observations from
validated native-line geometry, and the complete deposit-label denomination
exception. Invented regressions cover changing slopes, source/order preservation,
missing prices, sparse/conflicting observations and unsupported additional
columns. Private captured native-geometry replay recovers all annotated financial
rows on the failing receipt and retains the earlier confirmed receipt's amounts;
fresh native verification accompanies this slice. This is limited local geometry
support; broader perspective, raw text and missing native OCR digits remain open.

Primary code: `packages/receipt_parser/lib/src/geometry.dart`,
`amount_geometry.dart`, `layout_detection.dart` and `parser.dart`.

- Introduce one shared row-reconstruction result for layout and parsing. Keep
  original word identities/boxes and uncertainty; avoid separate grouping rules
  that disagree about the same source.
- Form valid nearby monetary-token groups before associating prices with names.
  Support bounded local slope variation using neighboring geometric evidence.
  Require a unique supported association and consistent row ordering; do not
  enlarge tolerances globally or rely on native OCR line order alone.
- Recognize the role of a denomination within a complete deposit label so it
  does not masquerade as another posted-price column. Reuse this interpretation
  when reading the financial row. Preserve genuine multi-column ambiguity.
- Keep unknown/unpriced descriptions, competing price associations, distant
  numeric fragments and section-crossing text visible for review. A receipt sum
  must never choose a layout, invent digits or decide a parent.

**Exit:** private Android capture reconstructs every annotated financial row with
automatic boundaries. Invented warped/ambiguous cases cannot shift a price to a
neighboring product, duplicate amounts or absorb footer totals. Missing native
OCR digits remain an explicit engine limitation, not a parser recovery claim.

### 3. Deposit quantities and automatic parent proposals

Implemented deposit quantity/rate continuation attachment and source-backed
parent proposals for supported adjacent beverage/container patterns. Review
prefills these choices, shows a reminder, revalidates links after relevant edits
and preserves supported corrections and explicit user choices. Synthetic parser/UI checks
cover multipacks, contradictions, refunds, unknown rows, edits and removals;
isolated SQL checks retain charges, quantities and parent IDs after reopening.
The private native capture now matches all annotated quantities and parents;
raw product-text errors remain separately reported. Review policy, persistence
schema and existing product-price semantics are unchanged. See
[deposit recommendations](receipt-review.md#deposit-recommendations).

Primary code: shared parser/relationships, `lib/review_page.dart` and domain OCR
review validation.

- Attach a complete adjacent quantity/rate continuation to an eligible deposit
  as well as a product. Validate the deposit's own arithmetic and keep the drink's
  quantity/rate unchanged. Preserve signs on refunds and retain mismatches.
- Interpret posted deposit amount, denomination, container count and package
  contents as distinct fields. Intact continuation evidence may supply a rate
  when duplicated label text is unreadable; do not substitute OCR letters with
  digits. Contradictory readable values require review.
- Produce transient parent proposals backed by source evidence. Automatically
  prefill only one supported product: use adjacency, container/package evidence,
  counts and arithmetic together, with no intervening unknown item. Proximity or
  quantity equality alone is insufficient.
- A multipack's container count may support a deposit relationship without
  inventing a purchased quantity or changing the printed product price. Unknown
  pack count, standalone deposits, refunds and competing parents remain editable
  review cases.
- Revalidate inferred links after edits/removal/reordering. Clear unsupported
  automatic choices; preserve explicit user choices while reporting any new
  inconsistency. Final approval must bind the current relationships and values.

**Exit:** annotated deposit continuations and supported parents need no manual
re-entry. Widget and save/reopen checks preserve separate charges, quantities,
links and product prices. Ambiguous cases still require a choice. Assess the
existing review-policy contract explicitly; do not introduce a schema or review
policy migration without a concrete compatibility requirement.

### 4. Automatic preparation and focused review

Implemented automatic recognition after import/capture and automatic draft
preparation for usable layouts. Progress and cancellation retain the original
image; generation checks reject stale completions and protect financial edits,
while branch choices survive preparation. Manual layout boundaries now require
an explicit action and explain their example defaults. Existing layout inspection,
grouped problem review, deposit prefilling and final save approval remain available.
Synthetic lifecycle and compact/wide checks cover the automatic flow; native
recognition/save/reopen checks require a draft without recognition/layout actions.
Broader receipt accuracy and real-phone acceptance remain in slices 5–6.

Primary code: import/recognition lifecycle, `lib/review_page.dart` and finding
presentation, retaining the current offline and image-disposal contracts.

- Start recognition once after successful import/capture and automatically
  prepare the draft when the layout proposal is usable. Show progress and allow
  cancellation; stale completion must not overwrite edits or a disposed route.
- Keep layout inspection/editing available. Failed/ambiguous layout should open
  a clear fallback, without presenting fixed default sliders as a detected result.
- Show deposits beside or beneath their drinks with editable relationships,
  while retaining separate financial rows. A parent relationship already
  supported and prefilled should not require another confirmation.
- Focus mandatory review on unresolved financial, quantity, identity and source
  association problems. Consolidate redundant findings for one underlying
  problem; do not suppress unknown text or claim that a matching total proves
  correctness. Keep raw text and source evidence accessible.
- Keep final **Hyväksy ja tallenna** approval. Avoid new per-row checkboxes,
  mandatory notes or duplicate approvals for values already resolved.

**Exit:** a supported clean receipt reaches an editable, save-ready draft without
recognition/layout/deposit-selection steps. Uncertain receipts focus the relevant
problem and preserve completed unrelated work. Cancellation, correction and save
snapshot validation remain correct on compact phone and wide Windows layouts.

### 5. Native OCR quality and product-text assistance

The initial Windows measurement slice is implemented; see the
[opt-in preprocessing experiment](testing.md#explicit-windows-preprocessing-experiment).
On December 3, six fixed variants were measured against each of the two independent
private references, with captures compared both before and after mapping back to
the original image. On the seven-row receipt, unchanged pixels yielded six parsed
amounts and four matching names; contrast 1.5 yielded all seven amounts,
quantities/rates, date/time and total, with six matching names. Every variant
still failed automatic layout on the harder sixteen-row receipt. Separate replay
with the historical manual boundaries returned only twelve to fourteen rows;
it was never counted as automatic success. Rotation also clipped a few OCR boxes.

No production preprocessing change is justified by these two photos. Keep the
original production path while expanding representative evidence and considering
measured alternatives. The experiment preserves original/reference hashes, writes
no images, opens no database, and records the pinned worker/model provenance.
Synthetic checks cover inverse boxes, baseline mapping, clipping, rejected mapped
slopes, rendered pixels and source preservation. Android and the app OCR path are
unchanged. Catalog assistance, broader native quality and actual review-effort
measurement remain open; the existing suggestion UI should be assessed before
adding another interaction.

Validation for this slice: clean root analysis, 335 app/unit/widget tests passed,
and the opt-in worker experiment passed separately on both original photographs.
Its unconfigured test is deliberately skipped in the normal suite. No native app
build or emulator installation was changed by this developer-only measurement.

- Evaluate Windows recognition separately against original images. Measure a
  small bounded set of in-memory crop/deskew/lighting variants. Change the engine
  or models only if measured results justify it. Check Android for regressions.
- Keep the original review image and map variant evidence back to it. Do not
  select a variant merely because its row sum matches, blend conflicting numeric
  readings silently, persist private images or add network recognition.
- Surface existing branch-specific catalog suggestions during review when useful.
  Preserve the existing explicit product-identity policy; numerical package-size
  differences and fuzzy names must not silently become the same product.
- Track substantive product-text errors separately from financial correctness.
  Cosmetic text noise should not generate repeated financial confirmations,
  while uncertain package identity remains visible.

**Exit:** measure actual digit/name recovery and remaining corrections on both
native engines. If the Windows engine still omits digits, record that limitation
and require correction rather than treating shared-parser success as a Windows
recognition pass. No speculative model replacement is part of the first slices.

### 6. End-to-end acceptance

- Replay captured OCR to isolate parser changes, then run fresh original-image
  recognition on both platforms and fresh OnePlus photographs. Keep the previous
  confirmed receipt passing and add varied supported/unsupported receipt cases.
- Require all annotated row amounts/kinds, quantity/rate continuations, supported
  deposit parents, date/time, branch behavior and final total independently.
  Verify no double-counted deposits and unchanged product-price analytics after
  save/reopen. Use temporary databases; preserve retained application data.
- Run affected package analysis/tests, app checks and focused native integration
  tests according to [testing](testing.md). Verify optimized Android recognition
  as well as debug execution; restore normal entry points after diagnostics.
- Record corrections, avoidable interactions and remaining uncertainty per
  receipt/platform. Claim automatic support only for measured cases; broaden
  coverage before generalizing from one successful receipt.

**Done:** supported receipts need no manual layout, financial re-entry or
evidenced deposit-parent selection. Remaining genuine uncertainties are clearly
targeted, and the final receipt approval remains explicit.

## Next milestone: repeatable phone testing and releases

### 1. Documentation and publication preparation

- [x] Replace accumulated milestone narration with this focused roadmap; index
  current guides and references, archive early prototypes and shorten setup docs.
- [x] Record a preliminary tracked-content and historical-path scan in the
  [release guide](releases.md#before-making-the-repository-public).
- [x] Choose the [MIT application license](../LICENSE), approved November 25, 2026.
- [x] Scan reachable Git history with pinned Gitleaks and review tracked fixture/
  private paths; no leaks reported. See the scope in the release guide.
- [x] Owner made the repository public.
- [x] Complete the scoped offline permission/retention/logging review and native
  import/cancel and backup save/read checks. Manufacturer transfer enforcement and
  signed first-install/phone acceptance remain outstanding. The manual LAN permission/SDK policy is reviewed separately in [LAN sync](lan-sync.md); real Wi-Fi acceptance remains.
- [ ] Resolve applicable dependency/vendor distribution conditions and Windows
  builder entitlement; preserve the existing notice audits.

### 2. Stable Android installation and first phone test

- [x] Establish the permanent local release key and public certificate pin, stable
  package ID and a release configuration that refuses debug-key fallback.
- [x] Owner confirmed a copy of the signing folder on November 25, 2026.
  Backup location/protection and restore usability have not been independently verified.
- [x] Use one version source for displayed version, artifacts and release tags;
  remove the hand-maintained duplicate in `lib/app_version.dart`.
- [x] Build and inspect a signed alpha APK locally: permanent certificate, package/
  version, arm64, notices, SQLite provenance and offline release permissions.
- [ ] Verify signed first-launch OCR offline on a test device; static permission/
  dependency checks do not replace runtime acceptance.
- [ ] Install on the phone and exercise the [phone checklist](phone-testing.md):
  actual receipt import/review/save, chart readability, correction and backup/recovery.
- [ ] Prove a same-key APK upgrade preserves existing receipts and catalog data.
  Keep emulator/integration builds separate from this retained release installation.

### 3. GitHub Actions and versioned releases

- [x] Define CI for analysis, shared-package/app tests, workflow/history scanning
  and dependency notice checks; rehearse with the installed toolchain.
- [x] Implement signed APK and self-contained Windows ZIP candidates with version,
  tag, permission, notice, provenance and dependency validation.
- [x] Define protected builders and draft-only upload of versioned assets,
  checksums, commit/build metadata and release notes; reject existing releases.
- [x] Owner configured the protected `release` environment, `v*` deployment tags,
  self-review approval and four signing secrets; hosted Checks passes.
- [x] Confirm the Windows tagged build after disabling optional desktop JNI.
- [x] Complete the Android tagged build/draft pipeline. Alpha.5 passed Checks,
  both native package jobs and draft creation. Keep the explicit Build Tools
  36.0.0 selection and preflight certificate check.
- [ ] Test the exact artifacts on the phone and second Windows PC, including an
  upgrade from the previous alpha, then explicitly publish the pre-release.

### 4. Update entry point in the app

- [ ] Start with a manual GitHub release-page link if useful while networking is
  still under review; it can open the external browser without an in-app API check.
- [ ] After the permission/disclosure review, add **Tarkista päivitykset** in
  Tietoja ja lisenssit: installed/available version, notes and **Lataa päivitys**.
- [ ] Explicitly include opted-in alpha pre-releases; compare versions/builds
  correctly and select the matching platform asset. Handle offline, timeout,
  rate-limit and malformed-response cases without blocking receipt workflows.
- [ ] Keep installation user-approved: Android system APK installer, Windows
  ZIP replacement while the app is closed. Test cancellation and retained data.

Done when two successive tagged builds can be installed on the phone and Windows,
updated without data loss, and recovered from an independent encrypted backup.
Release readiness is assessed per artifact; passing local tests alone is insufficient.

## After the release loop works

1. Use real-phone feedback to fix dense layouts, keyboard/file-picker behavior,
   slow review steps and representative receipt recognition failures.
2. Validate Android memory-only camera capture on the OnePlus, including permission
   denial, cancel/background cleanup, focus/light, orientation and long receipts.
   Multi-photo stitching remains deferred; fit one complete receipt in each shot.
3. Continue useful analytics and product-comparison improvements from observed needs.
4. Complete the staged local two-device sync work above. Verify conflict-aware
   recovery and standalone acceptance before enabling exchange on retained real
   datasets. Follow the [causal/conflict design](architecture.md#secure-bidirectional-local-sync)
   and storage contract; never silently merge unrelated datasets.

Deferred: silent/self-replacing updates, app-store distribution, PDF/multi-shot
import, Windows webcam, automatic product merging, more than two synchronized
devices, macOS/Linux. Assess Windows signing before broader distribution.

## Decisions requiring owner input

- Confirm vendor/runtime redistribution conditions and Windows signing approach.

The recommended first channel is alpha pre-releases in the public repository,
for personal testing. No receipt account, cloud storage or Play Store is required.
