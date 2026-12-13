# FCM — Software Requirements Specification

> Markdown copy of the Claude Doc, kept for AI coding tools and code review. Diagrams are left out (marked "embedded content"); the .docx/.pdf beside this file is the formatted version. When the doc changes, re-export both.

Factory accounting & management system · Version 1 · Dec 12, 2026 · @Shahriar Hossain

## 1. Introduction

This SRS turns the approved FCM PRD v1.0 into testable requirements for Version 1. Developers build from it, testers write test cases from it, and the owner signs it off as the definition of "done".

### 1.1 Scope

Version 1 covers PRD milestones 1a, 1b and 1c: access control, audit log, parties, items and prices, unit barcodes, purchases, inventory, simplified production and outsourcing, sales and van sales, payroll, accounting, expenses, fixed assets, product costing, reports, dashboards and Excel import/export. ERP depth (Version 2) and e-commerce (Version 3) are out of scope, but nothing here may block them.

### 1.2 Conventions

- **FR-xxx** — functional requirement carried over from the PRD; the same ID means the same requirement.
- **BR-xxx** — business rule added by this SRS; it refines one or more FRs.
- **UC-xx** — use case.
- **shall** = mandatory; **should** = expected unless agreed otherwise; **may** = optional.
- Priority follows the PRD: M (must), S (should), C (could).
- Money is BDT with 2 decimals; quantities have 3 decimals (kg) or are whole numbers (pieces).

### 1.3 References

