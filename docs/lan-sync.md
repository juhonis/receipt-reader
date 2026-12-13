# Manual PC/phone sync over a local network

The app now has an explicit **Synkronointi** entry on the home toolbar. Windows
listens while this page is open and reception is enabled. Android initiates
**Synkronoi nyt**, transferring changes in both directions. There is no discovery,
cloud service, automatic background sync, public endpoint or update checker.

## First setup and everyday use

1. For a first import from Android, start with an empty Windows dataset. No backup
   transfer is required. Keep an independent encrypted backup for recovery.
   For PC-to-phone initialization or unrelated populated datasets, deliberately
   select a common dataset via **Varmuuskopiot** instead. Review counts before activation.
2. Put both devices on the same private IPv4 LAN. On Windows open **Synkronointi**,
   choose its LAN address and press **Käynnistä vastaanotto ja näytä QR-koodi**
   (**Salli lähiverkkoyhteys** if paired). HTTPS prefers TCP 45443, then 45444,
   45445 and an OS-assigned port if busy. Use the displayed endpoint.
   If Windows asks about the firewall, allow the private
   network only. Do not forward this port to the internet.
3. On Android scan the PC QR code using the existing memory-only camera, or copy
   the complete manual code through a private channel. The code includes the
   endpoint, certificate fingerprint, dataset, device, a random secret and expiry.
   An IP address alone cannot establish trust. A manually copied code may remain
   in the OS clipboard; treat it as a short-lived credential.
4. Pairing an empty PC starts the first transfer immediately with updated apps.
   Otherwise press **Synkronoi nyt**, also to resume an interrupted import. Keep the Windows page open.
   A completed exchange reports sent/received events and unresolved conflicts.
   Review conflicts through the notices; they remain excluded from totals.
5. Leaving or backgrounding the page stops listening/active exchange. Credentials
   remain for the next manual session. Windows tries the paired port first.
   If the PC IP or port changes, edit its HTTPS address
   on the phone; the existing certificate pin still has to match.

Paired devices show the peer role and a short writer ID instead of first-time
instructions. The protected peer record keeps the last confirmed local time,
sent and received event totals and unresolved conflict count at completion.
Removing the pairing clears this summary. The phone requests completion support
on the first export. An updated PC counts batches in memory and records success
only on an authenticated `/complete` after both directions finish and the phone's
final cursors match the PC's current history. An interrupted transfer does not
replace the summary. Older PCs still sync without the extra request; older phones
cannot confirm completion to a new PC, so its summary stays unchanged.

Only an authenticated pairing offer from an empty PC permits adoption. Windows
rechecks the identity and absence of retained events transactionally before adopting
the phone dataset ID, keeping its own writer. Transfer uses normal incremental
sync, not a backup file. Pairing rejects identical writer identities. Two populated
independent datasets are never silently merged. After a restore, remove the old
pair on both devices and pair the fresh writer again.

## Trust, credentials and request boundaries

- TLS uses a generated RSA-2048 certificate, minimum TLS 1.2. The phone trusts
  only the complete DER certificate SHA-256 fingerprint carried out of band.
  It sends no pairing secret or persistent credential before that check succeeds.
  Public/DNS/loopback endpoints, userinfo, URL paths, redirects and proxy use are
  rejected in the production client. Tests explicitly allow loopback.
- A random 256-bit offer secret expires in five minutes and admits one peer.
  Ten failed pairing attempts disable it until reception is restarted. The phone
  creates a separate random 256-bit credential and persists its pending command
  before sending it. The PC persists admission before acknowledging. A lost
  response retries the same credential, even after the consumed offer expires;
  a different credential cannot replace the paired device.
- Each request authenticates its credential plus dataset and writer IDs. Both
  local callbacks and remote responses check the bound installation/dataset.
  Local reads/writes run inside the existing workspace queue; activation during
  exchange causes the old binding to fail. Incoming records retain original
  identities, conflict histories and acknowledgement semantics.
- The protocol supports one peer per device. **Poista laiteyhteys** stops exchange
  and removes local admission/pending state. Re-pairing creates a new credential;
  perform removal on both devices. Revocation cannot undo already committed data.
  Certificate changes require an explicit new out-of-band pairing.
- Requests are authenticated before reading receipt payloads. Pair requests are
  capped at 4 KiB, state at 64 KiB, batches at 4 MiB/128 events. Reads have a total
  30-second deadline, connection setup is bounded, and exchange stops after 512
  rounds. Only one incoming request is processed at once. Interrupted exchanges
  retry safely through immutable event identity and prefix-checked cursors.
- Only OS-protected ciphertext is stored in `sync-vault.sqlite` (FULL/WAL SQLite
  for atomic replacement). Windows wraps with current-user DPAPI; Android uses
  a non-exportable AES-256/GCM Android Keystore key. Neither receipt databases nor
  exported backups contain these keys, pairing secrets or peer credentials.
  Wrapping-key/storage failures refuse sync; they never reset receipt data.
  If the wrapping key is unavailable, the error screen offers an explicitly
  confirmed reset of connection data only. This replaces the protected record,
  removes the PC certificate and requires new pairing; receipts are untouched.

## Android permission and dependency review

The release now requests `INTERNET` in addition to `CAMERA` and the generated
non-exported receiver permission. It does not request discovery/network-state,
media/storage, location or background-service permissions. Ordinary OCR, review,
history, analytics and encrypted backup remain usable offline.

Android's Java network-security policy has no trust anchors and forbids cleartext.
The native test verifies an empty default Java trust-manager issuer set and denied
cleartext. This blocks the default Java HTTPS path used by bundled SDK transports;
the separately pinned Dart local-sync client supplies its own trust decision.
The app adds no telemetry or cloud OCR. This is not a general OS firewall or a
guarantee about every possible future dependency; new SDKs need the same review.

New pinned Dart dependencies provide certificate utilities (`basic_utils`, MIT),
QR rendering (`qr_flutter`, BSD-3-Clause), and QR decoding (`zxing2`, Apache-2.0),
with their transitive notices retained by the existing inventory tooling. The
SQLite wrapper is now a direct dependency at the existing version. Certificate
generation calls only local cryptographic utilities; no HTTP/DNS helper is used.
QR capture is bounded, decoded in memory and disposed without OCR or image files.

## Verification and acceptance

Automated checks exercise pin mismatch, expired/wrong offers, lost pairing response,
revocation, changed dataset/writer, malformed/oversized/unauthenticated requests,
bounded two-way transfer, replay, persistence and native OS wrapping. Widget tests
cover explicit enabling/pairing/sync, pending retry, errors, cancellation and narrow
layouts. Native tests use only guarded temporary directories; retained application
databases are not opened. Actual PC/phone Wi-Fi, firewall and camera acceptance
remain necessary before calling a tagged release ready.

The cross-process fixture also runs a Windows Dart host and an Android emulator
client through `10.0.2.2`, with real pinned HTTPS and native protected phone
credentials. Each creates an offline receipt; both finish with three receipts
and byte-identical exported history. `tools/sync/bridge_host.dart` emits only
temporary synthetic setup under `build/lan-bridge`; do not use it with real data.
