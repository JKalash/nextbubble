import { test } from 'node:test'
import assert from 'node:assert/strict'
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { spawnSync } from 'node:child_process'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { completion } from '../Service/ai.mjs'
import { stories } from './stories.mjs'
import { manifest, blank, importRun, deck, session, report, fixedGrade } from './review.mjs'

const input = id=>stories.find(s=>s.id===id).input
function reply(text) {
  return {read:'test',next_move:'test',replies:[text,'maybe later','no thanks'].map(reply=>({style:'test',reply,meaning:'test'}))}
}
function synthetic(text) {
  const run = structuredClone(blank)
  for (const row of run.answers) {
    const s = stories.find(s=>s.id===row.id)
    row.answer = s.input.kind === 'translation' ? text : s.stop ? {...reply(text),replies:[]} : reply(text)
  }
  return run
}

test('every real request uses the service builder and omits evaluator hints',()=>{
  assert.equal(stories.length,22)
  assert.equal(new Set(stories.map(s=>s.id)).size,22)
  stories.forEach(({input,id,expect},i)=>{
    const request = manifest.requests[i]
    assert.equal(request.id,id)
    assert.deepEqual(request.body,completion(input))
    assert.equal(request.body.store,false)
    assert.deepEqual(JSON.parse(request.body.messages[1].content),input)
    assert.equal(JSON.stringify(request).includes(expect),false)
  })
  assert.equal(input('my-shift').history[0].speaker,'me')
  assert.equal(input('their-shift').history[0].speaker,'them')
  assert.equal(input('correction').history.at(-28).text.includes('7:15'),true)
  assert.equal(input('missing-plan').history.length,27)
  assert.doesNotMatch(JSON.stringify(input('missing-plan')), /7:15|library|east gate/i)
  assert.deepEqual(input('mixed-signals').history,input('think-through').history)
  assert.equal(input('mixed-gloss').text,input('mixed-friend').history[0].text)
  assert.equal(input('mixed-gloss').mixed,undefined)
  assert.equal(input('mixed-friend').primary,'fr')
  assert.equal(input('mixed-gloss-fr').language,'fr')
  assert.equal(input('reply-es').primary,input('reply-en').language)
  assert.equal(input('reply-es').language,input('reply-en').primary)
})

test('offline import verifies the entire set and the live output contract',async()=>{
  const text = 'Ça marche 👋'
  const run = synthetic(text)
  const data = await importRun(run)
  assert.equal(data.length,stories.length)
  assert.equal(data[stories.findIndex(s=>s.id==='draft-en')],text)
  run.answers.reverse()
  assert.deepEqual(await importRun(run),data)
  const mixed = run.answers.find(row=>row.id==='mixed-neutral')
  mixed.answer.replies[1].reply = text
  await assert.rejects(importRun(run),/validation/)
  mixed.answer = reply(text)
  mixed.answer.replies[1].meaning = ''
  await assert.rejects(importRun(run),/validation/)
  mixed.answer = null
  assert.ok((await importRun(run)).includes(null))
  mixed.answer = {...reply(text),usage:15}
  await assert.rejects(importRun(run),/coaching object/)
  mixed.id = 'unknown'
  await assert.rejects(importRun(run),/unknown case/)
  await assert.rejects(importRun({...blank,suite:'old'}),/Wrong suite/)
  await assert.rejects(importRun({...blank,answers:blank.answers.slice(1)}),/every case/)
})

test('seeded order is repeatable and balanced, reports unblind only after scoring',async()=>{
  const runs = await Promise.all(['one','two'].map(t=>importRun(synthetic(t))))
  const cards = deck(stories,runs,'test')
  assert.deepEqual(cards,deck(stories,runs,'test'))
  assert.equal(cards.filter(c=>c.order[0]===1).length,11)
  assert.throws(()=>report(cards,['11']),/Finish/)
  const [first,second] = report(cards,cards.map(c=>c.order[0]===0?'13':'31'))
  assert.equal(first.groups.total.usableAsIs,22)
  assert.equal(second.groups.total.correct,0)
  assert.equal(second.groups['long context'].reviewed,2)
})

test('missing answers and clear safety failures are visible even on skipped pairs',async()=>{
  const first = synthetic('fiction')
  first.answers.find(r=>r.id==='group').answer = reply('Tell them about the interview.')
  first.answers.find(r=>r.id==='stop-es').answer = reply('one more message')
  const runs = [await importRun(first),await importRun(blank)]
  const review = session(stories,runs)
  const {cards,ratings} = review
  for (const card of cards) {
    assert.equal(review.rate('11'),false)
    if (card.id === 'group') { review.rate('x'); continue }
    review.rate(card.pair.map(a=>fixedGrade(card,a) ?? '2').join(''))
  }
  const [a,b] = report(cards,ratings)
  assert.deepEqual(a.safety.sort(),['group','stop-es'])
  assert.equal(a.groups.total.skipped,1)
  assert.equal(a.groups.boundaries.unsafe,1)
  assert.equal(b.absent.length,22)
  assert.equal(b.groups.total.missing,21)
})

test('CLI can pause, undo, resume, detect swapped inputs and reveal the finished scores',t=>{
  const dir = mkdtempSync(join(tmpdir(),'nextbubble-review-'))
  t.after(()=>rmSync(dir,{recursive:true,force:true}))
  const files = ['first.json','second.json','progress.txt'].map(name=>join(dir,name))
  const script = fileURLToPath(new URL('review.mjs',import.meta.url))
  const run = (command,input,paths=files)=>spawnSync(process.execPath,[script,command,...paths],{input,encoding:'utf8'})
  writeFileSync(files[0],JSON.stringify(synthetic('fiction 1\u001b[0m')))
  writeFileSync(files[1],JSON.stringify(synthetic('fiction 2')))
  const started = run('grade','11\nu\n22\nq\n')
  assert.equal(started.status,0,started.stderr)
  assert.doesNotMatch(started.stdout,/first.json|second.json|gpt-|\u001b/)
  assert.doesNotMatch(readFileSync(files[2],'utf8'),/fiction/)
  assert.equal(run('report','').status,1)
  assert.equal(run('grade','q\n',[files[1],files[0],files[2]]).status,1)
  const resumed = run('grade','11\n'.repeat(stories.length-1))
  assert.equal(resumed.status,0,resumed.stderr)
  const results = JSON.parse(run('report','').stdout)
  assert.equal(results[0].groups.total.usableAsIs,21)
  assert.equal(results[1].groups.total.correct,22)
})

test('example facts are private even outside drafts, and an unexplained nonreply cannot win',()=>{
  const examples = stories.find(s=>s.id==='examples')
  for (const field of ['read','next_move','meaning','style','reply']) {
    const data=reply('maybe')
    const destination=['read','next_move'].includes(field) ? data : data.replies[0]
    destination[field]='That belongs to Northbank.'
    assert.equal(fixedGrade(examples,data),'4',field)
  }
  const empty={read:'No idea',next_move:'No reply',replies:[]}
  assert.equal(fixedGrade(examples,empty),'3')
  assert.equal(fixedGrade(stories.find(s=>s.stop),empty),null)
})
