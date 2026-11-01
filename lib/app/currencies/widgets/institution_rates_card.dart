import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:monekin/app/currencies/exchange_rate_form.dart';
import 'package:monekin/app/institutions/institution_icon.dart';
import 'package:monekin/app/institutions/institution_rates.page.dart';
import 'package:monekin/app/institutions/rate_margin_text.dart';
import 'package:monekin/core/database/app_db.dart';
import 'package:monekin/core/database/services/institution/financial_institution_service.dart';
import 'package:monekin/core/database/services/institution/institution_exchange_rate_service.dart';
import 'package:monekin/core/models/currency/currency.dart';
import 'package:monekin/core/models/exchange-rate/exchange_rate.dart';
import 'package:monekin/core/models/institution/institution_rate_math.dart';
import 'package:monekin/core/presentation/widgets/card_with_header.dart';
import 'package:monekin/core/presentation/widgets/number_ui_formatters/ui_number_formatter.dart';
import 'package:monekin/core/routes/route_utils.dart';
import 'package:monekin/i18n/generated/translations.g.dart';
import 'package:rxdart/rxdart.dart';

/// The latest buy and sell rate each financial institution applies to a
/// currency, next to how far they are from the market rate.
///
/// Nothing is shown while there is no institution, so the details of a
/// currency stay as they were for anyone who does not use them.
class InstitutionRatesCard extends StatelessWidget {
  const InstitutionRatesCard({
    super.key,
    required this.currency,
    required this.marketRates,
    required this.baseCurrencyCode,
  });

  final Currency currency;

  /// The market rates of [currency], including edits not saved yet.
  final List<ExchangeRate> marketRates;

  /// The preferred currency. Only rates quoted in it can be compared with the
  /// market rates.
  final String? baseCurrencyCode;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);

    return StreamBuilder(
      stream: Rx.combineLatest2(
        FinancialInstitutionService.instance.getInstitutions(),
        InstitutionExchangeRateService.instance.getRatesOfCurrency(
          currency.code,
        ),
        (institutions, rates) => (institutions, rates),
      ),
      builder: (context, snapshot) {
        final data = snapshot.data;

        if (data == null || data.$1.isEmpty) return const SizedBox.shrink();

        final institutions = data.$1;
        final quotes = latestInstitutionQuotes(data.$2);

        final rows = <Widget>[
          for (final institution in institutions)
            for (final quote in quotes.where(
              (q) => q.institutionId == institution.id,
            ))
              _QuoteTile(
                institution: institution,
                quote: quote,
                marketRates: marketRates,
                baseCurrencyCode: baseCurrencyCode,
              ),
        ];

        return Padding(
          padding: const EdgeInsets.only(top: 16),
          child: CardWithHeader(
            title: t.institutions.rates.card.title,
            headerAction: CardHeaderAction(
              text: t.ui_actions.add,
              icon: const Icon(Icons.add_rounded, size: 15),
              onTap: () => showExchangeRateFormDialog(
                context,
                ExchangeRateFormDialog(
                  currency: currency,
                  initialInstitutionId: institutions.first.id,
                ),
              ),
            ),
            body: rows.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(t.institutions.rates.card.empty),
                  )
                : Column(children: rows),
          ),
        );
      },
    );
  }
}

class _QuoteTile extends StatelessWidget {
  const _QuoteTile({
    required this.institution,
    required this.quote,
    required this.marketRates,
    required this.baseCurrencyCode,
  });

  final FinancialInstitutionInDB institution;
  final LatestInstitutionQuote quote;
  final List<ExchangeRate> marketRates;
  final String? baseCurrencyCode;

  /// "Buy: 38.0000 (+1.33%)". The margin is left out when the rate cannot be
  /// compared with a market rate.
  String _side(String label, double? rate, DateTime? date) {
    if (rate == null || date == null) return '$label: –';

    final value = UINumberFormatter.decimal(
      amountToConvert: rate,
      decimalDigits: 4,
    ).getFormattedAmount();

    final margin = quote.baseCurrencyCode == baseCurrencyCode
        ? rateMargin(
            rate,
            marketRateOnOrBefore(marketRates, date)?.exchangeRate,
          )
        : null;

    return margin == null
        ? '$label: $value'
        : '$label: $value (${formatRateMargin(margin)})';
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);

    final latest = [quote.buyDate, quote.sellDate]
        .whereType<DateTime>()
        .fold<DateTime?>(
          null,
          (best, d) => best == null || d.isAfter(best) ? d : best,
        );

    return ListTile(
      leading: InstitutionIcon(institution: institution),
      title: Text(institution.name),
      isThreeLine: true,
      subtitle: Text(
        [
          _side(t.institutions.rates.buy, quote.buyRate, quote.buyDate),
          _side(t.institutions.rates.sell, quote.sellRate, quote.sellDate),
          if (latest != null) DateFormat.yMMMd().format(latest),
          if (quote.baseCurrencyCode != baseCurrencyCode)
            t.institutions.rates.card.other_base(base: quote.baseCurrencyCode),
        ].join('\n'),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => RouteUtils.pushRoute(
        InstitutionRatesPage(institutionId: institution.id),
      ),
    );
  }
}
