/// How the rate a transfer really got compares with a reference rate.
class TransferRateComparison {
  const TransferRateComparison({
    required this.appliedRate,
    required this.referenceRate,
    required this.difference,
    required this.percentage,
  });

  /// Units received per 1 unit sent.
  final double appliedRate;

  /// Units that would have been received per 1 unit sent at the reference rate.
  final double referenceRate;

  /// Amount received minus the amount the reference rate would have given, in
  /// the currency of the receiving account. Positive when the transfer got more.
  final double difference;

  /// [difference] as a fraction of what the reference rate would have given.
  final double percentage;

  /// Whether the difference is too small to be worth showing.
  bool get isSame => difference.abs() < 0.005;
}

/// Compares a transfer that sent [value] and received [valueInDestiny] with
/// the [referenceRate] (units received per 1 unit sent), or null when the
/// transfer has no amount to compare.
TransferRateComparison? compareTransferRate({
  required double value,
  required double valueInDestiny,
  required double referenceRate,
}) {
  final sent = value.abs();
  final received = valueInDestiny.abs();

  if (sent == 0 || received == 0 || referenceRate <= 0) return null;

  final expected = sent * referenceRate;

  return TransferRateComparison(
    appliedRate: received / sent,
    referenceRate: referenceRate,
    difference: received - expected,
    percentage: received / expected - 1,
  );
}
