# Case 04 — Implicit type conversion kills the index (and can crash the query)

## Problem

Account numbers in this system are stored as text — they have leading zeros
and must be preserved exactly:

```sql
account_no VARCHAR2(20)   -- values like '0000004200'
```

There is an index on `account_no`. Then a query arrives from code that
treats the account number as a number:

```sql
SELECT account_no, customer_name, status
FROM   lab_accounts_by_no
WHERE  account_no = 4200;          -- NUMBER literal, VARCHAR2 column
```

## Symptom in production

- An account lookup by number is slow despite an index on exactly that
  column — same mystery as Case 02, different cause.
- Worse, a scarier intermittent failure: `ORA-01722: invalid number`.
  The moment *any* row in the table holds a non-numeric account number
  (an alphanumeric legacy account, a test row), the query can fail outright
  — because Oracle is converting the stored text to numbers to compare.

## How to diagnose

Look at the Predicate Information of the first plan in `case.sql`:

```
TABLE ACCESS FULL on LAB_ACCOUNTS_BY_NO
Predicate: filter(TO_NUMBER("ACCOUNT_NO")=4200)
```

The column is wrapped in `TO_NUMBER(...)`. That is the whole diagnosis:

1. Oracle's rule: when comparing a `VARCHAR2` with a `NUMBER`, the
   **VARCHAR2 side is converted to NUMBER** (numbers have higher precedence
   in Oracle's implicit conversion rules).
2. The conversion is applied to the *column* — i.e. to every row — because
   that is the side the mismatched value came from in application code.
3. An index on `account_no` stores the text values. It has no entries keyed
   by `TO_NUMBER(account_no)`, so it cannot be used: full scan.
4. And any non-numeric stored value makes that per-row conversion throw
   `ORA-01722` — the lab data includes one such row on purpose, so on many
   systems the "before" query itself will demonstrate the error. That is
   not a lab bug; that *is* the production bug, reproduced.

## The fix

Convert the **value**, never the column — i.e. compare like with like:

```sql
-- If the value comes in as a NUMBER variable v_account_no:
WHERE account_no = TO_CHAR(v_account_no, 'FM0000000000')  -- match the stored format

-- Or, at the source, pass the account number as the string it actually is:
WHERE account_no = '0000004200'
```

`case.sql` applies the string-literal form. The plan becomes an
`INDEX UNIQUE SCAN` / `INDEX RANGE SCAN` with a plain
`access("ACCOUNT_NO"='0000004200')` predicate — no conversion anywhere.

The real fix in application code is to type the parameter correctly end to
end: an account number is an *identifier*, not a quantity. You never add two
account numbers together, so it should never have been a numeric type.

## Why it works

With both sides `VARCHAR2`, Oracle compares the literal directly against the
indexed stored values — no per-row function, no conversion, index usable,
and non-numeric account numbers in other rows are irrelevant because no
conversion is attempted on them.

## What to measure

- Plan before: `TABLE ACCESS FULL`, predicate shows `TO_NUMBER("ACCOUNT_NO")`
- Whether the "before" query errors with `ORA-01722` on the lab data on
  your system (note it down — it is a finding, not a failure of the lab)
- Plan after: index scan, plain `access` predicate, no conversion functions
- Elapsed time before / after where the before query runs (`SET TIMING ON`)

## Interview talking points

- "When types mismatch in a comparison, Oracle converts one side — and if
  that side is the column, you lose the index and evaluate a function per
  row. I look for `TO_NUMBER` / `TO_CHAR` around column names in the plan."
- "Implicit conversion is also a correctness bug, not just a performance
  bug: one non-numeric value in the column turns a slow query into
  `ORA-01722`. I've seen that class of failure in production-style data."
- "Identifiers — account numbers, phone numbers, codes — should be stored
  and passed as strings. Leading zeros are data, and you never do
  arithmetic on an identifier."
