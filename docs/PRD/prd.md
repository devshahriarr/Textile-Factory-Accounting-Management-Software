# FCM — Product Requirements Document

> Markdown copy of the Claude Doc, kept for AI coding tools and code review. Diagrams are left out (marked "embedded content"); the .docx/.pdf beside this file is the formatted version. When the doc changes, re-export both.

Factory accounting & management system · v1.0 final · Dec 12, 2026 · @Shahriar Hossain

## 1. Overview

FCM is a secure, web-based accounting and operations system for a small home-textile factory in Bangladesh. Phase 1 replaces manual books with one system for accounting, purchases, sales, stock, simple production, payroll and fixed assets, and tells the owner the true cost and profit of every product.

### 1.1 Business context

- **What the factory does:** buys fabrics (Turkish, Fujian, Honeycomb and others) and yarn, cuts and sews them in-house, packages them, and sells finished goods.
- **Products:** sofa covers (sizes and sets such as 3/1/1, 2/1/1, 3/2/2), cushions, bed sheets, comforters, chair covers and mattresses. Custom-size orders are frequent.
- **Outsourcing:** mattresses are made by an external provider at a labour charge of 100 BDT per mattress.
- **Channels:** wholesale and retail, including van sales from a company vehicle staffed by a salesperson and a driver.
- **Parties:** suppliers, customers, and parties that are both. Many already carry opening balances.
- **Scale:** 6 roles, about 7–10 users at launch and up to 30 later. Traffic is low; security is the priority.
- **Currency:** Bangladeshi Taka (BDT) only.

### 1.2 Problem

- The owner cannot see the real production cost of each product, so gross and net profit per product are guesses.
- Receivables and payables per party are hard to track, especially for parties who both buy and sell.
- Material prices move often, and invoices sometimes have to be repriced with no controlled way to do it.
- Discounts, invoice edits and other sensitive actions have no permission control or audit trail.

### 1.3 Product vision

One trusted record of money and materials today, built on clean product and party data that can later power a full ERP and an e-commerce website.

## 2. Goals, non-goals and success metrics

### 2.1 Goals

1. Keep a complete double-entry ledger for all purchases, sales, payroll, expenses and assets.
2. Track receivables and payables per party, including parties that are both supplier and customer.
3. Keep accurate stock of raw materials, outsourced items and finished goods.
4. Calculate production cost per product and gross and net profit per product, channel and period.
5. Control every sensitive action (discounts, invoice edits, price changes, payroll) by role, and log all activity.
6. Keep product and party data clean enough to reuse for a future ERP and e-commerce site.

### 2.2 Non-goals for Phase 1

- Section-by-section work-in-progress tracking (cutting, sewing, packaging). Only fabric issued/cut and finished units produced are recorded.
- VAT/NBR compliance (Mushak forms). The design must allow adding it later.
- Piece-rate payroll, biometric attendance or bank-file salary payments.
- E-commerce storefront, customer portal or mobile apps.
- Multi-company, multi-currency or multi-warehouse inventory.
- Customer-specific price lists. Wholesale customers get the wholesale price plus a discount where needed.

### 2.3 Success metrics (first 6 months after go-live)

| Metric | Target |
| --- | --- |
| Parties with opening balances migrated and reconciled | 100% |
| Days to close a month | 3 working days or fewer |
| Products with a calculated production cost | 100% of active products |
| Physical stock count variance, raw materials | Under 3% by value |
| Discounts and invoice edits made without required permission | 0 |
| Critical or high security findings open at go-live | 0 |

## 3. Users, roles and permissions

Access is role-based (RBAC) with permission-level grants, so a role is a named bundle of permissions and the admin can give one user an extra permission (for example, discounts) without creating a new role.

### 3.1 Roles

