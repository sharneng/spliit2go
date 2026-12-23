import 'package:flutter_test/flutter_test.dart';
import 'package:spliit2go/models/currency.dart';
import 'package:spliit2go/models/group.dart';

// #347: amounts show a currency's short symbol unless Full currency
// symbols is on; a custom symbol is shown as stored either way.
void main() {
  Group group(String currency, String? code) =>
      Group(id: 'g', name: 'G', currency: currency, currencyCode: code, participants: const []);

  test('a known currency shows its short symbol, or the stored one when full', () {
    final yuan = group('CN¥', 'CNY');
    expect(yuan.symbol(full: false), '¥');
    expect(yuan.symbol(full: true), 'CN¥');
    final canadian = group('CA\$', 'CAD');
    expect(canadian.symbol(full: false), '\$');
    expect(canadian.symbol(full: true), 'CA\$');
  });

  test('a currency whose symbols are the same shows it either way', () {
    final euro = group('€', 'EUR');
    expect(euro.symbol(full: false), '€');
    expect(euro.symbol(full: true), '€');
  });

  test('a custom symbol, or a code the app does not know, shows as stored', () {
    for (final g in [group('pts', null), group('pts', ''), group('XB', 'XBT')]) {
      expect(g.symbol(full: false), g.currency);
      expect(g.symbol(full: true), g.currency);
    }
  });

  test('short symbols are CLDR\'s narrow ones', () {
    String short(String code) => currencyByCode(code).shortSymbol;
    expect({for (final c in ['CNY', 'JPY', 'AUD', 'SGD', 'SEK', 'INR', 'TRY', 'RON', 'GBP', 'CHF'])
      c: short(c)}, {
      'CNY': '¥', 'JPY': '¥', 'AUD': '\$', 'SGD': '\$', 'SEK': 'kr',
      'INR': '₹', 'TRY': '₺', 'RON': 'lei', 'GBP': '£', 'CHF': 'CHF',
    });
  });
}
