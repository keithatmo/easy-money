/// Which side of an institution's quote a rate belongs to, from the point of
/// view of the user.
enum InstitutionRateSide {
  /// What the institution pays when the user sells it the currency.
  buy,

  /// What the user pays to buy the currency from the institution.
  sell,
}

/// A rate worth remembering that was observed in a transfer.
class ObservedInstitutionRate {
  const ObservedInstitutionRate({
    required this.currencyCode,
    required this.side,
    required this.rate,
  });

  final String currencyCode;
  final InstitutionRateSide side;

  /// Price of 1 unit of [currencyCode] in the base currency.
  final double rate;

  @override
  bool operator ==(Object other) =>
      other is ObservedInstitutionRate &&
      other.currencyCode == currencyCode &&
      other.side == side &&
      other.rate == rate;

  @override
  int get hashCode => Object.hash(currencyCode, side, rate);

  @override
  String toString() => 'ObservedInstitutionRate($currencyCode, $side, $rate)';
}

/// Rate (units of [toCurrency] per 1 unit of [fromCurrency]) an institution
/// applies to a transfer, or null when a quote it needs is missing.
///
/// Every quote is the price of 1 unit of a currency in [baseCurrency]. Moving
/// money out of [fromCurrency] means selling it to the institution (its buy
/// rate), moving money into [toCurrency] means buying it from the institution
/// (its sell rate). The base currency is worth 1 of itself, so it needs no
/// quote. Converting between two foreign currencies goes through the base:
/// `buy(from) / sell(to)`.
double? institutionTransferRate({
  required String fromCurrency,
  required String toCurrency,
  required String baseCurrency,
  double? fromBuyRate,
  double? toSellRate,
}) {
  if (fromCurrency == toCurrency) return 1;

  final fromValue = fromCurrency == baseCurrency ? 1.0 : fromBuyRate;
  final toValue = toCurrency == baseCurrency ? 1.0 : toSellRate;

  if (fromValue == null || toValue == null) return null;
  if (fromValue <= 0 || toValue <= 0) return null;

  return fromValue / toValue;
}

/// The quote that can be learnt from a transfer that applied [appliedRate]
/// (units of [toCurrency] received per 1 unit of [fromCurrency]), or null when
/// it says nothing about a single quote.
///
/// Only transfers that touch the base currency do. USD to SRD at 38 means the
/// institution buys USD at 38, SRD to USD at 0.0256 means it sells USD at
/// 1 / 0.0256. Between two foreign currencies the rate mixes two quotes that
/// cannot be told apart.
ObservedInstitutionRate? observedInstitutionRate({
  required String fromCurrency,
  required String toCurrency,
  required String baseCurrency,
  required double appliedRate,
}) {
  if (!appliedRate.isFinite || appliedRate <= 0) return null;
  if (fromCurrency == toCurrency) return null;

  if (toCurrency == baseCurrency) {
    return ObservedInstitutionRate(
      currencyCode: fromCurrency,
      side: InstitutionRateSide.buy,
      rate: appliedRate,
    );
  }

  if (fromCurrency == baseCurrency) {
    return ObservedInstitutionRate(
      currencyCode: toCurrency,
      side: InstitutionRateSide.sell,
      rate: 1 / appliedRate,
    );
  }

  return null;
}
