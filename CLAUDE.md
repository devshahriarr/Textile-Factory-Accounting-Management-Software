# CLAUDE.md

All project instructions live in AGENTS.md, so every AI tool follows the same rules. Claude Code loads it through this import:

@AGENTS.md

## Claude Code specifics

- Start each session by reading `docs/planning/sprints/` to find the current sprint and slice. Say in one line which slice you are on.
- Use plan mode, or show a written plan, before a new sprint's slices or any change that touches money posting, permissions or the schema.
- Track the slice's steps with the todo list.
- Run the commands that prove the slice works (tests, lint, static analysis, schema tests) before saying it is done. Paste the summary lines of their output into the report.
- Do not `git push`. Commit on the slice branch; the user reviews, pushes and opens the pull request.
- The user writes in Bangla, Banglish or English. Reply in the user's language. Write code, comments, commits and repository docs in English.
