-- =====================================================================
-- FCM — Factory accounting & management system
-- PostgreSQL 16 schema, Version 1 (PRD v1.0, SRS, System Design)
--
-- Conventions
--   * id bigint identity PK; public_id uuid on masters and documents
--   * money numeric(18,2), qty numeric(18,3), unit cost numeric(18,4)
--   * no ON DELETE CASCADE on financial data; masters use is_active
--   * journal_lines, stock_movements, unit_events, audit_logs are append-only
--   * Laravel will reproduce this schema through migrations; this file is
--     the reference and is loaded in CI to test the database rules.
-- =====================================================================

BEGIN;

CREATE EXTENSION IF NOT EXISTS citext;

-- ---------------------------------------------------------------------
-- Domains
-- ---------------------------------------------------------------------
CREATE DOMAIN money_bdt AS numeric(18,2);
CREATE DOMAIN qty       AS numeric(18,3);
CREATE DOMAIN unit_cost AS numeric(18,4);
CREATE DOMAIN rate      AS numeric(9,4);
CREATE DOMAIN doc_status AS varchar(20)
  CHECK (VALUE IN ('draft','pending_approval','confirmed','edit_requested','cancelled'));

-- =====================================================================
-- ACCESS
-- =====================================================================
CREATE TABLE users (
  id                     bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id              uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  name                   varchar(120) NOT NULL,
  username               citext NOT NULL UNIQUE,
  phone                  varchar(15),
  email                  citext,
  password               varchar(255) NOT NULL,
  locale                 varchar(2) NOT NULL DEFAULT 'bn' CHECK (locale IN ('en','bn')),
  bangla_digits          boolean NOT NULL DEFAULT false,
  two_factor_secret      text,
  two_factor_recovery_codes text,
  two_factor_confirmed_at timestamptz,
  must_change_password   boolean NOT NULL DEFAULT true,
  is_active              boolean NOT NULL DEFAULT true,
  last_login_at          timestamptz,
  remember_token         varchar(100),
  lock_version           int NOT NULL DEFAULT 0,
  created_by             bigint REFERENCES users(id),
  updated_by             bigint REFERENCES users(id),
  created_at             timestamptz NOT NULL DEFAULT now(),
  updated_at             timestamptz NOT NULL DEFAULT now()
);

-- spatie/laravel-permission tables
CREATE TABLE permissions (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name        varchar(125) NOT NULL,
  guard_name  varchar(125) NOT NULL DEFAULT 'web',
  module      varchar(30) NOT NULL,
  description_en varchar(255),
  description_bn varchar(255),
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (name, guard_name)
);

CREATE TABLE roles (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name        varchar(125) NOT NULL,
  guard_name  varchar(125) NOT NULL DEFAULT 'web',
  name_bn     varchar(125),
  is_system   boolean NOT NULL DEFAULT false,   -- seeded roles cannot be deleted
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (name, guard_name)
);

CREATE TABLE model_has_permissions (
  permission_id bigint NOT NULL REFERENCES permissions(id),
  model_type    varchar(255) NOT NULL,
  model_id      bigint NOT NULL,
  PRIMARY KEY (permission_id, model_id, model_type)
);
CREATE INDEX model_has_permissions_model ON model_has_permissions (model_id, model_type);

CREATE TABLE model_has_roles (
  role_id     bigint NOT NULL REFERENCES roles(id),
  model_type  varchar(255) NOT NULL,
  model_id    bigint NOT NULL,
  PRIMARY KEY (role_id, model_id, model_type)
);
CREATE INDEX model_has_roles_model ON model_has_roles (model_id, model_type);

CREATE TABLE role_has_permissions (
  permission_id bigint NOT NULL REFERENCES permissions(id),
  role_id       bigint NOT NULL REFERENCES roles(id),
  PRIMARY KEY (permission_id, role_id)
);

-- own/all scope per user and permission (BR-AUT-07)
CREATE TABLE permission_scopes (
  user_id       bigint NOT NULL REFERENCES users(id),
  permission_id bigint NOT NULL REFERENCES permissions(id),
  scope         varchar(3) NOT NULL CHECK (scope IN ('own','all')),
  PRIMARY KEY (user_id, permission_id)
);

-- default scope a role gives (e.g. Salesman sees only own invoices); copied to
-- permission_scopes when the role is assigned, then editable per user
CREATE TABLE role_default_scopes (
  role_id       bigint NOT NULL REFERENCES roles(id),
  permission_id bigint NOT NULL REFERENCES permissions(id),
  scope         varchar(3) NOT NULL CHECK (scope IN ('own','all')),
  PRIMARY KEY (role_id, permission_id)
);

-- Permissions switched off for one user, even if a role grants them.
-- Set only by a System Admin; a System Admin can never be restricted (trigger below).
CREATE TABLE user_permission_denials (
  user_id       bigint NOT NULL REFERENCES users(id),
  permission_id bigint NOT NULL REFERENCES permissions(id),
  reason        varchar(255),
  denied_by     bigint NOT NULL REFERENCES users(id),
  denied_at     timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, permission_id)
);

-- optional IP allowlist per role (BR-AUT-10)
CREATE TABLE role_ip_allowlist (
  id       bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  role_id  bigint NOT NULL REFERENCES roles(id),
  cidr     cidr NOT NULL,
  note     varchar(100),
  UNIQUE (role_id, cidr)
);

