-- =====================================================================
-- FCM — base seed data for a new installation
-- Load once, right after database/schema/fcm_schema.sql, on an empty database.
--
-- Contains: settings, fiscal year 2026-27 with periods and number series,
-- stock locations, chart of accounts with posting keys, expense categories,
-- asset classes, catalog categories and attributes, the full
-- permission catalogue, the six roles with their permissions and default
-- scopes, print templates and the walk-in customer.
--
-- Not included on purpose: users (the first System Admin is created with
-- `php artisan fcm:create-admin`, so no password ever sits in the repo) and
-- the client's own data (parties, items, prices, balances), which comes from
-- the Excel import templates.
-- Values marked CONFIRM need the client's confirmation before go-live.
-- =====================================================================

BEGIN;

-- ---------------------------------------------------------------------
-- Company and settings
-- ---------------------------------------------------------------------
INSERT INTO companies (name_en, name_bn, invoice_footer_en, invoice_footer_bn) VALUES
  ('Client factory (set at installation)', NULL,
   'Thank you for your business.', 'আপনার ব্যবসার জন্য ধন্যবাদ।');

INSERT INTO settings (key, value, description) VALUES
  ('locale.default',                    '"bn"',  'Default language for new users'),
  ('fiscal_year.start_month',           '7',     'Fiscal year starts in July'),
  ('approval.stock_adjustment_limit',   '5000',  'BDT; adjustments above this value need approval (BR-APR-01)'),
  ('discount.per_user_cap_enabled',     'false', 'Version 1 has no discount limit (FR-DSC-03)'),
  ('alerts.owner_discount_pct',         '10',    'Owner alert when a line discount exceeds this percent (BR-AUD-05)'),
  ('whatsapp.link_valid_days',          '7',     'Shared invoice links expire after this many days'),
  ('session.idle_minutes',              '30',    'Idle timeout'),
  ('session.absolute_hours',            '12',    'Absolute session lifetime'),
  ('auth.lockout_attempts',             '5',     'Failed sign-ins before lockout'),
  ('auth.lockout_minutes',              '15',    'Lockout duration'),
  ('cache.products_ttl_seconds',        '600',   'Sellables picker cache'),
  ('cache.dashboard_ttl_seconds',       '300',   'Owner dashboard cache'),
  ('labels.default_size',               '"50x25"', 'Barcode label size in mm'),
  ('sales.round_off_to_taka',           'true',  'Round invoice grand total to whole taka'),
  ('backup.retention',                  '{"daily": 30, "monthly": 12}', 'Backup copies kept');

-- ---------------------------------------------------------------------
-- Fiscal year, periods, number series
-- ---------------------------------------------------------------------
INSERT INTO fiscal_years (code, short_code, start_date, end_date) VALUES
  ('2026-27', '2627', '2026-07-01', '2027-06-30');

INSERT INTO periods (fiscal_year_id, period_no, start_date, end_date)
SELECT fy.id, g.n,
       (fy.start_date + make_interval(months => g.n - 1))::date,
       (fy.start_date + make_interval(months => g.n) - interval '1 day')::date
FROM fiscal_years fy, generate_series(1, 12) AS g(n)
WHERE fy.code = '2026-27';

INSERT INTO number_series (doc_type, fiscal_year_id, prefix)
SELECT t.doc_type, fy.id, t.doc_type
FROM fiscal_years fy,
     (VALUES ('SQ'), ('SO'), ('SI'), ('SR'), ('DC'), ('RV'),        -- sales
             ('PO'), ('GRN'), ('PB'), ('PR'), ('PV'),               -- purchase
             ('MI'), ('PE'), ('WE'), ('OS'), ('OR'),                -- production & outsourcing
             ('SA'), ('SC'),                                        -- inventory
             ('JV'), ('CV'), ('CS'), ('EX'),                        -- accounting
             ('PY'), ('ADV'),                                       -- payroll
             ('DR'), ('AD'),                                        -- assets
             ('VT')) AS t(doc_type)                                 -- van trips
WHERE fy.code = '2026-27';

