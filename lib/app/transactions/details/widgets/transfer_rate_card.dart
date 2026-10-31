import 'package:flutter/material.dart';
import 'package:monekin/app/institutions/institution_icon.dart';
import 'package:monekin/app/transactions/details/utils/transfer_rate_comparison.dart';
import 'package:monekin/core/database/app_db.dart';
import 'package:monekin/core/database/services/currency/currency_service.dart';
import 'package:monekin/core/database/services/exchange-rate/exchange_rate_service.dart';
import 'package:monekin/core/database/services/institution/financial_institution_service.dart';
import 'package:monekin/core/models/transaction/transaction.dart';
import 'package:monekin/core/presentation/app_colors.dart';
import 'package:monekin/core/presentation/widgets/card_with_header.dart';
import 'package:monekin/core/presentation/widgets/number_ui_formatters/currency_displayer.dart';
import 'package:monekin/core/presentation/widgets/number_ui_formatters/ui_number_formatter.dart';
import 'package:monekin/i18n/generated/translations.g.dart';

/// The rate a transfer between accounts in different currencies really got,
/// and how it compares with the central bank rate of that day.
///
/// Nothing is shown for transfers without a conversion.
class TransferRateCard extends StatelessWidget {
  const TransferRateCard({super.key, required this.transaction});

  final MoneyTransaction transaction;

  static bool appliesTo(MoneyTransaction transaction) {
    final to = transaction.receivingAccount;

    return transaction.type.isTransfer &&
        to != null &&
        transaction.valueInDestiny != null &&
        transaction.account.currency.code != to.currency.code;
  }

  String _formatRate(double rate) => UINumberFormatter.decimal(
    amountToConvert: rate,
    decimalDigits: 4,
  ).getFormattedAmount();

  String _describeRate(double rate) {
    final from = transaction.account.currency.code;
    final to = transaction.receivingAccount!.currency.code;

    return '1 $from = ${_formatRate(rate)} $to';
  }

  @override
  Widget build(BuildContext context) {
    if (!appliesTo(transaction)) return const SizedBox.shrink();

    final t = Translations.of(context);
    final from = transaction.account.currency;
    final to = transaction.receivingAccount!.currency;
    final applied = transaction.valueInDestiny!.abs() / transaction.value.abs();

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: CardWithHeader(
        title: t.transfer.rate_details.title,
        body: StreamBuilder(
          stream: CurrencyService.instance.ensureAndGetPreferredCurrency(),
          builder: (context, preferred) {
            return StreamBuilder(
              stream: preferred.data == null
                  ? const Stream<double?>.empty()
                  : ExchangeRateService.instance.getCentralBankRate(
                      fromCurrency: from.code,
                      toCurrency: to.code,
                      preferredCurrency: preferred.data!.code,
                      date: transaction.date,
                    ),
              builder: (context, reference) {
                final referenceRate = reference.data;
                final comparison = referenceRate == null
                    ? null
                    : compareTransferRate(
                        value: transaction.value,
                        valueInDestiny: transaction.valueInDestiny!,
                        referenceRate: referenceRate,
                      );

                return Column(
                  children: [
                    if (transaction.institutionId != null)
                      _InstitutionTile(
                        institutionId: transaction.institutionId!,
                      ),
                    _RateTile(
                      title: t.transfer.rate_details.applied,
                      rate: _describeRate(applied),
                    ),
                    if (comparison != null) ...[
                      _RateTile(
                        title: t.transfer.rate_details.central_bank,
                        rate: _describeRate(comparison.referenceRate),
                      ),
                      _DifferenceTile(comparison: comparison, currency: to),
                    ],
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// The financial institution whose rate the transfer used.
class _InstitutionTile extends StatelessWidget {
  const _InstitutionTile({required this.institutionId});

  final String institutionId;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder(
      stream: FinancialInstitutionService.instance.getInstitutionById(
        institutionId,
      ),
      builder: (context, snapshot) {
        final institution = snapshot.data;

        if (institution == null) return const SizedBox.shrink();

        return ListTile(
          minVerticalPadding: 4,
          leading: InstitutionIcon(institution: institution),
          title: Text(Translations.of(context).institutions.account_field),
          subtitle: Text(institution.name),
        );
      },
    );
  }
}

class _RateTile extends StatelessWidget {
  const _RateTile({required this.title, required this.rate});

  final String title;
  final String rate;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      minVerticalPadding: 4,
      title: Text(title),
      subtitle: Row(
        children: [
          const Icon(Icons.currency_exchange_rounded, size: 12),
          const SizedBox(width: 4),
          Text(rate),
        ],
      ),
    );
  }
}

class _DifferenceTile extends StatelessWidget {
  const _DifferenceTile({required this.comparison, required this.currency});

  final TransferRateComparison comparison;
  final CurrencyInDB currency;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final colors = AppColors.of(context);

    final String text;
    final Color? color;

    if (comparison.isSame) {
      text = t.transfer.rate_details.same;
      color = null;
    } else if (comparison.difference > 0) {
      text = t.transfer.rate_details.received_more;
      color = colors.success;
    } else {
      text = t.transfer.rate_details.received_less;
      color = colors.danger;
    }

    final percentage = UINumberFormatter.percentage(
      amountToConvert: comparison.percentage.abs(),
    ).getFormattedAmount();

    return ListTile(
      minVerticalPadding: 4,
      title: Text(t.transfer.rate_details.difference),
      subtitle: Text(
        comparison.isSame ? text : '$text ($percentage)',
        style: TextStyle(color: color),
      ),
      trailing: comparison.isSame
          ? null
          : CurrencyDisplayer(
              currency: currency,
              integerStyle: TextStyle(
                fontWeight: FontWeight.bold,
                color: color,
              ),
              amountToConvert: comparison.difference,
            ),
    );
  }
}
