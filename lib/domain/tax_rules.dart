/// The rules the jar works from, as editable parameters.
///
/// Every rate, slab, threshold and due day here is a **starting value** that
/// the settings screen lets the user overwrite, because tax law changes every
/// year and this app has no way to fetch the change. The UI labels each of
/// them "check current rules".
library;

import 'money.dart';

enum Country {
  india('IN', 'India', Currency.inr, 4),
  philippines('PH', 'Philippines', Currency.php, 1);

  const Country(this.code, this.label, this.currency, this.firstMonth);

  final String code;
  final String label;
  final Currency currency;

  /// The calendar month the tax year starts in.
  final int firstMonth;

  static Country fromCode(Object? code) =>
      code == 'PH' ? Country.philippines : Country.india;
}

/// How a Philippine self-employed person or professional is taxed.
enum PhMethod {
  /// 8% of gross sales/receipts above the exemption, in place of both the
  /// graduated income tax and the percentage tax.
  eightPercent,

  /// Graduated income-tax rates on net income, plus percentage tax.
  graduated,
}

/// When Indian advance tax falls due.
enum InSchedule {
  /// Presumptive taxpayers (sections 44AD / 44ADA): everything by 15 March.
  presumptive,

  /// Everyone else: 15% / 45% / 75% / 100% by 15 Jun / Sep / Dec / Mar.
  regular,
}

enum GstFrequency { monthly, quarterly }

/// One step of a progressive rate table: [rateBp] applies to income above
/// [from] (minor units) up to the next slab's [from].
class Slab {
  const Slab(this.from, this.rateBp);

  final int from;
  final int rateBp;
}

/// Reads `0:0, 400000:5, 800000:10` — `threshold:percent` pairs in major
/// units — into slabs. `null` unless the list starts at 0, rises strictly and
/// every rate is a percentage.
List<Slab>? parseSlabs(String text) {
  final out = <Slab>[];
  for (final part in text.split(RegExp(r'[,;\n]'))) {
    if (part.trim().isEmpty) continue;
    final kv = part.split(':');
    if (kv.length != 2) return null;
    final from = parseMoney(kv[0]);
    final rate = parseRateBp(kv[1]);
    if (from == null || rate == null) return null;
    if (out.isNotEmpty && from <= out.last.from) return null;
    out.add(Slab(from, rate));
  }
  if (out.isEmpty || out.first.from != 0) return null;
  return out;
}

String slabsToText(List<Slab> slabs) => slabs
    .map((s) => '${minorToInput(s.from)}:${bpToInput(s.rateBp)}')
    .join(', ');

int _major(int units) => units * minorPerMajor;

/// Everything the arithmetic needs to know about one taxpayer.
///
/// One class serves both countries; the fields a country does not use keep
/// harmless values (a Philippine book has no cess and no rebate).
class TaxSettings {
  const TaxSettings({
    required this.country,
    required this.slabs,
    required this.incomeShareBp,
    required this.receiptsCeiling,
    this.annualEstimate = 0,
    this.leadDays = 14,
    this.rebateLimit = 0,
    this.rebateMax = 0,
    this.rebateMarginal = false,
    this.cessBp = 0,
    this.advanceTaxFloor = 0,
    this.schedule = InSchedule.presumptive,
    this.interestBpPerMonth = 0,
    this.gstRegistered = false,
    this.gstRateBp = 0,
    this.gstFrequency = GstFrequency.monthly,
    this.gstDueDay = 20,
    this.phMethod = PhMethod.eightPercent,
    this.eightRateBp = 0,
    this.eightExemption = 0,
    this.percentageTaxBp = 0,
  });