-- ---------------------------------------------------------------------
-- Stock locations (vehicle and provider locations are added with them)
-- ---------------------------------------------------------------------
INSERT INTO locations (code, name_en, name_bn, kind) VALUES
  ('MAIN',    'Main warehouse',  'প্রধান গুদাম',     'warehouse'),
  ('FLOOR',   'Production floor','প্রোডাকশন ফ্লোর',   'wip'),
  ('DAMAGED', 'Damaged goods',   'নষ্ট মাল',          'damaged');

-- ---------------------------------------------------------------------
-- Chart of accounts (SRS 8.2). system_key = the name posting code uses.
-- ---------------------------------------------------------------------
CREATE TEMP TABLE coa (code text, name_en text, name_bn text, grp text, parent text,
                       header bool, sys text, control bool, cash text) ON COMMIT DROP;
INSERT INTO coa VALUES
 -- Assets
 ('1000','Assets','সম্পদ','asset',NULL,true,NULL,false,NULL),
 ('1100','Cash and bank','নগদ ও ব্যাংক','asset','1000',true,NULL,false,NULL),
 ('1110','Cash in hand','হাতে নগদ','asset','1100',false,'CASH',false,'cash'),
 ('1120','Bank account (name to be set)','ব্যাংক হিসাব','asset','1100',false,'BANK_MAIN',false,'bank'),
 ('1130','bKash','বিকাশ','asset','1100',false,'BKASH',false,'bkash'),
 ('1140','Nagad','নগদ (মোবাইল)','asset','1100',false,'NAGAD',false,'nagad'),
 ('1200','Accounts receivable','পাওনা (ক্রেতা)','asset','1000',false,'AR_CONTROL',true,NULL),
 ('1210','Employee advances','কর্মচারী অগ্রিম','asset','1000',false,'EMP_ADVANCE',true,NULL),
 ('1300','Inventory','মজুদ','asset','1000',true,NULL,false,NULL),
 ('1310','Raw material and accessory stock','কাঁচামাল মজুদ','asset','1300',false,'RM_STOCK',true,NULL),
 ('1330','Work in progress','চলতি উৎপাদন','asset','1300',false,'WIP',true,NULL),
 ('1340','Finished goods stock','তৈরি পণ্য মজুদ','asset','1300',false,'FG_STOCK',true,NULL),
 ('1350','Stock at provider','সরবরাহকারীর কাছে মজুদ','asset','1300',false,'PROVIDER_STOCK',true,NULL),
 ('1360','Stock in vehicle','গাড়িতে মজুদ','asset','1300',false,'VAN_STOCK',true,NULL),
 ('1500','Fixed assets','স্থায়ী সম্পদ','asset','1000',true,NULL,false,NULL),
 ('1510','Machinery','মেশিনারি','asset','1500',false,'FA_MACHINERY',true,NULL),
 ('1520','Furniture','আসবাবপত্র','asset','1500',false,'FA_FURNITURE',true,NULL),
 ('1530','Air conditioners','এসি','asset','1500',false,'FA_AC',true,NULL),
 ('1540','Vehicles','যানবাহন','asset','1500',false,'FA_VEHICLE',true,NULL),
 ('1550','Electrical equipment','বৈদ্যুতিক সরঞ্জাম','asset','1500',false,'FA_ELECTRICAL',true,NULL),
 ('1560','Other fixed assets','অন্যান্য স্থায়ী সম্পদ','asset','1500',false,'FA_OTHER',true,NULL),
 ('1600','Accumulated depreciation','পুঞ্জীভূত অবচয়','asset','1000',true,NULL,false,NULL),
 ('1610','Accumulated depreciation - machinery','পুঞ্জীভূত অবচয় - মেশিনারি','asset','1600',false,'AD_MACHINERY',true,NULL),
 ('1620','Accumulated depreciation - furniture','পুঞ্জীভূত অবচয় - আসবাব','asset','1600',false,'AD_FURNITURE',true,NULL),
 ('1630','Accumulated depreciation - air conditioners','পুঞ্জীভূত অবচয় - এসি','asset','1600',false,'AD_AC',true,NULL),
 ('1640','Accumulated depreciation - vehicles','পুঞ্জীভূত অবচয় - যানবাহন','asset','1600',false,'AD_VEHICLE',true,NULL),
 ('1650','Accumulated depreciation - electrical','পুঞ্জীভূত অবচয় - বৈদ্যুতিক','asset','1600',false,'AD_ELECTRICAL',true,NULL),
 ('1660','Accumulated depreciation - other','পুঞ্জীভূত অবচয় - অন্যান্য','asset','1600',false,'AD_OTHER',true,NULL),
 -- Liabilities
 ('2000','Liabilities','দায়','liability',NULL,true,NULL,false,NULL),
 ('2100','Accounts payable','দেনা (সরবরাহকারী)','liability','2000',false,'AP_CONTROL',true,NULL),
 ('2150','Goods received not billed','বিলবিহীন প্রাপ্ত মাল','liability','2000',false,'GRN_CLEARING',true,NULL),
 ('2200','Salary payable','প্রদেয় বেতন','liability','2000',false,'SALARY_PAYABLE',true,NULL),
 ('2300','Customer advances','ক্রেতার অগ্রিম','liability','2000',false,'CUSTOMER_ADVANCE',true,NULL),
 ('2400','Accrued expenses','বকেয়া খরচ','liability','2000',false,'ACCRUED_EXP',false,NULL),
 -- Equity
 ('3000','Equity','মালিকানা স্বত্ব','equity',NULL,true,NULL,false,NULL),
 ('3100','Owner capital','মালিকের মূলধন','equity','3000',false,'OWNER_CAPITAL',false,NULL),
 ('3200','Owner drawings','মালিকের উত্তোলন','equity','3000',false,'OWNER_DRAWINGS',false,NULL),
 ('3300','Retained earnings','সংরক্ষিত মুনাফা','equity','3000',false,'RETAINED_EARNINGS',true,NULL),
 ('3400','Opening balance equity','প্রারম্ভিক ব্যালেন্স সমন্বয়','equity','3000',false,'OPENING_EQUITY',true,NULL),
 -- Income
 ('4000','Income','আয়','income',NULL,true,NULL,false,NULL),
 ('4100','Sales - wholesale','বিক্রি - পাইকারি','income','4000',false,'SALES_WHOLESALE',true,NULL),
 ('4110','Sales - retail','বিক্রি - খুচরা','income','4000',false,'SALES_RETAIL',true,NULL),
 ('4120','Sales - van','বিক্রি - ভ্যান','income','4000',false,'SALES_VAN',true,NULL),
 ('4200','Sales returns','বিক্রয় ফেরত','income','4000',false,'SALES_RETURNS',true,NULL),
 ('4300','Discount allowed','প্রদত্ত ছাড়','income','4000',false,'DISCOUNT_ALLOWED',true,NULL),
 ('4400','Other income','অন্যান্য আয়','income','4000',false,'OTHER_INCOME',false,NULL),
 ('4500','Gain on asset disposal','সম্পদ বিক্রয়ে লাভ','income','4000',false,'ASSET_GAIN',true,NULL),
 -- Cost of sales
 ('5000','Cost of sales','বিক্রিত পণ্যের ব্যয়','cost_of_sales',NULL,true,NULL,false,NULL),
 ('5100','Cost of goods sold','বিক্রিত পণ্যের খরচ','cost_of_sales','5000',false,'COGS',true,NULL),
 ('5200','Production cost variance','উৎপাদন খরচ পার্থক্য','cost_of_sales','5000',false,'PROD_VARIANCE',true,NULL),
 ('5300','Purchase price variance','ক্রয়মূল্য পার্থক্য','cost_of_sales','5000',false,'PPV',true,NULL),
 ('5400','Production wastage','উৎপাদন অপচয়','cost_of_sales','5000',false,'WASTAGE',true,NULL),
 ('5500','Stock adjustment loss/gain','মজুদ সমন্বয়','cost_of_sales','5000',false,'STOCK_ADJ',true,NULL),
 ('5600','Production cost absorbed','উৎপাদনে শোষিত খরচ','cost_of_sales','5000',false,'PROD_ABSORBED',true,NULL),
 -- Expenses
 ('6000','Expenses','খরচ','expense',NULL,true,NULL,false,NULL),
 ('6100','Production salary','উৎপাদন বেতন','expense','6000',false,'SALARY_PRODUCTION',true,NULL),
 ('6110','Admin salary','অফিস বেতন','expense','6000',false,'SALARY_ADMIN',true,NULL),
 ('6120','Selling salary','বিক্রয় বেতন','expense','6000',false,'SALARY_SELLING',true,NULL),
 ('6200','Factory rent','কারখানা ভাড়া','expense','6000',false,'EXP_RENT',false,NULL),
 ('6210','Electricity','বিদ্যুৎ বিল','expense','6000',false,'EXP_ELECTRICITY',false,NULL),
 ('6220','Machine maintenance','মেশিন রক্ষণাবেক্ষণ','expense','6000',false,'EXP_MAINTENANCE',false,NULL),
 ('6300','Depreciation - machinery','অবচয় - মেশিনারি','expense','6000',false,'DEP_MACHINERY',true,NULL),
 ('6310','Depreciation - other assets','অবচয় - অন্যান্য','expense','6000',false,'DEP_OTHER',true,NULL),
 ('6400','Vehicle fuel and running','গাড়ির জ্বালানি ও খরচ','expense','6000',false,'EXP_VEHICLE',false,NULL),
 ('6410','Transport','পরিবহন','expense','6000',false,'EXP_TRANSPORT',false,NULL),
 ('6500','Office expenses','অফিস খরচ','expense','6000',false,'EXP_OFFICE',false,NULL),
 ('6600','Cash shortage/excess','নগদ ঘাটতি/উদ্বৃত্ত','expense','6000',false,'CASH_DIFF',true,NULL),
 ('6700','Loss on asset disposal','সম্পদ বিক্রয়ে ক্ষতি','expense','6000',false,'ASSET_LOSS',true,NULL),
 ('6900','Other expenses','অন্যান্য খরচ','expense','6000',false,'EXP_OTHER',false,NULL);

