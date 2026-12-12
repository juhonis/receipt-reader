/// Receipt presentation/editing policy, separate from versioned catalog keys.
/// Never apply to OCR words or historical documents in place.
String receiptItemName(String text) =>
    text.trim().replaceAll(RegExp(r'\s+'), ' ').toUpperCase();

/// Bounded glyph repair for complete, known Finnish words. This is not accent
/// folding, an encoding conversion, a product matcher or numeric correction.
String cleanOcrReceiptName(String text) {
  final name = receiptItemName(text)
      .replaceAll(RegExp(r'\bRUOKASO0DA\b'), 'RUOKASOODA')
      .replaceAll(RegExp(r'\bVAKIVIINAETIKKA\b'), 'VÄKIVIINAETIKKA');
  const words = {
    'NENÄLIINA',
    'SILKINPEHMEÄ',
    'KERÄKAALI',
    'TÄYSJYVÄ',
    'TÄYSJYVÄV',
    'VÄH',
    'SÄHKÖLAMPPU',
    'YHTEENSÄ',
  };
  String repair(String word) => word
      .replaceAll(RegExp('[ÃĂÂÀÁ]'), 'Ä')
      .replaceAll(RegExp('[ÕÔÒÓŐƠỜỚ]'), 'Ö');
  var result = name.replaceAllMapped(RegExp(r'[A-ZÀ-ÖØ-ŸĂŐƠỜỚ]+'), (match) {
    final fixed = repair(match[0]!);
    return words.contains(fixed) ? fixed : match[0]!;
  });
  // The label may itself contain an unreadable denomination: preserve it
  // exactly. Only the complete container word is repaired, never its digits.
  result = result.replaceAllMapped(
    RegExp(r'^(PANTTI [0-9O]+[,.] ?[0-9]{2} (?:EUR|€) )(T[A-ZÀ-ÖØ-ŸĂŐƠỜỚ]+)$'),
    (m) => repair(m[2]!) == 'TÖLKKI' ? '${m[1]}TÖLKKI' : m[0]!,
  );
  return result;
}
