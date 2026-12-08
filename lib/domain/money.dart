/// Money and rate arithmetic for the tax jar.
///
/// Every amount is a whole number of **minor units** in an `int` — paise for
/// Indian rupees, centavos for Philippine pesos. Every rate is a whole number
/// of **basis points** (1% = 100 bp). No `double` touches money anywhere.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

/// How a currency groups the digits to the left of the decimal point.
enum DigitGrouping {
  /// Last three digits, then groups of two: `12,34,567`.
  indian,

  /// Groups of three: `1,234,567`.
  western,
}

enum Currency {
  inr('INR', '₹', DigitGrouping.indian),
  php('PHP', '₱', DigitGrouping.western);

  const Currency(this.code, this.symbol, this.grouping);

  final String code;
  final String symbol;
  final DigitGrouping grouping;
}

/// Minor units in one major unit. 100 for both supported currencies.
const int minorPerMajor = 100;

/// The largest single amount the book accepts: 1,00,00,00,000 major units.
///
/// Anything bigger is a slipped finger, and the cap keeps `amount * rate`
/// inside the range a 64-bit integer holds exactly.
const int maxAmountMinor = 100000000000;

/// 100% in basis points.
const int fullBp = 10000;

String groupDigits(String digits, DigitGrouping grouping) {
  if (digits.length <= 3) return digits;
  switch (grouping) {
    case DigitGrouping.western:
      return _groupFromRight(digits, 3);
    case DigitGrouping.indian:
      final last3 = digits.substring(digits.length - 3);
      final rest = digits.substring(0, digits.length - 3);
      return '${_groupFromRight(rest, 2)},$last3';
  }
}

String _groupFromRight(String digits, int size) {
  final out = <String>[];
  var end = digits.length;
  while (end > size) {
    out.insert(0, digits.substring(end - size, end));
    end -= size;
  }
  out.insert(0, digits.substring(0, end));
  return out.join(',');
}

/// Formats [minor] for display, e.g. `₹1,20,000` or `₱200.50`. The fraction is
/// shown only when it is non-zero.
String formatMoney(int minor, Currency currency) {
  final negative = minor < 0;
  final abs = negative ? -minor : minor;
  final major = abs ~/ minorPerMajor;
  final frac = abs % minorPerMajor;
  final body = StringBuffer(groupDigits('$major', currency.grouping));
  if (frac != 0) body.write('.${frac.toString().padLeft(2, '0')}');
  return '${negative ? '-' : ''}${currency.symbol}$body';
}

/// `200` or `200.50`: no symbol, no grouping, so [parseMoney] reads it back.
String minorToInput(int minor) {
  final major = minor ~/ minorPerMajor;
  final frac = minor % minorPerMajor;
  return frac == 0 ? '$major' : '$major.${frac.toString().padLeft(2, '0')}';
}

/// `200.00`, for export files a spreadsheet reads back as a number.
String minorToDecimal(int minor) {
  final negative = minor < 0;
  final abs = negative ? -minor : minor;
  final frac = (abs % minorPerMajor).toString().padLeft(2, '0');
  return '${negative ? '-' : ''}${abs ~/ minorPerMajor}.$frac';
}

/// Reads a typed amount into minor units, or `null` if [raw] is not a
/// non-negative amount with at most two decimals and no more than
/// [maxAmountMinor]. Currency symbols, commas and spaces are ignored. A longer
/// fraction is rejected rather than silently rounded.
int? parseMoney(String raw) => _parseScaled(raw, maxAmountMinor);

/// Reads a typed percentage into basis points: `18` → 1800, `7.5` → 750.
/// `null` if it is not a number between 0 and 100 with at most two decimals.
int? parseRateBp(String raw) => _parseScaled(raw.replaceAll('%', ''), fullBp);

int? _parseScaled(String raw, int max) {
  final s = raw.replaceAll(RegExp(r'[₹₱,\s]'), '');
  final match = RegExp(r'^(\d{1,12})(?:\.(\d{1,2}))?$').firstMatch(s);
  if (match == null) return null;
  final whole = int.parse(match.group(1)!);
  final frac = int.parse((match.group(2) ?? '').padRight(2, '0'));
  final value = whole * 100 + frac;
  return value > max ? null : value;
}

/// `1800` → `18`, `750` → `7.5`.
String bpToInput(int bp) {
  final frac = bp % 100;
  if (frac == 0) return '${bp ~/ 100}';
  final text = frac.toString().padLeft(2, '0');
  return '${bp ~/ 100}.${text.endsWith('0') ? text[0] : text}';
}

/// [amount] × [rateBp], rounded half up to the minor unit.
int pctOf(int amount, int rateBp) => (amount * rateBp + fullBp ~/ 2) ~/ fullBp;

/// [a] × [b] ÷ [c], rounded half up, exact for any sizes ([BigInt] inside).
int mulDiv(int a, int b, int c) {
  final n = BigInt.from(a) * BigInt.from(b) * BigInt.two + BigInt.from(c);
  return (n ~/ (BigInt.from(c) * BigInt.two)).toInt();
}
