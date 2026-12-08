/// The book as a CSV file — the user's own backup, and something to hand an
/// accountant.
library;

import 'book.dart';
import 'jar.dart';
import 'money.dart';

String _cell(String text) {
  // A leading =, +, - or @ would be run as a formula by a spreadsheet.
  final safe = RegExp(r'^[=+\-@\t\r]').hasMatch(text) ? "'$text" : text;
  return RegExp(r'[",\n\r]').hasMatch(safe)
      ? '"${safe.replaceAll('"', '""')}"'
      : safe;
}

/// One row per entry, oldest first. Amounts are plain decimals in the book's
/// currency.
String bookToCsv(Book book) {
  final s = book.settings;
  final rows = <List<String>>[
    <String>[
      'date',
      'type',
      'tax_year',
      'amount_${s.country.currency.code}',
      'gst_included',
      'tax_withheld_by_client',
      'set_aside',
      'tax_paid',
      'note',
    ],
    for (final e in book.entries)
      <String>[
        e.day.iso,
        switch (e.kind) {
          EntryKind.income => 'income',
          EntryKind.topUp => 'jar top-up',
          EntryKind.payment => 'tax paid',
        },
        e.taxYear(book.country).label,
        minorToDecimal(e.amount),
        e.kind == EntryKind.income ? minorToDecimal(gstOf(e, s)) : '',
        e.kind == EntryKind.income ? minorToDecimal(e.withheld) : '',
        e.kind == EntryKind.income ? minorToDecimal(e.setAside) : '',
        e.kind == EntryKind.payment ? e.taxKind.label : '',
        e.note,
      ],
  ];
  return '${rows.map((r) => r.map(_cell).join(',')).join('\r\n')}\r\n';
}
