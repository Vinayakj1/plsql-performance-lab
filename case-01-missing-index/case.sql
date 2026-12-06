-- =====================================================================
-- Case 01: Missing index on a lookup / foreign-key column
-- Run in a PRACTICE schema only. Drops/recreates lab_* tables.
-- Tools: SQL*Plus / SQLcl / SQL Developer (Run Script, F5)
-- =====================================================================
SET SERVEROUTPUT ON
SET TIMING OFF

-- ---------------------------------------------------------------------
-- 0. Cleanup (ignore ORA-00942 if the tables do not exist yet)
-- ---------------------------------------------------------------------
BEGIN
  EXECUTE IMMEDIATE 'DROP TABLE lab_transactions PURGE';
EXCEPTION WHEN OTHERS THEN IF SQLCODE != -942 THEN RAISE; END IF;
END;
/
BEGIN
  EXECUTE IMMEDIATE 'DROP TABLE lab_accounts PURGE';
EXCEPTION WHEN OTHERS THEN IF SQLCODE != -942 THEN RAISE; END IF;
END;
/

-- ---------------------------------------------------------------------
-- 1. Setup: sample banking-style data (all synthetic)
-- ---------------------------------------------------------------------
CREATE TABLE lab_accounts (
  account_id   NUMBER        CONSTRAINT pk_lab_accounts PRIMARY KEY,
  customer_name VARCHAR2(100) NOT NULL,
  branch_code  VARCHAR2(10)  NOT NULL,
  opened_on    DATE          NOT NULL
);

CREATE TABLE lab_transactions (
  txn_id     NUMBER        CONSTRAINT pk_lab_transactions PRIMARY KEY,
  account_id NUMBER        NOT NULL,  -- the lookup / FK column: NO index (yet)
  txn_date   DATE          NOT NULL,
  amount     NUMBER(12,2)  NOT NULL,
  txn_type   VARCHAR2(10)  NOT NULL,
  CONSTRAINT fk_lab_txn_account
    FOREIGN KEY (account_id) REFERENCES lab_accounts (account_id)
);

-- 1,000 accounts
INSERT INTO lab_accounts (account_id, customer_name, branch_code, opened_on)
SELECT LEVEL,
       'Sample Customer ' || LEVEL,
       'BR' || TO_CHAR(MOD(LEVEL, 20) + 1, 'FM00'),
       DATE '2020-01-01' + MOD(LEVEL, 1500)
FROM   dual
CONNECT BY LEVEL <= 1000;
COMMIT;

-- 100,000 transactions spread across the accounts (~100 per account)
INSERT INTO lab_transactions (txn_id, account_id, txn_date, amount, txn_type)
SELECT LEVEL,
       MOD(LEVEL, 1000) + 1,
       DATE '2024-01-01' + MOD(LEVEL, 700),
       ROUND(DBMS_RANDOM.VALUE(10, 50000), 2),
       CASE MOD(LEVEL, 2) WHEN 0 THEN 'CREDIT' ELSE 'DEBIT' END
FROM   dual
CONNECT BY LEVEL <= 100000;
COMMIT;

EXEC DBMS_STATS.GATHER_TABLE_STATS(USER, 'LAB_ACCOUNTS');
EXEC DBMS_STATS.GATHER_TABLE_STATS(USER, 'LAB_TRANSACTIONS');

PROMPT
PROMPT === BEFORE: lookup for one account, no index on ACCOUNT_ID ===
PROMPT Expect: TABLE ACCESS FULL, ACCOUNT_ID as a filter predicate.

EXPLAIN PLAN FOR
SELECT txn_id, txn_date, amount, txn_type
FROM   lab_transactions
WHERE  account_id = 420
ORDER  BY txn_date;

SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);

-- The query itself (run it a few times; use SET TIMING ON to time it):
SELECT txn_id, txn_date, amount, txn_type
FROM   lab_transactions
WHERE  account_id = 420
ORDER  BY txn_date;

-- ---------------------------------------------------------------------
-- 2. The fix: index the column the workload actually filters / joins on
-- ---------------------------------------------------------------------
CREATE INDEX idx_lab_txn_account ON lab_transactions (account_id);

EXEC DBMS_STATS.GATHER_TABLE_STATS(USER, 'LAB_TRANSACTIONS');

PROMPT
PROMPT === AFTER: same lookup, index present ===
PROMPT Expect: INDEX RANGE SCAN, ACCOUNT_ID as an access predicate.

EXPLAIN PLAN FOR
SELECT txn_id, txn_date, amount, txn_type
FROM   lab_transactions
WHERE  account_id = 420
ORDER  BY txn_date;

SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);

SELECT txn_id, txn_date, amount, txn_type
FROM   lab_transactions
WHERE  account_id = 420
ORDER  BY txn_date;

PROMPT
PROMPT === Case 01 done. Record your own before/after timings ===
PROMPT === (SET TIMING ON) in the template in the main README.  ===
