/// The arithmetic of the jar: how much tax the logged income has earned, how
/// much each receipt should send to the jar, and whether the jar is full
/// enough.
library;

import 'book.dart';
import 'dates.dart';
import 'money.dart';
import 'tax_rules.dart';

/// Progressive tax on [income] over [slabs].
int slabTax(int income, List<Slab> slabs) {
  var tax = 0;
  for (var i = 0; i < slabs.length; i++) {
    final lo = slabs[i].from;
    if (income <= lo) break;
    final hi = i + 1 < slabs.length ? slabs[i + 1].from : income;
    tax += pctOf((income < hi ? income : hi) - lo, slabs[i].rateBp);
  }
  return tax;
}

/// Each step from receipts to income tax, so the UI can show its working.
class TaxBreakdown {
  const TaxBreakdown({
    required this.taxableIncome,
    required this.beforeRebate,
    required this.rebate,
    required this.cess,
  });

  final int taxableIncome;
  final int beforeRebate;
  final int rebate;
  final int cess;

  int get total => beforeRebate - rebate + cess;
}

/// Income tax for a year in which [receipts] (net of GST) came in, before any
/// tax withheld by clients.
TaxBreakdown incomeTaxOn(int receipts, TaxSettings s) {
  if (s.usesEightPercent) {
    final base = receipts > s.eightExemption ? receipts - s.eightExemption : 0;
    return TaxBreakdown(
      taxableIncome: base,
      beforeRebate: pctOf(base, s.eightRateBp),
      rebate: 0,
      cess: 0,
    );
  }
  final income = pctOf(receipts, s.incomeShareBp);
  final tax = slabTax(income, s.slabs);
  var rebate = 0;
  if (s.rebateLimit > 0) {
    if (income <= s.rebateLimit) {
      rebate = tax < s.rebateMax ? tax : s.rebateMax;
    } else if (s.rebateMarginal && tax > income - s.rebateLimit) {
      // Marginal relief: just over the limit, tax cannot exceed the income
      // above the limit.
      rebate = tax - (income - s.rebateLimit);
    }
  }
  return TaxBreakdown(
    taxableIncome: income,
    beforeRebate: tax,
    rebate: rebate,
    cess: pctOf(tax - rebate, s.cessBp),
  );
}

/// The income tax the jar should be holding once [receipts] have come in.
///
/// Without an annual estimate this is simply the tax on the receipts so far,
/// which is nothing until the exempt band is used up and steep after it. With
/// an estimate, every receipt carries the same share — the whole year's tax
/// spread evenly over the whole year's receipts — until the estimate is
/// beaten, after which the real figure takes over. The two meet exactly at
/// the estimate, and the smoothed figure is never below the real one.
int incomeTaxTarget(int receipts, TaxSettings s) {
  final estimate = s.annualEstimate;
  if (estimate <= 0 || receipts >= estimate) {
    return incomeTaxOn(receipts, s).total;
  }
  return mulDiv(incomeTaxOn(estimate, s).total, receipts, estimate);
}

/// The GST inside a GST-inclusive [amount].
int gstInside(int amount, int rateBp) =>
    amount - mulDiv(amount, fullBp, fullBp + rateBp);

/// The GST part of an income entry; 0 unless the book is GST-registered and
/// the entry charged it.
int gstOf(Entry e, TaxSettings s) =>
    s.chargesGst && e.gstCharged ? gstInside(e.amount, s.gstRateBp) : 0;

/// What an income entry adds to the year's receipts: the amount less its GST.
int receiptOf(Entry e, TaxSettings s) => e.amount - gstOf(e, s);

/// Percentage tax on an income entry; 0 unless the book pays it.
int percentageTaxOf(Entry e, TaxSettings s) =>
    s.chargesPercentageTax ? pctOf(e.amount, s.percentageTaxBp) : 0;

/// An amount for each tax the jar saves for.
class TaxParts {
  const TaxParts({this.incomeTax = 0, this.gst = 0, this.percentageTax = 0});

  final int incomeTax;
  final int gst;
  final int percentageTax;

  int get total => incomeTax + gst + percentageTax;

  int of(TaxKind kind) => switch (kind) {
    TaxKind.incomeTax => incomeTax,
    TaxKind.gst => gst,
    TaxKind.percentageTax => percentageTax,
  };

  /// This minus [other], each tax on its own and never below zero: paying too
  /// much GST does not pay any income tax.
  TaxParts lessFloored(TaxParts other) => TaxParts(
    incomeTax: _floor0(incomeTax - other.incomeTax),
    gst: _floor0(gst - other.gst),
    percentageTax: _floor0(percentageTax - other.percentageTax),
  );
}

int _floor0(int v) => v < 0 ? 0 : v;

/// Year-to-date sums over income entries.
class Totals {
  const Totals({
    this.receipts = 0,
    this.withheld = 0,
    this.gst = 0,
    this.percentageTax = 0,
  });

  /// Net of GST.
  final int receipts;
  final int withheld;
  final int gst;
  final int percentageTax;
}

