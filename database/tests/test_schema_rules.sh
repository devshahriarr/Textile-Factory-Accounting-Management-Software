#!/usr/bin/env bash
# Tests the database rules in fcm_schema.sql against a scratch database.
# Usage: DB=fcm_test ./database/tests/test_schema_rules.sh   (database must already have the schema loaded)
set -u
DB="${DB:-fcm_test}"
PSQL="psql -X -q -v ON_ERROR_STOP=1 -d $DB"
pass=0; fail=0

expect_ok()   { if out=$($PSQL -c "$2" 2>&1); then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1 -> $out"; fail=$((fail+1)); fi; }
expect_fail() { if out=$($PSQL -c "$2" 2>&1); then echo "FAIL  $1 (was accepted)"; fail=$((fail+1));
                elif echo "$out" | grep -q "$3"; then echo "PASS  $1"; pass=$((pass+1));
                else echo "FAIL  $1 -> unexpected error: $out"; fail=$((fail+1)); fi; }

# Fixture
$PSQL <<'SQL'
INSERT INTO users (name, username, password) VALUES ('Test Admin','t_admin','x'), ('Test Owner','t_owner','x');
INSERT INTO fiscal_years (code, short_code, start_date, end_date) VALUES ('2026-27','2627','2026-07-01','2027-06-30');
INSERT INTO periods (fiscal_year_id, period_no, start_date, end_date, status) VALUES
  (1, 5, '2026-11-01','2026-11-30','closed'),
  (1, 6, '2026-12-01','2026-12-31','open');
INSERT INTO accounts (code, name_en, account_group, system_key) VALUES
  ('1010','Cash in hand','asset','CASH'), ('4010','Sales','income','SALES');
INSERT INTO items (code, name_en, kind, stock_uom) VALUES ('FAB-TUR','Turkish fabric','raw','kg');
INSERT INTO locations (code, name_en, kind) VALUES ('MAIN','Main warehouse','warehouse');
SQL

expect_ok "balanced journal entry commits" "
BEGIN;
INSERT INTO journal_entries (entry_date, period_id, source_type, source_id, posted_by) VALUES ('2026-12-13', 2, 'test', 1, 1);
INSERT INTO journal_lines (journal_entry_id, account_id, debit) VALUES (currval(pg_get_serial_sequence('journal_entries','id')), 1, 1000);
INSERT INTO journal_lines (journal_entry_id, account_id, credit) VALUES (currval(pg_get_serial_sequence('journal_entries','id')), 2, 1000);
COMMIT;"

expect_fail "unbalanced journal entry is rejected at commit" "
BEGIN;
INSERT INTO journal_entries (entry_date, period_id, source_type, source_id, posted_by) VALUES ('2026-12-13', 2, 'test', 2, 1);
INSERT INTO journal_lines (journal_entry_id, account_id, debit) VALUES (currval(pg_get_serial_sequence('journal_entries','id')), 1, 1000);
INSERT INTO journal_lines (journal_entry_id, account_id, credit) VALUES (currval(pg_get_serial_sequence('journal_entries','id')), 2, 900);
COMMIT;" "JOURNAL_UNBALANCED"

expect_fail "posting into a closed period is rejected" "
INSERT INTO journal_entries (entry_date, period_id, source_type, source_id, posted_by) VALUES ('2026-11-15', 1, 'test', 3, 1);" "PERIOD_CLOSED"

expect_fail "entry date outside its period is rejected" "
INSERT INTO journal_entries (entry_date, period_id, source_type, source_id, posted_by) VALUES ('2027-01-05', 2, 'test', 4, 1);" "PERIOD_DATE_MISMATCH"

expect_fail "a line with both debit and credit is rejected" "
INSERT INTO journal_lines (journal_entry_id, account_id, debit, credit) VALUES (1, 1, 10, 10);" "check constraint"

expect_fail "journal lines cannot be updated" "UPDATE journal_lines SET debit = 5 WHERE id = 1;" "APPEND_ONLY"
expect_fail "journal lines cannot be deleted" "DELETE FROM journal_lines WHERE id = 1;" "APPEND_ONLY"

expect_fail "stock movement in a closed period is rejected" "
INSERT INTO stock_movements (movement_date, item_id, location_id, qty_in, unit_cost, value, source_type, source_id)
VALUES ('2026-11-20', 1, 1, 10, 500, 5000, 'test', 1);" "PERIOD_CLOSED"

expect_ok "stock movement in an open period is accepted" "
INSERT INTO stock_movements (movement_date, item_id, location_id, qty_in, unit_cost, value, source_type, source_id)
VALUES ('2026-12-13', 1, 1, 10, 500, 5000, 'test', 1);"

expect_fail "negative stock balance is rejected" "
INSERT INTO stock_balances (item_id, location_id, qty_on_hand, avg_cost) VALUES (1, 1, -1, 500);" "stock_balances_qty_on_hand_check"

expect_fail "audit log rows cannot be deleted" "
INSERT INTO audit_logs (event, module, prev_hash, hash) VALUES ('test','test', repeat('0',64), repeat('a',64));
DELETE FROM audit_logs;" "APPEND_ONLY"

expect_fail "an approver cannot approve their own request" "
INSERT INTO approval_requests (action, subject_type, subject_id, payload, reason, status, requested_by, decided_by)
VALUES ('sales_invoice.edit','sales_invoice',1,'{}','x','approved',1,1);" "approval_requests_check"

expect_ok "self-approval is recorded as self_approved" "
INSERT INTO approval_requests (action, subject_type, subject_id, payload, reason, status, requested_by, decided_by)
VALUES ('sales_invoice.edit','sales_invoice',1,'{}','x','self_approved',2,2);"

expect_fail "party phone must be a Bangladeshi mobile number" "
INSERT INTO parties (code, name_en, party_type, customer_category, phone) VALUES ('P-T1','Bad phone','customer','retail','12345');" "parties_phone_check"

expect_fail "a customer needs a category" "
INSERT INTO parties (code, name_en, party_type) VALUES ('P-T2','No category','customer');" "parties_check"

expect_fail "payroll net pay must match its parts" "
INSERT INTO employees (code, name_en, section, cost_type, join_date) VALUES ('E-T1','Worker','sewing','production','2025-01-01');
INSERT INTO payroll_runs (period_id) VALUES (2);
INSERT INTO payroll_lines (payroll_run_id, employee_id, cost_type, monthly_salary, overtime_amount, advance_recovery, net_pay)
VALUES (currval(pg_get_serial_sequence('payroll_runs','id')), currval(pg_get_serial_sequence('employees','id')), 'production', 15000, 800, 500, 16000);" "payroll_lines_check"

expect_ok "salary 15,000 + overtime 800 - advance 500 = net 15,300 is accepted" "
INSERT INTO employees (code, name_en, section, cost_type, join_date) VALUES ('E-T2','Worker 2','sewing','production','2025-01-01');
INSERT INTO payroll_runs (period_id) VALUES (2);
INSERT INTO payroll_lines (payroll_run_id, employee_id, cost_type, monthly_salary, overtime_amount, advance_recovery, net_pay)
VALUES (currval(pg_get_serial_sequence('payroll_runs','id')), currval(pg_get_serial_sequence('employees','id')), 'production', 15000, 800, 500, 15300);"

expect_fail "only one open trip per vehicle" "
INSERT INTO locations (code, name_en, kind) VALUES ('VAN1','Van 1','vehicle');
INSERT INTO vehicles (code, registration_no, location_id) VALUES ('V1','DHAKA-METRO-1', currval(pg_get_serial_sequence('locations','id')));
INSERT INTO van_trips (trip_date, vehicle_id, salesman_id) VALUES ('2026-12-13', currval(pg_get_serial_sequence('vehicles','id')), 1);
INSERT INTO van_trips (trip_date, vehicle_id, salesman_id) VALUES ('2026-12-13', currval(pg_get_serial_sequence('vehicles','id')), 1);" "van_trips_one_open"

echo

# Access: System Admin is unrestricted; only a System Admin restricts others
$PSQL <<'SQL' >/dev/null
INSERT INTO roles (name, is_system) VALUES ('system_admin', true), ('owner', true);
INSERT INTO permissions (name, module) VALUES ('sales.invoice.cancel','sales');
INSERT INTO model_has_roles (role_id, model_type, model_id)
  SELECT r.id, 'App\Models\User', u.id FROM roles r, users u
  WHERE (r.name, u.username) IN (('system_admin','t_admin'), ('owner','t_owner'));
INSERT INTO role_has_permissions (permission_id, role_id) SELECT p.id, r.id FROM permissions p, roles r;
SQL

expect_ok "System Admin can switch off a permission for the owner" "
INSERT INTO user_permission_denials (user_id, permission_id, denied_by)
SELECT (SELECT id FROM users WHERE username='t_owner'), id, (SELECT id FROM users WHERE username='t_admin')
FROM permissions WHERE name='sales.invoice.cancel';"

expect_fail "the owner cannot restrict anyone" "
DELETE FROM user_permission_denials;
INSERT INTO user_permission_denials (user_id, permission_id, denied_by)
SELECT (SELECT id FROM users WHERE username='t_owner'), id, (SELECT id FROM users WHERE username='t_owner')
FROM permissions WHERE name='sales.invoice.cancel';" "NOT_SYSTEM_ADMIN"

expect_fail "a System Admin cannot be restricted" "
INSERT INTO user_permission_denials (user_id, permission_id, denied_by)
SELECT (SELECT id FROM users WHERE username='t_admin'), id, (SELECT id FROM users WHERE username='t_admin')
FROM permissions WHERE name='sales.invoice.cancel';" "SYSTEM_ADMIN_UNRESTRICTED"

expect_fail "System Admin role keeps every permission" "
DELETE FROM role_has_permissions WHERE role_id = (SELECT id FROM roles WHERE name='system_admin');" "SYSTEM_ADMIN_UNRESTRICTED"

expect_ok "owner role permissions can be removed" "
DELETE FROM role_has_permissions WHERE role_id = (SELECT id FROM roles WHERE name='owner');"

expect_fail "a GRN charge must be paid now or owed to a transporter" "
INSERT INTO parties (code, name_en, party_type) VALUES ('S-T1','Fabric supplier','supplier');
INSERT INTO grns (doc_date, party_id, location_id) VALUES ('2026-12-13', currval(pg_get_serial_sequence('parties','id')), 1);
INSERT INTO grn_charges (grn_id, charge_type, amount) VALUES (currval(pg_get_serial_sequence('grns','id')), 'transport', 1200);" "grn_charges_check"

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
