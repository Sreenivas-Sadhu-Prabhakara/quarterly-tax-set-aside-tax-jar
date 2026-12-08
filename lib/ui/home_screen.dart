import 'package:flutter/material.dart';

import '../domain/book.dart';
import '../domain/dates.dart';
import '../domain/deadlines.dart';
import '../domain/jar.dart';
import '../domain/money.dart';
import '../domain/tax_rules.dart';
import 'app_scope.dart';
import 'common.dart';
import 'entry_sheets.dart';
import 'settings_screen.dart';
import 'theme.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  /// The start year being looked at; `null` follows today.
  int? _viewYear;
  Country? _viewCountry;

  @override
  Widget build(BuildContext context) {
    final store = JarScope.of(context);
    final book = store.book;
    final s = book.settings;
    final c = s.country.currency;
    final today = store.today;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    // A year picked in one country's book means nothing in the other's.
    if (_viewCountry != s.country) {
      _viewCountry = s.country;
      _viewYear = null;
    }
    final currentYear = TaxYear.containing(s.country, today);
    final year = TaxYear(s.country, _viewYear ?? currentYear.startYear);

    final jar = jarPosition(book);
    final summary = summarizeYear(book, year);
    final statuses = deadlineStatuses(book, year, today);
    final nags = reminders(book, today);
    final warnings = yearWarnings(book, summary);
    final suggestedById = <String, int>{
      for (final l in summary.lines) l.entry.id: l.suggested.total,
    };
    final entries = book.entriesIn(year).reversed.toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Tax Jar'),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: SegmentedButton<Country>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: <ButtonSegment<Country>>[
                for (final country in Country.values)
                  ButtonSegment(
                    value: country,
                    label: Text(country.code),
                    tooltip: country.label,
                  ),
              ],
              selected: <Country>{s.country},
              onSelectionChanged: (v) => store.setCountry(v.first),
            ),
          ),
          IconButton(
            tooltip: 'Rules and export',
            icon: const Icon(Icons.tune),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: <Widget>[
          if (!store.isPersistent || store.saveError != null)
            _Banner(
              icon: Icons.warning_amber,
              color: scheme.errorContainer,
              ink: scheme.onErrorContainer,
              text:
                  store.saveError ??
                  'This device gave the app no storage, so nothing typed here '
                      'will be kept.',
            ),
          for (final nag in nags) _NagCard(nag: nag, jar: jar, currency: c),

          // The jar ---------------------------------------------------------
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('In the jar', style: text.labelLarge),
                  Text(
                    formatMoney(jar.balance, c),
                    style: text.displaySmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text('Tax it has to cover: ${formatMoney(jar.owed, c)}'),
                  const SizedBox(height: 8),
                  if (jar.shortfall > 0)
                    Text(
                      'Short by ${formatMoney(jar.shortfall, c)}',
                      style: text.titleMedium?.copyWith(
                        color: AppTheme.badInk(scheme),
                        fontWeight: FontWeight.w700,
                      ),
                    )
                  else
                    Text(
                      jar.owed == 0 && jar.balance == 0
                          ? 'Nothing owed yet'
                          : jar.surplus > 0
                          ? 'Covered, with ${formatMoney(jar.surplus, c)} spare'
                          : 'Covered exactly',
                      style: text.titleMedium?.copyWith(
                        color: AppTheme.goodInk(scheme),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  if (jar.shortfall > 0) ...<Widget>[
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: () => showMoveSheet(
                        context,
                        EntryKind.topUp,
                        amount: jar.shortfall,
                      ),
                      child: const Text('Top up the shortfall'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                flex: 3,
                child: FilledButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('Log income'),
                  onPressed: () => showIncomeSheet(context),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: OutlinedButton(
                  onPressed: () =>
                      showMoveSheet(context, EntryKind.payment, year: year),
                  child: const Text('Tax paid'),
                ),
              ),
            ],
          ),

          // The year --------------------------------------------------------
          const SizedBox(height: 20),
          Row(
            children: <Widget>[
              IconButton(
                tooltip: 'Previous tax year',
                icon: const Icon(Icons.chevron_left),
                onPressed: () =>
                    setState(() => _viewYear = year.previous.startYear),
              ),
              Expanded(
                child: Text(
                  'Tax year ${year.label}',
                  textAlign: TextAlign.center,
                  style: text.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'Next tax year',
                icon: const Icon(Icons.chevron_right),
                onPressed: year.startYear >= currentYear.startYear + 1
                    ? null
                    : () => setState(() => _viewYear = year.next.startYear),
              ),
            ],
          ),
          for (final w in warnings)
            _Banner(
              icon: Icons.info_outline,
              color: scheme.tertiaryContainer,
              ink: scheme.onTertiaryContainer,
              text: w,
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                children: <Widget>[
                  _Line(
                    s.chargesGst ? 'Receipts (before GST)' : 'Receipts',
                    formatMoney(summary.totals.receipts, c),
                  ),
                  if (!s.usesEightPercent)
                    _Line(
                      'Taxable income '
                          '(${bpToInput(s.incomeShareBp)}% of receipts)',
                      formatMoney(summary.breakdown.taxableIncome, c),
                    ),
                  _Line(
                    'Income tax on receipts so far',
                    formatMoney(summary.breakdown.total, c),
                  ),
                  if (summary.totals.withheld > 0)
                    _Line(
                      'Already deducted by clients',
                      '− ${formatMoney(summary.totals.withheld, c)}',
                    ),
                  const Divider(),
                  for (final kind in TaxKind.values)
                    if (kind == TaxKind.incomeTax ||
                        summary.accrued.of(kind) > 0 ||
                        summary.paid.of(kind) > 0)
                      _Line(
                        '${kind.label} to set aside',
                        formatMoney(summary.accrued.of(kind), c),
                        sub: summary.paid.of(kind) > 0
                            ? 'paid ${formatMoney(summary.paid.of(kind), c)} · '
                                  'still to pay '
                                  '${formatMoney(summary.owed.of(kind), c)}'
                            : null,
                      ),
                  if (s.annualEstimate > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'Income tax is spread evenly over an expected '
                        '${formatMoney(s.annualEstimate, c)} for the year.',
                        style: text.bodySmall,
                      ),
                    ),
                ],
              ),
            ),
          ),

          // Due dates -------------------------------------------------------
          const SizedBox(height: 20),
          Text('Due dates', style: text.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Calendar dates on the rules you set. Weekends and holidays can '
            'move them — check current rules.',
            style: text.bodySmall,
          ),
          const SizedBox(height: 8),
          for (final st in statuses)
            _DeadlineTile(
              status: st,
              currency: c,
              onPay: st.remaining == 0
                  ? null
                  : () => showMoveSheet(
                      context,
                      EntryKind.payment,
                      amount: st.remaining,
                      taxKind: st.deadline.kind,
                      year: year,
                    ),
            ),

          // Entries ---------------------------------------------------------
          const SizedBox(height: 20),
          Text('Entries', style: text.titleMedium),
          if (entries.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'Nothing logged for ${year.label} yet. Log a payment when it '
                'lands and the jar tells you how much of it is not yours.',
                style: text.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          for (final e in entries)
            _EntryTile(
              entry: e,
              currency: c,
              suggested: suggestedById[e.id],
              onTap: () => e.kind == EntryKind.income
                  ? showIncomeSheet(context, existing: e)
                  : showMoveSheet(context, e.kind, existing: e),
              onDelete: () async {
                final ok = await confirm(
                  context,
                  title: 'Delete this entry?',
                  body: 'It is removed from the jar and cannot be brought '
                      'back.',
                  action: 'Delete',
                );
                if (ok) await store.deleteEntry(e.id);
              },
            ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.icon,
    required this.color,
    required this.ink,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final Color ink;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color,
        borderRadius: const BorderRadius.all(Radius.circular(12)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, color: ink),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: TextStyle(color: ink))),
        ],
      ),
    );
  }
}

