import 'package:monekin/core/database/services/currency/currency_service.dart';
import 'package:monekin/core/database/services/exchange-rate/exchange_rate_service.dart';
import 'package:monekin/core/database/services/institution/institution_exchange_rate_service.dart';

/// The rate of a transfer and whether a financial institution provided it.
class TransferRateQuote {
  const TransferRateQuote({required this.rate, required this.fromInstitution});

  final double rate;

  /// False for the central bank rate.
  final bool fromInstitution;
}

/// Rate (units of [toCurrency] per 1 unit of [fromCurrency]) a transfer made on
/// [date] gets.
///
/// The rate of [institutionId] decides when it has a quote for these
/// currencies. Otherwise it is the central bank rate, which is also what
/// balances and statistics use.
///
/// [baseCurrency] (the preferred currency by default) and the services only
/// need to be given by tests.
Stream<TransferRateQuote> transferRateQuoteFor({
  required String fromCurrency,
  required String toCurrency,
  required String? institutionId,
  required DateTime date,
  String? baseCurrency,
  InstitutionExchangeRateService? institutionRates,
  ExchangeRateService? marketRates,
}) async* {
  if (fromCurrency == toCurrency) {
    yield const TransferRateQuote(rate: 1, fromInstitution: false);
    return;
  }

  if (institutionId != null) {
    final base =
        baseCurrency ??
        (await CurrencyService.instance.ensureAndGetPreferredCurrency().first)
            .code;

    final institutionRate =
        await (institutionRates ?? InstitutionExchangeRateService.instance)
            .getTransferRate(
              institutionId: institutionId,
              fromCurrency: fromCurrency,
              toCurrency: toCurrency,
              baseCurrency: base,
              date: date,
            );

    if (institutionRate != null) {
      yield TransferRateQuote(rate: institutionRate, fromInstitution: true);
      return;
    }
  }

  yield* (marketRates ?? ExchangeRateService.instance)
      .calculateExchangeRate(
        fromCurrency: fromCurrency,
        toCurrency: toCurrency,
        date: date,
      )
      .map((rate) => TransferRateQuote(rate: rate, fromInstitution: false));
}
