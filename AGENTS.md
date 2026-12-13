# AGENTS.md — instructions for AI coding agents working on FCM

FCM is a web-based accounting and management system for a small home-textile factory in Bangladesh: purchases, stock with per-unit barcodes, production, wholesale/retail/van sales, payroll, accounting, fixed assets, monthly costing and reports. Owner of the project: Inovetica IT. Every agent (Claude Code, Codex, Cursor, Antigravity, Copilot or any other) follows this file.

## 1. Read before you work

The rows are ordered by how much each source wins when they disagree.

| Source | Path | Use it for |
| --- | --- | --- |
| SRS | `docs/SRS/srs.md` | **What** to build, in detail: use cases (UC-xx), business rules (BR-xxx), functional requirements (FR-xxx), acceptance tests (AT-xx). The final word on behaviour. |
| PRD | `docs/PRD/prd.md` | **Why**: roles, scope, priorities, what is out of scope. |
| System Design | `docs/design/system-design.md` | **How**: architecture, modules, posting engine, caching, deployment. |
| Database schema | `database/schema/fcm_schema.sql` | The contract for tables, columns and database rules. ERD: `docs/design/erd.md`. Seed: `database/seeds/fcm_seed.sql`. |
| API spec | `docs/api/openapi.yaml` | The contract for endpoints, request/response shapes and `x-permission`. |
| Engineering standards | `docs/engineering/engineering-standards.md` | Patterns, coding standards, security practices, review checklist, Definition of Done. **Every change must meet it.** |
| Sprint plan | `docs/planning/phase1-sprint-plan.md` | Order of work: 12 two-week sprints (Sprint 0 = setup). |
| Sprint slices | `docs/planning/sprints/sprint-NN.md` | The current sprint broken into small slices, with status. Created by the agent (section 3). |

The `.docx`/`.pdf` files are formatted exports of the same documents. Read the `.md` files.

If two sources disagree, or a requirement is missing or unclear: **stop and ask the user**. Do not guess, and do not invent requirements, numbers, permissions or business rules.

## 2. Decisions already made (do not reopen)

- **Stack:** Laravel 12 API-only modular monolith (PHP 8.3), PostgreSQL 16, Redis + Horizon, Next.js 15 + TypeScript, Docker Compose on a VPS, GitHub Actions.
- **Money:** exact decimals; strings in JSON; never floats. Posting through one `PostingService` only. Journal, stock movements, unit events and audit log are append-only.
- **Fabric:** stocked in kg; labour and overhead are allocated by fabric kg in a month-end costing run.
- **Payroll in Version 1:** records salary paid per employee per month (salary + overtime amount + bonus − advance recovery). **No attendance, leave or late tracking; no absence deductions.**
- **Purchases:** transport/loading charges are entered on the GRN (paid now or owed to a transporter) or on the bill, and added to stock cost (landed cost).
- **Access:** six roles. The **System Admin** (technical lead) always has every permission, cannot be restricted, and alone can change role permissions or switch off any permission for any user, the Owner included (`user_permission_denials`).
- **Maker–checker:** a user never approves their own request; a maker who holds the approve permission is self-approved and logged.
- **Languages:** English and Bangla on every screen, message and PDF.
- **Out of scope for Version 1:** VAT/Mushak, e-commerce, mobile apps, attendance.

## 3. How to work: sprint → slices → pull requests

1. **Find the current sprint.** Read `docs/planning/phase1-sprint-plan.md`, then `docs/planning/sprints/`. The current sprint is the lowest-numbered one whose file is missing or has unfinished slices.
2. **Plan the sprint as slices** (when its file does not exist yet). Write `docs/planning/sprints/sprint-NN.md` using the template in section 6:
   - Each slice is one pull request and about half a day to one day of work.
   - Each slice is a vertical piece that can be tested on its own (migration + action + endpoint + test, or one screen).
   - Each slice names the SRS/PRD items it covers, the files it will touch, and its acceptance checks.
   - Order slices so each builds on merged work.
   - **Show the plan to the user and wait for approval before coding.**
