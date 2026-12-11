import 'package:collection/collection.dart';
import 'package:monekin/core/extensions/lists.extensions.dart';
import 'package:monekin/core/models/category/category.dart';
import 'package:monekin/core/models/transaction/transaction.dart';
import 'package:monekin/core/models/transaction/transaction_status.enum.dart';
import 'package:monekin/core/models/transaction/transaction_type.enum.dart';
import 'package:monekin/core/presentation/widgets/transaction_filter/transaction_filter_set.dart';

const _maxCategoryNodes = 6;
const _minAmount = 0.005;

enum CashFlowNodeKind { category, rest, remaining, shortfall }

class CashFlowNode {
  const CashFlowNode({required this.kind, required this.amount, this.category});

  final CashFlowNodeKind kind;
  final Category? category;
  final double amount;
}

class CashFlowSankeyData {
  const CashFlowSankeyData({
    required this.sources,
    required this.targets,
    required this.total,
  });

  final List<CashFlowNode> sources;
  final List<CashFlowNode> targets;
  final double total;

  bool get isEmpty => sources.isEmpty && targets.isEmpty;
}

TransactionFilterSet cashFlowSankeyFilters(
  TransactionFilterSet filters, {
  required DateTime? startDate,
  required DateTime? endDate,
}) {
  return filters.copyWith(
    transactionTypes: filters.isRecurrent == true
        ? []
        : [
            TransactionType.income,
            TransactionType.expense,
          ].intersectionWithNullable(filters.transactionTypes).toList(),
    minDate: startDate,
    maxDate: endDate,
    status: TransactionStatus.getStatusThatCountsForStats(filters.status),
    isRecurrent: false,
  );
}

CashFlowSankeyData buildCashFlowSankeyData(
  List<MoneyTransaction> transactions,
) {
  final categories = <String, Category>{};
  final incomeNets = <String, double>{};
  final expenseNets = <String, double>{};

  for (final transaction in transactions) {
    final category =
        transaction.category!.parentCategory ?? transaction.category!;
    final isIncome = transaction.type == TransactionType.income;
    final value = transaction.currentValueInPreferredCurrency;

    categories[category.id] = category;
    (isIncome ? incomeNets : expenseNets).update(
      category.id,
      (net) => net + (isIncome ? value : -value),
      ifAbsent: () => isIncome ? value : -value,
    );
  }

  final sourceAmounts = <String, double>{};
  final targetAmounts = <String, double>{};

  void addNets(
    Map<String, double> nets,
    Map<String, double> ownSide,
    Map<String, double> otherSide,
  ) {
    for (final MapEntry(key: id, value: net) in nets.entries) {
      (net > 0 ? ownSide : otherSide).update(
        id,
        (amount) => amount + net.abs(),
        ifAbsent: () => net.abs(),
      );
    }
  }

  addNets(incomeNets, sourceAmounts, targetAmounts);
  addNets(expenseNets, targetAmounts, sourceAmounts);

  final sources = _buildSide(sourceAmounts, categories);
  final targets = _buildSide(targetAmounts, categories);

  final sourcesSum = sources.map((node) => node.amount).sum;
  final targetsSum = targets.map((node) => node.amount).sum;
  final difference = sourcesSum - targetsSum;

  if (difference.abs() < _minAmount) {
    return CashFlowSankeyData(
      sources: sources,
      targets: targets,
      total: sourcesSum,
    );
  }

  if (difference > 0) {
    return CashFlowSankeyData(
      sources: sources,
      targets: [
        ...targets,
        CashFlowNode(kind: CashFlowNodeKind.remaining, amount: difference),
      ],
      total: sourcesSum,
    );
  }

  return CashFlowSankeyData(
    sources: [
      ...sources,
      CashFlowNode(kind: CashFlowNodeKind.shortfall, amount: -difference),
    ],
    targets: targets,
    total: targetsSum,
  );
}

List<CashFlowNode> _buildSide(
  Map<String, double> amounts,
  Map<String, Category> categories,
) {
  final nodes = amounts.entries
      .where((entry) => entry.value >= _minAmount)
      .map(
        (entry) => CashFlowNode(
          kind: CashFlowNodeKind.category,
          category: categories[entry.key],
          amount: entry.value,
        ),
      )
      .sorted((a, b) {
        var order = b.amount.compareTo(a.amount);
        if (order == 0) {
          order = a.category!.displayOrder.compareTo(b.category!.displayOrder);
        }
        return order != 0 ? order : a.category!.id.compareTo(b.category!.id);
      });

  if (nodes.length <= _maxCategoryNodes) return nodes;

  return [
    ...nodes.take(_maxCategoryNodes - 1),
    CashFlowNode(
      kind: CashFlowNodeKind.rest,
      amount: nodes.skip(_maxCategoryNodes - 1).map((node) => node.amount).sum,
    ),
  ];
}
