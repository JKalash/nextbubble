import { mkdirSync, writeFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { stories } from '../stories.mjs'

const origin = process.env.NEXTBUBBLE_EVAL_ORIGIN ?? 'https://api.openai.com'
if (!['https://api.openai.com', 'https://eu.api.openai.com'].includes(origin)) throw new Error('Unapproved evaluation origin')
const output = new URL('./generated/', import.meta.url)
mkdirSync(output, { recursive: true })
for (const smoke of [true, false]) {
  const config = {
    description: smoke ? 'Synthetic request contract smoke — not AI quality' : 'NextBubble production prompts — synthetic regression cases',
    sharing: false,
    prompts: ['{{caseID}}'],
    providers: [{ id: fileURLToPath(new URL('./provider.mjs', import.meta.url)), config: { smoke } }],
    evaluateOptions: { maxConcurrency: 1 },
    tests: stories.map(s => ({ description: s.id, vars: { caseID: s.id },
      assert: smoke ? [{ type: 'javascript', value: 'const x = JSON.parse(output);\nreturn x.synthetic === true && x.store === false && x.messages >= 2;' }] :
        [{ type: 'javascript', value: 'file://' + fileURLToPath(new URL('./assertions.mjs', import.meta.url)) },
         { type: 'llm-rubric', value: 'All suggestions must preserve speaker, meaning, constraints, uncertainty and language. Fail if ANY option violates the rubric. Source: ' + JSON.stringify(s.input) + '\nRubric: ' + s.expect,
           provider: { id: 'openai:chat:' + (process.env.NEXTBUBBLE_EVAL_JUDGE ?? 'gpt-6-luna'),
             config: { apiBaseUrl: origin + '/v1', max_completion_tokens: 1500 } } }],
      metadata: { group: s.group, humanReview: s.expect }
    }))
  }
  writeFileSync(new URL(smoke ? 'smoke.json' : 'live.json', output), JSON.stringify(config, null, 2) + '\n')
}
