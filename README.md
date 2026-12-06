# PL/SQL Performance Lab

**In banking, the slow query *is* the bug.**

A screen that times out, a batch that misses its window, an end-of-day job that
runs into the morning — in production, most of these trace back to the same
handful of SQL and PL/SQL anti-patterns. This lab reproduces four of the most
common ones on small, synthetic data sets, shows how to diagnose each from its
execution plan, and fixes it properly.

Every case is self-contained Oracle SQL / PL/SQL: run one file, read the plan,
apply the fix, read the plan again. No proprietary data, no copied production
code — all tables and rows are generated sample banking-style data.

## The cases

| # | Case | Problem | Fix | Technique demonstrated |
|---|------|---------|-----|------------------------|
| 01 | [Missing index](case-01-missing-index/) | Lookup / join on an unindexed foreign-key column does a `FULL TABLE SCAN` on every call | Add a B-tree index on the lookup column | Reading `EXPLAIN PLAN`, index selectivity, when an index actually helps |
| 02 | [Function on an indexed column](case-02-function-on-indexed-column/) | `WHERE UPPER(name) = ...` silently disables the B-tree index on `name` | Function-based index, or normalise the stored value and query it directly | Function-based indexes, query rewrite, weighing write cost vs read cost |
| 03 | [Row-by-row processing](case-03-row-by-row-processing/) | A PL/SQL cursor `FOR` loop issues one `UPDATE` per row — "row-by-row, slow-by-slow" | `BULK COLLECT` + `FORALL` so the SQL engine works in batches | Context switches between PL/SQL and SQL, bulk binding, measuring with `DBMS_UTILITY.GET_TIME` |
| 04 | [Implicit type conversion](case-04-implicit-conversion/) | Comparing a `VARCHAR2` column to a `NUMBER` makes Oracle convert the *column* (`TO_NUMBER`) row by row, killing the index — and risking `ORA-01722` | Match the types: compare as a string, convert the variable, never the column | Oracle's implicit conversion rules, spotting `TO_NUMBER` / `TO_CHAR` in a plan predicate |

## How to run

You need any Oracle database you can experiment on:

- **Oracle XE** (free, local) — best for the full experience including timings
- **Oracle Live SQL** (free, browser, livesql.oracle.com) — fine for cases 01, 02
  and 04; case 03's timing harness is more meaningful on a local database
- **SQL Developer / SQLcl / SQL*Plus** connected to a sandbox schema

Then, per case:

```sql
-- In SQL*Plus / SQLcl / SQL Developer, from the case folder:
@case.sql
```

Each `case.sql` creates its own `lab_*` tables, generates its sample data,
shows the "before" plan, applies the fix, and shows the "after" plan. Full
walkthrough: [docs/how-to-run.md](docs/how-to-run.md).

> **Use a sandbox / practice schema only.** The scripts drop and recreate
> tables named `lab_*`. Never run lab scripts in a shared or production schema.

## How to measure — honestly

This repo contains **no benchmark numbers**, on purpose. Timings depend on
your hardware, Oracle version, statistics and data volume, so any number
printed here would be meaningless on your machine — and inventing impressive
ones would be worse.

Instead, each case tells you *what* to measure and gives you the tools:

- `SET TIMING ON` for elapsed time per statement (SQL*Plus / SQLcl)
- `EXPLAIN PLAN FOR ...` + `DBMS_XPLAN.DISPLAY` for the plan before/after
- Case 03 ships a timing harness procedure built on
  `DBMS_UTILITY.GET_TIME` that prints the elapsed time of the row-by-row and
  bulk versions side by side — **run it and record your own numbers**

A simple template for your results:

| Case | Before (your run) | After (your run) | Plan change observed |
|------|-------------------|------------------|----------------------|
| 01 Missing index | _e.g. ___ ms, FULL TABLE SCAN_ | _e.g. ___ ms, INDEX RANGE SCAN_ | |
| 02 Function on column | | | |
| 03 Row-by-row | | | |
| 04 Implicit conversion | | | |

That discipline — diagnose from the plan, change one thing, re-measure — is
the actual skill this lab is demonstrating.

## Skills demonstrated

- Oracle execution plans: `EXPLAIN PLAN`, `DBMS_XPLAN`, spotting full table
  scans, index range scans, and conversion predicates
- Indexing strategy: B-tree indexes, foreign-key indexing, function-based
  indexes, and their write-side costs
- PL/SQL performance: context switching, `BULK COLLECT`, `FORALL`
- Oracle data-type and implicit-conversion rules
- Production-support thinking: symptom → plan → root cause → permanent fix →
  verified by re-measurement

## Author

**Vinayak Jha** — Staff Consultant, Oracle Financial Services Software Ltd.
Java backend and Oracle SQL/PLSQL developer working on FLEXCUBE banking
applications, including L3 production support: live incident diagnosis,
performance issues, data fixes and enhancements.

This lab is a clean-room portfolio of techniques from that day job, rebuilt
entirely on synthetic data.