/// Sums the income of [year] dated on or before [end].
Totals totalsThrough(Book book, TaxYear year, Day end) {
  final s = book.settings;
  var receipts = 0, withheld = 0, gst = 0, pt = 0;
  for (final e in book.entriesIn(year)) {
    if (e.kind != EntryKind.income || e.day.isAfter(end)) continue;
    receipts += receiptOf(e, s);
    withheld += e.withheld;
    gst += gstOf(e, s);
    pt += percentageTaxOf(e, s);
  }
  return Totals(
    receipts: receipts,
    withheld: withheld,
    gst: gst,
    percentageTax: pt,
  );
}

/// Tax paid for [year], by tax. With [by], only payments dated on or before
/// that day.
TaxParts paidFor(Book book, TaxYear year, {Day? by}) {
  var income = 0, gst = 0, pt = 0;
  for (final e in book.entriesIn(year)) {
    if (e.kind != EntryKind.payment) continue;
    if (by != null && e.day.isAfter(by)) continue;
    switch (e.taxKind) {
      case TaxKind.incomeTax:
        income += e.amount;
      case TaxKind.gst:
        gst += e.amount;
      case TaxKind.percentageTax:
        pt += e.amount;
    }
  }
  return TaxParts(incomeTax: income, gst: gst, percentageTax: pt);
}

/// One income entry and what it should send to the jar.
class IncomeLine {
  const IncomeLine(this.entry, this.suggested);

  final Entry entry;

  /// The rise in what the jar should hold caused by this receipt, given all
  /// the receipts before it in the year.
  final TaxParts suggested;
}

/// Where one tax year stands.
class YearSummary {
  const YearSummary({
    required this.year,
    required this.totals,
    required this.breakdown,
    required this.accrued,
    required this.paid,
    required this.lines,
  });

  final TaxYear year;
  final Totals totals;

  /// Income tax on the receipts actually logged, with no smoothing.
  final TaxBreakdown breakdown;

  /// What the jar should have collected for the year so far. Income tax is
  /// net of what clients withheld.
  final TaxParts accrued;
  final TaxParts paid;
  final List<IncomeLine> lines;

  /// Still to be paid out of the jar for this year.
  TaxParts get owed => accrued.lessFloored(paid);
}

int _netIncomeTax(int receipts, int withheld, TaxSettings s) =>
    _floor0(incomeTaxTarget(receipts, s) - withheld);

YearSummary summarizeYear(Book book, TaxYear year) {
  final s = book.settings;
  final lines = <IncomeLine>[];
  var receipts = 0, withheld = 0;
  for (final e in book.entriesIn(year)) {
    if (e.kind != EntryKind.income) continue;
    final before = _netIncomeTax(receipts, withheld, s);
    receipts += receiptOf(e, s);
    withheld += e.withheld;
    final after = _netIncomeTax(receipts, withheld, s);
    lines.add(
      IncomeLine(
        e,
        TaxParts(
          incomeTax: _floor0(after - before),
          gst: gstOf(e, s),
          percentageTax: percentageTaxOf(e, s),
        ),
      ),
    );
  }
  final totals = totalsThrough(book, year, year.end);
  return YearSummary(
    year: year,
    totals: totals,
    breakdown: incomeTaxOn(totals.receipts, s),
    accrued: TaxParts(
      incomeTax: _netIncomeTax(totals.receipts, totals.withheld, s),
      gst: totals.gst,
      percentageTax: totals.percentageTax,
    ),
    paid: paidFor(book, year),
    lines: lines,
  );
}

/// What a receipt that has not been saved yet should send to the jar.
TaxParts suggestFor(Book book, Entry draft) {
  final year = draft.taxYear(book.country);
  final lines = summarizeYear(book.withEntry(draft), year).lines;
  return lines.firstWhere((l) => l.entry.id == draft.id).suggested;
}

/// The jar itself: one pot across every tax year.
class JarPosition {
  const JarPosition({required this.balance, required this.owed});

  /// Set aside and topped up, less tax paid.
  final int balance;

  /// Tax still to be paid, over every year in the book.
  final int owed;

  int get shortfall => _floor0(owed - balance);
  int get surplus => _floor0(balance - owed);
}

JarPosition jarPosition(Book book) {
  var balance = 0;
  for (final e in book.entries) {
    switch (e.kind) {
      case EntryKind.income:
        balance += e.setAside;
      case EntryKind.topUp:
        balance += e.amount;
      case EntryKind.payment:
        // A tax paid from somewhere other than the jar empties it at most; it
        // does not put the jar into debt.
        balance = _floor0(balance - e.amount);
    }
  }
  var owed = 0;
  for (final year in book.years) {
    owed += summarizeYear(book, year).owed.total;
  }
  return JarPosition(balance: balance, owed: owed);
}

/// Things about [summary] the user should know before trusting it.
List<String> yearWarnings(Book book, YearSummary summary) {
  final s = book.settings;
  final c = s.country.currency;
  final out = <String>[];
  if (s.receiptsCeiling > 0 && summary.totals.receipts > s.receiptsCeiling) {
    final limit = formatMoney(s.receiptsCeiling, c);
    out.add(switch (s.country) {
      Country.india =>
        'Receipts this year have passed $limit, the presumptive-scheme limit '
            'set in the rules. Above the limit the flat share of receipts no '
            'longer applies — check current rules.',
      Country.philippines =>
        'Receipts this year have passed $limit, the VAT threshold set in the '
            'rules. Above it the 8% option and percentage tax give way to VAT, '
            'which this app does not compute — check current rules.',
    });
  }
  return out;
}
