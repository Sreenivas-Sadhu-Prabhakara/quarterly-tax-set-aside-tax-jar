import 'package:tax_jar/domain/book.dart';
import 'package:tax_jar/domain/dates.dart';
import 'package:tax_jar/domain/money.dart';
import 'package:tax_jar/domain/tax_rules.dart';

/// Whole major units to minor units, so tests read like the tax tables.
int units(int major) => major * minorPerMajor;

int _next = 0;

Entry income(
  Day day,
  int major, {
  int withheld = 0,
  bool gst = false,
  int setAside = 0,
  String note = '',
}) => Entry(
  id: 'i${_next++}',
  kind: EntryKind.income,
  day: day,
  amount: units(major),
  withheld: units(withheld),
  gstCharged: gst,
  setAside: units(setAside),
  note: note,
);

Entry payment(Day day, int major, TaxKind kind, int forYear) => Entry(
  id: 'p${_next++}',
  kind: EntryKind.payment,
  day: day,
  amount: units(major),
  taxKind: kind,
  forYear: forYear,
);

Entry topUp(Day day, int major) => Entry(
  id: 't${_next++}',
  kind: EntryKind.topUp,
  day: day,
  amount: units(major),
);

Book bookOf(TaxSettings settings, List<Entry> entries) =>
    Book(settings: settings, entries: entries);

final TaxSettings india = TaxSettings.defaults(Country.india);
final TaxSettings ph8 = TaxSettings.defaults(Country.philippines);
final TaxSettings phGraduated = ph8.copyWith(phMethod: PhMethod.graduated);
