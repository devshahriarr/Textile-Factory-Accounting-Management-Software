# FCM — Engineering Standards

How FCM is built: the architecture patterns, the principles behind them, the coding standards for each part of the stack, and the security practices every change must follow. It applies to everyone who writes code for FCM, people and AI assistants alike.

Rules use three words:

- **Must**: required. A pull request that breaks it is not merged.
- **Should**: the default. A pull request that departs from it says why.
- **May**: allowed when it helps.

Related documents: System Design (`docs/design/`), SRS (`docs/SRS/`), API spec (`docs/api/openapi.yaml`), database (`database/README.md`), sprint plan (`docs/planning/phase1-sprint-plan.md`).

---

## 1. Architecture and patterns

### 1.1 Overall shape

| Layer | Choice | Why |
| --- | --- | --- |
| Backend | Laravel 12, API only, **modular monolith** | One deployable app with clear inner boundaries, so one small team can run it while it can still grow into an ERP |
| Frontend | Next.js 15 (App Router), React, TypeScript | Fast screens, server rendering where useful, one language for UI logic |
| Database | PostgreSQL 16 | Strong constraints, triggers, transactions, JSONB |
| Cache and queues | Redis + Laravel Horizon | Cache-aside reads, background jobs (PDF, Excel, WhatsApp links) |
| Deployment | Docker Compose on a VPS, GitHub Actions CI/CD | Same containers locally, in CI and in production |

### 1.2 Backend module layout

Each business area is a module under `app/Modules/<Module>`: Access, Core, Party, Accounting, Catalog, Inventory, Purchase, Production, Sales, Van, Payroll, Asset, Costing, Transfer, Report.

```
app/Modules/Sales/
  Models/              Eloquent models, relations, casts, scopes
  Enums/               PHP enums for statuses and kinds (InvoiceStatus, Channel)
  Data/                Readonly data objects passed between layers
  Http/Controllers/    Thin: authorise → validate → call action → return resource
  Http/Requests/       FormRequest validation (whitelist of fields)
  Http/Resources/      JSON shape; hides cost fields without cost.view
  Actions/             One class per use case: ConfirmInvoice, RequestInvoiceEdit
  Services/            The module's public API used by other modules
  Policies/            Authorisation, including own/all scope
  Events/ Listeners/   Domain events and their handlers
  Jobs/                Queued work (PDF, export)
  Database/            Migrations, factories, seeders
  routes.php
  Tests/
```

### 1.3 Patterns we use

| Pattern | Where | Rule |
| --- | --- | --- |
| **Action (use case) class** | Every write operation | One public `handle()` method, one transaction. Controllers, jobs and commands all call the same action, so the rule lives in one place. |
| **Service (module facade)** | Calls between modules | A module only talks to another through that module's `Services/` class or its events. It **must not** query or write another module's tables directly. Reports are the exception: they may read across modules, never write. |
| **Single posting service** | Accounting | `Accounting\Services\PostingService` is the **only** code that writes `journal_entries` and `journal_lines`. `Inventory\Services\StockService` is the only writer of `stock_movements` and `stock_balances`. |
| **Domain events** | Side effects | `InvoiceConfirmed`, `GrnConfirmed` and similar. Listeners that touch the cache, notifications or queues run **after commit** (`ShouldHandleEventsAfterCommit`). |
| **Value objects** | Money, quantities | `Money` (brick/money) and `Quantity` (brick/math). Never PHP `float` for money or kg. |
| **Enums** | Every status and kind | Backed PHP enums that mirror the database CHECK lists. No magic strings in code. |
| **Policy** | Every model an endpoint touches | Permission check + own/all scope + per-user denials. |
| **Query object** | Reports and complex lists | A class per report (`TrialBalanceQuery`) that returns plain data. Keeps controllers and models small. |
| **Job** | Anything slower than ~1 second | PDF, Excel import/export, WhatsApp link creation, month-end runs. The API returns `202 Accepted` with a job id. |
| **Cache-aside** | Read-heavy, rarely changed lists | Products picker, dashboard tiles. Invalidate after commit. A confirm **must** read prices and stock from the database, never from cache. |
| **Optimistic locking** | Every editable record | `lock_version` sent by the client; mismatch returns `409 Conflict`. |
| **Idempotency key** | Every POST that creates money or stock records | `Idempotency-Key` header; a repeat returns the first result. |
| **Append-only ledger** | Journal, stock movements, unit events, audit log | Never update or delete. Corrections are reversing entries. The database enforces this. |