CREATE TABLE login_attempts (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  username    citext NOT NULL,
  user_id     bigint REFERENCES users(id),
  ip          inet NOT NULL,
  user_agent  varchar(255),
  succeeded   boolean NOT NULL,
  reason      varchar(30),              -- bad_password, locked, 2fa_failed ...
  attempted_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX login_attempts_user_time ON login_attempts (username, attempted_at DESC);
CREATE INDEX login_attempts_ip_time   ON login_attempts (ip, attempted_at DESC);

-- =====================================================================
-- CORE
-- =====================================================================
CREATE TABLE companies (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name_en      varchar(150) NOT NULL,
  name_bn      varchar(150),
  address_en   text,
  address_bn   text,
  phone        varchar(30),
  email        citext,
  logo_path    varchar(255),
  invoice_footer_en text,
  invoice_footer_bn text,
  created_at   timestamptz NOT NULL DEFAULT now(),
  updated_at   timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE settings (
  key         varchar(80) PRIMARY KEY,
  value       jsonb NOT NULL,
  description varchar(255),
  updated_by  bigint REFERENCES users(id),
  updated_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE fiscal_years (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  code        varchar(9) NOT NULL UNIQUE,    -- 2026-27
  short_code  varchar(4) NOT NULL UNIQUE,    -- 2627, used in document numbers
  start_date  date NOT NULL,
  end_date    date NOT NULL,
  status      varchar(10) NOT NULL DEFAULT 'open' CHECK (status IN ('open','closed')),
  CHECK (end_date > start_date)
);

CREATE TABLE periods (
  id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  fiscal_year_id bigint NOT NULL REFERENCES fiscal_years(id),
  period_no      smallint NOT NULL CHECK (period_no BETWEEN 1 AND 12),
  start_date     date NOT NULL,
  end_date       date NOT NULL,
  status         varchar(10) NOT NULL DEFAULT 'open' CHECK (status IN ('open','closed')),
  closed_by      bigint REFERENCES users(id),
  closed_at      timestamptz,
  UNIQUE (fiscal_year_id, period_no),
  CHECK (end_date >= start_date)
);
CREATE INDEX periods_dates ON periods (start_date, end_date);

CREATE TABLE number_series (
  id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  doc_type       varchar(4) NOT NULL,          -- SI, PB, GRN ...
  fiscal_year_id bigint NOT NULL REFERENCES fiscal_years(id),
  prefix         varchar(6) NOT NULL,
  next_no        int NOT NULL DEFAULT 1 CHECK (next_no > 0),
  padding        smallint NOT NULL DEFAULT 5,
  UNIQUE (doc_type, fiscal_year_id)
);

CREATE TABLE attachments (
  id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id       uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  attachable_type varchar(40) NOT NULL,
  attachable_id   bigint NOT NULL,
  disk_path       varchar(255) NOT NULL,
  original_name   varchar(255) NOT NULL,
  mime_type       varchar(100) NOT NULL,
  size_bytes      int NOT NULL CHECK (size_bytes > 0),
  created_by      bigint REFERENCES users(id),
  created_at      timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX attachments_owner ON attachments (attachable_type, attachable_id);

-- Laravel database notifications
CREATE TABLE notifications (
  id              uuid PRIMARY KEY,
  type            varchar(255) NOT NULL,
  notifiable_type varchar(255) NOT NULL,
  notifiable_id   bigint NOT NULL,
  data            jsonb NOT NULL,
  read_at         timestamptz,
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX notifications_notifiable ON notifications (notifiable_type, notifiable_id, read_at);

CREATE TABLE print_templates (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  doc_type    varchar(30) NOT NULL,            -- sales_invoice, challan, payslip, label
  layout      varchar(10) NOT NULL CHECK (layout IN ('a4','thermal80','label')),
  locale      varchar(2) NOT NULL CHECK (locale IN ('en','bn')),
  view_name   varchar(120) NOT NULL,           -- Blade view used by the PDF job
  is_default  boolean NOT NULL DEFAULT true,
  UNIQUE (doc_type, layout, locale, view_name)
);

-- =====================================================================
-- AUDIT & APPROVALS
-- =====================================================================
CREATE TABLE audit_logs (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  occurred_at  timestamptz NOT NULL DEFAULT now(),
  user_id      bigint REFERENCES users(id),
  roles        text[],
  ip           inet,
  user_agent   varchar(255),
  event        varchar(40) NOT NULL,          -- login, confirm, approve, self_approve, export ...
  module       varchar(30) NOT NULL,
  subject_type varchar(40),
  subject_id   bigint,
  doc_no       varchar(20),
  changes      jsonb,                         -- {field: [old, new]}
  reason       text,
  prev_hash    char(64) NOT NULL,
  hash         char(64) NOT NULL UNIQUE
);
CREATE INDEX audit_logs_time    ON audit_logs (occurred_at DESC);
CREATE INDEX audit_logs_user    ON audit_logs (user_id, occurred_at DESC);
CREATE INDEX audit_logs_subject ON audit_logs (subject_type, subject_id);

CREATE TABLE approval_requests (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id     uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  action        varchar(50) NOT NULL,         -- sales_invoice.edit, stock_adjustment.post, period.reopen ...
  subject_type  varchar(40) NOT NULL,
  subject_id    bigint NOT NULL,
  payload       jsonb NOT NULL,               -- the change to replay on approval
  reason        text NOT NULL,
  status        varchar(15) NOT NULL DEFAULT 'pending'
                CHECK (status IN ('pending','approved','rejected','withdrawn','self_approved')),
  requested_by  bigint NOT NULL REFERENCES users(id),
  requested_at  timestamptz NOT NULL DEFAULT now(),
  decided_by    bigint REFERENCES users(id),
  decided_at    timestamptz,
  decision_note text,
  CHECK (status = 'self_approved' OR decided_by IS NULL OR decided_by <> requested_by)  -- BR-APR-04
);
CREATE INDEX approval_requests_pending ON approval_requests (status, requested_at) WHERE status = 'pending';
CREATE INDEX approval_requests_subject ON approval_requests (subject_type, subject_id);

-- =====================================================================
-- PARTIES
-- =====================================================================
CREATE TABLE parties (
  id                 bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id          uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  code               varchar(20) NOT NULL UNIQUE,
  name_en            varchar(150) NOT NULL,
  name_bn            varchar(150),
  party_type         varchar(10) NOT NULL CHECK (party_type IN ('customer','supplier','both')),
  customer_category  varchar(10) CHECK (customer_category IN ('wholesale','retail')),
  phone              varchar(15) CHECK (phone ~ '^01[3-9][0-9]{8}$'),
  address            text,
  contact_person     varchar(100),
  credit_limit       money_bdt NOT NULL DEFAULT 0 CHECK (credit_limit >= 0),
  payment_terms_days int NOT NULL DEFAULT 0 CHECK (payment_terms_days >= 0),
  notes              text,
  is_walk_in         boolean NOT NULL DEFAULT false,
  is_active          boolean NOT NULL DEFAULT true,
  lock_version       int NOT NULL DEFAULT 0,
  created_by         bigint REFERENCES users(id),
  updated_by         bigint REFERENCES users(id),
  created_at         timestamptz NOT NULL DEFAULT now(),
  updated_at         timestamptz NOT NULL DEFAULT now(),
  CHECK (party_type = 'supplier' OR customer_category IS NOT NULL)
);
CREATE UNIQUE INDEX parties_phone_active ON parties (phone) WHERE is_active AND phone IS NOT NULL;
CREATE UNIQUE INDEX parties_one_walk_in ON parties (is_walk_in) WHERE is_walk_in;
CREATE INDEX parties_name ON parties (lower(name_en));

-- =====================================================================
-- PAYROLL — employees (needed by the ledger)
-- =====================================================================
CREATE TABLE employees (
  id                 bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id          uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  code               varchar(20) NOT NULL UNIQUE,
  name_en            varchar(120) NOT NULL,
  name_bn            varchar(120),
  section            varchar(15) NOT NULL
                     CHECK (section IN ('cutting','sewing','packaging','store','office','sales','driver')),
  cost_type          varchar(15) NOT NULL CHECK (cost_type IN ('production','admin','selling')),
  join_date          date NOT NULL,
  phone_encrypted    text,
  nid_encrypted      text,
  payment_method     varchar(10) NOT NULL DEFAULT 'cash' CHECK (payment_method IN ('cash','bank','bkash','nagad')),
  user_id            bigint UNIQUE REFERENCES users(id),
  is_active          boolean NOT NULL DEFAULT true,
  lock_version       int NOT NULL DEFAULT 0,
  created_by         bigint REFERENCES users(id),
  updated_by         bigint REFERENCES users(id),
  created_at         timestamptz NOT NULL DEFAULT now(),
  updated_at         timestamptz NOT NULL DEFAULT now()
);

-- =====================================================================
-- ACCOUNTING — chart of accounts and journal
-- =====================================================================
CREATE TABLE accounts (
  id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  code           varchar(20) NOT NULL UNIQUE,
  name_en        varchar(120) NOT NULL,
  name_bn        varchar(120),
  account_group  varchar(15) NOT NULL
                 CHECK (account_group IN ('asset','liability','equity','income','cost_of_sales','expense')),
  parent_id      bigint REFERENCES accounts(id),
  is_header      boolean NOT NULL DEFAULT false,     -- groups children, takes no postings
  system_key     varchar(40) UNIQUE,                 -- AR_CONTROL, FG_STOCK, WIP ...
  is_control     boolean NOT NULL DEFAULT false,     -- no manual journals (BR-ACC-03)
  cash_kind      varchar(10) CHECK (cash_kind IN ('cash','bank','bkash','nagad')),
  bank_name      varchar(80),
  bank_account_no varchar(40),
  is_active      boolean NOT NULL DEFAULT true,
  created_at     timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now(),
  CHECK (cash_kind IS NULL OR account_group = 'asset')
);
CREATE INDEX accounts_parent ON accounts (parent_id);

CREATE TABLE journal_entries (
  id                bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  entry_date        date NOT NULL,
  period_id         bigint NOT NULL REFERENCES periods(id),
  source_type       varchar(40) NOT NULL,
  source_id         bigint NOT NULL,
  source_version    int NOT NULL DEFAULT 1,
  reverses_entry_id bigint UNIQUE REFERENCES journal_entries(id),
  narration         text,
  posted_by         bigint NOT NULL REFERENCES users(id),
  posted_at         timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX journal_entries_source ON journal_entries (source_type, source_id);
CREATE INDEX journal_entries_date   ON journal_entries (entry_date);

CREATE TABLE journal_lines (
  id               bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  journal_entry_id bigint NOT NULL REFERENCES journal_entries(id),
  account_id       bigint NOT NULL REFERENCES accounts(id),
  party_id         bigint REFERENCES parties(id),
  employee_id      bigint REFERENCES employees(id),
  debit            money_bdt NOT NULL DEFAULT 0 CHECK (debit  >= 0),
  credit           money_bdt NOT NULL DEFAULT 0 CHECK (credit >= 0),
  line_memo        varchar(255),
  CHECK (debit = 0 OR credit = 0),
  CHECK (debit > 0 OR credit > 0)
);
CREATE INDEX journal_lines_entry   ON journal_lines (journal_entry_id);
CREATE INDEX journal_lines_account ON journal_lines (account_id, journal_entry_id);
CREATE INDEX journal_lines_party   ON journal_lines (party_id) WHERE party_id IS NOT NULL;
CREATE INDEX journal_lines_employee ON journal_lines (employee_id) WHERE employee_id IS NOT NULL;

-- Fast party balance lists; rebuilt from journal_lines if ever in doubt
CREATE TABLE party_balances (
  party_id   bigint PRIMARY KEY REFERENCES parties(id),
  receivable money_bdt NOT NULL DEFAULT 0,
  payable    money_bdt NOT NULL DEFAULT 0,
  balance    money_bdt GENERATED ALWAYS AS (receivable - payable) STORED,
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE party_opening_balances (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  party_id     bigint NOT NULL UNIQUE REFERENCES parties(id),
  side         varchar(10) NOT NULL CHECK (side IN ('receivable','payable')),
  amount       money_bdt NOT NULL CHECK (amount > 0),
  as_of_date   date NOT NULL,
  journal_entry_id bigint REFERENCES journal_entries(id),
  created_by   bigint REFERENCES users(id),
  created_at   timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE contra_settlements (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id    uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no       varchar(20) UNIQUE,
  doc_date     date NOT NULL,
  party_id     bigint NOT NULL REFERENCES parties(id),
  amount       money_bdt NOT NULL CHECK (amount > 0),
  status       doc_status NOT NULL DEFAULT 'draft',
  notes        text,
  lock_version int NOT NULL DEFAULT 0,
  created_by   bigint REFERENCES users(id),
  updated_by   bigint REFERENCES users(id),
  created_at   timestamptz NOT NULL DEFAULT now(),
  updated_at   timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE vouchers (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id    uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  voucher_type varchar(10) NOT NULL CHECK (voucher_type IN ('journal','payment','receipt','contra')),
  doc_no       varchar(20) UNIQUE,
  doc_date     date NOT NULL,
  status       doc_status NOT NULL DEFAULT 'draft',
  narration    text,
  lock_version int NOT NULL DEFAULT 0,
  created_by   bigint REFERENCES users(id),
  updated_by   bigint REFERENCES users(id),
  confirmed_by bigint REFERENCES users(id),
  confirmed_at timestamptz,
  created_at   timestamptz NOT NULL DEFAULT now(),
  updated_at   timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE voucher_lines (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  voucher_id  bigint NOT NULL REFERENCES vouchers(id),
  line_no     int NOT NULL,
  account_id  bigint NOT NULL REFERENCES accounts(id),
  debit       money_bdt NOT NULL DEFAULT 0 CHECK (debit  >= 0),
  credit      money_bdt NOT NULL DEFAULT 0 CHECK (credit >= 0),
  line_memo   varchar(255),
  UNIQUE (voucher_id, line_no),
  CHECK (debit = 0 OR credit = 0)
);

CREATE TABLE bank_reconciliations (
  id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  account_id      bigint NOT NULL REFERENCES accounts(id),
  statement_date  date NOT NULL,
  statement_balance money_bdt NOT NULL,
  status          varchar(10) NOT NULL DEFAULT 'open' CHECK (status IN ('open','completed')),
  created_by      bigint REFERENCES users(id),
  created_at      timestamptz NOT NULL DEFAULT now(),
  UNIQUE (account_id, statement_date)
);

CREATE TABLE bank_reconciliation_lines (
  bank_reconciliation_id bigint NOT NULL REFERENCES bank_reconciliations(id),
  journal_line_id        bigint NOT NULL UNIQUE REFERENCES journal_lines(id),
  cleared_on             date NOT NULL,
  PRIMARY KEY (bank_reconciliation_id, journal_line_id)
);

CREATE TABLE expense_categories (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  code        varchar(20) NOT NULL UNIQUE,
  name_en     varchar(100) NOT NULL,
  name_bn     varchar(100),
  account_id  bigint NOT NULL REFERENCES accounts(id),
  cost_class  varchar(20) NOT NULL CHECK (cost_class IN ('factory_overhead','selling','administrative')),
  is_active   boolean NOT NULL DEFAULT true
);

-- =====================================================================
-- CATALOG
-- =====================================================================
CREATE TABLE item_categories (
  id         bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  code       varchar(20) NOT NULL UNIQUE,
  name_en    varchar(100) NOT NULL,
  name_bn    varchar(100),
  parent_id  bigint REFERENCES item_categories(id),
  is_active  boolean NOT NULL DEFAULT true
);

-- Every stock-keeping thing: raw fabric, yarn, accessories and each finished variant
CREATE TABLE items (
  id                  bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id           uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  code                varchar(40) NOT NULL UNIQUE,
  name_en             varchar(150) NOT NULL,
  name_bn             varchar(150),
  kind                varchar(12) NOT NULL CHECK (kind IN ('raw','accessory','finished')),
  category_id         bigint REFERENCES item_categories(id),
  stock_uom           varchar(10) NOT NULL CHECK (stock_uom IN ('kg','pcs','m','yd','roll','box')),
  purchase_uom        varchar(10) CHECK (purchase_uom IN ('kg','pcs','m','yd','roll','box')),
  purchase_conversion qty NOT NULL DEFAULT 1 CHECK (purchase_conversion > 0),   -- stock units per purchase unit
  reorder_level       qty NOT NULL DEFAULT 0 CHECK (reorder_level >= 0),
  is_serial_tracked   boolean NOT NULL DEFAULT false,
  is_active           boolean NOT NULL DEFAULT true,
  lock_version        int NOT NULL DEFAULT 0,
  created_by          bigint REFERENCES users(id),
  updated_by          bigint REFERENCES users(id),
  created_at          timestamptz NOT NULL DEFAULT now(),
  updated_at          timestamptz NOT NULL DEFAULT now(),
  CHECK (kind <> 'finished' OR (stock_uom = 'pcs' AND is_serial_tracked))
);
CREATE INDEX items_kind ON items (kind) WHERE is_active;

CREATE TABLE products (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id     uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  code          varchar(20) NOT NULL UNIQUE,        -- SC, CU, BS ...
  name_en       varchar(120) NOT NULL,
  name_bn       varchar(120),
  category_id   bigint REFERENCES item_categories(id),
  description_en text,
  description_bn text,
  is_outsourced boolean NOT NULL DEFAULT false,     -- mattresses
  is_active     boolean NOT NULL DEFAULT true,
  created_by    bigint REFERENCES users(id),
  updated_by    bigint REFERENCES users(id),
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE product_images (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  product_id  bigint NOT NULL REFERENCES products(id),
  path        varchar(255) NOT NULL,
  sort_order  smallint NOT NULL DEFAULT 0,
  alt_en      varchar(150),
  alt_bn      varchar(150)
);

CREATE TABLE attributes (
  id       bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  code     varchar(20) NOT NULL UNIQUE,              -- fabric, size, colour
  name_en  varchar(60) NOT NULL,
  name_bn  varchar(60)
);

CREATE TABLE attribute_values (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  attribute_id  bigint NOT NULL REFERENCES attributes(id),
  code          varchar(20) NOT NULL,                -- TUR, 3S, BLU
  name_en       varchar(60) NOT NULL,
  name_bn       varchar(60),
  sort_order    smallint NOT NULL DEFAULT 0,
  UNIQUE (attribute_id, code)
);

CREATE TABLE variants (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id   uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  product_id  bigint NOT NULL REFERENCES products(id),
  item_id     bigint NOT NULL UNIQUE REFERENCES items(id),   -- the stock item for this variant
  sku         varchar(40) NOT NULL UNIQUE,                    -- SC-TUR-3S-BLU
  is_custom   boolean NOT NULL DEFAULT false,
  labour_fabric_kg qty,                                       -- BOM fabric kg cached for costing
  is_active   boolean NOT NULL DEFAULT true,
  created_by  bigint REFERENCES users(id),
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX variants_product ON variants (product_id);

CREATE TABLE variant_attribute_values (
  variant_id         bigint NOT NULL REFERENCES variants(id),
  attribute_value_id bigint NOT NULL REFERENCES attribute_values(id),
  PRIMARY KEY (variant_id, attribute_value_id)
);

CREATE TABLE product_sets (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id   uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  sku         varchar(40) NOT NULL UNIQUE,                    -- SET-TUR-311
  name_en     varchar(150) NOT NULL,
  name_bn     varchar(150),
  is_active   boolean NOT NULL DEFAULT true,
  created_by  bigint REFERENCES users(id),
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE product_set_components (
  set_id      bigint NOT NULL REFERENCES product_sets(id),
  variant_id  bigint NOT NULL REFERENCES variants(id),
  qty         qty NOT NULL CHECK (qty > 0 AND qty = trunc(qty)),
  PRIMARY KEY (set_id, variant_id)
);

CREATE TABLE boms (
  id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  variant_id      bigint NOT NULL REFERENCES variants(id),
  version         int NOT NULL,
  effective_from  date NOT NULL,
  fabric_kg       qty NOT NULL CHECK (fabric_kg >= 0),        -- drives labour/overhead allocation
  notes           text,
  created_by      bigint REFERENCES users(id),
  created_at      timestamptz NOT NULL DEFAULT now(),
  UNIQUE (variant_id, version),
  UNIQUE (variant_id, effective_from)
);

CREATE TABLE bom_lines (
  id       bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  bom_id   bigint NOT NULL REFERENCES boms(id),
  item_id  bigint NOT NULL REFERENCES items(id),
  qty      qty NOT NULL CHECK (qty > 0),                       -- in the item's stock_uom per finished unit
  UNIQUE (bom_id, item_id)
);

-- Price versions: the current price is the latest effective_from <= today
CREATE TABLE prices (
  id               bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  variant_id       bigint REFERENCES variants(id),
  set_id           bigint REFERENCES product_sets(id),
  wholesale_price  money_bdt NOT NULL CHECK (wholesale_price > 0),
  retail_price     money_bdt NOT NULL CHECK (retail_price > 0),
  effective_from   date NOT NULL,
  reason           varchar(255),
  created_by       bigint REFERENCES users(id),
  created_at       timestamptz NOT NULL DEFAULT now(),
  CHECK (num_nonnulls(variant_id, set_id) = 1)
);
CREATE UNIQUE INDEX prices_variant_date ON prices (variant_id, effective_from) WHERE variant_id IS NOT NULL;
CREATE UNIQUE INDEX prices_set_date     ON prices (set_id, effective_from)     WHERE set_id IS NOT NULL;

-- Custom-size pricing per product and fabric (BR-PRC-05)
CREATE TABLE custom_size_rates (
  id                 bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  product_id         bigint NOT NULL REFERENCES products(id),
  fabric_value_id    bigint NOT NULL REFERENCES attribute_values(id),
  rate_per_sqft      money_bdt NOT NULL CHECK (rate_per_sqft > 0),
  minimum_price      money_bdt NOT NULL DEFAULT 0,
  fabric_kg_per_sqft qty NOT NULL CHECK (fabric_kg_per_sqft > 0),
  effective_from     date NOT NULL,
  UNIQUE (product_id, fabric_value_id, effective_from)
);

-- =====================================================================
-- INVENTORY
-- =====================================================================
CREATE TABLE locations (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  code        varchar(20) NOT NULL UNIQUE,
  name_en     varchar(80) NOT NULL,
  name_bn     varchar(80),
  kind        varchar(12) NOT NULL CHECK (kind IN ('warehouse','wip','vehicle','damaged','provider')),
  party_id    bigint REFERENCES parties(id),          -- for kind = provider
  is_active   boolean NOT NULL DEFAULT true,
  CHECK (kind <> 'provider' OR party_id IS NOT NULL)
);

CREATE TABLE stock_movements (
  id                   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  movement_date        date NOT NULL,
  item_id              bigint NOT NULL REFERENCES items(id),
  location_id          bigint NOT NULL REFERENCES locations(id),
  qty_in               qty NOT NULL DEFAULT 0 CHECK (qty_in  >= 0),
  qty_out              qty NOT NULL DEFAULT 0 CHECK (qty_out >= 0),
  unit_cost            unit_cost NOT NULL CHECK (unit_cost >= 0),
  value                money_bdt NOT NULL,                  -- + in, - out
  source_type          varchar(40) NOT NULL,
  source_id            bigint NOT NULL,
  source_line_id       bigint,
  source_version       int NOT NULL DEFAULT 1,
  reverses_movement_id bigint UNIQUE REFERENCES stock_movements(id),
  created_by           bigint REFERENCES users(id),
  created_at           timestamptz NOT NULL DEFAULT now(),
  CHECK ((qty_in > 0 AND qty_out = 0) OR (qty_out > 0 AND qty_in = 0) OR (qty_in = 0 AND qty_out = 0 AND value <> 0))
);
CREATE INDEX stock_movements_item_loc_date ON stock_movements (item_id, location_id, movement_date);
CREATE INDEX stock_movements_source        ON stock_movements (source_type, source_id);

CREATE TABLE stock_balances (
  item_id      bigint NOT NULL REFERENCES items(id),
  location_id  bigint NOT NULL REFERENCES locations(id),
  qty_on_hand  qty NOT NULL DEFAULT 0 CHECK (qty_on_hand >= 0),          -- BR-INV-03
  avg_cost     unit_cost NOT NULL DEFAULT 0,
  value        money_bdt NOT NULL DEFAULT 0,
  updated_at   timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (item_id, location_id)
);

CREATE TABLE unit_serial_counters (
  variant_id  bigint NOT NULL REFERENCES variants(id),
  yymm        char(4) NOT NULL,
  last_no     int NOT NULL DEFAULT 0,
  PRIMARY KEY (variant_id, yymm)
);

-- One row per physical finished piece
CREATE TABLE units (
  id                   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  serial               varchar(40) NOT NULL UNIQUE,            -- SC-TUR-3S-2612-000101
  variant_id           bigint NOT NULL REFERENCES variants(id),
  status               varchar(12) NOT NULL
                       CHECK (status IN ('in_stock','in_van','sold','damaged','at_provider','written_off')),
  location_id          bigint REFERENCES locations(id),
  unit_cost            unit_cost NOT NULL,
  produced_by_type     varchar(40) NOT NULL,                   -- production_entry, outsource_receive, opening
  produced_by_id       bigint NOT NULL,
  produced_on          date NOT NULL,
  sold_invoice_line_id bigint,                                 -- FK added after sales tables
  label_printed_count  smallint NOT NULL DEFAULT 0,
  created_at           timestamptz NOT NULL DEFAULT now(),
  updated_at           timestamptz NOT NULL DEFAULT now(),
  CHECK ((status IN ('sold','written_off')) = (location_id IS NULL))
);
CREATE INDEX units_variant_status ON units (variant_id, status);
CREATE INDEX units_location ON units (location_id) WHERE location_id IS NOT NULL;

CREATE TABLE unit_events (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  unit_id      bigint NOT NULL REFERENCES units(id),
  event        varchar(20) NOT NULL,             -- created, loaded, sold, returned, damaged, revalued, label_printed
  from_status  varchar(12),
  to_status    varchar(12),
  old_cost     unit_cost,
  new_cost     unit_cost,
  source_type  varchar(40) NOT NULL,
  source_id    bigint NOT NULL,
  user_id      bigint REFERENCES users(id),
  at           timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX unit_events_unit ON unit_events (unit_id, at);

CREATE TABLE stock_adjustments (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id     uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no        varchar(20) UNIQUE,
  doc_date      date NOT NULL,
  location_id   bigint NOT NULL REFERENCES locations(id),
  reason        varchar(15) NOT NULL CHECK (reason IN ('damage','wastage','count','van_missing','other')),
  source_type   varchar(40),                     -- stock_count, van_trip when generated
  source_id     bigint,
  status        doc_status NOT NULL DEFAULT 'draft',
  total_value   money_bdt NOT NULL DEFAULT 0,
  notes         text,
  lock_version  int NOT NULL DEFAULT 0,
  created_by    bigint REFERENCES users(id),
  updated_by    bigint REFERENCES users(id),
  confirmed_by  bigint REFERENCES users(id),
  confirmed_at  timestamptz,
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE stock_adjustment_lines (
  id                  bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  stock_adjustment_id bigint NOT NULL REFERENCES stock_adjustments(id),
  line_no             int NOT NULL,
  item_id             bigint NOT NULL REFERENCES items(id),
  qty_change          qty NOT NULL CHECK (qty_change <> 0),     -- + gain, - loss
  unit_cost           unit_cost,
  UNIQUE (stock_adjustment_id, line_no)
);

CREATE TABLE stock_adjustment_line_units (
  line_id  bigint NOT NULL REFERENCES stock_adjustment_lines(id),
  unit_id  bigint NOT NULL REFERENCES units(id),
  PRIMARY KEY (line_id, unit_id)
);

CREATE TABLE stock_counts (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id     uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no        varchar(20) UNIQUE,
  count_date    date NOT NULL,
  location_id   bigint NOT NULL REFERENCES locations(id),
  status        varchar(12) NOT NULL DEFAULT 'open' CHECK (status IN ('open','counted','posted','cancelled')),
  stock_adjustment_id bigint REFERENCES stock_adjustments(id),
  created_by    bigint REFERENCES users(id),
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE stock_count_lines (
  id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  stock_count_id  bigint NOT NULL REFERENCES stock_counts(id),
  item_id         bigint NOT NULL REFERENCES items(id),
  system_qty      qty NOT NULL,                  -- frozen when the sheet is created
  counted_qty     qty,
  UNIQUE (stock_count_id, item_id)
);

CREATE TABLE stock_count_scans (
  stock_count_id  bigint NOT NULL REFERENCES stock_counts(id),
  unit_id         bigint NOT NULL REFERENCES units(id),
  scanned_by      bigint REFERENCES users(id),
  scanned_at      timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (stock_count_id, unit_id)
);

-- =====================================================================
-- PURCHASE
-- =====================================================================
CREATE TABLE purchase_orders (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id     uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no        varchar(20) UNIQUE,
  doc_date      date NOT NULL,
  party_id      bigint NOT NULL REFERENCES parties(id),
  expected_date date,
  status        varchar(20) NOT NULL DEFAULT 'draft'
                CHECK (status IN ('draft','confirmed','partly_received','received','closed','cancelled')),
  total         money_bdt NOT NULL DEFAULT 0,
  notes         text,
  lock_version  int NOT NULL DEFAULT 0,
  created_by    bigint REFERENCES users(id),
  updated_by    bigint REFERENCES users(id),
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE purchase_order_lines (
  id                bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  purchase_order_id bigint NOT NULL REFERENCES purchase_orders(id),
  line_no           int NOT NULL,
  item_id           bigint NOT NULL REFERENCES items(id),
  qty               qty NOT NULL CHECK (qty > 0),
  rate              unit_cost NOT NULL CHECK (rate >= 0),
  received_qty      qty NOT NULL DEFAULT 0,
  UNIQUE (purchase_order_id, line_no)
);

CREATE TABLE grns (
  id                bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id         uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no            varchar(20) UNIQUE,
  doc_date          date NOT NULL,
  party_id          bigint NOT NULL REFERENCES parties(id),
  purchase_order_id bigint REFERENCES purchase_orders(id),
  location_id       bigint NOT NULL REFERENCES locations(id),
  status            doc_status NOT NULL DEFAULT 'draft',
  billed            boolean NOT NULL DEFAULT false,
  supplier_challan_no varchar(40),
  allocation_basis  varchar(5) NOT NULL DEFAULT 'qty' CHECK (allocation_basis IN ('value','qty')),  -- qty = by kg
  charges_total     money_bdt NOT NULL DEFAULT 0,
  notes             text,
  lock_version      int NOT NULL DEFAULT 0,
  created_by        bigint REFERENCES users(id),
  updated_by        bigint REFERENCES users(id),
  confirmed_by      bigint REFERENCES users(id),
  confirmed_at      timestamptz,
  created_at        timestamptz NOT NULL DEFAULT now(),
  updated_at        timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE grn_lines (
  id                    bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  grn_id                bigint NOT NULL REFERENCES grns(id),
  line_no               int NOT NULL,
  item_id               bigint NOT NULL REFERENCES items(id),
  purchase_order_line_id bigint REFERENCES purchase_order_lines(id),
  qty                   qty NOT NULL CHECK (qty > 0),             -- in stock_uom
  provisional_rate      unit_cost NOT NULL CHECK (provisional_rate >= 0),
  landed_cost           money_bdt NOT NULL DEFAULT 0 CHECK (landed_cost >= 0),   -- share of grn_charges
  UNIQUE (grn_id, line_no)
);

-- Transport and other costs of bringing goods in, recorded when they arrive.
-- Added to the stock cost of the GRN lines (landed cost). Paid in cash on the
-- spot (paid_from_account_id) or owed to a transporter party (paid_to_party_id).
CREATE TABLE grn_charges (
  id                   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  grn_id               bigint NOT NULL REFERENCES grns(id),
  charge_type          varchar(15) NOT NULL CHECK (charge_type IN ('transport','loading','other')),
  description          varchar(255),
  amount               money_bdt NOT NULL CHECK (amount > 0),
  paid_to_party_id     bigint REFERENCES parties(id),     -- transporter, if on credit
  paid_from_account_id bigint REFERENCES accounts(id),    -- cash/bank/bKash, if paid now
  CHECK (num_nonnulls(paid_to_party_id, paid_from_account_id) = 1)
);

CREATE TABLE purchase_bills (
  id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id       uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no          varchar(20) UNIQUE,
  doc_date        date NOT NULL,
  party_id        bigint NOT NULL REFERENCES parties(id),
  supplier_bill_no varchar(40),
  is_direct       boolean NOT NULL DEFAULT false,    -- no GRN (BR-PUR-04)
  location_id     bigint REFERENCES locations(id),   -- for direct stock bills
  status          doc_status NOT NULL DEFAULT 'draft',
  version         int NOT NULL DEFAULT 1,
  allocation_basis varchar(5) NOT NULL DEFAULT 'value' CHECK (allocation_basis IN ('value','qty')),
  subtotal        money_bdt NOT NULL DEFAULT 0,
  charges_total   money_bdt NOT NULL DEFAULT 0,
  grand_total     money_bdt NOT NULL DEFAULT 0,
  paid_total      money_bdt NOT NULL DEFAULT 0,
  due_date        date,
  notes           text,
  lock_version    int NOT NULL DEFAULT 0,
  created_by      bigint REFERENCES users(id),
  updated_by      bigint REFERENCES users(id),
  confirmed_by    bigint REFERENCES users(id),
  confirmed_at    timestamptz,
  cancelled_by    bigint REFERENCES users(id),
  cancelled_at    timestamptz,
  cancel_reason   text,
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now(),
  CHECK (NOT is_direct OR location_id IS NOT NULL)
);
CREATE INDEX purchase_bills_party ON purchase_bills (party_id, doc_date);

CREATE TABLE purchase_bill_grns (
  purchase_bill_id bigint NOT NULL REFERENCES purchase_bills(id),
  grn_id           bigint NOT NULL REFERENCES grns(id),
  PRIMARY KEY (purchase_bill_id, grn_id)
);

CREATE TABLE purchase_bill_lines (
  id                bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  purchase_bill_id  bigint NOT NULL REFERENCES purchase_bills(id),
  line_no           int NOT NULL,
  item_id           bigint REFERENCES items(id),           -- stock line
  expense_account_id bigint REFERENCES accounts(id),       -- non-stock line
  grn_line_id       bigint REFERENCES grn_lines(id),
  description       varchar(255),
  qty               qty NOT NULL CHECK (qty > 0),
  rate              unit_cost NOT NULL CHECK (rate >= 0),
  landed_cost       money_bdt NOT NULL DEFAULT 0,          -- share of charges
  line_total        money_bdt NOT NULL,
  UNIQUE (purchase_bill_id, line_no),
  CHECK (num_nonnulls(item_id, expense_account_id) = 1)
);

CREATE TABLE purchase_bill_charges (
  id                bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  purchase_bill_id  bigint NOT NULL REFERENCES purchase_bills(id),
  charge_type       varchar(15) NOT NULL CHECK (charge_type IN ('transport','loading','other')),
  description       varchar(255),
  amount            money_bdt NOT NULL CHECK (amount > 0),
  paid_to_party_id  bigint REFERENCES parties(id),   -- null = on the supplier's bill
  paid_from_account_id bigint REFERENCES accounts(id) -- set when paid in cash at once
);

CREATE TABLE purchase_returns (
  id               bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id        uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no           varchar(20) UNIQUE,
  doc_date         date NOT NULL,
  party_id         bigint NOT NULL REFERENCES parties(id),
  purchase_bill_id bigint REFERENCES purchase_bills(id),
  location_id      bigint NOT NULL REFERENCES locations(id),
  status           doc_status NOT NULL DEFAULT 'draft',
  total            money_bdt NOT NULL DEFAULT 0,
  reason           text,
  lock_version     int NOT NULL DEFAULT 0,
  created_by       bigint REFERENCES users(id),
  updated_by       bigint REFERENCES users(id),
  confirmed_by     bigint REFERENCES users(id),
  confirmed_at     timestamptz,
  created_at       timestamptz NOT NULL DEFAULT now(),
  updated_at       timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE purchase_return_lines (
  id                  bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  purchase_return_id  bigint NOT NULL REFERENCES purchase_returns(id),
  line_no             int NOT NULL,
  item_id             bigint NOT NULL REFERENCES items(id),
  purchase_bill_line_id bigint REFERENCES purchase_bill_lines(id),
  qty                 qty NOT NULL CHECK (qty > 0),
  rate                unit_cost NOT NULL,
  UNIQUE (purchase_return_id, line_no)
);

CREATE TABLE supplier_payments (
  id               bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id        uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no           varchar(20) UNIQUE,
  doc_date         date NOT NULL,
  party_id         bigint NOT NULL REFERENCES parties(id),
  paid_from_account_id bigint NOT NULL REFERENCES accounts(id),
  method           varchar(10) NOT NULL CHECK (method IN ('cash','bank','bkash','nagad','cheque')),
  cheque_no        varchar(30),
  cheque_date      date,
  amount           money_bdt NOT NULL CHECK (amount > 0),
  status           doc_status NOT NULL DEFAULT 'draft',
  notes            text,
  lock_version     int NOT NULL DEFAULT 0,
  created_by       bigint REFERENCES users(id),
  updated_by       bigint REFERENCES users(id),
  confirmed_by     bigint REFERENCES users(id),
  confirmed_at     timestamptz,
  created_at       timestamptz NOT NULL DEFAULT now(),
  updated_at       timestamptz NOT NULL DEFAULT now(),
  CHECK (method <> 'cheque' OR cheque_no IS NOT NULL)
);

CREATE TABLE payment_allocations (
  id                  bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  supplier_payment_id bigint NOT NULL REFERENCES supplier_payments(id),
  purchase_bill_id    bigint NOT NULL REFERENCES purchase_bills(id),
  amount              money_bdt NOT NULL CHECK (amount > 0),
  UNIQUE (supplier_payment_id, purchase_bill_id)
);

-- =====================================================================
-- PRODUCTION & OUTSOURCING
-- =====================================================================
CREATE TABLE material_issues (
  id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id       uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no          varchar(20) UNIQUE,
  doc_date        date NOT NULL,
  from_location_id bigint NOT NULL REFERENCES locations(id),
  to_location_id  bigint NOT NULL REFERENCES locations(id),   -- the WIP floor
  sales_order_id  bigint,                                     -- FK added after sales tables
  status          doc_status NOT NULL DEFAULT 'draft',
  notes           text,
  lock_version    int NOT NULL DEFAULT 0,
  created_by      bigint REFERENCES users(id),
  updated_by      bigint REFERENCES users(id),
  confirmed_by    bigint REFERENCES users(id),
  confirmed_at    timestamptz,
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE material_issue_lines (
  id                bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  material_issue_id bigint NOT NULL REFERENCES material_issues(id),
  line_no           int NOT NULL,
  item_id           bigint NOT NULL REFERENCES items(id),
  qty               qty NOT NULL CHECK (qty > 0),
  unit_cost         unit_cost,                             -- set at confirm
  UNIQUE (material_issue_id, line_no)
);

CREATE TABLE production_entries (
  id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id       uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no          varchar(20) UNIQUE,
  doc_date        date NOT NULL,
  wip_location_id bigint NOT NULL REFERENCES locations(id),
  to_location_id  bigint NOT NULL REFERENCES locations(id),   -- main warehouse
  batch_no        varchar(30),
  status          doc_status NOT NULL DEFAULT 'draft',
  notes           text,
  lock_version    int NOT NULL DEFAULT 0,
  created_by      bigint REFERENCES users(id),
  updated_by      bigint REFERENCES users(id),
  confirmed_by    bigint REFERENCES users(id),
  confirmed_at    timestamptz,
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE production_entry_lines (
  id                  bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  production_entry_id bigint NOT NULL REFERENCES production_entries(id),
  line_no             int NOT NULL,
  variant_id          bigint NOT NULL REFERENCES variants(id),
  qty                 qty NOT NULL CHECK (qty > 0 AND qty = trunc(qty)),
  bom_id              bigint REFERENCES boms(id),
  fabric_kg_per_unit  qty,                                -- actual kg for custom sizes
  sales_order_line_id bigint,                             -- FK added after sales tables
  standard_unit_cost  unit_cost,                          -- set at confirm
  UNIQUE (production_entry_id, line_no)
);

CREATE TABLE wastage_entries (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id     uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no        varchar(20) UNIQUE,
  doc_date      date NOT NULL,
  location_id   bigint NOT NULL REFERENCES locations(id),
  item_id       bigint NOT NULL REFERENCES items(id),
  qty           qty NOT NULL CHECK (qty > 0),
  reason        varchar(255) NOT NULL,
  status        doc_status NOT NULL DEFAULT 'draft',
  created_by    bigint REFERENCES users(id),
  confirmed_by  bigint REFERENCES users(id),
  confirmed_at  timestamptz,
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE provider_rates (
  id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  party_id       bigint NOT NULL REFERENCES parties(id),
  variant_id     bigint REFERENCES variants(id),          -- null = all outsourced variants
  labour_rate    money_bdt NOT NULL CHECK (labour_rate >= 0),
  effective_from date NOT NULL,
  created_by     bigint REFERENCES users(id),
  created_at     timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX provider_rates_uniq ON provider_rates (party_id, COALESCE(variant_id, 0), effective_from);

CREATE TABLE outsource_sends (
  id               bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id        uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no           varchar(20) UNIQUE,
  doc_date         date NOT NULL,
  party_id         bigint NOT NULL REFERENCES parties(id),
  from_location_id bigint NOT NULL REFERENCES locations(id),
  provider_location_id bigint NOT NULL REFERENCES locations(id),
  status           doc_status NOT NULL DEFAULT 'draft',
  notes            text,
  lock_version     int NOT NULL DEFAULT 0,
  created_by       bigint REFERENCES users(id),
  confirmed_by     bigint REFERENCES users(id),
  confirmed_at     timestamptz,
  created_at       timestamptz NOT NULL DEFAULT now(),
  updated_at       timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE outsource_send_lines (
  id                bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  outsource_send_id bigint NOT NULL REFERENCES outsource_sends(id),
  line_no           int NOT NULL,
  item_id           bigint NOT NULL REFERENCES items(id),
  qty               qty NOT NULL CHECK (qty > 0),
  UNIQUE (outsource_send_id, line_no)
);

CREATE TABLE outsource_receives (
  id               bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id        uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no           varchar(20) UNIQUE,
  doc_date         date NOT NULL,
  party_id         bigint NOT NULL REFERENCES parties(id),
  provider_location_id bigint NOT NULL REFERENCES locations(id),
  to_location_id   bigint NOT NULL REFERENCES locations(id),
  status           doc_status NOT NULL DEFAULT 'draft',
  labour_total     money_bdt NOT NULL DEFAULT 0,
  notes            text,
  lock_version     int NOT NULL DEFAULT 0,
  created_by       bigint REFERENCES users(id),
  confirmed_by     bigint REFERENCES users(id),
  confirmed_at     timestamptz,
  created_at       timestamptz NOT NULL DEFAULT now(),
  updated_at       timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE outsource_receive_lines (
  id                   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  outsource_receive_id bigint NOT NULL REFERENCES outsource_receives(id),
  line_no              int NOT NULL,
  variant_id           bigint NOT NULL REFERENCES variants(id),
  qty                  qty NOT NULL CHECK (qty > 0 AND qty = trunc(qty)),
  labour_rate          money_bdt NOT NULL,
  material_unit_cost   unit_cost,                      -- set at confirm
  UNIQUE (outsource_receive_id, line_no)
);

-- =====================================================================
-- VAN
-- =====================================================================
CREATE TABLE vehicles (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  code          varchar(20) NOT NULL UNIQUE,
  registration_no varchar(30) NOT NULL UNIQUE,
  location_id   bigint NOT NULL UNIQUE REFERENCES locations(id),   -- its "Vehicle" stock location
  asset_id      bigint,                                            -- FK added after assets
  is_active     boolean NOT NULL DEFAULT true
);

CREATE TABLE van_trips (
  id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id       uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no          varchar(20) UNIQUE,
  trip_date       date NOT NULL,
  vehicle_id      bigint NOT NULL REFERENCES vehicles(id),
  salesman_id     bigint NOT NULL REFERENCES users(id),
  driver_employee_id bigint REFERENCES employees(id),
  route           varchar(255),
  odometer_start  int,
  odometer_end    int,
  status          varchar(10) NOT NULL DEFAULT 'open' CHECK (status IN ('open','closed','cancelled')),
  expected_cash   money_bdt,
  handed_over_cash money_bdt,
  cash_difference money_bdt GENERATED ALWAYS AS (handed_over_cash - expected_cash) STORED,
  missing_reason  text,
  closed_by       bigint REFERENCES users(id),
  closed_at       timestamptz,
  created_by      bigint REFERENCES users(id),
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now(),
  CHECK (odometer_end IS NULL OR odometer_start IS NULL OR odometer_end >= odometer_start)
);
CREATE UNIQUE INDEX van_trips_one_open ON van_trips (vehicle_id) WHERE status = 'open';   -- BR-VAN-01

CREATE TABLE van_trip_movements (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  van_trip_id bigint NOT NULL REFERENCES van_trips(id),
  direction   varchar(6) NOT NULL CHECK (direction IN ('load','return')),
  unit_id     bigint NOT NULL REFERENCES units(id),
  scanned_by  bigint REFERENCES users(id),
  scanned_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (van_trip_id, direction, unit_id)
);

-- =====================================================================
-- SALES
-- =====================================================================
CREATE TABLE quotations (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id    uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no       varchar(20) UNIQUE,
  doc_date     date NOT NULL,
  valid_until  date,
  party_id     bigint NOT NULL REFERENCES parties(id),
  status       varchar(12) NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','sent','accepted','expired','cancelled')),
  total        money_bdt NOT NULL DEFAULT 0,
  notes        text,
  created_by   bigint REFERENCES users(id),
  updated_by   bigint REFERENCES users(id),
  created_at   timestamptz NOT NULL DEFAULT now(),
  updated_at   timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE quotation_lines (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  quotation_id  bigint NOT NULL REFERENCES quotations(id),
  line_no       int NOT NULL,
  variant_id    bigint REFERENCES variants(id),
  set_id        bigint REFERENCES product_sets(id),
  custom_spec   jsonb,                                   -- {product_id, fabric, length_in, width_in}
  qty           qty NOT NULL CHECK (qty > 0),
  unit_price    money_bdt NOT NULL,
  line_discount money_bdt NOT NULL DEFAULT 0,
  line_total    money_bdt NOT NULL,
  UNIQUE (quotation_id, line_no),
  CHECK (num_nonnulls(variant_id, set_id, custom_spec) = 1)
);

CREATE TABLE sales_orders (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id     uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no        varchar(20) UNIQUE,
  doc_date      date NOT NULL,
  party_id      bigint NOT NULL REFERENCES parties(id),
  quotation_id  bigint REFERENCES quotations(id),
  delivery_date date,
  status        varchar(20) NOT NULL DEFAULT 'draft'
                CHECK (status IN ('draft','confirmed','in_production','ready','invoiced','cancelled')),
  total         money_bdt NOT NULL DEFAULT 0,
  advance_total money_bdt NOT NULL DEFAULT 0,
  salesman_id   bigint REFERENCES users(id),
  notes         text,
  lock_version  int NOT NULL DEFAULT 0,
  created_by    bigint REFERENCES users(id),
  updated_by    bigint REFERENCES users(id),
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE sales_order_lines (
  id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  sales_order_id bigint NOT NULL REFERENCES sales_orders(id),
  line_no        int NOT NULL,
  variant_id     bigint REFERENCES variants(id),       -- custom sizes get a variant with is_custom
  set_id         bigint REFERENCES product_sets(id),
  qty            qty NOT NULL CHECK (qty > 0),
  unit_price     money_bdt NOT NULL,
  line_discount  money_bdt NOT NULL DEFAULT 0,
  line_total     money_bdt NOT NULL,
  invoiced_qty   qty NOT NULL DEFAULT 0,
  UNIQUE (sales_order_id, line_no),
  CHECK (num_nonnulls(variant_id, set_id) = 1)
);

CREATE TABLE custom_size_specs (
  variant_id          bigint PRIMARY KEY REFERENCES variants(id),
  product_id          bigint NOT NULL REFERENCES products(id),
  fabric_value_id     bigint NOT NULL REFERENCES attribute_values(id),
  length_in           numeric(7,2) NOT NULL CHECK (length_in > 0),
  width_in            numeric(7,2) NOT NULL CHECK (width_in > 0),
  area_sqft           numeric(9,3) GENERATED ALWAYS AS (length_in * width_in / 144.0) STORED,
  fabric_kg           qty NOT NULL,
  sales_order_line_id bigint REFERENCES sales_order_lines(id)
);

CREATE TABLE sales_invoices (
  id                   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id            uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no               varchar(20) UNIQUE,
  doc_date             date NOT NULL,
  party_id             bigint NOT NULL REFERENCES parties(id),
  channel              varchar(10) NOT NULL CHECK (channel IN ('wholesale','retail','van')),
  van_trip_id          bigint REFERENCES van_trips(id),
  sales_order_id       bigint REFERENCES sales_orders(id),
  stock_location_id    bigint NOT NULL REFERENCES locations(id),
  status               doc_status NOT NULL DEFAULT 'draft',
  version              int NOT NULL DEFAULT 1,
  subtotal             money_bdt NOT NULL DEFAULT 0,
  invoice_discount_pct numeric(5,2) NOT NULL DEFAULT 0 CHECK (invoice_discount_pct BETWEEN 0 AND 100),
  invoice_discount     money_bdt NOT NULL DEFAULT 0,
  round_off            money_bdt NOT NULL DEFAULT 0,
  grand_total          money_bdt NOT NULL DEFAULT 0,
  paid_total           money_bdt NOT NULL DEFAULT 0,
  due_date             date,
  credit_override_by   bigint REFERENCES users(id),
  delivery_status      varchar(15) NOT NULL DEFAULT 'not_delivered'
                       CHECK (delivery_status IN ('not_delivered','partly','delivered')),
  salesman_id          bigint REFERENCES users(id),
  notes                text,
  lock_version         int NOT NULL DEFAULT 0,
  created_by           bigint REFERENCES users(id),
  updated_by           bigint REFERENCES users(id),
  confirmed_by         bigint REFERENCES users(id),
  confirmed_at         timestamptz,
  cancelled_by         bigint REFERENCES users(id),
  cancelled_at         timestamptz,
  cancel_reason        text,
  created_at           timestamptz NOT NULL DEFAULT now(),
  updated_at           timestamptz NOT NULL DEFAULT now(),
  CHECK (channel <> 'van' OR van_trip_id IS NOT NULL),
  CHECK (status = 'draft' OR doc_no IS NOT NULL)
);
CREATE INDEX sales_invoices_party    ON sales_invoices (party_id, doc_date);
CREATE INDEX sales_invoices_status   ON sales_invoices (status, doc_date);
CREATE INDEX sales_invoices_salesman ON sales_invoices (salesman_id, doc_date);

CREATE TABLE sales_invoice_lines (
  id                 bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  sales_invoice_id   bigint NOT NULL REFERENCES sales_invoices(id),
  line_no            int NOT NULL,
  variant_id         bigint REFERENCES variants(id),
  set_id             bigint REFERENCES product_sets(id),
  sales_order_line_id bigint REFERENCES sales_order_lines(id),
  qty                qty NOT NULL CHECK (qty > 0),
  unit_price         money_bdt NOT NULL CHECK (unit_price >= 0),
  price_overridden   boolean NOT NULL DEFAULT false,
  line_discount      money_bdt NOT NULL DEFAULT 0 CHECK (line_discount >= 0),
  discount_by        bigint REFERENCES users(id),
  line_total         money_bdt NOT NULL,
  unit_cost_at_sale  unit_cost,                           -- frozen at confirm (BR-SAL-02)
  UNIQUE (sales_invoice_id, line_no),
  CHECK (num_nonnulls(variant_id, set_id) = 1),
  CHECK (line_discount = 0 OR discount_by IS NOT NULL)
);

CREATE TABLE sales_invoice_line_units (
  line_id  bigint NOT NULL REFERENCES sales_invoice_lines(id),
  unit_id  bigint NOT NULL REFERENCES units(id),
  PRIMARY KEY (line_id, unit_id)
);
CREATE INDEX sales_invoice_line_units_unit ON sales_invoice_line_units (unit_id);

-- Snapshots of earlier versions of edited documents (sales invoices, purchase bills)
CREATE TABLE document_versions (
  id                     bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  document_type          varchar(40) NOT NULL,
  document_id            bigint NOT NULL,
  version                int NOT NULL,
  snapshot               jsonb NOT NULL,
  approval_request_id    bigint REFERENCES approval_requests(id),
  created_by             bigint REFERENCES users(id),
  created_at             timestamptz NOT NULL DEFAULT now(),
  UNIQUE (document_type, document_id, version)
);

CREATE TABLE delivery_challans (
  id               bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id        uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no           varchar(20) UNIQUE,
  doc_date         date NOT NULL,
  sales_invoice_id bigint NOT NULL REFERENCES sales_invoices(id),
  delivered_to     varchar(150),
  vehicle_id       bigint REFERENCES vehicles(id),
  status           doc_status NOT NULL DEFAULT 'draft',
  notes            text,
  created_by       bigint REFERENCES users(id),
  confirmed_by     bigint REFERENCES users(id),
  confirmed_at     timestamptz,
  created_at       timestamptz NOT NULL DEFAULT now(),
  updated_at       timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE delivery_challan_lines (
  id                   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  delivery_challan_id  bigint NOT NULL REFERENCES delivery_challans(id),
  sales_invoice_line_id bigint NOT NULL REFERENCES sales_invoice_lines(id),
  qty                  qty NOT NULL CHECK (qty > 0),
  UNIQUE (delivery_challan_id, sales_invoice_line_id)
);

CREATE TABLE sales_returns (
  id               bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id        uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no           varchar(20) UNIQUE,
  doc_date         date NOT NULL,
  party_id         bigint NOT NULL REFERENCES parties(id),
  sales_invoice_id bigint NOT NULL REFERENCES sales_invoices(id),
  settlement       varchar(12) NOT NULL DEFAULT 'credit' CHECK (settlement IN ('credit','cash_refund')),
  refund_account_id bigint REFERENCES accounts(id),
  status           doc_status NOT NULL DEFAULT 'draft',
  total            money_bdt NOT NULL DEFAULT 0,
  reason           text,
  lock_version     int NOT NULL DEFAULT 0,
  created_by       bigint REFERENCES users(id),
  updated_by       bigint REFERENCES users(id),
  confirmed_by     bigint REFERENCES users(id),
  confirmed_at     timestamptz,
  created_at       timestamptz NOT NULL DEFAULT now(),
  updated_at       timestamptz NOT NULL DEFAULT now(),
  CHECK (settlement <> 'cash_refund' OR refund_account_id IS NOT NULL)
);

CREATE TABLE sales_return_lines (
  id                    bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  sales_return_id       bigint NOT NULL REFERENCES sales_returns(id),
  line_no               int NOT NULL,
  sales_invoice_line_id bigint NOT NULL REFERENCES sales_invoice_lines(id),
  qty                   qty NOT NULL CHECK (qty > 0),
  unit_price            money_bdt NOT NULL,
  unit_cost             unit_cost NOT NULL,            -- original line cost
  to_condition          varchar(10) NOT NULL DEFAULT 'good' CHECK (to_condition IN ('good','damaged')),
  UNIQUE (sales_return_id, line_no)
);

CREATE TABLE sales_return_line_units (
  line_id  bigint NOT NULL REFERENCES sales_return_lines(id),
  unit_id  bigint NOT NULL REFERENCES units(id),
  PRIMARY KEY (line_id, unit_id)
);

CREATE TABLE customer_receipts (
  id                   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id            uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no               varchar(20) UNIQUE,
  doc_date             date NOT NULL,
  party_id             bigint NOT NULL REFERENCES parties(id),
  received_in_account_id bigint NOT NULL REFERENCES accounts(id),
  method               varchar(10) NOT NULL CHECK (method IN ('cash','bank','bkash','nagad','cheque')),
  cheque_no            varchar(30),
  cheque_date          date,
  amount               money_bdt NOT NULL CHECK (amount > 0),
  sales_order_id       bigint REFERENCES sales_orders(id),   -- order advance (BR-SAL-04)
  van_trip_id          bigint REFERENCES van_trips(id),
  status               doc_status NOT NULL DEFAULT 'draft',
  notes                text,
  lock_version         int NOT NULL DEFAULT 0,
  created_by           bigint REFERENCES users(id),
  updated_by           bigint REFERENCES users(id),
  confirmed_by         bigint REFERENCES users(id),
  confirmed_at         timestamptz,
  created_at           timestamptz NOT NULL DEFAULT now(),
  updated_at           timestamptz NOT NULL DEFAULT now(),
  CHECK (method <> 'cheque' OR cheque_no IS NOT NULL)
);
CREATE INDEX customer_receipts_party ON customer_receipts (party_id, doc_date);

CREATE TABLE receipt_allocations (
  id                  bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  customer_receipt_id bigint NOT NULL REFERENCES customer_receipts(id),
  sales_invoice_id    bigint NOT NULL REFERENCES sales_invoices(id),
  amount              money_bdt NOT NULL CHECK (amount > 0),
  UNIQUE (customer_receipt_id, sales_invoice_id)
);

CREATE TABLE whatsapp_shares (
  id               bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  sales_invoice_id bigint NOT NULL REFERENCES sales_invoices(id),
  invoice_version  int NOT NULL,
  token_hash       char(64) NOT NULL UNIQUE,          -- sha256 of the 32-byte token
  phone            varchar(15),
  expires_at       timestamptz NOT NULL,
  revoked_at       timestamptz,
  view_count       int NOT NULL DEFAULT 0,
  last_viewed_at   timestamptz,
  shared_by        bigint NOT NULL REFERENCES users(id),
  shared_at        timestamptz NOT NULL DEFAULT now()
);

-- =====================================================================
-- PAYROLL
-- =====================================================================
CREATE TABLE salary_history (
  id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  employee_id    bigint NOT NULL REFERENCES employees(id),
  monthly_salary money_bdt NOT NULL CHECK (monthly_salary > 0),
  effective_from date NOT NULL,
  reason         varchar(255),
  created_by     bigint REFERENCES users(id),
  created_at     timestamptz NOT NULL DEFAULT now(),
  UNIQUE (employee_id, effective_from)
);

-- Version 1 keeps no attendance or leave records: salary is recorded as paid,
-- with no absence or late deductions.

CREATE TABLE festival_bonuses (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id     uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  festival_name varchar(60) NOT NULL,             -- Eid-ul-Fitr 2027
  period_id     bigint NOT NULL REFERENCES periods(id),
  basis         varchar(8) NOT NULL CHECK (basis IN ('percent','fixed')),
  value         numeric(12,2) NOT NULL CHECK (value > 0),
  min_service_months smallint NOT NULL DEFAULT 0,
  status        varchar(10) NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','final')),
  created_by    bigint REFERENCES users(id),
  created_at    timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE festival_bonus_lines (
  festival_bonus_id bigint NOT NULL REFERENCES festival_bonuses(id),
  employee_id       bigint NOT NULL REFERENCES employees(id),
  amount            money_bdt NOT NULL CHECK (amount >= 0),
  PRIMARY KEY (festival_bonus_id, employee_id)
);

CREATE TABLE advances (
  id                 bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id          uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no             varchar(20) UNIQUE,
  employee_id        bigint NOT NULL REFERENCES employees(id),
  doc_date           date NOT NULL,
  amount             money_bdt NOT NULL CHECK (amount > 0),
  paid_from_account_id bigint NOT NULL REFERENCES accounts(id),
  instalments        smallint NOT NULL DEFAULT 1 CHECK (instalments BETWEEN 1 AND 24),
  first_period_id    bigint NOT NULL REFERENCES periods(id),
  is_opening         boolean NOT NULL DEFAULT false,      -- imported at go-live
  status             doc_status NOT NULL DEFAULT 'draft',
  notes              text,
  created_by         bigint REFERENCES users(id),
  confirmed_by       bigint REFERENCES users(id),
  confirmed_at       timestamptz,
  created_at         timestamptz NOT NULL DEFAULT now(),
  updated_at         timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE advance_instalments (
  id               bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  advance_id       bigint NOT NULL REFERENCES advances(id),
  period_id        bigint NOT NULL REFERENCES periods(id),
  amount_due       money_bdt NOT NULL CHECK (amount_due > 0),
  amount_recovered money_bdt NOT NULL DEFAULT 0,
  payroll_line_id  bigint,                                -- FK added below
  UNIQUE (advance_id, period_id)
);

CREATE TABLE payroll_runs (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id     uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no        varchar(20) UNIQUE,
  period_id     bigint NOT NULL REFERENCES periods(id),
  status        doc_status NOT NULL DEFAULT 'draft',
  gross_total   money_bdt NOT NULL DEFAULT 0,
  net_total     money_bdt NOT NULL DEFAULT 0,
  calculated_at timestamptz,
  created_by    bigint REFERENCES users(id),
  confirmed_by  bigint REFERENCES users(id),
  confirmed_at  timestamptz,
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX payroll_runs_one_per_period ON payroll_runs (period_id) WHERE status <> 'cancelled';  -- BR-PAY-05

CREATE TABLE payroll_lines (
  id               bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  payroll_run_id   bigint NOT NULL REFERENCES payroll_runs(id),
  employee_id      bigint NOT NULL REFERENCES employees(id),
  cost_type        varchar(15) NOT NULL CHECK (cost_type IN ('production','admin','selling')),
  monthly_salary   money_bdt NOT NULL,              -- from salary_history, editable before confirm
  overtime_amount  money_bdt NOT NULL DEFAULT 0 CHECK (overtime_amount >= 0),   -- typed as an amount; no hours kept
  bonus_amount     money_bdt NOT NULL DEFAULT 0 CHECK (bonus_amount >= 0),
  advance_recovery money_bdt NOT NULL DEFAULT 0 CHECK (advance_recovery >= 0),
  net_pay          money_bdt NOT NULL CHECK (net_pay >= 0),
  paid_amount      money_bdt NOT NULL DEFAULT 0,
  notes            varchar(255),
  UNIQUE (payroll_run_id, employee_id),
  CHECK (net_pay = monthly_salary + overtime_amount + bonus_amount - advance_recovery)
);

CREATE TABLE salary_payments (
  id               bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  payroll_line_id  bigint NOT NULL REFERENCES payroll_lines(id),
  paid_on          date NOT NULL,
  paid_from_account_id bigint NOT NULL REFERENCES accounts(id),
  amount           money_bdt NOT NULL CHECK (amount > 0),
  journal_entry_id bigint REFERENCES journal_entries(id),
  created_by       bigint REFERENCES users(id),
  created_at       timestamptz NOT NULL DEFAULT now()
);

-- =====================================================================
-- EXPENSES
-- =====================================================================
CREATE TABLE expenses (
  id                 bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id          uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no             varchar(20) UNIQUE,
  doc_date           date NOT NULL,
  expense_category_id bigint NOT NULL REFERENCES expense_categories(id),
  amount             money_bdt NOT NULL CHECK (amount > 0),
  paid_from_account_id bigint REFERENCES accounts(id),      -- null = unpaid to supplier
  party_id           bigint REFERENCES parties(id),
  vehicle_id         bigint REFERENCES vehicles(id),
  van_trip_id        bigint REFERENCES van_trips(id),
  asset_id           bigint,                                -- FK added after assets
  recurring_expense_id bigint,                              -- FK added below
  description        varchar(255),
  status             doc_status NOT NULL DEFAULT 'draft',
  lock_version       int NOT NULL DEFAULT 0,
  created_by         bigint REFERENCES users(id),
  updated_by         bigint REFERENCES users(id),
  confirmed_by       bigint REFERENCES users(id),
  confirmed_at       timestamptz,
  created_at         timestamptz NOT NULL DEFAULT now(),
  updated_at         timestamptz NOT NULL DEFAULT now(),
  CHECK (paid_from_account_id IS NOT NULL OR party_id IS NOT NULL)
);
CREATE INDEX expenses_category_date ON expenses (expense_category_id, doc_date);

CREATE TABLE recurring_expenses (
  id                  bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  expense_category_id bigint NOT NULL REFERENCES expense_categories(id),
  amount              money_bdt NOT NULL CHECK (amount > 0),
  day_of_month        smallint NOT NULL CHECK (day_of_month BETWEEN 1 AND 28),
  party_id            bigint REFERENCES parties(id),
  description         varchar(255),
  is_active           boolean NOT NULL DEFAULT true,
  last_generated_period_id bigint REFERENCES periods(id),
  created_by          bigint REFERENCES users(id),
  created_at          timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE expenses ADD CONSTRAINT expenses_recurring_fk
  FOREIGN KEY (recurring_expense_id) REFERENCES recurring_expenses(id);

-- =====================================================================
-- FIXED ASSETS
-- =====================================================================
CREATE TABLE asset_classes (
  id                    bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  code                  varchar(20) NOT NULL UNIQUE,
  name_en               varchar(60) NOT NULL,
  name_bn               varchar(60),
  default_method        varchar(18) NOT NULL CHECK (default_method IN ('straight_line','reducing_balance')),
  default_rate          rate NOT NULL CHECK (default_rate > 0 AND default_rate <= 1),   -- yearly fraction
  default_life_months   smallint,
  cost_account_id       bigint NOT NULL REFERENCES accounts(id),
  accum_dep_account_id  bigint NOT NULL REFERENCES accounts(id),
  dep_expense_account_id bigint NOT NULL REFERENCES accounts(id),
  is_factory_overhead   boolean NOT NULL DEFAULT false      -- machinery depreciation feeds costing
);

CREATE TABLE assets (
  id                  bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id           uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  code                varchar(20) NOT NULL UNIQUE,
  name_en             varchar(120) NOT NULL,
  name_bn             varchar(120),
  asset_class_id      bigint NOT NULL REFERENCES asset_classes(id),
  location_note       varchar(120),
  purchase_date       date NOT NULL,
  cost                money_bdt NOT NULL CHECK (cost > 0),
  salvage_value       money_bdt NOT NULL DEFAULT 0 CHECK (salvage_value >= 0),
  method              varchar(18) NOT NULL CHECK (method IN ('straight_line','reducing_balance')),
  rate                rate NOT NULL CHECK (rate > 0 AND rate <= 1),
  life_months         smallint,
  opening_accum_dep   money_bdt NOT NULL DEFAULT 0,
  status              varchar(10) NOT NULL DEFAULT 'active' CHECK (status IN ('active','disposed')),
  purchase_bill_id    bigint REFERENCES purchase_bills(id),
  created_by          bigint REFERENCES users(id),
  updated_by          bigint REFERENCES users(id),
  created_at          timestamptz NOT NULL DEFAULT now(),
  updated_at          timestamptz NOT NULL DEFAULT now(),
  CHECK (salvage_value < cost),
  CHECK (method <> 'straight_line' OR life_months IS NOT NULL)
);

ALTER TABLE vehicles ADD CONSTRAINT vehicles_asset_fk FOREIGN KEY (asset_id) REFERENCES assets(id);
ALTER TABLE expenses ADD CONSTRAINT expenses_asset_fk FOREIGN KEY (asset_id) REFERENCES assets(id);

CREATE TABLE depreciation_runs (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id     uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no        varchar(20) UNIQUE,
  period_id     bigint NOT NULL REFERENCES periods(id),
  status        doc_status NOT NULL DEFAULT 'draft',
  total         money_bdt NOT NULL DEFAULT 0,
  created_by    bigint REFERENCES users(id),
  confirmed_by  bigint REFERENCES users(id),
  confirmed_at  timestamptz,
  created_at    timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX depreciation_runs_one_per_period ON depreciation_runs (period_id) WHERE status <> 'cancelled';

CREATE TABLE depreciation_lines (
  depreciation_run_id bigint NOT NULL REFERENCES depreciation_runs(id),
  asset_id            bigint NOT NULL REFERENCES assets(id),
  opening_book_value  money_bdt NOT NULL,
  amount              money_bdt NOT NULL CHECK (amount >= 0),
  PRIMARY KEY (depreciation_run_id, asset_id)
);

CREATE TABLE asset_disposals (
  id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id       uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  doc_no          varchar(20) UNIQUE,
  asset_id        bigint NOT NULL UNIQUE REFERENCES assets(id),
  disposal_date   date NOT NULL,
  sale_amount     money_bdt NOT NULL DEFAULT 0,
  received_in_account_id bigint REFERENCES accounts(id),
  book_value      money_bdt NOT NULL,
  gain_loss       money_bdt GENERATED ALWAYS AS (sale_amount - book_value) STORED,
  status          doc_status NOT NULL DEFAULT 'draft',
  created_by      bigint REFERENCES users(id),
  confirmed_by    bigint REFERENCES users(id),
  confirmed_at    timestamptz,
  created_at      timestamptz NOT NULL DEFAULT now()
);

-- =====================================================================
-- COSTING
-- =====================================================================
CREATE TABLE costing_runs (
  id               bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id        uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  period_id        bigint NOT NULL REFERENCES periods(id),
  status           varchar(12) NOT NULL DEFAULT 'calculated'
                   CHECK (status IN ('calculated','confirmed','reversed')),
  labour_total     money_bdt NOT NULL,          -- L
  overhead_total   money_bdt NOT NULL,          -- O
  fabric_kg_total  qty NOT NULL CHECK (fabric_kg_total >= 0),   -- K
  labour_rate      unit_cost NOT NULL,          -- r_L per kg
  overhead_rate    unit_cost NOT NULL,          -- r_O per kg
  variance_to_stock money_bdt NOT NULL DEFAULT 0,
  variance_to_cogs  money_bdt NOT NULL DEFAULT 0,
  journal_entry_id bigint REFERENCES journal_entries(id),
  inputs           jsonb NOT NULL,              -- snapshot of payroll/expense/depreciation ids used
  created_by       bigint REFERENCES users(id),
  confirmed_by     bigint REFERENCES users(id),
  confirmed_at     timestamptz,
  created_at       timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX costing_runs_one_active ON costing_runs (period_id) WHERE status <> 'reversed';

CREATE TABLE costing_lines (
  id               bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  costing_run_id   bigint NOT NULL REFERENCES costing_runs(id),
  variant_id       bigint NOT NULL REFERENCES variants(id),
  qty_produced     qty NOT NULL,
  fabric_kg_per_unit qty NOT NULL,
  material_cost    unit_cost NOT NULL,
  labour_cost      unit_cost NOT NULL,
  overhead_cost    unit_cost NOT NULL,
  outsourcing_cost unit_cost NOT NULL DEFAULT 0,
  standard_cost    unit_cost NOT NULL,
  actual_cost      unit_cost NOT NULL,
  qty_in_stock     qty NOT NULL,
  qty_sold         qty NOT NULL,
  UNIQUE (costing_run_id, variant_id)
);

CREATE TABLE costing_rates (                   -- standard rates used by production entries
  period_id     bigint PRIMARY KEY REFERENCES periods(id),
  labour_rate   unit_cost NOT NULL,
  overhead_rate unit_cost NOT NULL,
  source        varchar(10) NOT NULL CHECK (source IN ('costing','manual')),   -- manual for month 1 (BR-PRD-03)
  set_by        bigint REFERENCES users(id),
  set_at        timestamptz NOT NULL DEFAULT now()
);

-- =====================================================================
-- TRANSFER (Excel import/export)
-- =====================================================================
CREATE TABLE import_jobs (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id     uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  import_type   varchar(40) NOT NULL,          -- parties, items, opening_stock ...
  file_path     varchar(255) NOT NULL,
  original_name varchar(255) NOT NULL,
  status        varchar(12) NOT NULL DEFAULT 'uploaded'
                CHECK (status IN ('uploaded','validating','validated','committing','committed','failed','cancelled')),
  rows_total    int NOT NULL DEFAULT 0,
  rows_new      int NOT NULL DEFAULT 0,
  rows_updated  int NOT NULL DEFAULT 0,
  rows_error    int NOT NULL DEFAULT 0,
  error_file_path varchar(255),
  created_by    bigint NOT NULL REFERENCES users(id),
  created_at    timestamptz NOT NULL DEFAULT now(),
  finished_at   timestamptz
);

CREATE TABLE import_errors (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  import_job_id bigint NOT NULL REFERENCES import_jobs(id),
  row_no        int NOT NULL,
  column_name   varchar(60),
  message       varchar(500) NOT NULL
);
CREATE INDEX import_errors_job ON import_errors (import_job_id, row_no);

CREATE TABLE export_jobs (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  public_id     uuid NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  list_key      varchar(60) NOT NULL,
  filters       jsonb NOT NULL DEFAULT '{}'::jsonb,
  format        varchar(4) NOT NULL CHECK (format IN ('xlsx','csv')),
  status        varchar(10) NOT NULL DEFAULT 'queued' CHECK (status IN ('queued','running','ready','failed','expired')),
  row_count     int,
  file_path     varchar(255),
  expires_at    timestamptz,
  created_by    bigint NOT NULL REFERENCES users(id),
  created_at    timestamptz NOT NULL DEFAULT now()
);

-- =====================================================================
-- Deferred foreign keys (tables created out of order)
-- =====================================================================
ALTER TABLE units ADD CONSTRAINT units_sold_line_fk
  FOREIGN KEY (sold_invoice_line_id) REFERENCES sales_invoice_lines(id);
ALTER TABLE material_issues ADD CONSTRAINT material_issues_so_fk
  FOREIGN KEY (sales_order_id) REFERENCES sales_orders(id);
ALTER TABLE production_entry_lines ADD CONSTRAINT production_lines_sol_fk
  FOREIGN KEY (sales_order_line_id) REFERENCES sales_order_lines(id);
ALTER TABLE advance_instalments ADD CONSTRAINT advance_instalments_pl_fk
  FOREIGN KEY (payroll_line_id) REFERENCES payroll_lines(id);

-- =====================================================================
-- DATABASE RULES (System Design 4.4)
-- =====================================================================

-- 1. Every journal entry must balance at commit
CREATE FUNCTION fcm_check_journal_balanced() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
  v_debit  numeric;
  v_credit numeric;
BEGIN
  SELECT COALESCE(SUM(debit),0), COALESCE(SUM(credit),0)
    INTO v_debit, v_credit
    FROM journal_lines WHERE journal_entry_id = NEW.journal_entry_id;
  IF v_debit <> v_credit THEN
    RAISE EXCEPTION 'JOURNAL_UNBALANCED: entry % debit % credit %',
      NEW.journal_entry_id, v_debit, v_credit USING ERRCODE = 'check_violation';
  END IF;
  RETURN NULL;
END $$;

CREATE CONSTRAINT TRIGGER trg_journal_balanced
  AFTER INSERT ON journal_lines
  DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW EXECUTE FUNCTION fcm_check_journal_balanced();

-- 2. No posting into a closed period, and the date must sit inside the period
CREATE FUNCTION fcm_check_entry_period() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE p periods%ROWTYPE;
BEGIN
  SELECT * INTO p FROM periods WHERE id = NEW.period_id;
  IF p.status = 'closed' THEN
    RAISE EXCEPTION 'PERIOD_CLOSED: period % is closed', NEW.period_id USING ERRCODE = 'check_violation';
  END IF;
  IF NEW.entry_date < p.start_date OR NEW.entry_date > p.end_date THEN
    RAISE EXCEPTION 'PERIOD_DATE_MISMATCH: % is outside period %', NEW.entry_date, NEW.period_id
      USING ERRCODE = 'check_violation';
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER trg_journal_entry_period
  BEFORE INSERT ON journal_entries
  FOR EACH ROW EXECUTE FUNCTION fcm_check_entry_period();

CREATE FUNCTION fcm_check_movement_period() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM periods
             WHERE NEW.movement_date BETWEEN start_date AND end_date AND status = 'closed') THEN
    RAISE EXCEPTION 'PERIOD_CLOSED: stock movement dated % falls in a closed period', NEW.movement_date
      USING ERRCODE = 'check_violation';
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER trg_stock_movement_period
  BEFORE INSERT ON stock_movements
  FOR EACH ROW EXECUTE FUNCTION fcm_check_movement_period();

-- 3. Append-only tables: no UPDATE or DELETE, for any role
CREATE FUNCTION fcm_append_only() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'APPEND_ONLY: % rows cannot be changed or deleted', TG_TABLE_NAME
    USING ERRCODE = 'insufficient_privilege';
END $$;

CREATE TRIGGER trg_journal_lines_append_only   BEFORE UPDATE OR DELETE ON journal_lines   FOR EACH ROW EXECUTE FUNCTION fcm_append_only();
CREATE TRIGGER trg_journal_entries_append_only BEFORE UPDATE OR DELETE ON journal_entries FOR EACH ROW EXECUTE FUNCTION fcm_append_only();
CREATE TRIGGER trg_stock_movements_append_only BEFORE UPDATE OR DELETE ON stock_movements FOR EACH ROW EXECUTE FUNCTION fcm_append_only();
CREATE TRIGGER trg_unit_events_append_only     BEFORE UPDATE OR DELETE ON unit_events     FOR EACH ROW EXECUTE FUNCTION fcm_append_only();
CREATE TRIGGER trg_audit_logs_append_only      BEFORE UPDATE OR DELETE ON audit_logs      FOR EACH ROW EXECUTE FUNCTION fcm_append_only();

-- 4. System Admin is never restricted, and only a System Admin restricts others
CREATE FUNCTION fcm_is_system_admin(p_user bigint) RETURNS boolean
LANGUAGE sql STABLE AS $$
  SELECT EXISTS (SELECT 1 FROM model_has_roles mr JOIN roles r ON r.id = mr.role_id
                 WHERE mr.model_id = p_user AND mr.model_type = 'App\Models\User'
                   AND r.name = 'system_admin');
$$;

CREATE FUNCTION fcm_check_permission_denial() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF fcm_is_system_admin(NEW.user_id) THEN
    RAISE EXCEPTION 'SYSTEM_ADMIN_UNRESTRICTED: a System Admin cannot be restricted'
      USING ERRCODE = 'check_violation';
  END IF;
  IF NOT fcm_is_system_admin(NEW.denied_by) THEN
    RAISE EXCEPTION 'NOT_SYSTEM_ADMIN: only a System Admin can restrict a user'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER trg_user_permission_denials_check
  BEFORE INSERT OR UPDATE ON user_permission_denials
  FOR EACH ROW EXECUTE FUNCTION fcm_check_permission_denial();

CREATE FUNCTION fcm_keep_system_admin_permissions() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM roles WHERE id = OLD.role_id AND name = 'system_admin') THEN
    RAISE EXCEPTION 'SYSTEM_ADMIN_UNRESTRICTED: System Admin keeps every permission'
      USING ERRCODE = 'check_violation';
  END IF;
  RETURN OLD;
END $$;
CREATE TRIGGER trg_role_has_permissions_keep_admin
  BEFORE DELETE ON role_has_permissions
  FOR EACH ROW EXECUTE FUNCTION fcm_keep_system_admin_permissions();

-- 5. Application role: no DDL, and no TRUNCATE on the append-only tables
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'fcm_app') THEN
    CREATE ROLE fcm_app NOLOGIN;
  END IF;
END $$;

GRANT USAGE ON SCHEMA public TO fcm_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO fcm_app;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO fcm_app;
REVOKE UPDATE, DELETE, TRUNCATE ON journal_entries, journal_lines, stock_movements, unit_events, audit_logs FROM fcm_app;

COMMIT;
