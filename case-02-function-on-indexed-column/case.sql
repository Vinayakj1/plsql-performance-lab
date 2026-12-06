-- =====================================================================
-- Case 02: A function on an indexed column disables the index
-- Run in a PRACTICE schema only. Drops/recreates lab_* tables.
-- =====================================================================
SET SERVEROUTPUT ON
SET TIMING OFF

-- ---------------------------------------------------------------------
-- 0. Cleanup (ignore ORA-00942 if the table does not exist yet)
-- ---------------------------------------------------------------------
BEGIN
  EXECUTE IMMEDIATE 'DROP TABLE lab_customers PURGE';
EXCEPTION WHEN OTHERS THEN IF SQLCODE != -942 THEN RAISE; END IF;
END;
/

-- ---------------------------------------------------------------------
-- 1. Setup: customers, with a normal B-tree index on CUSTOMER_NAME
--    Names are stored in mixed case, as they arrive from real channels.
-- ---------------------------------------------------------------------
CREATE TABLE lab_customers (
  customer_id   NUMBER        CONSTRAINT pk_lab_customers PRIMARY KEY,
  customer_name VARCHAR2(100) NOT NULL,
  city          VARCHAR2(50)  NOT NULL
);

CREATE INDEX idx_lab_cust_name ON lab_customers (customer_name);

-- 50,000 customers. A handful get the name we will search for, in
-- different cases, so the search is selective (an index *should* help).
INSERT INTO lab_customers (customer_id, customer_name, city)
SELECT LEVEL,
       CASE
         WHEN LEVEL IN (100, 20000, 40000) THEN 'Priya Nair'
         WHEN LEVEL = 30000                THEN 'PRIYA NAIR'
         ELSE 'Sample Customer ' || LEVEL
       END,
       CASE MOD(LEVEL, 5)
         WHEN 0 THEN 'Mumbai' WHEN 1 THEN 'Pune' WHEN 2 THEN 'Bengaluru'
         WHEN 3 THEN 'Hyderabad' ELSE 'Delhi' END
FROM   dual
CONNECT BY LEVEL <= 50000;
COMMIT;

EXEC DBMS_STATS.GATHER_TABLE_STATS(USER, 'LAB_CUSTOMERS');

PROMPT
PROMPT === BEFORE: case-insensitive search, plain index exists ===
PROMPT Expect: TABLE ACCESS FULL, filter(UPPER("CUSTOMER_NAME")=...)

EXPLAIN PLAN FOR
SELECT customer_id, customer_name, city
FROM   lab_customers
WHERE  UPPER(customer_name) = UPPER('priya nair');

SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);

SELECT customer_id, customer_name, city
FROM   lab_customers
WHERE  UPPER(customer_name) = UPPER('priya nair');

-- ---------------------------------------------------------------------
-- 2a. Fix option A: function-based index on the exact expression used
-- ---------------------------------------------------------------------
CREATE INDEX idx_lab_cust_name_upper
  ON lab_customers (UPPER(customer_name));

EXEC DBMS_STATS.GATHER_TABLE_STATS(USER, 'LAB_CUSTOMERS');

PROMPT
PROMPT === AFTER (Option A): function-based index ===
PROMPT Expect: INDEX RANGE SCAN on IDX_LAB_CUST_NAME_UPPER,
PROMPT         access(UPPER("CUSTOMER_NAME")=UPPER('priya nair'))

EXPLAIN PLAN FOR
SELECT customer_id, customer_name, city
FROM   lab_customers
WHERE  UPPER(customer_name) = UPPER('priya nair');

SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);

SELECT customer_id, customer_name, city
FROM   lab_customers
WHERE  UPPER(customer_name) = UPPER('priya nair');

-- ---------------------------------------------------------------------
-- 2b. Fix option B (shown, not left in place): normalise the value.
--     A virtual column keeps the canonical form in the table itself,
--     and a plain index on it serves a plain equality query.
-- ---------------------------------------------------------------------
PROMPT
PROMPT === Option B sketch: normalised (virtual) column + plain index ===
PROMPT Run these manually if you want to compare plans/timings:
PROMPT   ALTER TABLE lab_customers
PROMPT     ADD (customer_name_upper VARCHAR2(100)
PROMPT          GENERATED ALWAYS AS (UPPER(customer_name)) VIRTUAL);
PROMPT   CREATE INDEX idx_lab_cust_name_norm
PROMPT     ON lab_customers (customer_name_upper);
PROMPT   -- then query the stored form directly:
PROMPT   SELECT customer_id, customer_name, city FROM lab_customers
PROMPT   WHERE  customer_name_upper = 'PRIYA NAIR';
PROMPT See the README for the trade-offs between Option A and Option B.

PROMPT
PROMPT === Case 02 done. Record your own before/after timings. ===
