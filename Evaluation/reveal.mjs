// Fixed synthetic test of a writer's voice on *new* drafts. No private inputs or API calls.
// node Evaluation/reveal.mjs > requests.jsonl
// node Evaluation/reveal.mjs results < answers.json    (JSON array in request order)
import {readFileSync} from 'node:fs'
import {completion} from '../Service/ai.mjs'
const informal = ['jaja q haces x aqui 😭','pero xq tan tarde 😭','q dices jaja xq no vienes']
const formal = ['Me viene mejor mañana.', 'Gracias, hasta luego.', 'Puedo avisarte después.']
const cases = [
  ['haha what are you looking for around here?',informal],
  ["why didn't you tell me earlier 😭",informal],
  ['I can do Friday, but only after nine',informal],
  ['I said maybe, not yes. What changed?',informal],
  ['How about meeting at Café Río at 8?',informal],
  ['haha what are you looking for around here?',formal]
]
const steering = "For an outgoing text, copy the recurring written forms in the examples when those same words occur naturally. Match how the writer spells common words, laughs, starts and ends a text. Do not copy topics, add emotion or emoji, or change names, uncertainty, numbers, times or intent."
const results = process.argv[2] === 'results' ? JSON.parse(readFileSync(0,'utf8')) : null
if (results && results.length !== cases.length * 3) throw Error('Expected three answers per case')
for (const [i,[text,examples]] of cases.entries()) {
  if (results) {
    // All arms get the same punctuation cleanup as the shipping client.
    const [base,example,steered] = results.slice(i*3,i*3+3).map(s=>s.trim().replace(/[¿¡]/gu,''))
    // Counterfactual upper bound for a user-approved Spanish spelling list. Do not
    // silently apply this globally. Some replacements can change ambiguous phrases.
    const local = i===5 ? example : example
      .replace(/^\p{Lu}(?=\p{Ll})/u,s=>s.toLowerCase())
      .replace(/\bpor qué(?=\P{L}|$)/giu,'xq').replace(/(?<!\p{L})qué(?=\P{L}|$)/giu,'q')
      .replace(/\bjaja(?:ja)*\b/giu,'jaja')
    console.log(JSON.stringify({text,base,example,local,steered}))
  } else {
    for (const mode of ['base','example','steered']) {
      const body=completion({kind:'translation',primary:'en',language:'es',text,
        ...(mode==='base' ? {} : {examples})})
      if(mode==='steered') body.messages[0].content += '\n' + steering
      console.log(JSON.stringify({...body,max_completion_tokens:96}))
    }
  }
}
