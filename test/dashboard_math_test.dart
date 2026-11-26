import 'package:flutter_test/flutter_test.dart';
import 'package:stock_control/src/dashboard_math.dart';

void main() {
  group('dashboard movement periods', () {
    final start = DateTime(2026, 11, 1);

    test('groups daily movements into seven buckets over a week', () {
      final totals = groupMovementQuantities(
        [
          {'created_at': '2026-11-01T10:00:00Z', 'quantity': '2'},
          {'created_at': '2026-11-02T10:00:00Z', 'quantity': 3},
          {'created_at': '2026-11-07T10:00:00Z', 'quantity': 4},
        ],
        startDate: start,
        rangeDays: 7,
      );

      expect(totals, [2, 3, 0, 0, 0, 0, 4]);
    });

    test('groups a longer date range and ignores records outside it', () {
      final totals = groupMovementQuantities(
        [
          {'created_at': '2026-10-31T18:59:59Z', 'quantity': 100},
          {'created_at': '2026-11-01T10:00:00Z', 'quantity': 5},
          {'created_at': '2026-11-30T10:00:00Z', 'quantity': 7},
          {'created_at': '2026-12-01T00:00:00Z', 'quantity': 100},
        ],
        startDate: start,
        rangeDays: 30,
      );

      expect(totals.first, 5);
      expect(totals.last, 7);
      expect(totals.reduce((a, b) => a + b), 12);
    });

    test('ignores malformed dates and non-finite quantities', () {
      final totals = groupMovementQuantities(
        [
          {'created_at': 'bad', 'quantity': 4},
          {'created_at': '2026-11-02T10:00:00Z', 'quantity': 'Infinity'},
        ],
        startDate: start,
        rangeDays: 7,
      );

      expect(totals, everyElement(0));
    });

    test('rejects an empty or invalid chart range', () {
      expect(
        () => groupMovementQuantities([], startDate: start, rangeDays: 0),
        throwsArgumentError,
      );
    });
  });
}
