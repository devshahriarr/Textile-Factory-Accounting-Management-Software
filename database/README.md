# FCM database

> **PostgreSQL only.** These files use PostgreSQL 16 features (citext, domains, deferred
> constraint triggers, partial indexes, `GENERATED ... AS IDENTITY`). They will not import
> into MySQL or MariaDB (XAMPP / phpMyAdmin). To *see* the schema, paste
> `docs/design/fcm_schema.dbml` into https://dbdiagram.io/d. To *run* it, use PostgreSQL
> (Docker: `docker run -e POSTGRES_PASSWORD=dev -p 5432:5432 postgres:16`) and a client such
> as pgAdmin or DBeaver.

The reference PostgreSQL 16 schema for FCM Version 1. Laravel migrations will be written from this file; until then it is the single source of truth for tables, keys and database rules.

| Path | What it is |
| --- | --- |
| `schema/fcm_schema.sql` | Full schema: 124 tables, domains, indexes, triggers and the `fcm_app` role |
| `tests/test_schema_rules.sh` | 24 tests that prove the database rules reject bad data |
| `tools/generate_erd.py` | Rebuilds `docs/design/erd.md` (Mermaid ER diagrams) from a loaded database |
| `tools/generate_dbml.py` | Rebuilds `docs/design/fcm_schema.dbml` for dbdiagram.io |
| `seeds/fcm_seed.sql` | Base data for a new installation (see below) |
| `tests/test_seed.sh` | 18 checks that the seed is complete and matches the API spec |

## Load and test

```bash
createdb fcm_dev
psql -v ON_ERROR_STOP=1 -d fcm_dev -f database/schema/fcm_schema.sql
DB=fcm_dev bash database/tests/test_schema_rules.sh      # expect: 24 passed, 0 failed
python3 database/tools/generate_erd.py --db fcm_dev --out docs/design/erd.md
cd database/tools && python3 generate_dbml.py --db fcm_dev --out ../../docs/design/fcm_schema.dbml
```

Load the seed into a fresh database (not the one the rule tests used):

```bash
createdb fcm_app
psql -v ON_ERROR_STOP=1 -d fcm_app -f database/schema/fcm_schema.sql
psql -v ON_ERROR_STOP=1 -d fcm_app -f database/seeds/fcm_seed.sql
bash database/tests/test_seed.sh                         # builds its own scratch DBs; expect: 18 passed
```

Run the tests against a scratch database: they insert fixture rows.

## Rules enforced by the database

- Every journal entry balances at commit (deferred constraint trigger).
- No journal entry or stock movement can be dated in a closed period.
- `journal_entries`, `journal_lines`, `stock_movements`, `unit_events` and `audit_logs` are append-only: updates and deletes raise `APPEND_ONLY` for every role.
- Stock balances can never go below zero.
- An approver can never approve their own request; self-approval is stored as `self_approved`.
- Payroll net pay must equal salary + overtime + bonus − advance recovery (no attendance or absence deductions in Version 1).
- A GRN transport charge is either paid now from an account or owed to a transporter party, never both or neither.
- A System Admin keeps every permission and cannot be restricted; only a System Admin can switch off another user's permissions.
- Only one open van trip per vehicle, one payroll run, one depreciation run and one active costing run per period.

Error messages start with a stable code (`JOURNAL_UNBALANCED`, `PERIOD_CLOSED`, `PERIOD_DATE_MISMATCH`, `APPEND_ONLY`) that the API maps to translated messages.

## Seed data

`seeds/fcm_seed.sql` loads everything a new installation needs before the client's Excel import:

| Data | Content |
| --- | --- |
| Settings | Approval limit 5,000 BDT, salary divisor 30, owner discount alert 10%, WhatsApp link 7 days, session and lockout limits, cache TTLs |
| Fiscal year | 2026-27 (July–June), 12 open periods, 27 number series (`SI-2627-000001` style) |
| Locations | `MAIN`, `FLOOR` (work in progress), `DAMAGED`; vehicle and provider locations are created with those records |
| Chart of accounts | 69 accounts in 6 groups. `system_key` is the name the posting code uses (`AR_CONTROL`, `FG_STOCK`, `COGS`, `SALES_VAN` …); control accounts accept only system postings |
| Expense categories | 10, each with its account and cost class (factory overhead / selling / administrative) |
| Asset classes | 6 with default depreciation method, rate and accounts |
| Catalog | 10 item categories; fabric and size attribute values |
| Permissions | 105 in `module.resource.action` form, including every `x-permission` in `docs/api/openapi.yaml` |
| Roles | The six PRD roles. System Admin has everything and cannot be restricted; Owner has every business permission but cannot change roles, restrict users or change settings; Salesman gets `own` scope on parties, invoices and van trips |
| Print templates | Invoice (A4 / 80 mm), challan, receipt, bill, payslip and label views, English and Bangla |
| Walk-in customer | `P-00000`, the built-in retail customer |

No users are seeded. The first System Admin is created with `php artisan fcm:create-admin` so no password is ever in the repository. Depreciation rates are marked `CONFIRM` in the file: check them with the client before go-live.

