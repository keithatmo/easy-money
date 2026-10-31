import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:monekin/app/institutions/rate_margin_text.dart';
import 'package:monekin/core/database/app_db.dart';
import 'package:monekin/core/database/services/currency/currency_service.dart';
import 'package:monekin/core/database/services/exchange-rate/exchange_rate_service.dart';
import 'package:monekin/core/database/services/institution/financial_institution_service.dart';
import 'package:monekin/core/database/services/institution/institution_exchange_rate_service.dart';
import 'package:monekin/core/extensions/color.extensions.dart';
import 'package:monekin/core/models/currency/currency.dart';
import 'package:monekin/core/models/exchange-rate/exchange_rate.dart';
import 'package:monekin/core/models/institution/institution_rate_math.dart';
import 'package:monekin/core/presentation/animations/animated_expanded.dart';
import 'package:monekin/core/presentation/helpers/snackbar.dart';
import 'package:monekin/core/presentation/widgets/number_ui_formatters/ui_number_formatter.dart';
import 'package:monekin/core/presentation/widgets/bottomSheetFooter.dart';
import 'package:monekin/core/presentation/widgets/currency_selector_modal.dart';
import 'package:monekin/core/presentation/widgets/form_fields/date_field.dart';
import 'package:monekin/core/presentation/widgets/form_fields/date_form_field.dart';
import 'package:monekin/core/presentation/widgets/inline_info_card.dart';
import 'package:monekin/core/presentation/widgets/modal_container.dart';
import 'package:monekin/core/routes/route_utils.dart';
import 'package:monekin/core/utils/date_utils.dart';
import 'package:monekin/core/utils/text_field_utils.dart';
import 'package:monekin/core/utils/uuid.dart';
import 'package:monekin/i18n/generated/translations.g.dart';

Future<ExchangeRate?> showExchangeRateFormDialog(
  BuildContext context,
  ExchangeRateFormDialog dialog,
) {
  return RouteUtils.showResponsiveSheet<ExchangeRate>(
    context: context,
    builder: (context) => dialog,
  );
}

class ExchangeRateFormDialog extends StatefulWidget {
  const ExchangeRateFormDialog({
    super.key,
    this.currency,
    this.exchangeRateToEdit,
    this.initialInstitutionId,
  }) : assert(
         currency == null || exchangeRateToEdit == null,
         'You cannot provide both a currency and an exchange rate to edit',
       );

  final Currency? currency;
  final ExchangeRate? exchangeRateToEdit;

  /// Starts the form on the rates of this financial institution instead of
  /// the market rate.
  final String? initialInstitutionId;

  @override
  State<ExchangeRateFormDialog> createState() => _ExchangeRateFormDialogState();
}

class _ExchangeRateFormDialogState extends State<ExchangeRateFormDialog> {
  final _formKey = GlobalKey<FormState>();

  TextEditingController rateController = TextEditingController();

  DateTime date = DateTime.now();

  Currency? _currency;

  Currency? userPreferredCurrency;

  /// The financial institutions the rate can be entered for. Their rates are
  /// saved right away, unlike the market rates, which wait for the caller.
  List<FinancialInstitutionInDB> _institutions = [];

  /// The institution whose rates are entered, or null for the market rate.
  String? _institutionId;

  final TextEditingController _buyController = TextEditingController();
  final TextEditingController _sellController = TextEditingController();

  bool get isEditMode => widget.exchangeRateToEdit != null;

  bool get _isInstitutionSource => _institutionId != null;

  /// The source can only be chosen for a new rate, and only when there is an
  /// institution to choose.
  bool get _canChooseSource => !isEditMode && _institutions.isNotEmpty;

  @override
  void initState() {
    super.initState();

    if (isEditMode) {
      final rate = widget.exchangeRateToEdit!;
      rateController.text = rate.exchangeRate.toString();
      _currency = Currency.fromDB(currencyInDB: rate.currency);
      date = rate.date;
    } else {
      rateController.text = '';
      _currency = widget.currency;
    }

    CurrencyService.instance.ensureAndGetPreferredCurrency().first.then((
      value,
    ) {
      setState(() {
        userPreferredCurrency = value;
      });
    });

    if (!isEditMode) {
      FinancialInstitutionService.instance.getInstitutions().first.then((
        institutions,
      ) {
        if (!mounted) return;

        setState(() {
          _institutions = institutions;

          if (institutions.any((i) => i.id == widget.initialInstitutionId)) {
            _institutionId = widget.initialInstitutionId;
          }
        });
      });
    }
  }

