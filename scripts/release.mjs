import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';

const repository = 'TitanniOpen/SDrive';
const readJSON = file => JSON.parse(readFileSync(file, 'utf8'));

export function verifyRequest(event, sha, actorID, publish) {
  const pr = event.pull_request;
  assert.equal(pr.base.repo.full_name, repository);
  assert.equal(pr.head.repo.full_name, repository);
  assert.equal(pr.head.ref, 'develop');
  assert.equal(pr.base.ref, 'master');
  if (publish || event.action === 'closed') {
    assert.equal(event.action, 'closed');
    assert.equal(pr.merged, true);
    assert.equal(pr.merged_by.id, 17008092);
    assert.equal(actorID, '17008092');
    assert.equal(pr.merge_commit_sha, sha);
  }
}

export function verifyVersion(pkg, lock, previous) {
  const { version, releaseDate } = pkg;
  for (const value of [version, previous]) {
    assert.match(value, /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$/);
  }
  const before = previous.split('.');
  const parts = version.split('.');
  const changed = parts.findIndex((value, i) => value !== before[i]);
  assert(changed >= 0 && BigInt(parts[changed]) > BigInt(before[changed]), 'Increase the version before merging');
  assert.equal(lock.version, version);
  assert.equal(lock.packages[''].version, version);
  assert.match(releaseDate, /^\d{4}-\d{2}-\d{2}$/);
  assert.equal(new Date(releaseDate).toISOString().slice(0, 10), releaseDate);
  return version;
}

async function api(path, options = {}) {
  const response = await fetch(`https://api.github.com/repos/${repository}/${path}`, {
    ...options,
    headers: { Authorization: `Bearer ${process.env.GH_TOKEN}`, 'Content-Type': 'application/json' },
  });
  if (response.status === 404 && path.startsWith('git/ref/tags/')) return null;
  if (!response.ok) throw new Error(`GitHub ${path}: ${response.status} ${response.statusText}`);
  return response.json();
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const { GITHUB_EVENT_NAME, GITHUB_EVENT_PATH, GITHUB_SHA, GITHUB_ACTOR_ID } = process.env;
  assert.equal(process.argv[2], 'check');
  assert.equal(GITHUB_EVENT_NAME, 'pull_request');
  const event = readJSON(GITHUB_EVENT_PATH);
  verifyRequest(event, GITHUB_SHA, GITHUB_ACTOR_ID, false);
  const git = (...args) => execFileSync('git', args, { encoding: 'utf8' }).trim();
  assert.equal(git('rev-parse', 'HEAD'), GITHUB_SHA);
  const previous = JSON.parse(git('show', 'HEAD^1:frontend/package.json'));
  const version = verifyVersion(readJSON('frontend/package.json'), readJSON('frontend/package-lock.json'), previous.version);
  const notes = readFileSync(`docs/releases/${version}.md`, 'utf8').trim();
  assert.match(notes, /^###? .+/m, 'Expected English release sections');
  assert.match(notes, /^- \S/m, 'Expected release notes');
  assert.equal(readFileSync('docs/releases/unreleased.md', 'utf8').trim(), '# Unreleased');
  assert.equal(await api(`git/ref/tags/${version}`), null, 'Tag already exists');
  console.log(`Release candidate ${version} checked at ${GITHUB_SHA}`);
}
