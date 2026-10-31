-- ============================================================
-- v15 Migration: financial institutions with their own exchange rates
--   * `financialInstitutions` holds the banks, exchange offices and other
--     providers the user deals with.
--   * `institutionExchangeRates` holds the buy and sell rates each of them
--     applies. They are used for transfers between the user's own accounts.
--   * `accounts` gains an optional `institutionId`.
--
-- The central bank rates in `exchangeRates` are NOT touched. They keep
-- driving balances, net worth and every statistic.
--
-- Purely additive: both new tables start empty, no account is linked to an
-- institution and no existing row is rewritten.
-- ============================================================

-- ------------------------------------------------------------
-- Step 1: The institutions themselves.
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS financialInstitutions (
    id TEXT NOT NULL PRIMARY KEY,
    name TEXT UNIQUE NOT NULL,
    iconId TEXT NOT NULL,
    color TEXT,
    displayOrder INTEGER NOT NULL
);

-- ------------------------------------------------------------
-- Step 2: Their rates. `date` is stored like in `exchangeRates`.
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS institutionExchangeRates (
    id TEXT NOT NULL PRIMARY KEY,
    institutionId TEXT NOT NULL REFERENCES financialInstitutions(id) ON DELETE CASCADE ON UPDATE CASCADE,
    date TEXT NOT NULL,
    currencyCode TEXT NOT NULL REFERENCES currencies(code) ON DELETE CASCADE ON UPDATE CASCADE,
    baseCurrencyCode TEXT NOT NULL REFERENCES currencies(code) ON DELETE CASCADE ON UPDATE CASCADE,
    buyRate REAL,
    sellRate REAL,

    CHECK (buyRate IS NOT NULL OR sellRate IS NOT NULL),
    CHECK (buyRate IS NULL OR buyRate > 0),
    CHECK (sellRate IS NULL OR sellRate > 0),
    CHECK (currencyCode != baseCurrencyCode)
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_institutionExchangeRates_institution_currency_base_date
ON institutionExchangeRates(institutionId, currencyCode, baseCurrencyCode, date DESC);

-- ------------------------------------------------------------
-- Step 3: Link accounts to an institution. A REFERENCES column can only be
-- added with a NULL default, which is what we want: nobody is linked yet.
-- ------------------------------------------------------------
ALTER TABLE accounts ADD COLUMN institutionId TEXT REFERENCES financialInstitutions(id) ON DELETE SET NULL ON UPDATE CASCADE;
