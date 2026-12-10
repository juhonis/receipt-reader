# Temporary receipt image import

The home screen's **Avaa kuittikuva** opens one JPEG/PNG and starts local
recognition automatically. A supported layout opens an editable draft for review;
unsupported layouts offer explicit manual boundaries. Progress, cancellation and
retry follow the [review lifecycle](receipt-review.md#everyday-workflow).
Android uses the system document picker; Windows uses the native file picker.
The image is displayed above the fields on narrow screens and beside them at
widths of 1000 logical pixels or more. Zoom/pan allows comparison with the
receipt. Users must check that the complete receipt is visible; this iteration
does not detect truncated or multi-page captures.

Imported evidence now supports the shared [OCR review/save workflow](ocr-saving.md)
and [saved history](history-filters.md). The limits and original-file ownership below
still apply. Android also offers **Ota kuva**, using an in-app rear-camera preview
and a memory-only JPEG handoff. It creates no gallery or temporary image file;
decoded pixels follow the same review lifetime. Captures are limited to 12 million
pixels and the same 20 MiB input cap. Cancel/backgrounding closes the camera.
PDF, multiple selection and image-backed persisted drafts remain deferred.

For an automatically located Android receipt with incomplete quantity, known
loyalty-notice evidence or an ambiguous O/0 header glyph, recognition can retry the
pixels at twice their size.
It first enlarges the complete image, then, if necessary, a horizontal text crop
with two word heights of padding; the full vertical image is retained. Images
whose enlargement exceeds the existing pixel/side limits are not retried. There
are at most two retries, in memory, and cancellation waits for native completion.

Quantity/notice recovery must reduce unresolved source work while preserving
posted amounts, row kinds/positions, the total, known quantities/rates, existing
deposit proposals and printed date/time fields. It cannot discard an unpriced
unknown product or an unresolved price explanation. Every original problem region
must still have a complete source reading or an unresolved finding.
Clocks may become more precise only from source evidence. Candidate geometry
warnings remain blocking. No receipt sum or expected annotation chooses a reading;
errors/conflicts keep the original result.
Only unresolved quantity/notice bands adopt the retry's word observations;
readable names, prices, quantities and header words keep their original identities.
The original preview and its slope profile remain in use. Names can still contain
OCR errors; a reread cannot silently replace a correctly read package value.

A header retry can retain an additional observed letter spelling in the same
header region. Both original and alternative names remain candidates; only a
unique exact stored-name match selects a branch. Stored names never supply the
missing glyph, and conflicting matches require a choice.

Before retrying pixels, a failed Android layout can recover missing cross-column
slope evidence from at least four uniquely adjacent description/price pairs.
The fit must retain complete source coverage and pass normal layout/parsing
checks. It changes no word, rectangle or monetary literal, and never uses the
receipt sum to choose an alignment.

## Limits and lifetime

- Only JPEG/PNG signatures are accepted, followed by actual codec validation.
  Animated images are rejected. Extension filters assist selection but are not
  trusted as content validation.
- Input is limited to 20 MiB (20 × 1024 × 1024 bytes), 24 million pixels, and
  12,000 pixels per side. Encoded dimensions are checked before frame decoding.
  These are provisional resource limits, not receipt-accuracy thresholds.
- A synthetic EXIF-rotated JPEG test verifies that Flutter's decoder honors
  orientation. Full-resolution decoded pixels are used for the preview.
- Preview pixels are route-owned `ui.Image` objects displayed with `RawImage`;
  the image is not inserted into Flutter's global image cache. Pixels are
  explicitly disposed on review exit and when import finishes after the owning
  screen has gone away. Encoded buffers, descriptors, and codecs are released
  after decoding, including error paths. Managed bytes become garbage-collectable;
  this does not claim forensic memory erasure.
- No app-owned image file, thumbnail, database record, or image log is created.
  Original files are read-only and never deleted or overwritten. Process death
  leaves no import cache to sweep on startup. OS/provider caches and screenshots
  outside this app are not controlled by this implementation.

## Platform implementation

Windows uses pinned `file_selector` 1.1.0. It checks the selected file's length
and reads a bounded stream, so a growing file cannot bypass the byte cap.

The package's Android implementation copies selections to a cache file. This
app deliberately does not call that implementation. Its small native channel
launches `ACTION_OPEN_DOCUMENT` for JPEG/PNG, requests local/openable content,
and reads the provider stream into bounded memory on a worker thread. It never
takes a persistent URI grant or requests write access. Cancellation returns no
image; provider/read errors return a generic code without paths or receipt text.
There is no app network request or upload. A provider/network filesystem can
have its own behavior; select locally available files for offline use.

The native picker is single-flight. Dart also prevents repeated import clicks
while selection or review is active. Return/back discards the review session.
The original source remains available to select again.

## Verification

Follow [testing](testing.md) for native picker/camera procedures and normal-entry-point
restoration. Focused [import tests](../test/receipt_import_test.dart),
[camera tests](../test/receipt_camera_test.dart), native
[image picker](../integration_test/image_picker_test.dart) and
[camera capture](../integration_test/camera_capture_test.dart) cover signature/codec
rejection, byte/pixel limits, EXIF orientation, preview disposal/cache exclusion,
permission denial/grant, cancellation/background cleanup and unchanged source files.

Committed fixtures are invented; private photographs remain ignored. Synthetic native
checks cannot certify physical-phone focus, lighting, long-receipt quality or behavior
of every external content provider. See [phone acceptance](phone-testing.md).
