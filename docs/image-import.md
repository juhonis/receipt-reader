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

The Android camera requests portrait orientation and aligns JPEG rotation with
the display and rear sensor, not the phone’s tilt above a table. The corner
guides never crop the photo. Tap to focus; exposure and focus regions depend
on hardware support. The shutter waits at most one second for focus lock and
also works on fixed-focus cameras. An in-memory 512 × 512 center sample checks
for severe darkness, clipping or too few sharp edges. This is a hint, not a
readability guarantee. Retake or continue; other captures proceed directly to
OCR. Gallery imports and pairing codes skip this check. If recognition fails
or no layout is found, rotate the image clockwise and retry before editing.

Android can recover supported row alignment and reread unresolved fields from the
same pixels before preparing the draft. There are at most three additional
readings, all in memory and within the image limits below. Cancellation waits for
native completion. The [parser recovery rules](parser-foundations.md#bounded-recovery-and-retail-item-blocks)
describe which observations can be adopted; unresolved conflicts remain visible
in review.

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
