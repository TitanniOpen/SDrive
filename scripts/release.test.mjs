import assert from 'node:assert/strict';
import test from 'node:test';
import { verifyRequest, verifyVersion } from './release.mjs';

const repo = { full_name: 'TitanniOpen/SDrive' };
const pull = {
  head: { ref: 'develop', repo }, base: { ref: 'master', repo },
  merged: true, merged_by: { id: 17008092 }, merge_commit_sha: 'merged',
};

test('only a maintainer merge of the local develop PR authorizes its exact commit', () => {
  const verify = (pr = pull, action = 'closed', actor = '17008092') =>
    verifyRequest({ action, pull_request: pr }, 'merged', actor, true);
  verify();
  for (const change of [
    { head: { ref: 'develop', repo: { full_name: 'other/SDrive' } } },
    { head: { ref: 'topic', repo } }, { base: { ref: 'develop', repo } },
    { merged: false }, { merged_by: { id: 42 } }, { merge_commit_sha: 'other' },
  ]) assert.throws(() => verify({ ...pull, ...change }));
  assert.throws(() => verify(pull, 'closed', '42'));
  assert.throws(() => verify(pull, 'opened'));
  assert.throws(() => verifyRequest({}, 'merged', '17008092', true));
});

test('release versions must increase numerically with a matching lock and valid date', () => {
  const check = (version, locked = version, releaseDate = '2026-12-22') =>
    verifyVersion({ version, releaseDate }, { version: locked, packages: { '': { version: locked } } }, '1.0.9');
  assert.equal(check('1.0.10'), '1.0.10');
  assert.equal(check('1.1.0'), '1.1.0');
  for (const version of ['1.0.9', '1.0.8', '0.11.1', '1.0.09', 'v1.0.10', '1.0.10-beta']) assert.throws(() => check(version));
  assert.throws(() => check('1.0.10', '1.0.9'));
  assert.throws(() => check('1.0.10', '1.0.10', '2026-02-29'));
});
