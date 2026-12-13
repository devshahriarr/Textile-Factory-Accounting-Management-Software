# FCM — Entity relationship diagrams

Generated from `database/schema/fcm_schema.sql` by `database/tools/generate_erd.py`. Do not edit by hand; change the schema and re-run the script.

124 tables in 10 modules. Audit columns (`created_at`, `updated_at`, `created_by`, `updated_by`, `lock_version`) are left out of the diagrams. Relationships to tables in other modules are listed under each diagram.

## Contents
- [Access](#access)
- [Core & audit](#core--audit)
- [Parties & accounting](#parties--accounting)
- [Catalog](#catalog)
- [Inventory & units](#inventory--units)
- [Purchase](#purchase)
- [Production & outsourcing](#production--outsourcing)
- [Sales & van](#sales--van)
- [Payroll](#payroll)
- [Assets & transfer](#assets--transfer)

## Access

```mermaid
erDiagram
  users {
    int8 id PK
    uuid public_id
    varchar name
    citext username
    varchar phone
    citext email
    varchar password
    varchar locale
    bool bangla_digits
    text two_factor_secret
    text two_factor_recovery_codes
    timestamptz two_factor_confirmed_at
    bool must_change_password
    bool is_active
    timestamptz last_login_at
    varchar remember_token
  }
  roles {
    int8 id PK
    varchar name
    varchar guard_name
    varchar name_bn
    bool is_system
  }
  permissions {
    int8 id PK
    varchar name
    varchar guard_name
    varchar module
    varchar description_en
    varchar description_bn
  }
  model_has_roles {
    int8 role_id PK,FK
    varchar model_type PK
    int8 model_id PK
  }
  model_has_permissions {
    int8 permission_id PK,FK
    varchar model_type PK
    int8 model_id PK
  }
  role_has_permissions {
    int8 permission_id PK,FK
    int8 role_id PK,FK
  }
  permission_scopes {
    int8 user_id PK,FK
    int8 permission_id PK,FK
    varchar scope
  }
  role_default_scopes {
    int8 role_id PK,FK
    int8 permission_id PK,FK
    varchar scope
  }
  user_permission_denials {
    int8 user_id PK,FK
    int8 permission_id PK,FK
    varchar reason
    int8 denied_by FK
    timestamptz denied_at
  }
  role_ip_allowlist {
    int8 id PK
    int8 role_id FK
    cidr cidr
    varchar note
  }
  login_attempts {
    int8 id PK
    citext username
    int8 user_id FK
    inet ip
    varchar user_agent
    bool succeeded
    varchar reason
    timestamptz attempted_at
  }
  permissions ||--}o model_has_permissions : "permission_id"
  roles ||--}o model_has_roles : "role_id"
  permissions ||--}o role_has_permissions : "permission_id"
  roles ||--}o role_has_permissions : "role_id"
  users ||--}o permission_scopes : "user_id"
  permissions ||--}o permission_scopes : "permission_id"
  roles ||--}o role_default_scopes : "role_id"
  permissions ||--}o role_default_scopes : "permission_id"
  users ||--}o user_permission_denials : "user_id"
  permissions ||--}o user_permission_denials : "permission_id"
  users ||--}o user_permission_denials : "denied_by"
  roles ||--}o role_ip_allowlist : "role_id"
  users |o--}o login_attempts : "user_id"
```

## Core & audit

```mermaid
erDiagram
  companies {
    int8 id PK
    varchar name_en
    varchar name_bn
    text address_en
    text address_bn
    varchar phone
    citext email
    varchar logo_path
    text invoice_footer_en
    text invoice_footer_bn
  }
  settings {
    varchar key PK
    jsonb value
    varchar description
  }
  fiscal_years {
    int8 id PK
    varchar code
    varchar short_code
    date start_date
    date end_date
    varchar status
  }
  periods {
    int8 id PK
    int8 fiscal_year_id FK
    int2 period_no
    date start_date
    date end_date
    varchar status
    int8 closed_by FK
    timestamptz closed_at
  }
  number_series {
    int8 id PK
    varchar doc_type
    int8 fiscal_year_id FK
    varchar prefix
    int4 next_no
    int2 padding
  }
  attachments {
    int8 id PK
    uuid public_id
    varchar attachable_type
    int8 attachable_id
    varchar disk_path
    varchar original_name
    varchar mime_type
    int4 size_bytes
  }
  notifications {
    uuid id PK
    varchar type
    varchar notifiable_type
    int8 notifiable_id
    jsonb data
    timestamptz read_at
  }
  print_templates {
    int8 id PK
    varchar doc_type
    varchar layout
    varchar locale
    varchar view_name
    bool is_default
  }
  audit_logs {
    int8 id PK
    timestamptz occurred_at
    int8 user_id FK
    _text roles
    inet ip
    varchar user_agent
    varchar event
    varchar module
    varchar subject_type
    int8 subject_id
    varchar doc_no
    jsonb changes
    text reason
    bpchar prev_hash
    bpchar hash
  }
  approval_requests {
    int8 id PK
    uuid public_id
    varchar action
    varchar subject_type
    int8 subject_id
    jsonb payload
    text reason
    varchar status
    int8 requested_by FK
    timestamptz requested_at
    int8 decided_by FK
    timestamptz decided_at
    text decision_note
  }
  fiscal_years ||--}o periods : "fiscal_year_id"
  fiscal_years ||--}o number_series : "fiscal_year_id"
```

Links to other modules: `approval_requests.decided_by` → `users`; `approval_requests.requested_by` → `users`; `audit_logs.user_id` → `users`; `periods.closed_by` → `users`.

## Parties & accounting

```mermaid
erDiagram
  parties {
    int8 id PK
    uuid public_id
    varchar code
    varchar name_en
    varchar name_bn
    varchar party_type
    varchar customer_category
    varchar phone
    text address
    varchar contact_person
    money_bdt credit_limit
    int4 payment_terms_days
    text notes
    bool is_walk_in
    bool is_active
  }
  party_balances {
    int8 party_id PK,FK
    money_bdt receivable
    money_bdt payable
    money_bdt balance
  }
  party_opening_balances {
    int8 id PK
    int8 party_id FK
    varchar side
    money_bdt amount
    date as_of_date
    int8 journal_entry_id FK
  }
  contra_settlements {
    int8 id PK
    uuid public_id
    varchar doc_no
    date doc_date
    int8 party_id FK
    money_bdt amount
    doc_status status
    text notes
  }
  accounts {
    int8 id PK
    varchar code
    varchar name_en
    varchar name_bn
    varchar account_group
    int8 parent_id FK
    bool is_header
    varchar system_key
    bool is_control
    varchar cash_kind
    varchar bank_name
    varchar bank_account_no
    bool is_active
  }
  journal_entries {
    int8 id PK
    date entry_date
    int8 period_id FK
    varchar source_type
    int8 source_id
    int4 source_version
    int8 reverses_entry_id FK
    text narration
    int8 posted_by FK
    timestamptz posted_at
  }
  journal_lines {
    int8 id PK
    int8 journal_entry_id FK
    int8 account_id FK
    int8 party_id FK
    int8 employee_id FK
    money_bdt debit
    money_bdt credit
    varchar line_memo
  }
  vouchers {
    int8 id PK
    uuid public_id
    varchar voucher_type
    varchar doc_no
    date doc_date
    doc_status status
    text narration
    int8 confirmed_by FK
    timestamptz confirmed_at
  }
  voucher_lines {
    int8 id PK
    int8 voucher_id FK
    int4 line_no
    int8 account_id FK
    money_bdt debit
    money_bdt credit
    varchar line_memo
  }
  bank_reconciliations {
    int8 id PK
    int8 account_id FK
    date statement_date
    money_bdt statement_balance
    varchar status
  }
  bank_reconciliation_lines {
    int8 bank_reconciliation_id PK,FK
    int8 journal_line_id PK,FK
    date cleared_on
  }
  expense_categories {
    int8 id PK
    varchar code
    varchar name_en
    varchar name_bn
    int8 account_id FK
    varchar cost_class
    bool is_active
  }
  expenses {
    int8 id PK
    uuid public_id
    varchar doc_no
    date doc_date
    int8 expense_category_id FK
    money_bdt amount
    int8 paid_from_account_id FK
    int8 party_id FK
    int8 vehicle_id FK
    int8 van_trip_id FK
    int8 asset_id FK
    int8 recurring_expense_id FK
    varchar description
    doc_status status
    int8 confirmed_by FK
    timestamptz confirmed_at
  }
  recurring_expenses {
    int8 id PK
    int8 expense_category_id FK
    money_bdt amount
    int2 day_of_month
    int8 party_id FK
    varchar description
    bool is_active
    int8 last_generated_period_id FK
  }
  accounts ||--}o journal_lines : "account_id"
  parties |o--}o journal_lines : "party_id"
  accounts |o--}o accounts : "parent_id"
  journal_entries |o--|o journal_entries : "reverses_entry_id"
  journal_entries ||--}o journal_lines : "journal_entry_id"
  parties ||--|o party_balances : "party_id"
  parties ||--|o party_opening_balances : "party_id"
  journal_entries |o--}o party_opening_balances : "journal_entry_id"
  parties ||--}o contra_settlements : "party_id"
  vouchers ||--}o voucher_lines : "voucher_id"
  accounts ||--}o voucher_lines : "account_id"
  accounts ||--}o bank_reconciliations : "account_id"
  bank_reconciliations ||--}o bank_reconciliation_lines : "bank_reconciliation_id"
  journal_lines ||--|o bank_reconciliation_lines : "journal_line_id"
  accounts ||--}o expense_categories : "account_id"
  expense_categories ||--}o expenses : "expense_category_id"
  accounts |o--}o expenses : "paid_from_account_id"
  parties |o--}o expenses : "party_id"
  expense_categories ||--}o recurring_expenses : "expense_category_id"
  parties |o--}o recurring_expenses : "party_id"
  recurring_expenses |o--}o expenses : "recurring_expense_id"
```

Links to other modules: `expenses.asset_id` → `assets`; `expenses.confirmed_by` → `users`; `expenses.van_trip_id` → `van_trips`; `expenses.vehicle_id` → `vehicles`; `journal_entries.period_id` → `periods`; `journal_entries.posted_by` → `users`; `journal_lines.employee_id` → `employees`; `recurring_expenses.last_generated_period_id` → `periods`; `vouchers.confirmed_by` → `users`.

## Catalog

```mermaid
erDiagram
  item_categories {
    int8 id PK
    varchar code
    varchar name_en
    varchar name_bn
    int8 parent_id FK
    bool is_active
  }
  items {
    int8 id PK
    uuid public_id
    varchar code
    varchar name_en
    varchar name_bn
    varchar kind
    int8 category_id FK
    varchar stock_uom
    varchar purchase_uom
    qty purchase_conversion
    qty reorder_level
    bool is_serial_tracked
    bool is_active
  }
  products {
    int8 id PK
    uuid public_id
    varchar code
    varchar name_en
    varchar name_bn
    int8 category_id FK
    text description_en
    text description_bn
    bool is_outsourced
    bool is_active
  }
  product_images {
    int8 id PK
    int8 product_id FK
    varchar path
    int2 sort_order
    varchar alt_en
    varchar alt_bn
  }
  attributes {
    int8 id PK
    varchar code
    varchar name_en
    varchar name_bn
  }
  attribute_values {
    int8 id PK
    int8 attribute_id FK
    varchar code
    varchar name_en
    varchar name_bn
    int2 sort_order
  }
  variants {
    int8 id PK
    uuid public_id
    int8 product_id FK
    int8 item_id FK
    varchar sku
    bool is_custom
    qty labour_fabric_kg
    bool is_active
  }
  variant_attribute_values {
    int8 variant_id PK,FK
    int8 attribute_value_id PK,FK
  }
  product_sets {
    int8 id PK
    uuid public_id
    varchar sku
    varchar name_en
    varchar name_bn
    bool is_active
  }
  product_set_components {
    int8 set_id PK,FK
    int8 variant_id PK,FK
    qty qty
  }
  boms {
    int8 id PK
    int8 variant_id FK
    int4 version
    date effective_from
    qty fabric_kg
    text notes
  }
  bom_lines {
    int8 id PK
    int8 bom_id FK
    int8 item_id FK
    qty qty
  }
  prices {
    int8 id PK
    int8 variant_id FK
    int8 set_id FK
    money_bdt wholesale_price
    money_bdt retail_price
    date effective_from
    varchar reason
  }
  custom_size_rates {
    int8 id PK
    int8 product_id FK
    int8 fabric_value_id FK
    money_bdt rate_per_sqft
    money_bdt minimum_price
    qty fabric_kg_per_sqft
    date effective_from
  }
  custom_size_specs {
    int8 variant_id PK,FK
    int8 product_id FK
    int8 fabric_value_id FK
    numeric length_in
    numeric width_in
    numeric area_sqft
    qty fabric_kg
    int8 sales_order_line_id FK
  }
  items ||--|o variants : "item_id"
  item_categories |o--}o item_categories : "parent_id"
  item_categories |o--}o items : "category_id"
  item_categories |o--}o products : "category_id"
  products ||--}o product_images : "product_id"
  attributes ||--}o attribute_values : "attribute_id"
  products ||--}o variants : "product_id"
  variants ||--}o variant_attribute_values : "variant_id"
  attribute_values ||--}o variant_attribute_values : "attribute_value_id"
  product_sets ||--}o product_set_components : "set_id"
  variants ||--}o product_set_components : "variant_id"
  variants ||--}o boms : "variant_id"
  boms ||--}o bom_lines : "bom_id"
  items ||--}o bom_lines : "item_id"
  variants |o--}o prices : "variant_id"
  product_sets |o--}o prices : "set_id"
  products ||--}o custom_size_rates : "product_id"
  attribute_values ||--}o custom_size_rates : "fabric_value_id"
  variants ||--|o custom_size_specs : "variant_id"
  products ||--}o custom_size_specs : "product_id"
  attribute_values ||--}o custom_size_specs : "fabric_value_id"
```

Links to other modules: `custom_size_specs.sales_order_line_id` → `sales_order_lines`.

## Inventory & units

```mermaid
erDiagram
  locations {
    int8 id PK
    varchar code
    varchar name_en
    varchar name_bn
    varchar kind
    int8 party_id FK
    bool is_active
  }
  stock_movements {
    int8 id PK
    date movement_date
    int8 item_id FK
    int8 location_id FK
    qty qty_in
    qty qty_out
    unit_cost unit_cost
    money_bdt value
    varchar source_type
    int8 source_id
    int8 source_line_id
    int4 source_version
    int8 reverses_movement_id FK
  }
  stock_balances {
    int8 item_id PK,FK
    int8 location_id PK,FK
    qty qty_on_hand
    unit_cost avg_cost
    money_bdt value
  }
  units {
    int8 id PK
    varchar serial
    int8 variant_id FK
    varchar status
    int8 location_id FK
    unit_cost unit_cost
    varchar produced_by_type
    int8 produced_by_id
    date produced_on
    int8 sold_invoice_line_id FK
    int2 label_printed_count
  }
  unit_serial_counters {
    int8 variant_id PK,FK
    bpchar yymm PK
    int4 last_no
  }
  unit_events {
    int8 id PK
    int8 unit_id FK
    varchar event
    varchar from_status
    varchar to_status
    unit_cost old_cost
    unit_cost new_cost
    varchar source_type
    int8 source_id
    int8 user_id FK
    timestamptz at
  }
  stock_adjustments {
    int8 id PK
    uuid public_id
    varchar doc_no
    date doc_date
    int8 location_id FK
    varchar reason
    varchar source_type
    int8 source_id
    doc_status status
    money_bdt total_value
    text notes
    int8 confirmed_by FK
    timestamptz confirmed_at
  }
  stock_adjustment_lines {
    int8 id PK
    int8 stock_adjustment_id FK
    int4 line_no
    int8 item_id FK
    qty qty_change
    unit_cost unit_cost
  }
  stock_adjustment_line_units {
    int8 line_id PK,FK
    int8 unit_id PK,FK
  }
  stock_counts {
    int8 id PK
    uuid public_id
    varchar doc_no
    date count_date
    int8 location_id FK
    varchar status
    int8 stock_adjustment_id FK
  }
  stock_count_lines {
    int8 id PK
    int8 stock_count_id FK
    int8 item_id FK
    qty system_qty
    qty counted_qty
  }
  stock_count_scans {
    int8 stock_count_id PK,FK
    int8 unit_id PK,FK
    int8 scanned_by FK
    timestamptz scanned_at
  }
  locations ||--}o stock_movements : "location_id"
  stock_movements |o--|o stock_movements : "reverses_movement_id"
  locations ||--}o stock_balances : "location_id"
  locations |o--}o units : "location_id"
  units ||--}o unit_events : "unit_id"
  locations ||--}o stock_adjustments : "location_id"
  stock_adjustments ||--}o stock_adjustment_lines : "stock_adjustment_id"
  stock_adjustment_lines ||--}o stock_adjustment_line_units : "line_id"
  units ||--}o stock_adjustment_line_units : "unit_id"
  locations ||--}o stock_counts : "location_id"
  stock_adjustments |o--}o stock_counts : "stock_adjustment_id"
  stock_counts ||--}o stock_count_lines : "stock_count_id"
  stock_counts ||--}o stock_count_scans : "stock_count_id"
  units ||--}o stock_count_scans : "unit_id"
```

Links to other modules: `locations.party_id` → `parties`; `stock_adjustment_lines.item_id` → `items`; `stock_adjustments.confirmed_by` → `users`; `stock_balances.item_id` → `items`; `stock_count_lines.item_id` → `items`; `stock_count_scans.scanned_by` → `users`; `stock_movements.item_id` → `items`; `unit_events.user_id` → `users`; `unit_serial_counters.variant_id` → `variants`; `units.sold_invoice_line_id` → `sales_invoice_lines`; `units.variant_id` → `variants`.

## Purchase

```mermaid
erDiagram
  purchase_orders {
    int8 id PK
    uuid public_id
    varchar doc_no
    date doc_date
    int8 party_id FK
    date expected_date
    varchar status
    money_bdt total
    text notes
  }
  purchase_order_lines {
    int8 id PK
    int8 purchase_order_id FK
    int4 line_no
    int8 item_id FK
    qty qty
    unit_cost rate
    qty received_qty
  }
  grns {
    int8 id PK
    uuid public_id
    varchar doc_no
    date doc_date
    int8 party_id FK
    int8 purchase_order_id FK
    int8 location_id FK
    doc_status status
    bool billed
    varchar supplier_challan_no
    varchar allocation_basis
    money_bdt charges_total
    text notes
    int8 confirmed_by FK
    timestamptz confirmed_at
  }
  grn_lines {
    int8 id PK
    int8 grn_id FK
    int4 line_no
    int8 item_id FK
    int8 purchase_order_line_id FK
    qty qty
    unit_cost provisional_rate
    money_bdt landed_cost
  }
  grn_charges {
    int8 id PK
    int8 grn_id FK
    varchar charge_type
    varchar description
    money_bdt amount
    int8 paid_to_party_id FK
    int8 paid_from_account_id FK
  }
  purchase_bills {
    int8 id PK
    uuid public_id
    varchar doc_no
    date doc_date
    int8 party_id FK
    varchar supplier_bill_no
    bool is_direct
    int8 location_id FK
    doc_status status
    int4 version
    varchar allocation_basis
    money_bdt subtotal
    money_bdt charges_total
    money_bdt grand_total
    money_bdt paid_total
    date due_date
    text notes
    int8 confirmed_by FK
    timestamptz confirmed_at
    int8 cancelled_by FK
    timestamptz cancelled_at
    text cancel_reason
  }
  purchase_bill_grns {
    int8 purchase_bill_id PK,FK
    int8 grn_id PK,FK
  }
  purchase_bill_lines {
    int8 id PK
    int8 purchase_bill_id FK
    int4 line_no
    int8 item_id FK
    int8 expense_account_id FK
    int8 grn_line_id FK
    varchar description
    qty qty
    unit_cost rate
    money_bdt landed_cost
    money_bdt line_total
  }
  purchase_bill_charges {
    int8 id PK
    int8 purchase_bill_id FK
    varchar charge_type
    varchar description
    money_bdt amount
    int8 paid_to_party_id FK
    int8 paid_from_account_id FK
  }
  purchase_returns {
    int8 id PK
    uuid public_id
    varchar doc_no
    date doc_date
    int8 party_id FK
    int8 purchase_bill_id FK
    int8 location_id FK
    doc_status status
    money_bdt total
    text reason
    int8 confirmed_by FK
    timestamptz confirmed_at
  }
  purchase_return_lines {
    int8 id PK
    int8 purchase_return_id FK
    int4 line_no
    int8 item_id FK
    int8 purchase_bill_line_id FK
    qty qty
    unit_cost rate
  }
  supplier_payments {
    int8 id PK
    uuid public_id
    varchar doc_no
    date doc_date
    int8 party_id FK
    int8 paid_from_account_id FK
    varchar method
    varchar cheque_no
    date cheque_date
    money_bdt amount
    doc_status status
    text notes
    int8 confirmed_by FK
    timestamptz confirmed_at
  }
  payment_allocations {
    int8 id PK
    int8 supplier_payment_id FK
    int8 purchase_bill_id FK
    money_bdt amount
  }
  purchase_orders ||--}o purchase_order_lines : "purchase_order_id"
  purchase_orders |o--}o grns : "purchase_order_id"
  grns ||--}o grn_lines : "grn_id"
  purchase_order_lines |o--}o grn_lines : "purchase_order_line_id"
  grns ||--}o grn_charges : "grn_id"
  purchase_bills ||--}o purchase_bill_grns : "purchase_bill_id"
  grns ||--}o purchase_bill_grns : "grn_id"
  purchase_bills ||--}o purchase_bill_lines : "purchase_bill_id"
  grn_lines |o--}o purchase_bill_lines : "grn_line_id"
  purchase_bills ||--}o purchase_bill_charges : "purchase_bill_id"
  purchase_bills |o--}o purchase_returns : "purchase_bill_id"
  purchase_returns ||--}o purchase_return_lines : "purchase_return_id"
  purchase_bill_lines |o--}o purchase_return_lines : "purchase_bill_line_id"
  supplier_payments ||--}o payment_allocations : "supplier_payment_id"
  purchase_bills ||--}o payment_allocations : "purchase_bill_id"
```

Links to other modules: `grn_charges.paid_from_account_id` → `accounts`; `grn_charges.paid_to_party_id` → `parties`; `grn_lines.item_id` → `items`; `grns.confirmed_by` → `users`; `grns.location_id` → `locations`; `grns.party_id` → `parties`; `purchase_bill_charges.paid_from_account_id` → `accounts`; `purchase_bill_charges.paid_to_party_id` → `parties`; `purchase_bill_lines.expense_account_id` → `accounts`; `purchase_bill_lines.item_id` → `items`; `purchase_bills.cancelled_by` → `users`; `purchase_bills.confirmed_by` → `users`; `purchase_bills.location_id` → `locations`; `purchase_bills.party_id` → `parties`; `purchase_order_lines.item_id` → `items`; `purchase_orders.party_id` → `parties`; `purchase_return_lines.item_id` → `items`; `purchase_returns.confirmed_by` → `users`; `purchase_returns.location_id` → `locations`; `purchase_returns.party_id` → `parties`; `supplier_payments.confirmed_by` → `users`; `supplier_payments.paid_from_account_id` → `accounts`; `supplier_payments.party_id` → `parties`.

## Production & outsourcing

```mermaid
erDiagram
  material_issues {
    int8 id PK
    uuid public_id
    varchar doc_no
    date doc_date
    int8 from_location_id FK
    int8 to_location_id FK
    int8 sales_order_id FK
    doc_status status
    text notes
    int8 confirmed_by FK
    timestamptz confirmed_at
  }
  material_issue_lines {
    int8 id PK
    int8 material_issue_id FK
    int4 line_no
    int8 item_id FK
    qty qty
    unit_cost unit_cost
  }
  production_entries {
    int8 id PK
    uuid public_id
    varchar doc_no
    date doc_date
    int8 wip_location_id FK
    int8 to_location_id FK
    varchar batch_no
    doc_status status
    text notes
    int8 confirmed_by FK
    timestamptz confirmed_at
  }
  production_entry_lines {
    int8 id PK
    int8 production_entry_id FK
    int4 line_no
    int8 variant_id FK
    qty qty
    int8 bom_id FK
    qty fabric_kg_per_unit
    int8 sales_order_line_id FK
    unit_cost standard_unit_cost
  }
  wastage_entries {
    int8 id PK
    uuid public_id
    varchar doc_no
    date doc_date
    int8 location_id FK
    int8 item_id FK
    qty qty
    varchar reason
    doc_status status
    int8 confirmed_by FK
    timestamptz confirmed_at
  }
  provider_rates {
    int8 id PK
    int8 party_id FK
    int8 variant_id FK
    money_bdt labour_rate
    date effective_from
  }
  outsource_sends {
    int8 id PK
    uuid public_id
    varchar doc_no
    date doc_date
    int8 party_id FK
    int8 from_location_id FK
    int8 provider_location_id FK
    doc_status status
    text notes
    int8 confirmed_by FK
    timestamptz confirmed_at
  }
  outsource_send_lines {
    int8 id PK
    int8 outsource_send_id FK
    int4 line_no
    int8 item_id FK
    qty qty
  }
  outsource_receives {
    int8 id PK
    uuid public_id
    varchar doc_no
    date doc_date
    int8 party_id FK
    int8 provider_location_id FK
    int8 to_location_id FK
    doc_status status
    money_bdt labour_total
    text notes
    int8 confirmed_by FK
    timestamptz confirmed_at
  }
  outsource_receive_lines {
    int8 id PK
    int8 outsource_receive_id FK
    int4 line_no
    int8 variant_id FK
    qty qty
    money_bdt labour_rate
    unit_cost material_unit_cost
  }
  costing_runs {
    int8 id PK
    uuid public_id
    int8 period_id FK
    varchar status
    money_bdt labour_total
    money_bdt overhead_total
    qty fabric_kg_total
    unit_cost labour_rate
    unit_cost overhead_rate
    money_bdt variance_to_stock
    money_bdt variance_to_cogs
    int8 journal_entry_id FK
    jsonb inputs
    int8 confirmed_by FK
    timestamptz confirmed_at
  }
  costing_lines {
    int8 id PK
    int8 costing_run_id FK
    int8 variant_id FK
    qty qty_produced
    qty fabric_kg_per_unit
    unit_cost material_cost
    unit_cost labour_cost
    unit_cost overhead_cost
    unit_cost outsourcing_cost
    unit_cost standard_cost
    unit_cost actual_cost
    qty qty_in_stock
    qty qty_sold
  }
  costing_rates {
    int8 period_id PK,FK
    unit_cost labour_rate
    unit_cost overhead_rate
    varchar source
    int8 set_by FK
    timestamptz set_at
  }
  material_issues ||--}o material_issue_lines : "material_issue_id"
  production_entries ||--}o production_entry_lines : "production_entry_id"
  outsource_sends ||--}o outsource_send_lines : "outsource_send_id"
  outsource_receives ||--}o outsource_receive_lines : "outsource_receive_id"
  costing_runs ||--}o costing_lines : "costing_run_id"
```

Links to other modules: `costing_lines.variant_id` → `variants`; `costing_rates.period_id` → `periods`; `costing_rates.set_by` → `users`; `costing_runs.confirmed_by` → `users`; `costing_runs.journal_entry_id` → `journal_entries`; `costing_runs.period_id` → `periods`; `material_issue_lines.item_id` → `items`; `material_issues.confirmed_by` → `users`; `material_issues.from_location_id` → `locations`; `material_issues.sales_order_id` → `sales_orders`; `material_issues.to_location_id` → `locations`; `outsource_receive_lines.variant_id` → `variants`; `outsource_receives.confirmed_by` → `users`; `outsource_receives.party_id` → `parties`; `outsource_receives.provider_location_id` → `locations`; `outsource_receives.to_location_id` → `locations`; `outsource_send_lines.item_id` → `items`; `outsource_sends.confirmed_by` → `users`; `outsource_sends.from_location_id` → `locations`; `outsource_sends.party_id` → `parties`; `outsource_sends.provider_location_id` → `locations`; `production_entries.confirmed_by` → `users`; `production_entries.to_location_id` → `locations`; `production_entries.wip_location_id` → `locations`; `production_entry_lines.bom_id` → `boms`; `production_entry_lines.sales_order_line_id` → `sales_order_lines`; `production_entry_lines.variant_id` → `variants`; `provider_rates.party_id` → `parties`; `provider_rates.variant_id` → `variants`; `wastage_entries.confirmed_by` → `users`; `wastage_entries.item_id` → `items`; `wastage_entries.location_id` → `locations`.

## Sales & van

```mermaid
erDiagram
  quotations {
    int8 id PK
    uuid public_id
    varchar doc_no
    date doc_date
    date valid_until
    int8 party_id FK
    varchar status
    money_bdt total
    text notes
  }
  quotation_lines {
    int8 id PK
    int8 quotation_id FK
    int4 line_no
    int8 variant_id FK
    int8 set_id FK
    jsonb custom_spec
    qty qty
    money_bdt unit_price
    money_bdt line_discount
    money_bdt line_total
  }
  sales_orders {
    int8 id PK
    uuid public_id
    varchar doc_no
    date doc_date
    int8 party_id FK
    int8 quotation_id FK
    date delivery_date
    varchar status
    money_bdt total
    money_bdt advance_total
    int8 salesman_id FK
    text notes
  }
  sales_order_lines {
    int8 id PK
    int8 sales_order_id FK
    int4 line_no
    int8 variant_id FK
    int8 set_id FK
    qty qty
    money_bdt unit_price
    money_bdt line_discount
    money_bdt line_total
    qty invoiced_qty
  }
  sales_invoices {
    int8 id PK
    uuid public_id
    varchar doc_no
    date doc_date
    int8 party_id FK
    varchar channel
    int8 van_trip_id FK
    int8 sales_order_id FK
    int8 stock_location_id FK
    doc_status status
    int4 version
    money_bdt subtotal
    numeric invoice_discount_pct
    money_bdt invoice_discount
    money_bdt round_off
    money_bdt grand_total
    money_bdt paid_total
    date due_date
    int8 credit_override_by FK
    varchar delivery_status
    int8 salesman_id FK
    text notes
    int8 confirmed_by FK
    timestamptz confirmed_at
    int8 cancelled_by FK
    timestamptz cancelled_at
    text cancel_reason
  }
  sales_invoice_lines {
    int8 id PK
    int8 sales_invoice_id FK
    int4 line_no
    int8 variant_id FK
    int8 set_id FK
    int8 sales_order_line_id FK
    qty qty
    money_bdt unit_price
    bool price_overridden
    money_bdt line_discount
    int8 discount_by FK
    money_bdt line_total
    unit_cost unit_cost_at_sale
  }
  sales_invoice_line_units {
    int8 line_id PK,FK
    int8 unit_id PK,FK
  }
  document_versions {
    int8 id PK
    varchar document_type
    int8 document_id
    int4 version
    jsonb snapshot
    int8 approval_request_id FK
  }
  delivery_challans {
    int8 id PK
    uuid public_id
    varchar doc_no
    date doc_date
    int8 sales_invoice_id FK
    varchar delivered_to
    int8 vehicle_id FK
    doc_status status
    text notes
    int8 confirmed_by FK
    timestamptz confirmed_at
  }
  delivery_challan_lines {
    int8 id PK
    int8 delivery_challan_id FK
    int8 sales_invoice_line_id FK
    qty qty
  }
  sales_returns {
    int8 id PK
    uuid public_id
    varchar doc_no
    date doc_date
    int8 party_id FK
    int8 sales_invoice_id FK
    varchar settlement
    int8 refund_account_id FK
    doc_status status
    money_bdt total
    text reason
    int8 confirmed_by FK
    timestamptz confirmed_at
  }
  sales_return_lines {
    int8 id PK
    int8 sales_return_id FK
    int4 line_no
    int8 sales_invoice_line_id FK
    qty qty
    money_bdt unit_price
    unit_cost unit_cost
    varchar to_condition
  }
  sales_return_line_units {
    int8 line_id PK,FK
    int8 unit_id PK,FK
  }
  customer_receipts {
    int8 id PK
    uuid public_id
    varchar doc_no
    date doc_date
    int8 party_id FK
    int8 received_in_account_id FK
    varchar method
    varchar cheque_no
    date cheque_date
    money_bdt amount
    int8 sales_order_id FK
    int8 van_trip_id FK
    doc_status status
    text notes
    int8 confirmed_by FK
    timestamptz confirmed_at
  }
  receipt_allocations {
    int8 id PK
    int8 customer_receipt_id FK
    int8 sales_invoice_id FK
    money_bdt amount
  }
  whatsapp_shares {
    int8 id PK
    int8 sales_invoice_id FK
    int4 invoice_version
    bpchar token_hash
    varchar phone
    timestamptz expires_at
    timestamptz revoked_at
    int4 view_count
    timestamptz last_viewed_at
    int8 shared_by FK
    timestamptz shared_at
  }
  vehicles {
    int8 id PK
    varchar code
    varchar registration_no
    int8 location_id FK
    int8 asset_id FK
    bool is_active
  }
  van_trips {
    int8 id PK
    uuid public_id
    varchar doc_no
    date trip_date
    int8 vehicle_id FK
    int8 salesman_id FK
    int8 driver_employee_id FK
    varchar route
    int4 odometer_start
    int4 odometer_end
    varchar status
    money_bdt expected_cash
    money_bdt handed_over_cash
    money_bdt cash_difference
    text missing_reason
    int8 closed_by FK
    timestamptz closed_at
  }
  van_trip_movements {
    int8 id PK
    int8 van_trip_id FK
    varchar direction
    int8 unit_id FK
    int8 scanned_by FK
    timestamptz scanned_at
  }
  vehicles ||--|o van_trips : "vehicle_id"
  van_trips ||--}o van_trip_movements : "van_trip_id"
  quotations ||--}o quotation_lines : "quotation_id"
  quotations |o--}o sales_orders : "quotation_id"
  sales_orders ||--}o sales_order_lines : "sales_order_id"
  van_trips |o--}o sales_invoices : "van_trip_id"
  sales_orders |o--}o sales_invoices : "sales_order_id"
  sales_invoices ||--}o sales_invoice_lines : "sales_invoice_id"
  sales_order_lines |o--}o sales_invoice_lines : "sales_order_line_id"
  sales_invoice_lines ||--}o sales_invoice_line_units : "line_id"
  sales_invoices ||--}o delivery_challans : "sales_invoice_id"
  vehicles |o--}o delivery_challans : "vehicle_id"
  delivery_challans ||--}o delivery_challan_lines : "delivery_challan_id"
  sales_invoice_lines ||--}o delivery_challan_lines : "sales_invoice_line_id"
  sales_invoices ||--}o sales_returns : "sales_invoice_id"
  sales_returns ||--}o sales_return_lines : "sales_return_id"
  sales_invoice_lines ||--}o sales_return_lines : "sales_invoice_line_id"
  sales_return_lines ||--}o sales_return_line_units : "line_id"
  sales_orders |o--}o customer_receipts : "sales_order_id"
  van_trips |o--}o customer_receipts : "van_trip_id"
  customer_receipts ||--}o receipt_allocations : "customer_receipt_id"
  sales_invoices ||--}o receipt_allocations : "sales_invoice_id"
  sales_invoices ||--}o whatsapp_shares : "sales_invoice_id"
```

Links to other modules: `customer_receipts.confirmed_by` → `users`; `customer_receipts.party_id` → `parties`; `customer_receipts.received_in_account_id` → `accounts`; `delivery_challans.confirmed_by` → `users`; `document_versions.approval_request_id` → `approval_requests`; `quotation_lines.set_id` → `product_sets`; `quotation_lines.variant_id` → `variants`; `quotations.party_id` → `parties`; `sales_invoice_line_units.unit_id` → `units`; `sales_invoice_lines.discount_by` → `users`; `sales_invoice_lines.set_id` → `product_sets`; `sales_invoice_lines.variant_id` → `variants`; `sales_invoices.cancelled_by` → `users`; `sales_invoices.confirmed_by` → `users`; `sales_invoices.credit_override_by` → `users`; `sales_invoices.party_id` → `parties`; `sales_invoices.salesman_id` → `users`; `sales_invoices.stock_location_id` → `locations`; `sales_order_lines.set_id` → `product_sets`; `sales_order_lines.variant_id` → `variants`; `sales_orders.party_id` → `parties`; `sales_orders.salesman_id` → `users`; `sales_return_line_units.unit_id` → `units`; `sales_returns.confirmed_by` → `users`; `sales_returns.party_id` → `parties`; `sales_returns.refund_account_id` → `accounts`; `van_trip_movements.scanned_by` → `users`; `van_trip_movements.unit_id` → `units`; `van_trips.closed_by` → `users`; `van_trips.driver_employee_id` → `employees`; `van_trips.salesman_id` → `users`; `vehicles.asset_id` → `assets`; `vehicles.location_id` → `locations`; `whatsapp_shares.shared_by` → `users`.

## Payroll

```mermaid
erDiagram
  employees {
    int8 id PK
    uuid public_id
    varchar code
    varchar name_en
    varchar name_bn
    varchar section
    varchar cost_type
    date join_date
    text phone_encrypted
    text nid_encrypted
    varchar payment_method
    int8 user_id FK
    bool is_active
  }
  salary_history {
    int8 id PK
    int8 employee_id FK
    money_bdt monthly_salary
    date effective_from
    varchar reason
  }
  festival_bonuses {
    int8 id PK
    uuid public_id
    varchar festival_name
    int8 period_id FK
    varchar basis
    numeric value
    int2 min_service_months
    varchar status
  }
  festival_bonus_lines {
    int8 festival_bonus_id PK,FK
    int8 employee_id PK,FK
    money_bdt amount
  }
  advances {
    int8 id PK
    uuid public_id
    varchar doc_no
    int8 employee_id FK
    date doc_date
    money_bdt amount
    int8 paid_from_account_id FK
    int2 instalments
    int8 first_period_id FK
    bool is_opening
    doc_status status
    text notes
    int8 confirmed_by FK
    timestamptz confirmed_at
  }
  advance_instalments {
    int8 id PK
    int8 advance_id FK
    int8 period_id FK
    money_bdt amount_due
    money_bdt amount_recovered
    int8 payroll_line_id FK
  }
  payroll_runs {
    int8 id PK
    uuid public_id
    varchar doc_no
    int8 period_id FK
    doc_status status
    money_bdt gross_total
    money_bdt net_total
    timestamptz calculated_at
    int8 confirmed_by FK
    timestamptz confirmed_at
  }
  payroll_lines {
    int8 id PK
    int8 payroll_run_id FK
    int8 employee_id FK
    varchar cost_type
    money_bdt monthly_salary
    money_bdt overtime_amount
    money_bdt bonus_amount
    money_bdt advance_recovery
    money_bdt net_pay
    money_bdt paid_amount
    varchar notes
  }
  salary_payments {
    int8 id PK
    int8 payroll_line_id FK
    date paid_on
    int8 paid_from_account_id FK
    money_bdt amount
    int8 journal_entry_id FK
  }
  employees ||--}o salary_history : "employee_id"
  festival_bonuses ||--}o festival_bonus_lines : "festival_bonus_id"
  employees ||--}o festival_bonus_lines : "employee_id"
  employees ||--}o advances : "employee_id"
  advances ||--}o advance_instalments : "advance_id"
  payroll_runs ||--}o payroll_lines : "payroll_run_id"
  employees ||--}o payroll_lines : "employee_id"
  payroll_lines ||--}o salary_payments : "payroll_line_id"
  payroll_lines |o--}o advance_instalments : "payroll_line_id"
```

Links to other modules: `advance_instalments.period_id` → `periods`; `advances.confirmed_by` → `users`; `advances.first_period_id` → `periods`; `advances.paid_from_account_id` → `accounts`; `employees.user_id` → `users`; `festival_bonuses.period_id` → `periods`; `payroll_runs.confirmed_by` → `users`; `payroll_runs.period_id` → `periods`; `salary_payments.journal_entry_id` → `journal_entries`; `salary_payments.paid_from_account_id` → `accounts`.

## Assets & transfer

```mermaid
erDiagram
  asset_classes {
    int8 id PK
    varchar code
    varchar name_en
    varchar name_bn
    varchar default_method
    rate default_rate
    int2 default_life_months
    int8 cost_account_id FK
    int8 accum_dep_account_id FK
    int8 dep_expense_account_id FK
    bool is_factory_overhead
  }
  assets {
    int8 id PK
    uuid public_id
    varchar code
    varchar name_en
    varchar name_bn
    int8 asset_class_id FK
    varchar location_note
    date purchase_date
    money_bdt cost
    money_bdt salvage_value
    varchar method
    rate rate
    int2 life_months
    money_bdt opening_accum_dep
    varchar status
    int8 purchase_bill_id FK
  }
  depreciation_runs {
    int8 id PK
    uuid public_id
    varchar doc_no
    int8 period_id FK
    doc_status status
    money_bdt total
    int8 confirmed_by FK
    timestamptz confirmed_at
  }
  depreciation_lines {
    int8 depreciation_run_id PK,FK
    int8 asset_id PK,FK
    money_bdt opening_book_value
    money_bdt amount
  }
  asset_disposals {
    int8 id PK
    uuid public_id
    varchar doc_no
    int8 asset_id FK
    date disposal_date
    money_bdt sale_amount
    int8 received_in_account_id FK
    money_bdt book_value
    money_bdt gain_loss
    doc_status status
    int8 confirmed_by FK
    timestamptz confirmed_at
  }
  import_jobs {
    int8 id PK
    uuid public_id
    varchar import_type
    varchar file_path
    varchar original_name
    varchar status
    int4 rows_total
    int4 rows_new
    int4 rows_updated
    int4 rows_error
    varchar error_file_path
    timestamptz finished_at
  }
  import_errors {
    int8 id PK
    int8 import_job_id FK
    int4 row_no
    varchar column_name
    varchar message
  }
  export_jobs {
    int8 id PK
    uuid public_id
    varchar list_key
    jsonb filters
    varchar format
    varchar status
    int4 row_count
    varchar file_path
    timestamptz expires_at
  }
  asset_classes ||--}o assets : "asset_class_id"
  depreciation_runs ||--}o depreciation_lines : "depreciation_run_id"
  assets ||--}o depreciation_lines : "asset_id"
  assets ||--|o asset_disposals : "asset_id"
  import_jobs ||--}o import_errors : "import_job_id"
```

Links to other modules: `asset_classes.accum_dep_account_id` → `accounts`; `asset_classes.cost_account_id` → `accounts`; `asset_classes.dep_expense_account_id` → `accounts`; `asset_disposals.confirmed_by` → `users`; `asset_disposals.received_in_account_id` → `accounts`; `assets.purchase_bill_id` → `purchase_bills`; `depreciation_runs.confirmed_by` → `users`; `depreciation_runs.period_id` → `periods`.
