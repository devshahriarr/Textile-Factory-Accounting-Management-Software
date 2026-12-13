#!/usr/bin/env bash
# Checks the seed data against the schema and the API spec.
# Usage: DB=fcm_seed_check database/tests/test_seed.sh   (database must be empty or absent)
set -uo pipefail
cd "$(dirname "$0")/../.."
DB=${DB:-fcm_seed_check}
PSQL="psql -X -q -v ON_ERROR_STOP=1 -d $DB"
pass=0; fail=0

dropdb --if-exists "$DB" && createdb "$DB" || exit 1
$PSQL -f database/schema/fcm_schema.sql >/dev/null || { echo "schema failed"; exit 1; }
$PSQL -f database/seeds/fcm_seed.sql    >/dev/null || { echo "seed failed";   exit 1; }

check() {  # check "<name>" "<sql returning one value>" "<expected>"
  local got; got=$($PSQL -At -c "$2" 2>&1)
  if [[ "$got" == "$3" ]]; then echo "PASS  $1"; pass=$((pass+1))
  else echo "FAIL  $1 (expected '$3', got '$got')"; fail=$((fail+1)); fi
}

check "12 periods cover the fiscal year without gaps" \
  "select count(*) = 12 and min(start_date) = '2026-07-01' and max(end_date) = '2027-06-30'
     and bool_and(start_date = lag_end + 1 or lag_end is null)
   from (select start_date, end_date, lag(end_date) over (order by period_no) lag_end from periods) p" t
check "every period is open" "select count(*) from periods where status <> 'open'" 0
check "only header accounts lack a parent among top-level codes" \
  "select count(*) from accounts where parent_id is null and not is_header" 0
check "every posting key used by the posters exists" \
  "select count(*) from unnest(array['CASH','AR_CONTROL','AP_CONTROL','GRN_CLEARING','RM_STOCK','WIP','FG_STOCK',
     'VAN_STOCK','PROVIDER_STOCK','COGS','SALES_WHOLESALE','SALES_RETAIL','SALES_VAN','SALES_RETURNS',
     'DISCOUNT_ALLOWED','PPV','STOCK_ADJ','WASTAGE','PROD_ABSORBED','PROD_VARIANCE','SALARY_PAYABLE',
     'EMP_ADVANCE','OPENING_EQUITY','CASH_DIFF','RETAINED_EARNINGS']) k
   where not exists (select 1 from accounts a where a.system_key = k)" 0
check "account group matches the code's first digit" \
  "select count(*) from accounts where left(code,1) <> case account_group when 'asset' then '1' when 'liability' then '2'
     when 'equity' then '3' when 'income' then '4' when 'cost_of_sales' then '5' else '6' end" 0
check "four cash/bank accounts" "select count(*) from accounts where cash_kind is not null" 4
check "a number series per document type" "select count(*) from number_series" 27
check "six system roles" "select count(*) from roles where is_system" 6
check "System Admin has every permission" \
  "select count(*) from permissions p where not exists (select 1 from role_has_permissions x
     join roles r on r.id = x.role_id where r.name = 'system_admin' and x.permission_id = p.id)" 0
check "owner cannot change roles, restrict users or change settings" \
  "select count(*) from role_has_permissions x join roles r on r.id = x.role_id join permissions p on p.id = x.permission_id
   where r.name = 'owner' and p.name in ('access.role.update','access.permission.restrict','settings.manage')" 0
check "owner has every business permission" \
  "select count(*) from permissions p where p.module not in ('access','dashboard') and not exists (select 1 from role_has_permissions x
     join roles r on r.id = x.role_id where r.name = 'owner' and x.permission_id = p.id)" 0
check "accounts executive cannot approve, cancel or override" \
  "select count(*) from role_has_permissions x join roles r on r.id = x.role_id join permissions p on p.id = x.permission_id
   where r.name = 'accounts_executive' and (p.name like '%approve%' or p.name like '%.cancel' or p.name like '%override%'
     or p.name = 'approval.decide')" 0
check "salesman cannot see cost or other modules" \
  "select count(*) from role_has_permissions x join roles r on r.id = x.role_id join permissions p on p.id = x.permission_id
   where r.name = 'salesman' and p.module not in ('party','catalog','inventory','sales','van','dashboard')
     or (r.name = 'salesman' and p.name = 'cost.view')" 0
check "salesman sees own invoices only" \
  "select scope from role_default_scopes s join roles r on r.id = s.role_id join permissions p on p.id = s.permission_id
   where r.name = 'salesman' and p.name = 'sales.invoice.view'" own
check "exactly one walk-in customer" "select count(*) from parties where is_walk_in" 1
check "no users are seeded" "select count(*) from users" 0

# every x-permission in the API spec must exist
missing=$(grep -oE 'x-permission: *[a-z_.]+' docs/api/openapi.yaml | awk '{print $2}' | sort -u |
  while read -r p; do
    [[ $($PSQL -At -c "select count(*) from permissions where name = '$p'") == 1 ]] || echo "$p"
  done)
if [[ -z "$missing" ]]; then echo "PASS  every x-permission in openapi.yaml is seeded"; pass=$((pass+1))
else echo "FAIL  permissions missing from seed: $missing"; fail=$((fail+1)); fi

# the schema rule tests use their own fixture with fixed ids, so they run on a
# separate schema-only database to confirm the schema change made with the seed
RULES_DB=${DB}_rules
dropdb --if-exists "$RULES_DB" && createdb "$RULES_DB" &&
  psql -X -q -v ON_ERROR_STOP=1 -d "$RULES_DB" -f database/schema/fcm_schema.sql >/dev/null
if DB=$RULES_DB database/tests/test_schema_rules.sh >/dev/null 2>&1; then
  echo "PASS  schema rule tests still pass"; pass=$((pass+1))
else echo "FAIL  schema rule tests"; fail=$((fail+1)); fi

echo "----"; echo "$pass passed, $fail failed"
[[ $fail -eq 0 ]]
