import 'package:flutter_test/flutter_test.dart';
import 'package:monekin/app/stats/widgets/cash_flow_sankey/cash_flow_sankey_data.dart';
import 'package:monekin/core/database/app_db.dart';
import 'package:monekin/core/models/account/account.dart';
import 'package:monekin/core/models/category/category.dart';
import 'package:monekin/core/models/transaction/transaction.dart';
import 'package:monekin/core/models/transaction/transaction_status.enum.dart';
import 'package:monekin/core/models/transaction/transaction_type.enum.dart';
import 'package:monekin/core/presentation/widgets/transaction_filter/transaction_filter_set.dart';

const _currency = CurrencyInDB(
  code: 'SRD',
  symbol: r'$',
  name: 'Surinamese Dollar',
  decimalPlaces: 2,
  isDefault: true,
  type: 0,
);

final _account = AccountInDB(
  id: 'acc-1',
  name: 'Account',
  iniValue: 0,
  date: DateTime(2020),
  type: AccountType.money,
  isSaving: false,
  trackingMode: AccountTrackingMode.transactions,
  iconId: 'wallet',
  displayOrder: 0,
  currencyId: 'SRD',
);

CategoryInDB _category(String id, {int displayOrder = 0}) => CategoryInDB(
  id: id,
  name: id,
  iconId: 'wallet',
  displayOrder: displayOrder,
  color: '737373',
  type: CategoryType.B,
);

CategoryInDB _subcategory(String id, String parentId) => CategoryInDB(
  id: id,
  name: id,
  iconId: 'wallet',
  displayOrder: 0,
  parentCategoryID: parentId,
);

MoneyTransaction _transaction(
  TransactionType type,
  double value,
  CategoryInDB category, {
  CategoryInDB? parent,
}) => MoneyTransaction(
  id: 'tr',
  date: DateTime(2026),
  value: value,
  isHidden: false,
  type: type,
  account: _account,
  accountCurrency: _currency,
  category: category,
  parentCategory: parent,
  currentValueInPreferredCurrency: value,
  tags: const [],
);

MoneyTransaction _income(String category, double amount) =>
    _transaction(TransactionType.income, amount, _category(category));

MoneyTransaction _expense(String category, double amount) =>
    _transaction(TransactionType.expense, -amount, _category(category));

CashFlowSankeyData _build(List<MoneyTransaction> transactions) {
  final data = buildCashFlowSankeyData(transactions);

  double sum(List<CashFlowNode> nodes) =>
      nodes.fold(0, (total, node) => total + node.amount);

  expect(sum(data.sources), closeTo(data.total, 0.005));
  expect(sum(data.targets), closeTo(data.total, 0.005));

  return data;
}

List<(String, double)> _describe(List<CashFlowNode> nodes) => [
  for (final node in nodes) (node.category?.id ?? node.kind.name, node.amount),
];

