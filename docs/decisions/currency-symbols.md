# Short currency symbols

Written 2026-12-23 ([#347](https://github.com/sharneng/spliit2go/issues/347)). Revises issue #37's rule that amounts always show the symbol the group stores.

## The problem

A Spliit group stores a currency code (`CNY`) and a symbol (`CN¥`). spliit-web sets the symbol from its currency list, `currency-data.json`, which gives each currency's full symbol: the one that can't be mistaken for another currency's. So a yuan group stores `CN¥`, Canadian dollars `CA$`, Swedish kronor `Skr`. Until now the app showed every amount with that stored symbol. In a group where everything is in one currency, the country letters are noise: a trip to Vietnam paid in yuan reads `CN¥` on every row, while a dollar group reads a plain `$`.

## Decisions

1. **Short symbols by default** (Kenneth): a group with a known currency code shows its currency's short symbol. These are CLDR's English narrow symbols, which JavaScript's `Intl.NumberFormat('en', {currencyDisplay: 'narrowSymbol'})` gives, kept in `Currency.narrowSymbol` where they differ from the full symbol: `¥` for CNY, `$` for AUD, CAD, HKD, MXN, NZD, SGD and COP, `kr` for DKK, SEK, NOK and ISK, `₹` for INR, `₺` for TRY, `lei` for RON. The rest are the same either way (`€`, `£`, `₩`, `R$`, `CHF`, ...). The data's own `symbol_native` isn't used: in its `en-US` entries CNY's is still `CN¥`, JPY's is the full-width `￥` and INR's is in Bengali script.
2. **One app setting for full symbols** (Kenneth): App settings → Currency → **Full currency symbols**, off by default, shows the stored symbols (`CN¥`, `CA$`), as spliit.app does. It applies at once, on every screen.
3. **Custom symbols as stored**: a group with no currency code, or a code the app doesn't know, has no short form; its symbol shows as typed, either way.
4. **Display only**: nothing stored changes, on the phone or the server. A new or edited group still saves the full symbol, so spliit.app and spliit-ios show what they did.
5. **A paid-in currency keeps its full symbol** (Kenneth): when an expense was paid in another currency, the expense form and its details name that currency by code (`CAD`) and keep its full symbol, so a CAD expense in a USD group never reads `$` twice. Only the group's own currency gets the short symbol.
6. **Reading amounts**: an amount pasted into the form is read with either symbol (`¥12.50` or `CN¥12.50`). Receipt scanning matches a receipt's currency by code, so it needs no change.