| Role | Headcount | Main responsibilities |
| --- | --- | --- |
| System Admin | 1 | Technical lead and developer of the system. Always has full access to every module, setting, log and approval, and can never be restricted. The only role that can change role permissions or switch off any permission for any other user, the Owner included. Monitors the system, gives support, and enables modules added later. |
| Owner / Admin | 1 | Business owner. Every business permission and the final approval authority by default; manages users but cannot change roles or system settings. The System Admin can switch off any of the Owner's permissions. |
| Accounts Manager | 1 | Ledger, vouchers, payments, payroll, assets, period close, financial reports; approves accounting changes. |
| Accounts Executive | 1 (may grow) | Main day-to-day operator: enters and manages data across purchases, sales, stock, payroll, expenses and Excel imports. |
| Store / Production | As assigned | Only the modules granted: GRN, material issue, production entries, barcode labels, stock counts, outsourcing. |
| Salesman | 2 | Create and view customers and sales invoices only. |

Permissions per role are configurable, by the System Admin only. When a new module is added, the System Admin assigns its permissions to roles. The System Admin can also switch off single permissions for one user, including an Owner, even when that user's role grants them.

### 3.2 Permission matrix (default)

C = create, R = read, U = update, A = approve, Direct = change applies without approval, — = no access.

| Area | System Admin | Owner | Accounts Manager | Accounts Executive | Store / Production | Salesman |
| --- | --- | --- | --- | --- | --- | --- |
| Users, roles, settings | CRUA | CRU (users only) | — | — | — | — |
| Audit and system logs | R | R | — | — | — | — |
| Parties and balances | CRUA | CRUA | CRUA | CRU | R (suppliers) | CR (customers) |
| Products, BOM, prices | CRUA | CRUA | CRUA | CRU | CRU (BOM) | R |
| Purchases and GRN | CRUA | CRUA | CRUA | CRU | CR (GRN) | — |
| Stock, production, barcodes | CRUA | CRUA | CRUA | CRU | CRU | R (stock) |
| Sales invoices | CRUA | CRUA | CRUA | CRU | R | CR (own) |
| Apply discount | Yes | Yes | Yes | If granted | — | If granted |
| Edit confirmed invoice | Direct | Direct | Direct | Request | — | — |
| Payments and receipts | CRUA | CRUA | CRUA | CRU | — | — |
| Payroll, advances, bonuses | CRUA | CRUA | CRUA | CRU | — | — |
| Expenses, fixed assets | CRUA | CRUA | CRUA | CRU | — | — |
| Cost and profit reports | R | R | R | R | — | — |
| Excel import | Yes | Yes | Yes | Yes | — | — |
| Excel export | Yes | Yes | Yes | Yes | If granted | — |

### 3.3 Permission rules

- **Maker–checker:** a change that needs approval is approved by a different user with approval permission. If the maker already holds approval permission for that action (for example, the Owner editing an invoice), the change applies directly with no approval step, and the audit log marks it self-approved.
- **Discounts:** discount permission is granted per user. There is no maximum discount limit in Version 1; a per-user limit can be switched on later.
- **Salesman scope:** a salesman sees only their own invoices and customers unless granted wider access.
- **Cost visibility:** cost prices and profit margins are hidden from Salesman and Store / Production roles.
- **Strong login:** System Admin, Owner and Accounts roles must use two-factor authentication.

## 4. Scope and release phases

Version 1 (Phase 1) covers milestones 1a, 1b and 1c in full. ERP depth and e-commerce are future scope and are not part of the Version 1 scope of work.

### 4.1 Version 1 scope of work

Version 1 is delivered in three milestones so the factory can start using the system early. All three are in scope.

| Milestone | Focus | Modules |
| --- | --- | --- |
| 1a — Foundation | Go live on books and parties | Auth and RBAC, audit log, parties with opening balances, chart of accounts, products and prices, purchases, sales, receipts and payments, stock |
| 1b — Operations | Cost and pay | Simple production (BOM, fabric issue, finished goods), outsourcing, payroll with advances and bonuses, expenses, fixed assets and depreciation |
| 1c — Insight | Profitability | Product costing, profit by product/channel/customer, demand reports, owner dashboard, Bangla interface complete |

Version 1 is complete when 1c is accepted.

### 4.2 Future scope (not in Version 1)

These are planned for later versions. Version 1 does not build them, but its data model and API must not block them.

