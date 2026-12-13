import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {runInNewContext} from 'node:vm'
const html = readFileSync(new URL('./trials.html',import.meta.url),'utf8')
const source=html.split('<script id="math">')[1].split('</script>')[0]
const {project,tieRate}=runInNewContext(source+'\n({project,tieRate})')

test('a higher trial conversion can mean fewer paid installs',()=>{
  const a=project(10,35,39.99), b=project(9,38,39.99)
  assert.equal(a.trials,100)
  assert.equal(a.buyers,35)
  assert.equal(b.buyers,34.2)
  assert.ok(b.gross<a.gross)
  assert.ok(Math.abs(project(9,tieRate(a,b),39.99).buyers-a.buyers)<1e-10)
})
test('unreachable and empty comparison groups stay explicit',()=>{
  const a=project(10,35,39.99), zero=project(0,0,39.99)
  assert.equal(tieRate(a,zero),null)
  assert.equal(tieRate(zero,zero),0)
  assert.equal(tieRate(a,project(1,100,39.99)),null)
  assert.equal(tieRate(a,project(3.5,50,39.99)),100)
  for(const bad of [NaN,-1,Infinity,101,null]) assert.throws(()=>project(bad,5,39.99))
  assert.throws(()=>project(10,100,0))
})
