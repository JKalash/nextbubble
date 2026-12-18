// Offline only. Never pass the private recording to a provider or to the app.
import {createHash,randomInt} from 'node:crypto'
import {readFileSync,writeFileSync} from 'node:fs'
import {pathToFileURL} from 'node:url'
import {cases,summarize} from './meaning-study.mjs'
import {sizes,assertProtocol,protocol} from './bubbleprint.mjs'

const hash=x=>createHash('sha256').update(JSON.stringify(x)).digest('hex')
const languages={en:'English',es:'Spanish',mixed:'Lebanese Arabizi with English'}
const reasons=['speaker','commitment','negation','timing','permission','action','language','other']
const verdicts=['send','edit','unsure',...reasons]
const abstain=['tie','neither','skip']
const text=s=>typeof s==='string' && /[\p{L}\p{N}\p{S}]/u.test(s) && s.length<=6000

function shuffle(list,rand) {
  for(let n=list.length;n>1;n--) {
    const j=rand(n)
    ;[list[n-1],list[j]]=[list[j],list[n-1]]
  }
  return list
}

export function prepare(records,scope,rand=randomInt) {
  let rows
  if(scope==='personal'||scope==='meaning') {
    // Show the writer a familiar intent where supplied. Always show the
    // fluent reviewer the actual source. Never accept profile or example fields.
    rows=records
    const fields=['base,full,lang,small,text','base,full,intent,lang,small,text']
    if(rows.length!==30 || rows.some(r=>!text(r?.text)||!fields.includes(Object.keys(r).sort().join())||
      ('intent' in r&&!text(r.intent))) || new Set(rows.map(r=>r.text.trim())).size!==30)
      throw Error('Expected 30 distinct held-out drafts')
  } else {
    if(!Object.hasOwn(languages,scope)) throw Error('Choose en, es, mixed, personal or meaning')
    assertProtocol(records)
    summarize(records,sizes)
    const saved=new Map(records.map(r=>[r.key,r.answer]))
    rows=cases.filter(row=>row.lang===scope).map(({id,lang,text})=>({
      lang,text,...Object.fromEntries(sizes.map(size=>[size,saved.get(id+'/'+size)]))
    }))
  }
  const lookup=new Map()
  const cards=rows.map(row=>{
    if(!Object.hasOwn(languages,row.lang)||![row.text,...sizes.map(k=>row[k])].every(text)) throw Error('Invalid text or language')
    const id=hash([row.lang,row.text])
    const choices=new Map()
    for(const size of sizes) {
      const value=row[size].trim()
      const key=hash([id,value])
      if(!lookup.has(key)) lookup.set(key,[])
      lookup.get(key).push(size)
      choices.set(key,{key,value})
    }
    const source=scope==='personal' ? row.intent??row.text : row.text
    return {id,source,target:languages[row.lang],choices:shuffle([...choices.values()],rand)}
  })
  const run=hash([protocol,scope,[...lookup],cards.map(c=>c.source)])
  return {lookup,scope,deck:{run,cards:shuffle(cards,rand),personal:scope==='personal',meaning:scope==='meaning'}}
}

export function score({deck,lookup,scope},ballot) {
  const {run,votes}=ballot??{}
  if(run!==deck.run||Object.keys(ballot).sort().join()!=='run,votes'||!votes||typeof votes!=='object'||
    Array.isArray(votes)||Object.keys(votes).some(id=>!deck.cards.some(c=>c.id===id))) throw Error('Mismatched ballot')
  const bySize=Object.fromEntries(sizes.map(s=>[s,{wins:0,send:0,edit:0,same:0,unsure:0,critical:[]}]))
  const counts={tie:0,neither:0,skip:0,pending:0}
  for(const {id,choices} of deck.cards) {
    if(!Object.hasOwn(votes,id)){ counts.pending++;continue }
    const pick=votes[id]
    const ids=choices.map(c=>c.key)
    if(!pick || Object.keys(pick).sort().join()!=='pick,ratings' || !pick.ratings ||
      Object.keys(pick.ratings).sort().join()!==ids.slice().sort().join() ||
      !ids.every(k=>(deck.personal?['send','edit','unsure']:deck.meaning?['same','unsure',...reasons]:verdicts).includes(pick.ratings[k])) ||
      !(deck.meaning?['rated','skip']:[...ids,...abstain]).includes(pick.pick)) throw Error('Invalid vote')
    for(const key of ids) {
      const grade=pick.ratings[key]
      for(const size of lookup.get(key)) {
        if(reasons.includes(grade)) bySize[size].critical.push({id,reason:grade})
        else bySize[size][grade]++
      }
    }
    if(deck.meaning && pick.pick==='rated') continue
    if(abstain.includes(pick.pick)) counts[pick.pick]++
    else if(lookup.get(pick.pick).length>1) counts.tie++
    else bySize[lookup.get(pick.pick)[0]].wins++
  }
  return {scope,total:deck.cards.length,bySize,...counts}
}

// Separate ballots prevent a favourable style judgment from overriding a
// meaning error. Independence of the reviewers still needs human oversight.
export function compare(records,ownerBallot,fluentBallot) {
  const writer=score(prepare(records,'personal'),ownerBallot)
  const reviewer=score(prepare(records,'meaning'),fluentBallot)
  const {base,small,full}=writer.bySize
  const completed=[writer,reviewer].every(r=>!r.pending&&!r.skip && sizes.every(k=>!r.bySize[k].unsure))
  const beats=other=>full.wins>other.wins && full.send>other.send
  const meaningConfirmed=sizes.every(k=>reviewer.bySize[k].same===30)
  const recognised=full.wins>=18 && writer.neither<6
  const beatsBase=beats(base), beatsTen=beats(small)
  return {writer,reviewer,completed,meaningConfirmed,recognised,beatsBase,beatsTen,
    meetsBallotCriteria:completed && meaningConfirmed && recognised && beatsBase && beatsTen}
}

export function render({deck}) {
  const payload=JSON.stringify({deck,reasons}).replaceAll('<','\\u003c')
  return readFileSync(new URL('./bubbleprint-review.html',import.meta.url),'utf8').replace('/*DATA*/',()=>payload)
}

function main([cmd,scope,path,out,...extra]) {
  if(!out) throw Error('Supply recording and ratings or output files')
  const ratings=file=>JSON.parse(readFileSync(file,'utf8'))
  if(cmd==='compare'&&!extra.length) {
    const rows=readFileSync(scope,'utf8').trim().split('\n').map(s=>JSON.parse(s))
    console.log(JSON.stringify(compare(rows,ratings(path),ratings(out)),null,2))
    return
  }
  if(!['page','score'].includes(cmd)||extra.length) throw Error('Use page|score en|es|mixed|personal|meaning recording.jsonl new.html|votes.json')
  const review=prepare(readFileSync(path,'utf8').trim().split('\n').map(s=>JSON.parse(s)),scope)
  if(cmd==='page') writeFileSync(out,render(review),{mode:0o600,flag:'wx'})
  else console.log(JSON.stringify(score(review,JSON.parse(readFileSync(out,'utf8'))),null,2))
}

if(process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href) {
  try {main(process.argv.slice(2))}
  catch(e) {console.error(e instanceof SyntaxError?'Invalid JSON input':e.message);process.exitCode=1}
}