| Future version | Focus | Planned modules |
| --- | --- | --- |
| Version 2 — ERP depth | Deeper operations | Section-wise WIP tracking, worker productivity, multi-warehouse, VAT/Mushak, approvals workflow builder |
| Version 3 — Online sales | E-commerce | Product API and catalogue export for an e-commerce website, online orders into FCM |

## 5. Functional requirements: masters, parties, products

Requirement IDs (FR-xxx) carry into the SRS. Priority: **M** = must for Phase 1, **S** = should, **C** = could.

### 5.1 Parties (suppliers and customers)

| ID | Requirement | Priority |
| --- | --- | --- |
| FR-PTY-01 | One party record can be a supplier, a customer, or both, with a single running balance. | M |
| FR-PTY-02 | Party fields: name (English and Bangla), type, phone, address, contact person, customer category (wholesale/retail), credit limit, payment terms, notes. | M |
| FR-PTY-03 | Enter an opening balance per party as of the go-live date, as receivable or payable. | M |
| FR-PTY-04 | Party ledger shows every invoice, bill, payment, receipt and adjustment with running balance, printable and exportable. | M |
| FR-PTY-05 | Contra settlement: offset what a party owes against what is owed to them, with a voucher. | M |
| FR-PTY-06 | Ageing report for receivables and payables (0–30, 31–60, 61–90, 90+ days). | M |
| FR-PTY-07 | Warn or block a sale when a customer exceeds their credit limit; override needs permission. | S |
| FR-PTY-08 | Walk-in retail customer handled as a generic cash party without creating a record. | M |

### 5.2 Items and products

FCM holds four kinds of item, all in one item master:

- **Raw material** — fabric by type and colour, bought and stocked in kilograms (kg), and yarn. Individual rolls are not tracked.
- **Accessory / packaging** — zippers, foam, thread, poly bags, cartons, labels.
- **Finished good** — a sellable product in a specific size and fabric, e.g. "Sofa cover, Turkish, 3-seat".
- **Set / bundle** — a sellable combination such as 3/1/1 that consumes its component finished goods from stock.

| ID | Requirement | Priority |
| --- | --- | --- |
| FR-ITM-01 | Item master with code, name (English and Bangla), kind, category, unit, purchase-to-stock unit conversion, reorder level, active flag. | M |
| FR-ITM-02 | Product variants by attributes (fabric type, size, colour) so each variant has its own SKU, stock and cost. | M |
| FR-ITM-03 | Sets (3/1/1, 2/1/1, 3/2/2, etc.) defined as bundles of component variants; selling a set reduces the components. | M |
| FR-ITM-04 | Custom-size items created on the fly from an order: base product + dimensions, with cost estimated from fabric per square unit. | M |
| FR-ITM-05 | Bill of materials (BOM) per variant: fabric quantity, yarn, accessories, packaging, and standard labour/overhead per unit. | M |
| FR-ITM-06 | Product images and descriptions stored for future e-commerce use. | S |
| FR-ITM-07 | Unit-level barcode: every finished unit gets a unique serial number and printed barcode label at the production entry (and on receipt for outsourced mattresses). | M |
| FR-ITM-08 | Scan the unit barcode at every movement: van load and unload, sale, delivery, sales return and damage write-off. A unit cannot be sold twice or sold if not in stock. | M |
| FR-ITM-09 | Unit history lookup by scanning or typing the serial: production date, cost, current location, sale invoice, customer, and any return. | M |
| FR-ITM-10 | Works with standard USB/Bluetooth barcode scanners and phone cameras; labels print on a thermal label printer. Sets (3/1/1 etc.) carry one label per component unit. | M |

### 5.3 Prices

| ID | Requirement | Priority |
| --- | --- | --- |
| FR-PRC-01 | Every sellable item has two fixed prices: wholesale and retail. | M |
| FR-PRC-02 | The invoice picks the price by customer category; changing it manually needs permission. | M |
| FR-PRC-03 | Price history: each change stores old price, new price, effective date and user. | M |
| FR-PRC-04 | Bulk price update by category or by percentage, effective from a chosen date. | S |
| FR-PRC-05 | Custom-size price calculated from a rate per square foot/metre with a minimum charge, editable by permitted users. | S |

## 6. Functional requirements: purchases, inventory, production

### 6.1 Purchases

