#!/usr/bin/env python3
"""Generate docs/design/fcm_schema.dbml for dbdiagram.io from a database that has
database/schema/fcm_schema.sql loaded.

Usage: python3 database/tools/generate_dbml.py --db fcm_test --out docs/design/fcm_schema.dbml
Then open https://dbdiagram.io/d, delete the sample code and paste the file in.

Tables are grouped by module (the same groups as erd.md). Domains are written as
their base type and named in the column note; CHECK lists of allowed values are
written as notes. Re-run after every schema change so the diagram never drifts.
"""
import argparse
import csv
import io
import re
import subprocess
from collections import defaultdict

from generate_erd import MODULES

DOMAIN_TYPES = {"money_bdt": "numeric(18,2)", "qty": "numeric(18,3)", "unit_cost": "numeric(18,4)",
                "rate": "numeric(9,4)", "doc_status": "varchar(20)"}


def query(db, sql):
    out = subprocess.run(["psql", "-X", "-d", db, "--csv", "-c", sql],
                         check=True, capture_output=True, text=True).stdout
    return list(csv.DictReader(io.StringIO(out)))


def quote(text):
    return "'" + text.replace("\\", "\\\\").replace("'", "\\'") + "'"


def ident(name):
    return name if re.fullmatch(r"[a-z_][a-z0-9_]*", name) else f'"{name}"'


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--db", default="fcm_test")
    ap.add_argument("--out", default="docs/design/fcm_schema.dbml")
    args = ap.parse_args()

    cols = query(args.db, """
        SELECT c.relname AS table_name, a.attname AS column_name, a.attnum,
               format_type(a.atttypid, a.atttypmod) AS type,
               t.typtype = 'd' AS is_domain, t.typname AS domain_name,
               a.attnotnull AS not_null, a.attidentity <> '' AS is_identity,
               pg_get_expr(d.adbin, d.adrelid) AS default_expr
        FROM pg_attribute a
        JOIN pg_class c ON c.oid = a.attrelid AND c.relkind = 'r'
        JOIN pg_namespace n ON n.oid = c.relnamespace AND n.nspname = 'public'
        JOIN pg_type t ON t.oid = a.atttypid
        LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
        WHERE a.attnum > 0 AND NOT a.attisdropped
        ORDER BY c.relname, a.attnum""")
    cons = query(args.db, """
        SELECT cl.relname AS table_name, con.contype, con.conname,
               pg_get_constraintdef(con.oid) AS def,
               (SELECT string_agg(a.attname, ',' ORDER BY k.ord)
                  FROM unnest(con.conkey) WITH ORDINALITY k(num, ord)
                  JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = k.num) AS cols,
               rcl.relname AS ref_table,
               (SELECT string_agg(a.attname, ',' ORDER BY k.ord)
                  FROM unnest(con.confkey) WITH ORDINALITY k(num, ord)
                  JOIN pg_attribute a ON a.attrelid = con.confrelid AND a.attnum = k.num) AS ref_cols
        FROM pg_constraint con
        JOIN pg_class cl ON cl.oid = con.conrelid
        JOIN pg_namespace n ON n.oid = cl.relnamespace AND n.nspname = 'public'
        LEFT JOIN pg_class rcl ON rcl.oid = con.confrelid
        WHERE con.contype IN ('p','u','f','c')
        ORDER BY cl.relname, con.conname""")
    idx = query(args.db, """
        SELECT t.relname AS table_name, i.relname AS index_name, ix.indisunique AS is_unique,
               pg_get_indexdef(ix.indexrelid) AS def,
               NOT EXISTS (SELECT 1 FROM pg_constraint c WHERE c.conindid = ix.indexrelid) AS standalone
        FROM pg_index ix
        JOIN pg_class t ON t.oid = ix.indrelid
        JOIN pg_class i ON i.oid = ix.indexrelid
        JOIN pg_namespace n ON n.oid = t.relnamespace AND n.nspname = 'public'
        ORDER BY t.relname, i.relname""")

    tables = defaultdict(list)
    for c in cols:
        tables[c["table_name"]].append(c)

    mapped = {t for ts in MODULES.values() for t in ts}
    if mapped != set(tables):
        raise SystemExit(f"MODULES out of date. Not in DB: {sorted(mapped - set(tables))}; "
                         f"not mapped: {sorted(set(tables) - mapped)}")

    pk, single_unique, checks, refs = defaultdict(list), defaultdict(set), defaultdict(list), []
    composite_unique = defaultdict(list)
    for c in cons:
        t, kind, colnames = c["table_name"], c["contype"], (c["cols"] or "").split(",")
        if kind == "p":
            pk[t] = colnames
        elif kind == "u":
            if len(colnames) == 1:
                single_unique[t].add(colnames[0])
            else:
                composite_unique[t].append(colnames)
        elif kind == "f":
            refs.append((t, colnames, c["ref_table"], c["ref_cols"].split(",")))
        elif kind == "c":
            checks[t].append(c["def"])

    # One-column CHECK ... IN (...) becomes a note on that column; others go to the table note.
    col_notes = defaultdict(list)
    table_checks = defaultdict(list)
    in_list = re.compile(r"CHECK \(\(\(?(\w+)\)?::text = ANY \(\(?ARRAY\[(.*?)\]\)?")
    for t, defs in checks.items():
        for d in defs:
            m = in_list.search(d)
            if m and d.count("ANY") == 1:
                values = re.findall(r"'([^']*)'", m.group(2))
                col_notes[(t, m.group(1))].append("one of: " + ", ".join(values))
            else:
                table_checks[t].append(d)

    out = ["// FCM — database schema for dbdiagram.io",
           "// Generated from database/schema/fcm_schema.sql by database/tools/generate_dbml.py.",
           "// Do not edit by hand: change the schema, then re-run the generator.",
           "// Open https://dbdiagram.io/d, clear the editor and paste this whole file.",
           "",
           "Project FCM {",
           "  database_type: 'PostgreSQL'",
           "  Note: 'Accounting and management system for a home-textile factory. PostgreSQL 16. "
           "money_bdt = numeric(18,2), qty = numeric(18,3), unit_cost = numeric(18,4).'",
           "}", ""]

    for module, names in MODULES.items():
        out.append(f"// ===== {module} =====")
        for t in names:
            out.append(f"Table {ident(t)} {{")
            for c in tables[t]:
                name = c["column_name"]
                typ = DOMAIN_TYPES.get(c["domain_name"], c["type"]) if c["is_domain"] == "t" else c["type"]
                for long, short in (("character varying", "varchar"), ("timestamp with time zone", "timestamptz"),
                                    ("character", "char"), ("double precision", "float8")):
                    typ = typ.replace(long, short)
                typ = f'"{typ}"' if (" " in typ or "[" in typ) else typ
                settings, notes = [], []
                if pk[t] == [name]:
                    settings.append("pk")
                    if c["is_identity"] == "t":
                        settings.append("increment")
                elif c["not_null"] == "t":
                    settings.append("not null")
                if name in single_unique[t]:
                    settings.append("unique")
                dflt = c["default_expr"]
                if dflt:
                    lit = re.fullmatch(r"'(.*)'::[\w ]+(\(\d+\))?", dflt)
                    if lit:
                        settings.append("default: " + quote(lit.group(1)))
                    elif re.fullmatch(r"-?\d+(\.\d+)?", dflt):
                        settings.append(f"default: {dflt}")
                    elif dflt in ("true", "false"):
                        settings.append(f"default: {dflt}")
                    else:
                        settings.append(f"default: `{dflt}`")
                if c["is_domain"] == "t":
                    notes.append(f"domain {c['domain_name']}")
                notes += col_notes.get((t, name), [])
                if c["domain_name"] == "doc_status":
                    notes.append("one of: draft, pending_approval, confirmed, edit_requested, cancelled")
                if notes:
                    settings.append("note: " + quote("; ".join(notes)))
                out.append(f"  {ident(name)} {typ}" + (f" [{', '.join(settings)}]" if settings else ""))

            index_lines = []
            if len(pk[t]) > 1:
                index_lines.append(f"    ({', '.join(pk[t])}) [pk]")
            for u in composite_unique[t]:
                index_lines.append(f"    ({', '.join(u)}) [unique]")
            for i in idx:
                if i["table_name"] != t or i["standalone"] != "t":
                    continue
                m = re.search(r"USING \w+ \((.*)\)( WHERE .*)?$", i["def"])
                expr = m.group(1)
                parts = [p.strip() for p in expr.split(",")]
                plain = all(re.fullmatch(r"\w+", p) for p in parts)
                target = ", ".join(parts) if plain else f"`{expr}`"
                opts = [f"name: {quote(i['index_name'])}"]
                if i["is_unique"] == "t":
                    opts.insert(0, "unique")
                if m.group(2):
                    opts.append("note: " + quote(m.group(2).strip()))
                index_lines.append(f"    ({target}) [{', '.join(opts)}]")
            if index_lines:
                out += ["", "  indexes {"] + index_lines + ["  }"]
            if table_checks[t]:
                out.append("")
                out.append("  Note: " + quote("Rules: " + " | ".join(table_checks[t])))
            out += ["}", ""]

    out.append("// ===== Relationships =====")
    for t, cs, rt, rcs in refs:
        if len(cs) == 1:
            out.append(f"Ref: {ident(t)}.{ident(cs[0])} > {ident(rt)}.{ident(rcs[0])}")
        else:
            out.append(f"Ref: {ident(t)}.({', '.join(cs)}) > {ident(rt)}.({', '.join(rcs)})")
    out.append("")

    for module, names in MODULES.items():
        out.append(f"TableGroup {ident(module.lower().replace(' & ', '_').replace(' ', '_'))} {{")
        out += [f"  {ident(t)}" for t in names]
        out += ["}", ""]

    with open(args.out, "w", encoding="utf-8") as f:
        f.write("\n".join(out))
    print(f"wrote {args.out}: {len(tables)} tables, {len(refs)} relationships")


if __name__ == "__main__":
    main()
