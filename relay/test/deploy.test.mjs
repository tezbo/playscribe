// t-081: the deploy switches request logs off and stops if Cloudflare doesn't confirm it. Runs deploy.sh with a stand-in curl, so nothing is deployed.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { chmodSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const script = join(dirname(fileURLToPath(import.meta.url)), '..', 'deploy.sh')

function deploy(result, record = {}, devices) {
  const dir = mkdtempSync(join(tmpdir(), 'relay-deploy-'))
  writeFileSync(join(dir, 'settings.json'), JSON.stringify({ success: true, result }))
  writeFileSync(join(dir, 'record.json'), JSON.stringify({ success: true, result: record }))
  writeFileSync(join(dir, 'devices.json'), JSON.stringify(devices ? { devices, cursor: null } : {}))
  writeFileSync(join(dir, 'curl'), `#!/usr/bin/env bash
all="$*"
case "$all" in
  *http_code*Bearer*) printf 200 ;;
  *http_code*) printf 401 ;;
  *admin/devices*) cat "${dir}/devices.json" ;;
  *script-settings*) cat "${dir}/settings.json" ;;
  *workers/workers/*) cat "${dir}/record.json" ;;
  *namespaces*) echo '{"success":true,"result":[{"title":"playscribe-relay","id":"ns1"}]}' ;;
  *metadata=*) for a in "$@"; do case "$a" in metadata=*) printf '%s' "$a" > "${dir}/meta" ;; esac; done; echo '{"success":true}' ;;
  *) echo '{"success":true,"ok":true,"result":{}}' ;;
esac
`)
  chmodSync(join(dir, 'curl'), 0o755)
  const run = spawnSync('bash', [script], { encoding: 'utf8', env: { PATH: `${dir}:${process.env.PATH}`, CLOUDFLARE_API_TOKEN: 'test', LEFT_WAIT: '0' } })
  const meta = JSON.parse(readFileSync(join(dir, 'meta'), 'utf8').replace(/^metadata=/, '').replace(/;type=application\/json$/, ''))
  return { run, meta }
}

const off = { observability: { enabled: false, logs: { enabled: false }, traces: { enabled: false } }, logpush: false, tail_consumers: null }

test('the upload names logs, traces, Logpush and tail Workers as off, and keeps the bindings', () => {
  const { run, meta } = deploy(off)
  assert.equal(run.status, 0, run.stderr)
  assert.match(run.stdout, /request logs: off/)
  assert.deepEqual(meta.observability, { enabled: false, logs: { enabled: false, invocation_logs: false }, traces: { enabled: false } })
  assert.equal(meta.logpush, false)
  assert.deepEqual(meta.tail_consumers, [])
  assert.deepEqual(meta.bindings.map((b) => b.name), ['KV', 'REGISTER_LIMIT', 'CHECK_LIMIT', 'ADMIN_TOKEN', 'ASC_WEBHOOK_SECRET'])
})

for (const [name, result] of Object.entries({
  'logs on': { ...off, observability: { enabled: true } },
  'logs on under logs.enabled': { ...off, observability: { enabled: false, logs: { enabled: true } } },
  'traces on': { ...off, observability: { enabled: false, traces: { enabled: true } } },
  'Logpush on': { ...off, logpush: true },
  'a tail Worker': { ...off, tail_consumers: [{ service: 'x' }] },
  'no answer about logs': { logpush: false },
})) test(`the deploy fails with ${name}`, () => {
  const { run } = deploy(result)
  assert.notEqual(run.status, 0)
  assert.match(run.stderr, /not confirmed off/)
})

// What Cloudflare answered on 30 Dec 2026: the script settings said nothing about logs.
const silent = { observability: null, logpush: false, tail_consumers: null }

test('silent script settings: the Worker record decides', () => {
  assert.match(deploy(silent, off).run.stdout, /request logs: off/)
  for (const record of [{}, { observability: null }, { observability: { enabled: true } }]) assert.notEqual(deploy(silent, record).run.status, 0)
  assert.notEqual(deploy(off, { observability: { enabled: true } }).run.status, 0, 'one yes is enough to fail')
})

test('bug-267: the public log says whether alert details are left behind, never how many', () => {
  const clean = { id: 'a', token: null, environment: null, locale: null, quiet: null, team: false, follows: [{ gameId: 'x' }] }
  const none = deploy(off, {}, [clean, { ...clean, token: 'aa', environment: 'production' }]).run
  assert.match(none.stdout, /before: none\n[^]*after: none\n/)
  const some = deploy(off, {}, [clean, { ...clean, environment: 'production' }, { ...clean, follows: [{ gameId: 'x', notify: 'all' }] }]).run
  assert.equal(some.status, 0, some.stderr)
  assert.match(some.stdout, /before: some\n[^]*after: some\n/)
  assert.doesNotMatch(some.stdout, /(before|after): \d/)
})

test('bug-279: the public log says whether old lists are left, never how many', () => {
  const list = { id: 'a', token: null, environment: null, locale: null, quiet: null, team: false, follows: [{ gameId: 'x' }] }
  assert.match(deploy(off, {}, [list]).run.stdout, /old records without alerts, before: none\n[^]*old records without alerts, after: none\n/)
  const some = deploy(off, {}, [list, { ...list, old: true }]).run
  assert.equal(some.status, 0, some.stderr)
  assert.match(some.stdout, /old records without alerts, before: some\n[^]*old records without alerts, after: some\n/)
})
