import 'package:flutter_test/flutter_test.dart';
import 'package:tax_jar/domain/book.dart';
import 'package:tax_jar/domain/dates.dart';
import 'package:tax_jar/domain/jar.dart';
import 'package:tax_jar/domain/tax_rules.dart';

import 'support.dart';

void main() {
  group('India, section 44ADA on the new-regime starting slabs', () {
    test('half the receipts are income and tax follows the slabs', () {
      // Receipts 30,00,000 → income 15,00,000.
      // 4–8L at 5% = 20,000; 8–12L at 10% = 40,000; 12–15L at 15% = 45,000.
      final b = incomeTaxOn(units(3000000), india);
      expect(b.taxableIncome, units(1500000));
      expect(b.beforeRebate, units(105000));
      expect(b.rebate, 0);
      expect(b.cess, units(4200));
      expect(b.total, units(109200));
    });

    test('the rebate wipes out tax up to the rebate limit', () {
      // Receipts 24,00,000 → income 12,00,000 → slab tax 60,000, all rebated.
      final b = incomeTaxOn(units(2400000), india);
      expect(b.beforeRebate, units(60000));
      expect(b.rebate, units(60000));
      expect(b.total, 0);
      expect(incomeTaxOn(units(800000), india).total, 0);
      expect(incomeTaxOn(0, india).total, 0);
    });

    test('just over the limit, tax is capped at the income above it', () {
      // Income 12,10,000: slab tax 61,500, but only 10,000 is over the limit.
      final b = incomeTaxOn(units(2420000), india);
      expect(b.beforeRebate, units(61500));
      expect(b.rebate, units(51500));
      expect(b.cess, units(400));
      expect(b.total, units(10400));
    });

    test('marginal relief stops where slab tax is the smaller figure', () {
      // Income 12,75,000: slab tax 71,250 < 75,000 over the limit. No relief.
      final b = incomeTaxOn(units(2550000), india);
      expect(b.rebate, 0);
      expect(b.total, units(74100));
    });

    test('without marginal relief the rebate simply stops at the limit', () {
      final old = india.copyWith(rebateMarginal: false);
      expect(incomeTaxOn(units(2420000), old).rebate, 0);
    });

    test('GST is taken out of a GST-inclusive invoice exactly', () {
      expect(gstInside(units(118000), 1800), units(18000));
      expect(gstInside(units(100), 1800), 1525); // 100 − 84.75
      expect(gstInside(units(100), 0), 0);
    });

    test('a registered book sets the GST aside and taxes the rest', () {
      final reg = india.copyWith(gstRegistered: true);
      final book = bookOf(reg, <Entry>[
        income(Day(2026, 5, 2), 118000, gst: true),
        income(Day(2026, 5, 9), 50000), // export: no GST charged
      ]);
      final s = summarizeYear(book, const TaxYear(Country.india, 2026));
      expect(s.totals.receipts, units(150000));
      expect(s.totals.gst, units(18000));
      expect(s.accrued.gst, units(18000));
      expect(s.lines[0].suggested.gst, units(18000));
      expect(s.lines[1].suggested.gst, 0);
    });

    test('an unregistered book ignores the GST flag', () {
      final book = bookOf(india, <Entry>[
        income(Day(2026, 5, 2), 118000, gst: true),
      ]);
      final s = summarizeYear(book, const TaxYear(Country.india, 2026));
      expect(s.totals.gst, 0);
      expect(s.totals.receipts, units(118000));
    });
  });

  group('Philippines', () {
    test('8% option taxes gross receipts above the exemption', () {
      expect(incomeTaxOn(units(1000000), ph8).total, units(60000));
      expect(incomeTaxOn(units(250000), ph8).total, 0);
      expect(incomeTaxOn(units(200000), ph8).total, 0);
      expect(incomeTaxOn(units(250100), ph8).total, units(8));
    });

    test('graduated rates reproduce the published table at every step', () {
      // Taxed directly on income so the table's own figures can be checked.
      final direct = phGraduated.copyWith(incomeShareBp: 10000);
      expect(incomeTaxOn(units(250000), direct).total, 0);
      expect(incomeTaxOn(units(400000), direct).total, units(22500));
      expect(incomeTaxOn(units(800000), direct).total, units(102500));
      expect(incomeTaxOn(units(2000000), direct).total, units(402500));
      expect(incomeTaxOn(units(8000000), direct).total, units(2202500));
      expect(incomeTaxOn(units(9000000), direct).total, units(2552500));
    });

    test('graduated with the 40% standard deduction, plus percentage tax', () {
      // Receipts 1,000,000 → income 600,000 → 22,500 + 20% of 200,000.
      expect(incomeTaxOn(units(1000000), phGraduated).total, units(62500));
      final book = bookOf(phGraduated, <Entry>[
        income(Day(2026, 2, 1), 1000000),
      ]);
      final s = summarizeYear(book, const TaxYear(Country.philippines, 2026));
      expect(s.accrued.incomeTax, units(62500));
      expect(s.accrued.percentageTax, units(30000));
      expect(s.accrued.total, units(92500));
    });

    test('the 8% option carries no percentage tax', () {
      final book = bookOf(ph8, <Entry>[income(Day(2026, 2, 1), 1000000)]);
      final s = summarizeYear(book, const TaxYear(Country.philippines, 2026));
      expect(s.accrued.percentageTax, 0);
      expect(s.accrued.incomeTax, units(60000));
    });
  });

  group('how much each receipt sends to the jar', () {
    const year = TaxYear(Country.india, 2026);

    test('with no estimate the jar follows the tax on receipts so far', () {
      final book = bookOf(india, <Entry>[
        income(Day(2026, 4, 10), 1000000),
        income(Day(2026, 8, 10), 1500000),
        income(Day(2026, 12, 10), 500000),
      ]);
      final s = summarizeYear(book, year);
      // 10L of receipts is inside the rebate. 25L is income of 12,50,000:
      // marginal relief caps the tax at the 50,000 over the limit, plus cess.
      expect(s.lines[0].suggested.incomeTax, 0);
      expect(s.lines[1].suggested.incomeTax, units(52000));
      expect(s.lines[2].suggested.incomeTax, units(109200 - 52000));
      expect(s.accrued.incomeTax, units(109200));
    });

    test('with an estimate every receipt carries the same share', () {
      final est = india.copyWith(annualEstimate: units(3000000));
      // 1,09,200 on 30,00,000 is 3.64% of each receipt.
      expect(incomeTaxTarget(units(1000000), est), units(36400));
      final book = bookOf(est, <Entry>[
        income(Day(2026, 4, 10), 1000000),
        income(Day(2026, 8, 10), 1500000),
        income(Day(2026, 12, 10), 500000),
      ]);
      final s = summarizeYear(book, year);
      expect(s.lines[0].suggested.incomeTax, units(36400));
      expect(s.lines[1].suggested.incomeTax, units(54600));
      expect(s.lines[2].suggested.incomeTax, units(18200));
      expect(s.accrued.incomeTax, units(109200));
    });

    test('the smoothed target meets the real tax at the estimate, never dips '
        'under it, and never falls as receipts rise', () {
      for (final base in <TaxSettings>[india, ph8, phGraduated]) {
        final est = base.copyWith(annualEstimate: units(3000000));
        var last = 0;
        for (var r = 0; r <= 4000000; r += 12500) {
          final target = incomeTaxTarget(units(r), est);
          expect(target, greaterThanOrEqualTo(incomeTaxOn(units(r), est).total));
          expect(target, greaterThanOrEqualTo(last));
          last = target;
        }
        expect(
          incomeTaxTarget(units(3000000), est),
          incomeTaxOn(units(3000000), est).total,
        );
        expect(
          incomeTaxTarget(units(3500000), est),
          incomeTaxOn(units(3500000), est).total,
        );
      }
    });

    test('tax the client already withheld comes off the jar', () {
      final est = india.copyWith(annualEstimate: units(3000000));
      final book = bookOf(est, <Entry>[
        // Target 36,400; client withheld 50,000 → nothing to set aside yet.
        income(Day(2026, 4, 10), 1000000, withheld: 50000),
        // Target 72,800; withheld 50,000 → 22,800.
        income(Day(2026, 5, 10), 1000000),
      ]);
      final s = summarizeYear(book, year);
      expect(s.lines[0].suggested.incomeTax, 0);
      expect(s.lines[1].suggested.incomeTax, units(22800));
      expect(s.accrued.incomeTax, units(22800));
      expect(s.totals.withheld, units(50000));
    });

    test('a draft is priced against everything already in its year', () {
      final est = india.copyWith(annualEstimate: units(3000000));
      final book = bookOf(est, <Entry>[income(Day(2026, 4, 10), 2900000)]);
      // Takes receipts from 29L to 31L, past the estimate: real tax on 31L
      // (1,17,000) less the smoothed 1,05,560 already asked for.
      final draft = income(Day(2026, 6, 1), 200000);
      expect(suggestFor(book, draft).incomeTax, units(117000 - 105560));
      // The same receipt a year later starts a fresh year.
      final later = income(Day(2027, 6, 1), 200000);
      expect(suggestFor(book, later).incomeTax, units(7280));
      expect(book.entries.length, 1, reason: 'pricing a draft saves nothing');
    });

    test('entries are priced in date order, whatever order they were typed', () {
      final a = income(Day(2026, 12, 10), 500000);
      final b = income(Day(2026, 4, 10), 2500000);
      final s = summarizeYear(bookOf(india, <Entry>[a, b]), year);
      expect(s.lines.first.entry.id, b.id);
      expect(s.lines.first.suggested.incomeTax, units(52000));
      expect(s.lines.last.suggested.incomeTax, units(57200));
    });
  });

  group('the jar', () {
    const year = TaxYear(Country.philippines, 2026);

    test('is short when less was moved than the receipts earned', () {
      final book = bookOf(ph8, <Entry>[
        income(Day(2026, 2, 1), 500000, setAside: 15000), // owes 20,000
        topUp(Day(2026, 2, 20), 2000),
      ]);
      final jar = jarPosition(book);
      expect(jar.balance, units(17000));
      expect(jar.owed, units(20000));
      expect(jar.shortfall, units(3000));
      expect(jar.surplus, 0);
    });

    test('paying tax empties the jar and the debt together', () {
      final book = bookOf(ph8, <Entry>[
        income(Day(2026, 2, 1), 500000, setAside: 20000),
        payment(Day(2026, 5, 10), 20000, TaxKind.incomeTax, 2026),
      ]);
      final s = summarizeYear(book, year);
      expect(s.paid.incomeTax, units(20000));
      expect(s.owed.total, 0);
      final jar = jarPosition(book);
      expect(jar.balance, 0);
      expect(jar.shortfall, 0);
    });

    test('a tax paid from elsewhere empties the jar at most', () {
      final book = bookOf(ph8, <Entry>[
        income(Day(2026, 2, 1), 500000), // nothing set aside
        payment(Day(2026, 5, 10), 20000, TaxKind.incomeTax, 2026),
        income(Day(2026, 6, 1), 100000, setAside: 8000),
      ]);
      final jar = jarPosition(book);
      expect(jar.balance, units(8000), reason: 'not 8,000 − 20,000');
      expect(jar.owed, units(8000));
      expect(jar.shortfall, 0);
    });

    test('overpaying one tax does not pay another', () {
      final book = bookOf(phGraduated, <Entry>[
        income(Day(2026, 2, 1), 1000000),
        payment(Day(2026, 4, 20), 40000, TaxKind.percentageTax, 2026),
      ]);
      final owed = summarizeYear(book, year).owed;
      expect(owed.percentageTax, 0);
      expect(owed.incomeTax, units(62500));
    });

    test('a payment counts for the year it names, not the day it was made', () {
      final book = bookOf(ph8, <Entry>[
        income(Day(2026, 11, 1), 500000, setAside: 20000),
        income(Day(2027, 1, 20), 500000, setAside: 20000),
        payment(Day(2027, 4, 10), 20000, TaxKind.incomeTax, 2026),
      ]);
      expect(summarizeYear(book, year).owed.total, 0);
      expect(summarizeYear(book, year.next).owed.total, units(20000));
      expect(book.years, <TaxYear>[year, year.next]);
      final jar = jarPosition(book);
      expect(jar.balance, units(20000));
      expect(jar.owed, units(20000));
    });

    test('a surplus is reported as a surplus', () {
      final book = bookOf(ph8, <Entry>[
        income(Day(2026, 2, 1), 500000, setAside: 25000),
      ]);
      expect(jarPosition(book).surplus, units(5000));
      expect(jarPosition(Book.empty(Country.india)).balance, 0);
    });
  });

  group('warnings', () {
    test('passing the receipts ceiling is called out in each country', () {
      final inBook = bookOf(india, <Entry>[income(Day(2026, 5, 1), 5100000)]);
      final inWarn = yearWarnings(
        inBook,
        summarizeYear(inBook, const TaxYear(Country.india, 2026)),
      );
      expect(inWarn.single, contains('₹50,00,000'));
      expect(inWarn.single, contains('check current rules'));

      final phBook = bookOf(ph8, <Entry>[income(Day(2026, 5, 1), 3100000)]);
      final phWarn = yearWarnings(
        phBook,
        summarizeYear(phBook, const TaxYear(Country.philippines, 2026)),
      );
      expect(phWarn.single, contains('₱3,000,000'));
      expect(phWarn.single, contains('VAT'));
    });

    test('a year under the ceiling has nothing to warn about', () {
      final book = bookOf(india, <Entry>[income(Day(2026, 5, 1), 5000000)]);
      expect(
        yearWarnings(
          book,
          summarizeYear(book, const TaxYear(Country.india, 2026)),
        ),
        isEmpty,
      );
    });
  });
}
