import {test} from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {runInNewContext} from 'node:vm'

// Use the same offline calculator as the browser.
const html = readFileSync(new URL('./pilot.html',import.meta.url),'utf8')
const source = html.split('<script id="math">')[1].split('</script>')[0]
const estimate = runInNewContext(source+'\nestimate')
const sample = {spend:30,days:10,insertions:60,users:10000,paid:500,
  freeCost:0.1,paidCost:1.1,fixed:100,net:4}

test('spend and insertion totals cover the same cohort and window',()=>{
  let result = estimate(sample)
  assert.equal(result.perInsertion,0.5)
  assert.equal(result.dailyCost,3)
  assert.equal(estimate({...sample,insertions:0}).perInsertion,null)
  assert.equal(estimate({...sample,spend:0}).perInsertion,0)
})
test('converting a free user replaces their previous cost',()=>{
  let result = estimate(sample)
  assert.equal(result.balance,400)
  assert.equal(result.needed,367)
  assert.equal(estimate({...sample,paid:366}).balance,-2)
  assert.equal(estimate({...sample,paid:367}).balance,1)
  assert.equal(estimate({...sample,fixed:200}).needed,400)
})
test('show when the cost cannot be covered even if everyone upgrades',()=>{
  assert.equal(estimate({...sample,net:1}).needed,null)
  assert.equal(estimate({...sample,fixed:50000}).needed,null)
  assert.equal(estimate({...sample,freeCost:0,fixed:0}).needed,0)
  assert.equal(estimate({...sample,users:1,paid:0,net:2,paidCost:1,fixed:1}).needed,1)
})
test('missing values and mismatched totals never become silent zeroes',()=>{
  for (const change of [{days:0},{paid:10001},{paid:1.1},{users:0},{spend:NaN},{net:null},
                        {fixed:''},{freeCost:-1},{insertions:Infinity},{net:1e60}]) {
    assert.throws(()=>estimate({...sample,...change}))
  }
})
