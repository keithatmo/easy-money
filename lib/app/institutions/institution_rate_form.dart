import 'package:flutter/material.dart';
import 'package:monekin/core/database/app_db.dart';
import 'package:monekin/core/database/services/currency/currency_service.dart';
import 'package:monekin/core/database/services/institution/institution_exchange_rate_service.dart';
import 'package:monekin/core/models/currency/currency.dart';
import 'package:monekin/core/presentation/helpers/snackbar.dart';
import 'package:monekin/core/presentation/widgets/bottomSheetFooter.dart';
import 'package:monekin/core/presentation/widgets/currency_selector_modal.dart';
import 'package:monekin/core/presentation/widgets/form_fields/date_field.dart';
import 'package:monekin/core/presentation/widgets/form_fields/date_form_field.dart';
import 'package:monekin/core/presentation/widgets/modal_container.dart';
import 'package:monekin/core/routes/route_utils.dart';
import 'package:monekin/core/utils/date_utils.dart';
import 'package:monekin/core/utils/text_field_utils.dart';
import 'package:monekin/i18n/generated/translations.g.dart';

Future<void> showInstitutionRateForm(
  BuildContext context, {
  required String institutionId,
  InstitutionExchangeRateInDB? rateToEdit,
}) {
  return RouteUtils.showResponsiveSheet<bool>(
    context: context,
    builder: (context) => InstitutionRateForm(
      institutionId: institutionId,
      rateToEdit: rateToEdit,
    ),
  );
}

/// Enters the buy and sell rate that an institution applies to a currency on a
/// day. Rates are priced in the preferred currency of the user.
class InstitutionRateForm extends StatefulWidget {
  const InstitutionRateForm({
    super.key,
    required this.institutionId,
    this.rateToEdit,
  });

  final String institutionId;

  /// The rate to edit. The currency and the day of an existing rate are fixed.
  final InstitutionExchangeRateInDB? rateToEdit;

  @override
  State<InstitutionRateForm> createState() => _InstitutionRateFormState();
}

class _InstitutionRateFormState extends State<InstitutionRateForm> {
  final _formKey = GlobalKey<FormState>();

  final TextEditingController _buyController = TextEditingController();
  final TextEditingController _sellController = TextEditingController();

  DateTime _date = DateTime.now();
  Currency? _currency;
  Currency? _baseCurrency;

  bool get _isEditMode => widget.rateToEdit != null;

  @override
  void initState() {
    super.initState();

    final rate = widget.rateToEdit;

    if (rate != null) {
      _date = rate.date;
      _buyController.text = rate.buyRate?.toString() ?? '';
      _sellController.text = rate.sellRate?.toString() ?? '';

      CurrencyService.instance.getCurrencyByCode(rate.currencyCode).first.then((
        currency,
      ) {
        if (mounted) setState(() => _currency = currency);
      });
      CurrencyService.instance
          .getCurrencyByCode(rate.baseCurrencyCode)
          .first
          .then((currency) {
            if (mounted) setState(() => _baseCurrency = currency);
          });
    } else {
      CurrencyService.instance.ensureAndGetPreferredCurrency().first.then((
        currency,
      ) {
        if (mounted) setState(() => _baseCurrency = currency);
      });
    }
  }

  @override
  void dispose() {
    _buyController.dispose();
    _sellController.dispose();
    super.dispose();
  }

  String? _rateValidator(String? value, {required bool keepsExisting}) {
    final t = Translations.of(context);

    final error = fieldValidator(value, validator: ValidatorType.double);
    if (error != null) return error;

    final parsed = double.tryParse(value ?? '');

    if (parsed == null) {
      // A side that already has a rate can be changed but not removed.
      return keepsExisting ? t.general.validations.required : null;
    }

    return parsed > 0 ? null : t.institutions.rates.form.positive_error;
  }

  Future<void> _submit() async {
    final t = Translations.of(context);

    if (!_formKey.currentState!.validate()) return;

    final buy = double.tryParse(_buyController.text);
    final sell = double.tryParse(_sellController.text);

    if (buy == null && sell == null) {
      MonekinSnackbar.error(
        SnackbarParams(t.institutions.rates.form.one_side_required),
      );
      return;
    }

    try {
      await InstitutionExchangeRateService.instance.upsertRate(
        institutionId: widget.institutionId,
        currencyCode: _currency!.code,
        baseCurrencyCode: _baseCurrency!.code,
        date: _date,
        buyRate: buy,
        sellRate: sell,
      );
    } catch (error) {
      MonekinSnackbar.error(SnackbarParams.fromError(error));
      return;
    }

    if (mounted) RouteUtils.popRoute();
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final rate = widget.rateToEdit;

    return ModalContainer(
      title: _isEditMode
          ? t.institutions.rates.form.edit
          : t.institutions.rates.form.add,
      footer: BottomSheetFooter(onSaved: _submit),
      bodyPadding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      body: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            TextFormField(
              controller: TextEditingController(
                text: _currency?.name ?? t.general.unspecified,
              ),
              readOnly: true,
              enabled: !_isEditMode,
              validator: (value) {
                if (_currency == null) {
                  return t.currencies.exchange_rate_form.specify_a_currency;
                }

                if (_currency!.code == _baseCurrency?.code) {
                  return t
                      .currencies
                      .exchange_rate_form
                      .equal_to_preferred_warn;
                }

                return null;
              },
              onTap: () => showCurrencySelectorModal(
                context,
                CurrencySelectorModal(
                  preselectedCurrency: _currency,
                  onCurrencySelected: (currency) =>
                      setState(() => _currency = currency),
                ),
              ),
              decoration: InputDecoration(
                labelText: t.currencies.currency,
                suffixIcon: const Icon(Icons.arrow_drop_down),
                prefixIcon: _currency == null
                    ? null
                    : Padding(
                        padding: const EdgeInsets.all(10),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: _currency!.displayFlagIcon(size: 25),
                        ),
                      ),
              ),
            ),
            DateTimeFormField(
              enabled: !_isEditMode,
              decoration: InputDecoration(
                labelText: '${t.general.time.date} *',
              ),
              mode: DateTimeFieldPickerMode.date,
              initialDate: _date,
              dateFormat: getMMMdDateFormatBasedOnYear(_date).dateFormat,
              validator: (value) =>
                  value == null ? t.general.validations.required : null,
              onDateSelected: (value) => setState(() => _date = value),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Expanded(
                  child: _rateField(
                    controller: _buyController,
                    label: t.institutions.rates.buy,
                    keepsExisting: rate?.buyRate != null,
                  ),
                ),
                Expanded(
                  child: _rateField(
                    controller: _sellController,
                    label: t.institutions.rates.sell,
                    keepsExisting: rate?.sellRate != null,
                  ),
                ),
              ],
            ),
            if (_currency != null && _baseCurrency != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  t.institutions.rates.form.priced_in(
                    currency: _currency!.code,
                    base: _baseCurrency!.code,
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _rateField({
    required TextEditingController controller,
    required String label,
    required bool keepsExisting,
  }) {
    return TextFormField(
      controller: controller,
      validator: (value) => _rateValidator(value, keepsExisting: keepsExisting),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      keyboardType: TextInputType.number,
      inputFormatters: decimalDigitFormatter(6),
      decoration: InputDecoration(labelText: label),
    );
  }
}
