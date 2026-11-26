List<double> groupMovementQuantities(
  Iterable<Map<String, dynamic>> movements, {
  required DateTime startDate,
  required int rangeDays,
  int bucketCount = 7,
}) {
  if (rangeDays < 1 || bucketCount < 1) {
    throw ArgumentError('Range and bucket count must be positive.');
  }
  final start = DateTime(startDate.year, startDate.month, startDate.day);
  final totals = List<double>.filled(bucketCount, 0);
  for (final movement in movements) {
    final date = DateTime.tryParse('${movement['created_at']}')?.toLocal();
    final quantity = double.tryParse('${movement['quantity']}');
    if (date == null || quantity == null || !quantity.isFinite) continue;
    final day = DateTime(
      date.year,
      date.month,
      date.day,
    ).difference(start).inDays;
    if (day < 0 || day >= rangeDays) continue;
    final bucket = (day * bucketCount ~/ rangeDays).clamp(0, bucketCount - 1);
    totals[bucket] += quantity;
  }
  return totals;
}
