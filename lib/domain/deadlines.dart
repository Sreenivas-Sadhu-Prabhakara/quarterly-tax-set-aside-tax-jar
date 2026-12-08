/// Due dates, what each one needs, and when to nag.
library;

import 'book.dart';
import 'dates.dart';
import 'jar.dart';
import 'money.dart';
import 'tax_rules.dart';

/// One date by which a tax has to be paid or a return filed.
class Deadline {
  const Deadline({
    required this.kind,
    required this.due,
    required this.title,
    required this.form,
    required this.periodEnd,
    this.shareBp = fullBp,
    this.safeHarbourBp = 0,
    this.interestMonths = 0,
    this.fileEvenIfNil = false,
  });

  final TaxKind kind;
  final Day due;

  /// What it is, in plain words: `Advance tax — 2nd instalment`.
  final String title;

  /// The return or challan it is paid on, e.g. `BIR Form 1701Q`.
  final String form;

  /// Income up to this day counts towards the amount.
  final Day periodEnd;

  /// Indian advance tax: the cumulative share of the year's tax due by now.
  final int shareBp;

  /// Indian advance tax: having paid this share by the due date avoids
  /// interest on the instalment even though it is less than [shareBp].
  final int safeHarbourBp;

  /// Indian advance tax: months of interest a shortfall on this date costs.
  final int interestMonths;

  /// The return has to be filed even when there is nothing to pay.
  final bool fileEvenIfNil;

  /// Stable across runs, so a re-imported calendar updates instead of
  /// duplicating.
  String get uid => '${kind.name}-${due.iso}';
}

