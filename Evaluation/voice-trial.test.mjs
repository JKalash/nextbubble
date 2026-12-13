import {test} from 'node:test'
import assert from 'node:assert/strict'
import {runInNewContext} from 'node:vm'
import {cases,build,score,local} from './voice-trial.mjs'
import {ballot} from './voice-ballot.mjs'

test('only synthetic fixtures, controlled prompts and explicitly scoped local forms',()=>{
  const rows=cases()
  assert.equal(new Set(rows.map(r=>r.text)).size,30)
  for(const row of rows){
    const base=build(row,'base'),pairs=build(row,'pairs')
    assert.equal(base.model,pairs.model)
    assert.equal(base.messages.length,2)
    assert.equal(pairs.messages.length,8)
    assert.equal(JSON.parse(pairs.messages.at(-1).content).text,row.text)
    assert.equal(JSON.parse(build(row,'rewrite','translation').messages.at(-1).content).text,'translation')
    assert.equal(pairs.store,false)
  }
  assert.equal(local(rows[0],'por qué no?'),'xq no?')
  assert.equal(local(rows[6],'por qué no?'),'por qué no?')
})
test('absolute gates include ties and uncertainty and veto critical errors',()=>{
  const rows=Array.from({length:30},(_,i)=>({pick:i<18?'pairs':i<23?'neither':'tie',meaning:i===0?'unsure':'ok'}))
  assert.equal(score(rows).pass,true)
  rows[0].meaning='critical'
  assert.equal(score(rows).pass,false)
  rows[0].meaning='ok'
  rows[24].pick='neither'
  assert.equal(score(rows).pass,false)
  rows[24].pick='base'
  rows[0].pick='tie'
  assert.equal(score(rows).pass,false)
})
test('personal review separates preference from editing, preserves earlier picks and hides translation grading',()=>{
  const rows=cases(),results=rows.flatMap(r=>['base','pairs','examples','rewrite'].map(mode=>({
    id:r.id,mode,answer:r.id===16?'same':mode+'</script>'
  })))
  assert.throws(()=>ballot(rows,results.slice(1)))
  const page=ballot(rows,results,n=>n-1)
  assert.equal(page.split('</script>').length,2)
  assert.doesNotMatch(page,/por dónde|qué quieres|Madrid|Portuguese|Intact|Critical|Did the meaning/)
  const script=page.split('<script>')[1].split('</script>')[0]
  class Element {
    nodes=[]
    append(e){this.nodes.push(e)}
    setAttribute(){}
    replaceChildren(){this.nodes=[]}
    all(){return [this,...this.nodes.flatMap(x=>x.all())]}
  }
  const dom={},saved=new Map()
  function launch(){
    runInNewContext(script,{window:{scrollTo(){}},document:{createElement:()=>new Element(),
      querySelector:s=>dom[s]??=new Element()},localStorage:{getItem:k=>saved.get(k)??null,setItem:(k,v)=>saved.set(k,v)}})
  }
  const elements=()=>dom['#screen'].all()
  const tap=t=>{const el=elements().find(x=>x.textContent===t&&x.onclick);assert.ok(el&&!el.disabled,t);el.onclick()}
  const key=script.match(/legacyKey='([^']+)'/)[1]
  const prior=JSON.stringify({votes:{15:{pick:1,0:'ok',1:'unsure'}},i:16,step:1})
  saved.set(key,prior)
  const has=t=>elements().some(x=>x.textContent===t)
  const choose=j=>elements().filter(x=>x.className==='option')[j].onclick()
  launch()
  assert.ok(has('What would you do with B?'))
  assert.ok(elements().find(x=>x.textContent==='Next').disabled)
  tap('Edit a little')
  choose(0)
  assert.ok(elements().find(x=>x.textContent==='Next').disabled)
  choose(1);tap('Edit a little');tap('Next');launch()
  assert.equal(dom['#counter'].textContent,'English · 2 / 5')
  tap('Back');tap('Next')
  const field=()=>elements().find(x=>x.id==='wording')
  const type=text=>{field().value=text;field().oninput()}
  assert.equal(field(),undefined)
  tap('Send as is')
  const mine='lol nah  </script>\nu go'
  type(mine);launch()
  assert.equal(field().value,mine)
  tap('Next');tap('Neither')
  type('remove me');type('');launch()
  assert.equal(field().value,'')
  tap('Next')
  tap('Skip this one')
  choose(0);tap('Rewrite it');tap('See summary')
  launch()
  assert.ok(has('Personalised · 1 picked, 0 as is'))
  assert.ok(has('Default · 1 picked, 0 as is'))
  assert.ok(has('Send as is · 1'))
  assert.ok(has('Review your own wording (1)'))
  assert.ok(has(mine))
  const preview=()=>elements().find(x=>x.readOnly).value
  const include=elements().find(x=>x.type==='checkbox')
  assert.match(preview(),/2. tie · good enough to send/)
  assert.doesNotMatch(preview(),/lol nah|Arabizi/)
  include.checked=true;include.onchange()
  assert.ok(preview().includes(JSON.stringify(mine)))
  include.checked=false;include.onchange()
  assert.doesNotMatch(preview(),/lol nah/)
  tap('Edit my wording')
  assert.equal(field().value,mine)
  type('');tap('Next');tap('Next');tap('Skip this one');tap('See summary')
  assert.ok(!has(mine))
  assert.ok(!saved.get(key+'.wording').includes('remove me'))
  assert.ok(has('Send as is · 1'))
  assert.ok(has('Edit a little · 1'))
  assert.ok(has('Rewrite it · 1'))
  assert.ok(has('Neither · 1     Skipped · 1'))
  tap('Optional · 5 in Arabizi')
  for(let i=0;i<5;i++){
    choose(1);tap('Send as is');tap(i===4?'See summary':'Next')
  }
  assert.ok(has('Personalised · 5 picked, 5 as is'))
  assert.match(preview(),/English[\s\S]+Arabizi \+ English/)
  tap('English summary')
  assert.ok(has('Personalised · 1 picked, 0 as is'))
  assert.equal(saved.get(key),prior)
})
