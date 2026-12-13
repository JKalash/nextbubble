import { completion, forward } from '../../Service/ai.mjs'
import { stories } from '../stories.mjs'

export function requestFor(id) {
  const story = stories.find(s => s.id === id)
  if (!story) throw new Error('Unknown synthetic case')
  // Reuse production prompts and schema; evaluators never enter this request.
  return { story, body: completion(story.input) }
}

export default class NextBubbleProvider {
  constructor(options = {}) { this.config = options.config ?? {} }
  id() { return this.config.smoke ? 'nextbubble-contract-smoke' : 'nextbubble-live' }
  async callApi(prompt) {
    const { story, body } = requestFor(prompt.trim())
    if (this.config.smoke) {
      // Exercises provider wiring and request shape only, never quality.
      return { output: JSON.stringify({ id: story.id, store: body.store, model: body.model,
        messages: body.messages.length, synthetic: true }) }
    }
    if (process.env.NEXTBUBBLE_LIVE_EVAL !== '1' || !process.env.OPENAI_API_KEY) {
      return { error: 'Live evaluations require NEXTBUBBLE_LIVE_EVAL=1 and OPENAI_API_KEY.' }
    }
    const origin = process.env.NEXTBUBBLE_EVAL_ORIGIN ?? 'https://api.openai.com'
    if (!['https://api.openai.com', 'https://eu.api.openai.com'].includes(origin)) {
      return { error: 'Use an approved OpenAI origin.' }
    }
    if (process.env.NEXTBUBBLE_EVAL_MODEL) body.model = process.env.NEXTBUBBLE_EVAL_MODEL
    try {
      const response = await fetch(origin + '/v1/chat/completions', {
        method: 'POST', redirect: 'error', signal: AbortSignal.timeout(90_000),
        headers: { Authorization: `Bearer ${process.env.OPENAI_API_KEY}`, 'Content-Type': 'application/json' },
        body: JSON.stringify(body)
      })
      if (!response.ok) return { error: `Provider HTTP ${response.status}` }
      let data = ''
      const sink = { setHeader() {}, write(part) { data += part; return true }, end(part = '') { data += part } }
      await forward(response, sink, story.input)
      let output
      if (story.input.kind === 'translation') {
        output = data.split('\n').filter(line => line.startsWith('data: ') && !line.includes('[DONE]'))
          .map(line => JSON.parse(line.slice(6)).choices?.[0]?.delta?.content ?? '').join('')
      } else {
        output = JSON.parse(data).choices[0].message.content
      }
      return { output }
    } catch { return { error: 'Provider request or production response validation failed.' } }
  }
}