void main() {
  group('buildCashFlowSankeyData', () {
    test('counts subcategories in their parent and orders by amount', () {
      final food = _category('Food');

      final data = _build([
        _income('Freelance', 2000),
        _income('Salary', 10000),
        _expense('Transport', 1000),
        _transaction(
          TransactionType.expense,
          -1500,
          _subcategory('Groceries', 'Food'),
          parent: food,
        ),
        _transaction(
          TransactionType.expense,
          -500,
          _subcategory('Restaurants', 'Food'),
          parent: food,
        ),
        _expense('Housing', 5000),
      ]);

      expect(_describe(data.sources), [
        ('Salary', 10000.0),
        ('Freelance', 2000.0),
      ]);
      expect(_describe(data.targets), [
        ('Housing', 5000.0),
        ('Food', 2000.0),
        ('Transport', 1000.0),
        ('remaining', 4000.0),
      ]);
      expect(data.total, 12000);
    });

    test('adds a shortfall when expenses exceed income', () {
      final data = _build([_income('Salary', 1000), _expense('Rent', 1500)]);

      expect(_describe(data.sources), [
        ('Salary', 1000.0),
        ('shortfall', 500.0),
      ]);
      expect(_describe(data.targets), [('Rent', 1500.0)]);
      expect(data.total, 1500);
    });

    test('moves an expense category with a net refund to the sources', () {
      final data = _build([
        _income('Salary', 1000),
        _expense('Shopping', 100),
        _expense('Shopping', -300),
      ]);

      expect(_describe(data.sources), [
        ('Salary', 1000.0),
        ('Shopping', 200.0),
      ]);
      expect(_describe(data.targets), [('remaining', 1200.0)]);
      expect(data.total, 1200);
    });

    test('moves a reversed income category to the targets', () {
      final data = _build([_income('Salary', 1000), _income('Bonus', -200)]);

      expect(_describe(data.sources), [('Salary', 1000.0)]);
      expect(_describe(data.targets), [('Bonus', 200.0), ('remaining', 800.0)]);
    });

    test('keeps five categories and groups the rest', () {
      final data = _build([
        _income('Salary', 5000),
        for (var i = 1; i <= 9; i++) _expense('E$i', i * 100),
      ]);

      expect(_describe(data.targets), [
        ('E9', 900.0),
        ('E8', 800.0),
        ('E7', 700.0),
        ('E6', 600.0),
        ('E5', 500.0),
        ('rest', 1000.0),
        ('remaining', 500.0),
      ]);
    });

    for (final (side, build) in [('sources', _income), ('targets', _expense)]) {
      List<CashFlowNode> nodesOf(int count) {
        final data = _build([
          for (var i = 1; i <= count; i++) build('C$i', i * 100),
        ]);

        return side == 'sources'
            ? data.sources
                  .where((n) => n.kind != CashFlowNodeKind.shortfall)
                  .toList()
            : data.targets
                  .where((n) => n.kind != CashFlowNodeKind.remaining)
                  .toList();
      }

      test('does not group six categories on the $side', () {
        expect(nodesOf(6).map((node) => node.kind), [
          for (var i = 0; i < 6; i++) CashFlowNodeKind.category,
        ]);
      });

      test('groups seven categories on the $side into five plus the rest', () {
        expect(_describe(nodesOf(7)), [
          ('C7', 700.0),
          ('C6', 600.0),
          ('C5', 500.0),
          ('C4', 400.0),
          ('C3', 300.0),
          ('rest', 300.0),
        ]);
      });
    }

    test('is empty without transactions', () {
      final data = _build([]);

      expect(data.isEmpty, isTrue);
      expect(data.total, 0);
    });

    test('shows everything as remaining with only income', () {
      final data = _build([_income('Salary', 1000)]);

      expect(_describe(data.targets), [('remaining', 1000.0)]);
      expect(data.total, 1000);
    });

    test('shows everything as shortfall with only expenses', () {
      final data = _build([_expense('Rent', 300)]);

      expect(_describe(data.sources), [('shortfall', 300.0)]);
      expect(data.total, 300);
    });

    test('keeps a category used on both sides as two nodes', () {
      final data = _build([_income('Gifts', 500), _expense('Gifts', 200)]);

      expect(_describe(data.sources), [('Gifts', 500.0)]);
      expect(_describe(data.targets), [('Gifts', 200.0), ('remaining', 300.0)]);
    });

    test('merges a reversal into the same category on the other side', () {
      final data = _build([_income('Gifts', 500), _expense('Gifts', -200)]);

      expect(_describe(data.sources), [('Gifts', 700.0)]);
      expect(_describe(data.targets), [('remaining', 700.0)]);
    });

    test('swaps both sides when both are reversed', () {
      final data = _build([_income('Gifts', -500), _expense('Gifts', -200)]);

      expect(_describe(data.sources), [('Gifts', 200.0), ('shortfall', 300.0)]);
      expect(_describe(data.targets), [('Gifts', 500.0)]);
    });

    test('orders equal amounts by display order, then id', () {
      final data = _build([
        _transaction(
          TransactionType.income,
          100,
          _category('a', displayOrder: 2),
        ),
        _transaction(
          TransactionType.income,
          100,
          _category('c', displayOrder: 1),
        ),
        _transaction(
          TransactionType.income,
          100,
          _category('b', displayOrder: 1),
        ),
      ]);

      expect(data.sources.map((node) => node.category!.id), ['b', 'c', 'a']);
    });

    test('drops a category that nets below the minimum amount', () {
      final data = _build([
        _income('Salary', 1000),
        _expense('Shopping', 100),
        _expense('Shopping', -99.999),
      ]);

      expect(_describe(data.targets), [('remaining', 1000.0)]);
    });

    test('adds no balancing node for a difference below the minimum', () {
      final data = _build([_income('Salary', 100.004), _expense('Rent', 100)]);

      expect(data.sources.map((node) => node.kind), [
        CashFlowNodeKind.category,
      ]);
      expect(data.targets.map((node) => node.kind), [
        CashFlowNodeKind.category,
      ]);
      expect(data.total, 100.004);
    });
  });

  group('cashFlowSankeyFilters', () {
    final start = DateTime(2026);
    final end = DateTime(2026, 2);

    TransactionFilterSet apply(TransactionFilterSet filters) =>
        cashFlowSankeyFilters(filters, startDate: start, endDate: end);

    test('selects posted income and expenses of the period', () {
      final filters = apply(const TransactionFilterSet());

      expect(filters.transactionTypes, [
        TransactionType.income,
        TransactionType.expense,
      ]);
      expect(filters.status, [
        null,
        TransactionStatus.reconciled,
        TransactionStatus.unreconciled,
      ]);
      expect(filters.isRecurrent, isFalse);
      expect(filters.minDate, start);
      expect(filters.maxDate, end);
    });

    test('matches nothing when filtering on recurrent only', () {
      final filters = apply(const TransactionFilterSet(isRecurrent: true));

      expect(filters.transactionTypes, isEmpty);
    });

    test('matches nothing when filtering on transfers only', () {
      final filters = apply(
        const TransactionFilterSet(
          transactionTypes: [TransactionType.transfer],
        ),
      );

      expect(filters.transactionTypes, isEmpty);
    });

    test('matches nothing when filtering on pending only', () {
      final filters = apply(
        const TransactionFilterSet(status: [TransactionStatus.pending]),
      );

      expect(filters.status, isEmpty);
    });

    test('clears the page dates for all time', () {
      final filters = cashFlowSankeyFilters(
        TransactionFilterSet(minDate: start, maxDate: end),
        startDate: null,
        endDate: null,
      );

      expect(filters.minDate, isNull);
      expect(filters.maxDate, isNull);
    });

    test('keeps the other filters', () {
      final filters = apply(
        const TransactionFilterSet(
          transactionTypes: [TransactionType.expense],
          categoriesIds: ['cat'],
          accountsIDs: ['acc'],
          tagsIDs: ['tag'],
          minValue: 1,
          maxValue: 2,
          searchValue: 'search',
        ),
      );

      expect(filters.transactionTypes, [TransactionType.expense]);
      expect(filters.categoriesIds, ['cat']);
      expect(filters.accountsIDs, ['acc']);
      expect(filters.tagsIDs, ['tag']);
      expect(filters.minValue, 1);
      expect(filters.maxValue, 2);
      expect(filters.searchValue, 'search');
    });
  });
}