  /// Starting values for [country].
  ///
  /// India: the new-regime slabs, section 87A rebate and cess as they stood
  /// for FY 2025-26, and section 44ADA's 50%.
  /// Philippines: the graduated rates in force from 1 January 2023 under the
  /// TRAIN law, the 40% optional standard deduction, the 8% option and its
  /// ₱250,000 exemption, and the 3% percentage tax.
  factory TaxSettings.defaults(Country country) {
    switch (country) {
      case Country.india:
        return TaxSettings(
          country: country,
          slabs: <Slab>[
            const Slab(0, 0),
            Slab(_major(400000), 500),
            Slab(_major(800000), 1000),
            Slab(_major(1200000), 1500),
            Slab(_major(1600000), 2000),
            Slab(_major(2000000), 2500),
            Slab(_major(2400000), 3000),
          ],
          incomeShareBp: 5000,
          receiptsCeiling: _major(5000000),
          rebateLimit: _major(1200000),
          rebateMax: _major(60000),
          rebateMarginal: true,
          cessBp: 400,
          advanceTaxFloor: _major(10000),
          interestBpPerMonth: 100,
          gstRateBp: 1800,
        );
      case Country.philippines:
        return TaxSettings(
          country: country,
          slabs: <Slab>[
            const Slab(0, 0),
            Slab(_major(250000), 1500),
            Slab(_major(400000), 2000),
            Slab(_major(800000), 2500),
            Slab(_major(2000000), 3000),
            Slab(_major(8000000), 3500),
          ],
          incomeShareBp: 6000,
          receiptsCeiling: _major(3000000),
          eightRateBp: 800,
          eightExemption: _major(250000),
          percentageTaxBp: 300,
        );
    }
  }

  final Country country;

  /// Progressive income-tax rates on taxable income.
  final List<Slab> slabs;

  /// The share of receipts treated as taxable income. India: 50% under
  /// section 44ADA. Philippines: 60%, i.e. after the 40% optional standard
  /// deduction — or whatever is left after itemised expenses.
  final int incomeShareBp;

  /// Receipts above this in a year draw a warning: the section 44ADA limit in
  /// India, the VAT threshold in the Philippines.
  final int receiptsCeiling;

  /// What the user expects to bill this year, or 0. With an estimate the jar
  /// takes the same share of every receipt instead of nothing early and a lot
  /// late.
  final int annualEstimate;

  /// How many days before a due date the app starts nagging.
  final int leadDays;

  // India -------------------------------------------------------------------

  /// Section 87A: no tax if taxable income is at or below [rebateLimit], up
  /// to [rebateMax] of tax.
  final int rebateLimit;
  final int rebateMax;

  /// New regime: just above [rebateLimit], tax is capped at the income above
  /// the limit.
  final bool rebateMarginal;

  /// Health and education cess on the tax.
  final int cessBp;

  /// Section 208: no advance tax if the year's tax is below this.
  final int advanceTaxFloor;
  final InSchedule schedule;

  /// Section 234C simple interest per month on a late instalment.
  final int interestBpPerMonth;

  final bool gstRegistered;
  final int gstRateBp;
  final GstFrequency gstFrequency;

  /// Day of the following month the GST return is due.
  final int gstDueDay;

  // Philippines -------------------------------------------------------------

  final PhMethod phMethod;
  final int eightRateBp;

  /// The part of gross receipts the 8% option does not tax.
  final int eightExemption;

  /// Percentage tax on gross receipts (graduated method only).
  final int percentageTaxBp;

  bool get usesEightPercent =>
      country == Country.philippines && phMethod == PhMethod.eightPercent;

  bool get chargesPercentageTax =>
      country == Country.philippines && phMethod == PhMethod.graduated;

  bool get chargesGst => country == Country.india && gstRegistered;

