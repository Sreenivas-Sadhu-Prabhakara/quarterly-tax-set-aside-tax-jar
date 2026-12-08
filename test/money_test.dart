import 'package:flutter_test/flutter_test.dart';
import 'package:tax_jar/domain/money.dart';

void main() {
  test('rupees group the Indian way, pesos the western way', () {
    expect(formatMoney(12345678900, Currency.inr), '₹12,34,56,789');
    expect(formatMoney(12345678900, Currency.php), '₱123,456,789');
    expect(formatMoney(20050, Currency.php), '₱200.50');
    expect(formatMoney(-5000, Currency.inr), '-₹50');
    expect(formatMoney(0, Currency.inr), '₹0');
  });

  test('typed amounts are read exactly or not at all', () {
    expect(parseMoney('200'), 20000);
    expect(parseMoney('1,18,000'), 11800000);
    expect(parseMoney('₱ 200.5'), 20050);
    expect(parseMoney('0.07'), 7);
    expect(parseMoney(''), isNull);
    expect(parseMoney('-5'), isNull);
    expect(parseMoney('12.345'), isNull, reason: 'never silently rounded');
    expect(parseMoney('abc'), isNull);
    expect(parseMoney('1000000000'), 100000000000);
    expect(parseMoney('1000000000.01'), isNull, reason: 'over the cap');
  });

  test('what is shown in a field reads back as the same amount', () {
    for (final minor in <int>[0, 7, 20000, 20050, 99999999]) {
      expect(parseMoney(minorToInput(minor)), minor);
    }
    expect(minorToDecimal(20000), '200.00');
    expect(minorToDecimal(-7), '-0.07');
  });

  test('percentages become basis points and back', () {
    expect(parseRateBp('18'), 1800);
    expect(parseRateBp('7.5%'), 750);
    expect(parseRateBp('0'), 0);
    expect(parseRateBp('100'), 10000);
    expect(parseRateBp('100.01'), isNull);
    expect(parseRateBp('x'), isNull);
    expect(bpToInput(1800), '18');
    expect(bpToInput(750), '7.5');
    expect(bpToInput(125), '1.25');
    expect(bpToInput(5), '0.05');
  });

  test('pctOf rounds half up to the minor unit', () {
    expect(pctOf(10000, 1800), 1800);
    expect(pctOf(1, 5000), 1); // 0.5 → 1
    expect(pctOf(1, 4999), 0);
    expect(pctOf(333, 300), 10); // 9.99 → 10
    expect(pctOf(maxAmountMinor, fullBp), maxAmountMinor);
  });

  test('mulDiv is exact where a plain product would overflow', () {
    expect(mulDiv(10920000, 100000000, 300000000), 3640000);
    expect(mulDiv(maxAmountMinor, maxAmountMinor, maxAmountMinor), maxAmountMinor);
    expect(mulDiv(1, 1, 2), 1); // half up
    expect(mulDiv(1, 1, 3), 0);
  });
}
