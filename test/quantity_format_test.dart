import 'package:flutter_test/flutter_test.dart';
import 'package:storeox/core/format/quantity_format.dart';

void main() {
  group('whole quantities keep their trailing zeros', () {
    test('grams and pieces (scale 1) are shown exactly as entered', () {
      expect(formatQuantity(500, 1), '500');
      expect(formatQuantity(100, 1), '100');
      expect(formatQuantity(1000, 1), '1000');
      expect(formatQuantity(250, 1), '250');
      expect(formatQuantity(50, 1), '50');
      expect(formatQuantity(10, 1), '10');
      expect(formatQuantity(505, 1), '505');
      expect(formatQuantity(1, 1), '1');
      expect(formatQuantity(0, 1), '0');
    });

    test('whole kilograms and litres (scale 1000) lose only the fraction', () {
      expect(formatQuantity(1000, 1000), '1');
      expect(formatQuantity(10000, 1000), '10');
      expect(formatQuantity(20000, 1000), '20');
      expect(formatQuantity(100000, 1000), '100');
    });
  });

  group('fractional quantities', () {
    test('trailing zeros after the point are dropped', () {
      expect(formatQuantity(500, 1000), '0.5');
      expect(formatQuantity(2500, 1000), '2.5');
      expect(formatQuantity(1250, 1000), '1.25');
      expect(formatQuantity(1005, 1000), '1.005');
      expect(formatQuantity(10500, 1000), '10.5');
    });

    test('amounts below the third decimal place round to a whole number', () {
      expect(formatQuantityAmount(0.0001), '0');
      expect(formatQuantityAmount(1.9999), '2');
    });

    test('negative amounts keep their sign', () {
      expect(formatQuantityAmount(-500), '-500');
      expect(formatQuantityAmount(-2.5), '-2.5');
    });
  });

  test('a zero scale is treated as one rather than dividing by zero', () {
    expect(formatQuantity(500, 0), '500');
  });

  test('the unit code is appended after a single space', () {
    expect(formatQuantityWithUnit(500, 1, 'g'), '500 g');
    expect(formatQuantityWithUnit(2500, 1000, 'kg'), '2.5 kg');
    expect(formatQuantityWithUnit(1000, 1, 'ml'), '1000 ml');
  });
}