INSERT INTO accounts (code, name_en, name_bn, account_group, is_header, system_key, is_control, cash_kind)
SELECT code, name_en, name_bn, grp, header, sys, control, cash FROM coa ORDER BY code;

UPDATE accounts a SET parent_id = p.id
FROM coa c JOIN accounts p ON p.code = c.parent
WHERE a.code = c.code AND c.parent IS NOT NULL;

-- ---------------------------------------------------------------------
-- Expense categories (cost class drives costing: SRS BR-EXP-02)
-- ---------------------------------------------------------------------
INSERT INTO expense_categories (code, name_en, name_bn, account_id, cost_class)
SELECT v.code, v.name_en, v.name_bn, a.id, v.cost_class
FROM (VALUES
  ('RENT',        'Factory rent',          'কারখানা ভাড়া',        'EXP_RENT',        'factory_overhead'),
  ('ELECTRICITY', 'Electricity',           'বিদ্যুৎ বিল',          'EXP_ELECTRICITY', 'factory_overhead'),
  ('MAINTENANCE', 'Machine maintenance',   'মেশিন রক্ষণাবেক্ষণ',    'EXP_MAINTENANCE', 'factory_overhead'),
  ('FUEL',        'Vehicle fuel',          'গাড়ির জ্বালানি',        'EXP_VEHICLE',     'selling'),
  ('VEH_SERVICE', 'Vehicle servicing',     'গাড়ির সার্ভিসিং',       'EXP_VEHICLE',     'selling'),
  ('TOLL',        'Tolls and parking',     'টোল ও পার্কিং',        'EXP_VEHICLE',     'selling'),
  ('DRIVER_ALW',  'Driver allowance',      'ড্রাইভার ভাতা',        'EXP_VEHICLE',     'selling'),
  ('TRANSPORT',   'Transport and delivery','পরিবহন ও ডেলিভারি',    'EXP_TRANSPORT',   'selling'),
  ('OFFICE',      'Office expenses',       'অফিস খরচ',            'EXP_OFFICE',      'administrative'),
  ('OTHER',       'Other expenses',        'অন্যান্য খরচ',          'EXP_OTHER',       'administrative')
) AS v(code, name_en, name_bn, sys, cost_class)
JOIN accounts a ON a.system_key = v.sys;

