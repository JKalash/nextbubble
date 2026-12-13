import { mkdtempSync } from 'node:fs'
import { spawnSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'
import './prepare.mjs'
const mode = process.argv[2]
if (!['--smoke', '--live'].includes(mode)) throw new Error('Choose --smoke or --live')
if (mode === '--live' && (!process.env.OPENAI_API_KEY || process.env.NEXTBUBBLE_LIVE_EVAL !== '1')) {
  throw new Error('Live runs incur provider charges. Set NEXTBUBBLE_LIVE_EVAL=1 and OPENAI_API_KEY.')
}
const root = fileURLToPath(new URL('../', import.meta.url))
const env = { ...process.env, PROMPTFOO_DISABLE_TELEMETRY: '1', PROMPTFOO_DISABLE_UPDATE_CHECK: '1',
  PROMPTFOO_CONFIG_DIR: root + 'promptfoo/generated/state' }
if (mode === '--smoke') { delete env.OPENAI_API_KEY; delete env.NEXTBUBBLE_LIVE_EVAL }
const name = mode.slice(2)
// Preserve evidence for a same-answer review when the grader or app changes.
const report = mode === '--live'
  ? mkdtempSync(root + 'promptfoo/generated/live-') + '/results.json'
  : root + 'promptfoo/generated/smoke-results.json'
const result = spawnSync(root + 'node_modules/.bin/promptfoo', ['eval', '-c', `promptfoo/generated/${name}.json`,
  '--no-cache', '--max-concurrency', '1', '-o', report],
  { cwd: root, env, stdio: 'inherit' })
if (result.error) throw result.error
process.exitCode = result.status ?? 1
