import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:monekin/app/transactions/details/utils/transfer_rate_comparison.dart';
import 'package:monekin/core/database/app_db.dart';
import 'package:monekin/core/database/services/exchange-rate/exchange_rate_service.dart';

/// A transfer is compared with the central bank rate of its day: 100 USD sent
/// to an account in SRD, where the central bank rate is 37.5.
void main() {
  group('compareTransferRate', () {
    test('a better rate than the reference received more', () {
      final comparison = compareTransferRate(
        value: 100,
        valueInDestiny: 3800,
        referenceRate: 37.5,
      )!;

      expect(comparison.appliedRate, 38);
      expect(comparison.referenceRate, 37.5);
      expect(comparison.difference, closeTo(50, 1e-9));
      expect(comparison.percentage, closeTo(50 / 3750, 1e-9));
      expect(comparison.isSame, isFalse);
    });

    test('a worse rate than the reference received less', () {
      final comparison = compareTransferRate(
        value: 100,
        valueInDestiny: 3700,
        referenceRate: 37.5,
      )!;

      expect(comparison.difference, closeTo(-50, 1e-9));
      expect(comparison.percentage, lessThan(0));
    });

    test('the rate of the reference is the same', () {
      final comparison = compareTransferRate(
        value: 100,
        valueInDestiny: 3750,
        referenceRate: 37.5,
      )!;

      expect(comparison.isSame, isTrue);
    });

    test('signs of the stored amounts do not matter', () {
      final comparison = compareTransferRate(
        value: -100,
        valueInDestiny: 3800,
        referenceRate: 37.5,
      )!;

      expect(comparison.appliedRate, 38);
    });

    test('there is nothing to compare without amounts or a rate', () {
      expect(
        compareTransferRate(
          value: 0,
          valueInDestiny: 3800,
          referenceRate: 37.5,
        ),
        isNull,
      );
      expect(
        compareTransferRate(value: 100, valueInDestiny: 0, referenceRate: 37.5),
        isNull,
      );
      expect(
        compareTransferRate(value: 100, valueInDestiny: 3800, referenceRate: 0),
        isNull,
      );
    });
  });

  group('ExchangeRateService.getCentralBankRate', () {
    late AppDB db;
    late ExchangeRateService service;

    Future<void> rate(String currency, DateTime date, double value) => db
        .into(db.exchangeRates)
        .insert(
          ExchangeRateInDB(
            id: '$currency-${date.toIso8601String()}',
            date: date,
            currencyCode: currency,
            exchangeRate: value,
          ),
        );

    Future<double?> centralRate(String from, String to, {DateTime? date}) =>
        service
            .getCentralBankRate(
              fromCurrency: from,
              toCurrency: to,
              preferredCurrency: 'SRD',
              date: date ?? DateTime(2026, 10, 10),
            )
            .first;

    setUp(() async {
      db = AppDB.forTesting(NativeDatabase.memory());
      service = ExchangeRateService.forTesting(db);

      for (final code in ['SRD', 'USD', 'EUR']) {
        await db
            .into(db.currencies)
            .insert(
              CurrencyInDB(
                code: code,
                symbol: code,
                name: code,
                decimalPlaces: 2,
                isDefault: false,
                type: 0,
              ),
            );
      }

      await rate('USD', DateTime(2026, 10, 1), 37);
      await rate('USD', DateTime(2026, 10, 5), 37.5);
      await rate('EUR', DateTime(2026, 10, 5), 42);
    });

    tearDown(() async {
      await db.close();
    });

    test('the preferred currency needs no rate', () async {
      expect(await centralRate('USD', 'SRD'), 37.5);
      expect(await centralRate('SRD', 'USD'), closeTo(1 / 37.5, 1e-12));
    });

    test('two foreign currencies go through the preferred one', () async {
      expect(await centralRate('USD', 'EUR'), closeTo(37.5 / 42, 1e-12));
    });

    test('uses the latest rate on or before the date', () async {
      expect(await centralRate('USD', 'SRD', date: DateTime(2026, 10, 3)), 37);
    });

    test('is null when a currency has no rate yet', () async {
      expect(
        await centralRate('USD', 'SRD', date: DateTime(2026, 9, 1)),
        isNull,
      );
      await db
          .into(db.currencies)
          .insert(
            const CurrencyInDB(
              code: 'GBP',
              symbol: 'GBP',
              name: 'GBP',
              decimalPlaces: 2,
              isDefault: false,
              type: 0,
            ),
          );
      expect(await centralRate('GBP', 'SRD'), isNull);
    });
  });
}
