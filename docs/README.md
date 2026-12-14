# Documentation

## Start here

| Guide | Purpose |
| --- | --- |
| [Install or update](../README.md#install) | Download the Android APK or Windows x64 ZIP and run the app |
| [Connect phone and PC](lan-sync.md#first-setup-and-everyday-use) | Import into an empty PC, pair devices and sync changes |
| [Plan](plan.md) | Current scope, priorities and outstanding acceptance |
| [Windows development](windows-development.md) | Toolchain, emulator and everyday build loop |
| [Testing](testing.md) | Shared checks, native procedures and application-data protection |
| [Phone testing](phone-testing.md) | Safe installation, fresh photos and retained-data upgrades |
| [Releases](releases.md) | Signing, artifact checks, CI, draft distribution and planned updater |
| [Release notes](release-notes.md) | Changes and recorded validation for the current candidate |
| [Synthetic samples](sample-receipts.md) | Optional invented data for exploring reports |

## Technical reference

- Design/persistence: [architecture](architecture.md),
  [local storage and compatibility](local-storage-contract.md),
  [migration/recovery checks](migration-recovery.md).
- Capture/OCR: [image import and camera](image-import.md),
  [parser and normalized geometry](parser-foundations.md),
  [engines/Windows bundle](windows-ocr.md), [Finnish corpus](finnish-ocr-corpus.md),
  [Windows clean-machine acceptance](windows-ocr-clean-machine.md).
- Receipts: [review and duplicates](receipt-review.md),
  [manual entry/correction](manual-saving.md), [OCR save/correction](ocr-saving.md),
  [deletion/replacement](receipt-deletion.md), [history/search](history-filters.md).
- Products: [catalog and inline editing](product-catalog.md),
  [saved receipt links](saved-product-links.md), [categories](product-categories.md),
  [purchase history/trends](purchase-history.md), [cross-store prices](cross-store-prices.md).
- Analytics: [dashboard, store comparisons and rankings](spending-dashboard.md),
  [full-range receipt spending](spending-summary.md).
- Recovery/distribution: [encrypted backups and replay](backup-recovery.md),
  [dependency notices](dependency-licenses.md).
- Sync: [manual LAN setup/transport](lan-sync.md),
  [incremental core and conflict review](sync-conflicts.md).

## Keeping this current

The README is an entry point; the plan contains unfinished work. Setup/test commands
belong in their guides, release operations in the release guide, and durable feature
rules in the relevant reference. Update an existing owner document instead of adding
a milestone report. Centralize format support in the storage reference and link to
code for exact schema/tool pins. Keep routine test-run evidence in commits or release
records, without presenting historical counts as current coverage. Git history retains
superseded experiments, completed plans and environment snapshots.