const List<String> _ordinals = <String>['1st', '2nd', '3rd', '4th'];
const List<String> _months = <String>[
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _span(Quarter q) =>
    '${_months[q.start.month - 1]}–${_months[q.end.month - 1]} ${q.end.year}';

/// Every due date of [year] under [s], in date order.
///
/// These are the calendar dates. When one falls on a weekend or public
/// holiday the legal date usually moves to the next working day; the app does
/// not know the holiday list, so it shows the earlier, safer date.
List<Deadline> deadlinesFor(TaxSettings s, TaxYear year) {
  final y = year.startYear;
  final quarters = year.quarters;
  final out = <Deadline>[];

  switch (s.country) {
    case Country.india:
      if (s.schedule == InSchedule.presumptive) {
        out.add(
          Deadline(
            kind: TaxKind.incomeTax,
            due: Day(y + 1, 3, 15),
            title: 'Advance tax — whole amount (presumptive scheme)',
            form: 'Challan ITNS 280',
            periodEnd: year.end,
            interestMonths: 1,
          ),
        );
      } else {
        const shares = <int>[1500, 4500, 7500, fullBp];
        const safe = <int>[1200, 3600, 0, 0];
        final dues = <Day>[
          Day(y, 6, 15),
          Day(y, 9, 15),
          Day(y, 12, 15),
          Day(y + 1, 3, 15),
        ];
        for (var i = 0; i < 4; i++) {
          out.add(
            Deadline(
              kind: TaxKind.incomeTax,
              due: dues[i],
              title:
                  'Advance tax — ${_ordinals[i]} instalment '
                  '(${shares[i] ~/ 100}% of the year)',
              form: 'Challan ITNS 280',
              periodEnd: year.end,
              shareBp: shares[i],
              safeHarbourBp: safe[i],
              interestMonths: i < 3 ? 3 : 1,
            ),
          );
        }
      }
      if (s.gstRegistered) {
        if (s.gstFrequency == GstFrequency.quarterly) {
          for (final q in quarters) {
            out.add(
              Deadline(
                kind: TaxKind.gst,
                due: Day.clamped(q.end.year, q.end.month + 1, s.gstDueDay),
                title: 'GST return and payment — ${_span(q)}',
                form: 'GSTR-3B (quarterly)',
                periodEnd: q.end,
                fileEvenIfNil: true,
              ),
            );
          }
        } else {
          for (var m = 0; m < 12; m++) {
            final end = Day(y, 4 + m + 1, 0);
            out.add(
              Deadline(
                kind: TaxKind.gst,
                due: Day.clamped(end.year, end.month + 1, s.gstDueDay),
                title:
                    'GST return and payment — '
                    '${_months[end.month - 1]} ${end.year}',
                form: 'GSTR-3B',
                periodEnd: end,
                fileEvenIfNil: true,
              ),
            );
          }
        }
      }
    case Country.philippines:
      const incomeDue = <(int, int)>[(5, 15), (8, 15), (11, 15)];
      for (var i = 0; i < 3; i++) {
        out.add(
          Deadline(
            kind: TaxKind.incomeTax,
            due: Day(y, incomeDue[i].$1, incomeDue[i].$2),
            title: 'Quarterly income tax return — ${_ordinals[i]} quarter',
            form: 'BIR Form 1701Q',
            periodEnd: quarters[i].end,
            fileEvenIfNil: true,
          ),
        );
      }
      out.add(
        Deadline(
          kind: TaxKind.incomeTax,
          due: Day(y + 1, 4, 15),
          title: 'Annual income tax return — $y',
          form: 'BIR Form 1701 / 1701A',
          periodEnd: year.end,
          fileEvenIfNil: true,
        ),
      );
      if (s.chargesPercentageTax) {
        for (final q in quarters) {
          out.add(
            Deadline(
              kind: TaxKind.percentageTax,
              // Within 25 days after the quarter closes.
              due: q.end.addDays(25),
              title: 'Quarterly percentage tax — ${_ordinals[q.number - 1]} '
                  'quarter',
              form: 'BIR Form 2551Q',
              periodEnd: q.end,
              fileEvenIfNil: true,
            ),
          );
        }
      }
  }
  out.sort((a, b) => a.due.compareTo(b.due));
  return out;
}

enum DeadlineState {
  /// Nothing left to pay and either paid or past.
  done,

  /// Further away than the reminder lead time.
  upcoming,

  /// Inside the reminder lead time.
  dueSoon,

  /// Past, with money still to pay.
  overdue,
}

/// A deadline measured against the book.
class DeadlineStatus {
  const DeadlineStatus({
    required this.deadline,
    required this.required,
    required this.paid,
    required this.daysLeft,
    required this.state,
    this.interestIfMissed = 0,
    this.belowFloor = false,
  });

  final Deadline deadline;

  /// Cumulative amount of this tax that should have been paid by the due
  /// date, on what the book knows today.
  final int required;

  /// Paid towards this tax for the year so far.
  final int paid;

  /// Negative once the date has passed.
  final int daysLeft;
  final DeadlineState state;

  /// Indian advance tax: an estimate of the section 234C interest if what is
  /// still short on the due date stays unpaid.
  final int interestIfMissed;

  /// Indian advance tax: the year's tax is under the advance-tax floor, so
  /// nothing is due in advance.
  final bool belowFloor;

  int get remaining => required > paid ? required - paid : 0;
}

/// The year's income tax that Indian advance tax is measured against: tax on
/// the larger of the estimate and what has actually come in, less what
/// clients have already withheld.
int advanceTaxBase(Book book, TaxYear year) {
  final s = book.settings;
  final t = totalsThrough(book, year, year.end);
  final receipts = t.receipts > s.annualEstimate
      ? t.receipts
      : s.annualEstimate;
  final net = incomeTaxOn(receipts, s).total - t.withheld;
  return net < 0 ? 0 : net;
}

/// Rounds down to a whole hundred major units, as interest is charged on.
int floorToHundred(int minor) {
  const hundred = 100 * minorPerMajor;
  return minor <= 0 ? 0 : minor ~/ hundred * hundred;
}

List<DeadlineStatus> deadlineStatuses(Book book, TaxYear year, Day today) {
  final s = book.settings;
  final paid = paidFor(book, year);
  final out = <DeadlineStatus>[];

  for (final d in deadlinesFor(s, year)) {
    var required = 0;
    var interest = 0;
    var belowFloor = false;
    final through = totalsThrough(book, year, d.periodEnd);

    switch (d.kind) {
      case TaxKind.gst:
        required = through.gst;
      case TaxKind.percentageTax:
        required = through.percentageTax;
      case TaxKind.incomeTax:
        if (s.country == Country.philippines) {
          // The quarterly return is cumulative: tax on the year so far, less
          // tax withheld so far; earlier payments come off through [paid].
          final net = incomeTaxOn(through.receipts, s).total - through.withheld;
          required = net < 0 ? 0 : net;
        } else {
          final base = advanceTaxBase(book, year);
          belowFloor = base < s.advanceTaxFloor;
          if (!belowFloor) {
            required = pctOf(base, d.shareBp);
            final paidByDue = paidFor(book, year, by: d.due).incomeTax;
            final safe = d.safeHarbourBp > 0 &&
                paidByDue >= pctOf(base, d.safeHarbourBp);
            if (!safe && required > paidByDue) {
              interest = pctOf(
                floorToHundred(required - paidByDue),
                s.interestBpPerMonth * d.interestMonths,
              );
            }
          }
        }
    }

    final paidKind = paid.of(d.kind);
    final remaining = required > paidKind ? required - paidKind : 0;
    final daysLeft = today.daysUntil(d.due);
    final DeadlineState state;
    if (daysLeft < 0) {
      state = remaining > 0 ? DeadlineState.overdue : DeadlineState.done;
    } else if (required > 0 && remaining == 0) {
      state = DeadlineState.done;
    } else if (daysLeft <= s.leadDays && (remaining > 0 || d.fileEvenIfNil)) {
      state = DeadlineState.dueSoon;
    } else {
      state = DeadlineState.upcoming;
    }
    out.add(
      DeadlineStatus(
        deadline: d,
        required: required,
        paid: paidKind,
        daysLeft: daysLeft,
        state: state,
        interestIfMissed: interest,
        belowFloor: belowFloor,
      ),
    );
  }
  return out;
}

/// What to nag about on [today]: every deadline that is overdue or inside the
/// lead time, soonest first.
///
/// Looks at the current tax year and the one before it, because the last
/// returns of a year fall due after it ends. A previous year with nothing
/// logged is left alone.
List<DeadlineStatus> reminders(Book book, Day today) {
  final current = TaxYear.containing(book.country, today);
  final years = <TaxYear>[
    if (book.years.contains(current.previous)) current.previous,
    current,
  ];
  final out = <DeadlineStatus>[
    for (final year in years)
      for (final st in deadlineStatuses(book, year, today))
        if (st.state == DeadlineState.overdue ||
            st.state == DeadlineState.dueSoon)
          st,
  ]..sort((a, b) => a.deadline.due.compareTo(b.deadline.due));
  return out;
}

String _days(int n) => n == 1 ? '1 day' : '$n days';

/// The nag for [st], as one sentence a person can act on.
String nagLine(DeadlineStatus st, Currency currency) {
  final d = st.deadline;
  final amount = formatMoney(st.remaining, currency);
  if (st.daysLeft < 0) {
    return 'Overdue by ${_days(-st.daysLeft)}: ${d.title} was due '
        '${d.due.label}. $amount still to pay.';
  }
  final when = switch (st.daysLeft) {
    0 => 'is due today',
    1 => 'is due tomorrow',
    _ => 'is due in ${_days(st.daysLeft)}',
  };
  if (st.remaining == 0) {
    return '${d.title} $when (${d.due.label}). Nothing to pay on what is '
        'logged, but the return still has to be filed.';
  }
  return '${d.title} $when (${d.due.label}). $amount to pay.';
}
