import 'package:flutter_test/flutter_test.dart';
import 'package:stock_control/src/reorder_math.dart';
import 'package:stock_control/src/operation_id.dart';

void main() {
  group('purchase recommendation', () {
    test('uses all 30 days, lead time, safety stock and incoming orders', () {
      expect(
        recommendedQuantity(
          totalUsageLast30Days: 360,
          leadTimeDays: 7,
          safetyStock: 10,
          currentStock: 35,
          incomingStock: 20,
          discrete: true,
        ),
        39,
      );
    });
    test('rounds discrete stock up', () {
      expect(
        recommendedQuantity(
          totalUsageLast30Days: 31,
          leadTimeDays: 5,
          safetyStock: 0,
          currentStock: 0,
          incomingStock: 0,
          discrete: true,
        ),
        6,
      );
    });
    test('preserves fractional units', () {
      expect(
        recommendedQuantity(
          totalUsageLast30Days: 30,
          leadTimeDays: 2,
          safetyStock: 0.25,
          currentStock: 0.5,
          incomingStock: 0.1,
          discrete: false,
        ),
        closeTo(1.65, 1e-9),
      );
    });
    test('never recommends a negative quantity', () {
      expect(
        recommendedQuantity(
          totalUsageLast30Days: 0,
          leadTimeDays: 5,
          safetyStock: 1,
          currentStock: 10,
          incomingStock: 3,
          discrete: false,
        ),
        0,
      );
    });
  });

  group('operation quantity validation', () {
    test(
      'accepts finite positive quantities',
      () => expect(isValidOperationQuantity(0.01), isTrue),
    );
    test('rejects zero, negative and non-finite quantities', () {
      expect(isValidOperationQuantity(0), isFalse);
      expect(isValidOperationQuantity(-1), isFalse);
      expect(isValidOperationQuantity(double.infinity), isFalse);
      expect(isValidOperationQuantity(null), isFalse);
    });
  });

  test('operation identifiers are formatted as UUID v4', () {
    final id = newOperationId();
    expect(
      RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      ).hasMatch(id),
      isTrue,
    );
  });
}
