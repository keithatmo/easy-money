import 'package:flutter_test/flutter_test.dart';
import 'package:monekin/core/database/app_db.dart';
import 'package:monekin/core/models/institution/institution_rate_math.dart';

/// Bank rates compared with the market (central bank) rate, in SRD.
void main() {
  group('rateMargin', () {
    test('a rate above the market is positive', () {
      expect(rateMargin(38, 37.5), closeTo(0.5 / 37.5, 1e-12));
    });

    test('a rate below the market is negative', () {
      expect(rateMargin(37, 37.5), closeTo(-0.5 / 37.5, 1e-12));
    });

    test('the same rate has no margin', () {
      expect(rateMargin(37.5, 37.5), 0);
    });

    test('cannot be compared without a usable market rate', () {
      expect(rateMargin(38, null), isNull);
      expect(rateMargin(38, 0), isNull);
      expect(rateMargin(0, 37.5), isNull);
    });
  });

  group('marketRateOnOrBefore', () {
    ExchangeRateInDB market(String id, DateTime date, double rate) =>
        ExchangeRateInDB(
          id: id,
          date: date,
          currencyCode: 'USD',
          exchangeRate: rate,
        );

    final rates = [
      market('a', DateTime(2026, 10, 1), 37),
      market('b', DateTime(2026, 10, 5), 37.5),
      market('c', DateTime(2026, 10, 9), 38),
    ];

    test('takes the latest rate on or before the day', () {
      expect(
        marketRateOnOrBefore(rates, DateTime(2026, 10, 5))!.exchangeRate,
        37.5,
      );
      expect(
        marketRateOnOrBefore(rates, DateTime(2026, 10, 7))!.exchangeRate,
        37.5,
      );
      expect(
        marketRateOnOrBefore(rates, DateTime(2026, 12, 1))!.exchangeRate,
        38,
      );
    });

    test('the time of day does not matter', () {
      expect(
        marketRateOnOrBefore(rates, DateTime(2026, 10, 5, 0, 1))!.exchangeRate,
        37.5,
      );
      expect(
        marketRateOnOrBefore(
          rates,
          DateTime(2026, 10, 4, 23, 59),
        )!.exchangeRate,
        37,
      );
    });

    test('is null before the first rate', () {
      expect(marketRateOnOrBefore(rates, DateTime(2026, 9, 30)), isNull);
      expect(marketRateOnOrBefore(const [], DateTime(2026, 10, 5)), isNull);
    });
  });

  group('latestInstitutionQuotes', () {
    InstitutionExchangeRateInDB rate(
      String id,
      String institution,
      DateTime date, {
      double? buy,
      double? sell,
      String base = 'SRD',
    }) => InstitutionExchangeRateInDB(
      id: id,
      institutionId: institution,
      date: date,
      currencyCode: 'USD',
      baseCurrencyCode: base,
      buyRate: buy,
      sellRate: sell,
    );

    test('takes the latest buy and sell rate of each institution', () {
      final quotes = latestInstitutionQuotes([
        rate('1', 'a', DateTime(2026, 10, 1), buy: 38, sell: 39),
        rate('2', 'a', DateTime(2026, 10, 5), buy: 38.5, sell: 39.5),
        rate('3', 'b', DateTime(2026, 10, 3), buy: 37.8, sell: 39.2),
      ]);

      expect(quotes, hasLength(2));

      final a = quotes.firstWhere((q) => q.institutionId == 'a');
      expect(a.buyRate, 38.5);
      expect(a.buyDate, DateTime(2026, 10, 5));
      expect(a.sellRate, 39.5);

      final b = quotes.firstWhere((q) => q.institutionId == 'b');
      expect(b.buyRate, 37.8);
    });

    test('each side keeps its own day', () {
      final quote = latestInstitutionQuotes([
        rate('1', 'a', DateTime(2026, 10, 1), buy: 38, sell: 39),
        rate('2', 'a', DateTime(2026, 10, 5), buy: 38.5),
      ]).single;

      expect(quote.buyRate, 38.5);
      expect(quote.buyDate, DateTime(2026, 10, 5));
      expect(quote.sellRate, 39);
      expect(quote.sellDate, DateTime(2026, 10, 1));
    });

    test('a side that was never entered stays empty', () {
      final quote = latestInstitutionQuotes([
        rate('1', 'a', DateTime(2026, 10, 1), buy: 38),
      ]).single;

      expect(quote.sellRate, isNull);
      expect(quote.sellDate, isNull);
    });

    test('rates against another base currency are kept apart', () {
      final quotes = latestInstitutionQuotes([
        rate('1', 'a', DateTime(2026, 10, 1), buy: 38),
        rate('2', 'a', DateTime(2026, 10, 9), buy: 0.026, base: 'EUR'),
      ]);

      expect(quotes, hasLength(2));
      expect(quotes.firstWhere((q) => q.baseCurrencyCode == 'SRD').buyRate, 38);
    });

    test('no rates give no quotes', () {
      expect(latestInstitutionQuotes(const []), isEmpty);
    });
  });
}
