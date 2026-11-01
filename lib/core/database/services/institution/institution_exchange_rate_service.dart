import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:monekin/core/database/app_db.dart';
import 'package:monekin/core/models/institution/institution_rate_math.dart';
import 'package:monekin/core/utils/uuid.dart';

/// Buy and sell rates of the financial institutions, used for transfers
/// between the user's own accounts.
///
/// These are separate from the central bank rates of `ExchangeRateService`,
/// which keep driving balances and every statistic.
class InstitutionExchangeRateService {
  final AppDB db;

  InstitutionExchangeRateService._(this.db);
  static final InstitutionExchangeRateService instance =
      InstitutionExchangeRateService._(AppDB.instance);

  /// Creates a service bound to a specific (test) database.
  @visibleForTesting
  InstitutionExchangeRateService.forTesting(this.db);

  /// Saves the rates of [currencyCode] (priced in [baseCurrencyCode]) that
  /// [institutionId] applies on [date].
  ///
  /// There is one row per institution, currency, base currency and day. A side
  /// left null keeps whatever that day's row already has, so entering only the
  /// buy rate never erases a sell rate entered earlier.
  Future<void> upsertRate({
    required String institutionId,
    required String currencyCode,
    required String baseCurrencyCode,
    required DateTime date,
    double? buyRate,
    double? sellRate,
  }) async {
    if (buyRate == null && sellRate == null) {
      throw ArgumentError('A rate needs a buy rate, a sell rate or both.');
    }

    if ((buyRate ?? 1) <= 0 || (sellRate ?? 1) <= 0) {
      throw ArgumentError('Rates must be greater than zero.');
    }

    await db.transaction(() async {
      final existing =
          await (db.select(db.institutionExchangeRates)..where(
                (r) =>
                    r.institutionId.equals(institutionId) &
                    r.currencyCode.equals(currencyCode) &
                    r.baseCurrencyCode.equals(baseCurrencyCode) &
                    r.date.equals(_dayString(date)),
              ))
              .getSingleOrNull();

      await db
          .into(db.institutionExchangeRates)
          .insert(
            InstitutionExchangeRateInDB(
              id: existing?.id ?? generateUUID(),
              institutionId: institutionId,
              date: _dayOnly(date),
              currencyCode: currencyCode,
              baseCurrencyCode: baseCurrencyCode,
              buyRate: buyRate ?? existing?.buyRate,
              sellRate: sellRate ?? existing?.sellRate,
            ),
            mode: InsertMode.insertOrReplace,
          );
    });
  }

  Future<int> deleteRate(String id) {
    return (db.delete(
      db.institutionExchangeRates,
    )..where((r) => r.id.equals(id))).go();
  }

  /// Whether any institution has entered a rate.
  Future<bool> hasAnyRate() async {
    final row = await (db.select(
      db.institutionExchangeRates,
    )..limit(1)).getSingleOrNull();

    return row != null;
  }

  /// Deletes the rates of every institution.
  Future<int> deleteAllRates() => db.delete(db.institutionExchangeRates).go();

  /// All the rates of an institution, newest first.
  Stream<List<InstitutionExchangeRateInDB>> getRatesOf(String institutionId) {
    return (db.select(db.institutionExchangeRates)
          ..where((r) => r.institutionId.equals(institutionId))
          ..orderBy([
            (r) => OrderingTerm.desc(r.date),
            (r) => OrderingTerm.asc(r.currencyCode),
          ]))
        .watch();
  }

  /// The rates every institution entered for [currencyCode], newest first.
  Stream<List<InstitutionExchangeRateInDB>> getRatesOfCurrency(
    String currencyCode,
  ) {
    return (db.select(db.institutionExchangeRates)
          ..where((r) => r.currencyCode.equals(currencyCode))
          ..orderBy([(r) => OrderingTerm.desc(r.date)]))
        .watch();
  }

  /// The most recent [side] rate of [currencyCode] that [institutionId]
  /// entered on or before [date] (today when omitted), or null when it never
  /// entered one.
  ///
  /// A day that only has the other side is skipped, so an older complete
  /// quote is still found.
  Future<double?> getLatestRate({
    required String institutionId,
    required String currencyCode,
    required String baseCurrencyCode,
    required InstitutionRateSide side,
    DateTime? date,
  }) async {
    final row =
        await (db.select(db.institutionExchangeRates)
              ..where((r) {
                final sideColumn = side == InstitutionRateSide.buy
                    ? r.buyRate
                    : r.sellRate;

                return r.institutionId.equals(institutionId) &
                    r.currencyCode.equals(currencyCode) &
                    r.baseCurrencyCode.equals(baseCurrencyCode) &
                    r.date.isSmallerOrEqualValue(_dayString(date)) &
                    sideColumn.isNotNull();
              })
              ..orderBy([(r) => OrderingTerm.desc(r.date)])
              ..limit(1))
            .getSingleOrNull();

    if (row == null) return null;

    return side == InstitutionRateSide.buy ? row.buyRate : row.sellRate;
  }

  /// Rate (units of [toCurrency] per 1 unit of [fromCurrency]) that
  /// [institutionId] applies to a transfer, or null when it has no usable
  /// quote. Callers then fall back to the central bank rate.
  Future<double?> getTransferRate({
    required String institutionId,
    required String fromCurrency,
    required String toCurrency,
    required String baseCurrency,
    DateTime? date,
  }) async {
    if (fromCurrency == toCurrency) return 1;

    final fromBuy = fromCurrency == baseCurrency
        ? null
        : await getLatestRate(
            institutionId: institutionId,
            currencyCode: fromCurrency,
            baseCurrencyCode: baseCurrency,
            side: InstitutionRateSide.buy,
            date: date,
          );

    final toSell = toCurrency == baseCurrency
        ? null
        : await getLatestRate(
            institutionId: institutionId,
            currencyCode: toCurrency,
            baseCurrencyCode: baseCurrency,
            side: InstitutionRateSide.sell,
            date: date,
          );

    return institutionTransferRate(
      fromCurrency: fromCurrency,
      toCurrency: toCurrency,
      baseCurrency: baseCurrency,
      fromBuyRate: fromBuy,
      toSellRate: toSell,
    );
  }

  /// Remembers the rate a transfer actually used as that day's quote of
  /// [institutionId], so nobody has to keep a rate list up to date.
  ///
  /// Only the side the transfer used is written. Returns false when the
  /// transfer says nothing about a single quote (see
  /// [observedInstitutionRate]).
  Future<bool> recordTransferRate({
    required String institutionId,
    required String fromCurrency,
    required String toCurrency,
    required String baseCurrency,
    required double appliedRate,
    required DateTime date,
  }) async {
    final observed = observedInstitutionRate(
      fromCurrency: fromCurrency,
      toCurrency: toCurrency,
      baseCurrency: baseCurrency,
      appliedRate: appliedRate,
    );

    if (observed == null) return false;

    await upsertRate(
      institutionId: institutionId,
      currencyCode: observed.currencyCode,
      baseCurrencyCode: baseCurrency,
      date: date,
      buyRate: observed.side == InstitutionRateSide.buy ? observed.rate : null,
      sellRate: observed.side == InstitutionRateSide.sell
          ? observed.rate
          : null,
    );

    return true;
  }

  /// The day as stored in the `date` column (`yyyy-MM-dd`), which also sorts
  /// and compares correctly as text.
  static String _dayString(DateTime? date) {
    final d = _dayOnly(date);

    return '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  static DateTime _dayOnly(DateTime? date) {
    final d = date ?? DateTime.now();

    return DateTime(d.year, d.month, d.day);
  }
}
