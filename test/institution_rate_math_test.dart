import 'package:flutter_test/flutter_test.dart';
import 'package:monekin/core/models/institution/institution_rate_math.dart';

/// SRD is the base currency in these examples. A quote is the price of 1 unit
/// of a currency in SRD: the institution buys USD at 38 and sells it at 39.
void main() {
  group('institutionTransferRate', () {
    test('selling a foreign currency to the institution uses its buy rate', () {
      expect(
        institutionTransferRate(
          fromCurrency: 'USD',
          toCurrency: 'SRD',
          baseCurrency: 'SRD',
          fromBuyRate: 38,
        ),
        38,
      );
    });

    test(
      'buying a foreign currency from the institution uses its sell rate',
      () {
        expect(
          institutionTransferRate(
            fromCurrency: 'SRD',
            toCurrency: 'USD',
            baseCurrency: 'SRD',
            toSellRate: 40,
          ),
          closeTo(1 / 40, 1e-12),
        );
      },
    );

    test('two foreign currencies go through the base currency', () {
      // 100 USD sold at 38 gives 3800 SRD, which buys 3800 / 42 EUR.
      expect(
        institutionTransferRate(
          fromCurrency: 'USD',
          toCurrency: 'EUR',
          baseCurrency: 'SRD',
          fromBuyRate: 38,
          toSellRate: 42,
        ),
        closeTo(38 / 42, 1e-12),
      );
    });

    test('the spread makes a round trip lose money', () {
      final out = institutionTransferRate(
        fromCurrency: 'SRD',
        toCurrency: 'USD',
        baseCurrency: 'SRD',
        toSellRate: 39,
      )!;
      final back = institutionTransferRate(
        fromCurrency: 'USD',
        toCurrency: 'SRD',
        baseCurrency: 'SRD',
        fromBuyRate: 38,
      )!;

      expect(1000 * out * back, lessThan(1000));
    });

    test('is null when a quote it needs is missing', () {
      expect(
        institutionTransferRate(
          fromCurrency: 'USD',
          toCurrency: 'SRD',
          baseCurrency: 'SRD',
        ),
        isNull,
      );
      expect(
        institutionTransferRate(
          fromCurrency: 'USD',
          toCurrency: 'EUR',
          baseCurrency: 'SRD',
          fromBuyRate: 38,
        ),
        isNull,
      );
    });

    test('ignores quotes it does not need', () {
      // The sell rate of the origin and the buy rate of the destination play
      // no part in the transfer.
      expect(
        institutionTransferRate(
          fromCurrency: 'USD',
          toCurrency: 'SRD',
          baseCurrency: 'SRD',
          fromBuyRate: 38,
          toSellRate: 99,
        ),
        38,
      );
    });

    test('the same currency needs no quote', () {
      expect(
        institutionTransferRate(
          fromCurrency: 'USD',
          toCurrency: 'USD',
          baseCurrency: 'SRD',
        ),
        1,
      );
    });

    test('is null for a non positive quote', () {
      expect(
        institutionTransferRate(
          fromCurrency: 'USD',
          toCurrency: 'SRD',
          baseCurrency: 'SRD',
          fromBuyRate: 0,
        ),
        isNull,
      );
    });
  });

  group('observedInstitutionRate', () {
    test('a transfer into the base currency reveals the buy rate', () {
      expect(
        observedInstitutionRate(
          fromCurrency: 'USD',
          toCurrency: 'SRD',
          baseCurrency: 'SRD',
          appliedRate: 38,
        ),
        const ObservedInstitutionRate(
          currencyCode: 'USD',
          side: InstitutionRateSide.buy,
          rate: 38,
        ),
      );
    });

    test('a transfer out of the base currency reveals the sell rate', () {
      final observed = observedInstitutionRate(
        fromCurrency: 'SRD',
        toCurrency: 'USD',
        baseCurrency: 'SRD',
        appliedRate: 0.025,
      )!;

      expect(observed.currencyCode, 'USD');
      expect(observed.side, InstitutionRateSide.sell);
      expect(observed.rate, closeTo(40, 1e-9));
    });

    test('what is observed gives the same rate back', () {
      const applied = 0.0256;
      final observed = observedInstitutionRate(
        fromCurrency: 'SRD',
        toCurrency: 'USD',
        baseCurrency: 'SRD',
        appliedRate: applied,
      )!;

      expect(
        institutionTransferRate(
          fromCurrency: 'SRD',
          toCurrency: 'USD',
          baseCurrency: 'SRD',
          toSellRate: observed.rate,
        ),
        closeTo(applied, 1e-12),
      );
    });

    test('says nothing between two foreign currencies', () {
      expect(
        observedInstitutionRate(
          fromCurrency: 'USD',
          toCurrency: 'EUR',
          baseCurrency: 'SRD',
          appliedRate: 0.9,
        ),
        isNull,
      );
    });

    test('says nothing for the same currency or an unusable rate', () {
      for (final applied in [1.0, 0.0, -2.0, double.nan, double.infinity]) {
        expect(
          observedInstitutionRate(
            fromCurrency: 'USD',
            toCurrency: 'SRD',
            baseCurrency: 'SRD',
            appliedRate: applied,
          ),
          applied == 1.0 ? isNotNull : isNull,
        );
      }

      expect(
        observedInstitutionRate(
          fromCurrency: 'SRD',
          toCurrency: 'SRD',
          baseCurrency: 'SRD',
          appliedRate: 1,
        ),
        isNull,
      );
    });
  });

  group('institutionToKeepOnTransfer', () {
    String? keep({
      bool conversion = true,
      bool fromInstitution = false,
      bool typed = false,
      String? institution = 'bank-a',
    }) => institutionToKeepOnTransfer(
      isConversion: conversion,
      rateFromInstitution: fromInstitution,
      amountTypedByUser: typed,
      institutionId: institution,
    );

    test('keeps the institution whose own rate was used', () {
      expect(keep(fromInstitution: true), 'bank-a');
    });

    test('keeps the institution when the user typed what it gave', () {
      expect(keep(typed: true), 'bank-a');
    });

    test('forgets it when the rate only fell back to the central bank', () {
      expect(keep(), isNull);
    });

    test('has none without a conversion or without an institution', () {
      expect(
        keep(conversion: false, fromInstitution: true, typed: true),
        isNull,
      );
      expect(
        keep(institution: null, fromInstitution: true, typed: true),
        isNull,
      );
    });
  });
}
