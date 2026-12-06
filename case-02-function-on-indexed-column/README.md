# Case 02 — A function on an indexed column disables the index

## Problem

Customer names arrive from different channels in different cases
(`Priya Nair`, `PRIYA NAIR`, `priya nair`), so a well-meaning developer made
the search "case-insensitive" like this:

```sql
SELECT customer_id, customer_name, city
FROM   lab_customers
WHERE  UPPER(customer_name) = UPPER('priya nair');
```

There *is* an index on `customer_name`. It is not used.

## Symptom in production

- A name search that was fast in testing gets slower as the customer table
  grows, even though "we added an index for that."
- Nobody changed the index — the query changed around it. This pattern
  typically sneaks in during a bug fix ("search doesn't find the customer
  when they type in lowercase") and ships without a plan check.

## How to diagnose

Run `case.sql` and inspect the first plan's Predicate Information:

```
TABLE ACCESS FULL on LAB_CUSTOMERS
Predicate: filter(UPPER("CUSTOMER_NAME")=UPPER('priya nair'))
```

The giveaway: the column appears **wrapped in a function** —
`UPPER("CUSTOMER_NAME")`. A plain B-tree index stores the values of
`customer_name` as they are. It contains no entry for `UPPER(customer_name)`,
so Oracle cannot use it to find matching rows; it must compute the function
for every row and filter.

## The fix — two real options

**Option A: Function-based index** (what `case.sql` applies)

```sql
CREATE INDEX idx_lab_cust_name_upper
  ON lab_customers (UPPER(customer_name));
```

Now the index stores exactly the expression the query searches on, and the
plan switches to an index scan with
`access(UPPER("CUSTOMER_NAME")=UPPER('priya nair'))`.

**Option B: Normalise the data, keep the plain index**

Store a canonical form (e.g. an additional `customer_name_upper VARCHAR2`
column maintained by the application or a trigger / virtual column), and
query that column directly with the existing style of B-tree index. The
query becomes a plain equality on a stored value.

## Why it works

An index can only be used when the search predicate matches what the index
stores. Option A changes *what is stored* to match the query. Option B
changes *what is queried* to match a normal stored value. Both remove the
per-row function evaluation from the search path.

## Trade-offs

| | Function-based index | Normalised column |
|---|---|---|
| Query change needed | None | Yes — application queries the new column |
| Extra storage | Index on the expression | Extra column + its index |
| Write cost | Index maintained on every insert/update of the name | Column + index maintained on writes |
| Readability | Query stays "clever" | Data model is explicit; other tools/BI can use the column too |
| Gotchas | Every differently-written expression (`TRIM(UPPER(...))`) needs its own index | Must keep the normalised value in sync everywhere |

In a real system, Option B is usually cleaner long-term; Option A is the
low-risk fix when you cannot change the application queries today.

## What to measure

- Plan before: `TABLE ACCESS FULL` with a `filter(UPPER(...))` predicate
- Plan after Option A: `INDEX RANGE SCAN` on the function-based index
- Elapsed time before / after on your database (`SET TIMING ON`) — record
  your own numbers in the main README template
- Optional: try Option B yourself and compare its plan and timings

## Interview talking points

- "Wrapping an indexed column in a function — `UPPER`, `TRIM`, `NVL`,
  `TO_CHAR` — is one of the most common ways an index gets silently
  disabled. I check the predicate section of the plan for it."
- "A function-based index fixes the symptom; normalising the stored value
  fixes the cause. I'd choose based on whether I can change the queries."
- "The original index wasn't broken — the predicate stopped matching what
  the index stores. Indexes and queries have to be reviewed together."
