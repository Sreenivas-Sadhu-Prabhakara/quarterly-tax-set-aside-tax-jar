import 'package:flutter/material.dart';

import '../domain/calendar.dart';
import '../domain/dates.dart';
import '../domain/deadlines.dart';
import '../domain/export.dart';
import '../domain/money.dart';
import '../domain/tax_rules.dart';
import 'app_scope.dart';
import 'common.dart';

/// Every rate, threshold and due day the jar works from, as a field the user
/// can overwrite, plus the exports and the "delete everything" button.
///
/// The app ships starting values and no way to refresh them: tax law changes
/// every year, and nothing here reaches the network. So each figure says
/// "check current rules" and nothing is presented as today's law.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

/// What a rule's value is counted in, which decides how it is read and shown.
enum _Kind { money, rate, count }

/// One editable rule: how to show it, how to read it back, where it lives.
class _Rule {
  const _Rule(
    this.label,
    this.help,
    this.kind,
    this.read,
    this.write, {
    this.min = 0,
    this.max = maxAmountMinor,
  });

  final String label;
  final String help;
  final _Kind kind;
  final int Function(TaxSettings s) read;
  final TaxSettings Function(TaxSettings s, int v) write;
  final int min;
  final int max;

  String show(TaxSettings s) => switch (kind) {
    _Kind.money => minorToInput(read(s)),
    _Kind.rate => bpToInput(read(s)),
    _Kind.count => '${read(s)}',
  };

  /// `null` when [raw] is not a value this rule accepts.
  int? parse(String raw) {
    final v = switch (kind) {
      _Kind.money => parseMoney(raw),
      _Kind.rate => parseRateBp(raw),
      _Kind.count => int.tryParse(raw.trim()),
    };
    return v == null || v < min || v > max ? null : v;
  }

  String get badValue => switch (kind) {
    _Kind.money => 'Write it like 50000 or 50000.50',
    _Kind.rate => 'A percentage between 0 and 100, like 18 or 7.5',
    _Kind.count => 'A whole number between $min and $max',
  };
}

const String _check = 'Check current rules.';

class _SettingsScreenState extends State<SettingsScreen> {
  final Map<String, TextEditingController> _fields =
      <String, TextEditingController>{};
  final Set<String> _bad = <String>{};

