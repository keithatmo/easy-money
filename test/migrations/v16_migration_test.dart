import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:monekin/core/database/app_db.dart';
import 'package:sqlite3/sqlite3.dart';

/// Mirrors [splitSQLStatements] in `app_db.dart`: the app splits a migration
/// file on `;` + whitespace, so a stray semicolon *inside a comment* would
/// break a statement in two. This test therefore also guards against that.
List<String> splitSQLStatements(String sqliteStr) {
  return sqliteStr
      .split(RegExp(r';\s'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
}

/// Applies `assets/sql/migrations/v16.sql` to a copy of the v15 sample DB the
/// same way the app does (statement split, FK pragmas stripped, FK off around
/// the batch) and returns the migrated, open database.
Database migrateSample() {
  final sample = File('assets/sql/samples/v15_sample.db');
  expect(sample.existsSync(), isTrue, reason: 'v15 sample DB missing');

  final tmp = File(
    '${Directory.systemTemp.path}/v15_sample_migtest_'
    '${DateTime.now().microsecondsSinceEpoch}.db',
  );
  sample.copySync(tmp.path);
  addTearDown(() {
    if (tmp.existsSync()) tmp.deleteSync();
  });

  final db = sqlite3.open(tmp.path);
  addTearDown(db.close);

  final statements =
      splitSQLStatements(
        File('assets/sql/migrations/v16.sql').readAsStringSync(),
      ).where(
        (s) => !RegExp(
          r'^\s*PRAGMA\s+foreign_keys',
          caseSensitive: false,
        ).hasMatch(s),
      );

  db.execute('PRAGMA foreign_keys = OFF');
  db.execute('BEGIN');
  for (final s in statements) {
    db.execute(s);
  }
  final fkViolations = db.select('PRAGMA foreign_key_check');
  db.execute('COMMIT');
  db.execute('PRAGMA foreign_keys = ON');

  expect(fkViolations, isEmpty, reason: 'FK violations after migrating to v16');
  return db;
}

int count(Database db, String table) =>
    db.select('SELECT COUNT(*) c FROM $table').first['c'] as int;

void main() {
  test('v15 sample migrates to v16 without errors or FK violations', () {
    // migrateSample itself asserts the batch runs and leaves no FK violations.
    migrateSample();
  });

  test('transactions gain a nullable institutionId that nobody uses yet', () {
    final before = sqlite3.open('assets/sql/samples/v15_sample.db');
    addTearDown(before.close);

    final db = migrateSample();

    final column = db
        .select('PRAGMA table_info(transactions)')
        .firstWhere((r) => r['name'] == 'institutionId');

    expect(column['type'], 'TEXT');
    expect(column['notnull'], 0);

    expect(count(db, 'transactions'), count(before, 'transactions'));
    expect(
      db
          .select(
            'SELECT COUNT(*) c FROM transactions WHERE institutionId IS NOT NULL',
          )
          .first['c'],
      0,
    );
  });

  test('nothing else is touched: the ledger and the institutions are kept', () {
    final before = sqlite3.open('assets/sql/samples/v15_sample.db');
    addTearDown(before.close);

    final after = migrateSample();

    for (final table in [
      'transactions',
      'accounts',
      'financialInstitutions',
      'institutionExchangeRates',
      'exchangeRates',
    ]) {
      expect(
        count(after, table),
        count(before, table),
        reason: '$table row count changed',
      );
    }

    String amounts(Database db) => db
        .select(
          'SELECT id, value, valueInDestiny FROM transactions ORDER BY id',
        )
        .map((r) => r.values.join('|'))
        .join('\n');

    expect(amounts(after), amounts(before));
  });

  test('the migrated schema matches the one the app creates from scratch', () {
    final migrated = migrateSample();

    final app = AppDB.forTesting(NativeDatabase.memory());
    addTearDown(app.close);

    final expected = app.allTables
        .firstWhere((t) => t.actualTableName == 'transactions')
        .$columns
        .map((c) => c.name)
        .toSet();

    final actual = migrated
        .select('PRAGMA table_info(transactions)')
        .map((r) => r['name'] as String)
        .toSet();

    expect(actual, expected);
  });

  test('deleting an institution keeps its transfers and unlinks them', () {
    final db = migrateSample();
    db.execute('PRAGMA foreign_keys = ON');

    final transferId =
        db
            .select("SELECT id FROM transactions WHERE type = 'T' LIMIT 1")
            .isEmpty
        ? null
        : db
                  .select(
                    "SELECT id FROM transactions WHERE type = 'T' LIMIT 1",
                  )
                  .first['id']
              as String;

    // The sample may have no transfer: then any transaction shows the same.
    final id =
        transferId ??
        db.select('SELECT id FROM transactions LIMIT 1').first['id'] as String;

    db.execute('''
      INSERT INTO financialInstitutions (id, name, iconId, displayOrder)
      VALUES ('inst-1', 'Bank A', 'bank', 0)
    ''');
    db.execute(
      "UPDATE transactions SET institutionId = 'inst-1' WHERE id = ?",
      [id],
    );

    final before = count(db, 'transactions');

    db.execute("DELETE FROM financialInstitutions WHERE id = 'inst-1'");

    expect(count(db, 'transactions'), before);
    expect(
      db.select('SELECT institutionId FROM transactions WHERE id = ?', [
        id,
      ]).first['institutionId'],
      isNull,
    );
  });
}
