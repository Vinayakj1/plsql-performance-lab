# Case 03 — Row-by-row processing: "row-by-row, slow-by-slow"

## Problem

A month-end job credits interest to every eligible account. It was written
the obvious way — open a cursor, loop, update one row at a time:

```sql
FOR rec IN (SELECT account_id, balance FROM lab_interest_accounts
             WHERE status = 'ACTIVE') LOOP
  UPDATE lab_interest_accounts
  SET    interest_credit = rec.balance * 0.01
  WHERE  account_id = rec.account_id;
END LOOP;
```

Logically correct. Operationally, it issues one separate SQL `UPDATE` for
*every single row*.

## Symptom in production

- A batch job that takes minutes (then tens of minutes) for what is
  conceptually one set-based operation, and starts missing its batch window
  as volumes grow.
- The code "looks fine" in review — the cost is not in any one line, it is
  in how many times the loop crosses between PL/SQL and SQL.

## How to diagnose

There is no bad execution plan to find here — each individual `UPDATE` by
primary key is efficient. Diagnose by *counting executions* instead:

1. Read the loop and count the SQL statements executed per iteration,
   multiplied by the number of rows. 50,000 rows = 50,000 UPDATE executions.
2. In production you would see this in `V$SQL` / AWR as a statement with a
   very high `EXECUTIONS` count and a modest cost per execution.
3. The tell-tale phrase: work is being done **row by row** that the SQL
   engine could do **in bulk**.

Every loop iteration pays a **context switch**: PL/SQL hands a row to the
SQL engine, the SQL engine executes, control returns. That switch is cheap
once and expensive 50,000 times.

## The fix

Fetch the rows in bulk and send the updates back in bulk:

```sql
SELECT account_id, balance
BULK COLLECT INTO l_ids, l_balances
FROM   lab_interest_accounts
WHERE  status = 'ACTIVE';

FORALL i IN 1 .. l_ids.COUNT
  UPDATE lab_interest_accounts
  SET    interest_credit = l_balances(i) * 0.01
  WHERE  account_id = l_ids(i);
```

`case.sql` contains both versions as procedures, plus a timing harness.

(Even better where the logic allows it: a single set-based
`UPDATE ... SET interest_credit = balance * 0.01 WHERE status = 'ACTIVE'`
with no PL/SQL loop at all. Bulk PL/SQL is the fix when per-row logic
genuinely has to live in PL/SQL — validation, branching, error handling
with `SAVE EXCEPTIONS`, calls to other procedures.)

## Why it works

`BULK COLLECT` fetches many rows in one PL/SQL→SQL round trip; `FORALL`
sends many row updates in one round trip. The SQL engine still executes
each update, but the per-row context-switch overhead — usually the dominant
cost in this anti-pattern — collapses from *per row* to *per batch*.

For very large volumes, combine this with `LIMIT` on the `BULK COLLECT`
(fetch in chunks of, say, 1,000–10,000) so the collections do not consume
unbounded PGA memory. That tuning step is left as an exercise in the SQL
file's comments.

## What to measure

This case ships its own measurement tool instead of printed numbers:

```sql
EXEC lab_compare_interest_methods;  -- created by case.sql
```

It resets the data, times the row-by-row procedure, resets again, times the
bulk procedure — both with `DBMS_UTILITY.GET_TIME` — and prints **your**
elapsed times. Record them in the main README template. Run it two or
three times and compare typical values, not the first cold run.

- Elapsed (centiseconds) for `lab_interest_row_by_row`
- Elapsed (centiseconds) for `lab_interest_bulk`
- Sanity check printed by the harness: both methods must produce the same
  total interest credited — a faster wrong answer is not a fix.

## Interview talking points

- "'Row-by-row is slow-by-slow' — every iteration of a cursor loop that
  executes SQL pays a PL/SQL↔SQL context switch. `BULK COLLECT` and
  `FORALL` exist specifically to amortise that cost."
- "My first question is whether the loop needs to exist at all — a single
  set-based UPDATE beats any loop. Bulk binding is for when per-row PL/SQL
  logic is genuinely required."
- "With `FORALL` I also think about `SAVE EXCEPTIONS` for batch error
  handling, and `LIMIT` on bulk fetches to bound memory on large volumes."