  /// The edits made on this screen. Nothing reaches the book until Save.
  TaxSettings? _draft;
  String? _slabError;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _draft = JarScope.read(context).book.settings;
    _slabs.text = slabsToText(_draft!.slabs);
  }

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    _slabs.dispose();
    super.dispose();
  }

  final TextEditingController _slabs = TextEditingController();

  /// Created the first time a rule is shown, from the draft as it stands then.
  TextEditingController _controllerFor(_Rule rule) =>
      _fields.putIfAbsent(rule.label, () {
        return TextEditingController(text: rule.show(_draft!));
      });

  void _change(TaxSettings next) => setState(() => _draft = next);

  /// Rules shown for the draft as it stands. Hidden rules are not saved,
  /// because they do not apply: a book on the 8% option has no percentage tax.
  List<_Rule> _rules(TaxSettings s) => <_Rule>[
    if (!s.usesEightPercent)
      _Rule(
        'Share of receipts that is taxable income',
        s.country == Country.india
            ? 'Section 44ADA of the Income-tax Act treats half of a '
                  'professional\'s gross receipts as income. $_check'
            : 'What is left after expenses. 60% is the optional standard '
                  'deduction of 40%. $_check',
        _Kind.rate,
        (s) => s.incomeShareBp,
        (s, v) => s.copyWith(incomeShareBp: v),
        max: fullBp,
      ),
    _Rule(
      'Receipts to warn above (per year)',
      s.country == Country.india
          ? 'The presumptive-scheme ceiling for professional receipts. $_check'
          : 'The VAT registration threshold on gross sales or receipts. '
                '$_check',
      _Kind.money,
      (s) => s.receiptsCeiling,
      (s, v) => s.copyWith(receiptsCeiling: v),
    ),
    _Rule(
      'What you expect to bill this year (0 = no estimate)',
      'With an estimate the jar takes the same share out of every receipt. '
          'With 0 it follows the tax on what has actually come in, which '
          'means little early in the year and a lot late.',
      _Kind.money,
      (s) => s.annualEstimate,
      (s, v) => s.copyWith(annualEstimate: v),
    ),
    _Rule(
      'Start reminding this many days before a due date',
      'Also the first alarm in the calendar file below.',
      _Kind.count,
      (s) => s.leadDays,
      (s, v) => s.copyWith(leadDays: v),
      min: 1,
      max: 60,
    ),
    if (s.country == Country.india) ...<_Rule>[
      _Rule(
        'Rebate: taxable income at or below',
        'Section 87A gives a rebate that wipes out the tax up to this '
            'income. $_check',
        _Kind.money,
        (s) => s.rebateLimit,
        (s, v) => s.copyWith(rebateLimit: v),
      ),
      _Rule(
        'Rebate: most tax it can wipe out',
        'The cap on the section 87A rebate. $_check',
        _Kind.money,
        (s) => s.rebateMax,
        (s, v) => s.copyWith(rebateMax: v),
      ),
      _Rule(
        'Cess on the tax',
        'Health and education cess, charged on the tax after the rebate. '
            '$_check',
        _Kind.rate,
        (s) => s.cessBp,
        (s, v) => s.copyWith(cessBp: v),
        max: fullBp,
      ),
      _Rule(
        'No advance tax if the year\'s tax is below',
        'Section 208 of the Income-tax Act sets a floor under which no '
            'advance tax is payable. $_check',
        _Kind.money,
        (s) => s.advanceTaxFloor,
        (s, v) => s.copyWith(advanceTaxFloor: v),
      ),
      _Rule(
        'Interest per month on a short instalment',
        'Section 234C charges simple interest on an instalment that falls '
            'short. The app uses it only to show what missing a date would '
            'cost — it is an estimate. $_check',
        _Kind.rate,
        (s) => s.interestBpPerMonth,
        (s, v) => s.copyWith(interestBpPerMonth: v),
        max: fullBp,
      ),
      if (s.gstRegistered) ...<_Rule>[
        _Rule(
          'GST rate you charge',
          'The rate on your own invoices. $_check',
          _Kind.rate,
          (s) => s.gstRateBp,
          (s, v) => s.copyWith(gstRateBp: v),
          max: fullBp,
        ),
        _Rule(
          'GSTR-3B due day of the following month',
          'The day of the month the return and payment are due. $_check',
          _Kind.count,
          (s) => s.gstDueDay,
          (s, v) => s.copyWith(gstDueDay: v),
          min: 1,
          max: 31,
        ),
      ],
    ] else ...<_Rule>[
      if (s.usesEightPercent) ...<_Rule>[
        _Rule(
          'Rate on gross receipts (the 8% option)',
          'Charged in place of both the graduated income tax and the '
              'percentage tax. $_check',
          _Kind.rate,
          (s) => s.eightRateBp,
          (s, v) => s.copyWith(eightRateBp: v),
          max: fullBp,
        ),
        _Rule(
          'Gross receipts the 8% option does not tax',
          'The exemption deducted before the rate is applied. $_check',
          _Kind.money,
          (s) => s.eightExemption,
          (s, v) => s.copyWith(eightExemption: v),
        ),
      ] else
        _Rule(
          'Percentage tax on gross receipts',
          'Filed quarterly on BIR Form 2551Q alongside the income tax. '
              '$_check',
          _Kind.rate,
          (s) => s.percentageTaxBp,
          (s, v) => s.copyWith(percentageTaxBp: v),
          max: fullBp,
        ),
    ],
  ];

  bool get _slabsShown => !_draft!.usesEightPercent;

  Future<void> _save() async {
    final store = JarScope.read(context);
    var next = _draft!;
    final bad = <String>{};
    for (final rule in _rules(next)) {
      final value = rule.parse(_controllerFor(rule).text);
      if (value == null) {
        bad.add(rule.label);
      } else {
        next = rule.write(next, value);
      }
    }

    String? slabError;
    if (_slabsShown) {
      final slabs = parseSlabs(_slabs.text);
      if (slabs == null) {
        slabError = 'Write it as 0:0, 400000:5, 800000:10 — each threshold '
            'higher than the last, starting at 0.';
      } else {
        next = next.copyWith(slabs: slabs);
      }
    }

    setState(() {
      _bad
        ..clear()
        ..addAll(bad);
      _slabError = slabError;
    });
    if (bad.isNotEmpty || slabError != null) {
      showMessage(context, 'Fix the fields marked in red, then save again.');
      return;
    }

    await store.saveSettings(next);
    if (!mounted) return;
    setState(() => _draft = next);
    showMessage(context, 'Rules saved.');
  }

  Future<void> _exportCsv() async {
    final book = JarScope.read(context).book;
    if (book.entries.isEmpty) {
      showMessage(context, 'There is nothing to export yet.');
      return;
    }
    await shareFile(
      context,
      name: 'tax-jar-${book.country.code.toLowerCase()}.csv',
      mimeType: 'text/csv',
      content: bookToCsv(book),
    );
  }

  /// This year's and next year's due dates, as a file the phone's own
  /// calendar can import. The app itself never raises a notification.
  Future<void> _exportCalendar() async {
    final store = JarScope.read(context);
    final s = store.book.settings;
    final year = TaxYear.containing(s.country, store.today);
    final ics = buildCalendar(
      <Deadline>[...deadlinesFor(s, year), ...deadlinesFor(s, year.next)],
      leadDays: s.leadDays,
      stamp: _stamp(DateTime.now().toUtc()),
    );
    await shareFile(
      context,
      name: 'tax-jar-due-dates-${s.country.code.toLowerCase()}.ics',
      mimeType: 'text/calendar',
      content: ics,
    );
  }

  Future<void> _deleteEverything() async {
    final store = JarScope.read(context);
    final ok = await confirm(
      context,
      title: 'Delete everything?',
      body: 'Both the India and the Philippines book, every entry and every '
          'rule you changed, are removed from this phone. There is no copy '
          'anywhere else.',
      action: 'Delete',
    );
    if (!ok) return;
    await store.deleteEverything();
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = _draft!;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final currency = s.country.currency;

    return Scaffold(
      appBar: AppBar(title: Text('Rules and export — ${s.country.label}')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: <Widget>[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                'Every figure below is yours to set. The app ships the values '
                'it was written with and has no way to fetch a change, so '
                'check them against the current rules before you rely on the '
                'amounts.',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            ),
          ),
          const SizedBox(height: 20),

          Text('How you are taxed', style: text.titleMedium),
          const SizedBox(height: 8),
          if (s.country == Country.india) ...<Widget>[
            _Choice<InSchedule>(
              label: 'Advance-tax schedule',
              help: 'Under the presumptive scheme (sections 44AD and 44ADA) '
                  'the whole advance tax is due on one date. Everyone else '
                  'pays it in four instalments. $_check',
              value: s.schedule,
              options: const <InSchedule, String>{
                InSchedule.presumptive: 'One date',
                InSchedule.regular: 'Four instalments',
              },
              onChanged: (v) => _change(s.copyWith(schedule: v)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Registered for GST'),
              subtitle: const Text(
                'The jar then takes the GST out of each invoice and keeps it '
                'separately, and adds the GSTR-3B dates.',
              ),
              value: s.gstRegistered,
              onChanged: (v) => _change(s.copyWith(gstRegistered: v)),
            ),
            if (s.gstRegistered)
              _Choice<GstFrequency>(
                label: 'GST return frequency',
                help: 'Quarterly returns under the QRMP scheme, otherwise '
                    'monthly. $_check',
                value: s.gstFrequency,
                options: const <GstFrequency, String>{
                  GstFrequency.monthly: 'Monthly',
                  GstFrequency.quarterly: 'Quarterly',
                },
                onChanged: (v) => _change(s.copyWith(gstFrequency: v)),
              ),
          ] else
            _Choice<PhMethod>(
              label: 'Income-tax method',
              help: 'The 8% option on gross receipts replaces both the '
                  'graduated income tax and the percentage tax. The '
                  'graduated rates are charged on net income, with the '
                  'percentage tax on top. $_check',
              value: s.phMethod,
              options: const <PhMethod, String>{
                PhMethod.eightPercent: '8% of gross',
                PhMethod.graduated: 'Graduated',
              },
              onChanged: (v) => _change(s.copyWith(phMethod: v)),
            ),

          const SizedBox(height: 20),
          Text('Rates and thresholds', style: text.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Amounts in ${currency.code} (${currency.symbol}), '
            'whole units or two decimals.',
            style: text.bodySmall,
          ),
          const SizedBox(height: 8),
          for (final rule in _rules(s))
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: TextField(
                controller: _controllerFor(rule),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: rule.label,
                  helperText: rule.help,
                  prefixText: rule.kind == _Kind.money
                      ? '${currency.symbol} '
                      : null,
                  suffixText: rule.kind == _Kind.rate ? '%' : null,
                  errorText: _bad.contains(rule.label) ? rule.badValue : null,
                ),
              ),
            ),
          if (_slabsShown)
            TextField(
              controller: _slabs,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: 'Income-tax rates (threshold:percent)',
                helperText:
                    'The progressive rates on taxable income, lowest first: '
                    'income from each threshold is taxed at that percent. '
                    '$_check',
                errorText: _slabError,
              ),
            ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _save, child: const Text('Save rules')),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () {
              final defaults = TaxSettings.defaults(s.country).copyWith(
                annualEstimate: s.annualEstimate,
                gstRegistered: s.gstRegistered,
                phMethod: s.phMethod,
                schedule: s.schedule,
              );
              for (final c in _fields.values) {
                c.dispose();
              }
              _fields.clear();
              _slabs.text = slabsToText(defaults.slabs);
              setState(() {
                _bad.clear();
                _slabError = null;
                _draft = defaults;
              });
            },
            child: const Text('Back to the values the app shipped with'),
          ),

          const SizedBox(height: 28),
          Text('Your data', style: text.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Everything stays on this phone. There is no account, no server '
            'and no backup — these exports are the only copy you will have.',
            style: text.bodySmall,
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            icon: const Icon(Icons.table_view_outlined),
            label: const Text('Export entries (CSV)'),
            onPressed: _exportCsv,
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.event_available_outlined),
            label: const Text('Due dates as a calendar file'),
            onPressed: _exportCalendar,
          ),
          const SizedBox(height: 4),
          Text(
            'The app cannot wake your phone up on its own, so import this '
            'once and your own calendar raises the alarms — offline.',
            style: text.bodySmall,
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete everything on this phone'),
            onPressed: _deleteEverything,
          ),

          const SizedBox(height: 28),
          Text('What this app does not do', style: text.titleMedium),
          const SizedBox(height: 6),
          const Text(
            '· It does not file or pay anything. It works out what to keep '
            'back and when; you file and pay yourself.\n'
            '· It does not know the holiday calendar. A due date that falls '
            'on a weekend or a holiday usually moves to the next working '
            'day; the app shows the earlier, safer date.\n'
            '· It is not advice and it is not a tax return. It is one '
            'arithmetic working on the figures you typed and the rates you '
            'set.\n'
            '· It never connects to anything. Nothing you type leaves the '
            'phone unless you export it yourself.',
          ),
          const SizedBox(height: 16),
          Text(
            'Tax Jar — part of Open MSME. Free and open source, MIT licence.',
            style: text.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// `YYYYMMDDTHHMMSSZ`, the timestamp an iCalendar file wants.
String _stamp(DateTime utc) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${utc.year.toString().padLeft(4, '0')}${two(utc.month)}'
      '${two(utc.day)}T${two(utc.hour)}${two(utc.minute)}'
      '${two(utc.second)}Z';
}

/// A labelled pick-one row, for the handful of choices that are not numbers.
class _Choice<T extends Enum> extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.help,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final String help;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(label, style: text.labelLarge),
          const SizedBox(height: 6),
          SegmentedButton<T>(
            showSelectedIcon: false,
            segments: <ButtonSegment<T>>[
              for (final entry in options.entries)
                ButtonSegment<T>(value: entry.key, label: Text(entry.value)),
            ],
            selected: <T>{value},
            onSelectionChanged: (v) => onChanged(v.first),
          ),
          const SizedBox(height: 4),
          Text(help, style: text.bodySmall),
        ],
      ),
    );
  }
}
