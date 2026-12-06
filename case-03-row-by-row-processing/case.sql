-- =====================================================================
-- Case 03: Row-by-row processing vs BULK COLLECT + FORALL
-- Run in a PRACTICE schema only. Drops/recreates lab_* objects.
-- This case MEASURES on your database: no timings are printed in the
-- repo, the harness below prints the times from YOUR run.
-- =====================================================================
SET SERVEROUTPUT ON
SET TIMING OFF

-- ---------------------------------------------------------------------
-- 0. Cleanup (ignore ORA-00942 / ORA-04043 if objects do not exist yet)
-- ---------------------------------------------------------------------
BEGIN
  EXECUTE IMMEDIATE 'DROP PROCEDURE lab_compare_interest_methods';
EXCEPTION WHEN OTHERS THEN IF SQLCODE != -4043 THEN RAISE; END IF;
END;
/
BEGIN
  EXECUTE IMMEDIATE 'DROP PROCEDURE lab_interest_bulk';
EXCEPTION WHEN OTHERS THEN IF SQLCODE != -4043 THEN RAISE; END IF;
END;
/
BEGIN
  EXECUTE IMMEDIATE 'DROP PROCEDURE lab_interest_row_by_row';
EXCEPTION WHEN OTHERS THEN IF SQLCODE != -4043 THEN RAISE; END IF;
END;
/
BEGIN
  EXECUTE IMMEDIATE 'DROP TABLE lab_interest_accounts PURGE';
EXCEPTION WHEN OTHERS THEN IF SQLCODE != -942 THEN RAISE; END IF;
END;
/

-- ---------------------------------------------------------------------
-- 1. Setup: 50,000 synthetic accounts awaiting an interest credit
-- ---------------------------------------------------------------------
CREATE TABLE lab_interest_accounts (
  account_id      NUMBER        CONSTRAINT pk_lab_interest PRIMARY KEY,
  balance         NUMBER(12,2)  NOT NULL,
  status          VARCHAR2(10)  NOT NULL,
  interest_credit NUMBER(12,2)
);

INSERT INTO lab_interest_accounts (account_id, balance, status, interest_credit)
SELECT LEVEL,
       ROUND(DBMS_RANDOM.VALUE(1000, 200000), 2),
       CASE WHEN MOD(LEVEL, 10) = 0 THEN 'DORMANT' ELSE 'ACTIVE' END,
       NULL
FROM   dual
CONNECT BY LEVEL <= 50000;
COMMIT;

EXEC DBMS_STATS.GATHER_TABLE_STATS(USER, 'LAB_INTEREST_ACCOUNTS');

-- ---------------------------------------------------------------------
-- 2. The slow version: one UPDATE per row (row-by-row, slow-by-slow)
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE lab_interest_row_by_row AS
BEGIN
  FOR rec IN (SELECT account_id, balance
              FROM   lab_interest_accounts
              WHERE  status = 'ACTIVE') LOOP
    UPDATE lab_interest_accounts
    SET    interest_credit = rec.balance * 0.01
    WHERE  account_id = rec.account_id;
  END LOOP;
  COMMIT;
END lab_interest_row_by_row;
/

-- ---------------------------------------------------------------------
-- 3. The fix: BULK COLLECT + FORALL (one round trip per batch)
--    Exercise: add a LIMIT chunk (e.g. fetch 10,000 at a time with a
--    cursor + LOOP ... EXIT WHEN ...%NOTFOUND) for very large volumes,
--    so the collections stay bounded in PGA memory.
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE lab_interest_bulk AS
  TYPE t_ids      IS TABLE OF lab_interest_accounts.account_id%TYPE;
  TYPE t_balances IS TABLE OF lab_interest_accounts.balance%TYPE;
  l_ids      t_ids;
  l_balances t_balances;
BEGIN
  SELECT account_id, balance
  BULK COLLECT INTO l_ids, l_balances
  FROM   lab_interest_accounts
  WHERE  status = 'ACTIVE';

  FORALL i IN 1 .. l_ids.COUNT
    UPDATE lab_interest_accounts
    SET    interest_credit = l_balances(i) * 0.01
    WHERE  account_id = l_ids(i);
  COMMIT;
END lab_interest_bulk;
/

-- ---------------------------------------------------------------------
-- 4. Timing harness: resets the data before each run, times both
--    versions with DBMS_UTILITY.GET_TIME (hundredths of a second),
--    and verifies both produced the same total credit.
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE lab_compare_interest_methods AS
  v_start  PLS_INTEGER;
  v_row_cs PLS_INTEGER;
  v_blk_cs PLS_INTEGER;
  v_total  NUMBER;
  v_check  NUMBER;
BEGIN
  -- --- Run 1: row-by-row ---
  UPDATE lab_interest_accounts SET interest_credit = NULL;
  COMMIT;
  v_start := DBMS_UTILITY.GET_TIME;
  lab_interest_row_by_row;
  v_row_cs := DBMS_UTILITY.GET_TIME - v_start;
  SELECT SUM(interest_credit) INTO v_total
  FROM   lab_interest_accounts WHERE interest_credit IS NOT NULL;

  -- --- Run 2: bulk ---
  UPDATE lab_interest_accounts SET interest_credit = NULL;
  COMMIT;
  v_start := DBMS_UTILITY.GET_TIME;
  lab_interest_bulk;
  v_blk_cs := DBMS_UTILITY.GET_TIME - v_start;
  SELECT SUM(interest_credit) INTO v_check
  FROM   lab_interest_accounts WHERE interest_credit IS NOT NULL;

  DBMS_OUTPUT.PUT_LINE('Row-by-row elapsed (cs): ' || v_row_cs);
  DBMS_OUTPUT.PUT_LINE('Bulk       elapsed (cs): ' || v_blk_cs);
  DBMS_OUTPUT.PUT_LINE('Total credited, row-by-row: ' || TO_CHAR(v_total));
  DBMS_OUTPUT.PUT_LINE('Total credited, bulk      : ' || TO_CHAR(v_check));
  IF ROUND(v_total, 2) = ROUND(v_check, 2) THEN
    DBMS_OUTPUT.PUT_LINE('CHECK OK: both methods produced the same result.');
  ELSE
    DBMS_OUTPUT.PUT_LINE('CHECK FAILED: results differ - investigate before trusting the timings.');
  END IF;
  DBMS_OUTPUT.PUT_LINE('Record YOUR numbers in the template in the main README.');
END lab_compare_interest_methods;
/

PROMPT
PROMPT === Running the timing harness (run it 2-3 times, compare ===
PROMPT === typical runs - the first run includes warm-up effects) ===

EXEC lab_compare_interest_methods;

PROMPT
PROMPT === Case 03 done. No timings live in this repo - yours are ===
PROMPT === the ones that just printed, on your database.          ===
