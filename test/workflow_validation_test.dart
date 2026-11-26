import 'package:flutter_test/flutter_test.dart';
import 'package:stock_control/src/workflow_validation.dart';

void main() {
  group('workflow input validation', () {
    test('accepts only finite positive quantities', () {
      expect(parsePositiveFinite('2.5'), 2.5);
      expect(parsePositiveFinite('0'), isNull);
      expect(parsePositiveFinite('-1'), isNull);
      expect(parsePositiveFinite('NaN'), isNull);
      expect(parsePositiveFinite('Infinity'), isNull);
    });

    test('allows a zero inventory count but rejects invalid values', () {
      expect(parseNonNegativeFinite('0'), 0);
      expect(parseNonNegativeFinite(' 3.25 '), 3.25);
      expect(parseNonNegativeFinite('-0.01'), isNull);
      expect(parseNonNegativeFinite('Infinity'), isNull);
    });

    test('rejects duplicate products in a multi-line workflow', () {
      expect(hasUniqueIds(['product-a', 'product-b']), isTrue);
      expect(hasUniqueIds(['product-a', 'product-a']), isFalse);
      expect(hasUniqueIds([]), isTrue);
    });

    test('requires all supplier details and a well-formed email', () {
      final valid = {
        'name': 'Supply Co',
        'contact': 'Alex Sample',
        'email': 'alex@example.invalid',
        'phone': '+70000000000',
        'address': 'Fictional road 1',
      };
      expect(
        isValidSupplierDraft(
          name: valid['name']!,
          contact: valid['contact']!,
          email: valid['email']!,
          phone: valid['phone']!,
          address: valid['address']!,
        ),
        isTrue,
      );
      expect(
        isValidSupplierDraft(
          name: valid['name']!,
          contact: valid['contact']!,
          email: 'not-an-email',
          phone: valid['phone']!,
          address: valid['address']!,
        ),
        isFalse,
      );
      expect(
        isValidSupplierDraft(
          name: '  ',
          contact: valid['contact']!,
          email: valid['email']!,
          phone: valid['phone']!,
          address: valid['address']!,
        ),
        isFalse,
      );
    });
  });
}
