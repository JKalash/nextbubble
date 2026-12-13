// Offline, independent review of saved fictional meaning-study generations.
// The page gets only unique choices. Route and reader information stay here.
import {createHash, randomInt} from 'node:crypto'
import {readFileSync, writeFileSync} from 'node:fs'
import {pathToFileURL} from 'node:url'
import {cases, routes, summarize, assessment} from './meaning-study.mjs'

const digest = value => createHash('sha256').update(JSON.stringify(value)).digest('hex')
const labels = {
  es: 'Spanish and English',
  mixed: 'Lebanese Arabizi and English'
}
const directions = {es:'English → Spanish', en:'Spanish → English', mixed:'English → Lebanese Arabizi + English'}
const changes = ['speaker','action','certainty','timing','negation','permission','other']
const ratings = ['send','edit','unsure','skip',...changes]
const scriptMismatch = text => /(?=\p{L})\P{Script=Latin}/u.test(text)

function shuffled(values, rand) {
  const result = values.slice()
  for (let i=result.length-1;i>0;i--) {
    const j=rand(i+1)
    ;[result[i], result[j]]=[result[j], result[i]]
  }
  return result
}

export function prepare(records, language, rand=randomInt, scope='all') {
  if (!['all','luna'].includes(scope)) throw Error('Choose all routes or Luna only')
  const arms = scope==='luna' ? ['base','meaning'] : routes
  if (!Object.hasOwn(labels,language)) throw Error('Choose es or mixed')
  summarize(records) // require the full recording, including the control
  const byKey = new Map(records.map(r=>[r.key,r.answer]))
  const lookup = new Map()
  const cards = []
  for (const row of cases) {
    if ((row.lang==='mixed') !== (language==='mixed')) continue
    const unique = new Map()
    for (const arm of arms) {
      const key = row.id+'/'+arm
      const text = byKey.get(key).trim()
      // Never pool identical outputs across different sources. The same
      // answer can turn a possibility into a promise in just one of them.
      const id = digest([row.id,row.text,text])
      if (!lookup.has(id)) lookup.set(id,[])
      lookup.get(id).push({arm,caseID:row.id,lang:row.lang,
        wrongScript:row.lang==='mixed' && scriptMismatch(text),
        reader:assessment(row,text,JSON.parse(byKey.get(key+'/audit')))})
      unique.set(id,{id,text})
    }
    cards.push({source:row.text,direction:directions[row.lang],choices:shuffled([...unique.values()],rand)})
  }
  const run = digest(['meaning-v1', language, [...lookup].sort(([a],[b])=>a.localeCompare(b))])
  return {lookup, deck:{language,title:labels[language],run,cards:shuffled(cards,rand)}}
}

// Only compare the two prompt variants on the same model. Keep the third
// route in the full breakdown without attributing model changes to prompting.
function compareLuna(lookup, votes) {
  const sources = new Map()
  for (const [id,items] of lookup) {
    for (const {caseID,lang,arm} of items) {
      if (!sources.has(caseID)) sources.set(caseID,{lang})
      sources.get(caseID)[arm] = votes[id]
    }
  }
  const faithful = vote => ['send','edit'].includes(vote)
  const rated = vote => faithful(vote) || changes.includes(vote)
  const paired = {}
  for (const [caseID,{lang,base,meaning}] of sources) {
    const group = paired[lang] ??= {recovered:[],regressed:[],bothFaithful:[],bothChanged:[],inconclusive:[]}
    if (!rated(base) || !rated(meaning)) group.inconclusive.push(caseID)
    else if (faithful(base)) (faithful(meaning) ? group.bothFaithful : group.regressed).push(caseID)
    else (faithful(meaning) ? group.recovered : group.bothChanged).push(caseID)
  }
  return paired
}

export function score({deck,lookup}, answer) {
  if (!answer || answer.run!==deck.run || !answer.votes || typeof answer.votes!=='object' ||
      Array.isArray(answer.votes) || Object.keys(answer).sort().join()!=='run,votes' ||
      !Object.entries(answer.votes).every(([id,v])=>lookup.has(id)&&ratings.includes(v))) {
    throw Error('Invalid review or different recording or language')
  }
  const summary={}
  for (const [id,items] of lookup) {
    const vote = answer.votes[id]
    for (const {arm,caseID,lang,wrongScript,reader} of items) {
      const line = summary[lang] ??= {}
      const r = line[arm] ??= {total:0,send:0,edit:0,unsure:0,skip:0,pending:0,changed:[],
        wrongScript:[],readerMisses:[],readerFlagsOnFaithful:[]}
      r.total++
      if (wrongScript) r.wrongScript.push(caseID)
      if (changes.includes(vote)) {
        r.changed.push({caseID,reason:vote})
        if (reader==='match') r.readerMisses.push(caseID)
      } else {
        r[vote ?? 'pending']++
        if ((vote==='send'||vote==='edit')&&reader!=='match') r.readerFlagsOnFaithful.push(caseID)
      }
    }
  }
  return {exercise:'Fictional development cases. No preference or release score.',
    uniqueChoices:lookup.size,recorded:Object.keys(answer.votes).length,byTarget:summary,
    paired:compareLuna(lookup,answer.votes)}
}

export function render({deck}) {
  const source = readFileSync(new URL('./meaning-review.html',import.meta.url),'utf8')
  return source.replace('/*REVIEW_DATA*/',()=>JSON.stringify({deck,changes,ratings}).replaceAll('<','\\u003c'))
}

function main(argv) {
  const scope = argv[0]==='--luna' ? 'luna' : 'all'
  const [action,language,file,out,...extra] = scope==='luna' ? argv.slice(1) : argv
  if (!file || !out || extra.length || !['page','score'].includes(action)) {
    throw Error('Use [--luna] page es|mixed recording.jsonl new.html or [--luna] score es|mixed recording.jsonl votes.json')
  }
  const records = readFileSync(file,'utf8').trim().split('\n').map(s=>JSON.parse(s))
  const review = prepare(records,language,randomInt,scope)
  if (action==='page') {
    writeFileSync(out,render(review),{flag:'wx',mode:0o600})
    console.log(review.deck.title,review.deck.cards.length,'sources,',review.lookup.size,'unique choices')
  } else console.log(JSON.stringify(score(review,JSON.parse(readFileSync(out,'utf8'))),null,2))
}

if (process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href) {
  try { main(process.argv.slice(2)) }
  catch(e) { console.error(e instanceof SyntaxError?'Invalid JSON input':e.message); process.exitCode=1 }
}
