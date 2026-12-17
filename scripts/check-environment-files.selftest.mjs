import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { execFileSync, spawnSync } from 'node:child_process';

const script = fileURLToPath(new URL('./check-environment-files.mjs', import.meta.url));
const example = 'VITE_SUPABASE_PROJECT_ID=local\nVITE_SUPABASE_URL=http://127.0.0.1:54321\nVITE_SUPABASE_PUBLISHABLE_KEY=replace-with-local-anon-or-publishable-key\n';
const rules = '.env\n.env.*\n!.env.example\n';
const secret = 'synthetic-value-must-not-be-printed';
function fixture(run) {
  const cwd = mkdtempSync(join(tmpdir(), 'lablogic-env-'));
  const git = (...args) => execFileSync('git', args, { cwd, stdio: 'pipe' });
  const write = (path, value) => writeFileSync(join(cwd, path), value);
  const check = () => spawnSync(process.execPath, [script], { cwd, encoding: 'utf8' });
  try {
    git('init', '-q');
    write('.gitignore', rules);
    write('.env.example', example);
    git('add', '.gitignore', '.env.example');
    run({ cwd, git, write, check });
  } finally { rmSync(cwd, { recursive: true, force: true }); }
}
function rejected(result) {
  assert.equal(result.status, 1);
  assert.ok(!`${result.stdout}${result.stderr}`.includes(secret));
}

test('permits the tracked placeholder and ignored local files', () => fixture(({ write, check }) => {
  write('.env.local', secret);
  assert.equal(check().status, 0);
}));
test('rejects force-added root and nested env files', () => fixture(({ cwd, git, write, check }) => {
  write('.env', secret); git('add', '-f', '.env'); rejected(check());
  git('rm', '--cached', '.env'); mkdirSync(join(cwd, 'nested'));
  write('nested/.env.production', secret); git('add', '-f', 'nested/.env.production'); rejected(check());
}));
test('rejects a second example outside the root', () => fixture(({ cwd, git, write, check }) => {
  mkdirSync(join(cwd, 'nested')); write('nested/.env.example', secret);
  git('add', '-f', 'nested/.env.example'); rejected(check());
}));
test('rejects missing, duplicate, extra and non-placeholder example entries', () => fixture(({ git, write, check }) => {
  for (const content of [example.replace('VITE_SUPABASE_PROJECT_ID=local\n', ''), example + 'VITE_SUPABASE_PROJECT_ID=local\n', example + 'SERVER_KEY=' + secret, example.replace('replace-with-local-anon-or-publishable-key', secret)]) {
    write('.env.example', content); git('add', '.env.example'); rejected(check());
  }
  write('.env.example', example); rejected(check()); // safe unstaged edit must not mask staged content
}));
test('rejects absent or incomplete ignore rules', () => fixture(({ git, write, check }) => {
  write('.gitignore', '.env\n'); git('add', '.gitignore'); rejected(check());
}));
