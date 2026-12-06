# How to run this lab

## 1. Setup

Pick one environment:

| Option | Good for | Notes |
|--------|----------|-------|
| Oracle XE (local, free) | All cases, real timings | Recommended. Use a dedicated practice schema/user. |
| Oracle Live SQL (browser, free) | Cases 01, 02, 04 | No install. Timing output is less meaningful on a shared service. |
| Any sandbox / dev schema you already have | All cases | Only if you are allowed to create/drop tables there. |

You will run the scripts from SQL*Plus, SQLcl, or SQL Developer
("Run Script", F5 — not "Run Statement", because the files contain multiple
statements and `SET SERVEROUTPUT` blocks).

**Safety rule:** every script drops and recreates tables named `lab_*` in
*your current schema*. Run them in a practice schema, never in a shared,
client, or production schema.

## 2. Running a case end-to-end

Example — Case 01:

```sql
-- Connect as your practice user, then:
@case-01-missing-index/case.sql
```

Each `case.sql` follows the same rhythm:

1. **Cleanup** — drops the case's `lab_*` tables if they exist
   (ORA-00942 "table does not exist" on a first run is caught and ignored).
2. **Setup** — creates the tables and generates sample data with
   `CONNECT BY LEVEL` (10k–100k rows, so it finishes in seconds).
3. **Gather statistics** — `DBMS_STATS.GATHER_TABLE_STATS` on the new tables,
   so the optimiser's plans reflect the data.
4. **The problem** — the slow query, preceded by `EXPLAIN PLAN FOR`.
5. **The plan** — printed with `DBMS_XPLAN.DISPLAY`.
6. **The fix** — index, rewrite, or bulk rewrite.
7. **Verify** — the same query and its plan again, so you can compare.

## 3. Reading an EXPLAIN PLAN

The two lines you will use most:

```sql
EXPLAIN PLAN FOR
SELECT /* your query */ ... ;

SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);
```

What to look for, in order:

- **Operation** — `TABLE ACCESS FULL` means Oracle read the whole table.
  `INDEX RANGE SCAN` / `INDEX UNIQUE SCAN` followed by `TABLE ACCESS BY
  INDEX ROWID` means it used an index to go straight to the rows.
- **Rows / Cost** — the optimiser's estimate. A fix should usually drop the
  estimated cost for a selective lookup query dramatically. (On a tiny lab
  table a full scan can legitimately be cheaper — that is itself a lesson:
  indexes help selective lookups on non-trivial volumes.)
- **Predicate Information** — the most diagnostic section. Look for:
  - `filter(...)` vs `access(...)` — access predicates can drive an index;
    filter predicates are applied after rows are fetched.
  - `TO_NUMBER(column)`, `TO_CHAR(column)`, `UPPER(column)` wrapped around
    *your column* — a conversion/function on the column side is the classic
    sign an index is being bypassed (Cases 02 and 04).

## 4. Measuring time (optional, do it yourself)

Two honest ways, both on *your* database:

```sql
SET TIMING ON          -- SQL*Plus / SQLcl prints elapsed time per statement
```

```sql
DECLARE
  v_start PLS_INTEGER := DBMS_UTILITY.GET_TIME;
BEGIN
  -- ... the statement / block you are timing ...
  DBMS_OUTPUT.PUT_LINE('Elapsed (cs): ' || (DBMS_UTILITY.GET_TIME - v_start));
END;
/
```

`GET_TIME` counts in hundredths of a second. Case 03's `case.sql` already
contains a complete harness using this pattern. Run each version more than
once and compare typical runs, not a single cold run — first runs include
parsing and buffer-cache warm-up.

## 5. Cleaning up

Each script cleans up after the *previous* run of itself at startup, so
re-running is safe. To remove everything manually:

```sql
BEGIN
  FOR t IN (SELECT table_name FROM user_tables WHERE table_name LIKE 'LAB\_%' ESCAPE '\') LOOP
    EXECUTE IMMEDIATE 'DROP TABLE ' || t.table_name || ' PURGE';
  END LOOP;
END;
/
```

Indexes created by the cases live on the `lab_*` tables and are dropped
automatically with them.
