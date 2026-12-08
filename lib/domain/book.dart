/// What the user writes down: income as it lands, money moved into the jar,
/// and tax paid out of it.
library;

import 'dates.dart';
import 'money.dart';
import 'tax_rules.dart';

enum EntryKind {
  /// A client paid. Carries what was withheld and what was set aside.
  income,

  /// Extra money moved into the jar to close a gap.
  topUp,

  /// Tax paid to the government.
  payment,
}

/// The taxes the jar saves for.
enum TaxKind {
  incomeTax('Income tax'),

  /// India, GST-registered only.
  gst('GST'),

  /// Philippines, graduated method only.
  percentageTax('Percentage tax');

  const TaxKind(this.label);

  final String label;
}

class Entry {
  const Entry({
    required this.id,
    required this.kind,
    required this.day,
    required this.amount,
    this.withheld = 0,
    this.gstCharged = false,
    this.setAside = 0,
    this.taxKind = TaxKind.incomeTax,
    this.forYear,
    this.note = '',
  });

  final String id;
  final EntryKind kind;
  final Day day;

  /// Income: the amount billed, before anything the client deducted, and
  /// including GST if it was charged. Top-up and payment: the amount moved.
  final int amount;

  /// Income only: tax the client deducted and paid to the government on the
  /// freelancer's behalf (TDS in India, creditable withholding tax on BIR
  /// Form 2307 in the Philippines).
  final int withheld;

  /// Income only: [amount] includes GST at the book's rate.
  final bool gstCharged;

  /// Income only: what was actually moved into the jar for this receipt.
  final int setAside;

  /// Payment only: which tax was paid.
  final TaxKind taxKind;

  /// Payment only: the start year of the tax year the payment is for. A
  /// return for one year is often paid in the next, so the date cannot say.
  final int? forYear;

  final String note;

  /// The tax year this entry counts towards.
  TaxYear taxYear(Country country) => kind == EntryKind.payment
      ? TaxYear(country, forYear ?? TaxYear.containing(country, day).startYear)
      : TaxYear.containing(country, day);

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'kind': kind.name,
    'day': day.iso,
    'amount': amount,
    if (kind == EntryKind.income) ...<String, Object?>{
      'withheld': withheld,
      'gstCharged': gstCharged,
      'setAside': setAside,
    },
    if (kind == EntryKind.payment) ...<String, Object?>{
      'taxKind': taxKind.name,
      'forYear': forYear,
    },
    if (note.isNotEmpty) 'note': note,
  };

  /// `null` for a record that cannot be trusted: a missing id, an unknown
  /// kind, a date that is not a date, or an amount outside the book's range.
  static Entry? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final day = json['day'] is String ? Day.tryParse(json['day'] as String) : null;
    final amount = _amount(json['amount']);
    final kind = _byName(EntryKind.values, json['kind']);
    if (id is! String || id.isEmpty || day == null) return null;
    if (kind == null || amount == null || amount == 0) return null;
    final withheld = _amount(json['withheld']) ?? 0;
    final forYear = json['forYear'];
    return Entry(
      id: id,
      kind: kind,
      day: day,
      amount: amount,
      withheld: withheld > amount ? amount : withheld,
      gstCharged: json['gstCharged'] == true,
      setAside: _amount(json['setAside']) ?? 0,
      taxKind: _byName(TaxKind.values, json['taxKind']) ?? TaxKind.incomeTax,
      forYear: forYear is int ? forYear : null,
      note: json['note'] is String ? json['note'] as String : '',
    );
  }
}

int? _amount(Object? v) => v is int && v >= 0 && v <= maxAmountMinor ? v : null;

T? _byName<T extends Enum>(List<T> values, Object? name) {
  for (final v in values) {
    if (v.name == name) return v;
  }
  return null;
}

/// One country's book: its rules and its entries, oldest first.
class Book {
  Book({required this.settings, List<Entry> entries = const <Entry>[]})
    : entries = List<Entry>.unmodifiable(_sorted(entries));

  factory Book.empty(Country country) =>
      Book(settings: TaxSettings.defaults(country));

  final TaxSettings settings;

  /// Sorted by day; entries on the same day keep the order they were added.
  final List<Entry> entries;

  Country get country => settings.country;

  static List<Entry> _sorted(List<Entry> entries) {
    final indexed = entries.indexed.toList()
      ..sort((a, b) {
        final byDay = a.$2.day.compareTo(b.$2.day);
        return byDay != 0 ? byDay : a.$1.compareTo(b.$1);
      });
    return <Entry>[for (final e in indexed) e.$2];
  }

  Book withSettings(TaxSettings next) => Book(settings: next, entries: entries);

  Book withEntry(Entry entry) => Book(
    settings: settings,
    entries: <Entry>[...entries.where((e) => e.id != entry.id), entry],
  );

  Book withoutEntry(String id) => Book(
    settings: settings,
    entries: entries.where((e) => e.id != id).toList(),
  );

  List<Entry> entriesIn(TaxYear year) =>
      entries.where((e) => e.taxYear(country) == year).toList();

  /// Every tax year that has at least one entry, oldest first.
  List<TaxYear> get years {
    final starts = <int>{for (final e in entries) e.taxYear(country).startYear}
        .toList()
      ..sort();
    return <TaxYear>[for (final y in starts) TaxYear(country, y)];
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'settings': settings.toJson(),
    'entries': <Object?>[for (final e in entries) e.toJson()],
  };

  factory Book.fromJson(Country country, Object? json) {
    if (json is! Map) return Book.empty(country);
    final raw = json['entries'];
    return Book(
      settings: TaxSettings.fromJson(country, json['settings']),
      entries: <Entry>[
        if (raw is List)
          for (final item in raw) ?Entry.fromJson(item),
      ],
    );
  }
}

/// Everything the app stores: one book per country and which one is open.
///
/// The books are separate because a rupee book and a peso book share nothing —
/// not the currency, not the tax year, not the rules.
class AppData {
  AppData({required this.active, Map<Country, Book> books = const {}})
    : books = <Country, Book>{
        for (final c in Country.values) c: books[c] ?? Book.empty(c),
      };

  factory AppData.empty() => AppData(active: Country.india);

  final Country active;
  final Map<Country, Book> books;

  Book get book => books[active]!;

  AppData withActive(Country country) => AppData(active: country, books: books);

  AppData withBook(Book next) => AppData(
    active: active,
    books: <Country, Book>{...books, next.country: next},
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'version': 1,
    'active': active.code,
    'books': <String, Object?>{
      for (final c in Country.values) c.code: books[c]!.toJson(),
    },
  };

  factory AppData.fromJson(Object? json) {
    if (json is! Map) return AppData.empty();
    final books = json['books'];
    return AppData(
      active: Country.fromCode(json['active']),
      books: <Country, Book>{
        for (final c in Country.values)
          c: Book.fromJson(c, books is Map ? books[c.code] : null),
      },
    );
  }
}
