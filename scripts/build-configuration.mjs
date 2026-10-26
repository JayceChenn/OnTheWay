import { join } from 'node:path';

export function codexBuildPaths(options, previous, codexHome) {
  return {
    sessionFile: options.sessionFile ?? previous.sessionFile ?? null,
    codexRoot: options.codexRoot ?? previous.codexRoot ?? join(codexHome, 'sessions'),
    codexIndex: options.codexIndex ?? previous.codexIndex ?? join(codexHome, 'session_index.jsonl'),
  };
}
