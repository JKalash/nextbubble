import {test} from 'node:test'
import assert from 'node:assert/strict'
import {cases} from './meaning-study.mjs'
import {request} from './profile-study.mjs'
import {run,schedule} from './profile-study-run.mjs'
import {report} from './profile-study-report.mjs'
import {printRequest,sizes} from './bubbleprint.mjs'
import {prepare,render,score} from './bubbleprint-review.mjs'

test('all meaning contrasts exercise the production request with no, three and twelve patterns',()=>{
  assert.equal(schedule('bubbleprint').length,144)
  for(const row of cases) {
    const [base,small,full]=sizes.map(size=>printRequest({...row,private:'forbidden'},size))
    assert.deepEqual(base,request(row,'base'))
    assert.equal(base.store,false)
    const inputs=[base,small,full].map(b=>JSON.parse(b.messages[1].content))
    assert.equal(inputs[0].voicePatterns,undefined)
    assert.equal(inputs[1].voicePatterns.length,3)
    assert.equal(inputs[2].voicePatterns.length,12)
    assert.deepEqual(inputs[1].voicePatterns,inputs[2].voicePatterns.slice(0,3))
    assert.deepEqual({...inputs[2],voicePatterns:inputs[1].voicePatterns},inputs[1])
    assert.deepEqual(small.messages[0],full.messages[0])
    assert.equal(inputs[2].text,row.text)
    assert.doesNotMatch(JSON.stringify(full),/forbidden|checks|variant|role":"assistant/)
  }
})

test('fixed runner independently grades every generation, retaining collapsed contrasts and script mistakes',async()=>{
  const results=[]
  await run('bubbleprint',async body=>{
    const prompt=JSON.parse(body.messages[1].content)
    if(body.response_format) assert.deepEqual(Object.keys(prompt).sort(),['first','message','second'])
    const content=body.response_format?'{"pick":"first"}':prompt.voicePatterns?.length===12?'مرحبا':'identical'
    return {model:body.model,usage:{prompt_tokens:120,completion_tokens:10},choices:[{finish_reason:'stop',message:{content}}]}
  },r=>results.push(r))
  assert.equal(results.length,288)
  const {metrics}=report(results,'bubbleprint')
  for(const stats of Object.values(metrics)) {
    assert.equal(stats.collapsed.length,24)
    assert.equal(stats.opposite.length,24)
  }
  assert.equal(metrics.full.nonLatin.length,24)
  assert.equal(metrics.small.nonLatin.length,0)
  assert.throws(()=>report(results.slice(1),'bubbleprint'))
  for(const scope of ['es','mixed','en']) {
    const review=prepare(results,scope)
    assert.equal(review.deck.cards.length,scope==='mixed'?24:12)
    assert.ok(review.deck.cards.every(c=>c.choices.length===2))
    assert.equal(score(review,{run:review.deck.run,votes:{}}).meetsWritingBar,undefined)
  }
})

const heldOut=Array.from({length:30},(_,i)=>({lang:'en',text:'Exercise '+i,base:'can do',small:'maybe',full:'might be able to'}))
const study=rows=>prepare(rows,'personal',n=>n-1)
const answers=({deck})=>({run:deck.run,votes:Object.fromEntries(deck.cards.map(({id,choices})=>
  [id,{pick:choices.at(-1).key,ratings:Object.fromEntries(choices.map(c=>[c.key,'send']))}]))})

test('blind ballot survives reshuffling, escapes generated text and never embeds method metadata',()=>{
  const injection='</script><img src=x onerror=alert(1)>$&'
  const original=study(heldOut.map((r,i)=>i===1?{...r,full:injection}:r))
  const html=render(original)
  assert.equal(html.match(/<\/script>/g).length,1)
  assert.doesNotMatch(html,/voicePatterns|<img|gpt-6|fetch\(|"full"|"small"|"base"/)
  assert.match(html,/default-src 'none'/)
  assert.doesNotThrow(()=>new Function(html.match(/<script>([\s\S]*)<\/script>/)[1]))
  assert.throws(()=>study(heldOut.slice(1)))
  assert.throws(()=>study(heldOut.map(r=>({...r,example:'forbidden'}))))
  const review=study(heldOut)
  const votes=answers(review)
  const shuffled=prepare(heldOut,'personal',()=>0)
  assert.notDeepEqual(shuffled.deck.cards,review.deck.cards)
  assert.deepEqual(score(review,votes),score(shuffled,votes))
  assert.throws(()=>score(original,votes))
  assert.throws(()=>score(review,{...votes,private:'not allowed'}))
  votes.votes[review.deck.cards[0].id].pick=review.deck.cards[1].choices[0].key
  assert.throws(()=>score(review,votes))
})

test('identical outputs tie, incomplete personal scores and one critical meaning error block the bar',()=>{
  const duplicates=study(heldOut.map(r=>({...r,full:r.small})))
  const tied=score(duplicates,answers(duplicates))
  assert.equal(tied.tie,30)
  assert.equal(tied.bySize.full.wins,0)
  assert.equal(tied.meetsWritingBar,false)
  const review=study(heldOut)
  const ballot=answers(review)
  const vote=i=>ballot.votes[review.deck.cards[i].id]
  const passed=()=>score(review,ballot).meetsWritingBar
  for(let i=0;i<12;i++)vote(i).pick=i<5?'neither':'tie'
  assert.equal(passed(),true)
  vote(5).pick='neither'
  assert.equal(passed(),false)
  vote(5).pick='tie'
  vote(12).pick='tie'
  assert.equal(passed(),false)
  const key=review.deck.cards[12].choices.at(-1).key
  vote(12).pick=key
  vote(12).ratings[key]='commitment'
  assert.equal(passed(),false)
  vote(12).ratings[key]='unsure'
  assert.equal(passed(),true)
  delete ballot.votes[review.deck.cards[0].id]
  assert.equal(passed(),false)
})

import {runInNewContext} from 'node:vm'
test('the offline page requires ratings and a pick, persists progress, and exports no message content',async()=>{
  const review=study(heldOut)
  const script=render(review).match(/<script>([\s\S]*)<\/script>/)[1]
  class Element {
    children=[]
    focus(){}
    add(){}
    setAttribute(){}
    append(...items){this.children.push(...items)}
    replaceChildren(){this.children=[]}
    click(){if(!this.disabled)this.onclick?.()}
  }
  const elements={}
  const storage=new Map()
  let download
  const context={
    document:{getElementById:id=>elements[id]??=new Element(),createElement:()=>new Element()},
    Option:Element,localStorage:{getItem:k=>storage.get(k),setItem:(k,v)=>storage.set(k,v)},
    Blob,URL:{createObjectURL:blob=>{download=blob}},setTimeout(){}
  }
  runInNewContext(script,{...context})
  const {choices,next,other,save,source}=elements
  choices.children.at(-1).children.at(-1).click()
  assert.equal(next.disabled,true)
  for(const article of choices.children){
    const select=article.children[1].children[0]
    select.value='edit'
    select.onchange()
  }
  assert.equal(next.disabled,false)
  next.click()
  other.children.at(-1).click()
  runInNewContext(script,{...context})
  assert.equal(source.textContent,heldOut[2].text)
  save.click()
  const output=await download.text()
  assert.doesNotMatch(output,/Exercise|can do|maybe|might be able/)
  const summary=score(review,JSON.parse(output))
  assert.equal(summary.skip,1)
  assert.equal(summary.pending,28)
  assert.equal(summary.bySize.full.wins,1)
})
