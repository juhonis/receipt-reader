# v0.2.0-alpha.18

Upgrade both Android and Windows before syncing. Keep an independent encrypted
backup before upgrading. Android build **19** uses the existing signing identity.

- Pair an empty Windows installation with your phone to import receipts directly
  over the local network. No backup restore is required. A larger QR code and
  progress, transfer and conflict counts make pairing and sync easier to check.
- Correct a product row name from receipt history without reopening the image.
  This keeps the original name and amounts and does not rename the shared product.
- Open **Tuotteet ja kuittinimet**, choose a branch and open **Tuote-ehdotukset**
  to find recurring unlinked purchases. Choose or create a product, preview the
  rows and exclude exceptions. Undo is available until you leave the results.
  Undoing links does not remove a product or a confirmed alias.
- Confirm a receipt name to preselect that product on future exact matches at
  the same branch. You can change or clear the selection before saving.

The database migrates to schema **11**. Structured backups now support formats
**1–8**. Sync protocol **2** is unchanged, but older apps may reject newer edits
or backups. Keep the pre-upgrade backup for rollback. Sync is not a backup.
See the [sync setup guide](https://github.com/juhonis/receipt-reader/blob/v0.2.0-alpha.18/docs/lan-sync.md).

Before publishing, test the signed APK as an upgrade from alpha.17 and extract
all files from the unsigned Windows x64 ZIP to a fresh folder with the app closed.
Verify retained receipts, first sync to an empty PC, name corrections, bulk link
and undo, and encrypted backup recovery on the exact draft artifacts.

The release workflow runs its checks and creates a **draft pre-release** with APK
and Windows ZIP assets. Test those artifacts before public publication. Source is
MIT; dependencies retain their own terms and notices.
