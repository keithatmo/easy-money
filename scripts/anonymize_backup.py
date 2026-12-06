#!/usr/bin/env python3
"""Anonymize an EasyMoney backup (.db) so it can be used for testing.

    python scripts/anonymize_backup.py backup.db anonymized.db [--scale 1.5]

The input file is never modified. The output is a new database that keeps
the structure, dates, currencies, exchange rates (central bank and
institution) and the relations between rows, so rate logic can be tested on
realistic data, but no longer holds anything that identifies the user:

- Names of accounts, institutions, tags, assets, budgets, goals, debts and
  saved filters become "Account 1", "Institution 2", ...
- Titles, notes, descriptions, addresses, coordinates, IBAN and SWIFT are
  cleared. So are the user name and avatar.
- Money amounts are multiplied by one factor (random between 0.5 and 2 unless
  --scale is given). One factor keeps every ratio, so the rate a transfer
  applied (valueInDestiny / value) and balances stay consistent.

Kept as they are: category and security names, tickers, exchange rates, dates,
currencies and prices. Review the result before sharing it.
"""

import argparse
import random
import re
import sqlite3
import sys
from pathlib import Path

# table -> column holding a unique name, and the prefix of its new name
RENAMES = {
    'accounts': ('name', 'Account'),
    'financialInstitutions': ('name', 'Institution'),
    'tags': ('name', 'Tag'),
    'assets': ('name', 'Asset'),
    'budgets': ('name', 'Budget'),
    'goals': ('name', 'Goal'),
    'debts': ('name', 'Debt'),
    'savedFilters': ('name', 'Filter'),
}

# table -> columns that are set to NULL
CLEARED = {
    'accounts': ['groupName', 'description', 'iban', 'swift'],
    'transactions': ['title', 'notes', 'locAddress', 'locLatitude', 'locLongitude'],
    'tags': ['description'],
    'assets': ['description'],
    'securities': ['notes'],
    'taxonomies': ['description'],
    'taxonomyCategories': ['description'],
    'transactionFilterSets': ['searchValue'],
}

# table -> money columns multiplied by the scale factor. Prices per unit are
# left alone, so quantity * price stays equal to the value of a trade.
SCALED = {
    'accounts': ['iniValue'],
    'transactions': ['value', 'valueInDestiny', 'quantity'],
    'assets': ['initialValue'],
    'assetValuations': ['value'],
    'accountSnapshots': ['cash'],
    'holdings': ['quantity'],
    'holdingSnapshots': ['quantity'],
    'budgets': ['limitAmount'],
    'goals': ['amount', 'initialAmount'],
    'debts': ['initialAmount'],
}

# userSettings values that identify the user
CLEARED_SETTINGS = {'userName': 'Demo', 'avatar': None}


def columns(db, table):
    return {row[1] for row in db.execute(f'PRAGMA table_info("{table}")')}


def sensitive_texts(db):
    """Every text that must not survive in the output file."""
    found = set()

    for table, (column, _) in RENAMES.items():
        if column in columns(db, table):
            found.update(r[0] for r in db.execute(f'SELECT "{column}" FROM "{table}"'))

    for table, cols in CLEARED.items():
        existing = columns(db, table)
        for column in cols:
            if column in existing:
                found.update(
                    str(r[0])
                    for r in db.execute(f'SELECT "{column}" FROM "{table}"')
                )

    if 'userSettings' in {r[0] for r in db.execute("SELECT name FROM sqlite_master")}:
        for key in CLEARED_SETTINGS:
            found.update(
                r[0]
                for r in db.execute(
                    'SELECT settingValue FROM userSettings WHERE settingKey = ?',
                    (key,),
                )
            )

    # Short or numeric values would match everything, they are not worth it
    return {s for s in found if isinstance(s, str) and len(s) >= 4 and not re.fullmatch(r'[\d.\-]+', s)}


