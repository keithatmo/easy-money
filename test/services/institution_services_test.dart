import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:monekin/core/database/app_db.dart';
import 'package:monekin/core/database/services/institution/financial_institution_service.dart';
import 'package:monekin/core/database/services/institution/institution_exchange_rate_service.dart';
import 'package:monekin/core/models/account/account.dart';
import 'package:monekin/core/models/institution/institution_rate_math.dart';

/// Financial institutions and the rates they apply to transfers. SRD is the
/// base currency, a quote is the price of 1 unit of a currency in SRD.
void main() {
  late AppDB db;
  late FinancialInstitutionService institutions;
  late InstitutionExchangeRateService rates;
  late String bankA;
  late String bankB;

  Future<double?> latest(
    String institution,
    InstitutionRateSide side, {
    DateTime? date,
    String currency = 'USD',
  }) => rates.getLatestRate(
    institutionId: institution,
    currencyCode: currency,
    baseCurrencyCode: 'SRD',
    side: side,
    date: date,
  );

  setUp(() async {
    db = AppDB.forTesting(NativeDatabase.memory());
    institutions = FinancialInstitutionService.forTesting(db);
    rates = InstitutionExchangeRateService.forTesting(db);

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

    bankA = (await institutions.insertInstitution(
      name: 'Bank A',
      iconId: 'bank',
    )).id;
    bankB = (await institutions.insertInstitution(
      name: 'Bank B',
      iconId: 'bank',
    )).id;
  });

  tearDown(() async {
    await db.close();
  });

  group('FinancialInstitutionService', () {
    test('new institutions go to the end of the list', () async {
      final list = await institutions.getInstitutions().first;

      expect(list.map((i) => i.name), ['Bank A', 'Bank B']);
      expect(list.map((i) => i.displayOrder), [0, 1]);
    });

    test('names are trimmed and unique', () async {
      final created = await institutions.insertInstitution(
        name: '  Exchange office  ',
        iconId: 'bank',
      );
      expect(created.name, 'Exchange office');

      expect(
        () => institutions.insertInstitution(name: 'Bank A', iconId: 'bank'),
        throwsA(anything),
      );
    });

    test(
      'knows whether a name is taken, ignoring the one being edited',
      () async {
        expect(await institutions.nameExists('Bank A'), isTrue);
        expect(await institutions.nameExists('  Bank A '), isTrue);
        expect(await institutions.nameExists('Bank C'), isFalse);

        expect(
          await institutions.nameExists('Bank A', exceptId: bankA),
          isFalse,
        );
        expect(
          await institutions.nameExists('Bank A', exceptId: bankB),
          isTrue,
        );
      },
    );

    test('an institution can be renamed and found by id', () async {
      final bank = (await institutions.getInstitutionById(bankA).first)!;

      await institutions.updateInstitution(bank.copyWith(name: 'Bank Alpha'));

      expect(
        (await institutions.getInstitutionById(bankA).first)!.name,
        'Bank Alpha',
      );
      expect(await institutions.getInstitutionById('nope').first, isNull);
    });

    test('an account can be linked to an institution and unlinked', () async {
      await db
          .into(db.accounts)
          .insert(
            AccountInDB(
              id: 'acc-1',
              name: 'USD account',
              iniValue: 0,
              date: DateTime(2020),
              type: AccountType.money,
              isSaving: false,
              trackingMode: AccountTrackingMode.transactions,
              iconId: 'wallet',
              displayOrder: 0,
              currencyId: 'USD',
            ),
          );

      Future<String?> linked() async => (await (db.select(
        db.accounts,
      )..where((a) => a.id.equals('acc-1'))).getSingle()).institutionId;

      await institutions.setAccountInstitution(
        accountId: 'acc-1',
        institutionId: bankA,
      );
      expect(await linked(), bankA);

      await institutions.setAccountInstitution(
        accountId: 'acc-1',
        institutionId: null,
      );
      expect(await linked(), isNull);
    });
  });

  group('InstitutionExchangeRateService', () {
    final day1 = DateTime(2026, 10, 1);
    final day2 = DateTime(2026, 10, 5);

    Future<void> upsert(
      String institution,
      DateTime date, {
      double? buy,
      double? sell,
      String currency = 'USD',
    }) => rates.upsertRate(
      institutionId: institution,
      currencyCode: currency,
      baseCurrencyCode: 'SRD',
      date: date,
      buyRate: buy,
      sellRate: sell,
    );

    test('finds the latest rate on or before the date', () async {
      await upsert(bankA, day1, buy: 38, sell: 39);
      await upsert(bankA, day2, buy: 38.5, sell: 39.5);

      expect(await latest(bankA, InstitutionRateSide.buy, date: day2), 38.5);
      expect(
        await latest(
          bankA,
          InstitutionRateSide.buy,
          date: DateTime(2026, 10, 3),
        ),
        38,
      );
      expect(
        await latest(
          bankA,
          InstitutionRateSide.sell,
          date: DateTime(2026, 9, 30),
        ),
        isNull,
      );
    });

    test('the time of day does not matter', () async {
      await upsert(bankA, DateTime(2026, 10, 5, 23, 59), buy: 38);

      expect(
        await latest(
          bankA,
          InstitutionRateSide.buy,
          date: DateTime(2026, 10, 5, 0, 1),
        ),
        38,
      );
    });

    test('each institution keeps its own rates', () async {
      await upsert(bankA, day1, buy: 38);
      await upsert(bankB, day1, buy: 37);

      expect(await latest(bankA, InstitutionRateSide.buy, date: day1), 38);
      expect(await latest(bankB, InstitutionRateSide.buy, date: day1), 37);
    });

    test('saving one side keeps the other side of the same day', () async {
      await upsert(bankA, day1, buy: 38, sell: 39);
      await upsert(bankA, day1, buy: 38.2);

      expect(await latest(bankA, InstitutionRateSide.buy, date: day1), 38.2);
      expect(await latest(bankA, InstitutionRateSide.sell, date: day1), 39);
      expect((await rates.getRatesOf(bankA).first), hasLength(1));
    });

    test(
      'a day with only the other side does not hide an older rate',
      () async {
        await upsert(bankA, day1, buy: 38, sell: 39);
        await upsert(bankA, day2, buy: 38.5);

        expect(await latest(bankA, InstitutionRateSide.sell, date: day2), 39);
      },
    );

    test('rejects empty and non positive rates', () async {
      await expectLater(upsert(bankA, day1), throwsArgumentError);
      await expectLater(upsert(bankA, day1, buy: 0), throwsArgumentError);
      await expectLater(upsert(bankA, day1, sell: -1), throwsArgumentError);
    });

    test('rates are listed newest first and can be deleted', () async {
      await upsert(bankA, day1, buy: 38);
      await upsert(bankA, day2, buy: 38.5);

      final list = await rates.getRatesOf(bankA).first;
      expect(list.map((r) => r.buyRate), [38.5, 38]);

      await rates.deleteRate(list.first.id);
      expect((await rates.getRatesOf(bankA).first).map((r) => r.buyRate), [38]);
    });

    test('lists the rates of one currency of every institution', () async {
      await upsert(bankA, day1, buy: 38);
      await upsert(bankB, day2, buy: 37.5);
      await upsert(bankA, day2, buy: 99, currency: 'EUR');

      final usdRates = await rates.getRatesOfCurrency('USD').first;

      expect(usdRates.map((r) => (r.institutionId, r.buyRate)), [
        (bankB, 37.5),
        (bankA, 38.0),
      ]);
    });

    test('knows whether there are rates and can delete them all', () async {
      expect(await rates.hasAnyRate(), isFalse);

      await upsert(bankA, day1, buy: 38);
      await upsert(bankB, day2, buy: 37.5, currency: 'EUR');
      expect(await rates.hasAnyRate(), isTrue);

      expect(await rates.deleteAllRates(), 2);
      expect(await rates.hasAnyRate(), isFalse);

      // The institutions themselves stay.
      expect(await institutions.getInstitutions().first, hasLength(2));
    });

    test('deleting an institution removes its rates', () async {
      await db.customStatement('PRAGMA foreign_keys = ON');
      await upsert(bankA, day1, buy: 38);

      await institutions.deleteInstitution(bankA);

      expect(await rates.getRatesOf(bankA).first, isEmpty);
    });

    group('getTransferRate', () {
      Future<double?> transferRate(
        String from,
        String to, {
        String institution = '',
        DateTime? date,
      }) => rates.getTransferRate(
        institutionId: institution.isEmpty ? bankA : institution,
        fromCurrency: from,
        toCurrency: to,
        baseCurrency: 'SRD',
        date: date ?? day2,
      );

      setUp(() async {
        await upsert(bankA, day1, buy: 38, sell: 39);
        await upsert(bankA, day1, buy: 41, sell: 42, currency: 'EUR');
      });

      test('USD to SRD uses the buy rate', () async {
        expect(await transferRate('USD', 'SRD'), 38);
      });

      test('SRD to USD uses the sell rate', () async {
        expect(await transferRate('SRD', 'USD'), closeTo(1 / 39, 1e-12));
      });

      test('USD to EUR goes through SRD', () async {
        expect(await transferRate('USD', 'EUR'), closeTo(38 / 42, 1e-12));
      });

      test('is null without a usable quote', () async {
        expect(await transferRate('USD', 'SRD', institution: bankB), isNull);
        expect(
          await transferRate('USD', 'SRD', date: DateTime(2026, 9, 1)),
          isNull,
        );
      });

      test(
        'is not mixed up by a quote against another base currency',
        () async {
          await rates.upsertRate(
            institutionId: bankB,
            currencyCode: 'SRD',
            baseCurrencyCode: 'USD',
            date: day1,
            buyRate: 0.025,
          );

          expect(await transferRate('SRD', 'USD', institution: bankB), isNull);
        },
      );
    });

    group('recordTransferRate', () {
      Future<bool> record(String from, String to, double applied) =>
          rates.recordTransferRate(
            institutionId: bankA,
            fromCurrency: from,
            toCurrency: to,
            baseCurrency: 'SRD',
            appliedRate: applied,
            date: day1,
          );

      test('USD sold for SRD is remembered as the buy rate', () async {
        expect(await record('USD', 'SRD', 38), isTrue);

        expect(await latest(bankA, InstitutionRateSide.buy, date: day1), 38);
        expect(
          await latest(bankA, InstitutionRateSide.sell, date: day1),
          isNull,
        );
      });

      test('SRD spent on USD is remembered as the sell rate', () async {
        expect(await record('SRD', 'USD', 1 / 39), isTrue);

        expect(
          await latest(bankA, InstitutionRateSide.sell, date: day1),
          closeTo(39, 1e-9),
        );
        expect(
          await latest(bankA, InstitutionRateSide.buy, date: day1),
          isNull,
        );
      });

      test('both directions on the same day build one quote', () async {
        await record('USD', 'SRD', 38);
        await record('SRD', 'USD', 1 / 39);

        final list = await rates.getRatesOf(bankA).first;
        expect(list, hasLength(1));
        expect(list.single.buyRate, 38);
        expect(list.single.sellRate, closeTo(39, 1e-9));
      });

      test('between two foreign currencies nothing is written', () async {
        expect(await record('USD', 'EUR', 0.9), isFalse);
        expect(await rates.getRatesOf(bankA).first, isEmpty);
      });

      test('a remembered rate is used for the next transfer', () async {
        await record('USD', 'SRD', 38);

        expect(
          await rates.getTransferRate(
            institutionId: bankA,
            fromCurrency: 'USD',
            toCurrency: 'SRD',
            baseCurrency: 'SRD',
            date: day2,
          ),
          38,
        );
      });
    });
  });
}