class _NagCard extends StatelessWidget {
  const _NagCard({
    required this.nag,
    required this.jar,
    required this.currency,
  });

  final DeadlineStatus nag;
  final JarPosition jar;
  final Currency currency;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final overdue = nag.state == DeadlineState.overdue;
    final gap = nag.remaining - jar.balance;
    final cover = nag.remaining == 0
        ? ''
        : gap > 0
        ? ' The jar is ${formatMoney(gap, currency)} short of it.'
        : ' The jar covers it.';
    return _Banner(
      icon: overdue ? Icons.error_outline : Icons.notifications_active,
      color: overdue ? scheme.errorContainer : scheme.primaryContainer,
      ink: overdue ? scheme.onErrorContainer : scheme.onPrimaryContainer,
      text: '${nagLine(nag, currency)}$cover',
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {this.sub});

  final String label;
  final String value;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(child: Text(label)),
              const SizedBox(width: 12),
              Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ),
          if (sub != null) Text(sub!, style: text.bodySmall),
        ],
      ),
    );
  }
}

class _DeadlineTile extends StatelessWidget {
  const _DeadlineTile({
    required this.status,
    required this.currency,
    required this.onPay,
  });

  final DeadlineStatus status;
  final Currency currency;
  final VoidCallback? onPay;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final d = status.deadline;