Patterns we **do not** use:

- A generic repository layer over Eloquent.
- Microservices.
- CQRS or event sourcing.

Each would add cost without solving a problem FCM has.

### 1.4 Frontend layout

```
web/src/
  app/[locale]/(app)/sales/invoices/...   Routes (App Router), one folder per screen
  features/sales/                          Feature code: components, hooks, api, schemas
  components/ui/                           shadcn/ui primitives (do not edit by hand)
  components/                              Shared app components (DataTable, MoneyInput)
  lib/                                     api client, formatters (money, dates, Bangla digits)
  messages/en.json, messages/bn.json       All user-facing text
```

- **Server data** comes only through TanStack Query hooks in `features/<x>/api.ts`. No `fetch` inside components.
- **Forms** use React Hook Form + Zod. The Zod schema mirrors the OpenAPI request schema.
- **UI state** stays local (`useState`), or in the URL for filters and paging. No global store unless two distant screens share it.
- **Permission-aware UI**: hide what the user cannot do, using the permission list from `/auth/me`. The API still checks every request, because hiding a button is not security.

---

## 2. Principles

1. **The database is the last line of defence.** Rules that must never break are enforced by constraints and triggers as well as by code: balanced journals, closed periods, no negative stock, append-only tables, System Admin cannot be restricted.
2. **Money is exact.** Decimals in the database (`numeric`), `brick/money` in PHP, strings in JSON (`"2500.00"`), never floats. Rounding happens once, at the documented step.
3. **Nothing financial is deleted.** Cancel and reverse; keep history (`document_versions`, `audit_logs`).
4. **One way to do each thing.** One action per use case, one posting service, one formatter for money. Duplicate logic is a bug waiting to happen.
5. **Explicit over clever.** Plain code a new developer understands on first read beats short code. Name things for what they mean in the business (`confirmInvoice`, not `process`).
6. **SOLID, pragmatically.** Single responsibility for actions and services. Depend on interfaces only where we actually swap implementations (PDF renderer, SMS or WhatsApp provider, storage).
7. **KISS and YAGNI.** Build what Version 1 needs. Leave a clear seam for later (VAT, e-commerce) instead of building it now.
8. **DRY, with the rule of three.** Extract shared code the third time it appears, not the first.
9. **Fail fast and loudly.** Validate at the edge, throw domain exceptions with stable error codes, never swallow exceptions.
10. **Bilingual from day one.** Every user-facing string goes through translation files (en, bn). No hard-coded text in components or API messages.
11. **Time.** Store `timestamptz` in UTC; show in Asia/Dhaka. Business dates (`doc_date`) are plain `date` in local time.
12. **Small, reviewable changes.** A pull request does one thing and can be reviewed in under 30 minutes.

---

## 3. Coding standards

### 3.1 PHP / Laravel

- **Must:**
  - Follow PSR-12, enforced by **Laravel Pint** (`pint.json` in the repo).
  - Pass **PHPStan with Larastan at level 8**. New code adds no baseline entries.
  - Start every file with `declare(strict_types=1);`.
  - Type every parameter, return value and property. `mixed` only with a comment saying why.
  - Keep controllers to authorise → validate → call action → return resource. No business logic, no queries beyond loading the route model.
  - Validate with FormRequests: list allowed fields explicitly and read input with `$request->validated()`. Never call `$request->all()` in a write.
  - Use `$fillable` on models, never `$guarded = []`.
  - Run every multi-table write inside `DB::transaction()` in the action.
  - Load relations in lists with `with()`. The test suite enables `Model::preventLazyLoading()` to catch N+1 queries.
- **Should:**
  - Make classes `final` unless designed for extension.
  - Use `readonly` properties and constructor promotion.
  - Keep methods under ~30 lines and classes under ~300 lines; split when larger.
- **Naming:**
  - Classes: `PascalCase`.
  - Methods and variables: `camelCase`.
  - Config keys and database columns: `snake_case`.
  - Actions are verb + noun (`ConfirmInvoice`).
  - Events are past tense (`InvoiceConfirmed`).
  - Jobs are verb + noun + `Job` (`RenderInvoicePdfJob`).
- **Errors:** throw domain exceptions (`CreditLimitExceeded`) that map to RFC 7807 responses with a stable `code` (e.g. `CREDIT_LIMIT_EXCEEDED`). Messages come from translation files.

