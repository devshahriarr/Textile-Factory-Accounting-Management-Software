# FCM — Phase 1 sprint plan

Plan for building Version 1 (milestones 1a, 1b and 1c) from the design in this repository:
`database/schema/fcm_schema.sql`, `database/seeds/fcm_seed.sql`, `docs/api/openapi.yaml` and the System Design document.

## Assumptions

- **Team**: one full-stack lead (backend + architecture), one frontend developer, part-time QA. If the team is smaller, stretch each sprint rather than cutting the testing work.
- **Sprints**: two weeks. Week 1 is the first week after the contract is signed and the 40% advance is received.
- **Done means**: merged to `main` through a pull request, CI green (lint, static analysis, tests), migrated and running on staging, English and Bangla labels present, and demoed to the client.
- **Client availability**: one 30-minute demo at the end of each sprint and one contact person who answers questions within two working days.

## Timeline at a glance

| Sprint | Weeks | Milestone | Theme | Client demo |
| --- | --- | --- | --- | --- |
| 0 | 1–2 | Setup | Repo, CI/CD, servers, migrations, seed | Login page on staging |
| 1 | 3–4 | 1a | Auth, users, roles, audit, approvals shell | Users and roles in action |
| 2 | 5–6 | 1a | Parties, chart of accounts, catalog, prices | Customers, suppliers, products with variants and sets |
| 3 | 7–8 | 1a | Inventory, barcodes, purchase (PO → GRN → bill → payment) | Buy fabric, print labels |
| 4 | 9–10 | 1a | Sales invoice, returns, receipts, WhatsApp, PDFs | Full sale from scan to WhatsApp |
| 5 | 11–12 | 1a | Excel import/export, dashboards, 1a hardening | **1a sign-off**; opening balances imported |
| 6 | 13–14 | 1b | Production, wastage, outsourced mattresses | Fabric to finished sofa cover |
| 7 | 15–16 | 1b | Payroll: monthly salary paid, advances, bonuses | Salary sheet and payslips |
| 8 | 17–18 | 1b | Van sales, expenses, fixed assets, depreciation | Van trip, depreciation run · **≈70% → second payment** |
| 9 | 19–20 | 1c | Monthly costing, period close, vouchers, bank reconciliation | Cost per product for a month |
| 10 | 21–22 | 1c | Financial and business reports | Trial balance, P&L, balance sheet |
| 11 | 23–24 | Beta | UAT, data migration rehearsal, performance, security | **Beta launch → final payment**; 1-month support starts |

About 24 weeks (six months) in total. The 70% point is the end of sprint 8 (milestones 1a and 1b done).

## Sprint 0 — Foundation (weeks 1–2)

Goal: every later sprint can ship to staging on day one.

- Laravel 12 API skeleton as a modular monolith (`app/Modules/<Module>`), Next.js 15 app with next-intl (`en`, `bn`) and shadcn/ui.
- Docker Compose (nginx, web, api, worker, scheduler, postgres, redis) for local and server.
- GitHub Actions: lint, PHPStan, Pest, ESLint, type-check, build images to GHCR, deploy to staging over SSH with health check and rollback.
- Laravel migrations translated from `fcm_schema.sql`; a CI job loads both and diffs the catalogs so they cannot drift.
- Seeder that runs `database/seeds/fcm_seed.sql`; `php artisan fcm:create-admin`.
- Shared building blocks: RFC 7807 error handler with stable codes, `Idempotency-Key` middleware, `lock_version` checks, money-as-string casting, number series service, Excel export base class.
- Staging VPS, daily backups with a tested restore.

Exit: `main` deploys automatically; an empty app with login screen runs on staging.

## Sprint 1 — Access, audit, approvals (weeks 3–4)

API tags: Auth, Users & roles, Approvals, Audit.

- Sanctum cookie login, Fortify 2FA for admin roles, lockout after 5 failures, idle and absolute session timeouts, session list and revoke.
- Users, roles, permission matrix screen, per-user scope (`own` / `all`), role IP allow-list.
- System Admin (technical lead) always has full access and alone can change roles or switch off permissions for any other user, Owner included; enforced in the API and the database.
- Hash-chained audit log written by a model observer; audit search screen.
- Approval engine: request, approve, reject, self-approval for holders of the approve permission; approval inbox.
- App shell: navigation by permission, language switch, Bangla number and date formatting.

Exit: acceptance tests for login, lockout, role change and maker–checker pass.

## Sprint 2 — Masters (weeks 5–6)

API tags: Parties, Accounts, Catalog.

- Customers and suppliers with category, credit limit, opening balance and ledger view.
- Chart of accounts tree (system accounts locked).
- Items (fabric in kg, accessories, packaging), products with fabric × size × colour variants, sets (3/1/1, 2/1/1, 3/2/2), BOMs.
- Wholesale and retail prices with history; `/catalog/sellables` with Redis cache and invalidation after commit.
- Bulk price update.