| ID | Requirement | Priority |
| --- | --- | --- |
| FR-PUR-01 | Purchase order (optional) with supplier, items, quantity, rate, expected date. | S |
| FR-PUR-02 | Goods received note (GRN) records what actually arrived; stock increases on GRN. | M |
| FR-PUR-03 | Purchase bill against one or more GRNs, or a direct bill for small purchases; posts to supplier ledger. | M |
| FR-PUR-04 | Landed cost: transport, loading and other costs of bringing raw material in are recorded on the GRN when the goods arrive (paid in cash on the spot or owed to a transporter) or on the supplier's bill. They are spread across the items by kg (default) or value and added to their stock cost. | M |
| FR-PUR-05 | Purchase return with debit note; reduces stock and supplier balance. | M |
| FR-PUR-06 | Supplier payment against one or many bills, or on account; cash, bank, mobile banking (bKash/Nagad) or cheque. | M |

### 6.2 Inventory

| ID | Requirement | Priority |
| --- | --- | --- |
| FR-INV-01 | One main warehouse in Phase 1; data model supports more locations later. | M |
| FR-INV-02 | Stock is valued by moving weighted average cost, recalculated on every receipt. | M |
| FR-INV-03 | Every stock change is a stock movement linked to its source document (GRN, issue, production, sale, return, adjustment). | M |
| FR-INV-04 | Stock adjustment for damage, wastage or count differences, with reason; needs approval above a value limit. | M |
| FR-INV-05 | Periodic physical count sheet and variance report. | S |
| FR-INV-06 | Reorder alerts when stock falls below the reorder level. | S |
| FR-INV-07 | Stock reports: on hand, valuation, movement ledger per item, slow-moving items. | M |
| FR-INV-08 | Van stock: goods loaded into the vehicle are moved to a "Vehicle" location and returned or sold at end of day. | S |

### 6.3 Production (simplified for Phase 1)

The factory records only two events: fabric and materials issued to the floor, and finished units produced. Work moving between cutting, sewing and packaging is not tracked.

&#91;embedded content: stock flow · 4 recorded points, 1 outsourced branch\]

Everything between material issue and the production entry sits in one WIP account; mattresses join finished goods from the outside provider.

| ID | Requirement | Priority |
| --- | --- | --- |
| FR-PRD-01 | Material issue: record fabric, yarn and accessories sent from the warehouse to the floor; reduces raw-material stock into a single Work-in-Progress (WIP) account. | M |
| FR-PRD-02 | Production entry: record finished units by variant and date; increases finished-goods stock and relieves WIP. | M |
| FR-PRD-03 | Optional link of a production entry to a sales order (custom sizes, pre-orders). | S |
| FR-PRD-04 | Material usage variance: compare actual fabric issued to BOM quantity for units produced, per period. | M |
| FR-PRD-05 | Wastage entry for cut-off and rejected pieces. | S |
| FR-PRD-06 | Outsourced mattresses: send materials to the provider, receive finished mattresses, and post a labour bill at 100 BDT per unit (rate editable with history). | M |
| FR-PRD-07 | Production batch number on each entry for later traceability. | C |

The data model must allow Phase 2 to add section-wise transfers (warehouse → cutting → sewing → packaging → finished goods) without changing existing records.

## 7. Functional requirements: sales, discounts, invoice edits

### 7.1 Sales

| ID | Requirement | Priority |
| --- | --- | --- |
| FR-SAL-01 | Quotation and sales order (pre-orders, custom sizes) with advance payment. | M |
| FR-SAL-02 | Sales invoice for wholesale and retail; price defaults from customer category. | M |
| FR-SAL-03 | Cash, credit and partial-payment sales; payment by cash, bank, bKash/Nagad, cheque. | M |
| FR-SAL-04 | Delivery challan for goods dispatched, linked to the invoice. | M |
| FR-SAL-05 | Sales return with credit note; returned goods go back to stock or to damaged stock. | M |
| FR-SAL-06 | Customer receipt against one or many invoices, or on account. | M |
| FR-SAL-07 | Printable invoice and challan in English or Bangla, A4 and thermal (80 mm) formats. | M |
| FR-SAL-08 | Each invoice stores the item cost at the time of sale, so profit per invoice is fixed and reportable. | M |
| FR-SAL-09 | Send invoice on WhatsApp: a "Share on WhatsApp" button opens WhatsApp with the customer's number and a message holding a secure, expiring link to the invoice PDF. Each send is recorded in the audit log. | M |
| FR-SAL-10 | Automatic sending through the WhatsApp Business API when an invoice is confirmed, with the PDF attached. Needs a Meta-approved business number and has a per-message cost. | S |