### 3.2 TypeScript / React / Next.js

- **Must:**
  - Set `"strict": true` in tsconfig. No `any`; use `unknown` and narrow it.
  - Pass ESLint (next/core-web-vitals + typescript-eslint) and Prettier. CI fails on warnings.
  - Write function components with hooks only. No class components.
  - Never use `dangerouslySetInnerHTML`.
  - Format money and quantities only through `lib/format` (handles Bangla digits and BDT).
- **Naming:**
  - Components: `PascalCase`, in `kebab-case.tsx` files.
  - Hooks: `useSomething`.
  - Constants: `UPPER_SNAKE_CASE`.
  - Types and interfaces: `PascalCase`, no `I` prefix.
- **Should:**
  - Keep components under ~200 lines.
  - Keep data fetching in hooks and markup in components.
  - Make every screen work with the keyboard only, for fast data entry: Enter moves to the next field, and the barcode scanner works as keyboard input.
- **API types** are generated from `openapi.yaml` (`openapi-typescript`). Do not hand-write response types.

### 3.3 Database and migrations

- **Tables:**
  - Names are `snake_case` and plural (`sales_invoices`).
  - Line tables are `<parent>_lines`.
  - Pivot tables use both names (`purchase_bill_grns`).
- **Columns:**
  - Every table has an `id` (identity) primary key.
  - Externally visible records also get a `public_id uuid`.
  - Foreign keys are `<singular>_id`.
  - Booleans start with `is_` or `has_`.
  - Dates are `*_date`; timestamps are `*_at`.
- **Types:**
  - Use the domains `money_bdt`, `qty`, `unit_cost` and `rate` for amounts.
  - Statuses are `varchar` with a CHECK list, mirrored by a PHP enum.
- **Must:**
  - Index every foreign key.
  - Check every new rule in the CHECK constraint, not only in code.
  - Never edit a migration that has been merged to `main`; write a new one.
  - Keep migrations and `database/schema/fcm_schema.sql` in step. CI loads both and fails if they differ.
  - Regenerate `erd.md` and `fcm_schema.dbml` with the tools after a schema change.
- **Should:** make migrations reversible (`down()`), except for data migrations, which are documented as one-way.
- **Never** use raw SQL built by string concatenation. Use the query builder, or `DB::select()` with bindings.

### 3.4 API

- Follow `docs/api/openapi.yaml`. A pull request that changes an endpoint **must** update the spec in the same pull request.
- **Paths:**
  - Resources are plural, kebab-case nouns (`/sales-invoices`).
  - Actions are sub-resources (`POST /sales-invoices/{id}/confirm`).
  - IDs in URLs are `public_id` UUIDs, never numeric ids.
- **Formats:**
  - Money and quantities are strings.
  - Dates are `YYYY-MM-DD`; timestamps are ISO 8601 with offset.
  - Lists are paginated (`page`, `per_page` ≤ 100) and return `meta` and `links`.
- **Errors** are RFC 7807 `application/problem+json` with `code`, `title`, `detail` and, for validation, `errors` by field.
- **Every protected operation** declares `x-permission`. A test checks that each route enforces it.

### 3.5 Git and pull requests

- `main` is protected: no direct pushes, no force pushes. Every change goes through a pull request.
- **Branch names:** `feature/sales-invoice-confirm`, `fix/negative-stock-check`, `docs/engineering-standards`, `chore/upgrade-laravel`.
- **Commit messages** follow Conventional Commits:
  - `feat(sales): confirm invoice posts journal`
  - `fix(inventory): block negative stock on adjustment`
  - `docs: engineering standards`
  - Types: `feat`, `fix`, `docs`, `refactor`, `test`, `chore`, `perf`, `security`.
- **A pull request must:**
  - Pass CI (lint, static analysis, tests, schema diff, OpenAPI validation).
  - Say what changed and why, and how it was tested.
  - Link to the SRS requirement or sprint item.
- **Merge** with a merge commit (keeps history). Delete the branch after merging.
- **Line endings** are LF for all text files (`.gitattributes`). Editors follow `.editorconfig`.

### 3.6 Testing

- **Backend:**
  - Use **Pest**.
  - Every action has feature tests for the happy path, each business rule, and the permission check.
  - Use factories for test data, never production data.
- **Must always be tested:**
  - Every posting produces a balanced journal with the expected accounts.
  - Stock and unit counts match after each document type.
  - Each endpoint refuses a user without its permission, and a Salesman cannot see another salesman's records.
  - The SRS acceptance tests (AT-01…) run as automated tests before beta.
