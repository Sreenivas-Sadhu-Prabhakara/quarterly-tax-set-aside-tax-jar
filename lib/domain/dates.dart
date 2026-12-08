/// Calendar days and tax years, with no clock and no time zone.
///
/// A due date is a day on the wall calendar, so the domain works in [Day]s
/// and never in instants.
library;

import 'tax_rules.dart';

const List<String> _monthNames = <String>[
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// One calendar day.
class Day implements Comparable<Day> {
  /// Out-of-range parts roll over like a calendar: month 13 is January of the
  /// next year, and day 31 of a 30-day month is the 1st of the next.
  factory Day(int year, int month, int day) {
    final d = DateTime.utc(year, month, day);
    return Day._(d.year, d.month, d.day);
  }

  const Day._(this.year, this.month, this.day);

  factory Day.fromDateTime(DateTime at) => Day._(at.year, at.month, at.day);

  /// Parses strict `YYYY-MM-DD`; `null` for anything else, including a day
  /// that does not exist (`2026-02-30`).
  static Day? tryParse(String text) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text.trim());
    if (m == null) return null;
    final y = int.parse(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    final d = int.parse(m.group(3)!);
    final day = Day(y, mo, d);
    return day.year == y && day.month == mo && day.day == d ? day : null;
  }

  final int year;
  final int month;
  final int day;

  /// The last day of [month] in [year], or [day] if the month is long enough.
  /// Used for "day 30 of the month" in February.
  static Day clamped(int year, int month, int day) {
    final first = Day(year, month, 1);
    final last = Day(first.year, first.month + 1, 0);
    return day > last.day ? last : Day(first.year, first.month, day);
  }

  DateTime get _utc => DateTime.utc(year, month, day);

  Day addDays(int days) => Day(year, month, day + days);

  /// Whole days from this day to [other]; negative when [other] is earlier.
  int daysUntil(Day other) => other._utc.difference(_utc).inDays;

  bool isBefore(Day other) => compareTo(other) < 0;
  bool isAfter(Day other) => compareTo(other) > 0;

  String get iso =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-'
      '${day.toString().padLeft(2, '0')}';

  /// `15 Mar 2027`.
  String get label => '$day ${_monthNames[month - 1]} $year';

  /// `YYYYMMDD`, the form a calendar file wants.
  String get compact => iso.replaceAll('-', '');

  @override
  int compareTo(Day other) => iso.compareTo(other.iso);

  @override
  bool operator ==(Object other) => other is Day && other.iso == iso;

  @override
  int get hashCode => iso.hashCode;

  @override
  String toString() => iso;
}

/// One quarter of a tax year.
class Quarter {
  const Quarter(this.number, this.start, this.end);

  /// 1 to 4, counted from the start of the tax year.
  final int number;
  final Day start;
  final Day end;
}

/// A tax year: April to March in India, January to December in the
/// Philippines.
class TaxYear {
  const TaxYear(this.country, this.startYear);

  /// The tax year that [day] falls in.
  factory TaxYear.containing(Country country, Day day) {
    final first = country.firstMonth;
    return TaxYear(country, day.month >= first ? day.year : day.year - 1);
  }

  final Country country;

  /// The calendar year the tax year starts in.
  final int startYear;

  Day get start => Day(startYear, country.firstMonth, 1);
  Day get end => Day(startYear + 1, country.firstMonth, 0);

  bool contains(Day day) => !day.isBefore(start) && !day.isAfter(end);

  /// `FY 2026-27` for India, `2026` for the Philippines.
  String get label => country == Country.india
      ? 'FY $startYear-${((startYear + 1) % 100).toString().padLeft(2, '0')}'
      : '$startYear';

  List<Quarter> get quarters => <Quarter>[
    for (var q = 0; q < 4; q++)
      Quarter(
        q + 1,
        Day(startYear, country.firstMonth + q * 3, 1),
        Day(startYear, country.firstMonth + q * 3 + 3, 0),
      ),
  ];

  TaxYear get previous => TaxYear(country, startYear - 1);
  TaxYear get next => TaxYear(country, startYear + 1);

  @override
  bool operator ==(Object other) =>
      other is TaxYear &&
      other.country == country &&
      other.startYear == startYear;

  @override
  int get hashCode => Object.hash(country, startYear);
}