Exit: the client's sample product list is entered and priced on staging.

## Sprint 3 — Inventory and purchase (weeks 7–8)

API tags: Inventory, Units, Purchase.

- PostingService (the only writer of journal entries) and stock movement service with moving weighted average cost; property tests that every posting balances.
- Purchase order → GRN (stock in, GRN clearing) → bill (AP, price variance) → supplier payment; purchase returns; bill edit through approval.
- Transport and loading costs on the GRN or the bill, paid in cash or owed to a transporter, spread over the lines by kg and added to stock cost (landed cost).
- Unit serials `<SKU>-<YYMM>-<6 digits>`, label printing (50×25 mm), unit lookup and history.
- Stock view by location, stock adjustments with the 5,000 BDT approval limit, stock counts.

Exit: a fabric purchase posts the right journal and stock; labels scan back to the right unit.

## Sprint 4 — Sales (weeks 9–10)

API tags: Sales, Public.

- Invoice screen built for speed: barcode scan, set expansion, discount, credit-limit check with override permission, walk-in customer.
- Confirm posts revenue by channel, COGS, AR and unit events in one transaction.
- Invoice edit request with versions and approval; cancel with reversal.
- Quotation, sales order, delivery challan; sales returns (restock or damaged, refund or credit); customer receipts with allocation.
- PDFs (A4 and 80 mm thermal, English/Bangla) in the queue; WhatsApp share link valid 7 days; public invoice page.
- Owner alert when a discount passes 10%.

Exit: SRS sales acceptance tests pass end to end on staging.

## Sprint 5 — Import, dashboards, 1a hardening (weeks 11–12)

API tags: Transfer, Dashboards.

- Excel templates and import with row-level validation report for parties, items, products, prices and opening balances (stock and party balances post against opening balance equity).
- Export on every list.
- Owner dashboard (sales today, receivables, stock value, alerts) and salesman dashboard (own sales).
- Load test of invoice confirm and sellables search; fix slow queries.
- Rehearse the client's opening-balance import from their Excel sheets.

Exit: **milestone 1a signed off by the client.** The client may start using sales and purchase in parallel with their old method.

## Sprint 6 — Production (weeks 13–14)

- Material issue to the production floor (WIP), production entry against BOM, finished-goods receipt with serials, wastage.
- Outsourced mattresses: send to provider, receive back, 100 BDT labour per unit posted to the provider.
- Production reports by day, product and fabric kg.

## Sprint 7 — Payroll (weeks 15–16)

- Employees and monthly salary with history. No attendance, leave or late records in Version 1.
- Salary advances with recovery, festival bonuses.
- Monthly salary sheet: salary filled from the employee record, overtime and bonus typed as amounts, advance recovery; no absence or late deductions.
- Approval, cash payment, payslips (Bangla and English), salary paid report by employee and month.

## Sprint 8 — Van sales, expenses, assets (weeks 17–18)

- Van trip: open, load from MAIN, sell from the vehicle location, return, close with cash reconciliation.
- Expenses by category with cost class.
- Fixed asset register, monthly depreciation run with approval, disposal with gain or loss.

Exit: **milestones 1a and 1b complete — the ≈70% point for the second payment.**

## Sprint 9 — Costing and accounting close (weeks 19–20)

- Monthly costing: labour and overhead rates per fabric kg (r_L = L/K, r_O = O/K), cost per product, variance posting, confirm.
- Journal, contra and cash vouchers; bank reconciliation.
- Period close and reopen with permission; year-end closing to retained earnings.

## Sprint 10 — Reports (weeks 21–22)

- Trial balance, profit and loss, balance sheet, cash flow, general ledger.
- Product profitability, demand by product and customer, stock valuation, ageing, salesman performance.
- Every report exports to Excel and PDF.

## Sprint 11 — UAT and beta launch (weeks 23–24)

- Client user acceptance testing against the SRS acceptance tests; fix list triaged daily.
- Final data migration rehearsal, then the real cut-over.
- Security pass: dependency audit, permission tests for every endpoint, rate limits, backup restore drill.
- Production VPS, monitoring and alerting, user training in Bangla (one session per role).

Exit: **beta launch** — final payment due and the one-month support period begins.

## Risks and how the plan handles them

| Risk | Effect | Response |
| --- | --- | --- |
| Opening balances in the client's Excel are incomplete | Wrong starting stock and receivables | Import rehearsal in sprint 5, a second in sprint 11; client signs off the imported totals |
| Costing rules differ from how the owner thinks about cost | Disputed profit figures | Show a worked costing example on real data in sprint 6, before building sprint 9 |
| Barcode printer or scanner model unknown | Labels or scanning fail on site | Get the hardware model in sprint 0; test with the real device in sprint 3 |
| Scope added mid-project | Delay to beta | New requests go to a change list priced separately, as the proposal states |
| Depreciation rates unconfirmed (`CONFIRM` in the seed) | Wrong asset values | Confirm with the client's accountant before sprint 8 |
