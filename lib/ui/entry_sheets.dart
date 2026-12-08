import 'package:flutter/material.dart';

import '../domain/book.dart';
import '../domain/dates.dart';
import '../domain/jar.dart';
import '../domain/money.dart';
import '../domain/tax_rules.dart';
import 'app_scope.dart';
import 'common.dart';

/// Opens the sheet that logs a receipt, or edits [existing].
Future<void> showIncomeSheet(BuildContext context, {Entry? existing}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _IncomeSheet(existing: existing),
    );

/// Opens the sheet that records a jar top-up or a tax payment.
Future<void> showMoveSheet(
  BuildContext context,
  EntryKind kind, {
  Entry? existing,
  int? amount,
  TaxKind? taxKind,
  TaxYear? year,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _MoveSheet(
    kind: existing?.kind ?? kind,
    existing: existing,
    amount: amount,
    taxKind: taxKind,
    year: year,
  ),
);

class _IncomeSheet extends StatefulWidget {
  const _IncomeSheet({this.existing});

  final Entry? existing;

  @override
  State<_IncomeSheet> createState() => _IncomeSheetState();
}

class _IncomeSheetState extends State<_IncomeSheet> {
  final _amount = TextEditingController();
  final _withheld = TextEditingController();
  final _setAside = TextEditingController();
  final _note = TextEditingController();
  Day? _day;
  bool _gst = false;

  /// Once the user types their own figure, the suggestion stops overwriting
  /// it.
  bool _setAsideTouched = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final store = JarScope.read(context);
    final e = widget.existing;
    _day = e?.day ?? store.today;
    _gst = e?.gstCharged ?? store.book.settings.chargesGst;
    if (e != null) {
      _amount.text = minorToInput(e.amount);
      if (e.withheld > 0) _withheld.text = minorToInput(e.withheld);
      _setAside.text = minorToInput(e.setAside);
      _note.text = e.note;
      _setAsideTouched = true;
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _withheld.dispose();
    _setAside.dispose();
    _note.dispose();
    super.dispose();
  }

  int? get _amountMinor {
    final v = parseMoney(_amount.text);
    return v == null || v == 0 ? null : v;
  }

  int? get _withheldMinor =>
      _withheld.text.trim().isEmpty ? 0 : parseMoney(_withheld.text);

  Entry? _draft(String id) {
    final amount = _amountMinor;
    final withheld = _withheldMinor;
    if (amount == null || withheld == null || withheld > amount) return null;
    return Entry(
      id: id,
      kind: EntryKind.income,
      day: _day!,
      amount: amount,
      withheld: withheld,
      gstCharged: _gst,
      setAside: parseMoney(_setAside.text) ?? 0,
      note: _note.text.trim(),
    );
  }

  void _recalc() {
    setState(() {
      if (_setAsideTouched) return;
      final book = JarScope.read(context).book;
      final draft = _draft(widget.existing?.id ?? '_draft');
      _setAside.text = draft == null
          ? ''
          : minorToInput(suggestFor(book, draft).total);
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = JarScope.of(context);
    final book = store.book;
    final s = book.settings;
    final c = s.country.currency;
    final scheme = Theme.of(context).colorScheme;

    final id = widget.existing?.id ?? '_draft';
    final draft = _draft(id);
    final suggested = draft == null ? null : suggestFor(book, draft);
    final setAside = parseMoney(_setAside.text);
    final withheld = _withheldMinor;
    final amount = _amountMinor;

    String? withheldError;
    if (withheld == null) {
      withheldError = 'Enter an amount, or leave it empty.';
    } else if (amount != null && withheld > amount) {
      withheldError = 'More than the amount billed.';
    }

    final canSave = draft != null && setAside != null;

    return SheetFrame(
      title: widget.existing == null ? 'Log income' : 'Edit income',
      action: 'Save',
      onAction: !canSave
          ? null
          : () async {
              final entry = _draft(widget.existing?.id ?? store.newId())!;
              final navigator = Navigator.of(context);
              final messenger = ScaffoldMessenger.of(context);
              await store.saveEntry(entry);
              navigator.pop();
              messenger
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    content: Text(
                      'Saved. ${formatMoney(entry.setAside, c)} in the jar '
                      'for this one.',
                    ),
                  ),
                );
            },
      children: <Widget>[
        MoneyField(
          controller: _amount,
          label: 'Amount billed',
          currency: c,
          autofocus: widget.existing == null,
          helper: s.chargesGst
              ? 'The invoice total, GST included, before anything the client '
                    'deducted.'
              : 'The invoice total, before anything the client deducted.',
          onChanged: (_) => _recalc(),
        ),
        DateRow(
          label: 'Received',
          day: _day!,
          onChanged: (d) {
            _day = d;
            _recalc();
          },
        ),
        MoneyField(
          controller: _withheld,
          label: 'Tax the client deducted (optional)',
          currency: c,
          helper: s.country == Country.india
              ? 'TDS deducted before paying you. It is already with the tax '
                    'department, so it comes off what the jar needs.'
              : 'Creditable withholding tax on your BIR Form 2307. It is '
                    'already with the BIR, so it comes off what the jar needs.',
          error: withheldError,
          onChanged: (_) => _recalc(),
        ),
        if (s.chargesGst)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('GST charged at ${bpToInput(s.gstRateBp)}%'),
            subtitle: const Text('Turn off for an invoice with no GST on it.'),
            value: _gst,
            onChanged: (v) {
              _gst = v;
              _recalc();
            },
          ),
        TextField(
          controller: _note,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Client or note'),
        ),
        if (suggested != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Set aside ${formatMoney(suggested.total, c)}',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (final kind in TaxKind.values)
                    if (suggested.of(kind) > 0 || kind == TaxKind.incomeTax)
                      Text(
                        '${kind.label}: '
                        '${formatMoney(suggested.of(kind), c)}',
                      ),
                  if (suggested.incomeTax == 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'No income tax on this receipt on the year so far. '
                        'Add an expected yearly total in the rules to spread '
                        'the tax evenly instead.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                ],
              ),
            ),
          ),
        MoneyField(
          controller: _setAside,
          label: 'Moved to the jar',
          currency: c,
          helper: 'What you actually moved. Less than the suggestion shows up '
              'as a shortfall on the home screen.',
          error: setAside == null && _setAside.text.isNotEmpty
              ? 'Enter an amount.'
              : null,
          onChanged: (_) => setState(() => _setAsideTouched = true),
        ),
      ],
    );
  }
}

