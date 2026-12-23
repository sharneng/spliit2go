import 'currency.dart';

class Group {
  final String id;
  final String name;

  /// Server creation timestamp; unknown for older cached groups.
  final DateTime? createdAt;

  /// Free-text notes about the group -- the web app calls this field
  /// "Group information" (its Android/iOS counterparts call it "Notes";
  /// issue #23). Null/empty when unset.
  final String? information;

  /// The currency *symbol* used to display amounts (e.g. '\$', '€') --
  /// always set, defaulting to '\$' server-side even for a group with no
  /// [currencyCode]. Amounts show it with Full currency symbols on, and
  /// for a custom symbol; otherwise the currency's short one ([symbol],
  /// #347).
  final String currency;

  /// The ISO-4217 code backing [currency] (e.g. 'USD'), or null/empty
  /// when the group uses a free-typed custom currency symbol with no
  /// real code behind it -- see models/currency.dart's `Currency.custom`
  /// and issue #23's "Custom" option.
  final String? currencyCode;

  /// Decimal places of the group's currency (#251): every amount in the
  /// group is stored in units of 10^-[decimalDigits] -- 0 for yen, 2 for
  /// dollars and for a custom symbol.
  int get decimalDigits => currencyByCode(currencyCode).decimalDigits;

  /// The symbol amounts in this group show (#347): its currency's short
  /// one (¥ for CN¥), or with [full] the [currency] it stores, as
  /// spliit.app shows it. A custom symbol has no short form, so it's
  /// shown as stored either way. Display only: nothing stored changes.
  String symbol({required bool full}) {
    final known = currencyByCode(currencyCode);
    return full || known.code.isEmpty ? currency : known.shortSymbol;
  }

  final List<Participant> participants;

  const Group({
    required this.id,
    required this.name,
    this.createdAt,
    this.information,
    required this.currency,
    this.currencyCode,
    required this.participants,
  });
}

/// [participants] by name, then id (#218): the order every screen lists
/// them in, set as a group is fetched and as it's read from the cache.
/// The server returns them in no fixed order, which moved people around
/// between refreshes.
List<Participant> participantsByName(Iterable<Participant> participants) => [...participants]
  ..sort((a, b) {
    final name = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return name != 0 ? name : a.id.compareTo(b.id);
  });

class Participant {
  final String id;
  final String name;

  const Participant({required this.id, required this.name});

  Map<String, dynamic> toJson() => {'id': id, 'name': name};

  factory Participant.fromJson(Map<String, dynamic> json) =>
      Participant(id: json['id'] as String, name: json['name'] as String);
}