- **Database rules:** `database/tests/*.sh` run in CI against a fresh PostgreSQL.
- **Frontend:**
  - **Vitest** for hooks and formatters.
  - **Playwright** end-to-end tests for the critical flows: login, create and confirm invoice, GRN, payroll sheet.
- **Coverage targets:** ≥ 80% lines for Actions and Services, and 100% of posting rules. Coverage is a guide; untested rules are what matter.

### 3.7 Documentation

- Update PRD/SRS first when a requirement changes, then the code.
- Record a significant technical decision as a short ADR in `docs/adr/NNNN-title.md`: context, decision, consequences.
- Public classes and non-obvious methods get a one-line docblock saying **why**, not what.

---

## 4. Security practices

Baseline: **OWASP ASVS Level 2** and the **OWASP Top 10**. FCM holds a company's money records, so every item below is a **must** unless marked otherwise.

### 4.1 Authentication and sessions

- Passwords:
  - At least 10 characters.
  - Checked against a common-password list.
  - Hashed with **Argon2id**.
  - Never logged, never emailed.
- **2FA (TOTP)** is mandatory for System Admin, Owner and Accounts roles, with 10 single-use recovery codes.
- **Lockout:** 5 failed attempts in 15 minutes locks the account for 15 minutes and notifies Owner and System Admin. Login responses never say whether the username exists.
- **Sanctum SPA cookie sessions:**
  - Cookie flags: `Secure`, `HttpOnly`, `SameSite=Lax`.
  - Idle timeout 30 minutes; absolute timeout 12 hours.
  - The session id is regenerated on login and on privilege change.
- **Resets:** a password reset by an admin forces a change at the next sign-in and ends all the user's sessions.

### 4.2 Authorisation

- **Deny by default.** Every route sits behind `auth` and a Policy or `can:` check. A route without one fails the test suite.
- **Permission checks** run on the server for every request, whatever the UI shows.
- **Effective permissions** = role permissions + direct permissions − `user_permission_denials`.
  - A **System Admin** always passes (`Gate::before`) and cannot be restricted; this is enforced in the database too.
  - Only a System Admin can change roles or denials.
- **Own scope** (e.g. Salesman) is applied in the query (`where salesman_id = …`), not by filtering after loading.
- **Hidden fields:** cost, margin and profit are removed from responses for users without `cost.view`. This applies to exports as well.
- **Maker–checker:** a user can never approve their own request. Approval rules are enforced in the action and by a database CHECK.
- **No mass assignment of ownership fields:** `created_by`, `salesman_id`, `status` and `confirmed_by` are set by the server, never taken from input.

### 4.3 Input, output and injection

- **SQL injection:**
  - Only Eloquent or the query builder with bindings.
  - Sort and filter columns are taken from an allow-list, never straight from the request.
- **XSS:**
  - React escapes output; no `dangerouslySetInnerHTML`.
  - A strict **Content-Security-Policy** (no inline scripts, `frame-ancestors 'none'`).
  - Blade PDFs use `{{ }}` escaping only.
- **CSRF:** Sanctum's CSRF cookie on every state-changing request. **CORS** allows only the FCM web origin.
- **Validation:** every input goes through a FormRequest with types, lengths, ranges and allowed values. Phone numbers must match `^01[3-9]\d{8}$`.
- **Excel import:**
  - Size limit 10 MB.
  - Only `.xlsx` and `.csv`, checked by MIME type and by content.
  - Parsed in a queued job with row limits.
  - Formulas are read as values.
- **Excel export:** cells that start with `=`, `+`, `-` or `@` are prefixed with `'` to block formula (CSV) injection.
- **File uploads:**
  - Stored outside the web root.
  - Given random names and served through a signed, permission-checked route.
  - Images re-encoded.
  - Max size enforced.
- **Errors:** responses never include stack traces, SQL or file paths. `APP_DEBUG=false` everywhere except local.

### 4.4 Data protection

- **In transit:**
  - HTTPS only (TLS 1.2+), with HSTS.
  - HTTP redirects to HTTPS.
  - The database and Redis are reachable only on the private Docker network.
- **At rest:**
  - Employee phone and NID are stored with Laravel encrypted casts.
  - Backups are encrypted before leaving the server.
- **Public invoice links:**
  - The token is random (≥ 32 bytes); only its hash is stored.
  - Links expire after 7 days and can be revoked.
  - Pages are `noindex`, show only that invoice, and are rate-limited.
