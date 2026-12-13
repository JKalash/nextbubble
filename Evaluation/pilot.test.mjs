import {test} from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {runInNewContext} from 'node:vm'

// Use the same offline calculator as the browser.
const html = readFileSync(new URL('./pilot.html',import.meta.url),'utf8')
const source = html.split('<script id="math">')[1].split('</script>')[0]
const {estimate,display} = runInNewContext(source+'\n({estimate,display})')
const sample = {spend:30,days:10,insertions:60,users:10000,paid:500,
  freeCost:0.1,paidCost:1.1,fixed:100,net:4,introRequests:0,introCost:0}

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

test('sponsored requests reduce the monthly balance once, including trials that never convert',()=>{
  const cohort = {...sample,introRequests:12000,introCost:0.003}
  const result = estimate(cohort)
  assert.equal(result.introSpend,36)
  assert.equal(result.balance,364)
  assert.equal(result.needed,379)
  assert.equal(estimate({...cohort,paid:378}).balance,-2)
  assert.equal(estimate({...cohort,paid:379}).balance,1)
  assert.equal(estimate({...cohort,introCost:0}).balance,400)
  assert.equal(estimate({...cohort,introRequests:1,introCost:0.000001}).balance,399.999999)
  assert.equal(estimate({...cohort,introRequests:50000,introCost:1}).needed,null)
  for(const change of [{introRequests:-1},{introRequests:1.2},{introCost:null},{introCost:-1},
                       {introRequests:undefined},{introCost:undefined}]) {
    assert.throws(()=>estimate({...cohort,...change}))
  }
})

test('nonzero provider costs stay visible even below the usual display precision',()=>{
  const result=estimate({...sample,spend:0.000001,insertions:300,days:3})
  assert.notEqual(display(result.perInsertion,8),display(0,8))
  assert.notEqual(display(result.dailyCost,6),display(0,6))
  assert.equal(display(0.5,8),display(0.5,2))
})
test('zero fixed costs cannot make loss-making upgrades sustainable',()=>{
  const row={...sample,freeCost:0,fixed:0,net:1,paidCost:2}
  const result=estimate(row)
  assert.equal(result.needed,0)
  assert.equal(result.onlyZeroBreaksEven,true)
  assert.equal(result.balance,-500)
  assert.equal(estimate({...row,paid:0}).onlyZeroBreaksEven,true)
  assert.equal(estimate({...row,paidCost:1}).onlyZeroBreaksEven,false)
  assert.equal(estimate({...row,paidCost:0}).onlyZeroBreaksEven,false)
})