### 7.2 Van sales

| ID | Requirement | Priority |
| --- | --- | --- |
| FR-VAN-01 | Trip record: vehicle, date, salesperson, driver, route. | S |
| FR-VAN-02 | Load goods to the vehicle at trip start; deliver pre-orders and make on-the-spot sales from the van stock. | S |
| FR-VAN-03 | End-of-trip reconciliation: goods loaded = sold + returned; cash collected = cash invoices + collections. | S |
| FR-VAN-04 | Trip costs (fuel, tolls, driver allowance) recorded against the trip and the vehicle. | M |
| FR-VAN-05 | Mobile-friendly screens so the salesperson can invoice from a phone. | S |

### 7.3 Discounts

| ID | Requirement | Priority |
| --- | --- | --- |
| FR-DSC-01 | Discount as percentage or fixed amount, per line or on the whole invoice. | M |
| FR-DSC-02 | Only users with the discount permission see the discount fields. | M |
| FR-DSC-03 | Optional maximum discount per user (percent and amount), off by default: Version 1 has no discount limit. | C |
| FR-DSC-04 | Discount report by user, customer and product. | M |

### 7.4 Editing confirmed invoices

Confirmed sales and purchase invoices are locked. A change follows this approval flow:

1. A user with "request edit" permission opens an edit request with a reason.
2. An approver (Owner, or Accounts for purchases) reviews the proposed changes side by side.
3. On approval, the system saves the new version, keeps the old one read-only, and reverses and re-posts the ledger and stock entries.
4. The audit log records who requested, who approved, the reason, and every changed field.

If the user making the edit already holds approval permission (System Admin, Owner, or Accounts Manager), steps 1 and 2 are skipped: the edit applies at once, the ledger is re-posted, and the audit log marks it self-approved.

| ID | Requirement | Priority |
| --- | --- | --- |
| FR-EDT-01 | Invoices have statuses: Draft, Confirmed, Edit Requested, Cancelled. Drafts are freely editable. | M |
| FR-EDT-02 | Version history per invoice with a field-level diff. | M |
| FR-EDT-03 | Edits are blocked in a closed accounting period unless the Owner reopens it. | M |
| FR-EDT-04 | If a payment is already applied, the edit recalculates the party balance and shows the new due. | M |
| FR-EDT-05 | Cancelling an invoice reverses all postings; invoice numbers are never reused or deleted. | M |

## 8. Functional requirements: payroll, accounting, expenses, assets

### 8.1 Payroll

All workers are on a fixed monthly salary, with festival bonuses and salary advances. Version 1 records how much salary each employee was paid each month. It keeps no attendance, leave or late records, so there is no deduction for absence or lateness.

| ID | Requirement | Priority |
| --- | --- | --- |
| FR-PAY-01 | Employee record: name, ID, role, section, join date, monthly salary, salary history, phone, NID (stored encrypted), payment method (cash in Version 1). | M |
| FR-PAY-02 | No attendance, leave or late tracking in Version 1; salary is never deducted for absence or lateness. (Can be added in a later version.) | M |
| FR-PAY-03 | Overtime, when paid, is typed as an amount per employee on the monthly salary sheet; no hours are tracked. | M |
| FR-PAY-04 | Festival bonuses (e.g. Eid) as a percentage of salary or fixed amount, for selected employees. | M |
| FR-PAY-05 | Salary advance with repayment plan: deducted in full next month or in instalments. | M |
| FR-PAY-06 | Monthly salary sheet: salary + overtime + bonus − advance recovery = net pay, recorded as paid per employee per month. | M |
| FR-PAY-07 | Payroll is approved before payment; approval posts salary expense and liabilities to the ledger. Salaries are paid in cash from the cash account. | M |
| FR-PAY-08 | Payslips (English/Bangla), salary sheet, advance balance report per employee. | M |
| FR-PAY-09 | Factory salaries are tagged as production labour and office salaries as administration, for costing. | M |

