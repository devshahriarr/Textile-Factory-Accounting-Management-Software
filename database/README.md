# FCM database

The reference PostgreSQL 16 schema for FCM Version 1. Laravel migrations will be written from this file; until then it is the single source of truth for tables, keys and database rules.

| Path | What it is |
| --- | --- |
| `schema/fcm_schema.sql` | Full schema: 124 tables, domains, indexes, triggers and the `fcm_app` role |
| `tests/test_schema_rules.sh` | 18 tests that prove the database rules reject bad data |
| `tools/generate_erd.py` | Rebuilds `docs/design/erd.md` (Mermaid ER diagrams) from a loaded database |
| `seeds/` | Seed data (added in the next step) |

## Load and test

```bash
createdb fcm_dev
psql -v ON_ERROR_STOP=1 -d fcm_dev -f database/schema/fcm_schema.sql
DB=fcm_dev bash database/tests/test_schema_rules.sh      # expect: 18 passed, 0 failed
python3 database/tools/generate_erd.py --db fcm_dev --out docs/design/erd.md
```

Run the tests against a scratch database: they insert fixture rows.

## Rules enforced by the database

- Every journal entry balances at commit (deferred constraint trigger).
- No journal entry or stock movement can be dated in a closed period.
- `journal_entries`, `journal_lines`, `stock_movements`, `unit_events` and `audit_logs` are append-only: updates and deletes raise `APPEND_ONLY` for every role.
- Stock balances can never go below zero.
- An approver can never approve their own request; self-approval is stored as `self_approved`.
- Payroll net pay must equal salary − absence + overtime + bonus − advance recovery.
- Only one open van trip per vehicle, one payroll run, one depreciation run and one active costing run per period.

Error messages start with a stable code (`JOURNAL_UNBALANCED`, `PERIOD_CLOSED`, `PERIOD_DATE_MISMATCH`, `APPEND_ONLY`) that the API maps to translated messages.