3. **Do one slice at a time:**
   1. `git checkout main && git pull`, then create a branch: `feature/sNN-<short-name>` (or `fix/…`, `docs/…`, `chore/…`).
   2. Re-read the exact SRS rules and API/schema parts the slice touches.
   3. Write tests first where practical (Pest / Vitest), then the code, following the engineering standards.
   4. Run everything the slice touches: lint, static analysis, tests, schema tests. All green.
   5. Update the docs the slice changes: OpenAPI, schema file + `erd.md` + `fcm_schema.dbml`, README, translations.
   6. Commit with Conventional Commits (`feat(sales): …`). Small commits are fine; one slice = one branch.
   7. Tick the slice in `sprint-NN.md`. Note anything left open.
   8. **Stop and report:** what was done, how it was tested, which commands to run, anything you need from the user. Then wait before starting the next slice, unless the user said to continue.
4. **Sprint end:** check the sprint's exit criteria in the sprint plan. List what to demo to the client.

## 4. Hard rules

- **Never:**
  - Push to `main` or force-push anything. The user pushes and merges pull requests.
  - Commit secrets (`.env`, keys, passwords, tokens). Use `.env.example` with names only.
  - Edit a migration that is already on `main`; add a new one.
  - Change a business rule, permission name, account `system_key` or document status to make a test pass; ask instead.
  - Delete or update rows in append-only tables in application code; corrections are reversals.
  - Use floats for money or quantities.
  - Add a dependency without saying why in the pull request.
  - Disable a test, a lint rule or static analysis to get green.
- **Always:**
  - Check permission on the server for every endpoint (`x-permission` in the spec).
  - Put user-facing text in both `en` and `bn` translation files.
  - Keep `database/schema/fcm_schema.sql`, migrations, `erd.md`, `fcm_schema.dbml` and `openapi.yaml` in step with the code.
  - Run multi-table writes in one transaction, with side effects after commit.
- **When unsure:** stop and ask one clear question, with the options and your recommendation.

## 5. Repository map and commands

```
api/                      Laravel 12 API (created in Sprint 0)
web/                      Next.js 15 app (created in Sprint 0)
database/                 Reference schema, seed, schema tests, ERD/DBML generators
docs/PRD, docs/SRS        Requirements (.md for agents, .docx/.pdf for people)
docs/design               System design, ERD (Mermaid), DBML (dbdiagram.io)
docs/api                  OpenAPI 3.1 spec
docs/engineering          Engineering standards
docs/planning             Sprint plan and sprint slice files
```

Database checks (PostgreSQL 16 required):

```bash
bash database/tests/test_seed.sh            # builds scratch DBs, runs seed + schema rule tests
cd database/tools && python3 generate_erd.py --db <db> --out ../../docs/design/erd.md
cd database/tools && python3 generate_dbml.py --db <db> --out ../../docs/design/fcm_schema.dbml
```

App commands are added here in Sprint 0: Docker Compose up, migrate + seed, Pint, PHPStan, Pest, ESLint, Vitest, Playwright. **Keep this section current.**

## 6. Sprint slice file template

```markdown
# Sprint NN — <theme> (weeks X–Y)

Goal: <one sentence from the sprint plan>
Exit criteria: <copied from the sprint plan>

| # | Slice | Covers (SRS/PRD) | Branch | Status |
| --- | --- | --- | --- | --- |
| 1 | <short name> | UC-02, BR-AUT-01..03 | feature/s01-login | todo / in progress / review / done |

## Slice 1 — <short name>
- What: <2–3 lines>
- Touches: <files/modules, migrations, endpoints, screens>
- Acceptance checks: <testable bullets, incl. permission and Bangla text>
- Notes / open questions:
```
