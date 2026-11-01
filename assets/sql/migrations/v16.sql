-- ============================================================
-- v16 Migration: a transfer remembers the financial institution it used
--   * `transactions` gains an optional `institutionId`.
--
-- For transfers it is the financial institution whose exchange rate the
-- transfer used, so the transfer details can say which one that was.
--
-- Purely additive: no existing transaction is linked to an institution and
-- no existing row is rewritten. Transfers made before this version simply
-- show no institution.
-- ============================================================

-- A REFERENCES column can only be added with a NULL default, which is what
-- we want: nothing is linked yet. If the institution is deleted, the
-- transfer is kept and just loses the link.
ALTER TABLE transactions ADD COLUMN institutionId TEXT REFERENCES financialInstitutions(id) ON DELETE SET NULL ON UPDATE CASCADE;
