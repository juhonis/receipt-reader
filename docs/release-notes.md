# v0.2.0-alpha.19

This update makes it easier to review receipts and compare prices on Android
and Windows. Keep an encrypted backup before upgrading. Android build **20**
uses the existing signing identity.

- In a wide Windows window, select a receipt in **Kuittihistoria** to inspect
  or edit it beside the list. In the product catalog, branch controls stay
  visible while you scroll through products and categories.
- On wide screens, **Seuranta** shows spending and the breakdown side by side,
  with receipt days, the largest receipt, the median when available and recorded
  discounts above the full-width timeline.
- In **Ostohistoria ja hinnat**, see the weighted average, price range and
  change between purchase days without scrolling through calculation rules.
  Tap the info icons for chart explanations or expand **Rivin tiedot** for
  discounts, deposits and the saved product version.
- On phones, the info buttons in **Tuotteet ja kuittinimet** and
  **Tuote-ehdotukset** explain matching and totals without covering the list.

No database, backup or sync format changes from alpha.18. The screenshots in
[the README](https://github.com/juhonis/receipt-reader/blob/v0.2.0-alpha.19/README.md)
use fictional data. The normal app does not load sample receipts.

Before publishing, test the signed APK as an upgrade from alpha.18 and extract
all files from the unsigned Windows x64 ZIP to a fresh folder with the app closed.
Check retained receipts, product links, price charts, narrow and wide layouts,
LAN sync and encrypted backup recovery on the exact draft artifacts.

The release workflow runs its checks and creates a **draft pre-release** with APK
and Windows ZIP assets. Test those artifacts before public publication. Source is
MIT; dependencies retain their own terms and notices.