  TaxSettings copyWith({
    List<Slab>? slabs,
    int? incomeShareBp,
    int? receiptsCeiling,
    int? annualEstimate,
    int? leadDays,
    int? rebateLimit,
    int? rebateMax,
    bool? rebateMarginal,
    int? cessBp,
    int? advanceTaxFloor,
    InSchedule? schedule,
    int? interestBpPerMonth,
    bool? gstRegistered,
    int? gstRateBp,
    GstFrequency? gstFrequency,
    int? gstDueDay,
    PhMethod? phMethod,
    int? eightRateBp,
    int? eightExemption,
    int? percentageTaxBp,
  }) => TaxSettings(
    country: country,
    slabs: slabs ?? this.slabs,
    incomeShareBp: incomeShareBp ?? this.incomeShareBp,
    receiptsCeiling: receiptsCeiling ?? this.receiptsCeiling,
    annualEstimate: annualEstimate ?? this.annualEstimate,
    leadDays: leadDays ?? this.leadDays,
    rebateLimit: rebateLimit ?? this.rebateLimit,
    rebateMax: rebateMax ?? this.rebateMax,
    rebateMarginal: rebateMarginal ?? this.rebateMarginal,
    cessBp: cessBp ?? this.cessBp,
    advanceTaxFloor: advanceTaxFloor ?? this.advanceTaxFloor,
    schedule: schedule ?? this.schedule,
    interestBpPerMonth: interestBpPerMonth ?? this.interestBpPerMonth,
    gstRegistered: gstRegistered ?? this.gstRegistered,
    gstRateBp: gstRateBp ?? this.gstRateBp,
    gstFrequency: gstFrequency ?? this.gstFrequency,
    gstDueDay: gstDueDay ?? this.gstDueDay,
    phMethod: phMethod ?? this.phMethod,
    eightRateBp: eightRateBp ?? this.eightRateBp,
    eightExemption: eightExemption ?? this.eightExemption,
    percentageTaxBp: percentageTaxBp ?? this.percentageTaxBp,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'slabs': slabsToText(slabs),
    'incomeShareBp': incomeShareBp,
    'receiptsCeiling': receiptsCeiling,
    'annualEstimate': annualEstimate,
    'leadDays': leadDays,
    'rebateLimit': rebateLimit,
    'rebateMax': rebateMax,
    'rebateMarginal': rebateMarginal,
    'cessBp': cessBp,
    'advanceTaxFloor': advanceTaxFloor,
    'schedule': schedule.name,
    'interestBpPerMonth': interestBpPerMonth,
    'gstRegistered': gstRegistered,
    'gstRateBp': gstRateBp,
    'gstFrequency': gstFrequency.name,
    'gstDueDay': gstDueDay,
    'phMethod': phMethod.name,
    'eightRateBp': eightRateBp,
    'eightExemption': eightExemption,
    'percentageTaxBp': percentageTaxBp,
  };

  /// Reads stored settings. Anything missing or of the wrong type falls back
  /// to the country's starting value, so an old or damaged file still opens.
  factory TaxSettings.fromJson(Country country, Object? json) {
    final d = TaxSettings.defaults(country);
    if (json is! Map) return d;
    int n(String key, int fallback) {
      final v = json[key];
      return v is int && v >= 0 ? v : fallback;
    }

    bool b(String key, bool fallback) {
      final v = json[key];
      return v is bool ? v : fallback;
    }

    T e<T extends Enum>(String key, List<T> values, T fallback) {
      for (final v in values) {
        if (v.name == json[key]) return v;
      }
      return fallback;
    }

    final slabText = json['slabs'];
    return TaxSettings(
      country: country,
      slabs: (slabText is String ? parseSlabs(slabText) : null) ?? d.slabs,
      incomeShareBp: n('incomeShareBp', d.incomeShareBp).clamp(0, fullBp),
      receiptsCeiling: n('receiptsCeiling', d.receiptsCeiling),
      annualEstimate: n('annualEstimate', d.annualEstimate),
      leadDays: n('leadDays', d.leadDays).clamp(1, 60),
      rebateLimit: n('rebateLimit', d.rebateLimit),
      rebateMax: n('rebateMax', d.rebateMax),
      rebateMarginal: b('rebateMarginal', d.rebateMarginal),
      cessBp: n('cessBp', d.cessBp).clamp(0, fullBp),
      advanceTaxFloor: n('advanceTaxFloor', d.advanceTaxFloor),
      schedule: e('schedule', InSchedule.values, d.schedule),
      interestBpPerMonth: n(
        'interestBpPerMonth',
        d.interestBpPerMonth,
      ).clamp(0, fullBp),
      gstRegistered: b('gstRegistered', d.gstRegistered),
      gstRateBp: n('gstRateBp', d.gstRateBp).clamp(0, fullBp),
      gstFrequency: e('gstFrequency', GstFrequency.values, d.gstFrequency),
      gstDueDay: n('gstDueDay', d.gstDueDay).clamp(1, 31),
      phMethod: e('phMethod', PhMethod.values, d.phMethod),
      eightRateBp: n('eightRateBp', d.eightRateBp).clamp(0, fullBp),
      eightExemption: n('eightExemption', d.eightExemption),
      percentageTaxBp: n('percentageTaxBp', d.percentageTaxBp).clamp(0, fullBp),
    );
  }
}
