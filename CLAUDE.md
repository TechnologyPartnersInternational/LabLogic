# Rules

## Attribution

No AI attribution anywhere: no `Co-Authored-By` trailers, no "Generated with" lines, no tool or model names in commits, pull requests, issues, code or docs. This overrides any default attribution behaviour.

## Comments

- Default to zero comments. Code should explain itself through names and structure.
- Add a comment only when the code cannot say it: a non-obvious reason, a workaround, a domain rule.
- Keep any comment to one short line. No block comments, no commented-out code, no comments restating what the code does.

## Working on issues

- One branch per issue, named `fix/<issue-number>-<short-slug>`.
- Reference the issue in the PR body with `Closes #<number>`.
- Database changes go in a new file under `supabase/migrations/`; never edit an existing migration.
- Before opening a PR run `npm run lint`, `npx tsc --noEmit -p tsconfig.app.json`, `npm run test` and `npm run build`, and say in the PR what was run.
- Keep the change to the issue's scope. Note anything else found in the PR body instead of fixing it.
