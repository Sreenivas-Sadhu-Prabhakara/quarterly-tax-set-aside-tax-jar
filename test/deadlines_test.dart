import 'package:flutter_test/flutter_test.dart';
import 'package:tax_jar/domain/book.dart';
import 'package:tax_jar/domain/dates.dart';
import 'package:tax_jar/domain/deadlines.dart';
import 'package:tax_jar/domain/money.dart';
import 'package:tax_jar/domain/tax_rules.dart';

import 'support.dart';

const inYear = TaxYear(Country.india, 2026);
const phYear = TaxYear(Country.philippines, 2026);

List<Day> dues(TaxSettings s, TaxYear y, TaxKind kind) => <Day>[
  for (final d in deadlinesFor(s, y))
    if (d.kind == kind) d.due,
];

void main() {
  group('India due dates', () {
    test('presumptive scheme: the whole advance tax by 15 March', () {
      final all = deadlinesFor(india, inYear);
      expect(all.length, 1);
      expect(all.single.due, Day(2027, 3, 15));
      expect(all.single.shareBp, fullBp);
      expect(all.single.interestMonths, 1);
    });

    test('regular schedule: 15 / 45 / 75 / 100 percent', () {
      final all = deadlinesFor(
        india.copyWith(schedule: InSchedule.regular),
        inYear,
      );
      expect(all.map((d) => d.due), <Day>[
        Day(2026, 6, 15),
        Day(2026, 9, 15),
        Day(2026, 12, 15),
        Day(2027, 3, 15),
      ]);
      expect(all.map((d) => d.shareBp), <int>[1500, 4500, 7500, 10000]);
      expect(all.map((d) => d.interestMonths), <int>[3, 3, 3, 1]);
      expect(all.map((d) => d.safeHarbourBp), <int>[1200, 3600, 0, 0]);
    });

    test('GST monthly: the due day of every following month', () {
      final gst = dues(india.copyWith(gstRegistered: true), inYear, TaxKind.gst);
      expect(gst.length, 12);
      expect(gst.first, Day(2026, 5, 20));
      expect(gst[8], Day(2027, 1, 20));
      expect(gst.last, Day(2027, 4, 20));
    });

    test('GST quarterly, on a due day the user set', () {
      final s = india.copyWith(
        gstRegistered: true,
        gstFrequency: GstFrequency.quarterly,
        gstDueDay: 22,
      );
      expect(dues(s, inYear, TaxKind.gst), <Day>[
        Day(2026, 7, 22),
        Day(2026, 10, 22),
        Day(2027, 1, 22),
        Day(2027, 4, 22),
      ]);
    });

    test('a due day past the end of a short month lands on its last day', () {
      final s = india.copyWith(gstRegistered: true, gstDueDay: 31);
      final gst = dues(s, inYear, TaxKind.gst);
      expect(gst[0], Day(2026, 5, 31));
      expect(gst[1], Day(2026, 6, 30));
      expect(gst[9], Day(2027, 2, 28));
    });

    test('no GST deadlines for an unregistered book', () {
      expect(dues(india, inYear, TaxKind.gst), isEmpty);
    });
  });

  group('Philippines due dates', () {
    test('1701Q on 15 May, 15 Aug, 15 Nov and the annual on 15 April', () {
      final all = deadlinesFor(ph8, phYear);
      expect(all.map((d) => d.due), <Day>[
        Day(2026, 5, 15),
        Day(2026, 8, 15),
        Day(2026, 11, 15),
        Day(2027, 4, 15),
      ]);
      expect(all.take(3).every((d) => d.form == 'BIR Form 1701Q'), isTrue);
      expect(all.last.form, 'BIR Form 1701 / 1701A');
      expect(all.map((d) => d.periodEnd), <Day>[
        Day(2026, 3, 31),
        Day(2026, 6, 30),
        Day(2026, 9, 30),
        Day(2026, 12, 31),
      ]);
    });

    test('2551Q 25 days after each quarter, graduated method only', () {
      expect(dues(ph8, phYear, TaxKind.percentageTax), isEmpty);
      expect(dues(phGraduated, phYear, TaxKind.percentageTax), <Day>[
        Day(2026, 4, 25),
        Day(2026, 7, 25),
        Day(2026, 10, 25),
        Day(2027, 1, 25),
      ]);
      expect(deadlinesFor(phGraduated, phYear).length, 8);
    });

    test('deadlines come back in date order with unique ids', () {
      final all = deadlinesFor(phGraduated, phYear);
      for (var i = 1; i < all.length; i++) {
        expect(all[i].due.isBefore(all[i - 1].due), isFalse);
      }
      expect(all.map((d) => d.uid).toSet().length, all.length);
    });
  });

  group('what each Philippine return needs', () {
    test('the quarterly return is cumulative and nets off earlier payments', () {
      final book = bookOf(ph8, <Entry>[
        income(Day(2026, 2, 10), 400000),
        payment(Day(2026, 5, 12), 12000, TaxKind.incomeTax, 2026),
        income(Day(2026, 6, 5), 300000),
      ]);
      final st = deadlineStatuses(book, phYear, Day(2026, 7, 1));
      // Q1: (400,000 − 250,000) × 8% = 12,000, paid.
      expect(st[0].required, units(12000));
      expect(st[0].remaining, 0);
      expect(st[0].state, DeadlineState.done);
      // Q2: (700,000 − 250,000) × 8% = 36,000, less the 12,000.
      expect(st[1].required, units(36000));
      expect(st[1].remaining, units(24000));
      expect(st[1].state, DeadlineState.upcoming);
      expect(st[1].daysLeft, 45);
      // Nothing new in Q3 or Q4: still the same 24,000.
      expect(st[2].remaining, units(24000));
      expect(st[3].remaining, units(24000));
    });

    test('tax withheld on Form 2307 comes off the return', () {
      final book = bookOf(ph8, <Entry>[
        income(Day(2026, 2, 10), 400000, withheld: 5000),
        income(Day(2026, 5, 10), 100000, withheld: 20000),
      ]);
      final st = deadlineStatuses(book, phYear, Day(2026, 5, 1));
      expect(st[0].required, units(7000));
      expect(st[1].required, 0, reason: '20,000 due, 25,000 withheld');
    });

    test('percentage tax is the quarter\'s own receipts, summed forward', () {
      final book = bookOf(phGraduated, <Entry>[
        income(Day(2026, 2, 10), 100000),
        income(Day(2026, 5, 10), 200000),
      ]);
      final st = deadlineStatuses(book, phYear, Day(2026, 4, 1))
          .where((s) => s.deadline.kind == TaxKind.percentageTax)
          .toList();
      expect(st[0].required, units(3000));
      expect(st[1].required, units(9000));
    });
  });

  group('what each Indian instalment needs', () {
    final regular = india.copyWith(
      schedule: InSchedule.regular,
      annualEstimate: units(3000000),
    );

    test('instalments are shares of the tax on the estimated year', () {
      final book = bookOf(regular, <Entry>[income(Day(2026, 4, 10), 500000)]);
      expect(advanceTaxBase(book, inYear), units(109200));
      final st = deadlineStatuses(book, inYear, Day(2026, 5, 1));
      expect(st.map((s) => s.required), <int>[
        units(16380),
        units(49140),
        units(81900),
        units(109200),
      ]);
    });

    test('once receipts beat the estimate, the real figure takes over', () {
      final book = bookOf(regular, <Entry>[income(Day(2026, 4, 10), 3100000)]);
      expect(advanceTaxBase(book, inYear), units(117000));
    });

    test('TDS already deducted reduces every instalment', () {
      final book = bookOf(regular, <Entry>[
        income(Day(2026, 4, 10), 500000, withheld: 50000),
      ]);
      expect(advanceTaxBase(book, inYear), units(59200));
    });

    test('under the advance-tax floor nothing is due in advance', () {
      // Receipts 24,40,000 → income 12,20,000 → tax 20,000 + cess = 20,800;
      // TDS of 12,000 leaves 8,800, under the 10,000 floor.
      final book = bookOf(india, <Entry>[
        income(Day(2026, 4, 10), 2440000, withheld: 12000),
      ]);
      expect(advanceTaxBase(book, inYear), units(8800));
      final st = deadlineStatuses(book, inYear, Day(2026, 5, 1)).single;
      expect(st.belowFloor, isTrue);
      expect(st.required, 0);
      expect(st.interestIfMissed, 0);
    });

    test('a missed instalment is priced at 1% a month for three months', () {
      final book = bookOf(regular, <Entry>[income(Day(2026, 4, 10), 500000)]);
      final st = deadlineStatuses(book, inYear, Day(2026, 6, 20));
      expect(st[0].state, DeadlineState.overdue);
      expect(st[0].daysLeft, -5);
      // 16,380 short, rounded down to 16,300, × 3%.
      expect(st[0].interestIfMissed, units(489));
      // Last instalment: 1,09,200 short → 1,09,200 × 1% for one month.
      expect(st[3].interestIfMissed, units(1092));
    });

    test('paying 12% by June and 36% by September avoids the interest', () {
      final book = bookOf(regular, <Entry>[
        income(Day(2026, 4, 10), 500000),
        payment(Day(2026, 6, 15), 13104, TaxKind.incomeTax, 2026),
      ]);
      final st = deadlineStatuses(book, inYear, Day(2026, 6, 20));
      expect(st[0].remaining, units(16380 - 13104));
      expect(st[0].interestIfMissed, 0, reason: '13,104 is 12% of 1,09,200');
      // …but one rupee less and the whole shortfall is charged.
      final shy = bookOf(regular, <Entry>[
        income(Day(2026, 4, 10), 500000),
        payment(Day(2026, 6, 15), 13103, TaxKind.incomeTax, 2026),
      ]);
      expect(
        deadlineStatuses(shy, inYear, Day(2026, 6, 20))[0].interestIfMissed,
        units(96), // 3,277 → 3,200 × 3%
      );
    });

    test('a payment after the due date clears the debt but not the interest', () {
      final book = bookOf(regular, <Entry>[
        income(Day(2026, 4, 10), 500000),
        payment(Day(2026, 6, 25), 16380, TaxKind.incomeTax, 2026),
      ]);
      final st = deadlineStatuses(book, inYear, Day(2026, 7, 1));
      expect(st[0].remaining, 0);
      expect(st[0].state, DeadlineState.done);
      expect(st[0].interestIfMissed, units(489));
    });

    test('GST due is the GST collected up to the period end', () {
      final s = india.copyWith(gstRegistered: true);
      final book = bookOf(s, <Entry>[
        income(Day(2026, 4, 10), 118000, gst: true),
        income(Day(2026, 5, 10), 236000, gst: true),
        payment(Day(2026, 5, 18), 18000, TaxKind.gst, 2026),
      ]);
      final gst = deadlineStatuses(book, inYear, Day(2026, 6, 1))
          .where((s) => s.deadline.kind == TaxKind.gst)
          .toList();
      expect(gst[0].required, units(18000));
      expect(gst[0].state, DeadlineState.done);
      expect(gst[1].required, units(54000));
      expect(gst[1].remaining, units(36000));
    });

    test('interest is charged on whole hundreds', () {
      expect(floorToHundred(units(16380)), units(16300));
      expect(floorToHundred(units(99)), 0);
      expect(floorToHundred(-5), 0);
    });
  });

  group('nagging', () {
    final book = bookOf(ph8, <Entry>[income(Day(2026, 2, 10), 400000)]);

    test('silent until the lead time, then every day until it is paid', () {
      expect(reminders(book, Day(2026, 4, 30)), isEmpty);
      final soon = reminders(book, Day(2026, 5, 1));
      expect(soon.single.deadline.due, Day(2026, 5, 15));
      expect(soon.single.state, DeadlineState.dueSoon);
      expect(
        nagLine(soon.single, Currency.php),
        'Quarterly income tax return — 1st quarter is due in 14 days '
        '(15 May 2026). ₱12,000 to pay.',
      );
      expect(
        nagLine(reminders(book, Day(2026, 5, 14)).single, Currency.php),
        contains('is due tomorrow'),
      );
      expect(
        nagLine(reminders(book, Day(2026, 5, 15)).single, Currency.php),
        contains('is due today'),
      );
      final late = reminders(book, Day(2026, 5, 16)).single;
      expect(late.state, DeadlineState.overdue);
      expect(
        nagLine(late, Currency.php),
        'Overdue by 1 day: Quarterly income tax return — 1st quarter was due '
        '15 May 2026. ₱12,000 still to pay.',
      );
    });

    test('recording the payment stops the nag', () {
      final paid = book.withEntry(
        payment(Day(2026, 5, 10), 12000, TaxKind.incomeTax, 2026),
      );
      expect(reminders(paid, Day(2026, 5, 12)), isEmpty);
    });

    test('a nil return is still a return to file', () {
      final small = bookOf(ph8, <Entry>[income(Day(2026, 2, 10), 100000)]);
      final nag = reminders(small, Day(2026, 5, 10)).single;
      expect(nag.remaining, 0);
      expect(nagLine(nag, Currency.php), contains('still has to be filed'));
      // After the date the app cannot know if it was filed, so it stops.
      expect(reminders(small, Day(2026, 5, 16)), isEmpty);
    });

    test('the lead time is the user\'s to set', () {
      final early = book.withSettings(ph8.copyWith(leadDays: 30));
      expect(reminders(early, Day(2026, 4, 15)).length, 1);
    });

    test('last year\'s final returns are nagged in the new year', () {
      final b = bookOf(phGraduated, <Entry>[income(Day(2026, 11, 1), 1000000)]);
      final nags = reminders(b, Day(2027, 1, 20));
      expect(nags.map((n) => n.deadline.form), contains('BIR Form 2551Q'));
      final q4 = nags.firstWhere((n) => n.deadline.due == Day(2027, 1, 25));
      expect(q4.remaining, units(30000));
      // By April the unpaid percentage tax is overdue and the annual income
      // tax return for 2026 has joined it.
      final april = reminders(b, Day(2027, 4, 10));
      expect(april.first.state, DeadlineState.overdue);
      final annual = april.firstWhere((n) => n.deadline.due == Day(2027, 4, 15));
      expect(annual.deadline.form, 'BIR Form 1701 / 1701A');
      expect(annual.remaining, units(62500));
    });

    test('a previous year with nothing logged is left alone', () {
      final fresh = Book.empty(Country.philippines);
      expect(reminders(fresh, Day(2027, 4, 10)), isEmpty);
    });

    test('Indian advance tax with nothing due does not nag', () {
      final b = bookOf(india, <Entry>[income(Day(2026, 5, 1), 800000)]);
      expect(reminders(b, Day(2027, 3, 10)), isEmpty);
      final owing = bookOf(india, <Entry>[income(Day(2026, 5, 1), 3000000)]);
      final nag = reminders(owing, Day(2027, 3, 10)).single;
      expect(nag.remaining, units(109200));
      expect(nagLine(nag, Currency.inr), contains('₹1,09,200 to pay'));
    });
  });
}
