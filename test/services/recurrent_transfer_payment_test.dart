import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:monekin/app/transactions/details/utils/transaction_details.utils.dart';
import 'package:monekin/core/database/app_db.dart';
import 'package:monekin/core/database/services/exchange-rate/exchange_rate_service.dart';
import 'package:monekin/core/database/services/institution/financial_institution_service.dart';
import 'package:monekin/core/database/services/institution/institution_exchange_rate_service.dart';
import 'package:monekin/core/database/services/transaction/transaction_service.dart';
import 'package:monekin/core/models/account/account.dart';
import 'package:monekin/core/models/date-utils/periodicity.dart';
import 'package:monekin/core/models/transaction/transaction.dart';
import 'package:monekin/core/models/transaction/transaction_type.enum.dart';

/// Paying a recurrent transfer between two currencies: the rule is read from
/// the database, gets the quote of the payment day, and the payment is stored.
/// SRD is the base currency. Bank A buys USD at 38 on 15 May and 40 on 15 June.
void main() {
  late AppDB db;
  late TransactionService transactions;
  late InstitutionExchangeRateService institutionRates;
  late ExchangeRateService marketRates;
  late String bank;

  final may = DateTime(2026, 5, 15);
  final june = DateTime(2026, 6, 15);

  AccountInDB account(String id, String currency, {String? institutionId}) =>
      AccountInDB(
        id: id,
        name: id,
        iniValue: 0,
        date: DateTime(2026),
        type: AccountType.money,
        isSaving: false,
        trackingMode: AccountTrackingMode.transactions,
        iconId: 'wallet',
        displayOrder: 0,
        currencyId: currency,
        institutionId: institutionId,
      );

  Future<MoneyTransaction> insertRule({
    String? institutionId,
    String from = 'usd',
    String to = 'srd',
    double value = -100,
    double valueInDestiny = 3800,
  }) async {
    await transactions.insertTransaction(
      TransactionInDB(
        id: 'rule',
        date: may,
        type: TransactionType.transfer,
        accountID: from,
        receivingAccountID: to,
        value: value,
        valueInDestiny: valueInDestiny,
        institutionId: institutionId,
        isHidden: false,
        intervalEach: 1,
        intervalPeriod: Periodicity.month,
      ),
    );

    return (await transactions.getTransactionById('rule').first)!;
  }

  /// Pays [rule] on [day] the way the pay action does, and returns the stored
  /// payment.
  Future<TransactionInDB> pay(MoneyTransaction rule, DateTime day) async {
    final quote = await quoteForTransferPayment(
      rule,
      datetime: day,
      baseCurrency: 'SRD',
      institutionRates: institutionRates,
      marketRates: marketRates,
    );

    final payment = buildAcceptedTransaction(
      rule,
      datetime: day,
      transferQuote: quote,
    );

    await transactions.insertTransaction(payment);

    return (await (db.select(
      db.transactions,
    )..where((t) => t.id.equals(payment.id))).getSingle());
  }

  setUp(() async {
    db = AppDB.forTesting(NativeDatabase.memory());
    transactions = TransactionService.forTesting(db);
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

    await db
        .into(db.accounts)
        .insert(account('usd', 'USD', institutionId: bank));
    await db.into(db.accounts).insert(account('srd', 'SRD'));
    await db.into(db.accounts).insert(account('usd2', 'USD'));

    for (final (day, buy) in [(may, 38.0), (june, 40.0)]) {
      await institutionRates.upsertRate(
        institutionId: bank,
        currencyCode: 'USD',
        baseCurrencyCode: 'SRD',
        date: day,
        buyRate: buy,
      );
    }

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

  test('a transfer read back keeps its institution', () async {
    final rule = await insertRule(institutionId: bank);

    expect(rule.institutionId, bank);
  });

  test('the payment is stored with the quote of its day', () async {
    final rule = await insertRule(institutionId: bank);

    final payment = await pay(rule, june);

    expect(payment.value, -100);
    expect(payment.valueInDestiny, 4000);
    expect(payment.institutionId, bank);
    expect(payment.intervalEach, isNull);
  });

  test('the recurrent rule keeps its own amounts', () async {
    final rule = await insertRule(institutionId: bank);

    await pay(rule, june);

    final stored = await (db.select(
      db.transactions,
    )..where((t) => t.id.equals('rule'))).getSingle();

    expect(stored.valueInDestiny, 3800);
    expect(stored.intervalEach, 1);
  });

  test('a rule without an institution uses the one of its account', () async {
    final rule = await insertRule();

    final payment = await pay(rule, june);

    expect(payment.valueInDestiny, 4000);
    expect(payment.institutionId, bank);
  });

  test('without a quote of the institution it uses the market rate', () async {
    // Bank A only entered a buy rate, so buying USD has no institution quote
    final rule = await insertRule(
      institutionId: bank,
      from: 'srd',
      to: 'usd',
      value: -3800,
      valueInDestiny: 100,
    );

    final payment = await pay(rule, june);

    expect(payment.valueInDestiny, closeTo(3800 / 39, 0.01));
    expect(payment.institutionId, isNull);
  });

  test('a transfer in one currency is paid as it is', () async {
    final rule = await insertRule(from: 'usd', to: 'usd2');

    final quote = await quoteForTransferPayment(
      rule,
      datetime: june,
      baseCurrency: 'SRD',
      institutionRates: institutionRates,
      marketRates: marketRates,
    );

    expect(quote, isNull);
  });
}