-- ---------------------------------------------------------------------
-- Asset classes. Rates are yearly fractions. CONFIRM with the client's accountant.
-- ---------------------------------------------------------------------
INSERT INTO asset_classes (code, name_en, name_bn, default_method, default_rate, default_life_months,
                           cost_account_id, accum_dep_account_id, dep_expense_account_id, is_factory_overhead)
SELECT v.code, v.name_en, v.name_bn, v.method, v.rate, v.life,
       c.id, ad.id, de.id, v.factory
FROM (VALUES
  ('MACHINERY',  'Machinery',            'মেশিনারি',           'straight_line',    0.10, 120, 'FA_MACHINERY',  'AD_MACHINERY',  'DEP_MACHINERY', true),
  ('FURNITURE',  'Furniture',            'আসবাবপত্র',          'straight_line',    0.10, 120, 'FA_FURNITURE',  'AD_FURNITURE',  'DEP_OTHER',     false),
  ('AC',         'Air conditioners',     'এসি',               'straight_line',    0.20,  60, 'FA_AC',         'AD_AC',         'DEP_OTHER',     false),
  ('VEHICLE',    'Vehicles',             'যানবাহন',           'reducing_balance', 0.20, NULL,'FA_VEHICLE',    'AD_VEHICLE',    'DEP_OTHER',     false),
  ('ELECTRICAL', 'Electrical equipment', 'বৈদ্যুতিক সরঞ্জাম',  'straight_line',    0.20,  60, 'FA_ELECTRICAL', 'AD_ELECTRICAL', 'DEP_OTHER',     false),
  ('OTHER',      'Other fixed assets',   'অন্যান্য',           'straight_line',    0.10, 120, 'FA_OTHER',      'AD_OTHER',      'DEP_OTHER',     false)
) AS v(code, name_en, name_bn, method, rate, life, fa, ad, dep, factory)
JOIN accounts c  ON c.system_key  = v.fa
JOIN accounts ad ON ad.system_key = v.ad
JOIN accounts de ON de.system_key = v.dep;

