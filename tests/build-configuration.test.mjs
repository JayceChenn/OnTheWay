import test from 'node:test';
import assert from 'node:assert/strict';
import { codexBuildPaths } from '../scripts/build-configuration.mjs';

test('rebuilds retain configured Codex discovery paths; new/null configuration uses local defaults', () => {
  const saved = {sessionFile:'/selected.jsonl',codexRoot:'/custom/sessions',codexIndex:'/custom/index.jsonl'};
  assert.deepEqual(codexBuildPaths({}, saved, '/default'), saved);
  assert.deepEqual(codexBuildPaths({}, {sessionFile:null,codexRoot:null,codexIndex:null}, '/default'), {
    sessionFile:null,codexRoot:'/default/sessions',codexIndex:'/default/session_index.jsonl',
  });
  assert.equal(codexBuildPaths({codexRoot:'/new'}, saved, '/default').codexRoot, '/new');
});
