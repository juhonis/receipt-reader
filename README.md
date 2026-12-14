# Receipt Reader

Scan Finnish receipts, track spending and compare grocery prices on **Android and
Windows**. The app is in Finnish and uses euros. Receipt recognition runs offline;
no account or cloud service is required.

- Photograph a receipt on Android or import an image on either device. Review
  flagged items and possible duplicates before saving.
- Find recurring purchases across old receipts, link them in bulk and confirm
  receipt names so future purchases match automatically at the same store.
- Explore spending by store and category, follow product prices over time and
  compare prices across stores.
- Sync directly between phone and PC on your local network and keep encrypted backups.

[Install on Android or Windows](#install) · [Explore the sample data](docs/sample-receipts.md)

<p align="center">
  <a href="docs/cross-store-prices.md"><img src="docs/screenshots/android-comparison.png" width="28%" alt="Android: compare the price of milk across five stores"></a>
  <a href="docs/spending-dashboard.md"><img src="docs/screenshots/windows-dashboard.png" width="68%" alt="Windows: annual spending by store and month"></a>
</p>

## Install

Open [GitHub Releases](https://github.com/juhonis/receipt-reader/releases) and expand
**Assets** on the newest pre-release. Choose the app for your device, not **Source code**.

### Android phone

1. Download the file ending in `-android.apk` on your phone and open it from **Downloads**.
2. If prompted, allow your browser or file manager to **Install unknown apps** for
   this installation, then return to the installer.
3. Tap **Install** and then **Open**. Turn off the temporary permission if you enabled it.

### Windows PC (x64)

1. Download the file ending in `-windows-x64.zip`. Right-click it and choose **Extract All**.
2. Open the extracted `Receipt Reader` folder and run `receipt_reader.exe`.
   Keep the whole folder together. The unsigned Windows build includes the OCR engine.

**Using both?** Start with an empty PC app and put both devices on the same
private network. Open **Synkronointi** on both, [show the QR code on the PC and
scan it on the phone](docs/lan-sync.md#first-setup-and-everyday-use). The first
import starts automatically. No backup restore is needed.

**Updating?** Make an [encrypted backup](docs/backup-recovery.md) first. Install the
new APK without uninstalling the old app. On Windows, close the app and extract
the new ZIP into a fresh folder. Update both devices before syncing.

[Documentation](docs/README.md) · [Build from source](docs/windows-development.md) ·
[MIT license](LICENSE) · [Third-party notices](docs/dependency-licenses.md)
