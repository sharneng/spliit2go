import 'dart:ui' show Locale;

/// One of Spliit's supported currencies, or the "Custom" pseudo-entry
/// ([Currency.custom], empty [code]) a group can use instead of a real
/// ISO currency -- mirrors the web app's fixed `supportedCurrencyCodes`
/// list and `currency-data.json` (src/lib/currency.ts in
/// spliit-app/spliit), with its `en-US` names and symbols. The names in
/// other languages are in `l10n/currency_names.dart` (#278).
///
/// Deliberately *not* the full ISO-4217 list: the web app's own currency
/// widget only ever offers these 34 codes -- issue #23's currency widget
/// mirrors that rather than listing currencies Spliit itself doesn't
/// recognize.
class Currency {
  final String code;
  final String name;
  final String symbol;

  /// How many decimal places the currency has (#251): amounts are stored
  /// in its smallest unit, 10^[decimalDigits] to one, as spliit-web's
  /// `amountAsMinorUnits` does -- so ¥1,000 is stored as 1000 and \$10 as
  /// 1000. From currency-data.json's `decimal_digits`: 2 for all but the
  /// 7 currencies with no minor unit in use; a custom symbol gets 2, like
  /// spliit-web's `getCurrencyFromGroup`.
  final int decimalDigits;

  /// The currency's short symbol (#347), where it differs from [symbol]:
  /// CLDR's English `narrowSymbol` (what JavaScript's
  /// `Intl.NumberFormat('en', {currencyDisplay: 'narrowSymbol'})` gives),
  /// so ¥ for CN¥ and \$ for CA\$. Use [shortSymbol].
  final String? narrowSymbol;

  const Currency({
    required this.code,
    required this.name,
    required this.symbol,
    this.decimalDigits = 2,
    this.narrowSymbol,
  });

  /// The symbol amounts show by default (#347): the short one, which a
  /// reader in the group's own currency knows without its country
  /// letters. [symbol], the full one, is what the group stores and what
  /// spliit.app shows; the app shows that with Full currency symbols on.
  String get shortSymbol => narrowSymbol ?? symbol;

  /// A group (or an expense's "paid in a different currency") that isn't
  /// one of the 34 known codes -- just a free-typed symbol, no exchange
  /// rate available. Matches a null/empty `currencyCode` from the server.
  static const custom = Currency(code: '', name: 'Custom', symbol: '');

  /// The web app's currency-selector.tsx hard-codes these 5 as the
  /// "Most common" bucket; everything else (other than [custom]) falls
  /// into "Other currencies".
  static const _commonCodes = {'USD', 'EUR', 'JPY', 'GBP', 'CNY'};
  bool get isCommon => _commonCodes.contains(code);

  /// A flag emoji built from this currency's first two letters (e.g.
  /// 'USD' -> US -> the US flag), the same heuristic the web app's
  /// currency-selector.tsx uses to pick a flag image (`code.slice(0,
  /// 2)` against flagcdn.com) -- computed locally instead of fetched, so
  /// the picker works offline like the rest of this app. Empty for
  /// [custom], which has no country to represent.
  String get flagEmoji {
    if (code.length < 2) return '';
    const base = 0x1F1E6; // Regional Indicator Symbol Letter A
    final a = code.codeUnitAt(0) - 'A'.codeUnitAt(0);
    final b = code.codeUnitAt(1) - 'A'.codeUnitAt(0);
    if (a < 0 || a > 25 || b < 0 || b > 25) return '';
    return String.fromCharCode(base + a) + String.fromCharCode(base + b);
  }

  @override
  String toString() => code.isEmpty ? name : '$name ($code)';
}

