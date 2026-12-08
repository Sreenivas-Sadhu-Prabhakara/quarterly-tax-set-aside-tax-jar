import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tax_jar/domain/book.dart';
import 'package:tax_jar/domain/calendar.dart';
import 'package:tax_jar/domain/dates.dart';
import 'package:tax_jar/domain/deadlines.dart';
import 'package:tax_jar/domain/export.dart';
import 'package:tax_jar/domain/tax_rules.dart';

import 'support.dart';

void main() {
  group('calendar file', () {
    final deadlines = deadlinesFor(
      phGraduated,
      const TaxYear(Country.philippines, 2026),
    );
    final ics = buildCalendar(
      deadlines,
      leadDays: 14,
      stamp: '20260101T000000Z',
    );

    test('one all-day event per deadline, with two alarms each', () {
      expect('BEGIN:VEVENT'.allMatches(ics).length, 8);
      expect('END:VEVENT'.allMatches(ics).length, 8);
      expect('TRIGGER:-P14D'.allMatches(ics).length, 8);
      expect('TRIGGER:-P1D'.allMatches(ics).length, 8);
      expect(ics, startsWith('BEGIN:VCALENDAR\r\nVERSION:2.0\r\n'));
      expect(ics, endsWith('END:VCALENDAR\r\n'));
      expect(ics, contains('DTSTART;VALUE=DATE:20260515'));
      expect(ics, contains('DTEND;VALUE=DATE:20260516'));
      expect(ics, contains('UID:incomeTax-2026-05-15@tax-jar.openmsme'));
      expect(ics, contains('UID:percentageTax-2027-01-25@tax-jar.openmsme'));
    });

    test('every line ends CRLF and fits in 75 octets', () {
      expect(ics.replaceAll('\r\n', ''), isNot(contains('\n')));
      for (final line in ics.split('\r\n')) {
        expect(utf8.encode(line).length, lessThanOrEqualTo(75), reason: line);
      }
    });

    test('folded lines unfold to the full text, with commas escaped', () {
      final unfolded = ics.replaceAll('\r\n ', '');
      expect(
        unfolded,
        contains(
          'SUMMARY:Quarterly income tax return — 1st quarter '
          '(BIR Form 1701Q)',
        ),
      );
      final india = deadlinesFor(
        TaxSettings.defaults(Country.india),
        const TaxYear(Country.india, 2026),
      );
      final one = buildCalendar(india, leadDays: 1, stamp: '20260101T000000Z');
      expect('BEGIN:VALARM'.allMatches(one).length, 1, reason: 'no duplicate');
      expect(one, contains('DTSTART;VALUE=DATE:20270315'));
      expect(one.replaceAll('\r\n ', ''), contains(r'rules for weekends'));
    });

    test('an empty list is still a valid calendar', () {
      final empty = buildCalendar(
        const <Deadline>[],
        leadDays: 14,
        stamp: '20260101T000000Z',
      );
      expect(empty, contains('BEGIN:VCALENDAR'));
      expect(empty, isNot(contains('VEVENT')));
    });
  });

  group('CSV export', () {
    test('one row per entry, oldest first, amounts as plain decimals', () {
      final book = bookOf(india.copyWith(gstRegistered: true), <Entry>[
        payment(Day(2027, 3, 14), 20000, TaxKind.incomeTax, 2026),
        income(
          Day(2026, 5, 2),
          118000,
          gst: true,
          withheld: 10000,
          setAside: 25000,
          note: 'Acme, May retainer',
        ),
        topUp(Day(2026, 6, 1), 500),
      ]);
      final rows = bookToCsv(book).trimRight().split('\r\n');
      expect(
        rows[0],
        'date,type,tax_year,amount_INR,gst_included,tax_withheld_by_client,'
        'set_aside,tax_paid,note',
      );
      expect(
        rows[1],
        '2026-05-02,income,FY 2026-27,118000.00,18000.00,10000.00,25000.00,,'
        '"Acme, May retainer"',
      );
      expect(rows[2], '2026-06-01,jar top-up,FY 2026-27,500.00,,,,,');
      expect(rows[3], '2027-03-14,tax paid,FY 2026-27,20000.00,,,,Income tax,');
      expect(rows.length, 4);
    });

    test('a note cannot smuggle a formula or break a row', () {
      final book = bookOf(ph8, <Entry>[
        income(Day(2026, 5, 2), 100, note: '=HYPERLINK("http://x")'),
        income(Day(2026, 5, 3), 100, note: 'two\nlines'),
      ]);
      final csv = bookToCsv(book);
      expect(csv, contains('"\'=HYPERLINK(""http://x"")"'));
      expect(csv, contains('"two\nlines"'));
      expect(csv, contains('amount_PHP'));
    });
  });
}
