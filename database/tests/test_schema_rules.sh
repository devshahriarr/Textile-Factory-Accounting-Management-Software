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
INSERT INTO payroll_lines (payroll_run_id, employee_id, cost_type, monthly_salary, absence_deduction, overtime_amount, advance_recovery, net_pay)
VALUES (currval(pg_get_serial_sequence('payroll_runs','id')), currval(pg_get_serial_sequence('employees','id')), 'production', 15000, 1000, 800, 500, 15000);" "payroll_lines_check"

expect_ok "payroll example from SRS AT-11 (net 14,300) is accepted" "
INSERT INTO employees (code, name_en, section, cost_type, join_date) VALUES ('E-T2','Worker 2','sewing','production','2025-01-01');
INSERT INTO payroll_runs (period_id) VALUES (2);
INSERT INTO payroll_lines (payroll_run_id, employee_id, cost_type, monthly_salary, unpaid_absent_days, absence_deduction, overtime_hours, overtime_rate, overtime_amount, advance_recovery, net_pay)
VALUES (currval(pg_get_serial_sequence('payroll_runs','id')), currval(pg_get_serial_sequence('employees','id')), 'production', 15000, 2, 1000, 10, 80, 800, 500, 14300);"

expect_fail "only one open trip per vehicle" "
INSERT INTO locations (code, name_en, kind) VALUES ('VAN1','Van 1','vehicle');
INSERT INTO vehicles (code, registration_no, location_id) VALUES ('V1','DHAKA-METRO-1', currval(pg_get_serial_sequence('locations','id')));
INSERT INTO van_trips (trip_date, vehicle_id, salesman_id) VALUES ('2026-12-13', currval(pg_get_serial_sequence('vehicles','id')), 1);
INSERT INTO van_trips (trip_date, vehicle_id, salesman_id) VALUES ('2026-12-13', currval(pg_get_serial_sequence('vehicles','id')), 1);" "van_trips_one_open"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
