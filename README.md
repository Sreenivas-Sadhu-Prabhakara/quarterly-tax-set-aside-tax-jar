# Tax Jar — quarterly tax set-aside for freelancers (India + Philippines)

A client pays you. Part of that money was never yours — you are just holding it for the tax
department. **Tax Jar** tells you how much, the moment the payment lands, keeps a running
total of what the jar holds against what it owes, and names every quarterly due date before
it arrives. Offline, on the phone, no account.

Explainer site: **[docs/index.html](docs/index.html)** ·
part of [Open MSME](https://sreenivas-sadhu-prabhakara.github.io/openmsme/).

## What it does

- **Prices every receipt.** Log a payment and the app computes the tax that receipt has
  created on the year so far — the real progressive arithmetic, not a flat percentage — and
  suggests moving exactly that much into the jar.
- **Shows the shortfall in figures.** You record what you *actually* moved. Move less than
  suggested and the gap sits on the first screen with a one-tap top-up, instead of
  appearing as a surprise on the due date.
- **Spreads the tax evenly, if you want.** Enter what you expect to bill for the year and
  every receipt carries the same share of the year's tax, from the first one.
- **Names the dates and what each needs.** Every due date of the tax year, with the amount
  owed by it, what has been paid against it, and what is still short. Tap a date to record
  the payment; the jar and the debt come down together.
- **Two countries, two separate books.** An Indian book on the April–March year and a
  Philippine book on the calendar year — separate entries, currencies and rules.
- **Keeps the other taxes apart.** Indian GST is taken out of a GST-inclusive invoice
  exactly and saved as its own pot with its own GSTR-3B dates; so is the Philippine
  percentage tax. Paying one never pays the other.
- **Credits tax already withheld.** TDS in India, creditable withholding tax on BIR Form
  2307 in the Philippines — entered with the receipt, it comes off what the jar needs.
- **Reminds you between visits.** The due dates export as a standard iCalendar `.ics` file
  with two alarms each; your own calendar does the nagging, offline.
- **Every rate is an editable field.** The slab table, the income share, the rebate, cess,
  the advance-tax floor, GST, the 8% option, the percentage tax — all yours to set, each
  labelled *check current rules*.
- **Integer money.** Paise and centavos as 64-bit integers, rates as basis points. No
  floating-point arithmetic touches money anywhere.
- **Offline and private.** No account, no server, no analytics, no network calls at all.

## Who it's for

People paid in lumps, at irregular intervals, with nobody deducting tax for them:
freelancers, consultants, independent professionals, online sellers and small service
providers in **India** and the **Philippines**. The problem is not knowing the rates — it is
that the money arrives in one pocket and leaves from another months later, and in between it
gets spent.

It handles one person's own receipts. It is not a bookkeeping package and not a filing tool.

## The named rules it implements

Each row is a rule the app models. **Every rate, threshold and due day is an editable field
in the app, with the shipped value as a starting point only** — the app makes no network
calls and so cannot learn that a figure has changed. Check them all against the current
rules before relying on an amount.

| Rule | Named in | What the app does with it |
| --- | --- | --- |
| Presumptive income from a profession | Income-tax Act, **section 44ADA** (India) | Treats a set share of gross receipts as taxable income (editable; ships at 50%), and warns when yearly receipts pass the scheme's ceiling |
| Rebate on low income | Income-tax Act, **section 87A** (India) | Wipes out tax up to an income limit, capped, with the marginal relief just above the limit |
| Health and education cess | India | Adds a percentage on the tax after the rebate |
| Liability for advance tax | Income-tax Act, **section 208** (India) | Nothing is due in advance if the year's tax is under the floor — the app says so against each date |
| Advance-tax instalments | India, **Challan ITNS 280** | Four instalments on 15 Jun / Sep / Dec / Mar with the cumulative share due by each, or the whole amount on 15 March on the presumptive schedule |
| Interest on a short instalment | Income-tax Act, **section 234C** (India) | Estimates, as simple interest per month at the rate you set, what being short on a date would cost |
| GST return and payment | India, **GSTR-3B** (monthly, or quarterly under QRMP) | Extracts GST from a GST-inclusive invoice, keeps it as its own pot, and places each return on the due day you set |
| Quarterly income tax | Philippines, **BIR Form 1701Q** | Returns for the first three quarters, due 15 May, 15 August and 15 November |
| Annual income tax | Philippines, **BIR Form 1701 / 1701A** | The annual return, due 15 April after the year ends |
| Quarterly percentage tax | Philippines, **BIR Form 2551Q** | Percentage tax on gross receipts, due within 25 days of each quarter closing — on the graduated method only |
| The 8% option on gross receipts | Philippines | A single rate on gross receipts above an exemption, in place of both the graduated income tax and the percentage tax |
| Graduated income-tax rates | Philippines | Progressive rates on net income, with the 40% optional standard deduction as the default income share |
| Creditable withholding tax | Philippines, **BIR Form 2307**; TDS in India | Tax a client already paid on your behalf comes off what the jar needs, instead of being saved twice |
| Calendar file | **RFC 5545** iCalendar | Exports each deadline as an all-day event with two alarms, so your own calendar reminds you offline |

The rules themselves are plain Dart in [`lib/domain/`](lib/domain) — the tax arithmetic in
[`jar.dart`](lib/domain/jar.dart), the rates and their defaults in
[`tax_rules.dart`](lib/domain/tax_rules.dart), the dates in
[`deadlines.dart`](lib/domain/deadlines.dart) — with no Flutter import anywhere in that
directory, and a test that fails the build if one appears.

## Install and run

Flutter 3.44 or newer.

```sh
git clone https://github.com/Sreenivas-Sadhu-Prabhakara/quarterly-tax-set-aside-tax-jar.git
cd quarterly-tax-set-aside-tax-jar

flutter pub get
flutter run                 # on a connected phone or emulator

flutter test                # the tax arithmetic, the dates and the screens
flutter analyze

flutter build apk --release # Android
flutter build ios --release # iOS, on a Mac with Xcode
```

The app asks for no permissions and creates no account. It opens on an empty Indian book;
the **IN / PH** switch in the title bar moves between the two books, and the **tune** icon
opens the rules and the exports.

Two packages are used, each for something the app cannot do itself:
`shared_preferences` keeps the books on the phone, and `share_plus` hands the CSV and the
calendar file to your own apps. Everything else is Flutter and plain Dart.

## What it stores

One JSON document on the phone, holding both books: the entries and the rates you set.
No server, no sync, no analytics. If the phone refuses the app storage, the jar still opens
and still adds up — and says so on the first screen, rather than losing entries quietly.

Because that document is the only copy, export it now and then: the settings screen hands a
CSV of every entry to your own share sheet, with amounts as plain decimals a spreadsheet
reads as numbers.

## Scope and accuracy — what it does *not* do

- **It is not tax advice and not a tax return.** It is arithmetic on the figures you type
  and the rates you set, meant to stop you spending money that is not yours. Check the
  rates, thresholds and dates against the current rules, or with your accountant, before
  you pay anything.
- **It does not file and does not pay.** No connection to the Income Tax Department, the
  GST portal or the BIR; no e-filing, no challan generation, no payment gateway.
- **It does not know your whole tax position.** It works only from the receipts you log.
  Salary, interest, rent, capital gains, foreign income, deductions and exemptions you may
  claim, losses carried forward, itemised expenses, the old Indian regime and the Philippine
  rules for a mixed-income earner are all outside it. If you have income this app never
  sees, its figures are a floor, not your bill.
- **It does not know the holiday calendar.** Due dates are calendar dates. One falling on a
  weekend or a public holiday usually moves to the next working day; the app always shows
  the earlier, safer date.
- **The interest figure is an estimate.** Simple interest per month at the rate you set,
  shown to make the cost of being short concrete. It is not the computation a tax authority
  will do, which depends on the exact dates of payment.
- **It does not raise its own notifications.** The app cannot wake the phone, so it does not
  pretend to: the reminding between visits is done by the calendar file you import.
- **There is no cloud backup and no sync.** The books live on one phone. If it is lost,
  wiped or reset, they go with it, and the CSV export is the only backup.

## Licence

MIT — see [LICENSE](LICENSE). Part of **Open MSME**, open-source software for micro and
small businesses in India and the Philippines.
