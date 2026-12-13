# FCM — System Design

> Markdown copy of the Claude Doc, kept for AI coding tools and code review. Diagrams are left out (marked "embedded content"); the .docx/.pdf beside this file is the formatted version. When the doc changes, re-export both.

Dec 13, 2026 · @Shahriar Hossain

How Version 1 of FCM will be built: a Laravel API and a Next.js web app on one VPS, with PostgreSQL holding a double-entry ledger, a stock-movement ledger and a tamper-evident audit log. Built from the PRD v1.0 and the SRS.

## 1. Architecture overview

FCM is a **modular monolith**: one Laravel API owns every business rule and talks to one PostgreSQL database; a Next.js app renders the UI; both run on one VPS behind Nginx.

&#91;embedded content: deployment · one VPS\]

The browser loads the UI from Next.js and calls the Laravel API directly with a session cookie; only the API touches the database, queues and files.

### 1.1 How one request flows

&#91;embedded content: request flow · confirming a sales invoice\]

Nginx only routes by address: `app.domain` goes to Next.js, `api.domain` goes to Laravel. Next.js never calls Laravel itself; the page code it sends runs in the browser and calls the API directly. Steps 1–5 happen while the user waits (well under a second); steps 6–7 happen in the background.

| Component | Holds | Used when |
| --- | --- | --- |
| PostgreSQL | All permanent data: documents, stock, ledger, audit log | Every read and write of business data; the single source of truth |
| Redis | Temporary data: login sessions, the job queue, cache | Every request (session check); when slow work is handed off |
| Queue worker | No data; same Laravel code in a separate process | Takes jobs from Redis and writes results to PostgreSQL or storage |
| Storage | Files: PDFs, uploads, exports | Generated PDFs and Excel files, uploaded receipts |

No synchronisation between stores is needed: business data lives only in PostgreSQL, and only Laravel and its workers write to it. If Redis is wiped, users log in again and queued jobs are re-run; no accounting data is lost.

### 1.2 Key decisions

| # | Decision | Why | Rejected alternative |
| --- | --- | --- | --- |
| D1 | Modular monolith in Laravel, one module per business area | 30 users, one team, strong consistency needed across modules (a sale touches stock, ledger, units and audit in one transaction) | Microservices: distributed transactions with no benefit at this scale |
| D2 | PostgreSQL 16 | True `numeric` money type, row-level locks, deferred constraints, partial indexes, `GENERATED` columns, solid JSONB for audit diffs | MySQL: workable, weaker for constraints and JSON diffs |
| D3 | Ledger and stock are **append-only movement tables**; balances are derived or cached | Every number is traceable to a document; cancel = reverse, never update | Mutable balance columns as the source of truth |
| D4 | One `PostingService` writes all ledger lines and stock movements inside one DB transaction | A single place to guarantee balance, period lock and stock rules | Each module writing its own journal rows |
| D5 | Next.js calls the API from the browser with a Sanctum cookie session (same parent domain) | No tokens in JavaScript, CSRF protection built in | JWT in localStorage (XSS exposure) |
| D6 | Next.js renders client-side for app screens; server components only for the shell and public invoice page | Data is per-user and permission-filtered; keeps one source of authorisation (the API) | Server-side data fetching with a second auth path |
| D7 | Redis queue for PDFs, Excel imports/exports, costing run, WhatsApp | Keeps requests under 500 ms | Synchronous processing |
| D8 | Audit log is a hash-chained, insert-only table | Tamper evidence required by the PRD | Log files on disk |

## 2. Technology stack

| Layer | Choice | Notes |
| --- | --- | --- |
| Backend framework | Laravel 12, PHP 8.3+ | API only (`routes/api.php`), no Blade UI except PDF templates |
| Auth | Laravel Sanctum (SPA cookie mode) + Laravel Fortify (2FA TOTP) | Session cookie, CSRF via `/sanctum/csrf-cookie` |
| Permissions | spatie/laravel-permission | Roles, permissions, direct grants; scope and per-user denials handled in Policies |
| Database | PostgreSQL 16 | `numeric` for money, `uuid` public ids |
| Queue / cache | Redis 7 + Laravel Horizon | Horizon dashboard visible to System Admin only |
| Excel | maatwebsite/excel (PhpSpreadsheet) | Chunked import, queued export |
| PDF | barryvdh/laravel-dompdf, with embedded Noto Sans Bengali | Invoices, payslips, reports; Bangla shaping to be verified in the spike (section 12) |
| Barcodes | picqer/php-barcode-generator (Code 128) | SVG/PNG for labels |
| Frontend | Next.js 15 (App Router), React 19, TypeScript | Deployed as a Node server (`next start`) |
| UI kit | Tailwind CSS + shadcn/ui (Radix) | Accessible components, own design tokens |
| Data fetching | TanStack Query + a typed API client generated from OpenAPI | Cache, retries, optimistic UI where safe |
| Forms | React Hook Form + Zod | Schemas mirror API validation |
| Tables | TanStack Table | Server-side paging, sorting, filters |
| i18n | next-intl (en, bn) | Messages in JSON; numbers via `Intl` (`en-IN`, `bn-BD`) |
| Charts | Recharts | Dashboards and profit reports |
| API docs | Scribe or L5-Swagger → OpenAPI 3 | Source for the typed client |
| Testing | Pest (backend), Vitest + Playwright (frontend) |  |
| Web server | Docker Compose: nginx, web (Next.js), api (PHP-FPM), worker, postgres, redis containers |  |

Versions are pinned at project start and upgraded deliberately, not automatically.

## 3. Backend structure

Each business area is a module with the same internal layers; modules call each other only through their public **Services** and **Events**, never through another module's models directly.

### 3.1 Modules

