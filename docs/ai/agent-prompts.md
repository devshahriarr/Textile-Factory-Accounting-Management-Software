# Prompts for AI coding agents

Copy a prompt into Claude Code, Codex, Cursor, Antigravity or any other coding agent, opened at the repository root. The prompts work even in tools that do not read `AGENTS.md` by themselves, because they tell the agent to read it first.

## 1. Start (or plan) the current sprint

```text
You are the lead developer on FCM, an accounting and management system for a textile factory. Work in this repository.

1. Read AGENTS.md completely and follow it as your rules for this session.
2. Then read, in this order: docs/planning/phase1-sprint-plan.md, docs/engineering/engineering-standards.md, docs/SRS/srs.md, docs/PRD/prd.md, docs/design/system-design.md. Skim database/schema/fcm_schema.sql and docs/api/openapi.yaml for the parts the sprint touches.
3. Find the current sprint (AGENTS.md section 3). If its file docs/planning/sprints/sprint-NN.md does not exist, create it from the template in AGENTS.md section 6:
   - split the sprint into small vertical slices, each one pull request and about half a day to one day of work;
   - for every slice, list the SRS/PRD items it covers (UC/BR/FR/AT ids), the files and modules it touches, and testable acceptance checks (including permission checks and Bangla text);
   - order the slices so each builds on the previous one.
4. Show me the slice plan and any questions or conflicts you found between the documents. Do NOT write code until I approve the plan.

Rules: do not push to any remote, never commit secrets, never invent requirements. If something is unclear or the documents disagree, stop and ask me, with your recommended option.
```

## 2. Do the next slice

```text
Continue FCM. Follow AGENTS.md and docs/engineering/engineering-standards.md.

1. Open the current docs/planning/sprints/sprint-NN.md and take the first slice that is not done. Tell me in one line which slice it is.
2. git checkout main && git pull, then create the slice branch named in the file.
3. Re-read the exact SRS rules, schema tables and OpenAPI operations this slice touches.
4. Implement the slice: tests first where practical, then code. Keep controllers thin, business rules in Actions, money exact, permissions checked on the server, text in both en and bn.
5. Run lint, static analysis and all affected tests (and database/tests if the schema changed) until everything is green. Update OpenAPI, schema file, erd.md, fcm_schema.dbml and translations if the slice changed them.
6. Commit with Conventional Commits on the slice branch. Do not push.
7. Mark the slice in sprint-NN.md, then report: what changed, files touched, how it was tested (with the command output summary), how I can try it, and anything you need from me. Then stop and wait.
```

## 3. Short follow-ups

- **Fix review comments:** `Apply these review comments to the current slice branch, rerun the tests, commit, and report: <paste comments>`
- **Requirement changed:** `The client changed this requirement: <describe>. Before any code, list which documents (PRD, SRS, schema, OpenAPI, sprint file) and which code must change, and propose the edits. Wait for my approval.`
- **Sprint finished:** `Check the current sprint against its exit criteria and the Definition of Done in the engineering standards. List what is missing, and write a 15-minute client demo script for what was built.`