-- ---------------------------------------------------------------------
-- Catalog: categories and attributes (colours are added by the client)
-- ---------------------------------------------------------------------
INSERT INTO item_categories (code, name_en, name_bn) VALUES
  ('FABRIC',      'Fabric',       'কাপড়'),
  ('YARN',        'Yarn',         'সুতা'),
  ('ACCESSORY',   'Accessories',  'আনুষঙ্গিক'),
  ('PACKAGING',   'Packaging',    'প্যাকেজিং'),
  ('SOFA_COVER',  'Sofa covers',  'সোফা কভার'),
  ('CUSHION',     'Cushion covers','কুশন কভার'),
  ('BED_SHEET',   'Bed sheets',   'বেডশিট'),
  ('COMFORTER',   'Comforters',   'কমফোর্টার'),
  ('CHAIR_COVER', 'Chair covers', 'চেয়ার কভার'),
  ('MATTRESS',    'Mattresses',   'ম্যাট্রেস');

INSERT INTO attributes (code, name_en, name_bn) VALUES
  ('fabric', 'Fabric', 'কাপড়'),
  ('size',   'Size',   'সাইজ'),
  ('colour', 'Colour', 'রং');

INSERT INTO attribute_values (attribute_id, code, name_en, name_bn, sort_order)
SELECT a.id, v.code, v.name_en, v.name_bn, v.ord
FROM attributes a
JOIN (VALUES
  ('fabric','TUR','Turkish','টার্কিশ',1), ('fabric','FUJ','Fujian','ফুজিয়ান',2), ('fabric','HON','Honeycomb','হানিকম্ব',3),
  ('size','3S','3-seat','৩ সিট',1), ('size','2S','2-seat','২ সিট',2), ('size','1S','1-seat','১ সিট',3),
  ('size','16IN','16 inch','১৬ ইঞ্চি',4), ('size','18IN','18 inch','১৮ ইঞ্চি',5),
  ('size','KG','King','কিং',6), ('size','QN','Queen','কুইন',7), ('size','DB','Double','ডাবল',8), ('size','SG','Single','সিঙ্গেল',9),
  ('size','STD','Standard','স্ট্যান্ডার্ড',10)
) AS v(attr, code, name_en, name_bn, ord) ON v.attr = a.code;

