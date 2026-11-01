import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:monekin/app/institutions/institution_form_page.dart';
import 'package:monekin/app/institutions/institution_icon.dart';
import 'package:monekin/app/institutions/institution_rate_form.dart';
import 'package:monekin/app/institutions/rate_margin_text.dart';
import 'package:monekin/app/layout/page_framework.dart';
import 'package:monekin/core/database/app_db.dart';
import 'package:monekin/core/database/services/currency/currency_service.dart';
import 'package:monekin/core/database/services/exchange-rate/exchange_rate_service.dart';
import 'package:monekin/core/database/services/institution/financial_institution_service.dart';
import 'package:monekin/core/database/services/institution/institution_exchange_rate_service.dart';
import 'package:monekin/core/models/exchange-rate/exchange_rate.dart';
import 'package:monekin/core/models/institution/institution_rate_math.dart';
import 'package:monekin/core/presentation/helpers/snackbar.dart';
import 'package:monekin/core/presentation/widgets/confirm_dialog.dart';
import 'package:monekin/core/presentation/widgets/no_results.dart';
import 'package:monekin/core/routes/route_utils.dart';
import 'package:monekin/i18n/generated/translations.g.dart';
import 'package:rxdart/rxdart.dart';

/// The exchange rates a financial institution applies, newest first.
class InstitutionRatesPage extends StatelessWidget {
  const InstitutionRatesPage({super.key, required this.institutionId});

  final String institutionId;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);

    return StreamBuilder(
      stream: FinancialInstitutionService.instance.getInstitutionById(
        institutionId,
      ),
      builder: (context, snapshot) {
        final institution = snapshot.data;

        if (institution == null) {
          return const PageFramework(body: LinearProgressIndicator());
        }

        return PageFramework(
          title: institution.name,
          icon: InstitutionIcon(institution: institution, size: 28),
          appBarActions: [
            IconButton(
              tooltip: t.institutions.edit,
              onPressed: () => RouteUtils.showResponsiveForm(
                InstitutionFormPage(institution: institution),
              ),
              icon: const Icon(Icons.edit_rounded),
            ),
          ],
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () =>
                showInstitutionRateForm(context, institutionId: institution.id),
            icon: const Icon(Icons.add_rounded),
            label: Text(t.institutions.rates.add),
          ),
          body: _RatesList(institutionId: institution.id),
        );
      },
    );
  }
}

class _RatesList extends StatelessWidget {
  const _RatesList({required this.institutionId});

  final String institutionId;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);

    return StreamBuilder(
      stream: Rx.combineLatest3(
        InstitutionExchangeRateService.instance.getRatesOf(institutionId),
        ExchangeRateService.instance.getAllExchangeRates(),
        CurrencyService.instance.ensureAndGetPreferredCurrency(),
        (rates, marketRates, preferred) => (rates, marketRates, preferred),
      ),
      builder: (context, snapshot) {
        final data = snapshot.data;

        if (data == null) return const LinearProgressIndicator();

        final rates = data.$1;
        final marketRates = data.$2;
        final baseCurrencyCode = data.$3.code;

        if (rates.isEmpty) {
          return NoResults(
            title: t.general.empty_warn,
            description: t.institutions.rates.empty_list,
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          itemCount: rates.length,
          separatorBuilder: (context, index) => const SizedBox(height: 8),
          itemBuilder: (context, index) => _RateTile(
            rate: rates[index],
            institutionId: institutionId,
            marketRates: marketRates,
            baseCurrencyCode: baseCurrencyCode,
          ),
        );
      },
    );
  }
}

class _RateTile extends StatelessWidget {
  const _RateTile({
    required this.rate,
    required this.institutionId,
    required this.marketRates,
    required this.baseCurrencyCode,
  });

  final InstitutionExchangeRateInDB rate;
  final String institutionId;

  /// The market rates of every currency, used to show how far the rate is
  /// from the market.
  final List<ExchangeRate> marketRates;
  final String baseCurrencyCode;

  /// The rate with its margin over the market rate of that day, e.g. "38 (+1.33%)".
  /// The margin is left out when there is nothing to compare with.
  String _format(double? value) {
    if (value == null) return '–';

    final market = rate.baseCurrencyCode == baseCurrencyCode
        ? marketRateOnOrBefore(
            marketRates.where((m) => m.currencyCode == rate.currencyCode),
            rate.date,
          )
        : null;

    final margin = rateMargin(value, market?.exchangeRate);

    return margin == null
        ? value.toString()
        : '$value (${formatRateMargin(margin)})';
  }

  Future<void> _delete(BuildContext context) async {
    final t = Translations.of(context);

    final isConfirmed = await confirmDialog(
      context,
      dialogTitle: t.institutions.rates.delete_warning_header,
      contentParagraphs: [Text(t.institutions.rates.delete_warning_message)],
      confirmationText: t.ui_actions.continue_text,
      showCancelButton: true,
      icon: Icons.delete,
    );

    if (isConfirmed != true) return;

    await InstitutionExchangeRateService.instance.deleteRate(rate.id);

    MonekinSnackbar.success(
      SnackbarParams(t.institutions.rates.delete_success),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);

    return ListTile(
      title: Text('${rate.currencyCode} → ${rate.baseCurrencyCode}'),
      subtitle: Text(
        '${t.institutions.rates.buy}: ${_format(rate.buyRate)}'
        '  ·  ${t.institutions.rates.sell}: ${_format(rate.sellRate)}',
      ),
      leading: Text(
        DateFormat.yMMMd().format(rate.date),
        style: Theme.of(context).textTheme.bodySmall,
      ),
      trailing: IconButton(
        tooltip: t.ui_actions.delete,
        onPressed: () => _delete(context),
        icon: const Icon(Icons.delete_outline_rounded),
      ),
      onTap: () => showInstitutionRateForm(
        context,
        institutionId: institutionId,
        rateToEdit: rate,
      ),
    );
  }
}
