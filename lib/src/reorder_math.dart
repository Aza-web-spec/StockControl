import 'dart:math' as math;

/// Computes replenishment demand over a lead time from a 30 calendar day mean.
double recommendedQuantity({
  required double totalUsageLast30Days,
  required double leadTimeDays,
  required double safetyStock,
  required double currentStock,
  required double incomingStock,
  required bool discrete,
}) {
  final raw = math.max(
    0.0,
    totalUsageLast30Days / 30 * leadTimeDays +
        safetyStock -
        currentStock -
        incomingStock,
  );
  return discrete ? raw.ceilToDouble() : raw;
}

bool isValidOperationQuantity(double? quantity) =>
    quantity != null && quantity.isFinite && quantity > 0;