- **Logs** must not contain passwords, tokens, 2FA secrets, full NID numbers or session ids.
- **Retention:** financial records are kept permanently; login attempts for 1 year; export files expire after 24 hours.

### 4.5 Secrets and configuration

- `.env` files, keys and certificates are **never committed**. `.env.example` lists the variable names with no values.
- Production secrets live only on the server and in GitHub Actions Secrets. Rotate them when a person with access leaves.
- `APP_KEY` is backed up separately and securely, because without it encrypted fields cannot be read.
- CI runs a secret scan (gitleaks) on every pull request.

### 4.6 Database security

- The app connects as the **`fcm_app`** role:
  - No DDL.
  - No `UPDATE`, `DELETE` or `TRUNCATE` on append-only tables.
  - Migrations run as a separate migration role.
- **Audit:** the hash-chained `audit_logs` records logins, every create, update, confirm, cancel, approval, permission change and export. A nightly job verifies the chain and alerts the System Admin.

### 4.7 Abuse protection

- **Rate limits:**
  - Login: 5 per minute per IP and per username.
  - API: 120 per minute per user.
  - Public invoice links: 30 per minute per IP.
  - Exports: 10 per hour per user.
- **Optional IP allow-list** per role (e.g. Accounts only from the office).

### 4.8 Dependencies and supply chain

- Lock files are committed (`composer.lock`, `package-lock.json`).
- CI runs `composer audit` and `npm audit --audit-level=high`. Dependabot opens weekly update pull requests.
- Docker images are pinned to a version tag, rebuilt weekly for security patches, and run as a non-root user.

### 4.9 Server and operations

- **VPS:**
  - SSH with keys only; no root login, no passwords.
  - Firewall allows ports 22, 80 and 443.
  - Automatic security updates.
  - fail2ban on SSH.
- **Containers:** only nginx is published; every other container stays on the private network.
- **Security headers:** `Strict-Transport-Security`, `Content-Security-Policy`, `X-Content-Type-Options: nosniff`, `Referrer-Policy: same-origin`, `Permissions-Policy` (camera allowed only for the barcode screen if used).
- **Backups:**
  - Daily encrypted database backups kept 30 days, monthly backups kept 12 months, stored off the server.
  - **A restore is tested every month.**
- **Monitoring:**
  - Health check endpoint.
  - Uptime monitor.
  - Alerts to the System Admin on failed backups, queue failures, audit-chain breaks and repeated lockouts.
- **Incidents:** suspected breach → revoke sessions and rotate secrets → read the audit log → inform the Owner → write a short incident note in `docs/incidents/`.

---

## 5. Code review checklist

Reviewers tick these on every pull request:

- [ ] Does one thing; the description says what and why.
- [ ] Business rules in an Action; controller is thin.
- [ ] Multi-table writes inside one transaction; side effects after commit.
- [ ] Money and quantities exact (no floats); amounts in JSON as strings.
- [ ] Permission check on every new endpoint, plus a test that a user without it gets 403.
- [ ] No raw SQL built from strings; sort and filter fields allow-listed.
- [ ] No secrets, personal data or debug output in code or logs.
- [ ] User-facing text in both `en` and `bn`.
- [ ] Migration added (not edited), schema file, ERD and DBML updated.
- [ ] OpenAPI spec updated if an endpoint changed.
- [ ] Tests added; CI green.

## 6. Definition of Done

A change is done when:

- It is merged to `main` through a reviewed pull request with CI green.
- It is deployed to staging and migrated there.
- English and Bangla labels are present.
- The related documents are updated.
- It has been demoed or checked against its SRS requirement.

## 7. Tooling summary

| Purpose | Tool | Runs |
| --- | --- | --- |
| PHP style | Laravel Pint | pre-commit, CI |
| PHP static analysis | PHPStan + Larastan, level 8 | CI |
| PHP tests | Pest | CI |
| TS lint and style | ESLint, Prettier | pre-commit, CI |
| TS types from API | openapi-typescript | on spec change |
| Frontend tests | Vitest, Playwright | CI |
| Schema checks | `database/tests/*.sh`, schema diff | CI |
| API spec check | openapi-spec-validator | CI |
| Security | composer audit, npm audit, gitleaks, Dependabot | CI, weekly |
| Formatting basics | `.editorconfig`, `.gitattributes` | editor, git |
