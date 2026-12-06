-- =====================================================================
-- Case 04: Implicit type conversion (VARCHAR2 column vs NUMBER value)
-- Run in a PRACTICE schema only. Drops/recreates lab_* tables.
-- NOTE: the "before" query may raise ORA-01722 on your system because
-- the sample data deliberately includes one non-numeric account number.
-- That error is the production bug this case demonstrates - see README.
-- =====================================================================
SET SERVEROUTPUT ON
SET TIMING OFF

-- ---------------------------------------------------------------------
-- 0. Cleanup (ignore ORA-00942 if the table does not exist yet)
-- ---------------------------------------------------------------------
BEGIN
  EXECUTE IMMEDIATE 'DROP TABLE lab_accounts_by_no PURGE';
EXCEPTION WHEN OTHERS THEN IF SQLCODE != -942 THEN RAISE; END IF;
END;
/

-- ---------------------------------------------------------------------
-- 1. Setup: account numbers stored as VARCHAR2 (leading zeros matter),
--    with a unique index on ACCOUNT_NO.
-- ---------------------------------------------------------------------
CREATE TABLE lab_accounts_by_no (
  account_no    VARCHAR2(20)  CONSTRAINT pk_lab_acct_no PRIMARY KEY,
  customer_name VARCHAR2(100) NOT NULL,
  status        VARCHAR2(10)  NOT NULL
);

-- 50,000 accounts: account numbers '0000000001' .. '0000050000'
INSERT INTO lab_accounts_by_no (account_no, customer_name, status)
SELECT TO_CHAR(LEVEL, 'FM0000000000'),
       'Sample Customer ' || LEVEL,
       CASE WHEN MOD(LEVEL, 10) = 0 THEN 'DORMANT' ELSE 'ACTIVE' END
FROM   dual
CONNECT BY LEVEL <= 50000;

-- One legacy-style alphanumeric account number. Perfectly valid as a
-- VARCHAR2 identifier - and exactly the row that makes a TO_NUMBER
-- conversion of the whole column blow up with ORA-01722.
INSERT INTO lab_accounts_by_no (account_no, customer_name, status)
VALUES ('LEGACY-7788', 'Sample Legacy Customer', 'ACTIVE');
COMMIT;

EXEC DBMS_STATS.GATHER_TABLE_STATS(USER, 'LAB_ACCOUNTS_BY_NO');

PROMPT
PROMPT === BEFORE: VARCHAR2 column compared to a NUMBER literal ===
PROMPT Expect in the plan: TABLE ACCESS FULL and the predicate
PROMPT   filter(TO_NUMBER("ACCOUNT_NO")=4200)
PROMPT The query itself may raise ORA-01722 because of the
PROMPT 'LEGACY-7788' row - that is the bug being demonstrated.

EXPLAIN PLAN FOR
SELECT account_no, customer_name, status
FROM   lab_accounts_by_no
WHERE  account_no = 4200;

SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);

-- Run the "before" query inside a block so an ORA-01722 does not stop
-- the script, and so the outcome is reported either way:
DECLARE
  v_name lab_accounts_by_no.customer_name%TYPE;
BEGIN
  SELECT customer_name INTO v_name
  FROM   lab_accounts_by_no
  WHERE  account_no = 4200;
  DBMS_OUTPUT.PUT_LINE('Before query returned: ' || v_name);
EXCEPTION
  WHEN OTHERS THEN
    DBMS_OUTPUT.PUT_LINE('Before query failed as it can in production: '
                         || SQLCODE || ' - ' || SQLERRM);
END;
/

-- ---------------------------------------------------------------------
-- 2. The fix: compare like with like. Convert the VALUE to the stored
--    format (or pass it as a string from the start) - never convert
--    the column. If the value arrives as a NUMBER variable, the
--    equivalent is:
--      WHERE account_no = TO_CHAR(v_account_no, 'FM0000000000')
-- ---------------------------------------------------------------------
PROMPT
PROMPT === AFTER: same lookup, value passed in the stored type/format ===
PROMPT Expect: index scan on the primary key index,
PROMPT         access("ACCOUNT_NO"='0000004200'), no TO_NUMBER anywhere.

EXPLAIN PLAN FOR
SELECT account_no, customer_name, status
FROM   lab_accounts_by_no
WHERE  account_no = '0000004200';

SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);

SELECT account_no, customer_name, status
FROM   lab_accounts_by_no
WHERE  account_no = '0000004200';

-- The non-numeric row is also perfectly reachable - as a string:
SELECT account_no, customer_name, status
FROM   lab_accounts_by_no
WHERE  account_no = 'LEGACY-7788';

PROMPT
PROMPT === Case 04 done. Record the plans (and any ORA-01722) and ===
PROMPT === your own timings in the main README template.          ===
