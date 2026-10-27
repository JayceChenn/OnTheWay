import test from 'node:test';
import assert from 'node:assert/strict';
import { serviceOptions } from '../appstore/service.mjs';

test('App Store service forwards granted Agent folders', () => {
  const options = serviceOptions(['node', 'service.mjs',
    '--codex-root', '/Users/a/.codex/sessions', '--codex-index', '/Users/a/.codex/session_index.jsonl',
    '--claude-root', '/Users/a/Library/Application Support/Claude/claude-code-sessions',
    '--claude-projects', '/Users/a/.claude/projects', '--deepseek-root', '/Users/a/.dsh/sessions']);
  assert.deepEqual(options, {
    codex: { root: '/Users/a/.codex/sessions', index: '/Users/a/.codex/session_index.jsonl' },
    claude: { root: '/Users/a/Library/Application Support/Claude/claude-code-sessions', projects: '/Users/a/.claude/projects' },
    deepseek: { root: '/Users/a/.dsh/sessions' },
  });
});

test('App Store service omits missing folders so adapter defaults stay intact', () => {
  assert.deepEqual(serviceOptions(['node', 'service.mjs', '--claude-projects']), { codex: {}, claude: {}, deepseek: {} });
});