  @override
  void dispose() {
    rateController.dispose();
    _buyController.dispose();
    _sellController.dispose();
    super.dispose();
  }

  String? _institutionRateValidator(String? value) {
    final error = fieldValidator(value, validator: ValidatorType.double);
    if (error != null) return error;

    final parsed = double.tryParse(value ?? '');

    if (parsed != null && parsed <= 0) {
      return Translations.of(context).institutions.rates.form.positive_error;
    }

    return null;
  }

  /// How the typed [controller] rate compares with [marketRate], e.g. "+1.3%
  /// vs market", or null while there is nothing to compare.
  String? _marginText(TextEditingController controller, double? marketRate) {
    final rate = double.tryParse(controller.text);
    if (rate == null) return null;

    final margin = rateMargin(rate, marketRate);
    if (margin == null) return null;

    return Translations.of(
      context,
    ).institutions.rates.form.margin(percent: formatRateMargin(margin));
  }

  Future<void> _submitInstitutionRate() async {
    final t = Translations.of(context);

    final buy = double.tryParse(_buyController.text);
    final sell = double.tryParse(_sellController.text);

    if (buy == null && sell == null) {
      MonekinSnackbar.error(
        SnackbarParams(t.institutions.rates.form.one_side_required),
      );
      return;
    }

    final institution = _institutions.firstWhere((i) => i.id == _institutionId);

    try {
      // Normally loaded long before, but saving must not depend on that.
      final baseCurrency =
          userPreferredCurrency ??
          await CurrencyService.instance.ensureAndGetPreferredCurrency().first;

      await InstitutionExchangeRateService.instance.upsertRate(
        institutionId: institution.id,
        currencyCode: _currency!.code,
        baseCurrencyCode: baseCurrency.code,
        date: date,
        buyRate: buy,
        sellRate: sell,
      );
    } catch (error) {
      MonekinSnackbar.error(SnackbarParams.fromError(error));
      return;
    }

    if (!mounted) return;

    RouteUtils.popRoute();
    MonekinSnackbar.success(
      SnackbarParams(t.institutions.rates.form.saved(name: institution.name)),
    );
  }

  void onSubmitted() {
    if (!_formKey.currentState!.validate()) return;

    _formKey.currentState!.save();

    if (_isInstitutionSource) {
      _submitInstitutionRate();
      return;
    }

    final newRate = ExchangeRate(
      id: widget.exchangeRateToEdit?.id ?? generateUUID(),
      currency: _currency!,
      date: date,
      exchangeRate: double.parse(rateController.text),
    );

    RouteUtils.popRoute(newRate);
  }

  Widget _institutionRateField(
    TextEditingController controller,
    String label,
    double? marketRate,
  ) {
    return TextFormField(
      controller: controller,
      validator: _institutionRateValidator,
      onChanged: (_) => setState(() {}),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      keyboardType: TextInputType.number,
      inputFormatters: decimalDigitFormatter(6),
      decoration: InputDecoration(
        labelText: label,
        helperText: _marginText(controller, marketRate),
      ),
    );
  }

