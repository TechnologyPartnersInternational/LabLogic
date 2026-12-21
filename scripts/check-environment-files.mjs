import { execFileSync } from 'node:child_process';
import { basename } from 'node:path';

const git = (...args) => execFileSync('git', args, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
const expected = new Map([
  ['VITE_SUPABASE_PROJECT_ID', 'local'],
  ['VITE_SUPABASE_URL', 'http://127.0.0.1:54321'],
  ['VITE_SUPABASE_PUBLISHABLE_KEY', 'replace-with-local-anon-or-publishable-key'],
]);

function ignored(path) {
  try {
    git('check-ignore', '--no-index', '--quiet', '--', path);
    return true;
  } catch (error) {
    if (error.status === 1) return false;
    throw new Error('Unable to verify environment-file ignore rules.');
  }
}

try {
  const tracked = git('ls-files', '--cached', '-z').split('\0').filter(Boolean);
  const forbidden = tracked.filter(path => path !== '.env.example' && /^\.env(?:\.|$)/i.test(basename(path)));
  if (forbidden.length) throw new Error('A non-example environment file is tracked. Remove it from Git and review any exposed credentials.');
  if (!tracked.includes('.env.example')) throw new Error('The root .env.example must be tracked.');
  const seen = new Set();
  // Read the index, not the working tree: a local edit must not hide an unsafe commit.
  for (const raw of git('show', ':.env.example').split(/\r?\n/)) {
    const line = raw.trim();
    if (!line || line.startsWith('#')) continue;
    const match = /^([A-Z][A-Z0-9_]*)=(.*)$/.exec(line);
    if (!match || seen.has(match[1]) || !expected.has(match[1]) || expected.get(match[1]) !== match[2]) {
      throw new Error('The environment example must contain only the documented local placeholders, once each.');
    }
    seen.add(match[1]);
  }
  if (seen.size !== expected.size) throw new Error('The environment example is missing a required variable.');
  for (const path of ['.env', '.env.local', '.env.production', 'nested/.env', 'nested/.env.test']) {
    if (!ignored(path)) throw new Error('Environment-file ignore rules are incomplete.');
  }
  if (ignored('.env.example')) throw new Error('The root environment example must not be ignored.');
  console.log('Environment-file policy passed.');
} catch (error) {
  // Never emit Git output or the contents of a rejected environment file.
  console.error(error instanceof Error && !('status' in error) ? error.message : 'Unable to inspect the Git index.');
  process.exitCode = 1;
}