-- ---------------------------------------------------------------------
-- Permission catalogue: module.resource.action
-- Phase 1 names match x-permission in docs/api/openapi.yaml exactly.
-- ---------------------------------------------------------------------
INSERT INTO permissions (name, module, description_en) VALUES
  -- access
  ('access.user.view','access','View users'),
  ('access.user.create','access','Create users'),
  ('access.user.update','access','Change users, roles and scopes'),
  ('access.user.reset_password','access','Reset another user''s password'),
  ('access.role.view','access','View roles and permissions'),
  ('access.role.update','access','Change role permissions (System Admin only)'),
  ('access.permission.restrict','access','Switch off permissions for a user (System Admin only)'),
  ('access.session.manage','access','View and end user sessions'),
  ('settings.manage','access','Change system settings'),
  ('audit.view','access','Search the audit log'),
  -- dashboards
  ('dashboard.owner.view','dashboard','Owner dashboard'),
  ('dashboard.admin.view','dashboard','System admin dashboard'),
  ('dashboard.salesman.view','dashboard','Salesman dashboard'),
  -- approvals
  ('approval.view','approval','View approval requests'),
  ('approval.decide','approval','Approve or reject requests made by others'),
  -- parties
  ('party.view','party','View parties'),
  ('party.create','party','Create parties'),
  ('party.update','party','Update parties'),
  ('party.opening_balance.set','party','Set opening balances'),
  ('party.ledger.view','party','View ledgers and ageing'),
  ('party.contra.create','party','Contra settlement'),
  -- accounting
  ('accounting.account.view','accounting','View chart of accounts'),
  ('accounting.account.create','accounting','Add accounts'),
  ('accounting.voucher.view','accounting','View vouchers'),
  ('accounting.voucher.create','accounting','Create vouchers'),
  ('accounting.voucher.confirm','accounting','Confirm vouchers'),
  ('accounting.voucher.cancel','accounting','Cancel vouchers'),
  ('accounting.period.close','accounting','Close a period'),
  ('accounting.period.reopen','accounting','Reopen a closed period'),
  ('accounting.bank_reconciliation.manage','accounting','Bank reconciliation'),
  ('expense.view','accounting','View expenses'),
  ('expense.manage','accounting','Create and confirm expenses'),
  -- catalog
  ('catalog.item.view','catalog','View items'),
  ('catalog.item.create','catalog','Create and edit items'),
  ('catalog.product.view','catalog','View products, variants and sets'),
  ('catalog.product.create','catalog','Create and edit products, variants and sets'),
  ('catalog.bom.manage','catalog','Create and edit BOMs'),
  ('catalog.price.view','catalog','View price history'),
  ('catalog.price.update','catalog','Change prices'),
  ('cost.view','catalog','See cost, margin and profit figures'),
  -- inventory
  ('inventory.stock.view','inventory','View stock'),
  ('inventory.unit.view','inventory','Look up units by barcode'),
  ('inventory.label.print','inventory','Print barcode labels'),
  ('inventory.adjustment.create','inventory','Create stock adjustments'),
  ('inventory.adjustment.confirm','inventory','Confirm stock adjustments'),
  ('inventory.adjustment.approve','inventory','Approve adjustments above the limit'),
  ('inventory.count.manage','inventory','Run stock counts'),
  -- purchase
  ('purchase.order.view','purchase','View purchase orders'),
  ('purchase.order.create','purchase','Create purchase orders'),
  ('purchase.grn.view','purchase','View GRNs'),
  ('purchase.grn.create','purchase','Create GRNs'),
  ('purchase.grn.confirm','purchase','Confirm GRNs'),
  ('purchase.grn.cancel','purchase','Cancel GRNs'),
  ('purchase.bill.view','purchase','View purchase bills'),
  ('purchase.bill.create','purchase','Create purchase bills'),
  ('purchase.bill.confirm','purchase','Confirm purchase bills'),
  ('purchase.bill.request_edit','purchase','Request edits to confirmed bills'),
  ('purchase.bill.approve_edit','purchase','Approve or directly apply bill edits'),
  ('purchase.bill.cancel','purchase','Cancel purchase bills'),
  ('purchase.return.create','purchase','Create purchase returns'),
  ('purchase.return.confirm','purchase','Confirm purchase returns'),
  ('purchase.payment.view','purchase','View supplier payments'),
  ('purchase.payment.create','purchase','Pay suppliers'),
  -- sales
  ('sales.quotation.manage','sales','Quotations'),
  ('sales.order.manage','sales','Sales orders'),
  ('sales.invoice.view','sales','View sales invoices'),
  ('sales.invoice.create','sales','Create sales invoices'),
  ('sales.invoice.confirm','sales','Confirm sales invoices'),
  ('sales.invoice.request_edit','sales','Request edits to confirmed invoices'),
  ('sales.invoice.approve_edit','sales','Approve or directly apply invoice edits'),
  ('sales.invoice.cancel','sales','Cancel sales invoices'),
  ('sales.invoice.share','sales','Share invoices on WhatsApp'),
  ('sales.discount.apply','sales','Give discounts'),
  ('sales.price.override','sales','Change unit prices on invoices'),
  ('sales.credit_limit.override','sales','Sell above a customer''s credit limit'),
  ('sales.challan.create','sales','Create delivery challans'),
  ('sales.return.create','sales','Create sales returns'),
  ('sales.return.confirm','sales','Confirm sales returns'),
  ('sales.receipt.view','sales','View customer receipts'),
  ('sales.receipt.create','sales','Receive customer payments'),
  -- van
  ('van.trip.view','van','View van trips'),
  ('van.trip.manage','van','Open, load, return and close van trips'),
  -- production (milestone 1b)
  ('production.issue.manage','production','Issue materials to the floor'),
  ('production.entry.manage','production','Record production'),
  ('production.wastage.manage','production','Record wastage'),
  ('production.outsource.manage','production','Outsourced mattresses'),
  -- payroll (milestone 1b)
  ('payroll.employee.view','payroll','View employees'),
  ('payroll.employee.manage','payroll','Manage employees and salaries'),
  ('payroll.advance.manage','payroll','Salary advances'),
  ('payroll.bonus.manage','payroll','Festival bonuses'),
  ('payroll.run.manage','payroll','Calculate payroll runs'),
  ('payroll.run.approve','payroll','Approve payroll runs'),
  ('payroll.payment.create','payroll','Pay salaries'),
  -- assets (milestone 1b)
  ('asset.view','asset','View fixed assets'),
  ('asset.manage','asset','Manage fixed assets and disposals'),
  ('asset.depreciation.run','asset','Run depreciation'),
  ('asset.depreciation.approve','asset','Approve depreciation runs'),
  -- costing & reports (milestone 1c)
  ('costing.view','costing','View cost sheets'),
  ('costing.run','costing','Run and confirm the monthly costing'),
  ('report.financial.view','report','Trial balance, P&L, balance sheet, cash flow'),
  ('report.profit.view','report','Product profitability and demand reports'),
  ('report.stock.view','report','Stock and production reports'),
  ('report.party.view','report','Party and ageing reports'),
  -- transfer
  ('transfer.import','transfer','Import from Excel'),
  ('transfer.export','transfer','Export to Excel');