    final (String chip, Color ink) = switch (status.state) {
      DeadlineState.overdue => ('Overdue', AppTheme.badInk(scheme)),
      DeadlineState.dueSoon => (
        status.daysLeft == 0 ? 'Today' : 'In ${status.daysLeft}d',
        scheme.primary,
      ),
      DeadlineState.done => (
        status.paid > 0 && status.required > 0 ? 'Paid' : 'Past',
        AppTheme.goodInk(scheme),
      ),
      DeadlineState.upcoming => ('', scheme.onSurfaceVariant),
    };

    final String amount;
    if (status.belowFloor) {
      amount = 'Nothing due in advance: the year\'s tax is under the '
          'advance-tax floor.';
    } else if (status.remaining > 0) {
      amount = status.paid > 0
          ? '${formatMoney(status.remaining, currency)} still to pay '
                '(of ${formatMoney(status.required, currency)} by this date)'
          : '${formatMoney(status.remaining, currency)} to pay';
    } else if (status.required > 0) {
      amount = '${formatMoney(status.required, currency)} — paid';
    } else {
      amount = d.fileEvenIfNil
          ? 'Nothing to pay on what is logged — the return is still filed.'
          : 'Nothing to pay on what is logged.';
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: const BorderRadius.all(Radius.circular(16)),
        onTap: onPay,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      d.due.label,
                      style: text.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (chip.isNotEmpty)
                    Text(
                      chip,
                      style: text.labelLarge?.copyWith(
                        color: ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 2),
              Text(d.title),
              Text(
                d.form,
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 4),
              Text(amount, style: const TextStyle(fontWeight: FontWeight.w600)),
              if (status.interestIfMissed > 0)
                Text(
                  'Short on the due date costs about '
                  '${formatMoney(status.interestIfMissed, currency)} in '
                  'interest (estimate — check current rules).',
                  style: text.bodySmall,
                ),
              if (onPay != null)
                Text(
                  'Tap to record the payment',
                  style: text.bodySmall?.copyWith(color: scheme.primary),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({
    required this.entry,
    required this.currency,
    required this.suggested,
    required this.onTap,
    required this.onDelete,
  });

  final Entry entry;
  final Currency currency;
  final int? suggested;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final e = entry;
    final (IconData icon, String what) = switch (e.kind) {
      EntryKind.income => (Icons.south_west, 'Income'),
      EntryKind.topUp => (Icons.savings_outlined, 'Jar top-up'),
      EntryKind.payment => (Icons.north_east, '${e.taxKind.label} paid'),
    };
    final String detail;
    if (e.kind == EntryKind.income) {
      final want = suggested ?? 0;
      detail = e.setAside >= want
          ? 'Set aside ${formatMoney(e.setAside, currency)}'
          : 'Set aside ${formatMoney(e.setAside, currency)} of '
                '${formatMoney(want, currency)}';
    } else {
      detail = '';
    }
    final subtitle = <String>[
      e.day.label,
      if (e.note.isNotEmpty) e.note,
      if (detail.isNotEmpty) detail,
    ].join(' · ');

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: scheme.onSurfaceVariant),
      title: Text('$what  ${formatMoney(e.amount, currency)}'),
      subtitle: Text(subtitle),
      onTap: onTap,
      trailing: IconButton(
        tooltip: 'Delete entry',
        icon: const Icon(Icons.delete_outline),
        onPressed: onDelete,
      ),
    );
  }
}