/// The 34 currencies Spliit supports, in the same order the web app
/// declares `supportedCurrencyCodes` (not alphabetical) -- names/symbols
/// are the `en-US` entries from currency-data.json; the short symbols
/// are CLDR's (#347).
///
/// [Currency.decimalDigits] is 2 unless given: JPY, HUF, ISK, IDR, KRW,
/// VND and COP have 0.
const List<Currency> supportedCurrencies = [
  Currency(code: 'USD', name: 'US Dollar', symbol: '\$'),
  Currency(code: 'EUR', name: 'Euro', symbol: '€'),
  Currency(code: 'JPY', name: 'Japanese Yen', symbol: '¥', decimalDigits: 0),
  Currency(code: 'BGN', name: 'Bulgarian Lev', symbol: 'BGN'),
  Currency(code: 'CZK', name: 'Czech Koruna', symbol: 'Kč'),
  Currency(code: 'DKK', name: 'Danish Krone', symbol: 'Dkr', narrowSymbol: 'kr'),
  Currency(code: 'GBP', name: 'British Pound', symbol: '£'),
  Currency(code: 'HUF', name: 'Hungarian Forint', symbol: 'Ft', decimalDigits: 0),
  Currency(code: 'PLN', name: 'Polish Zloty', symbol: 'zł'),
  Currency(code: 'RON', name: 'Romanian Leu', symbol: 'RON', narrowSymbol: 'lei'),
  Currency(code: 'SEK', name: 'Swedish Krona', symbol: 'Skr', narrowSymbol: 'kr'),
  Currency(code: 'CHF', name: 'Swiss Franc', symbol: 'CHF'),
  Currency(code: 'ISK', name: 'Icelandic Króna', symbol: 'Ikr', narrowSymbol: 'kr', decimalDigits: 0),
  Currency(code: 'NOK', name: 'Norwegian Krone', symbol: 'Nkr', narrowSymbol: 'kr'),
  Currency(code: 'TRY', name: 'Turkish Lira', symbol: 'TL', narrowSymbol: '₺'),
  Currency(code: 'AUD', name: 'Australian Dollar', symbol: 'AU\$', narrowSymbol: '\$'),
  Currency(code: 'BRL', name: 'Brazilian Real', symbol: 'R\$'),
  Currency(code: 'CAD', name: 'Canadian Dollar', symbol: 'CA\$', narrowSymbol: '\$'),
  Currency(code: 'CNY', name: 'Chinese Yuan', symbol: 'CN¥', narrowSymbol: '¥'),
  Currency(code: 'HKD', name: 'Hong Kong Dollar', symbol: 'HK\$', narrowSymbol: '\$'),
  Currency(code: 'IDR', name: 'Indonesian Rupiah', symbol: 'Rp', decimalDigits: 0),
  Currency(code: 'ILS', name: 'Israeli New Shekel', symbol: '₪'),
  Currency(code: 'INR', name: 'Indian Rupee', symbol: 'Rs', narrowSymbol: '₹'),
  Currency(code: 'KRW', name: 'South Korean Won', symbol: '₩', decimalDigits: 0),
  Currency(code: 'MKD', name: 'Macedonian Denar', symbol: 'MKD'),
  Currency(code: 'MXN', name: 'Mexican Peso', symbol: 'MX\$', narrowSymbol: '\$'),
  Currency(code: 'MYR', name: 'Malaysian Ringgit', symbol: 'RM'),
  Currency(code: 'NZD', name: 'New Zealand Dollar', symbol: 'NZ\$', narrowSymbol: '\$'),
  Currency(code: 'PHP', name: 'Philippine Peso', symbol: '₱'),
  Currency(code: 'SGD', name: 'Singapore Dollar', symbol: 'S\$', narrowSymbol: '\$'),
  Currency(code: 'THB', name: 'Thai Baht', symbol: '฿'),
  Currency(code: 'VND', name: 'Vietnamese Dong', symbol: '₫', decimalDigits: 0),
  Currency(code: 'ZAR', name: 'South African Rand', symbol: 'R'),
  Currency(code: 'COP', name: 'Colombian Peso', symbol: 'CO\$', narrowSymbol: '\$', decimalDigits: 0),
];

/// Looks up a currency by its ISO code (case-sensitive, matching the
/// wire format). Falls back to [Currency.custom] for null, empty, or an
/// unrecognized code -- same fallback the web app's own `getCurrency()`
/// uses.
Currency currencyByCode(String? code) {
  if (code == null || code.isEmpty) return Currency.custom;
  for (final c in supportedCurrencies) {
    if (c.code == code) return c;
  }
  return Currency.custom;
}

/// The currency a new group starts in (issue #115): the one the phone's
/// region uses, like spliit-ios's `GroupFormDraft(newGroupIn:)`, when
/// Spliit supports it; otherwise US dollars, spliit-web's default.
///
/// Decided by the region alone, so English on a Japanese phone gets yen.
/// Every supported code but EUR starts with its country's ISO code (USD,
/// JPY, CHF, ...); the euro's countries are listed, including Bulgaria
/// (euro since 2026-01-01, so not BGN), and Liechtenstein uses francs.
Currency defaultCurrencyFor(Locale locale) {
  final region = locale.countryCode?.toUpperCase();
  if (region == null || region.isEmpty) return currencyByCode('USD');
  if (_euroRegions.contains(region)) return currencyByCode('EUR');
  if (region == 'LI') return currencyByCode('CHF');
  for (final c in supportedCurrencies) {
    if (c.code != 'EUR' && c.code.startsWith(region)) return c;
  }
  return currencyByCode('USD');
}

const _euroRegions = {
  'AT', 'BE', 'BG', 'CY', 'DE', 'EE', 'ES', 'FI', 'FR', 'GR', 'HR', 'IE',
  'IT', 'LT', 'LU', 'LV', 'MT', 'NL', 'PT', 'SI', 'SK',
  // Outside the EU.
  'AD', 'MC', 'SM', 'VA', 'ME', 'XK',
};
