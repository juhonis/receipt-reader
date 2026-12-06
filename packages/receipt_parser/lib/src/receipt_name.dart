/// Receipt presentation/editing policy, separate from versioned catalog keys.
/// Never apply to OCR words or historical documents in place.
String receiptItemName(String text) =>
    text.trim().replaceAll(RegExp(r'\s+'), ' ').toUpperCase();
