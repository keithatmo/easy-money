import 'package:monekin/core/presentation/widgets/number_ui_formatters/ui_number_formatter.dart';

/// A margin (see `rateMargin`) as a signed percentage, e.g. "+1.33%".
String formatRateMargin(double margin) {
  final percent = UINumberFormatter.percentage(
    amountToConvert: margin.abs(),
  ).getFormattedAmount();

  return '${margin < 0 ? '-' : '+'}$percent';
}
