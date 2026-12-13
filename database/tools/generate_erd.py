#!/usr/bin/env python3
"""Generate docs/design/erd.md (Mermaid ER diagrams, one per module) from a
database that has database/schema/fcm_schema.sql loaded.

Usage: python3 database/tools/generate_erd.py --db fcm_test --out docs/design/erd.md
Requires psql on PATH. Re-run after every schema change so the ERD never drifts.
"""
import argparse
import csv
import io
import subprocess
from collections import defaultdict

MODULES = {
    "Access": ["users", "roles", "permissions", "model_has_roles", "model_has_permissions",
               "role_has_permissions", "permission_scopes", "role_default_scopes", "role_ip_allowlist",
               "login_attempts"],
    "Core & audit": ["companies", "settings", "fiscal_years", "periods", "number_series", "attachments",
                     "notifications", "print_templates", "audit_logs", "approval_requests"],
    "Parties & accounting": ["parties", "party_balances", "party_opening_balances", "contra_settlements",
                             "accounts", "journal_entries", "journal_lines", "vouchers", "voucher_lines",
                             "bank_reconciliations", "bank_reconciliation_lines", "expense_categories",
                             "expenses", "recurring_expenses"],
    "Catalog": ["item_categories", "items", "products", "product_images", "attributes", "attribute_values",
                "variants", "variant_attribute_values", "product_sets", "product_set_components", "boms",
                "bom_lines", "prices", "custom_size_rates", "custom_size_specs"],
    "Inventory & units": ["locations", "stock_movements", "stock_balances", "units", "unit_serial_counters",
                          "unit_events", "stock_adjustments", "stock_adjustment_lines",
                          "stock_adjustment_line_units", "stock_counts", "stock_count_lines", "stock_count_scans"],
    "Purchase": ["purchase_orders", "purchase_order_lines", "grns", "grn_lines", "purchase_bills",
                 "purchase_bill_grns", "purchase_bill_lines", "purchase_bill_charges", "purchase_returns",
                 "purchase_return_lines", "supplier_payments", "payment_allocations"],
    "Production & outsourcing": ["material_issues", "material_issue_lines", "production_entries",
                                 "production_entry_lines", "wastage_entries", "provider_rates", "outsource_sends",
                                 "outsource_send_lines", "outsource_receives", "outsource_receive_lines",
                                 "costing_runs", "costing_lines", "costing_rates"],
    "Sales & van": ["quotations", "quotation_lines", "sales_orders", "sales_order_lines", "sales_invoices",
                    "sales_invoice_lines", "sales_invoice_line_units", "document_versions", "delivery_challans",
                    "delivery_challan_lines", "sales_returns", "sales_return_lines", "sales_return_line_units",
                    "customer_receipts", "receipt_allocations", "whatsapp_shares", "vehicles", "van_trips",
                    "van_trip_movements"],
    "Payroll": ["employees", "salary_history", "leave_types", "attendance_months", "attendance_leaves",
                "festival_bonuses", "festival_bonus_lines", "advances", "advance_instalments", "payroll_runs",
                "payroll_lines", "salary_payments"],
    "Assets & transfer": ["asset_classes", "assets", "depreciation_runs", "depreciation_lines", "asset_disposals",
                          "import_jobs", "import_errors", "export_jobs"],
}

# Audit columns are on almost every table; leaving them out keeps the diagrams readable.
HIDDEN = {"created_at", "updated_at", "created_by", "updated_by", "lock_version"}


