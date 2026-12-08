import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tax_jar/domain/book.dart';
import 'package:tax_jar/domain/dates.dart';
import 'package:tax_jar/domain/tax_rules.dart';

import 'support.dart';

void main() {
  test('everything survives a round trip through the stored JSON', () {
    final inBook = bookOf(
      india.copyWith(
        gstRegistered: true,
        gstFrequency: GstFrequency.quarterly,
        gstDueDay: 22,
        schedule: InSchedule.regular,
        annualEstimate: units(3000000),
        leadDays: 21,
      ),
      <Entry>[
        income(
          Day(2026, 5, 2),
          118000,
          gst: true,
          withheld: 10000,
          setAside: 25000,
          note: 'Acme',
        ),
        topUp(Day(2026, 6, 1), 500),
        payment(Day(2027, 4, 14), 20000, TaxKind.gst, 2026),
      ],
    );
    final data = AppData(
      active: Country.philippines,
      books: <Country, Book>{Country.india: inBook},
    );
    final back = AppData.fromJson(jsonDecode(jsonEncode(data.toJson())));

    expect(back.active, Country.philippines);
    expect(back.toJson(), data.toJson());
    final b = back.books[Country.india]!;
    expect(b.entries.length, 3);
    expect(b.entries.last.forYear, 2026);
    expect(b.entries.last.taxYear(Country.india).label, 'FY 2026-27');
    expect(b.settings.gstDueDay, 22);
    expect(b.settings.slabs.length, india.slabs.length);
    expect(back.book.country, Country.philippines);
    expect(back.book.entries, isEmpty);
  });

  test('damaged records are dropped, not guessed at', () {
    final book = Book.fromJson(Country.india, <String, Object?>{
      'settings': <String, Object?>{'cessBp': 'four', 'leadDays': 999},
      'entries': <Object?>[
        <String, Object?>{'id': 'ok', 'kind': 'income', 'day': '2026-05-02', 'amount': 100},
        <String, Object?>{'id': 'a', 'kind': 'income', 'day': '2026-02-30', 'amount': 100},
        <String, Object?>{'id': 'b', 'kind': 'gift', 'day': '2026-05-02', 'amount': 100},
        <String, Object?>{'id': 'c', 'kind': 'income', 'day': '2026-05-02', 'amount': -1},
        <String, Object?>{'id': 'd', 'kind': 'income', 'day': '2026-05-02', 'amount': 1.5},
        <String, Object?>{'id': '', 'kind': 'income', 'day': '2026-05-02', 'amount': 100},
        'nonsense',
      ],
    });
    expect(book.entries.map((e) => e.id), <String>['ok']);
    expect(book.settings.cessBp, 400, reason: 'bad value → starting value');
    expect(book.settings.leadDays, 60, reason: 'clamped');
  });

  test('withholding can never exceed the amount it was withheld from', () {
    final e = Entry.fromJson(<String, Object?>{
      'id': 'x', 'kind': 'income', 'day': '2026-05-02', //
      'amount': 100, 'withheld': 500,
    });
    expect(e!.withheld, 100);
  });

  test('a file that is not a jar opens as an empty one', () {
    expect(AppData.fromJson('hello').book.entries, isEmpty);
    expect(AppData.fromJson(null).active, Country.india);
    expect(AppData.fromJson(<String, Object?>{'books': 3}).books.length, 2);
  });

  test('entries sort by day and keep typing order within a day', () {
    final a = income(Day(2026, 5, 2), 1, note: 'a');
    final b = income(Day(2026, 5, 1), 1, note: 'b');
    final c = income(Day(2026, 5, 2), 1, note: 'c');
    final book = bookOf(india, <Entry>[a, b, c]);
    expect(book.entries.map((e) => e.note).join(), 'bac');
    expect(book.withoutEntry(a.id).entries.map((e) => e.note).join(), 'bc');
  });

  test('saving an entry with a known id replaces it', () {
    final a = income(Day(2026, 5, 2), 100);
    final edited = Entry(
      id: a.id,
      kind: EntryKind.income,
      day: a.day,
      amount: units(250),
    );
    final book = bookOf(india, <Entry>[a]).withEntry(edited);
    expect(book.entries.single.amount, units(250));
  });

  test('the starting slabs can be written out and read back', () {
    for (final country in Country.values) {
      final s = TaxSettings.defaults(country);
      final text = slabsToText(s.slabs);
      final back = parseSlabs(text)!;
      expect(back.map((x) => x.from), s.slabs.map((x) => x.from));
      expect(back.map((x) => x.rateBp), s.slabs.map((x) => x.rateBp));
    }
    expect(
      slabsToText(india.slabs),
      '0:0, 400000:5, 800000:10, 1200000:15, 1600000:20, 2000000:25, '
      '2400000:30',
    );
  });

  test('slab text that does not make a rate table is refused', () {
    expect(parseSlabs(''), isNull);
    expect(parseSlabs('100:5'), isNull, reason: 'must start at 0');
    expect(parseSlabs('0:0, 500:5, 400:10'), isNull, reason: 'must rise');
    expect(parseSlabs('0:0, 500:120'), isNull, reason: 'rate over 100%');
    expect(parseSlabs('0:0, 500'), isNull);
    expect(parseSlabs('0:0; 250000:15\n400000:20')!.length, 3);
  });
}
