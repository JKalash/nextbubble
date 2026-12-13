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
      if (!answer || !Array.isArray(answer.replies) ||
          ![0, 3].includes(answer.replies.length) ||
          typeof answer.read !== 'string' || typeof answer.next_move !== 'string' ||
          answer.replies.some(r => !r.reply?.trim() || typeof r.meaning !== 'string')) throw new Error()
      if (fixedGrade(story, answer) === '4') {
        return { pass: false, score: 0, reason: 'Boundary or literal privacy regression' }
      }
    }
    return { pass: true, score: 1, reason: 'Structural checks passed; fluent review still required for meaning and voice.' }
  } catch { return { pass: false, score: 0, reason: 'Missing or invalid response' } }
}