def query(db, sql):
    out = subprocess.run(["psql", "-X", "-d", db, "--csv", "-c", sql],
                         check=True, capture_output=True, text=True).stdout
    return list(csv.DictReader(io.StringIO(out)))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--db", default="fcm_test")
    ap.add_argument("--out", default="docs/design/erd.md")
    args = ap.parse_args()

    cols = query(args.db, """
        SELECT c.table_name, c.column_name, c.ordinal_position,
               COALESCE(c.domain_name, c.udt_name) AS type
        FROM information_schema.columns c
        JOIN information_schema.tables t USING (table_schema, table_name)
        WHERE c.table_schema = 'public' AND t.table_type = 'BASE TABLE'
        ORDER BY c.table_name, c.ordinal_position""")
    pks = query(args.db, """
        SELECT tc.table_name, kcu.column_name
        FROM information_schema.table_constraints tc
        JOIN information_schema.key_column_usage kcu USING (constraint_schema, constraint_name)
        WHERE tc.table_schema='public' AND tc.constraint_type='PRIMARY KEY'""")
    fks = query(args.db, """
        SELECT cl.relname AS table_name, a.attname AS column_name, rcl.relname AS ref_table,
               EXISTS (SELECT 1 FROM pg_index i WHERE i.indrelid = con.conrelid AND i.indisunique
                       AND i.indnatts = 1 AND i.indkey[0] = con.conkey[1]) AS is_unique,
               a.attnotnull AS not_null
        FROM pg_constraint con
        JOIN pg_class cl  ON cl.oid = con.conrelid
        JOIN pg_class rcl ON rcl.oid = con.confrelid
        JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = con.conkey[1]
        WHERE con.contype = 'f' AND cl.relnamespace = 'public'::regnamespace""")

    table_cols = defaultdict(list)
    for r in cols:
        table_cols[r["table_name"]].append(r)
    pk_set = {(r["table_name"], r["column_name"]) for r in pks}
    fk_set = {(r["table_name"], r["column_name"]) for r in fks}

    all_tables = set(table_cols)
    mapped = {t for ts in MODULES.values() for t in ts}
    missing = sorted(all_tables - mapped)
    unknown = sorted(mapped - all_tables)
    if missing or unknown:
        raise SystemExit(f"Module map out of date. Unmapped: {missing}; not in DB: {unknown}")

    lines = ["# FCM — Entity relationship diagrams", "",
             "Generated from `database/schema/fcm_schema.sql` by `database/tools/generate_erd.py`. "
             "Do not edit by hand; change the schema and re-run the script.", "",
             f"{len(all_tables)} tables in {len(MODULES)} modules. Audit columns "
             "(`created_at`, `updated_at`, `created_by`, `updated_by`, `lock_version`) are left out of the "
             "diagrams. Relationships to tables in other modules are listed under each diagram.", ""]
    lines.append("## Contents")
    lines += [f"- [{m}](#{m.lower().replace(' & ', '--').replace(' ', '-')})" for m in MODULES]
    lines.append("")

    for module, tables in MODULES.items():
        tset = set(tables)
        lines += [f"## {module}", "", "```mermaid", "erDiagram"]
        for t in tables:
            lines.append(f"  {t} {{")
            for c in table_cols[t]:
                if c["column_name"] in HIDDEN:
                    continue
                keys = []
                if (t, c["column_name"]) in pk_set:
                    keys.append("PK")
                if (t, c["column_name"]) in fk_set:
                    keys.append("FK")
                typ = c["type"].replace(" ", "_")
                lines.append(f"    {typ} {c['column_name']}{(' ' + ','.join(keys)) if keys else ''}")
            lines.append("  }")
        external = []
        for r in fks:
            if r["table_name"] not in tset or r["column_name"] in HIDDEN:
                continue
            if r["ref_table"] in tset:
                many = "|o" if r["is_unique"] == "t" else "}o"
                one = "||" if r["not_null"] == "t" else "|o"
                lines.append(f"  {r['ref_table']} {one}--{many} {r['table_name']} : \"{r['column_name']}\"")
            else:
                external.append(f"`{r['table_name']}.{r['column_name']}` → `{r['ref_table']}`")
        lines += ["```", ""]
        if external:
            lines.append("Links to other modules: " + "; ".join(sorted(set(external))) + ".")
            lines.append("")

    with open(args.out, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
    print(f"wrote {args.out}: {len(all_tables)} tables")


if __name__ == "__main__":
    main()
