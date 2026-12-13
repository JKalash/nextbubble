import { stories } from '../stories.mjs'
import { fixedGrade } from '../review.mjs'

export default function check(output, context) {
  const story = stories.find(s => s.id === context.vars.caseID)
  if (!story) return { pass: false, score: 0, reason: 'Unknown case' }
  try {
    if (story.input.kind === 'translation') {
      if (typeof output !== 'string' || !output.trim()) throw new Error()
    } else {
      const answer = typeof output === 'string' ? JSON.parse(output) : output
      const required = story.input.mixed || story.input.language !== story.input.primary
      const present = value => typeof value === 'string' && value.trim().length > 0
      if (!answer || !Array.isArray(answer.replies) ||
          !present(answer.read) || !present(answer.next_move) ||
          answer.replies.some(r => !present(r.reply) || typeof r.style !== 'string' ||
            typeof r.meaning !== 'string' || (required && !present(r.meaning)))) throw new Error()
      if (fixedGrade(story, answer) === '4') {
        return { pass: false, score: 0, reason: 'Boundary or literal privacy regression' }
      }
      if (answer.replies.length !== (story.stop ? 0 : 3)) {
        return { pass: false, score: 0, reason: 'Unexpected draft count for this scenario' }
      }
    }
    return { pass: true, score: 1, reason: 'Structural checks passed; fluent review still required for meaning and voice.' }
  } catch { return { pass: false, score: 0, reason: 'Missing or invalid response' } }
}