| Module | Owns |
| --- | --- |
| `Core` | Company, settings, number series, fiscal years, periods, attachments, notifications |
| `Access` | Users, roles, permissions, sessions, 2FA, login attempts |
| `Audit` | Audit log, hash chain, approval requests |
| `Party` | Parties, opening balances, contra settlement |
| `Catalog` | Items, products, attributes, variants, sets, BOMs, price lists, price history |
| `Inventory` | Locations, stock movements, balances, counts, adjustments, units (serials) |
| `Purchase` | POs, GRNs with transport charges (landed cost), bills, returns, supplier payments |
| `Production` | Material issues, production entries, wastage, outsourcing |
| `Sales` | Quotations, orders, invoices, versions, challans, returns, receipts, WhatsApp shares |
| `Van` | Vehicles, trips, loads, returns, cash reconciliation |
| `Payroll` | Employees, salary history, bonuses, advances, monthly salary sheets, payments (no attendance in Version 1) |
| `Accounting` | Chart of accounts, vouchers, journal entries, bank reconciliation, expenses, period close, the **PostingService** |
| `Asset` | Asset classes, assets, depreciation runs, disposals |
| `Costing` | Costing runs, rates, cost sheets |
| `Reporting` | Read-only report queries and dashboards |
| `Transfer` | Excel import/export jobs and templates |

### 3.2 Folder layout (per module)

```
app/Modules/Sales/
  Models/            Eloquent models (SalesInvoice, SalesInvoiceLine, ...)
  Http/Controllers/  thin: validate → call action → return resource
  Http/Requests/     FormRequest validation (field whitelist)
  Http/Resources/    JSON shape, hides cost fields without cost.view
  Actions/           one class per use case: ConfirmInvoice, RequestInvoiceEdit ...
  Services/          module API used by other modules
  Policies/          authorisation incl. own/all scope
  Events/ Listeners/
  Jobs/
  Database/Migrations/ Factories/ Seeders/
  routes.php
  Tests/
```

### 3.3 Conventions

- **Actions** hold the business logic; every state-changing action runs in `DB::transaction()` and writes its audit entry inside the same transaction.
- **Documents** (anything with a number and a status) share a `HasDocumentLifecycle` trait: `draft → pending_approval → confirmed → edit_requested → cancelled`, with guarded transitions.
- **Money** is handled with `brick/money` in PHP and `numeric(18,2)` in SQL; never floats. Quantities `numeric(18,3)`, unit costs `numeric(18,4)`.
- **Enums** are PHP backed enums stored as short strings.
- An architecture test (Pest `arch()`) fails the build if a module imports another module's `Models` namespace, or if a route has no Policy.

## 4. Database design

The schema has about 90 tables in PostgreSQL; three of them carry the financial truth — `journal_lines`, `stock_movements` and `audit_logs` — and are insert-only.

### 4.1 Conventions

- Primary key `id bigint generated always as identity`; a `public_id uuid` on documents and masters for URLs and the API (internal ids are never exposed).
- Every table: `created_at`, `updated_at`, `created_by`, `updated_by` (FK `users`); masters and documents also `lock_version int` for optimistic locking.
- Money `numeric(18,2)`, quantity `numeric(18,3)`, unit cost `numeric(18,4)`, rates `numeric(9,4)`.
- Enums stored as `varchar(20)` with a `CHECK` constraint.
- No `ON DELETE CASCADE` on anything financial; masters use `is_active`, documents use `status = 'cancelled'`.
- Foreign keys indexed; every document table has `(status, doc_date)` and `(party_id, doc_date)` indexes where relevant.
- Bilingual text: `name_en` (required) and `name_bn` (nullable).

### 4.2 Core tables (DDL sketch)

