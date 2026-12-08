import 'package:flutter_test/flutter_test.dart';
import 'package:tax_jar/domain/dates.dart';
import 'package:tax_jar/domain/tax_rules.dart';

void main() {
  test('a day parses strictly and rejects dates that do not exist', () {
    expect(Day.tryParse('2026-08-15'), Day(2026, 8, 15));
    expect(Day.tryParse('2026-02-30'), isNull);
    expect(Day.tryParse('2026-8-15'), isNull);
    expect(Day.tryParse('15/08/2026'), isNull);
    expect(Day(2026, 8, 15).iso, '2026-08-15');
    expect(Day(2027, 3, 15).label, '15 Mar 2027');
    expect(Day(2026, 12, 31).compact, '20261231');
  });

  test('day arithmetic crosses months, years and leap days', () {
    expect(Day(2026, 12, 31).addDays(25), Day(2027, 1, 25));
    expect(Day(2028, 2, 28).addDays(1), Day(2028, 2, 29));
    expect(Day(2026, 3, 1).daysUntil(Day(2026, 3, 15)), 14);
    expect(Day(2026, 3, 15).daysUntil(Day(2026, 3, 1)), -14);
    expect(Day(2026, 13, 1), Day(2027, 1, 1));
    expect(Day.clamped(2027, 2, 30), Day(2027, 2, 28));
    expect(Day.clamped(2027, 13, 20), Day(2028, 1, 20));
  });

  test('the Indian tax year runs April to March', () {
    final fy = TaxYear.containing(Country.india, Day(2027, 3, 31));
    expect(fy.startYear, 2026);
    expect(fy.label, 'FY 2026-27');
    expect(fy.start, Day(2026, 4, 1));
    expect(fy.end, Day(2027, 3, 31));
    expect(TaxYear.containing(Country.india, Day(2027, 4, 1)).startYear, 2027);
    expect(const TaxYear(Country.india, 1999).label, 'FY 1999-00');
    expect(fy.contains(Day(2026, 4, 1)), isTrue);
    expect(fy.contains(Day(2026, 3, 31)), isFalse);
  });

  test('the Philippine tax year is the calendar year', () {
    final y = TaxYear.containing(Country.philippines, Day(2026, 12, 8));
    expect(y.label, '2026');
    expect(y.start, Day(2026, 1, 1));
    expect(y.end, Day(2026, 12, 31));
    expect(y.next.startYear, 2027);
    expect(y.previous, const TaxYear(Country.philippines, 2025));
  });

  test('quarters cover the year without gaps', () {
    for (final country in Country.values) {
      final year = TaxYear(country, 2027);
      final q = year.quarters;
      expect(q.length, 4);
      expect(q.first.start, year.start);
      expect(q.last.end, year.end);
      for (var i = 1; i < 4; i++) {
        expect(q[i].start, q[i - 1].end.addDays(1));
      }
    }
    final inQ = const TaxYear(Country.india, 2026).quarters;
    expect(inQ[0].end, Day(2026, 6, 30));
    expect(inQ[3].start, Day(2027, 1, 1));
  });
}
