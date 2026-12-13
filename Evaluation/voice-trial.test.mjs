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
test('blind page handles HTML-like messages, persistence, ties, undo and all 30 cases',()=>{
  const rows=cases(),results=rows.flatMap(r=>['base','pairs','examples','rewrite'].map(mode=>({
    id:r.id,mode,answer:r.id===0?'same':mode+'</script>'
  })))
  assert.throws(()=>ballot(rows,results.slice(1)))
  const page=ballot(rows,results,n=>n-1)
  assert.equal(page.split('</script>').length,2)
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
      querySelector:s=>dom[s]??=new Element()},localStorage:{getItem:k=>saved.get(k),setItem:(k,v)=>saved.set(k,v)}})
  }
  const elements=()=>dom['#screen'].all()
  const tap=t=>{const el=elements().find(x=>x.textContent===t&&x.onclick);assert.ok(el&&!el.disabled,t);el.onclick()}
  launch()
  tap('Check meaning');tap('Intact');tap('Next message');launch()
  assert.equal(dom['#counter'].textContent,'2 / 30')
  tap('Back');tap('Next message')
  for(let i=1;i<30;i++){
    elements().filter(x=>x.className==='option')[1].onclick()
    tap('Check meaning');tap('Intact')
    elements().filter(x=>x.textContent==='Intact')[1].onclick()
    tap(i===29?'Show results':'Next message')
  }
  launch()
  assert.ok(elements().some(x=>x.textContent==='29 / 30 worked-example wins'))
})
