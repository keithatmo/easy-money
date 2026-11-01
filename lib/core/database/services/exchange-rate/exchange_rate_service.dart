import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:monekin/core/models/exchange-rate/exchange_rate.dart';
import 'package:rxdart/rxdart.dart';

import '../../app_db.dart';

class ExchangeRateService {
  final AppDB db;

  ExchangeRateService._(this.db);
  static final ExchangeRateService instance = ExchangeRateService._(
    AppDB.instance,
  );

  /// Creates a service bound to a specific (test) database.
  @visibleForTesting
  ExchangeRateService.forTesting(this.db);

  Future<int> insertOrUpdateExchangeRate(ExchangeRateInDB toInsert) async {
    final elToCompare = (await (getLastExchangeRateOf(
      currencyCode: toInsert.currencyCode,
    )).first);

    if (elToCompare != null &&
        DateUtils.isSameDay(elToCompare.date, toInsert.date)) {
      toInsert = toInsert.copyWith(id: elToCompare.id);
    }

    return db
        .into(db.exchangeRates)
        .insert(toInsert, mode: InsertMode.insertOrReplace);
  }

  Future<int> deleteExchangeRates({String? currencyCode}) {
    return (db.delete(db.exchangeRates)..where(
          (e) => currencyCode != null
              ? e.currencyCode.equals(currencyCode)
              : e.currencyCode.isNotNull(),
        ))
        .go();
  }

  Future<int> deleteExchangeRateById(String id) {
    return (db.delete(db.exchangeRates)..where((e) => e.id.equals(id))).go();
  }

  /// Get the last exchange rates for all the currencies that the user have in the list of exchange rates
  Stream<List<ExchangeRate>> getExchangeRates({double? limit}) {
    limit ??= -1;

    return db.getLastExchangeRates(limit: limit).watch();
  }

  /// Every market rate of every currency, newest first.
  Stream<List<ExchangeRate>> getAllExchangeRates() {
    return db
        .getExchangeRates(
          predicate: (e, currency) => const Constant(true),
          limit: -1,
        )
        .watch();
  }

  /// Get the exchange rate for a given currency at a specific date, if exists.
  ///
  /// **IMPORTANT:** If there are no exchange rates for the specified date, it will return
  /// null, even if there are exchange rates for the same currency in previous dates.
  /// If you want to get the last exchange rate before a specified date, use [getLastExchangeRateOf]
  Stream<ExchangeRate?> getExchangeRateItem(
    String currencyCode,
    DateTime date,
  ) {
    return db
        .getExchangeRates(
          predicate: (e, currency) =>
              e.currencyCode.equals(currencyCode) &
              e.date.equals(DateFormat('yyyy-MM-dd').format(date)),
          limit: 1,
        )
        .watchSingleOrNull();
  }

  /// Get all the exchange rates that a currency have in the app
  Stream<List<ExchangeRate>> getExchangeRatesOf(
    String currencyCode, {
    double? limit,
  }) {
    limit ??= -1;

    return db
        .getExchangeRates(
          predicate: (e, currency) => e.currencyCode.equals(currencyCode),
          limit: limit,
        )
        .watch();
  }

  /// Get the last exchange rate before a specified date, for a given currency. If the date is not provided, the current date is used
  Stream<ExchangeRate?> getLastExchangeRateOf({
    required String currencyCode,
    DateTime? date,
  }) {
    date ??= DateTime.now();

    return db
        .getExchangeRates(
          predicate: (e, currency) =>
              e.currencyCode.equals(currencyCode) &
              e.date.isSmallerOrEqualValue(date!.toIso8601String()),
          limit: 1,
        )
        .watchSingleOrNull();
  }

  Stream<double> calculateExchangeRateToPreferredCurrency({
    required String fromCurrency,
    num amount = 1,
    DateTime? date,
  }) {
    if (amount == 0) {
      return Stream.value(0);
    }

    date ??= DateTime.now();

    return getLastExchangeRateOf(currencyCode: fromCurrency, date: date)
        .map((event) => event?.exchangeRate ?? 1)
        .map((excRate) => excRate * amount);
  }

  /// Central bank rate (units of [toCurrency] per 1 unit of [fromCurrency]) at
  /// [date], or null when a currency that needs a rate has none.
  ///
  /// Unlike [calculateExchangeRate], a missing rate is not assumed to be 1, so
  /// the result can be trusted for comparisons. The preferred currency is the
  /// reference of every rate and never needs one.
  Stream<double?> getCentralBankRate({
    required String fromCurrency,
    required String toCurrency,
    required String preferredCurrency,
    DateTime? date,
  }) {
    Stream<double?> rateOf(String code) => code == preferredCurrency
        ? Stream.value(1.0)
        : getLastExchangeRateOf(
            currencyCode: code,
            date: date,
          ).map((event) => event?.exchangeRate);

    return Rx.combineLatest2(
      rateOf(fromCurrency),
      rateOf(toCurrency),
      (from, to) => from == null || to == null || to == 0 ? null : from / to,
    );
  }

  Stream<double> calculateExchangeRate({
    required String fromCurrency,
    required String toCurrency,
    num amount = 1,
    DateTime? date,
  }) {
    date ??= DateTime.now();

    final fromExchangeRate = getLastExchangeRateOf(
      currencyCode: fromCurrency,
      date: date,
    ).map((event) => event?.exchangeRate ?? 1);
    final toExchangeRate = getLastExchangeRateOf(
      currencyCode: toCurrency,
      date: date,
    ).map((event) => event?.exchangeRate ?? 1);

    return Rx.combineLatest2(
      fromExchangeRate,
      toExchangeRate,
      (a, b) => (a / b) * amount,
    );
  }
}