-- ---------------------------------------------------------------------
-- Roles (PRD 3.1) and their permissions (PRD 3.2)
-- ---------------------------------------------------------------------
INSERT INTO roles (name, name_bn, is_system) VALUES
  ('system_admin',       'সিস্টেম অ্যাডমিন',           true),
  ('owner',              'মালিক',                      true),
  ('accounts_manager',   'অ্যাকাউন্টস ম্যানেজার',       true),
  ('accounts_executive', 'অ্যাকাউন্টস এক্সিকিউটিভ',     true),
  ('store_production',   'স্টোর / প্রোডাকশন',          true),
  ('salesman',           'সেলসম্যান',                  true);

-- System Admin (the technical lead): everything, always. The database refuses to
-- remove a permission from this role or to restrict a System Admin user.
INSERT INTO role_has_permissions (permission_id, role_id)
SELECT p.id, r.id FROM permissions p, roles r WHERE r.name = 'system_admin';

-- Owner: every business permission and user management by default. Cannot change
-- roles, restrict users or change system settings; a System Admin can switch off
-- any of the owner's permissions, for the role or for one owner user.
INSERT INTO role_has_permissions (permission_id, role_id)
SELECT p.id, r.id FROM permissions p, roles r
WHERE r.name = 'owner'
  AND p.name NOT IN ('access.role.update', 'access.permission.restrict', 'settings.manage',
                     'dashboard.admin.view', 'access.session.manage');