### 8.2 Accounting core

| ID | Requirement | Priority |
| --- | --- | --- |
| FR-ACC-01 | Double-entry general ledger; every transaction posts balanced debits and credits automatically. | M |
| FR-ACC-02 | Configurable chart of accounts with a default template for a small manufacturer. | M |
| FR-ACC-03 | Manual vouchers: journal, payment, receipt, contra (cash ↔ bank). | M |
| FR-ACC-04 | Cash book, bank book and bKash/Nagad accounts with reconciliation. | M |
| FR-ACC-05 | Trial balance, profit and loss, balance sheet, cash flow (simple). | M |
| FR-ACC-06 | Fiscal year July–June; monthly period close that locks posting. | M |
| FR-ACC-07 | Posted entries cannot be deleted; corrections are reversing entries. | M |

### 8.3 Expenses and overheads

| ID | Requirement | Priority |
| --- | --- | --- |
| FR-EXP-01 | Expense entry with category: factory rent, electricity, transport, machine maintenance, fuel, office and others. | M |
| FR-EXP-02 | Each category is tagged as factory overhead, selling or administrative, to drive costing. | M |
| FR-EXP-03 | Recurring expenses (rent, utilities) created automatically each month as drafts. | S |
| FR-EXP-04 | Attach receipt images to expense entries. | S |

### 8.4 Fixed assets

| ID | Requirement | Priority |
| --- | --- | --- |
| FR-AST-01 | Asset register: machinery, furniture, AC units, vehicle and others, with purchase date, cost, location, useful life. | M |
| FR-AST-02 | Depreciation by straight-line or reducing-balance per asset class, at a chosen rate. | M |
| FR-AST-03 | Annual (and optional monthly) depreciation run that posts to the ledger. | M |
| FR-AST-04 | Maintenance log per asset, linked to expense entries. | S |
| FR-AST-05 | Asset disposal or sale with gain/loss posting. | S |
| FR-AST-06 | Vehicle log: fuel, servicing, trips and running cost per km. | S |

## 9. Costing, profitability, reports and audit

### 9.1 How product cost is built

Because work is not tracked per section, Phase 1 uses **standard costing from the BOM, adjusted monthly to actuals**:

