import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:monekin/core/database/app_db.dart';
import 'package:monekin/core/database/services/exchange-rate/exchange_rate_service.dart';
import 'package:monekin/core/database/services/institution/financial_institution_service.dart';
import 'package:monekin/core/database/services/institution/institution_exchange_rate_service.dart';
import 'package:monekin/core/database/services/institution/transfer_rate_quote.dart';

/// The rate a transfer gets on a given day: the institution's latest quote on
/// or before that day, otherwise the central bank rate. SRD is the base.
void main() {
  late AppDB db;
  late InstitutionExchangeRateService institutionRates;
  late ExchangeRateService marketRates;
  late String bank;

  final may = DateTime(2026, 5, 15);
  final june = DateTime(2026, 6, 15);

  Future<TransferRateQuote> quote({
    String from = 'USD',
    String to = 'SRD',
    String? institution,
    required DateTime date,
  }) => transferRateQuoteFor(
    fromCurrency: from,
    toCurrency: to,
    institutionId: institution ?? bank,
    date: date,
    baseCurrency: 'SRD',
    institutionRates: institutionRates,
    marketRates: marketRates,
  ).first;

  setUp(() async {
    db = AppDB.forTesting(NativeDatabase.memory());
    institutionRates = InstitutionExchangeRateService.forTesting(db);
    marketRates = ExchangeRateService.forTesting(db);

    for (final code in ['SRD', 'USD']) {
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

    bank = (await FinancialInstitutionService.forTesting(
      db,
    ).insertInstitution(name: 'Bank A', iconId: 'bank')).id;

    await institutionRates.upsertRate(
      institutionId: bank,
      currencyCode: 'USD',
      baseCurrencyCode: 'SRD',
      date: may,
      buyRate: 38,
    );
    await institutionRates.upsertRate(
      institutionId: bank,
      currencyCode: 'USD',
      baseCurrencyCode: 'SRD',
      date: june,
      buyRate: 40,
    );
    await marketRates.insertOrUpdateExchangeRate(
      ExchangeRateInDB(
        id: 'market-may',
        date: may,
        currencyCode: 'USD',
        exchangeRate: 37.5,
      ),
    );
    await marketRates.insertOrUpdateExchangeRate(
      ExchangeRateInDB(
        id: 'market-june',
        date: june,
        currencyCode: 'USD',
        exchangeRate: 39,
      ),
    );
  });

  tearDown(() => db.close());

  test('uses the institution quote of the given day', () async {
    final inMay = await quote(date: may);
    final inJune = await quote(date: june);

    expect(inMay.rate, 38);
    expect(inMay.fromInstitution, isTrue);
    expect(inJune.rate, 40);
    expect(inJune.fromInstitution, isTrue);
  });

  test('uses the latest quote before a day without one', () async {
    final result = await quote(date: DateTime(2026, 6, 20));

    expect(result.rate, 40);
    expect(result.fromInstitution, isTrue);
  });

  test(
    'uses the buy side when leaving the currency, not the sell side',
    () async {
      // Only a buy rate was entered, so buying USD has no institution quote
      final result = await quote(from: 'SRD', to: 'USD', date: june);

      expect(result.fromInstitution, isFalse);
    },
  );

  test('falls back to the central bank rate without an institution', () async {
    final result = await transferRateQuoteFor(
      fromCurrency: 'USD',
      toCurrency: 'SRD',
      institutionId: null,
      date: june,
      baseCurrency: 'SRD',
      institutionRates: institutionRates,
      marketRates: marketRates,
    ).first;

    expect(result.rate, 39);
    expect(result.fromInstitution, isFalse);
  });

  test('falls back to the central bank rate before the first quote', () async {
    final result = await quote(date: DateTime(2026, 5, 1));

    expect(result.fromInstitution, isFalse);
  });

  test('does not convert between the same currency', () async {
    final result = await quote(from: 'USD', to: 'USD', date: june);

    expect(result.rate, 1);
    expect(result.fromInstitution, isFalse);
  });
}
