# Case 01 — Missing index on a lookup / foreign-key column

## Problem

`lab_transactions` holds one row per account transaction, and the most common
query in the (fictional) application is "show me the transactions for this
one account":

```sql
SELECT txn_id, txn_date, amount, txn_type
FROM   lab_transactions
WHERE  account_id = 420
ORDER  BY txn_date;
```

There is a primary key on `txn_id` — and no index at all on `account_id`,
the column every lookup, join, and parent-delete actually filters by.

## Symptom in production

- An account-statement screen that gets slower every month as the
  transactions table grows.
- A join between accounts and transactions that scans the whole child table.
- A nastier side effect: deleting or updating a parent account row can lock
  far more of the child table than expected when the foreign key is
  unindexed.

## How to diagnose

Run `case.sql` and look at the first plan. You should see:

```
TABLE ACCESS FULL  on LAB_TRANSACTIONS
Predicate: filter("ACCOUNT_ID"=420)
```

Diagnosis checklist:

1. `TABLE ACCESS FULL` on a big table for a query returning a handful of rows.
2. The selective column (`account_id`) appears as a **filter**, not an
   **access** predicate — Oracle reads everything, then discards almost all.
3. Check what indexes exist: `SELECT index_name, column_name FROM
   user_ind_columns WHERE table_name = 'LAB_TRANSACTIONS';` — the lookup
   column is not there.

## The fix

```sql
CREATE INDEX idx_lab_txn_account
  ON lab_transactions (account_id);
```

That is the entire code change. (Including `txn_date` in the index would be
a reasonable next step for the `ORDER BY`, and is a good discussion point —
see the talking points.)

## Why it works

A B-tree index on `account_id` stores the values sorted, with a ROWID pointer
to each row. A lookup for one account becomes an `INDEX RANGE SCAN` over a
tiny slice of the index plus a few row fetches, instead of reading every
block of the table. The plan after the fix should show exactly that, with the
predicate promoted to `access("ACCOUNT_ID"=420)`.

Honest caveat: on a very small table, or for a query returning a large
fraction of all rows, Oracle may correctly *choose* a full scan even with the
index present. Indexes are for selective access, not a magic "make it fast"
switch — which is why the lab generates ~100k transactions.

## What to measure

Fill this in from your own run (see the main README's measurement template):

- Elapsed time of the lookup before / after (`SET TIMING ON`)
- Cost and Rows in both plans
- Plan operation change: `TABLE ACCESS FULL` → `INDEX RANGE SCAN`

## Interview talking points

- "Foreign keys should normally be indexed — for join/lookup performance,
  and to avoid excessive locking when parent keys are updated or deleted."
- "I diagnose from the plan first: full scan plus a filter predicate on a
  selective column is the signature of a missing index."
- "An index is not free — it costs storage and slows every insert/update on
  that column, so I index the columns the workload actually filters and
  joins on, not everything."
