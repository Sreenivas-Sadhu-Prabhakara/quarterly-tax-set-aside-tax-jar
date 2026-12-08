import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tax_jar/data/jar_repository.dart';
import 'package:tax_jar/data/jar_store.dart';
import 'package:tax_jar/domain/book.dart';
import 'package:tax_jar/domain/dates.dart';
import 'package:tax_jar/domain/money.dart';
import 'package:tax_jar/domain/tax_rules.dart';
import 'package:tax_jar/main.dart';

/// These run the real widget tree over a book held in memory, so they cover
/// what the unit tests cannot: that the suggestion the screens show is the one
/// the domain worked out, that nothing reaches the book until Save is pressed,
/// and that a rule typed on the settings screen is the rule the jar then uses.
///
/// `JarRepository.unavailable()` keeps the test off the storage plugin; the
/// store, the screens and the arithmetic are the real ones.
/// [height] is the viewport in logical pixels. The settings screen is a long
/// form, and a viewport tall enough to hold it keeps these tests about the
/// rules rather than about scrolling.
Future<JarStore> pumpApp(WidgetTester tester, {double height = 1400}) async {
  // A phone's width; see [height].
  tester.view.physicalSize = Size(420, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  // Mid-June 2026: inside Indian FY 2026-27, before every one of its due
  // dates, so the dates on screen do not drift with the day the test is run.
  final store = JarStore(
    JarRepository.unavailable(),
    clock: () => DateTime(2026, 6, 10, 9),
  );
  await tester.pumpWidget(TaxJarApp(store: store));
  await tester.pumpAndSettle();
  return store;
}

Finder _field(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byType(TextField),
);

void main() {
  testWidgets('an empty jar opens on the Indian book and invites an entry', (
    tester,
  ) async {
    final store = await pumpApp(tester);

    expect(store.book.country, Country.india);
    expect(find.text('Tax Jar'), findsOneWidget);
    expect(find.text('In the jar'), findsOneWidget);
    expect(find.text('₹0'), findsWidgets);
    expect(find.text('Nothing owed yet'), findsOneWidget);
    expect(find.text('Log income'), findsOneWidget);
    expect(find.text('Tax year FY 2026-27'), findsOneWidget);

    // A device with no storage has to say so rather than lose entries quietly.
    expect(
      find.textContaining('gave the app no storage'),
      findsOneWidget,
      reason: 'the unavailable repository must be visible to the user',
    );

    // The presumptive schedule is the starting value, so one advance-tax date.
    expect(find.textContaining('Challan ITNS 280'), findsOneWidget);
    expect(find.text('15 Mar 2027'), findsOneWidget);
  });

  testWidgets('income is priced, and nothing is saved until Save', (
    tester,
  ) async {
    final store = await pumpApp(tester);

    await tester.tap(find.text('Log income'));
    await tester.pumpAndSettle();

    final save = find.widgetWithText(FilledButton, 'Save');
    expect(
      tester.widget<FilledButton>(save).onPressed,
      isNull,
      reason: 'an empty sheet cannot be saved',
    );

    await tester.enterText(_field('Amount billed'), '4000000');
    await tester.pumpAndSettle();

    // The sheet suggests a figure and prefills the jar field with it.
    final suggestion = find.textContaining('Set aside ₹');
    expect(suggestion, findsOneWidget);
    final shown = tester.widget<Text>(suggestion.first).data!;
    final moved = tester.widget<TextField>(_field('Moved to the jar'));
    final prefilled = parseMoney(moved.controller!.text);
    expect(prefilled, isNotNull);
    expect(prefilled, greaterThan(0));
    expect(
      shown,
      'Set aside ${formatMoney(prefilled!, Currency.inr)}',
      reason: 'the jar field is prefilled with the figure on the card',
    );

    // Still nothing in the book.
    expect(store.book.entries, isEmpty);

    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(store.book.entries, hasLength(1));
    final entry = store.book.entries.single;
    expect(entry.kind, EntryKind.income);
    expect(entry.amount, 400000000, reason: '₹40,00,000 in paise');
    expect(entry.day, Day(2026, 6, 10));
    expect(
      entry.setAside,
      greaterThan(0),
      reason: 'the suggestion was carried into the entry',
    );

    // The home screen now shows the jar holding exactly what was moved.
    expect(find.textContaining('Income  ₹'), findsOneWidget);
    expect(find.text('Nothing owed yet'), findsNothing);
  });

  testWidgets('a short jar offers the top-up and the top-up fills it', (
    tester,
  ) async {
    final store = await pumpApp(tester);

    await tester.tap(find.text('Log income'));
    await tester.pumpAndSettle();
    await tester.enterText(_field('Amount billed'), '4000000');
    await tester.pumpAndSettle();
    // Deliberately move less than the suggestion.
    await tester.enterText(_field('Moved to the jar'), '1000');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Save'));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Short by ₹'), findsOneWidget);

    await tester.tap(find.text('Top up the shortfall'));
    await tester.pumpAndSettle();

    // The sheet opens prefilled with the shortfall.
    expect(find.text('Top up the jar'), findsOneWidget);
    final amount = tester.widget<TextField>(
      _field('Amount moved into the jar'),
    );
    expect(amount.controller!.text, isNot('0'));

    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Save'));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(store.book.entries.where((e) => e.kind == EntryKind.topUp), isNotEmpty);
    expect(find.textContaining('Short by ₹'), findsNothing);
    expect(find.textContaining('Covered'), findsOneWidget);
  });

  testWidgets('a rule typed on the settings screen is the rule the jar uses', (
    tester,
  ) async {
    final store = await pumpApp(tester, height: 4800);

    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();

    expect(find.text('Rules and export — India'), findsOneWidget);
    expect(find.textContaining('check them against the current rules'),
        findsOneWidget);

    const shareLabel = 'Share of receipts that is taxable income';

    // Nonsense is refused and the old rule stands.
    await tester.enterText(_field(shareLabel), 'half');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save rules'));
    await tester.pumpAndSettle();
    expect(find.textContaining('A percentage between 0 and 100'), findsOneWidget);
    expect(store.book.settings.incomeShareBp, 5000);

    // A real percentage is taken.
    await tester.enterText(_field(shareLabel), '62.5');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save rules'));
    await tester.pumpAndSettle();
    expect(store.book.settings.incomeShareBp, 6250);
  });

  testWidgets('the slab table is rejected unless it reads as a rate table', (
    tester,
  ) async {
    final store = await pumpApp(tester, height: 4800);
    final before = store.book.settings.slabs.length;

    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();

    const label = 'Income-tax rates (threshold:percent)';
    await tester.enterText(_field(label), '400000:5, 0:0');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save rules'));
    await tester.pumpAndSettle();
    expect(find.textContaining('higher than the last'), findsOneWidget);
    expect(store.book.settings.slabs, hasLength(before));

    await tester.enterText(_field(label), '0:0, 300000:10, 900000:25');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save rules'));
    await tester.pumpAndSettle();
    expect(store.book.settings.slabs, hasLength(3));
    expect(store.book.settings.slabs.last.rateBp, 2500);
  });

  testWidgets('each country keeps its own book, currency and rules', (
    tester,
  ) async {
    final store = await pumpApp(tester);

    await tester.tap(find.text('Log income'));
    await tester.pumpAndSettle();
    await tester.enterText(_field('Amount billed'), '100000');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Save'));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('PH'));
    await tester.pumpAndSettle();

    expect(store.book.country, Country.philippines);
    expect(store.book.entries, isEmpty, reason: 'the peso book is its own');
    expect(find.text('₱0'), findsWidgets);
    expect(find.text('Tax year 2026'), findsOneWidget);
    expect(find.textContaining('BIR Form 1701Q'), findsWidgets);

    // The 8% option is the starting value, so no percentage-tax dates and no
    // taxable-income share to set.
    expect(find.textContaining('BIR Form 2551Q'), findsNothing);

    await tester.tap(find.text('IN'));
    await tester.pumpAndSettle();
    expect(store.book.entries, hasLength(1), reason: 'the rupee book is intact');
  });

  testWidgets('the Philippine percentage tax appears on the graduated method', (
    tester,
  ) async {
    final store = await pumpApp(tester, height: 4800);
    await tester.tap(find.text('PH'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Graduated'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save rules'));
    await tester.pumpAndSettle();

    expect(store.book.settings.phMethod, PhMethod.graduated);
    expect(store.book.settings.chargesPercentageTax, isTrue);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.textContaining('BIR Form 2551Q'), findsWidgets);
  });
}