- **Material cost** = BOM fabric (kg) × current weighted-average cost per kg, plus yarn, accessories and packaging at their average cost.
- **Labour cost** = (month's production salaries + overtime) ÷ total fabric consumed in the month (kg) × fabric (kg) used by the product.
- **Outsourcing cost** = 100 BDT per mattress plus materials sent.
- **Factory overhead** = (factory rent + electricity + machine maintenance + machinery depreciation) ÷ total fabric consumed (kg) × fabric (kg) used by the product.
- **Production cost per unit** = material + labour + outsourcing + factory overhead.

Example: production salaries and overtime of 3,00,000 BDT and 1,500 kg of fabric consumed give a labour rate of 200 BDT per kg. A sofa cover that uses 2 kg of fabric carries 400 BDT of labour cost.

Selling and administrative costs (van running, office salaries, office rent) are not part of product cost. They are deducted below gross profit to reach net profit.

| ID | Requirement | Priority |
| --- | --- | --- |
| FR-CST-01 | Show standard cost per variant from its BOM, updated when material prices change. | M |
| FR-CST-02 | Month-end costing run that calculates actual cost per unit produced using the method above. | M |
| FR-CST-03 | Cost sheet per product showing each cost component. | M |
| FR-CST-04 | Labour and overhead are allocated per kg of fabric consumed; each costing run shows that month's rate per kg. | M |
| FR-CST-05 | Custom-size orders costed from their actual fabric weight (kg) at the same per-kg rates. | S |

### 9.2 Profitability and demand reports

| ID | Report | Priority |
| --- | --- | --- |
| FR-RPT-01 | Gross profit by product, variant, category, channel (wholesale/retail/van), customer and salesperson, for any date range. | M |
| FR-RPT-02 | Net profit: gross profit minus selling and administrative overheads, monthly and yearly. | M |
| FR-RPT-03 | Top and bottom products by profit, margin % and units sold. | M |
| FR-RPT-04 | Demand trends: units sold per product per month, with growth versus prior period. | M |
| FR-RPT-05 | Expense analysis by category and month, with share of revenue. | M |
| FR-RPT-06 | Material price trend per fabric type. | S |
| FR-RPT-07 | All reports exportable to Excel and PDF. | M |

### 9.3 Dashboards

- **Owner dashboard:** today's and month's sales, gross and net profit, cash and bank balances, receivables and payables totals, top 5 products by profit, low-stock alerts, pending approvals.
- **Admin dashboard:** recent activity feed, failed logins, active sessions, user list with last login.

### 9.4 Audit log

| ID | Requirement | Priority |
| --- | --- | --- |
| FR-AUD-01 | Log every create, update, delete, approval, login, logout, failed login, export and print. | M |
| FR-AUD-02 | Each entry stores user, role, timestamp, IP address, device/browser, action, record, and before/after values. | M |
| FR-AUD-03 | Audit log is append-only; no user, including the System Admin and the Owner, can edit or delete it. | M |
| FR-AUD-04 | Filter and search by user, date, module, action; export for review. | M |
| FR-AUD-05 | Alerts to the Owner for high-risk events: large discounts, invoice edits, price changes, role changes, repeated failed logins. | S |

### 9.5 Excel import and export

Most data at go-live comes from Excel, and staff often work on bulk data in Excel afterwards, so import and export are available on almost every list.

| ID | Requirement | Priority |
| --- | --- | --- |
| FR-IMP-01 | Excel (.xlsx) and CSV import for every master and opening-balance list: parties, items, BOMs, prices, opening stock, opening balances, employees, advances, fixed assets. | M |
| FR-IMP-02 | Bulk import for transactions where practical: purchase bills, expenses and monthly salary sheets. | S |
| FR-IMP-03 | Downloadable Excel template per import, with column names in English and Bangla and example rows. | M |
| FR-IMP-04 | Import is validated before saving: a preview shows valid rows and a downloadable error file lists each bad row and the reason. | M |
| FR-IMP-05 | An import saves all valid rows in one transaction or nothing; it is recorded in the audit log with the file name, user and row count. | M |
| FR-EXP-01 | Every list and report can be exported to Excel (.xlsx) and CSV, using the filters and sorting on screen. | M |
| FR-EXP-02 | Export and import are separate permissions; exports leave out columns the user is not allowed to see (e.g. cost prices). | M |
| FR-EXP-03 | Every export is logged with user, list, filters and row count. | M |

## 10. Non-functional requirements

### 10.1 Security (highest priority)

| ID | Requirement |
| --- | --- |
| NFR-SEC-01 | Passwords hashed with Argon2id or bcrypt (cost ≥ 12); minimum 10 characters; checked against common-password lists. |
| NFR-SEC-02 | Two-factor authentication (TOTP app) mandatory for System Admin, Owner and Accounts roles; optional for others. |
| NFR-SEC-03 | Account lockout or delay after 5 failed logins; Owner notified. |
| NFR-SEC-04 | Sessions in secure, HttpOnly, SameSite cookies; idle timeout 30 minutes; admin can end any session. |
| NFR-SEC-05 | Every API endpoint checks permissions on the server; the UI hiding a button is never the only control. |
| NFR-SEC-06 | Row-level rules enforced on the server (e.g. a salesperson sees only own invoices). |
| NFR-SEC-07 | HTTPS only (TLS 1.2+), HSTS, strict Content Security Policy, CSRF protection. |
| NFR-SEC-08 | All input validated on the server; parameterised queries/ORM only; output encoding against XSS. |
| NFR-SEC-09 | Rate limiting on login and API endpoints. |
| NFR-SEC-10 | Sensitive fields (NID, phone, bank details) encrypted at rest; database disk encryption. |
| NFR-SEC-11 | Optional IP allowlist for admin and accounts roles (office network only). |
| NFR-SEC-12 | Secrets in environment/secret store, never in code; dependency vulnerability scanning in CI. |
| NFR-SEC-13 | Penetration test against OWASP Top 10 / ASVS Level 2 before go-live. |
| NFR-SEC-14 | Financial records are never hard-deleted; only cancelled or reversed. |

### 10.2 Backup and recovery

- Automated encrypted database backup daily, kept 30 days, with one copy off-site.
- Recovery point objective: 24 hours or less. Recovery time objective: 4 hours or less.
- Restore test every quarter.

### 10.3 Language and localization

- Full interface in English and Bangla; each user picks a language, switchable at any time.
- Names and descriptions of items and parties can be stored in both languages.
- Number format with Bangladeshi grouping (1,00,000), currency BDT (৳), dates DD/MM/YYYY.
- Printed invoices, payslips and reports available in either language; Bangla fonts embedded in PDFs.

### 10.4 Performance and availability

- Up to 30 concurrent users; common screens load in under 2 seconds; reports for one year in under 10 seconds.
- Availability 99% during business hours (9:00–21:00 BST, Saturday–Thursday).

### 10.5 Usability and platform

- Web app on desktop browsers (Chrome, Edge, Firefox, latest two versions); sales and van screens usable on mobile phones.
- Keyboard-friendly invoice entry for fast counter sales.

### 10.6 Technology direction

- Frontend: Next.js (TypeScript).
- Backend: Laravel as an API-only service, with Laravel Sanctum cookie-based authentication for the Next.js app.
- Database: PostgreSQL, with a database transaction around every ledger and stock posting.
- Hosting: one VPS running Nginx, PHP-FPM, PostgreSQL and the queue worker.
- Clean REST API from the start, so the future e-commerce site can use the same product data.

## 11. Data migration, assumptions and open questions

### 11.1 Data migration at go-live

- Import parties with opening balances (receivable or payable) from the existing Excel records, using the import templates (section 9.5), with a reconciliation report before posting.
- Import items, BOMs, wholesale and retail prices.
- Opening stock count per item with its cost.
- Opening cash, bank and mobile-banking balances, and outstanding employee advances.
- Fixed asset register with accumulated depreciation to date.
- Go-live on the first day of a month; earlier history stays in the old books.

### 11.2 Assumptions

- No VAT is charged or reported in Version 1.
- One legal entity, one warehouse, one currency (BDT).
- Stock valued at moving weighted average cost.
- Fiscal year runs July–June (Bangladesh standard).
- The whole system is hosted on a VPS; storing data outside Bangladesh is allowed.
- Workers are not system users; Accounts records each worker's monthly salary payment.

### 11.3 Decisions

All PRD open questions are settled.

| Topic | Decision |
| --- | --- |
| Roles | System Admin, Owner / Admin, Accounts Manager, Accounts Executive, Store / Production, Salesman (section 3.1). Only the System Admin changes permissions and can restrict any other user, the Owner included. |
| Fabric unit | Bought and stocked in kg; rolls not tracked |
| Labour and overhead allocation | By fabric quantity (kg) consumed |
| Attendance and overtime | No attendance kept; overtime typed as an amount on the monthly salary sheet when paid |
| Salary payment | Cash |
| Wholesale pricing | Wholesale price plus discount; no customer-specific price lists |
| Discount limit | None in Version 1; permission-based only |
| Hosting | VPS; data may be stored outside Bangladesh |
| Opening balances source | Excel |
| Maker–checker | A maker who holds approval permission needs no approval |
| Backend | Laravel (API only), with PostgreSQL |

### 11.4 Glossary

| Term | Meaning |
| --- | --- |
| BOM | Bill of materials: the materials and quantities needed to make one unit |
| GRN | Goods received note: record of goods arriving from a supplier |
| WIP | Work in progress: materials issued to the floor but not yet finished |
| Challan | Delivery note sent with goods |
| Set (3/1/1) | A sofa cover set for one 3-seat and two 1-seat sofas |
| Contra settlement | Offsetting a party's receivable against their payable |
| Maker–checker | One user creates a change, a different user approves it |
