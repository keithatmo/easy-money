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

/// Applies `assets/sql/migrations/v15.sql` to a copy of the v14 sample DB the
/// same way the app does (statement split, FK pragmas stripped, FK off around
/// the batch) and returns the migrated, open database.
Database migrateSample() {
  final sample = File('assets/sql/samples/v14_sample.db');
  expect(sample.existsSync(), isTrue, reason: 'v14 sample DB missing');

  final tmp = File(
    '${Directory.systemTemp.path}/v14_sample_migtest_'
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
        File('assets/sql/migrations/v15.sql').readAsStringSync(),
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

  expect(fkViolations, isEmpty, reason: 'FK violations after migrating to v15');
  return db;
}

int count(Database db, String table) =>
    db.select('SELECT COUNT(*) c FROM $table').first['c'] as int;

Set<String> columnsOf(Database db, String table) => db
    .select('PRAGMA table_info($table)')
    .map((r) => r['name'] as String)
    .toSet();

void main() {
  test('v14 sample migrates to v15 without errors or FK violations', () {
    // migrateSample itself asserts the batch runs and leaves no FK violations.
    migrateSample();
  });

  test('the new tables exist and start empty', () {
    final db = migrateSample();

    expect(count(db, 'financialInstitutions'), 0);
    expect(count(db, 'institutionExchangeRates'), 0);
  });

  test('accounts gain a nullable institutionId that nobody uses yet', () {
    final before = sqlite3.open('assets/sql/samples/v14_sample.db');
    addTearDown(before.close);

    final db = migrateSample();

    final column = db
        .select('PRAGMA table_info(accounts)')
        .firstWhere((r) => r['name'] == 'institutionId');

    expect(column['type'], 'TEXT');
    expect(column['notnull'], 0);

    expect(count(db, 'accounts'), count(before, 'accounts'));
    expect(
      db
          .select(
            'SELECT COUNT(*) c FROM accounts WHERE institutionId IS NOT NULL',
          )
          .first['c'],
      0,
    );
  });

  test('nothing else is touched: central bank rates and ledger are kept', () {
    final before = sqlite3.open('assets/sql/samples/v14_sample.db');
    addTearDown(before.close);

    final after = migrateSample();

    for (final table in [
      'exchangeRates',
      'transactions',
      'accounts',
      'currencies',
    ]) {
      expect(
        count(after, table),
        count(before, table),
        reason: '$table row count changed',
      );
    }

    String rates(Database db) => db
        .select(
          'SELECT id, date, currencyCode, exchangeRate FROM exchangeRates '
          'ORDER BY id',
        )
        .map((r) => r.values.join('|'))
        .join('\n');

    expect(rates(after), rates(before));
  });

  test('the migrated schema matches the one the app creates from scratch', () {
    final migrated = migrateSample();

    final app = AppDB.forTesting(NativeDatabase.memory());
    addTearDown(app.close);

    for (final table in [
      'financialInstitutions',
      'institutionExchangeRates',
      'accounts',
    ]) {
      final expected = app.allTables
          .firstWhere((t) => t.actualTableName == table)
          .$columns
          .map((c) => c.name)
          .toSet();

      expect(columnsOf(migrated, table), expected, reason: 'columns of $table');
    }
  });

  group('constraints', () {
    late Database db;

    setUp(() {
      db = migrateSample();
      db.execute('PRAGMA foreign_keys = ON');

      db.execute('''
        INSERT INTO financialInstitutions (id, name, iconId, displayOrder)
        VALUES ('inst-1', 'Bank A', 'bank', 0)
      ''');
    });

    final currencies = ['USD', 'SRD'];

    void insertRate({
      String id = 'r1',
      String date = '2026-10-01',
      String currency = 'USD',
      String base = 'SRD',
      double? buy = 38.0,
      double? sell = 39.0,
      String institution = 'inst-1',
    }) {
      db.execute(
        '''
        INSERT INTO institutionExchangeRates
          (id, institutionId, date, currencyCode, baseCurrencyCode, buyRate, sellRate)
        VALUES (?, ?, ?, ?, ?, ?, ?)
        ''',
        [id, institution, date, currency, base, buy, sell],
      );
    }

    setUp(() {
      for (final code in currencies) {
        db.execute(
          '''
          INSERT OR IGNORE INTO currencies (code, symbol, name, decimalPlaces, isDefault, type)
          VALUES (?, ?, ?, 2, 0, 0)
          ''',
          [code, code, code],
        );
      }
    });

    test('accepts a rate with only one side filled in', () {
      insertRate(buy: 38, sell: null);
      insertRate(id: 'r2', date: '2026-10-02', buy: null, sell: 39);

      expect(count(db, 'institutionExchangeRates'), 2);
    });

    test('rejects a rate without any side', () {
      expect(() => insertRate(buy: null, sell: null), throwsA(anything));
    });

    test('rejects zero or negative rates', () {
      expect(() => insertRate(buy: 0), throwsA(anything));
      expect(() => insertRate(id: 'r2', sell: -1), throwsA(anything));
    });

    test('rejects a currency quoted against itself', () {
      expect(() => insertRate(base: 'USD'), throwsA(anything));
    });

    test('allows one rate per institution, currency, base and day', () {
      insertRate();

      expect(() => insertRate(id: 'r2'), throwsA(anything));

      // A different day, base currency or currency is a different rate.
      insertRate(id: 'r3', date: '2026-10-02');
      insertRate(id: 'r4', currency: 'SRD', base: 'USD');
    });

    test('institution names are unique', () {
      expect(
        () => db.execute('''
          INSERT INTO financialInstitutions (id, name, iconId, displayOrder)
          VALUES ('inst-2', 'Bank A', 'bank', 1)
        '''),
        throwsA(anything),
      );
    });

    test('deleting an institution unlinks accounts and drops its rates', () {
      insertRate();

      final accountId =
          db.select('SELECT id FROM accounts LIMIT 1').first['id'] as String;
      db.execute("UPDATE accounts SET institutionId = 'inst-1' WHERE id = ?", [
        accountId,
      ]);

      db.execute("DELETE FROM financialInstitutions WHERE id = 'inst-1'");

      expect(count(db, 'accounts'), greaterThan(0));
      expect(
        db.select('SELECT institutionId FROM accounts WHERE id = ?', [
          accountId,
        ]).first['institutionId'],
        isNull,
      );
      expect(count(db, 'institutionExchangeRates'), 0);
    });
  });
}
