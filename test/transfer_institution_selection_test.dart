import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:monekin/app/transactions/form/state/transaction_form_controller.dart';
import 'package:monekin/core/database/app_db.dart';
import 'package:monekin/core/models/account/account.dart';
import 'package:monekin/core/models/transaction/transaction_type.enum.dart';

/// A transfer uses the rates of a financial institution: by default the one
/// that holds the account the money leaves, unless the user picked another.
void main() {
  const currency = CurrencyInDB(
    code: 'USD',
    symbol: r'$',
    name: 'Dollar',
    decimalPlaces: 2,
    isDefault: false,
    type: 0,
  );

  Account account(String id, {String? institutionId}) => Account(
    id: id,
    name: id,
    iniValue: 0,
    date: DateTime(2020),
    type: AccountType.money,
    displayOrder: 0,
    iconId: 'wallet',
    currency: currency,
    institutionId: institutionId,
  );

  late TransactionFormController controller;

  TestWidgetsFlutterBinding.ensureInitialized();

  // Reversing the direction gives haptic feedback, which needs a platform.
  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async => null,
        );
  });

  setUp(() {
    controller = TransactionFormController()
      ..transactionType = TransactionType.transfer
      ..fromAccount = account('a', institutionId: 'bank-a')
      ..transferAccount = account('b', institutionId: 'bank-b');
  });

  tearDown(() {
    controller.dispose();
  });

  test('follows the institution of the origin account', () {
    expect(controller.transferInstitutionId, 'bank-a');
  });

  test('follows the other account when the direction is reversed', () {
    controller.toggleDualLegFlowDirection();

    expect(controller.transferInstitutionId, 'bank-b');
  });

  test('an origin account without institution uses the central bank', () {
    controller.setFromAccount(account('c'));

    expect(controller.transferInstitutionId, isNull);
  });

  test('a picked institution replaces the one of the account', () {
    controller.setTransferInstitution('bank-c');

    expect(controller.transferInstitutionId, 'bank-c');
  });

  test('picking none forces the central bank rate', () {
    controller.setTransferInstitution(null);

    expect(controller.transferInstitutionId, isNull);
  });

  test('changing an account goes back to following the origin account', () {
    controller.setTransferInstitution('bank-c');
    controller.setFromAccount(account('d', institutionId: 'bank-d'));

    expect(controller.transferInstitutionId, 'bank-d');

    controller.setTransferInstitution('bank-c');
    controller.setTransferAccount(account('e', institutionId: 'bank-e'));

    expect(controller.transferInstitutionId, 'bank-d');
  });

  test('reversing the direction goes back to following the origin account', () {
    controller.setTransferInstitution('bank-c');
    controller.toggleDualLegFlowDirection();

    expect(controller.transferInstitutionId, 'bank-b');
  });

  test(
    'the rate is 1 without a conversion, whatever the institution',
    () async {
      final quote = await controller.transferRateQuote.first;

      expect(quote.rate, 1);
      expect(quote.fromInstitution, isFalse);
    },
  );
}