class _MoveSheet extends StatefulWidget {
  const _MoveSheet({
    required this.kind,
    this.existing,
    this.amount,
    this.taxKind,
    this.year,
  });

  final EntryKind kind;
  final Entry? existing;
  final int? amount;
  final TaxKind? taxKind;
  final TaxYear? year;

  @override
  State<_MoveSheet> createState() => _MoveSheetState();
}

class _MoveSheetState extends State<_MoveSheet> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  Day? _day;
  TaxKind _taxKind = TaxKind.incomeTax;
  int? _forYear;
  bool _started = false;

  bool get _isPayment => widget.kind == EntryKind.payment;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final store = JarScope.read(context);
    final e = widget.existing;
    _day = e?.day ?? store.today;
    _taxKind = e?.taxKind ?? widget.taxKind ?? TaxKind.incomeTax;
    _forYear =
        e?.forYear ??
        widget.year?.startYear ??
        TaxYear.containing(store.book.country, store.today).startYear;
    final amount = e?.amount ?? widget.amount;
    if (amount != null && amount > 0) _amount.text = minorToInput(amount);
    _note.text = e?.note ?? '';
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = JarScope.of(context);
    final s = store.book.settings;
    final c = s.country.currency;
    final amount = parseMoney(_amount.text);
    final valid = amount != null && amount > 0;

    final kinds = <TaxKind>{
      TaxKind.incomeTax,
      if (s.chargesGst) TaxKind.gst,
      if (s.chargesPercentageTax) TaxKind.percentageTax,
      _taxKind,
    };
    final current = TaxYear.containing(s.country, store.today);
    final years = <int>{
      current.previous.startYear,
      current.startYear,
      _forYear!,
    }.toList()..sort();

    return SheetFrame(
      title: _isPayment ? 'Tax paid' : 'Top up the jar',
      action: 'Save',
      onAction: !valid
          ? null
          : () async {
              final navigator = Navigator.of(context);
              await store.saveEntry(
                Entry(
                  id: widget.existing?.id ?? store.newId(),
                  kind: widget.kind,
                  day: _day!,
                  amount: amount,
                  taxKind: _taxKind,
                  forYear: _isPayment ? _forYear : null,
                  note: _note.text.trim(),
                ),
              );
              navigator.pop();
            },
      children: <Widget>[
        MoneyField(
          controller: _amount,
          label: _isPayment ? 'Amount paid' : 'Amount moved into the jar',
          currency: c,
          autofocus: widget.existing == null && widget.amount == null,
          helper: _isPayment
              ? 'Paying tax takes this much out of the jar.'
              : 'Extra money moved in to close a shortfall.',
          onChanged: (_) => setState(() {}),
        ),
        DateRow(
          label: _isPayment ? 'Paid' : 'Moved',
          day: _day!,
          onChanged: (d) => setState(() => _day = d),
        ),
        if (_isPayment && kinds.length > 1)
          SegmentedButton<TaxKind>(
            showSelectedIcon: false,
            segments: <ButtonSegment<TaxKind>>[
              for (final k in kinds) ButtonSegment(value: k, label: Text(k.label)),
            ],
            selected: <TaxKind>{_taxKind},
            onSelectionChanged: (v) => setState(() => _taxKind = v.first),
          ),
        if (_isPayment) ...<Widget>[
          Text(
            'Which tax year is it for? A return for one year is often paid '
            'in the next.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: <ButtonSegment<int>>[
              for (final y in years)
                ButtonSegment(
                  value: y,
                  label: Text(TaxYear(s.country, y).label),
                ),
            ],
            selected: <int>{_forYear!},
            onSelectionChanged: (v) => setState(() => _forYear = v.first),
          ),
        ],
        TextField(
          controller: _note,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: _isPayment ? 'Reference or note' : 'Note',
          ),
        ),
      ],
    );
  }
}