def anonymize(source, target, scale):
    with sqlite3.connect(f'file:{source}?mode=ro', uri=True) as src:
        with sqlite3.connect(target) as dst:
            src.backup(dst)

    db = sqlite3.connect(target)
    db.execute('PRAGMA secure_delete = ON')
    db.execute('PRAGMA foreign_keys = OFF')

    tables = {r[0] for r in db.execute("SELECT name FROM sqlite_master WHERE type = 'table'")}
    originals = sensitive_texts(sqlite3.connect(f'file:{source}?mode=ro', uri=True))
    counts = {}

    for table, (column, prefix) in RENAMES.items():
        if table not in tables or column not in columns(db, table):
            continue

        rowids = [r[0] for r in db.execute(f'SELECT rowid FROM "{table}" ORDER BY rowid')]

        # Two passes: names are unique, so a new name must never meet an old one
        for rowid in rowids:
            db.execute(f'UPDATE "{table}" SET "{column}" = ? WHERE rowid = ?', (f'__tmp_{rowid}', rowid))
        for number, rowid in enumerate(rowids, start=1):
            db.execute(f'UPDATE "{table}" SET "{column}" = ? WHERE rowid = ?', (f'{prefix} {number}', rowid))

        counts[f'{table}.{column}'] = len(rowids)

    for table, cols in CLEARED.items():
        if table not in tables:
            continue
        existing = [c for c in cols if c in columns(db, table)]
        if not existing:
            continue
        # One statement per table: the location columns must change together
        assignments = ', '.join(f'"{c}" = NULL' for c in existing)
        filled = ' OR '.join(f'"{c}" IS NOT NULL' for c in existing)
        cur = db.execute(f'UPDATE "{table}" SET {assignments} WHERE {filled}')
        counts[f'{table} ({", ".join(existing)}) cleared'] = cur.rowcount

    for table, cols in SCALED.items():
        if table not in tables:
            continue
        for column in [c for c in cols if c in columns(db, table)]:
            cur = db.execute(
                f'UPDATE "{table}" SET "{column}" = "{column}" * ? WHERE "{column}" IS NOT NULL', (scale,)
            )
            counts[f'{table}.{column} x{scale:.3f}'] = cur.rowcount

    if 'userSettings' in tables:
        for key, value in CLEARED_SETTINGS.items():
            db.execute('UPDATE userSettings SET settingValue = ? WHERE settingKey = ?', (value, key))

    db.commit()
    db.execute('VACUUM')  # rewrites the file, so old text does not linger in free pages
    db.close()

    return counts, originals


def where_found(target, text):
    """The table.column cells of the output that still contain [text]."""
    db = sqlite3.connect(f'file:{target}?mode=ro', uri=True)
    places = []
    for (table,) in db.execute("SELECT name FROM sqlite_master WHERE type = 'table'").fetchall():
        for column in columns(db, table):
            hit = db.execute(
                f'SELECT 1 FROM "{table}" WHERE typeof("{column}") = ? '
                f'AND instr("{column}", ?) > 0 LIMIT 1',
                ('text', text),
            ).fetchone()
            if hit:
                places.append(f'{table}.{column}')
    db.close()
    return places


def leftovers(target, originals):
    """Original texts that are still in the output file.

    Returns (hidden, kept): [hidden] are only in the raw bytes of the file
    (a leftover), [kept] map to the cells that still hold them (kept on purpose
    or a column to review).
    """
    data = Path(target).read_bytes()
    hidden, kept = [], {}

    for text in sorted(originals):
        if text.encode('utf-8') not in data:
            continue
        places = where_found(target, text)
        if places:
            kept[text] = places
        else:
            hidden.append(text)

    return hidden, kept


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('source', type=Path, help='backup database to read')
    parser.add_argument('target', type=Path, help='anonymized database to create')
    parser.add_argument('--scale', type=float, help='factor for money amounts (default: random 0.5-2)')
    parser.add_argument('--force', action='store_true', help='overwrite the target if it exists')
    args = parser.parse_args()

    if not args.source.is_file():
        sys.exit(f'Not found: {args.source}')
    if args.source.resolve() == args.target.resolve():
        sys.exit('The target must be a different file than the source.')
    if args.target.exists():
        if not args.force:
            sys.exit(f'{args.target} exists. Use --force to overwrite it.')
        args.target.unlink()

    scale = args.scale if args.scale is not None else round(random.uniform(0.5, 2.0), 3)
    if scale <= 0:
        sys.exit('--scale must be greater than zero.')

    counts, originals = anonymize(args.source, args.target, scale)

    print(f'Written: {args.target}')
    for name, n in counts.items():
        print(f'  {name}: {n} rows')

    hidden, kept = leftovers(args.target, originals)
    print(f'Checked {len(originals)} original texts in the output file.')

    if kept:
        print('Still in a normal cell (kept on purpose, or a column to review):')
        for text, places in list(kept.items())[:10]:
            print(f'  {text!r} in {", ".join(places)}')

    if hidden:
        print(f'WARNING: {len(hidden)} only found in the raw file (first 5): {hidden[:5]}')
        sys.exit(1)

    print('No leftovers in the raw file.')


if __name__ == '__main__':
    main()
