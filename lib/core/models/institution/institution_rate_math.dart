import 'package:monekin/core/database/app_db.dart';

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

/// How far [rate] is above (positive) or below (negative) [marketRate], as a
/// fraction of it, or null when either cannot be compared.
double? rateMargin(double rate, double? marketRate) {
  if (marketRate == null || marketRate <= 0 || rate <= 0) return null;

  return rate / marketRate - 1;
}

/// The latest market rate dated on or before [date] (by day), or null when
/// there is none.
ExchangeRateInDB? marketRateOnOrBefore(
  Iterable<ExchangeRateInDB> rates,
  DateTime date,
) {
  final day = DateTime(date.year, date.month, date.day);

  ExchangeRateInDB? latest;

  for (final rate in rates) {
    final rateDay = DateTime(rate.date.year, rate.date.month, rate.date.day);

    if (rateDay.isAfter(day)) continue;

    if (latest == null || rateDay.isAfter(latest.date)) {
      latest = ExchangeRateInDB(
        id: rate.id,
        date: rateDay,
        currencyCode: rate.currencyCode,
        exchangeRate: rate.exchangeRate,
      );
    }
  }

  return latest;
}

/// The most recent buy and sell rate an institution entered for a currency,
/// each with its own day (a day can hold only one side).
class LatestInstitutionQuote {
  const LatestInstitutionQuote({
    required this.institutionId,
    required this.baseCurrencyCode,
    this.buyRate,
    this.buyDate,
    this.sellRate,
    this.sellDate,
  });

  final String institutionId;
  final String baseCurrencyCode;
  final double? buyRate;
  final DateTime? buyDate;
  final double? sellRate;
  final DateTime? sellDate;
}

/// Reduces the rates of one currency to the latest buy and sell rate per
/// institution and base currency. A rate against another base currency is
/// never mixed with the others.
List<LatestInstitutionQuote> latestInstitutionQuotes(
  Iterable<InstitutionExchangeRateInDB> rows,
) {
  final groups = <(String, String), List<InstitutionExchangeRateInDB>>{};

  for (final row in rows) {
    groups
        .putIfAbsent((row.institutionId, row.baseCurrencyCode), () => [])
        .add(row);
  }

  return [
    for (final entry in groups.entries)
      () {
        InstitutionExchangeRateInDB? latest(
          double? Function(InstitutionExchangeRateInDB) side,
        ) {
          InstitutionExchangeRateInDB? best;

          for (final row in entry.value) {
            if (side(row) == null) continue;
            if (best == null || row.date.isAfter(best.date)) best = row;
          }

          return best;
        }

        final buy = latest((r) => r.buyRate);
        final sell = latest((r) => r.sellRate);

        return LatestInstitutionQuote(
          institutionId: entry.key.$1,
          baseCurrencyCode: entry.key.$2,
          buyRate: buy?.buyRate,
          buyDate: buy?.date,
          sellRate: sell?.sellRate,
          sellDate: sell?.date,
        );
      }(),
  ];
}

/// The financial institution a transfer keeps as the one whose rate it used,
/// or null when it did not use one.
///
/// Only a conversion between two currencies uses a rate. The institution is
/// kept when its own rate was applied, or when the user typed the amount they
/// got from it. A rate that merely fell back to the central bank rate is not
/// the institution's.
String? institutionToKeepOnTransfer({
  required bool isConversion,
  required bool rateFromInstitution,
  required bool amountTypedByUser,
  required String? institutionId,
}) {
  if (!isConversion || institutionId == null) return null;

  return rateFromInstitution || amountTypedByUser ? institutionId : null;
}