  /// Buy and sell rate of the chosen institution, with the market rate of the
  /// day below them so the rates can be compared while typing.
  Widget _buildInstitutionFields() {
    final t = Translations.of(context);
    final currency = _currency;
    final base = userPreferredCurrency;

    return StreamBuilder<ExchangeRate?>(
      stream: currency == null
          ? Stream.value(null)
          : ExchangeRateService.instance.getLastExchangeRateOf(
              currencyCode: currency.code,
              date: date,
            ),
      builder: (context, snapshot) {
        final market = snapshot.data;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Expanded(
                  child: _institutionRateField(
                    _buyController,
                    t.institutions.rates.buy,
                    market?.exchangeRate,
                  ),
                ),
                Expanded(
                  child: _institutionRateField(
                    _sellController,
                    t.institutions.rates.sell,
                    market?.exchangeRate,
                  ),
                ),
              ],
            ),
            if (currency != null && base != null) ...[
              Text(
                market == null
                    ? t.institutions.rates.form.no_market_rate
                    : t.institutions.rates.form.market_rate_on(
                        date: DateFormat.yMMMd().format(market.date),
                        rate: UINumberFormatter.decimal(
                          amountToConvert: market.exchangeRate,
                          decimalDigits: 4,
                        ).getFormattedAmount(),
                      ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Text(
                t.institutions.rates.form.priced_in(
                  currency: currency.code,
                  base: base.code,
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);

    return ModalContainer(
      title: isEditMode
          ? t.currencies.exchange_rate_form.edit
          : t.currencies.exchange_rate_form.add,
      footer: BottomSheetFooter(onSaved: () => onSubmitted()),
      bodyPadding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      body: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: TextEditingController(
                text: _currency != null
                    ? _currency?.name
                    : t.general.unspecified,
              ),
              readOnly: true,
              mouseCursor: isEditMode
                  ? SystemMouseCursors.click
                  : SystemMouseCursors.basic,
              validator: (value) {
                if (_currency == null) {
                  return t.currencies.exchange_rate_form.specify_a_currency;
                } else if (_currency!.code == userPreferredCurrency?.code) {
                  return t
                      .currencies
                      .exchange_rate_form
                      .equal_to_preferred_warn;
                }

                return null;
              },
              onTap: () {
                showCurrencySelectorModal(
                  context,
                  CurrencySelectorModal(
                    preselectedCurrency: _currency,
                    onCurrencySelected: (newCurrency) => {
                      setState(() {
                        _currency = newCurrency;
                      }),
                    },
                  ),
                );
              },
              decoration: InputDecoration(
                labelText: t.currencies.currency,
                enabled: !(isEditMode || widget.currency != null),
                suffixIcon: const Icon(Icons.arrow_drop_down),
                prefixIcon: _currency != null
                    ? Opacity(
                        opacity: isEditMode || widget.currency != null
                            ? 0.5
                            : 1.0,
                        child: Container(
                          margin: const EdgeInsets.all(10),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: _currency!.displayFlagIcon(size: 25),
                          ),
                        ),
                      )
                    : Container(
                        margin: const EdgeInsets.all(10),
                        child: Icon(
                          Icons.circle,
                          size: 25,
                          color: Theme.of(
                            context,
                          ).inputDecorationTheme.fillColor!.darken(0.2),
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 22),
            if (_canChooseSource) ...[
              DropdownButtonFormField<String?>(
                initialValue: _institutionId,
                decoration: InputDecoration(
                  labelText: t.institutions.rates.form.source,
                ),
                items: [
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text(t.institutions.rates.form.source_market),
                  ),
                  for (final institution in _institutions)
                    DropdownMenuItem<String?>(
                      value: institution.id,
                      child: Text(institution.name),
                    ),
                ],
                onChanged: (value) => setState(() => _institutionId = value),
              ),
              const SizedBox(height: 22),
            ],
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: DateTimeFormField(
                    enabled: !isEditMode,
                    decoration: InputDecoration(
                      labelText: '${t.general.time.date} *',
                    ),
                    mode: DateTimeFieldPickerMode.date,
                    initialDate: date,
                    dateFormat: getMMMdDateFormatBasedOnYear(date).dateFormat,
                    validator: (e) =>
                        e == null ? t.general.validations.required : null,
                    onDateSelected: (DateTime value) {
                      setState(() {
                        date = value;
                      });
                    },
                  ),
                ),
                if (!_isInstitutionSource) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextFormField(
                      controller: rateController,
                      validator: (value) => fieldValidator(
                        value,
                        validator: ValidatorType.double,
                        isRequired: true,
                      ),
                      onChanged: (value) {
                        setState(() {});
                      },
                      autovalidateMode: AutovalidateMode.onUserInteraction,
                      keyboardType: TextInputType.number,
                      inputFormatters: decimalDigitFormatter(6),
                      decoration: InputDecoration(
                        labelText: '${t.currencies.exchange_rate} *',
                        hintText: 'Ex.: 2.14',
                        helperText:
                            (userPreferredCurrency != null &&
                                _currency != null &&
                                double.tryParse(rateController.text) != null)
                            ? '1 ${_currency?.code} = ${double.parse(rateController.text)} ${userPreferredCurrency?.code ?? ''}'
                            : null,
                      ),
                    ),
                  ),
                ],
              ],
            ),

            if (_isInstitutionSource) ...[
              const SizedBox(height: 16),
              _buildInstitutionFields(),
            ],

            if (_currency != null && !_isInstitutionSource)
              StreamBuilder(
                stream: ExchangeRateService.instance
                    .getExchangeRateItem(_currency!.code, date)
                    .map((rate) => rate != null),
                initialData: false,
                builder: (context, snapshot) {
                  final hasAlreadyAnRate = snapshot.hasData && snapshot.data!;

                  return AnimatedExpanded(
                    expand: hasAlreadyAnRate && !isEditMode,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: InlineInfoCard(
                        text: t
                            .currencies
                            .exchange_rate_form
                            .override_existing_warn,
                        mode: InlineInfoCardMode.info,
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
