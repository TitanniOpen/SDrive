import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { openAsBlob, readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { checksum } from './release-assets.mjs';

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

async function api(path, method = 'GET', body) {
  const upload = body instanceof Blob;
  const host = upload ? 'uploads.github.com' : 'api.github.com';
  const response = await fetch(`https://${host}/repos/${repository}/${path}`, {
    method,
    headers: {
      Authorization: `Bearer ${process.env.GH_TOKEN}`,
      'Content-Type': upload ? 'application/octet-stream' : 'application/json',
    },
    body: upload ? body : JSON.stringify(body),
  });
  if (response.status === 404 && path.startsWith('git/ref/tags/')) return null;
  if (!response.ok) throw new Error(`GitHub ${path}: ${response.status} ${response.statusText}`);
  return response.json();
}

export async function publishRelease(directory, version, sha, notes, request = api) {
  const prefix = `SDrive-${version}`;
  const names = [`${prefix}-setup.exe`, `${prefix}-linux-amd64.deb`, `${prefix}-linux-amd64.tar.gz`,
    `${prefix}-windows-source.zip`, `${prefix}-linux-source.zip`, 'rclone-source.zip', 'SHA256SUMS'];
  assert.deepEqual(readdirSync(directory).sort(), names.sort(), 'Unexpected release contents');
  const hashes = new Map();
  for (const name of names) hashes.set(name, await checksum(join(directory, name)));
  const manifest = readFileSync(join(directory, 'SHA256SUMS'), 'utf8').trim().split(/\r?\n/);
  const expected = names.filter(name => name !== 'SHA256SUMS').map(name => `${hashes.get(name)}  ${name}`);
  assert.deepEqual(manifest.sort(), expected.sort(), 'Release checksums do not match');

  const checkTarget = async () => {
    assert.equal((await request('git/ref/heads/master')).object.sha, sha, 'Superseded merge');
    assert.equal(await request(`git/ref/tags/${version}`), null, 'Tag already exists');
  };
  await checkTarget();
  const metadata = { tag_name: version, target_commitish: sha, name: `v${version}`, body: notes, draft: true };
  const existing = (await request('releases?per_page=100')).find(r => r.tag_name === version);
  const draft = existing ?? await request('releases', 'POST', metadata);
  const verifyDraft = release => {
    assert.equal(release.author.login, 'github-actions[bot]');
    for (const [key, value] of Object.entries(metadata)) assert.equal(release[key], value, `Unexpected release ${key}`);
    for (const asset of release.assets) {
      assert(hashes.has(asset.name), 'Unknown remote asset');
      assert.equal(asset.state, 'uploaded');
      assert.equal(asset.digest, `sha256:${hashes.get(asset.name)}`, `Remote checksum mismatch for ${asset.name}`);
    }
  };
  verifyDraft(draft);
  const path = `releases/${draft.id}`;
  for (const name of names) {
    if (draft.assets.some(asset => asset.name === name)) continue;
    await request(`${path}/assets?name=${encodeURIComponent(name)}`, 'POST', await openAsBlob(join(directory, name)));
  }
  const staged = await request(path);
  verifyDraft(staged);
  assert.deepEqual(staged.assets.map(asset => asset.name).sort(), names, 'Incomplete release');
  await checkTarget();
  const published = await request(path, 'PATCH', { draft: false });
  assert.equal(published.draft, false);
  assert.equal((await request(`git/ref/tags/${version}`)).object.sha, sha);
  return published.html_url;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const { GITHUB_EVENT_NAME, GITHUB_EVENT_PATH, GITHUB_SHA, GITHUB_ACTOR_ID } = process.env;
  const mode = process.argv[2];
  assert(['check', 'publish'].includes(mode));
  const publish = mode === 'publish';
  assert.equal(GITHUB_EVENT_NAME, 'pull_request');
  const event = readJSON(GITHUB_EVENT_PATH);
  verifyRequest(event, GITHUB_SHA, GITHUB_ACTOR_ID, publish);
  const git = (...args) => execFileSync('git', args, { encoding: 'utf8' }).trim();
  assert.equal(git('rev-parse', 'HEAD'), GITHUB_SHA);
  const previous = JSON.parse(git('show', 'HEAD^1:frontend/package.json'));
  const version = verifyVersion(readJSON('frontend/package.json'), readJSON('frontend/package-lock.json'), previous.version);
  const notes = readFileSync(`docs/releases/${version}.md`, 'utf8').trim();
  assert.match(notes, /^###? .+/m, 'Expected English release sections');
  assert.match(notes, /^- \S/m, 'Expected release notes');
  assert.equal(readFileSync('docs/releases/unreleased.md', 'utf8').trim(), '# Unreleased');
  if (publish) {
    const pr = await api(`pulls/${event.number}`);
    verifyRequest({ action: event.action, pull_request: pr }, GITHUB_SHA, GITHUB_ACTOR_ID, true);
    console.log(await publishRelease('bin/Releases', version, GITHUB_SHA, notes));
  } else {
    assert.equal(await api(`git/ref/tags/${version}`), null, 'Tag already exists');
    console.log(`Release candidate ${version} checked at ${GITHUB_SHA}`);
  }
}
