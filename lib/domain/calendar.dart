/// The due dates as an iCalendar file.
///
/// The app cannot wake the phone up by itself, so the nagging between visits
/// is handed to the calendar the user already has: import this file once and
/// the phone's own calendar raises the alarms, offline.
library;

import 'deadlines.dart';

String _escape(String text) => text
    .replaceAll(r'\', r'\\')
    .replaceAll(';', r'\;')
    .replaceAll(',', r'\,')
    .replaceAll('\n', r'\n');

/// Folds a content line at 75 octets, as RFC 5545 asks. Counted in UTF-8
/// bytes, never splitting a character.
String _fold(String line) {
  final out = StringBuffer();
  var width = 0;
  for (final rune in line.runes) {
    final size = rune < 0x80
        ? 1
        : rune < 0x800
        ? 2
        : rune < 0x10000
        ? 3
        : 4;
    if (width + size > 75) {
      out.write('\r\n ');
      width = 1;
    }
    out.writeCharCode(rune);
    width += size;
  }
  return out.toString();
}

/// Builds an RFC 5545 calendar with one all-day event per deadline and two
/// alarms on each: [leadDays] before and the day before.
///
/// [stamp] is the creation time as `YYYYMMDDTHHMMSSZ`; it is passed in so the
/// output is the same for the same input.
String buildCalendar(
  List<Deadline> deadlines, {
  required int leadDays,
  required String stamp,
}) {
  final lines = <String>[
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//Open MSME//Tax Jar//EN',
    'CALSCALE:GREGORIAN',
    'X-WR-CALNAME:Tax Jar due dates',
  ];
  for (final d in deadlines) {
    final summary = _escape('${d.title} (${d.form})');
    lines.addAll(<String>[
      'BEGIN:VEVENT',
      'UID:${d.uid}@tax-jar.openmsme',
      'DTSTAMP:$stamp',
      'DTSTART;VALUE=DATE:${d.due.compact}',
      'DTEND;VALUE=DATE:${d.due.addDays(1).compact}',
      'SUMMARY:$summary',
      'DESCRIPTION:${_escape('Open Tax Jar for the amount. The date shown is '
          'the calendar date; check current rules for weekends and holidays.')}',
      'TRANSP:TRANSPARENT',
      for (final days in <int>{leadDays, 1}) ...<String>[
        'BEGIN:VALARM',
        'ACTION:DISPLAY',
        'DESCRIPTION:$summary',
        'TRIGGER:-P${days}D',
        'END:VALARM',
      ],
      'END:VEVENT',
    ]);
  }
  lines.add('END:VCALENDAR');
  return '${lines.map(_fold).join('\r\n')}\r\n';
}
