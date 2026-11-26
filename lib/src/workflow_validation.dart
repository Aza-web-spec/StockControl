double? parsePositiveFinite(String raw) {
  final value = double.tryParse(raw.trim());
  return value != null && value.isFinite && value > 0 ? value : null;
}

double? parseNonNegativeFinite(String raw) {
  final value = double.tryParse(raw.trim());
  return value != null && value.isFinite && value >= 0 ? value : null;
}

bool hasUniqueIds(Iterable<String> ids) {
  final values = ids.toList();
  return values.toSet().length == values.length;
}

bool isValidSupplierDraft({
  required String name,
  required String contact,
  required String email,
  required String phone,
  required String address,
}) {
  final normalizedEmail = email.trim();
  return name.trim().isNotEmpty &&
      contact.trim().isNotEmpty &&
      phone.trim().isNotEmpty &&
      address.trim().isNotEmpty &&
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(normalizedEmail);
}
