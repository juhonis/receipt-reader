# Product categories and spending

Categories are optional, reviewed labels on branch-owned products. In **Kuitit →
Tuotteet ja kuittinimet**, select a branch and open a product. Choose **Ruoka ja
juoma**, **Kodinhoito**, **Hygienia ja terveys**, **Vapaa-aika** or **Muut**, or type
a custom label. Clear the field to leave the product unclassified. Check the
existing catalog review box and save. Categories are not guessed from OCR.

[Inline editing](product-catalog.md#inline-editing) also provides product creation/category
editing inside receipt product selection, and a shortcut on saved linked rows.
Catalog saves remain separate; explicitly choose the product to link a receipt row.

Labels trim and collapse whitespace when saved and allow at most 80 Unicode code
points. Case remains significant. The suggestions are shortcuts, not a locked
taxonomy or separate category registry. Editing one product's label does not
rename other products' labels. Products with the same label share a reporting
group across branches; product identities remain separate.

## Earlier purchases and coverage

The user chose to regroup earlier purchases using each product's **current**
reviewed category. This applies only to receipt rows explicitly linked to that
product. It preserves their original names, quantities, amounts, reviewed product
revisions, receipt bytes and events. Changing or clearing a category immediately
changes reporting for those links. It never matches old receipt rows automatically.
Use [saved product-link editing](saved-product-links.md) to explicitly add a missing
link without repeating financial or OCR image review.

**Seuranta → Kulutus tuoteluokittain** (under **Tuoteryhmät** on phones) follows the selected week, month, year or
custom range and branch filter. It shows categorized product-row coverage, exact
signed amounts, row counts and distinct receipt counts per group. Unlinked rows
and products without a category remain in **Luokittelematon**, including their
amounts. Coverage counts product rows, including returns; it is not a percentage
of monetary spending or proof that every purchase has been recorded.

The dashboard also offers **Kulutuksen jakauma → Tuoteryhmät** for positive
category shares and **Tuoteryhmien vertailu** for paired current/previous bars and
the largest euro changes. Both comparison windows use current classifications;
unclassified rows remain visible. See the [dashboard rules](spending-dashboard.md#category-shares-and-comparisons)
for matched dates, missing observations and the different pie denominator.

Every posted row contributes once:

- Product purchases and returns follow the product's current category.
- Item discounts follow their parent product's category.
- Deposits, receipt-wide discounts and reviewed adjustments have separate groups.

These groups reconcile exactly to the selected dashboard total. A custom label
matching a special group's display name remains a separate typed group. Bars
share a center zero axis: positive nets extend right, negative nets extend left
in red. Text retains exact amounts; relative drawing coordinates are rounded.
Category receipt counts overlap when a receipt contains multiple groups.

Pressing a group opens whole receipts containing matching rows, retaining the
selected range and branch. The history notice explains that each displayed
receipt total includes its other categories too. Category matching precedes
pagination. Other history filters retain the category; resetting filters clears
it. Returning refreshes the dashboard after receipt corrections or deletion.

## Storage and backup compatibility

Categories are read from verified canonical product events, not a SQL category
column. Categorized product documents use payload v2; comparison-key documents
use v3 and can also contain a category. Unclassified products without comparison
data keep byte-compatible v1 encoding. Historical receipt/event bytes are unchanged.

Retained product-v2 events require at least inner backup 4, including after clearing
a category; higher retained features select a later format. Current supported
versions are in [compatibility](local-storage-contract.md#compatibility) and
[backup selection](backup-recovery.md#structured-inner-formats). Keep compatible
software and independent encrypted backups after upgrading.

Category, store and calendar folds share one verified read transaction and the
workspace queue. Product metadata uses a bounded 128-entry cache. At most 64
selected category groups, including special groups, are retained. Exceeding the
limit fails the whole dashboard with a request to narrow its range or branch;
no partial monetary result is shown.

## Verification

Follow [test ownership and shared checks](testing.md).
[Category widgets](../test/category_workflow_test.dart),
[domain categories](../packages/receipt_domain/test/category_spending_test.dart) and
[storage categories](../packages/receipt_storage/test/category_test.dart) cover
reviewed labels, current-category regrouping, typed special groups, exact signed
totals, filtering before pagination, unchanged receipt bytes and encrypted recovery.
The [workspace adapter](../test/workspace_store_test.dart) checks actual catalog and
report integration with temporary SQLite; the full generated-schema upgrade/recovery
matrix stays in the [migration rehearsal](migration-recovery.md).