- [FCM — Product Requirements Document v1.0](https://claude.ai/artifact/EaZpYaRoRUXHaGwgJNEm5v)
- Bangladesh Labour Act 2006 (overtime and festival bonus practice)
- OWASP ASVS 4.0, Level 2 (security verification)

### 1.4 Definitions

Terms such as BOM, GRN, WIP, challan, set, contra settlement and maker–checker are defined in PRD section 11.4. Added here:

| Term | Meaning |
| --- | --- |
| Document | Any business record that can be numbered, confirmed and posted: invoice, bill, GRN, voucher, payroll run |
| Posting | Writing the ledger entries and stock movements a confirmed document causes |
| Unit | One physical finished item carrying its own serial barcode |
| Costing run | Month-end job that calculates actual cost per unit produced |
| Period | A calendar month inside the July–June fiscal year |

## 2. Overall description

FCM is a single-company web application: a Next.js frontend talks only to a Laravel API, which owns all business rules and the PostgreSQL database.

### 2.1 System context

&#91;embedded content: system context · users, app, API, data and outside services\]

The browser app only displays and collects data; every check, calculation and posting happens in the Laravel API.

### 2.2 User classes

| Role | Count | Device | Technical skill | Main screens |
| --- | --- | --- | --- | --- |
| System Admin | 1 | Desktop | Expert | Users, roles, settings, logs, all modules |
| Owner / Admin | 1 | Desktop, phone | Basic | Dashboard, approvals, reports |
| Accounts Manager | 1 | Desktop | Intermediate | Ledger, vouchers, payroll, period close |
| Accounts Executive | 1+ | Desktop | Intermediate | All data entry, imports |
| Store / Production | As assigned | Desktop, tablet | Basic | GRN, issue, production, labels, counts |
| Salesman | 2 | Phone, desktop | Basic | Customers, invoices, van trips |

### 2.3 Operating environment

- Server: one Linux VPS (Ubuntu LTS) running Nginx, PHP 8.3+ with PHP-FPM, Laravel (current LTS-supported release), PostgreSQL 16+, Redis for queues and cache, and a Supervisor-managed queue worker.
- Client: Chrome, Edge or Firefox (latest two versions) on desktop; Chrome on Android for salesmen.
- Devices: USB/Bluetooth barcode scanners (keyboard-wedge mode), a thermal label printer for barcode labels, an 80 mm thermal receipt printer, and A4 printers.

### 2.4 Design and implementation constraints

- All business rules, permission checks and calculations shall run in the Laravel API; the frontend shall never be trusted.
- The API shall be REST over HTTPS with JSON, versioned under `/api/v1`.
- Every posting shall run inside one database transaction.
- Financial records shall never be hard-deleted.
- English and Bangla text shall be stored as UTF-8; numbers are stored in Latin digits and shown in the user's language.

### 2.5 Assumptions and dependencies

- Opening data arrives in Excel files that staff can map to FCM templates.
- The office has stable internet; there is no offline mode in Version 1.
- WhatsApp Business API (FR-SAL-10) depends on Meta approving a business number.

## 3. Common rules

These rules apply to every module and are not repeated in section 4 onward.

### 3.1 Document numbering

| ID | Rule |
| --- | --- |
| BR-NUM-01 | Each document type has its own number series: prefix + fiscal year + running number, e.g. `SI-2627-00045` for a sales invoice in FY 2026–27. |
| BR-NUM-02 | Numbers are assigned on confirmation, not on draft save, and never reused, even after cancellation. Drafts show `DRAFT-<id>`. |
| BR-NUM-03 | The series restarts at 00001 on 1 July. Prefixes are configurable by the System Admin. |
| BR-NUM-04 | Number assignment shall be safe under concurrent use (database sequence or row lock): two users can never get the same number. |

Default prefixes: SQ quotation, SO sales order, SI sales invoice, SR sales return, DC delivery challan, PO purchase order, GRN goods received, PB purchase bill, PR purchase return, MI material issue, PE production entry, OS outsourcing, SA stock adjustment, RV receipt, PV payment, JV journal, CV contra, EX expense, PY payroll run, VT van trip.

### 3.2 Document lifecycle

&#91;embedded content: document lifecycle · 5 states\]

A document posts when it reaches Confirmed; an approver's own action skips Pending approval (BR-APR-02).

| ID | Rule |
| --- | --- |
| BR-DOC-01 | A Draft has no effect on stock or ledger and can be edited or deleted by its creator or a user with update permission. |
| BR-DOC-02 | Confirm checks all validations, assigns the number and posts ledger entries and stock movements in one transaction; any failure rolls everything back. |
| BR-DOC-03 | A document needing approval (BR-APR-01) moves to Pending approval on confirm and posts only when approved. |
| BR-DOC-04 | A Confirmed document is read-only. Changes go through the edit flow (section 7.5); undoing goes through Cancel. |
| BR-DOC-05 | Cancel writes reversing entries dated on the cancel date (or the original date if that period is open) and keeps the document visible with a Cancelled stamp. |
| BR-DOC-06 | A document cannot be cancelled while a later document depends on it (e.g. a GRN already billed, an invoice with a return) until the dependent one is cancelled. |

### 3.3 Approvals (maker–checker)

| ID | Rule |
| --- | --- |
| BR-APR-01 | Actions needing approval in Version 1: editing a confirmed document, stock adjustment above a configurable value (default 5,000 BDT), payroll run, depreciation run, reopening a closed period, credit-limit override. |
| BR-APR-02 | If the maker holds the approve permission for that action, the action applies at once and is logged as self-approved. |
| BR-APR-03 | Otherwise it waits in the approval queue; any other user with the approve permission can approve or reject with a comment. |
| BR-APR-04 | A user can never approve a request they made, even if granted approve permission later. |
| BR-APR-05 | Pending approvals appear on the Owner dashboard and approvers get an in-app notification. |

### 3.4 Posting, periods and money

| ID | Rule |
| --- | --- |
| BR-PST-01 | Every posting shall balance (total debit = total credit) or the transaction is rejected. |
| BR-PST-02 | Ledger entries keep a link to the source document and line. |
| BR-PST-03 | Postings into a closed period are refused. Only the Owner or System Admin can reopen a period, with approval rules applied. |
| BR-PST-04 | Amounts are stored as decimal(18,2); quantities as decimal(18,3); unit costs as decimal(18,4). Never floating point. |
| BR-PST-05 | Line totals round half-up to 2 decimals; invoice totals are the sum of rounded lines; an optional round-off line rounds the grand total to the nearest whole taka. |
| BR-PST-06 | Document dates may not be in the future, nor in a closed period. Back-dating inside an open period is allowed and logged. |

### 3.5 Records and concurrency

| ID | Rule |
| --- | --- |
| BR-REC-01 | Masters (parties, items, employees, assets) are deactivated, not deleted, once used in any document. |
| BR-REC-02 | Every record stores created\_by, created\_at, updated\_by, updated\_at. |
| BR-REC-03 | Saving a record that someone else changed since it was opened is refused with a message to reload (optimistic locking by version number). |
| BR-REC-04 | All dates and times are stored in UTC and shown in Asia/Dhaka time. |

## 4. Authentication, users and permissions

Only invited users can sign in, every request is checked against the user's permissions on the server, and the default role matrix is PRD section 3.2.

### 4.1 Use cases

**UC-01 Sign in.** User enters username or phone and password → if the role requires 2FA, enters a 6-digit TOTP code → lands on their role's home screen. Failed attempts are counted per account and per IP.

**UC-02 Create user.** System Admin or Owner enters name, username, phone, role(s), language and optional extra permissions → the system creates the account with a one-time password that must be changed at first sign-in.

**UC-03 Change role or permission.** System Admin changes what a role can do, or switches a single permission on or off for one user, the Owner included; the Owner can only assign existing roles to users (e.g. `sales.discount.apply`) → takes effect on the user's next request and is logged.

**UC-04 End sessions.** System Admin or Owner sees active sessions per user and ends one or all.

### 4.2 Requirements

| ID | Requirement | Priority |
| --- | --- | --- |
| BR-AUT-01 | Password: at least 10 characters, not in a common-password list, not equal to username or phone. Stored with Argon2id. | M |
| BR-AUT-02 | 2FA (TOTP) is mandatory for System Admin, Owner, Accounts Manager and Accounts Executive; set up at first sign-in; 10 single-use recovery codes. | M |
| BR-AUT-03 | After 5 failed attempts in 15 minutes the account locks for 15 minutes and the Owner and System Admin are notified. | M |
| BR-AUT-04 | Session cookie: Secure, HttpOnly, SameSite=Lax; idle timeout 30 minutes; absolute timeout 12 hours. | M |
| BR-AUT-05 | Password reset only by System Admin or Owner (no email reset in Version 1); forces a change at next sign-in and ends all the user's sessions. | M |
| BR-AUT-06 | Permissions are named `module.resource.action` (e.g. `sales.invoice.create`, `sales.invoice.approve_edit`). Roles are bundles of permissions; a user may hold several roles plus direct permissions. | M |
| BR-AUT-07 | Row-level scope: a permission may carry scope `own` or `all`. Salesman has `sales.invoice.view:own` and `party.customer.view:own`. | M |
| BR-AUT-08 | Field-level hiding: cost, margin and profit fields are removed from API responses for users without `cost.view`. | M |
| BR-AUT-09 | The System Admin role cannot be removed from the last System Admin, and the last active Owner cannot be deactivated. The System Admin role always holds every permission, and a System Admin user can never be restricted (enforced in the database). | M |
| BR-AUT-10 | Optional IP allowlist per role (e.g. Accounts roles only from the office IP). Off by default. | S |
| BR-AUT-11 | Each user picks English or Bangla; the choice is stored on the user and applied at sign-in. | M |
| BR-AUT-12 | Only a System Admin can change role permissions or switch off a permission for a single user (a denial), the Owner included. A denial wins over any role or direct permission and takes effect on the user's next request. The Owner can create users and assign existing roles but cannot change roles, settings or denials. | M |

## 5. Parties, items, prices and barcodes

One party record carries one running balance whether the party buys, sells or both; every sellable variant carries its own SKU, two prices, a BOM, and a serial barcode on each physical unit.

### 5.1 Parties (FR-PTY-01 to 08)

| Field | Rules |
| --- | --- |
| Code | Auto `P-00001`; unique; not editable |
| Name (EN), Name (BN) | EN required, max 150; BN optional |
| Type | Supplier, Customer or Both; changing Both → Supplier is blocked while it has customer invoices |
| Customer category | Wholesale or Retail; required if the party is a customer; sets the default price |
| Phone | Required, Bangladeshi mobile format `01XXXXXXXXX`; unique among active parties; used for WhatsApp |
| Address, contact person, notes | Optional |
| Credit limit | BDT, default 0 = no limit |
| Payment terms | Days, default 0 |
| Opening balance | Amount + side (Receivable / Payable) + as-of date; entered once, at go-live or creation |
| Active | Yes/No |

| ID | Rule |
| --- | --- |
| BR-PTY-01 | Each party has one control account in the ledger; party balance = receivable (debit) minus payable (credit). A positive balance means the party owes the factory. |
| BR-PTY-02 | Opening balance posts a journal against the Opening Balance Equity account dated the go-live date. |
| BR-PTY-03 | Contra settlement (FR-PTY-05) posts one journal moving an amount between the party's receivable and payable; the amount cannot exceed the smaller of the two. |
| BR-PTY-04 | Credit limit: on confirming a credit invoice, if (balance + invoice due) > limit, the user is warned; confirming anyway needs `sales.credit_limit.override` (BR-APR-01). |
| BR-PTY-05 | Ageing (FR-PTY-06) is by invoice due date, using first-in-first-out matching of receipts against invoices unless a receipt names its invoices. |
| BR-PTY-06 | A built-in "Walk-in customer" party (Retail, cash only) is used for counter sales; credit sales to it are blocked. |

### 5.2 Items and variants (FR-ITM-01 to 05)

| ID | Rule |
| --- | --- |
| BR-ITM-01 | Item kinds: Raw material, Accessory/Packaging, Finished good, Set. Only Finished goods and Sets can be sold; only Raw materials and Accessories can be issued to production. |
| BR-ITM-02 | Fabric is stocked in kg (3 decimals); yarn in kg; accessories in pieces; finished goods in pieces (whole numbers). |
| BR-ITM-03 | A finished-good **product** (e.g. Sofa cover) has attributes (fabric type, size, colour). Each combination is a **variant** with its own SKU, e.g. `SC-TUR-3S-BLU`, its own stock, cost and prices. SKUs are unique and fixed once used. |
| BR-ITM-04 | A **set** (3/1/1, 2/1/1, 3/2/2 …) lists component variants and quantities, e.g. 3/1/1 = 1 × 3-seat + 2 × 1-seat. A set has no stock of its own: selling it reduces component stock; its available quantity = the lowest (component stock ÷ component qty). |
| BR-ITM-05 | A **custom-size** line is created from an order: base product + length × width (inches) + fabric type. It becomes a variant flagged `custom`, linked to the order, excluded from the catalogue and reorder alerts. |
| BR-ITM-06 | **BOM** per variant: lines of (item, quantity, unit). Fabric quantity in kg is required for every finished-good variant, because costing allocates labour and overhead by fabric kg. |
| BR-ITM-07 | BOM changes are versioned with an effective date; production and costing use the version in force on the production date. |

### 5.3 Prices (FR-PRC-01 to 05)

| ID | Rule |
| --- | --- |
| BR-PRC-01 | Each finished-good variant and set has a wholesale and a retail price (BDT, > 0). |
| BR-PRC-02 | The invoice line price defaults from the customer's category. Overriding the unit price needs `sales.price.override`; the discount fields are the normal way to give a lower price. |
| BR-PRC-03 | Every price change stores old price, new price, effective date, user and reason; future-dated changes take effect automatically at 00:00 Asia/Dhaka. |
| BR-PRC-04 | Bulk update: select by product, category or fabric type; change by fixed amount or percentage; preview before saving; rounded to whole taka. |
| BR-PRC-05 | Custom-size price = area (sq ft) × rate per sq ft for that product and fabric, with a minimum price per product; both rates are price-list fields. |

### 5.4 Unit barcodes (FR-ITM-07 to 10)

| ID | Rule |
| --- | --- |
| BR-BAR-01 | Each finished unit gets a serial at production entry (or outsourcing receipt): `<SKU>-<YYMM>-<6-digit running number>`, encoded as Code 128. A QR code holding the same serial may be printed alongside. |
| BR-BAR-02 | Unit statuses: In stock → In van → Sold → Returned (back to In stock) or Damaged. Every change is a unit event with document, user and time. |
| BR-BAR-03 | Selling, loading to the van, returning or writing off a finished good shall capture its serials, by scanner or by picking from the list. The line quantity must equal the number of serials. |
| BR-BAR-04 | A serial can be sold only from status In stock (counter) or In van (van trip). Scanning a sold, damaged or unknown serial shows an error and plays an alert sound. |
| BR-BAR-05 | For a set, each component unit is scanned; the invoice line shows the set, its components carry the serials. |
| BR-BAR-06 | Labels print in a batch after a production entry, sized for the configured label printer (default 50 × 25 mm): product name, size, SKU, serial, barcode. Reprints are logged. |
| BR-BAR-07 | Unit lookup (FR-ITM-09) by scan or typed serial shows product, production entry and date, unit cost, status history, sale invoice, customer and any return. |
| BR-BAR-08 | Opening stock of finished goods at go-live gets serials and labels at import time. |

## 6. Purchases, inventory, production and outsourcing

Stock moves only through confirmed documents, is valued at moving weighted-average cost, and production is recorded as two events: material issue and production entry.

### 6.1 Purchases (FR-PUR-01 to 06)

**UC-10 Receive and bill fabric.** Store records a GRN (supplier, items, kg received, and any transport or loading paid on arrival, in cash or owed to a transporter) → stock rises at the PO or provisional rate plus its share of those charges → Accounts enters the purchase bill against one or more GRNs with the final rates and any charges the supplier bills → the bill posts the supplier payable and corrects stock value.

| ID | Rule |
| --- | --- |
| BR-PUR-01 | PO is optional. A GRN may reference a PO; received qty above the PO's open qty warns but is allowed. |
| BR-PUR-02 | A GRN posts stock in and credits a GRN-Clearing (goods received, not billed) account at the provisional rate. |
| BR-PUR-03 | The bill clears GRN-Clearing; any rate difference adjusts the item's stock value if the stock is still on hand, otherwise goes to Purchase Price Variance. |
| BR-PUR-04 | A direct bill (no GRN) for stock items posts stock in and the payable together; for non-stock items it posts to the chosen expense account. |
| BR-PUR-05 | Landed cost: transport, loading and other inward charges, entered on the GRN when the goods arrive or on the bill, are split across the stock lines by quantity (kg, the GRN default) or by value, and added to their unit cost. A GRN charge is either paid now from a cash, bank or mobile account, or owed to a transporter (a supplier party); never both. |
| BR-PUR-06 | Purchase return posts stock out at current average cost and a debit note to the supplier; price differences go to Purchase Price Variance. |
| BR-PUR-07 | Supplier payment allocates to selected bills (oldest first by default); any amount left stays on account as an advance. Methods: cash, bank, bKash, Nagad, cheque (with cheque no. and date). |

### 6.2 Inventory (FR-INV-01 to 08)

| ID | Rule |
| --- | --- |
| BR-INV-01 | Locations in Version 1: Main Warehouse, Production Floor (WIP), Vehicle, Damaged. The model allows more warehouses later. |
| BR-INV-02 | Moving weighted average: on each stock receipt, new average = (on-hand value + received value) ÷ (on-hand qty + received qty). Issues and sales go out at the current average. |
| BR-INV-03 | Negative stock is not allowed for any item at any location; confirming a document that would make it negative is refused with the shortfall shown. |
| BR-INV-04 | Every stock change is a stock movement row: item, location, qty in/out, unit cost, value, document, line, date. On-hand and value are always the sum of movements. |
| BR-INV-05 | Stock adjustment: reason required (damage, wastage, count difference, other); adjustments above the approval limit follow BR-APR-01. Gains are valued at current average cost. |
| BR-INV-06 | Physical count: freeze a count sheet for chosen items and location → enter counted qty (for finished goods, by scanning serials) → variance report → post as one adjustment. |
| BR-INV-07 | Reorder alert when on-hand at Main Warehouse < reorder level; shown on the dashboard and a daily list. |

### 6.3 Production (FR-PRD-01 to 07)

**UC-12 Daily production.** Store issues fabric and accessories to the floor (MI) → workers cut, sew and pack (not tracked) → at day end the supervisor records the finished units per variant (PE) → the system creates serials and prints labels.

| ID | Rule |
| --- | --- |
| BR-PRD-01 | Material issue moves raw materials from Main Warehouse to Production Floor at average cost (Dr WIP, Cr Raw Material Stock). It may reference a sales order (custom sizes). |
| BR-PRD-02 | Production entry records variant and qty; finished goods come into Main Warehouse at **standard cost** = BOM materials at current average cost + the previous month's labour and overhead rate per kg × BOM fabric kg. (Dr Finished Goods, Cr WIP.) |
| BR-PRD-03 | If the previous month has no rate yet (first month), the System Admin sets a starting labour and overhead rate per kg. |
| BR-PRD-04 | The month-end costing run (section 9.1) replaces standard cost with actual cost for that month's production and posts the difference (section 10.2). |
| BR-PRD-05 | Material usage variance per period = fabric kg issued − BOM fabric kg × units produced, per fabric type, in kg and BDT. |
| BR-PRD-06 | Wastage entry writes off fabric from WIP to Production Wastage expense with a reason. |
| BR-PRD-07 | WIP balance after the costing run equals materials issued but not yet used in finished units; a large or growing WIP is flagged on the costing report. |

### 6.4 Outsourced mattresses (FR-PRD-06)

**UC-13 Outsource mattresses.** Store sends materials to the provider (OS-Send) → the provider returns finished mattresses (OS-Receive) → serials and labels are created → a labour bill for qty × rate is posted to the provider's payable.

| ID | Rule |
| --- | --- |
| BR-OUT-01 | The provider is a Supplier party. Materials sent move to a location "At provider" at average cost. |
| BR-OUT-02 | On receipt, mattress unit cost = BOM materials at average cost + labour rate (default 100 BDT, stored per provider with history). |
| BR-OUT-03 | Received qty cannot exceed what the materials sent can make per the BOM; the remaining materials balance at the provider is shown per provider. |

## 7. Sales, van sales, discounts, invoice edits and WhatsApp

A sales invoice prices from the customer's category, captures unit serials, freezes cost at the moment of sale, and after confirmation changes only through the approval-controlled edit flow.

### 7.1 Sales and receipts (FR-SAL-01 to 08)

**UC-20 Counter or wholesale sale.** Salesman or Accounts picks the customer → scans units or picks variants → prices fill from the category → optional discount (if permitted) → payment: cash, credit or part → confirm → print or share on WhatsApp.

**UC-21 Pre-order or custom size.** Create a sales order with lines (custom lines with dimensions) and an optional advance → production issues against the order → when units are ready, convert the order to an invoice; the advance is applied automatically.

| ID | Rule |
| --- | --- |
| BR-SAL-01 | Invoice line: variant or set, qty, unit price, line discount, line total. Header: invoice discount, round-off, grand total, paid amount, due. |
| BR-SAL-02 | On confirm: stock out at current average cost per unit (or the unit's recorded cost when serial-tracked), serials marked Sold, ledger posted (section 10.2). The cost is stored on the line and is not changed by later costing runs. |
| BR-SAL-03 | Cash sale: paid = grand total. Part payment creates a receipt for the paid amount; the rest becomes receivable with due date = invoice date + payment terms. |
| BR-SAL-04 | Quotation and sales order do not move stock or ledger. A sales order advance is a receipt held on account and linked to the order. |
| BR-SAL-05 | Delivery challan lists items and serials delivered against an invoice; partial deliveries allowed; an invoice shows Delivered / Partly delivered / Not delivered. |
| BR-SAL-06 | Sales return references the original invoice; returned qty ≤ sold qty less earlier returns; serials go back to In stock or Damaged; stock returns at the original line cost; a credit note reduces the receivable or is refunded in cash. |
| BR-SAL-07 | Customer receipt allocates to chosen invoices (oldest first by default); extra stays on account. |
| BR-SAL-08 | Print layouts: A4 invoice, 80 mm thermal invoice, A4 challan; each in English or Bangla, chosen at print time; company logo, address and footer configurable. |

### 7.2 Van sales (FR-VAN-01 to 05)

**UC-22 Van trip.** Open trip (vehicle, date, salesman, driver, route) → load units by scanning (Main Warehouse → Vehicle) → deliver pre-ordered invoices and make on-the-spot sales from the phone → return to factory, scan unsold units back → hand over cash → close trip.

| ID | Rule |
| --- | --- |
| BR-VAN-01 | Only one open trip per vehicle at a time; a salesman sees only their open trip. |
| BR-VAN-02 | Sales on a trip draw stock from the Vehicle location only. |
| BR-VAN-03 | Close trip shows: loaded = sold + returned + missing. Missing units need a reason and become a stock adjustment (BR-INV-05). |
| BR-VAN-04 | Cash reconciliation: expected cash = cash sales + collections on the trip − trip expenses paid in cash; the amount handed over is entered; any difference posts to Cash Shortage/Excess with a note. |
| BR-VAN-05 | Trip expenses (fuel, tolls, driver allowance) are expense entries linked to the trip and the vehicle asset. |

### 7.3 Discounts (FR-DSC-01 to 04)

| ID | Rule |
| --- | --- |
| BR-DSC-01 | Discount fields are shown and accepted only for users with `sales.discount.apply`; the API rejects a discount from anyone else. |
| BR-DSC-02 | Line discount: % or amount; invoice discount: % or amount, spread across lines by value for profit reporting. |
| BR-DSC-03 | No maximum discount in Version 1. A per-user cap is a setting that is off by default (FR-DSC-03, priority C). |
| BR-DSC-04 | Every discount stores who gave it; the discount report (FR-DSC-04) groups by user, customer and product. |

### 7.4 Sharing on WhatsApp (FR-SAL-09, 10)

| ID | Rule |
| --- | --- |
| BR-WA-01 | "Share on WhatsApp" (confirmed invoices only) creates a signed link to the invoice PDF valid for 7 days and opens `wa.me/880XXXXXXXXXX` with a pre-filled message in the customer's language. |
| BR-WA-02 | The link shows only that invoice, needs no login, cannot be guessed (random token of at least 128 bits) and can be revoked. |
| BR-WA-03 | Each share is logged (invoice, user, time, phone). |
| BR-WA-04 | Automatic sending via WhatsApp Business API (S): on confirm, queue a template message with the PDF; delivery status stored; failures retried 3 times then shown to the user. |

### 7.5 Editing a confirmed invoice (FR-EDT-01 to 05)

**UC-24 Edit with approval.** Accounts Executive opens a confirmed invoice → Request edit → changes lines/prices and enters a reason → the invoice shows "Edit requested" → Owner, System Admin or Accounts Manager reviews a side-by-side diff → approves or rejects.

| ID | Rule |
| --- | --- |
| BR-EDT-01 | Applies to sales invoices and purchase bills. While an edit is pending the document cannot be paid against, returned or cancelled. |
| BR-EDT-02 | On approval: the current version is saved as read-only version n; the system reverses the old postings and posts the new ones in one transaction, dated on the original document date if its period is open, otherwise on the approval date. |
| BR-EDT-03 | If quantities or items change on a serial-tracked invoice, the serial changes are part of the request and must pass BR-BAR-04. |
| BR-EDT-04 | Allocated payments stay allocated; if the new total is lower than the amount paid, the excess becomes an on-account credit. |
| BR-EDT-05 | Self-approval per BR-APR-02: an approver's own edit applies at once and is logged as self-approved. |
| BR-EDT-06 | The invoice shows a version badge (v1, v2 …) and a history tab with each version, the diff, requester, approver and reason. Printed copies show the current version number. |

## 8. Payroll, accounting, expenses and fixed assets

Payroll is a monthly fixed-salary run paid in cash; the ledger is double-entry on a configurable chart of accounts; depreciation runs from the asset register.

### 8.1 Payroll (FR-PAY-01 to 09)

**UC-30 Monthly payroll.** Accounts opens the month's salary sheet, filled with each employee's current salary → types any overtime amount and festival bonus → advance instalments due are filled in → reviews the salary sheet → approves (BR-APR-01) → pays each worker in cash and marks them paid → prints payslips.

**Net pay calculation, per employee per month:**

```latex
\text{Net} = S + T + B - V
```

S = monthly salary, T = overtime amount typed for the month (no hours kept), B = festival bonus, V = advance recovery this month. Version 1 keeps no attendance, leave or late records, so nothing is deducted for absence or lateness. Net pay cannot go below 0; any advance not recovered rolls to next month.

| ID | Rule |
| --- | --- |
| BR-PAY-01 | Employee: code, name (EN/BN), section (Cutting, Sewing, Packaging, Store, Office, Sales, Driver), cost type (Production labour or Administration/Selling), join date, salary with effective-dated history, phone, NID (encrypted), payment method (Cash), active. |
| BR-PAY-02 | No attendance, leave or late records in Version 1; salary is never deducted for absence or lateness. The salary sheet records what each employee was paid each month. |
| BR-PAY-03 | Festival bonus: choose festival name, employees (all or selected), and amount as % of salary or fixed BDT; optional minimum service months. |
| BR-PAY-04 | Advance: amount, date, recovery plan (full next month, or N equal instalments starting month M). Giving an advance pays cash and creates an employee receivable. |
| BR-PAY-05 | A payroll run is per month; only one confirmed run per month. Running it again before approval recalculates; after approval, changes need cancel and re-run. |
| BR-PAY-06 | Approval posts salary expense split by cost type: Production labour → Production Salary (used by costing); others → Admin or Selling Salary. |
| BR-PAY-07 | Payment marks each employee paid with date and cash account; partial payment allowed; unpaid salary stays as Salary Payable. |
| BR-PAY-08 | Payslip and salary sheet in English or Bangla; advance balance report per employee. |

### 8.2 Accounting core (FR-ACC-01 to 07)

Default chart of accounts (codes editable; groups fixed):

| Group | Accounts |
| --- | --- |
| Assets | Cash in hand, Bank accounts, bKash, Nagad, Accounts receivable (party control), Employee advances, Raw material stock, WIP, Finished goods stock, Stock at provider, Stock in vehicle, GRN clearing (contra), Fixed assets by class, Accumulated depreciation by class |
| Liabilities | Accounts payable (party control), Salary payable, Customer advances, Accrued expenses |
| Equity | Owner capital, Owner drawings, Retained earnings, Opening balance equity |
| Income | Sales — wholesale, Sales — retail, Sales — van, Sales returns (contra), Discount allowed (contra), Other income, Gain on asset disposal |
| Cost of sales | Cost of goods sold, Production cost variance, Purchase price variance, Production wastage, Stock adjustment loss/gain |
| Expenses | Factory rent, Electricity, Machine maintenance, Depreciation — machinery, Production salary, Admin salary, Selling salary, Vehicle fuel and running, Transport, Office expenses, Cash shortage/excess, Other |

| ID | Rule |
| --- | --- |
| BR-ACC-01 | Account types and groups drive the financial statements; a user can add accounts under a group but cannot change a used account's group. |
| BR-ACC-02 | Manual vouchers: Journal (any accounts), Payment (credit a cash/bank account), Receipt (debit a cash/bank account), Contra (between cash and bank accounts only). |
| BR-ACC-03 | Party control accounts and stock accounts accept postings only from their documents, never from manual journals (prevents ledger/subledger mismatch). |
| BR-ACC-04 | Bank reconciliation: mark ledger lines as cleared against a statement date; show unreconciled items and the difference. |
| BR-ACC-05 | Period close (monthly): run checks (no pending approvals, costing run done, depreciation posted, trial balance balanced) → close; year end moves net profit to Retained earnings. |
| BR-ACC-06 | Reports: trial balance, general ledger, cash book, bank book, day book, profit and loss, balance sheet, simple cash flow; any date range; comparison with the previous period. |

### 8.3 Expenses (FR-EXP-01 to 04)

| ID | Rule |
| --- | --- |
| BR-EXP-01 | Expense entry: date, category, amount, paid from (cash/bank/mobile/unpaid to a supplier), note, optional vehicle or asset, optional receipt photo (JPG/PNG/PDF, max 5 MB). |
| BR-EXP-02 | Each category maps to one expense account and one cost class: Factory overhead, Selling, Administrative. Factory overhead feeds the costing run. |
| BR-EXP-03 | Recurring templates (rent, utilities) create a Draft each month on a set day for the user to confirm. |

### 8.4 Fixed assets (FR-AST-01 to 06)

| ID | Rule |
| --- | --- |
| BR-AST-01 | Asset: code, name, class (Machinery, Furniture, AC, Vehicle, Electrical, Other), purchase date and cost, location, useful life, method, rate, salvage value, opening accumulated depreciation (for go-live). |
| BR-AST-02 | Methods: straight-line = (cost − salvage) ÷ life per year; reducing balance = book value × rate. Default per class, overridable per asset. |
| BR-AST-03 | Depreciation run is monthly (1/12 of annual) so costing gets a monthly machinery depreciation figure; it needs approval and posts Dr Depreciation, Cr Accumulated depreciation. Machinery depreciation counts as factory overhead. |
| BR-AST-04 | Disposal or sale: book value removed; sale price vs book value posts gain or loss. |
| BR-AST-05 | Maintenance and vehicle running costs are expense entries linked to the asset; the vehicle report shows fuel, service, trips and cost per km (from odometer entries on trips). |

## 9. Costing, reports, dashboards, audit and Excel

The month-end costing run turns the month's production salaries and factory overhead into a rate per kg of fabric, recosts that month's production, and feeds every profit report.

### 9.1 Costing run (FR-CST-01 to 05)

**UC-40 Month-end costing.** After payroll approval, depreciation run and all factory expenses for the month are confirmed, Accounts Manager starts the costing run → reviews the cost sheet per variant → confirms → adjustments post (section 10.2).

For month m, using only units made in-house (outsourced mattresses excluded):

```latex
K = \sum_{v} Q_v \times F_v \qquad r_L = \frac{L}{K} \qquad r_O = \frac{O}{K}
```

Q = units of variant v produced in m, F = BOM fabric kg per unit, L = production salary + overtime for m, O = factory rent + electricity + machine maintenance + machinery depreciation for m.

```latex
C_v = M_v + (r_L + r_O) \times F_v
```

C = actual unit cost; M = BOM materials at the month's average cost. Outsourced mattress cost = M + provider rate (BR-OUT-02).

| ID | Rule |
| --- | --- |
| BR-CST-01 | The run is refused if the month has unapproved payroll or depreciation, or draft factory expenses; the blocking items are listed. |
| BR-CST-02 | Difference per variant = (actual − standard) × units produced. The share for units still in stock adjusts Finished goods value and their unit cost; the share for units already sold posts to Production cost variance. |
| BR-CST-03 | Invoice line costs stay frozen (BR-SAL-02). Product profitability reports add each product's share of Production cost variance by units sold, so the owner sees actual profit. |
| BR-CST-04 | The month's r\_L and r\_O become the standard rates for next month's production entries (BR-PRD-02). |
| BR-CST-05 | Cost sheet per variant: materials line by line, fabric kg, labour, overhead, total, standard vs actual. Visible only with `cost.view`. |
| BR-CST-06 | The run can be undone and re-run until the period is closed; each run is logged with its inputs. |
| BR-CST-07 | Custom-size units: F = actual fabric kg entered on the production entry for that order line. |

### 9.2 Reports (FR-RPT-01 to 07)

| Report | Groups and filters | Key figures |
| --- | --- | --- |
| Gross profit | Product, variant, category, channel (wholesale/retail/van), customer, salesman; date range | Qty, sales, discount, cost, gross profit, margin % |
| Net profit | Month or year | Gross profit − selling − administrative expenses |
| Product ranking | Top/bottom N by profit, margin or units; date range | Rank, qty, profit, margin |
| Demand trend | Product or variant by month; last 12 months | Units sold, change vs previous month and year |
| Expense analysis | Category, cost class, month | Amount, % of sales |
| Material price trend | Fabric type by month | Average purchase price per kg |
| Stock | Item, location | On hand, value, movement ledger, slow-moving (no sale in 90 days) |
| Party | Party, type | Ledger, balances, ageing |
| Production | Variant, month | Units, fabric issued vs BOM, wastage, WIP |

All reports: on screen with sorting, print, and export (section 9.5). Figures needing `cost.view` are hidden for users without it.

### 9.3 Dashboards

- **Owner:** today and month-to-date sales, gross profit and net profit (last closed month); cash, bank and mobile balances; receivable and payable totals; top 5 products by profit this month; low-stock count; pending approvals with one-click open.
- **System Admin:** live activity feed, failed sign-ins last 24 hours, locked accounts, active sessions, last backup time and status, queue health.
- **Salesman:** own sales today and this month, own open trip, own customers' dues.

### 9.4 Audit log (FR-AUD-01 to 05)

| ID | Rule |
| --- | --- |
| BR-AUD-01 | Logged events: sign-in/out, failed sign-in, lockout, create, update, delete/deactivate, confirm, cancel, approve, reject, self-approve, print, export, import, WhatsApp share, permission change, setting change, period close/reopen. |
| BR-AUD-02 | Each entry: time, user, role(s), IP, user agent, event, module, record type and ID, document number, before and after values (changed fields only), reason if given. |
| BR-AUD-03 | Stored in an append-only table: the application database user has INSERT and SELECT rights only; no update or delete path exists in the API. |
| BR-AUD-04 | Each entry carries a hash of the previous entry (hash chain); a daily check reports any break to the System Admin. |
| BR-AUD-05 | Owner alerts (in-app, S): discount above 10% of the line, invoice edit, price change, role or permission change, 3+ failed sign-ins, period reopen. |
| BR-AUD-06 | Retention: kept for at least 7 years; never purged in Version 1. |

### 9.5 Excel import and export (FR-IMP-01 to 05, FR-EXP-01 to 03)

| ID | Rule |
| --- | --- |
| BR-IMP-01 | Templates in Version 1: parties with opening balances, items and variants, sets, BOMs, prices, opening stock (raw by kg; finished by qty with serial generation), employees with salary, employee advances outstanding, fixed assets with accumulated depreciation, chart of accounts, opening account balances, monthly salary sheets, expenses, purchase bills. |
| BR-IMP-02 | Template headers in English with Bangla hints; a second sheet explains each column and lists allowed values. |
| BR-IMP-03 | Limits: .xlsx or .csv, max 10 MB and 10,000 rows per file; larger files are split. |
| BR-IMP-04 | Steps: upload → validate (types, required fields, lookups by code, duplicates inside the file and against the database) → preview counts of new, updated and error rows → download error file → commit valid rows. |
| BR-IMP-05 | Commit runs in one transaction and as a queued job for files over 1,000 rows; the user is notified when done. |
| BR-IMP-06 | Imports that create financial postings (opening balances, bills, expenses) post as confirmed documents dated per row and follow period rules. |
| BR-EXP-01 | Every list and report has Export → Excel / CSV with current filters, sort and visible columns; Bangla text is preserved (UTF-8). |
| BR-EXP-02 | Exports over 5,000 rows run as a queued job and are downloadable for 24 hours. |
| BR-EXP-03 | `export` and `import` are permissions per module; field hiding (BR-AUT-08) applies to exports. |

## 10. Data requirements

The logical entities below are what the database must hold; tables, keys and indexes are decided in the System Design document.

### 10.1 Logical entities

| Area | Entities |
| --- | --- |
| Access | User, Role, Permission, RolePermission, UserRole, UserPermission (with scope), Session, TwoFactorSecret, LoginAttempt |
| Audit | AuditLog (hash-chained), Notification, ApprovalRequest |
| Settings | Company, NumberSeries, FiscalYear, Period, Setting, PrintTemplate |
| Parties | Party, PartyOpeningBalance |
| Catalogue | ItemCategory, Item, Product, Attribute, AttributeValue, Variant, SetComponent, Bom, BomLine, PriceList, PriceHistory, CustomSizeSpec |
| Units | Unit (serial, variant, status, unit cost), UnitEvent |
| Inventory | Location, StockMovement, StockBalance (cached, rebuildable from movements), StockCount, StockCountLine, StockAdjustment |
| Purchases | PurchaseOrder(+Line), Grn(+Line), PurchaseBill(+Line, +Charge), PurchaseReturn(+Line), SupplierPayment, PaymentAllocation |
| Production | MaterialIssue(+Line), ProductionEntry(+Line), WastageEntry, OutsourceSend(+Line), OutsourceReceive(+Line), ProviderRate |
| Sales | Quotation, SalesOrder(+Line), SalesInvoice(+Line, +LineSerial), InvoiceVersion, DeliveryChallan(+Line), SalesReturn(+Line), CustomerReceipt, ReceiptAllocation, WhatsAppShare |
| Van | Vehicle, VanTrip, VanTripLoad, VanTripReturn, VanTripCash |
| Payroll | Employee, SalaryHistory, FestivalBonus, Advance, AdvanceInstalment, PayrollRun, PayrollLine, SalaryPayment |
| Accounting | AccountGroup, Account, Voucher, JournalEntry, JournalLine, BankReconciliation, ExpenseCategory, Expense, RecurringExpense |
| Assets | AssetClass, Asset, DepreciationRun, DepreciationLine, AssetDisposal |
| Costing | CostingRun, CostingRate, CostingLine (per variant) |
| Files | Attachment, ImportJob, ImportError, ExportJob |

Rules for all entities: surrogate integer or UUID primary key, created/updated by and at, version for optimistic locking, `is_active` on masters, no physical delete on anything referenced by a document.

### 10.2 Posting rules

Every confirmed document posts the entries below (Dr = debit, Cr = credit). Cancel posts the exact reverse.

| Document | Debit | Credit |
| --- | --- | --- |
| Party opening balance (receivable) | Accounts receivable | Opening balance equity |
| Party opening balance (payable) | Opening balance equity | Accounts payable |
| GRN | Raw material / accessory stock | GRN clearing |
| Purchase bill against GRN | GRN clearing; stock or Purchase price variance for rate difference; stock for landed charges | Accounts payable |
| Direct purchase bill | Stock or expense account | Accounts payable |
| Purchase return | Accounts payable | Stock (average cost); Purchase price variance for difference |
| Supplier payment | Accounts payable | Cash / bank / mobile |
| Material issue | WIP | Raw material / accessory stock |
| Production entry | Finished goods stock (standard cost) | WIP (materials) ; Production cost absorbed (labour + overhead at standard) |
| Wastage | Production wastage | WIP |
| Outsource send | Stock at provider | Raw material stock |
| Outsource receive | Finished goods stock | Stock at provider; Accounts payable (provider labour) |
| Sales invoice | Accounts receivable (or cash for cash sale); Discount allowed | Sales — by channel |
| Sales invoice (cost) | Cost of goods sold | Finished goods stock (or stock in vehicle) |
| Sales return | Sales returns; Finished goods stock | Accounts receivable or cash; Cost of goods sold |
| Customer receipt | Cash / bank / mobile | Accounts receivable (or Customer advances for an order advance) |
| Van load / unload | Stock in vehicle / Finished goods | Finished goods / Stock in vehicle |
| Stock adjustment | Stock adjustment loss or stock | Stock or Stock adjustment gain |
| Payroll approval | Production / Admin / Selling salary | Salary payable; Employee advances (recovery) |
| Salary payment | Salary payable | Cash |
| Employee advance | Employee advances | Cash |
| Expense | Expense account | Cash / bank / mobile or Accounts payable |
| Depreciation | Depreciation expense | Accumulated depreciation |
| Asset disposal | Cash or receivable; Accumulated depreciation; Loss | Fixed asset cost; Gain |
| Costing run | Finished goods stock and/or Production cost variance (if actual > standard) | Production cost absorbed |
| Contra settlement | Accounts payable | Accounts receivable |

Production cost absorbed is a contra-expense account: across a month, it offsets the production salary and factory overhead posted to expense, so they are not counted twice once they sit in inventory or COGS.

## 11. External interfaces and non-functional requirements

FCM talks to browsers, barcode and print hardware, WhatsApp and the backup store; it shall meet OWASP ASVS Level 2 and stay responsive for 30 users on one VPS.

### 11.1 User interface

| ID | Requirement |
| --- | --- |
| UI-01 | Responsive layout: full features at ≥ 1280 px; sales, van trip, unit lookup and approvals usable at 360 px (phones). |
| UI-02 | Language switch (English/Bangla) in the header; all labels, messages, PDFs and exports translated; Bangla font embedded (e.g. Noto Sans Bengali). |
| UI-03 | Numbers shown with Bangladeshi grouping (1,00,000.00) and ৳; dates DD/MM/YYYY; Bangla digits optional per user. |
| UI-04 | Keyboard-first invoice entry: scan or type SKU → Enter adds a line; shortcuts for save (Ctrl+S), confirm (Ctrl+Enter), new line. |
| UI-05 | Every list: search, filters, sort, pagination (25/50/100), column chooser, export. |
| UI-06 | Field-level validation messages next to the field, in the user's language; server errors shown as readable messages, never stack traces. |

### 11.2 Hardware interfaces

| ID | Requirement |
| --- | --- |
| HW-01 | Barcode scanners in keyboard-wedge mode (USB or Bluetooth) work in any scan field without drivers. |
| HW-02 | Phone camera scanning in the browser for salesmen (S). |
| HW-03 | Labels: PDF sized to the label (default 50 × 25 mm) printed through the browser to a thermal label printer. |
| HW-04 | Receipts: 80 mm PDF/HTML layout for thermal printers; A4 for invoices, challans and reports. |

### 11.3 Software and communication interfaces

| ID | Requirement |
| --- | --- |
| SW-01 | Frontend–API: HTTPS JSON REST under `/api/v1`; Laravel Sanctum cookie session with CSRF token; frontend and API on the same parent domain. |
| SW-02 | WhatsApp click-to-chat via `wa.me` links (no API key). WhatsApp Business Cloud API for automatic sending (S). |
| SW-03 | Off-site backup to an S3-compatible object store, encrypted before upload. |
| SW-04 | Outbound email is not required in Version 1. |

### 11.4 Security

PRD NFR-SEC-01 to 14 apply in full. Added detail:

| ID | Requirement |
| --- | --- |
| SEC-01 | Authorization through Laravel Policies on every endpoint; a route without a policy fails a CI check. |
| SEC-02 | Mass-assignment protection: request validation classes whitelist fields for every write endpoint. |
| SEC-03 | Rate limits: sign-in 5/min per account and 20/min per IP; API 120/min per user; export 10/hour per user. |
| SEC-04 | Headers: HSTS (1 year), CSP without `unsafe-inline` scripts, X-Content-Type-Options, Referrer-Policy, frame-ancestors none. |
| SEC-05 | Uploads: type checked by content, max 5 MB (attachments) / 10 MB (imports), stored outside the web root, served only through an authorised endpoint. |
| SEC-06 | Encrypted fields (NID, phone of employees) use Laravel's encrypter with a key held outside the database. |
| SEC-07 | Server hardening: SSH keys only, no root login, firewall allowing 22/80/443 only, automatic security updates, fail2ban. |
| SEC-08 | Database: separate users for app (no DDL), migrations and backup; audit table INSERT/SELECT only for the app user. |
| SEC-09 | Dependency scanning (composer audit, npm audit) and static analysis in CI; no deploy with known critical issues. |
| SEC-10 | Penetration test against OWASP ASVS L2 before go-live; critical and high findings fixed. |

### 11.5 Performance, reliability and maintainability

| ID | Requirement |
| --- | --- |
| PER-01 | 95% of API calls under 500 ms and page loads under 2 s at 30 concurrent users on a 4 vCPU / 8 GB VPS. |
| PER-02 | One-year reports under 10 s; longer or larger jobs run in the queue with progress. |
| PER-03 | Invoice confirm with 50 lines and serials under 2 s. |
| REL-01 | Availability 99% during 09:00–21:00 Saturday–Thursday; planned maintenance outside these hours. |
| REL-02 | Daily encrypted database backup at 02:00, 30 daily + 12 monthly copies, one off-site; RPO ≤ 24 h, RTO ≤ 4 h; quarterly restore test. |
| REL-03 | Health check endpoint and uptime monitor; disk, queue and backup failures alert the System Admin. |
| MNT-01 | Code in modules per business area; automated tests cover every posting rule in section 10.2 and every BR marked M. |
| MNT-02 | Database changes only through versioned migrations; zero-downtime deploy script with rollback. |
| MNT-03 | API documented with OpenAPI; the product endpoints are designed for reuse by the future e-commerce site. |

## 12. Acceptance criteria and traceability

Version 1 is accepted when every milestone passes its scenarios below on a staging copy loaded with real opening data, and every FR marked M traces to at least one passing test.

### 12.1 Acceptance scenarios

| ID | Milestone | Scenario | Pass when |
| --- | --- | --- | --- |
| AT-01 | 1a | Import all parties with opening balances from the client's Excel | Party balances total equals the Excel total to the taka; error file lists every rejected row |
| AT-02 | 1a | Salesman tries to give a discount through the API | Request rejected (403) and logged |
| AT-03 | 1a | Confirm a credit sale of 5 scanned units | Stock −5, serials Sold, receivable and sales posted, trial balance still balances |
| AT-04 | 1a | Scan a serial already sold | Error shown, invoice not saved |
| AT-05 | 1a | Accounts Executive edits a confirmed invoice | Status Edit requested; nothing posts until Owner approves; v2 created with diff |
| AT-06 | 1a | Owner edits a confirmed invoice | Applies at once, logged as self-approved |
| AT-07 | 1a | Attempt to change an audit log row directly through the API or app DB user | Not possible; hash-chain check passes |
| AT-08 | 1a | Share an invoice on WhatsApp | WhatsApp opens with the customer's number; link opens the PDF without login; link fails after 7 days |
| AT-09 | 1b | Issue 100 kg fabric, produce 40 sofa covers (BOM 2 kg each) | FG +40 with serials and labels; 80 kg leaves WIP at BOM; 20 kg stays in WIP until used or written off as wastage |
| AT-10 | 1b | Receive 20 outsourced mattresses | Unit cost = materials + 100 BDT; provider payable +2,000 BDT |
| AT-11 | 1b | Payroll: salary 15,000, overtime amount 800, 500 advance recovery (no attendance deductions) | Net = 15,000 + 800 − 500 = 15,300 BDT |
| AT-12 | 1b | Monthly depreciation run on a machine costing 3,60,000 BDT, 10-year straight-line, no salvage | 3,000 BDT posted after approval |
| AT-13 | 1b | Van trip: load 30, sell 22, return 7 | Close shows 1 missing; cannot close without a reason; cash difference posts |
| AT-14 | 1c | Costing run: L = 3,00,000, O = 1,50,000, K = 1,500 kg | r\_L = 200, r\_O = 100 BDT/kg; a 2 kg variant gets 600 BDT labour + overhead |
| AT-15 | 1c | Costing run with unapproved payroll | Run refused with the blocking item listed |
| AT-16 | 1c | Product profit report for the month | Totals reconcile to the P&L gross profit after Production cost variance |
| AT-17 | 1c | Switch user to Bangla and print invoice, payslip and P&L | All text in Bangla, Bangla font renders, numbers grouped 1,00,000 |
| AT-18 | All | Penetration test (ASVS L2) | No open critical or high findings |
| AT-19 | All | Restore yesterday's backup to a fresh server | System running within 4 hours with data intact |

### 12.2 Traceability to the PRD

| PRD requirements | SRS sections | Acceptance tests |
| --- | --- | --- |
| Roles and permissions (PRD 3) | 3.3, 4 | AT-02, AT-05, AT-06 |
| FR-PTY-01–08 | 5.1 | AT-01 |
| FR-ITM-01–06, FR-PRC-01–05 | 5.2, 5.3 | AT-03, AT-14 |
| FR-ITM-07–10 (barcodes) | 5.4 | AT-03, AT-04, AT-09 |
| FR-PUR-01–06 | 6.1 | Test cases per BR-PUR |
| FR-INV-01–08 | 6.2 | AT-03, AT-13 |
| FR-PRD-01–07 | 6.3, 6.4 | AT-09, AT-10 |
| FR-SAL-01–10, FR-VAN-01–05 | 7.1, 7.2, 7.4 | AT-03, AT-08, AT-13 |
| FR-DSC-01–04 | 7.3 | AT-02 |
| FR-EDT-01–05 | 3.2, 7.5 | AT-05, AT-06 |
| FR-PAY-01–09 | 8.1 | AT-11 |
| FR-ACC-01–07, FR-EXP-01–04 | 8.2, 8.3, 10.2 | AT-03, AT-16 |
| FR-AST-01–06 | 8.4 | AT-12 |
| FR-CST-01–05, FR-RPT-01–07 | 9.1, 9.2, 9.3 | AT-14, AT-15, AT-16 |
| FR-AUD-01–05 | 9.4 | AT-07 |
| FR-IMP-01–05, FR-EXP-01–03 | 9.5 | AT-01 |
| NFR-SEC, backup, language, performance | 11 | AT-17, AT-18, AT-19 |

Next document: System Design — architecture, database schema (ERD), API endpoints, Laravel module structure and deployment, built from sections 3, 10 and 11.