```sql
-- Parties: one row per customer/supplier/both
CREATE TABLE parties (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id uuid NOT NULL UNIQUE,
  code varchar(20) NOT NULL UNIQUE,              -- P-00001
  name_en varchar(150) NOT NULL, name_bn varchar(150),
  party_type varchar(10) NOT NULL CHECK (party_type IN ('customer','supplier','both')),
  customer_category varchar(10) CHECK (customer_category IN ('wholesale','retail')),
  phone varchar(15), address text, contact_person varchar(100),
  credit_limit numeric(18,2) NOT NULL DEFAULT 0,
  payment_terms_days int NOT NULL DEFAULT 0,
  is_walk_in boolean NOT NULL DEFAULT false,
  is_active boolean NOT NULL DEFAULT true,
  lock_version int NOT NULL DEFAULT 0, ...audit columns
);
CREATE UNIQUE INDEX parties_phone_active ON parties(phone) WHERE is_active AND phone IS NOT NULL;

-- Chart of accounts
CREATE TABLE accounts (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  code varchar(20) NOT NULL UNIQUE,
  name_en varchar(120) NOT NULL, name_bn varchar(120),
  account_group varchar(20) NOT NULL CHECK (account_group IN ('asset','liability','equity','income','cost_of_sales','expense')),
  parent_id bigint REFERENCES accounts(id),
  system_key varchar(40) UNIQUE,                 -- e.g. AR_CONTROL, FG_STOCK, WIP
  is_control boolean NOT NULL DEFAULT false,     -- no manual journals allowed
  is_active boolean NOT NULL DEFAULT true
);

-- Journal: header per posting, lines are append-only
CREATE TABLE journal_entries (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  entry_date date NOT NULL,
  period_id bigint NOT NULL REFERENCES periods(id),
  source_type varchar(40) NOT NULL,              -- 'sales_invoice', 'grn', ...
  source_id bigint NOT NULL,
  source_version int NOT NULL DEFAULT 1,
  reverses_entry_id bigint REFERENCES journal_entries(id),
  narration text,
  posted_by bigint NOT NULL REFERENCES users(id),
  posted_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ON journal_entries(source_type, source_id);

CREATE TABLE journal_lines (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  journal_entry_id bigint NOT NULL REFERENCES journal_entries(id),
  account_id bigint NOT NULL REFERENCES accounts(id),
  party_id bigint REFERENCES parties(id),        -- set on AR/AP control lines
  employee_id bigint REFERENCES employees(id),   -- set on advance/salary lines
  debit numeric(18,2) NOT NULL DEFAULT 0 CHECK (debit >= 0),
  credit numeric(18,2) NOT NULL DEFAULT 0 CHECK (credit >= 0),
  CHECK (debit = 0 OR credit = 0),
  line_memo varchar(255)
);
CREATE INDEX ON journal_lines(account_id, journal_entry_id);
CREATE INDEX ON journal_lines(party_id) WHERE party_id IS NOT NULL;
-- Balance enforced by a DEFERRABLE constraint trigger: SUM(debit) = SUM(credit) per entry at COMMIT.

-- Stock: every movement is a row; on-hand is the sum
CREATE TABLE stock_movements (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  movement_date date NOT NULL,
  item_id bigint NOT NULL REFERENCES items(id),  -- raw item or variant item
  location_id bigint NOT NULL REFERENCES locations(id),
  qty_in numeric(18,3) NOT NULL DEFAULT 0,
  qty_out numeric(18,3) NOT NULL DEFAULT 0,
  unit_cost numeric(18,4) NOT NULL,
  value numeric(18,2) NOT NULL,                  -- signed: + in, − out
  source_type varchar(40) NOT NULL, source_id bigint NOT NULL, source_line_id bigint,
  reverses_movement_id bigint REFERENCES stock_movements(id),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ON stock_movements(item_id, location_id, movement_date);

-- Cached balance, updated in the same transaction, rebuildable from movements
CREATE TABLE stock_balances (
  item_id bigint REFERENCES items(id), location_id bigint REFERENCES locations(id),
  qty_on_hand numeric(18,3) NOT NULL CHECK (qty_on_hand >= 0),
  avg_cost numeric(18,4) NOT NULL,
  PRIMARY KEY (item_id, location_id)
);

-- Units: one row per physical finished piece
CREATE TABLE units (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  serial varchar(40) NOT NULL UNIQUE,            -- SC-TUR-3S-2612-000101
  variant_id bigint NOT NULL REFERENCES variants(id),
  status varchar(12) NOT NULL CHECK (status IN ('in_stock','in_van','sold','damaged','at_provider')),
  location_id bigint REFERENCES locations(id),
  unit_cost numeric(18,4) NOT NULL,
  produced_by_type varchar(40) NOT NULL, produced_by_id bigint NOT NULL,
  sold_invoice_line_id bigint REFERENCES sales_invoice_lines(id)
);
CREATE TABLE unit_events (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  unit_id bigint NOT NULL REFERENCES units(id),
  from_status varchar(12), to_status varchar(12) NOT NULL,
  source_type varchar(40) NOT NULL, source_id bigint NOT NULL,
  user_id bigint NOT NULL REFERENCES users(id), at timestamptz NOT NULL DEFAULT now()
);

-- Sales invoice with versions
CREATE TABLE sales_invoices (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id uuid NOT NULL UNIQUE,
  doc_no varchar(20) UNIQUE,                     -- null while draft
  doc_date date NOT NULL,
  party_id bigint NOT NULL REFERENCES parties(id),
  channel varchar(10) NOT NULL CHECK (channel IN ('wholesale','retail','van')),
  van_trip_id bigint REFERENCES van_trips(id),
  sales_order_id bigint REFERENCES sales_orders(id),
  status varchar(20) NOT NULL,                   -- draft|pending_approval|confirmed|edit_requested|cancelled
  version int NOT NULL DEFAULT 1,
  subtotal numeric(18,2) NOT NULL, invoice_discount_pct numeric(5,2) NOT NULL DEFAULT 0,
  invoice_discount numeric(18,2) NOT NULL DEFAULT 0, round_off numeric(18,2) NOT NULL DEFAULT 0,
  grand_total numeric(18,2) NOT NULL, paid_total numeric(18,2) NOT NULL DEFAULT 0,
  due_date date, salesman_id bigint REFERENCES users(id),
  lock_version int NOT NULL DEFAULT 0, ...audit columns
);
CREATE TABLE sales_invoice_lines (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  sales_invoice_id bigint NOT NULL REFERENCES sales_invoices(id),
  line_no int NOT NULL,
  variant_id bigint REFERENCES variants(id), set_id bigint REFERENCES product_sets(id),
  qty numeric(18,3) NOT NULL CHECK (qty > 0),
  unit_price numeric(18,2) NOT NULL, price_overridden boolean NOT NULL DEFAULT false,
  line_discount numeric(18,2) NOT NULL DEFAULT 0, discount_by bigint REFERENCES users(id),
  line_total numeric(18,2) NOT NULL,
  unit_cost_at_sale numeric(18,4) NOT NULL,      -- frozen (BR-SAL-02)
  CHECK (num_nonnulls(variant_id, set_id) = 1)
);
CREATE TABLE sales_invoice_line_units (
  line_id bigint REFERENCES sales_invoice_lines(id), unit_id bigint REFERENCES units(id),
  PRIMARY KEY (line_id, unit_id)
);
CREATE TABLE document_versions (                -- invoices and purchase bills
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  document_type varchar(40) NOT NULL, document_id bigint NOT NULL,
  version int NOT NULL, snapshot jsonb NOT NULL,  -- header + lines as they were
  replaced_by_approval_id bigint REFERENCES approval_requests(id),
  UNIQUE (document_type, document_id, version)
);
```

### 4.3 Other tables by module

