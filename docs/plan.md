# Project plan

Updated December 12, 2026. The goal is a dependable personal-use alpha on a real
Android phone and Windows, distributed through versioned GitHub Releases.
[Documentation](README.md) · [Architecture](architecture.md) · [Release procedure](releases.md)

## Product scope

- Native Flutter on Android/Windows, Finnish UI and EUR receipts.
- Offline import/capture, OCR, explicit review, local history, catalog and analytics.
- Branch-owned products, reviewed links/categories and explicit same-product groups.
- Password-protected independent backups and manual two-device local sync.
- Public GitHub source/binaries, without receipt data, credentials or signing keys.

## Current baseline

The checkout prepares alpha.17 (`0.2.0-alpha.17+18`); [release notes](release-notes.md)
describe that candidate and its recorded validation. This is not a claim that its
exact artifacts have passed phone/second-PC acceptance or been publicly published.

Implemented: JPEG/PNG import; bundled offline OCR on both platforms; memory-only
Android camera; automatic draft preparation; focused quick/guided review;
reviewed save/correction/deletion and duplicate comparison/atomic replacement;
receipt/product search; catalog links/categories; spending dashboards, price history
and cross-store comparison; encrypted backup and reviewed dataset recovery.

Manual pinned-HTTPS LAN exchange includes QR/manual pairing, protected credentials,
revocation, incremental causal history and explicit durable conflict review.
Initial adoption uses encrypted-backup restore. Unresolved/dependency-blocked receipts
are excluded from totals with notices. Format support is centralized in
[storage compatibility](local-storage-contract.md#compatibility).

The signed APK/Windows ZIP draft pipeline is implemented. No in-app update checker
exists. Windows OCR still has difficult-photo digit/layout failures; matching totals
or successful shared-parser replay do not establish native recognition accuracy.

## Next: exact-artifact phone and PC acceptance

1. Test alpha.17 on the OnePlus Nord 2T, including an upgrade from the prior alpha
   without losing receipts/catalog data. Exercise automatic receipt preparation,
   deposit returns, retail item blocks, fresh photos, source comparison, save/reopen,
   correction and readable charts.
   Use the [phone checklist](phone-testing.md); keep release data separate from
   emulator/integration entry points.
2. Repeat first-launch offline OCR and folder relocation on a second Windows PC
   using the complete candidate ZIP and sidecars. Follow
   [clean-machine acceptance](windows-ocr-clean-machine.md).
3. Verify encrypted export/recovery and retained-dataset selection on the exact
   artifacts. Preserve an independent backup and demonstrate a same-key retained-data
   upgrade; synthetic migration tests alone do not prove this acceptance.
4. Exercise [real PC/phone Wi-Fi sync](lan-sync.md): private-network firewall,
   QR/manual pairing, independent edits, two-way exchange, conflict review, revoked
   trust and explicit re-pairing after restore. Check larger retained histories.
5. Resolve applicable vendor/runtime redistribution conditions and Windows builder
   entitlement, preserving the existing notice/provenance audits. Publish a tested
   pre-release only through the explicit release process.

Record observed results per artifact/device. Installation, hosted checks, emulator
OCR and physical-phone acceptance are different results. Existing reports of phone
camera use and the earlier laptop smoke remain useful but do not certify every
subsequent build. Done when successive tagged builds upgrade without data loss and
recover from an independent encrypted backup on both platforms.

## Recognition work after acceptance

- Broaden independently transcribed photo references beyond the current private
  examples. Keep originals, raw captures and annotations ignored; add invented or
  explicitly anonymized regressions for reproducible failures.
- Measure Windows native digit/name recovery separately from layout/parser replay.
  Keep preprocessing experiments opt-in until evidence justifies a production change.
- Track substantive name/package errors and actual correction/navigation effort
  separately from totals, parser diagnostic counts or Save readiness.
- Use observed phone feedback for keyboard, dense layouts, camera focus/light,
  orientation, long receipts and genuinely unnecessary review steps.

## Deferred work and decisions

After the release loop is dependable, consider a user-initiated GitHub release-page
link and **Tarkista päivitykset** flow under the
[update policy](releases.md). Handle alpha selection, offline/errors and approved
installation without blocking the receipt core.

Deferred: silent/self-replacing updates, app stores, PDF/multi-photo stitching,
Windows webcam, automatic product merging, more than two synchronized devices,
network bootstrap, history compaction, receipt undo/version browsing, whole-dataset
erasure, and macOS/Linux.

Owner decisions: applicable vendor/runtime redistribution conditions and a Windows
signing approach before broader distribution. The permanent Android key/certificate
must remain stable and recoverable; keep signing backup protection/restore usability
part of operational acceptance.