-- Accounts Manager: all business permissions incl. approvals; no user admin, settings or audit
INSERT INTO role_has_permissions (permission_id, role_id)
SELECT p.id, r.id FROM permissions p, roles r
WHERE r.name = 'accounts_manager'
  AND p.module <> 'access'
  AND p.name NOT IN ('dashboard.admin.view');

-- Accounts Executive: day-to-day data entry; no approvals, cancels, overrides or period control
INSERT INTO role_has_permissions (permission_id, role_id)
SELECT p.id, r.id FROM permissions p, roles r
WHERE r.name = 'accounts_executive'
  AND p.module <> 'access'
  AND p.name NOT LIKE '%.approve%'
  AND p.name NOT LIKE '%.cancel'
  AND p.name NOT IN ('approval.decide', 'dashboard.owner.view', 'dashboard.admin.view',
                     'sales.discount.apply', 'sales.price.override', 'sales.credit_limit.override',
                     'accounting.period.close', 'accounting.period.reopen',
                     'inventory.adjustment.confirm', 'costing.run', 'payroll.payment.create');

-- Store / Production: stock, GRNs, BOMs, production, labels, counts
INSERT INTO role_has_permissions (permission_id, role_id)
SELECT p.id, r.id FROM permissions p, roles r
WHERE r.name = 'store_production'
  AND p.name IN ('party.view', 'catalog.item.view', 'catalog.product.view', 'catalog.bom.manage',
                 'inventory.stock.view', 'inventory.unit.view', 'inventory.label.print',
                 'inventory.adjustment.create', 'inventory.count.manage',
                 'purchase.order.view', 'purchase.grn.view', 'purchase.grn.create',
                 'production.issue.manage', 'production.entry.manage', 'production.wastage.manage',
                 'production.outsource.manage', 'sales.invoice.view', 'approval.view');

-- Salesman: customers and invoices only (PRD 3.3); own scope applied below
INSERT INTO role_has_permissions (permission_id, role_id)
SELECT p.id, r.id FROM permissions p, roles r
WHERE r.name = 'salesman'
  AND p.name IN ('party.view', 'party.create', 'catalog.product.view',
                 'inventory.stock.view', 'inventory.unit.view',
                 'sales.invoice.view', 'sales.invoice.create', 'sales.invoice.confirm', 'sales.invoice.share',
                 'van.trip.view', 'dashboard.salesman.view');

-- Default scopes: Store sees suppliers only through party filters in the API;
-- Salesman sees only own customers and invoices (BR-AUT-07)
INSERT INTO role_default_scopes (role_id, permission_id, scope)
SELECT r.id, p.id, 'own' FROM roles r, permissions p
WHERE r.name = 'salesman' AND p.name IN ('party.view', 'sales.invoice.view', 'van.trip.view');

-- ---------------------------------------------------------------------
-- Print templates (Blade views rendered by the PDF jobs)
-- ---------------------------------------------------------------------
INSERT INTO print_templates (doc_type, layout, locale, view_name)
SELECT d.doc_type, d.layout, l.locale, 'pdf.' || d.doc_type || '.' || d.layout
FROM (VALUES ('sales_invoice','a4'), ('sales_invoice','thermal80'), ('delivery_challan','a4'),
             ('payslip','a4'), ('unit_label','label'), ('purchase_bill','a4'),
             ('customer_receipt','a4'), ('customer_receipt','thermal80')) AS d(doc_type, layout),
     (VALUES ('en'), ('bn')) AS l(locale);

-- ---------------------------------------------------------------------
-- Built-in walk-in customer (BR-PTY-06)
-- ---------------------------------------------------------------------
INSERT INTO parties (code, name_en, name_bn, party_type, customer_category, is_walk_in)
VALUES ('P-00000', 'Walk-in customer', 'সাধারণ ক্রেতা', 'customer', 'retail', true);
INSERT INTO party_balances (party_id) SELECT id FROM parties WHERE is_walk_in;

COMMIT;