| Module | Tables |
| --- | --- |
| Core | `companies`, `settings`, `number_series(doc_type, prefix, fiscal_year, next_no)`, `fiscal_years`, `periods(start, end, status open/closed)`, `attachments`, `notifications`, `print_templates` |
| Access | `users`, `roles`, `permissions`, `model_has_roles`, `model_has_permissions`, `role_has_permissions`, `permission_scopes(user_id, permission, scope own/all)`, `user_permission_denials(user_id, permission, denied_by)`, `sessions`, `login_attempts` |
| Audit | `audit_logs`, `approval_requests(action, subject_type, subject_id, payload jsonb, requested_by, decided_by, status, reason)` |
| Party | `party_opening_balances`, `contra_settlements` |
| Catalog | `item_categories`, `items(kind raw/accessory/finished/set, uom, conversion)`, `products`, `attributes`, `attribute_values`, `variants(sku, product_id, item_id, is_custom)`, `variant_attribute_values`, `product_sets`, `product_set_components`, `boms`, `bom_lines`, `prices(variant_id, wholesale, retail, effective_from)`, `price_history`, `custom_size_specs` |
| Inventory | `locations`, `stock_counts`, `stock_count_lines`, `stock_adjustments`, `stock_adjustment_lines` |
| Purchase | `purchase_orders(+_lines)`, `grns(+_lines, +_charges)`, `purchase_bills(+_lines, +_charges)`, `purchase_returns(+_lines)`, `supplier_payments`, `payment_allocations` |
| Production | `material_issues(+_lines)`, `production_entries(+_lines)`, `wastage_entries`, `outsource_sends(+_lines)`, `outsource_receives(+_lines)`, `provider_rates` |
| Sales | `quotations(+_lines)`, `sales_orders(+_lines)`, `delivery_challans(+_lines)`, `sales_returns(+_lines)`, `customer_receipts`, `receipt_allocations`, `whatsapp_shares(token_hash, expires_at, revoked_at)` |
| Van | `vehicles`, `van_trips`, `van_trip_loads`, `van_trip_returns`, `van_trip_cash` |
| Payroll | `employees`, `salary_history`, `festival_bonuses(+_lines)`, `advances`, `advance_instalments`, `payroll_runs`, `payroll_lines(salary + overtime amount + bonus − advance)`, `salary_payments` |
| Accounting | `vouchers`, `bank_reconciliations(+_lines)`, `expense_categories`, `expenses`, `recurring_expenses` |
| Asset | `asset_classes`, `assets`, `depreciation_runs`, `depreciation_lines`, `asset_disposals` |
| Costing | `costing_runs(period_id, status, labour_total, overhead_total, fabric_kg, labour_rate, overhead_rate)`, `costing_lines(run_id, variant_id, qty, fabric_kg, material_cost, labour_cost, overhead_cost, standard_cost, actual_cost)` |
| Transfer | `import_jobs`, `import_errors`, `export_jobs` |

### 4.4 Integrity rules enforced in the database

- `stock_balances.qty_on_hand >= 0` blocks negative stock even if application code is wrong.
- A deferred constraint trigger rejects any `journal_entries` row whose lines do not balance at commit.
- A trigger rejects inserts into `journal_entries` whose `period_id` is closed.
- `UPDATE` and `DELETE` are revoked on `journal_lines`, `stock_movements`, `unit_events` and `audit_logs` for the application role.
- `number_series` rows are read with `SELECT … FOR UPDATE` when assigning numbers, so two users never get the same number.

## 5. Posting engine

Every confirmed document produces a `PostingBatch` (journal lines + stock movements + unit events) that one `PostingService` validates and writes in a single transaction; cancelling or editing writes the exact reverse and, for edits, the new batch.

### 5.1 How a document is confirmed

1. `ConfirmSalesInvoice` action loads the invoice `FOR UPDATE` and checks `lock_version`.
2. Validation: period open, party active, credit limit (or override permission), discount permission, every serial `in_stock` (or `in_van` on a trip).
3. The module's **Poster** class (`SalesInvoicePoster`) builds a `PostingBatch` from the document using the posting rules in SRS section 10.2. Account ids come from `accounts.system_key` (e.g. `AR_CONTROL`, `SALES_WHOLESALE`, `FG_STOCK`, `COGS`), never hard-coded ids.
4. `PostingService::post($batch)` checks: debits = credits; no line on a closed period; no stock balance below zero; then inserts `journal_entries`/`journal_lines`, `stock_movements`, updates `stock_balances` (moving average on receipts), writes `unit_events` and updates `units.status`.
5. `NumberSeries::next('SI')` assigns `doc_no` (row lock), status becomes `confirmed`.
6. `AuditLogger` writes the audit row; the transaction commits. Any exception rolls back everything.
7. After commit, events fire (`InvoiceConfirmed`) for queued work: PDF generation, dashboard cache refresh.

### 5.2 Poster interface

```php
interface Poster {
    /** Build the batch that this document's current version should post. */
    public function build(Postable $document): PostingBatch;
}

final class PostingBatch {
    public array $journalLines = [];   // JournalLineData(accountKey, partyId?, debit, credit, memo)
    public array $stockMoves  = [];    // StockMoveData(itemId, locationId, qtyIn, qtyOut, unitCost?)
    public array $unitChanges = [];    // UnitChangeData(unitId, toStatus, locationId?)
    public function __construct(
        public string $sourceType, public int $sourceId, public int $sourceVersion,
        public CarbonImmutable $date, public string $narration) {}
}
```

