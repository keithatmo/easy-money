import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:monekin/core/database/app_db.dart';
import 'package:monekin/core/utils/uuid.dart';

class FinancialInstitutionService {
  final AppDB db;

  FinancialInstitutionService._(this.db);
  static final FinancialInstitutionService instance =
      FinancialInstitutionService._(AppDB.instance);

  /// Creates a service bound to a specific (test) database.
  @visibleForTesting
  FinancialInstitutionService.forTesting(this.db);

  /// Creates an institution at the end of the list.
  ///
  /// Names are unique, so this throws when [name] is already taken.
  Future<FinancialInstitutionInDB> insertInstitution({
    required String name,
    required String iconId,
    String? color,
  }) async {
    final maxOrder = db.financialInstitutions.displayOrder.max();
    final lastOrder = await (db.selectOnly(
      db.financialInstitutions,
    )..addColumns([maxOrder])).map((row) => row.read(maxOrder)).getSingle();

    final institution = FinancialInstitutionInDB(
      id: generateUUID(),
      name: name.trim(),
      iconId: iconId,
      color: color,
      displayOrder: (lastOrder ?? -1) + 1,
    );

    await db.into(db.financialInstitutions).insert(institution);

    return institution;
  }

  /// Whether another institution (not [exceptId]) already uses [name].
  Future<bool> nameExists(String name, {String? exceptId}) async {
    final found =
        await (db.select(db.financialInstitutions)..where(
              (i) =>
                  i.name.equals(name.trim()) &
                  (exceptId == null
                      ? const Constant(true)
                      : i.id.equals(exceptId).not()),
            ))
            .get();

    return found.isNotEmpty;
  }

  Future<bool> updateInstitution(FinancialInstitutionInDB institution) {
    return db.update(db.financialInstitutions).replace(institution);
  }

  /// Deletes an institution. Its rates go with it and the accounts that
  /// belonged to it are kept, just without an institution.
  Future<int> deleteInstitution(String institutionId) {
    return (db.delete(
      db.financialInstitutions,
    )..where((tbl) => tbl.id.equals(institutionId))).go();
  }

  Stream<List<FinancialInstitutionInDB>> getInstitutions() {
    return (db.select(
      db.financialInstitutions,
    )..orderBy([(i) => OrderingTerm.asc(i.displayOrder)])).watch();
  }

  Stream<FinancialInstitutionInDB?> getInstitutionById(String id) {
    return (db.select(
      db.financialInstitutions,
    )..where((i) => i.id.equals(id))).watchSingleOrNull();
  }

  /// Points [accountId] to [institutionId], or removes its institution when
  /// [institutionId] is null.
  Future<int> setAccountInstitution({
    required String accountId,
    required String? institutionId,
  }) async {
    final updated =
        await (db.update(db.accounts)..where((a) => a.id.equals(accountId)))
            .write(AccountsCompanion(institutionId: Value(institutionId)));

    db.markTablesUpdated([db.accounts]);

    return updated;
  }
}
