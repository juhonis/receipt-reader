# Synthetic import fixtures

These fixtures contain only generated pixels and invented receipt text, with no
personal purchase data. The image fixtures were generated with Pillow:

- `oversized.png`: solid white RGB, 5000 × 5000 pixels; tests pixel-count
  rejection before frame decoding despite the small compressed file size.
- `rotated.jpg`: solid red RGB, 12 × 8 pixels, EXIF orientation 6; tests the
  decoder's upright 8 × 12 output and preview disposal.
- `synthetic_receipt.png`: 1000 × 1000 invented receipt headed SYNTHETIC TEST
  STORE, dated 18.11.2026, with MILK 2,00, BREAD 3,00 and YHTEENSÄ 5,00.
  The Windows packager ships this exact PNG for clean-machine checks; native OCR
  and picker tests also use it.
- `synthetic_receipt_ocr.json`: retained word/geometry capture from that PNG
  using Tesseract 5.5.1, Finnish/English fast models and PSM 6. This is synthetic
  OCR evidence for deterministic review tests, not a private receipt export or
  parser-generated expected result.

The JSON's `fixture` names the PNG and its `sourceSha256` binds it to the exact
image bytes:

```text
0ee07e31e070106269e1f27439a8a2a90c7417491bbd21f9797436460e7194e3
```

`test/ocr_review_guidance_test.dart` verifies that relationship before replay;
the shipped-image native regression independently pins the same PNG hash.
Changing the image requires deliberate regeneration/review of the capture and
dependent hash assertions. Replaying JSON does not exercise native recognition.
Keep source images unchanged during tests and verify hashes before/after
interactive picker checks. See [native test procedures](../../docs/testing.md).