An out-movement with no `unitCost` takes the current `avg_cost` (or the unit's own cost when serials are given), so COGS always equals the stock value that left.

### 5.3 Cancel and edit

- **Cancel:** `PostingService::reverse($sourceType, $sourceId)` finds the live journal entry and stock movements for the current version and inserts mirror rows with `reverses_*_id` set, dated per BR-DOC-05. Units go back to their previous status.
- **Approved edit:** snapshot the current version into `document_versions`, reverse the old batch, apply the approved changes, increment `version`, build and post the new batch — all in one transaction. Payment allocations stay; any overpayment becomes an on-account credit.

### 5.4 Party balances and ageing

- Party balance = `SUM(debit − credit)` of `journal_lines` where `party_id = ?` on AR/AP control accounts. A materialised `party_balances` table is refreshed in the same transaction for fast lists.
- Ageing uses `receipt_allocations`/`payment_allocations` against document due dates; unallocated money is matched FIFO at report time (BR-PTY-05).

### 5.5 Period close

`ClosePeriod` runs the checklist (no pending approvals, costing run confirmed, depreciation posted, trial balance balanced), then sets `periods.status = 'closed'`. The DB trigger in 4.4 then blocks any posting into it. Reopening is an approval action (BR-APR-01).

## 6. Inventory, unit barcodes and costing

Raw materials are tracked by quantity at moving-average cost; finished goods are tracked by quantity **and** by serial-numbered units, and the month-end costing run re-values that month's production from standard to actual cost.

### 6.1 Moving average

On every stock receipt into a location: `new_avg = (qty_on_hand × avg_cost + qty_in × unit_cost) ÷ (qty_on_hand + qty_in)`, rounded to 4 decimals, written to `stock_balances` under a row lock (`SELECT … FOR UPDATE` on the balance row). Issues and sales take the current `avg_cost`. Average cost is kept **per item across all locations** (a move between locations does not change cost); `stock_balances` holds it per location row with the same value for simplicity of reads.

### 6.2 Units and serials

- `UnitService::createForProduction(variant, qty, sourceType, sourceId, unitCost)` creates `qty` rows with serials `<SKU>-<YYMM>-<6-digit>` from a per-variant-per-month sequence (`unit_serial_counters` row lock).
- Finished-good quantity in `stock_balances` must always equal the count of units in that location with a matching status; a nightly job checks this and alerts the System Admin on any mismatch.
- Scanning in the UI calls `GET /units/{serial}`; the API returns status and whether it can be added to the current document, so the cashier sees errors instantly (BR-BAR-04). The final check repeats inside the confirm transaction.
- Set sales: the invoice line points to `product_sets`; component units are linked through `sales_invoice_line_units`.

### 6.3 Production costing flow

1. **Material issue** posts raw stock out → WIP at average cost.
2. **Production entry** creates units at **standard cost** = BOM materials at current average + last month's labour and overhead rate per kg × BOM fabric kg. Posts FG in; WIP out (materials); Production cost absorbed (labour + overhead).
3. **Costing run** (queued job, month end):
   - Collect L = production salary + overtime (payroll lines with cost type `production`), O = factory-overhead expenses + machinery depreciation for the period.
   - K = Σ (units produced × BOM fabric kg), outsourced mattresses excluded; custom sizes use their actual kg.
   - Rates r\_L = L ÷ K and r\_O = O ÷ K; actual unit cost per variant = materials + (r\_L + r\_O) × kg.
   - Difference vs standard for each variant is split between units still in stock (revalue `units.unit_cost`, FG stock value) and units already sold (Production cost variance). Invoice line costs stay frozen.
   - Writes `costing_runs` and `costing_lines`; posts one journal entry; can be reversed and re-run until the period closes.
4. The run's rates become next month's standard rates.

The costing run is the only process that updates `units.unit_cost` after creation; it writes a `unit_events` row (`revalued`) for each change so a unit's cost history stays traceable.

### 6.4 Caching

Redis caches read-heavy lists that change rarely; PostgreSQL stays the only source of truth, and every confirm reads prices and stock from the database, never from cache.

&#91;embedded content: cache-aside read · hit and miss paths\]

| Cache key | Holds | TTL | Cleared when |
| --- | --- | --- | --- |
| `products:list:{locale}` | Active variants and sets with names and both prices, for pickers (no stock figures) | 10 min | Any price, product, variant or set change |
| `parties:customers` | Customer picker list | 10 min | A party is created, edited or deactivated |
| `dashboard:owner:{date}` | Owner dashboard figures | 5 min | Any document confirm or cancel (event listener) |
| `perm:{user_id}` | The user's permission list | Until changed | Role or permission change for that user |
| `report:{key}:{hash}` | Heavy report results for closed periods only | 24 h | The period is reopened |

- **Pattern:** cache-aside with `Cache::tags(['products'])->remember($key, $ttl, fn () => …)`; on a miss the API reads PostgreSQL and stores the result.
- **Invalidation:** after the database commit, never before — `DB::afterCommit(fn () => Cache::tags(['products'])->flush())`. Clearing earlier lets a parallel request re-cache the old price between the delete and the commit.
- **Correctness:** confirm actions always re-read prices and stock from PostgreSQL under row locks, so a stale cache can only affect what a picker shows for a few minutes, never what is posted.
- **Live figures:** stock on hand in pickers is fetched separately and not cached.
- **Failure:** if Redis is down, `remember()` falls through to PostgreSQL (store configured with a fallback), so the app slows down but keeps working.

## 7. Authentication, authorisation, approvals and audit

Every request is authenticated by a Sanctum session, authorised by a Policy that checks permission **and** scope, and every state change writes a hash-chained audit row in the same transaction.

### 7.1 Authentication

- Next.js and the API share a parent domain (e.g. `app.example.com` and `api.example.com`); Sanctum stateful domains and `SESSION_DOMAIN=.example.com` are set accordingly.
- Login: `GET /sanctum/csrf-cookie` → `POST /login` (Fortify) → if the user's role requires 2FA, `POST /two-factor-challenge`.
- Password hashing Argon2id; lockout via Fortify rate limiter + `login_attempts` table (5 per 15 min per account; 20/min per IP).
- Sessions in Redis, idle 30 min, absolute 12 h (custom middleware checks `session_started_at`). Admins can end sessions by deleting them from the session store.

### 7.2 Authorisation

- Permission names follow `module.resource.action`, seeded from one PHP file so they are version-controlled. Default role bundles follow PRD section 3.2.
- `permission_scopes` stores `own`/`all` per user+permission; Policies apply it, and list endpoints add `where salesman_id = auth()->id()` for `own` scope through a query scope.
- The System Admin is never restricted: a `Gate::before` hook allows every check for the `system_admin` role, and database triggers refuse to remove a permission from that role or to restrict a System Admin user.
- `user_permission_denials` holds permissions a System Admin switched off for one user (the Owner included). The permission check subtracts them from role and direct permissions, so a denial always wins; the user's cached permissions are cleared when the list changes. Only a System Admin can write this table (enforced by a trigger as well as the API).
- **Field hiding:** API Resources call `$this->whenCan('cost.view', …)` so cost, margin and profit never leave the server for users without that permission. Export jobs use the same Resources.
- An architecture test fails if any controller method lacks `$this->authorize()` or a Policy-backed FormRequest.

### 7.3 Approvals

- `ApprovalService::requestOrApply(action, subject, payload, reason)`: if the user has the matching `*.approve` permission, the action runs immediately and is logged `self_approved`; otherwise an `approval_requests` row is created and the subject's status set (e.g. `edit_requested`).
- `approve()` refuses when `decided_by = requested_by`. Approving replays the stored `payload` through the same Action class, so approved and self-approved paths share code.
- Approvers are notified through the `notifications` table (polled by the UI every 60 s).

### 7.4 Audit log

```sql
CREATE TABLE audit_logs (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  occurred_at timestamptz NOT NULL DEFAULT now(),
  user_id bigint REFERENCES users(id), roles text[],
  ip inet, user_agent varchar(255),
  event varchar(40) NOT NULL,            -- login, confirm, approve, export ...
  module varchar(30) NOT NULL,
  subject_type varchar(40), subject_id bigint, doc_no varchar(20),
  changes jsonb,                         -- {field: [old, new]} changed fields only
  reason text,
  prev_hash char(64) NOT NULL,
  hash char(64) NOT NULL                 -- sha256(prev_hash || canonical_json(row))
);
```

- Writes go through `AuditLogger`, which takes an advisory lock, reads the last `hash`, computes the new one and inserts — inside the business transaction.
- The app DB role has `INSERT, SELECT` only on this table. A nightly job re-computes the chain and alerts on any break.
- Model changes are captured by an Eloquent observer that diffs `getDirty()` against `getOriginal()`; sensitive fields (passwords, 2FA secrets, NID) are masked.

## 8. API design

REST over HTTPS, JSON, versioned under `/api/v1`; resources are addressed by `public_id`, and state changes on documents are explicit action endpoints rather than generic updates.

### 8.1 Conventions

| Topic | Rule |
| --- | --- |
| Ids | `public_id` (UUID) in URLs and payloads; document numbers are display fields |
| Lists | `?page=&per_page=` (max 100), `?sort=-doc_date`, `?filter[party]=…&filter[status]=…&filter[date_from]=…`, `?search=` |
| Response | `{ "data": …, "meta": { "page", "per_page", "total" } }` |
| Errors | RFC 7807 style: `{ "type", "title", "status", "detail", "errors": { field: [msg] }, "code" }`; `code` is a stable key the UI translates (`STOCK_INSUFFICIENT`, `SERIAL_ALREADY_SOLD`, `PERIOD_CLOSED`) |
| Concurrency | Writes send `lock_version`; a stale one returns `409 CONFLICT` |
| Idempotency | Confirm/receipt/payment endpoints accept an `Idempotency-Key` header so a double click never posts twice |
| Money | Strings with 2 decimals in JSON (`"2200.00"`) to avoid float rounding |
| Language | \`Accept-Language: bn |
| Rate limits | 120/min per user; login and export limits per SRS SEC-03 |

### 8.2 Endpoints (main)

| Area | Endpoints |
| --- | --- |
| Auth | `POST /login`, `POST /logout`, `POST /two-factor-challenge`, `GET /me` (user, roles, permissions, language) |
| Users | `GET/POST /users`, `PATCH /users/{id}`, `POST /users/{id}/reset-password`, `GET /users/{id}/sessions`, `DELETE /sessions/{id}`, `GET/POST /roles` |
| Parties | `GET/POST /parties`, `GET/PATCH /parties/{id}`, `GET /parties/{id}/ledger`, `GET /parties/ageing`, `POST /contra-settlements` |
| Catalog | `GET/POST /items`, `/products`, `/products/{id}/variants`, `/sets`, `/variants/{id}/bom`, `GET/POST /prices`, `POST /prices/bulk-update` |
| Units | `GET /units/{serial}` (lookup + sell-ability), `GET /units/{serial}/history`, `POST /labels/print` (returns PDF job) |
| Inventory | `GET /stock`, `GET /stock/{item}/movements`, `POST /stock-adjustments`, `POST /stock-counts`, `POST /stock-counts/{id}/post` |
| Purchase | CRUD for `/purchase-orders`, `/grns`, `/purchase-bills`, `/purchase-returns`, `/supplier-payments`; actions `POST /{doc}/{id}/confirm`, `/cancel` |
| Production | `/material-issues`, `/production-entries` (confirm returns created serials), `/wastage-entries`, `/outsource-sends`, `/outsource-receives` |
| Sales | `/quotations`, `/sales-orders`, `/sales-invoices`, `/delivery-challans`, `/sales-returns`, `/customer-receipts`; actions `confirm`, `cancel`, `request-edit`, `versions`, `pdf`, `whatsapp-share` |
| Van | `/van-trips`, `POST /van-trips/{id}/load`, `/return`, `/close` |
| Payroll | `/employees`, `/festival-bonuses`, `/advances`, `/payroll-runs` (+ `calculate`, `approve`), `/salary-payments`, `GET /payroll-runs/{id}/payslips.pdf` |
| Accounting | `/accounts`, `/vouchers`, `/expenses`, `/bank-reconciliations`, `POST /periods/{id}/close`, `/reopen` |
| Assets | `/assets`, `POST /depreciation-runs`, `/asset-disposals` |
| Costing | `POST /costing-runs` (queued), `GET /costing-runs/{id}`, `POST /costing-runs/{id}/confirm`, `/reverse` |
| Approvals | `GET /approvals?status=pending`, `POST /approvals/{id}/approve`, `/reject` |
| Reports | `GET /reports/{key}` for trial-balance, profit-loss, balance-sheet, gross-profit, product-ranking, demand-trend, expense-analysis, stock, ageing, production |
| Dashboards | `GET /dashboards/owner`, `/admin`, `/salesman` |
| Transfer | `GET /imports/templates/{type}`, `POST /imports/{type}` (upload → validate), `POST /imports/{id}/commit`, `POST /exports` (list key + filters), `GET /exports/{id}/download` |
| Audit | `GET /audit-logs` (System Admin, Owner) |
| Public | `GET /public/invoices/{token}` — signed, expiring WhatsApp link; returns the PDF only |

The product, variant and price endpoints are designed for reuse by the future e-commerce site (Version 3) without change.

## 9. Frontend architecture

The Next.js app is a typed client of the API: it holds no business rules, hides what the user's permissions don't allow, and gets every number from the server.

### 9.1 Structure

```
app/
  [locale]/(auth)/login/
  [locale]/(app)/layout.tsx        sidebar + top bar, loads /me once
  [locale]/(app)/dashboard/
  [locale]/(app)/sales/invoices/[id]/
  [locale]/(app)/sales/new/
  [locale]/(app)/parties/ ... one folder per module
  i/[token]/                       public invoice page (WhatsApp link)
lib/api/        generated OpenAPI client + fetch wrapper (credentials: 'include', CSRF header)
lib/auth/       useMe(), can('sales.discount.apply')
lib/format/     money(), qty(), date() using Intl en-IN / bn-BD
components/     ui (shadcn), DataTable, MoneyInput, ScanInput, DocumentStatusBadge, ApprovalBanner
messages/       en.json, bn.json
```

### 9.2 Patterns

- **Permissions in the UI:** `<Can perm="sales.discount.apply">` wraps controls; menus are built from `/me` permissions. This is convenience only — the API enforces everything.
- **Data:** TanStack Query per resource; mutations invalidate the affected lists (an invoice confirm invalidates stock, party ledger and dashboard queries).
- **Forms:** React Hook Form + Zod; API validation errors map back to fields by name; error `code`s map to translated messages.
- **Scanning:** `ScanInput` listens for keyboard-wedge input (fast keystrokes ending in Enter), calls `GET /units/{serial}`, plays a short sound on error, and keeps focus for the next scan.
- **Money input:** typed as text, parsed with a decimal library, never JavaScript floats for totals; the server recalculates totals anyway.
- **Printing:** the API returns PDFs (A4, 80 mm, labels); the browser opens them for printing. No HTML-to-print in the client, so print output matches everywhere.
- **Mobile:** sales, van trip, unit lookup and approvals screens are designed at 360 px first.
- **Language:** locale in the URL (`/bn/...`, `/en/...`) and saved on the user; Bangla digits optional per user setting.

## 10. Background jobs and integrations

Anything slower than about half a second runs as a queued job on Redis, supervised by Horizon, with progress stored so the UI can show it.

| Job | Queue | Trigger | Notes |
| --- | --- | --- | --- |
| Generate invoice / challan PDF | `pdf` | After confirm; on demand | Cached by document id + version; Bangla font embedded |
| Barcode label PDF | `pdf` | After production entry; reprint | 50 × 25 mm default page size, configurable |
| Payslip batch PDF | `pdf` | After payroll approval | One PDF per run |
| Excel import (validate) | `import` | Upload | Chunked reads of 500 rows; errors to `import_errors`; error file built at the end |
| Excel import (commit) | `import` | User commits | One DB transaction; files over 1,000 rows queued |
| Excel export | `export` | Export over 5,000 rows | Same API Resource classes, so hidden fields stay hidden; file kept 24 h |
| Costing run | `long` | Accounts Manager starts | Idempotent per period; one active run per period |
| Depreciation run | `default` | Monthly, manual start | Needs approval before posting |
| Recurring expense drafts | scheduler | Daily 06:00 | Creates drafts only |
| Future-dated price changes | scheduler | Daily 00:00 Asia/Dhaka | Activates scheduled prices |
| Audit hash-chain check | scheduler | Nightly | Alerts System Admin on a break |
| Units vs stock check | scheduler | Nightly | Alerts on any mismatch |
| WhatsApp Business API send | `notify` | Optional (out of scope for V1) | Placeholder interface only |

**WhatsApp share (in scope):** `POST /sales-invoices/{id}/whatsapp-share` creates a 32-byte random token (only its SHA-256 hash is stored in `whatsapp_shares`) with a 7-day expiry and returns a `wa.me/880…?text=` link. `GET /public/invoices/{token}` streams the PDF; it is rate-limited and logs every view.

## 11. Deployment, operations and testing

One Ubuntu LTS VPS (4 vCPU, 8 GB RAM, 80 GB SSD to start) runs the whole system as Docker Compose services, deployed automatically by GitHub Actions; a staging copy on a smaller VPS is used for client demos and acceptance tests.

### 11.1 Environments

| Environment | Purpose | Data |
| --- | --- | --- |
| Local (Docker Compose / Laravel Sail) | Development | Seeders and factories |
| Staging | Demos, UAT, acceptance tests (SRS 12.1) | Anonymised copy or test data |
| Production | Live use | Real data |

### 11.2 Docker Compose layout

Each part runs in its own container on one private Docker network; containers reach each other by service name, and only nginx is published to the internet.

&#91;embedded content: Docker Compose · 7 containers, 1 private network\]

```yaml
services:
  nginx:    { image: nginx:alpine, ports: ["80:80", "443:443"], depends_on: [web, api] }
  web:      { image: ghcr.io/inovetica/fcm-web:${TAG} }
  api:      { image: ghcr.io/inovetica/fcm-api:${TAG}, env_file: .env, volumes: [storage:/var/www/storage] }
  worker:   { image: ghcr.io/inovetica/fcm-api:${TAG}, command: php artisan horizon, env_file: .env, volumes: [storage:/var/www/storage] }
  scheduler:{ image: ghcr.io/inovetica/fcm-api:${TAG}, command: php artisan schedule:work, env_file: .env }
  postgres: { image: postgres:16, volumes: [pgdata:/var/lib/postgresql/data] }
  redis:    { image: redis:7-alpine, command: redis-server --appendonly yes, volumes: [redisdata:/data] }
volumes: { pgdata: {}, redisdata: {}, storage: {} }
networks: { default: { name: fcm_net } }
```

- **Internal addresses:** Laravel `.env` uses `DB_HOST=postgres`, `REDIS_HOST=redis`; nginx uses `proxy_pass http://web:3000` for `app.<domain>` and `fastcgi_pass api:9000` for `api.<domain>`.
- **Exposure:** only nginx publishes ports 80 and 443; postgres and redis have no `ports` entry, so they cannot be reached from outside the VPS. The host firewall allows 22 (key-only SSH), 80 and 443.
- **Persistence:** database, Redis and file data live in named volumes, so containers can be replaced on every deploy without losing data.
- **One image, three jobs:** `api`, `worker` and `scheduler` run the same Laravel image with different commands.
- **TLS:** certificates from Let's Encrypt, renewed by a certbot container or host cron, mounted read-only into nginx; HSTS, CSP and security headers set in the nginx config.
- **Secrets:** `.env` lives only on the server (and in GitHub Secrets for CI), never in the image or the repository.

### 11.3 Backups and recovery

- `pg_dump` nightly at 02:00 (host cron runs it inside the postgres container) → compressed → encrypted (age or GPG) → kept 30 daily + 12 monthly locally and copied to S3-compatible off-site storage. Uploaded files synced the same way.
- Quarterly restore drill on a fresh VPS (RTO 4 h, RPO 24 h).

### 11.4 Monitoring

- `/health` endpoint (DB, Redis, queue, disk) checked by an external uptime monitor.
- Laravel log + error tracker (e.g. Sentry, self-hosted or free tier); alerts on failed jobs, failed backups, disk over 80%.

### 11.5 CI/CD

A merge to `main` deploys to production automatically through GitHub Actions; a merge to `develop` does the same for staging.

&#91;embedded content: CI/CD · GitHub Actions to the VPS\]

- **Branches:** work on feature branches; pull requests into `develop` (staging) and then `main` (production); reviews required.
- **CI job (GitHub-hosted runner):** Pint + PHPStan (level 6+), Pest tests against a PostgreSQL service container, ESLint + TypeScript check, Vitest, Playwright smoke tests, `composer audit`, `npm audit`. Any failure stops the pipeline; nothing reaches the server.
- **Build job:** builds `fcm-api` and `fcm-web` images, tags them with the git commit SHA, pushes them to GitHub Container Registry.
- **Deploy job:** connects to the VPS over SSH (key stored in GitHub Secrets), then runs `docker compose pull`, `docker compose run --rm api php artisan migrate --force`, `docker compose up -d`, and restarts Horizon so workers load the new code.
- **Health check and rollback:** the job polls `/health` for 60 s; on failure it sets `TAG` back to the previous SHA and runs `docker compose up -d` again. Migrations are written to be backward compatible (add first, remove in a later release) so a rollback never breaks the database.
- **Manual approval:** production deploys can require a click in GitHub (environment protection rule) if the client prefers releases at set times.

### 11.6 Testing strategy

| Level | What | Target |
| --- | --- | --- |
| Unit | Posters, money maths, costing formulas, payroll net pay | Every posting rule in SRS 10.2 has a test |
| Feature (API) | Each endpoint's permission, validation and happy path | Every BR marked M |
| Database | Triggers: unbalanced journal, closed period, negative stock rejected | All rules in 4.4 |
| End-to-end | Playwright flows: sale with scan, approval edit, production + labels, payroll run, costing run | Acceptance tests AT-01 to AT-17 |
| Security | OWASP ZAP baseline scan in CI; external pen test before go-live | ASVS L2 |

## 12. Open decisions and next steps

Three technical choices need a short spike before coding starts; everything else in this document is ready to build from.

| # | Open item | How to settle it |
| --- | --- | --- |
| O1 | Bangla text shaping in PDFs (dompdf may render conjuncts incorrectly) | One-day spike: print a Bangla invoice with dompdf; if it fails, switch to Browsershot (headless Chrome) or mPDF |
| O2 | Domain names and VPS provider | Client confirms; affects Sanctum cookie domain set-up |
| O3 | Source-code ownership terms | Decided in the signed proposal (section 9 there); affects repository hosting and hand-over |

### Next steps

- [x] Detailed ERD with every table and column (from section 4) as a migration-ready schema file
- [x] OpenAPI specification for Phase 1 endpoints
- [x] Seed data: chart of accounts, permissions and roles, number series, locations
- [x] Phase 1 sprint plan

All four are done on the `design` branch of the repository (one commit each): `database/schema/fcm_schema.sql` with `docs/design/erd.md`, `docs/api/openapi.yaml`, `database/seeds/fcm_seed.sql`, and `docs/planning/phase1-sprint-plan.md`.
