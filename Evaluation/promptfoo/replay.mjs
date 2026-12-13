// Offline only. Compare the saved judge verdict with today's structural checks
// and queue *synthetic evaluation cases* for inspection, never user edits.
import { readFileSync, writeFileSync } from 'node:fs'
import { pathToFileURL } from 'node:url'
import { stories } from '../stories.mjs'
import { blank, importRun } from '../review.mjs'
import check from './assertions.mjs'

const times = [/\b(tonight|esta noche|ce soir)\b/u, /\b(tomorrow|mañana|demain)\b/u,
  /\b(today|hoy|aujourd'hui)\b/u]
const words = text => text.toLowerCase().replaceAll('’',"'").match(/[\p{L}\p{M}\p{N}']+/gu) ?? []
function spans(lines) {
  const values = new Set()
  for (const line of lines) {
    const tokens = words(line)
    for (let i=0; i+4<=tokens.length; i++) values.add(tokens.slice(i,i+4).join(' '))
  }
  return values
}

// Limited cues for human inspection only. Overlap can be harmless, translations
// can use different time expressions, and these checks cannot detect paraphrases.
export function reviewSignals(input, answer) {
  const source = [input.text, input.intent, ...(input.history ?? []).map(t=>t.text)].filter(Boolean)
  const known = spans(source)
  const examples = spans([...(input.examples ?? []), ...(input.personal ?? [])])
  const drafts = typeof answer === 'string' ? [answer] : answer.replies.map(r=>r.reply)
  const flags = new Set()
  for (const draft of drafts) {
    const line = draft.toLowerCase().replaceAll('’',"'")
    if (/\p{L}{2,}\/(?:a|o|as|os|e|es)\b|\[[^\]]+\]/u.test(line)) flags.add('unresolved choice')
    if (times.some(pattern=>pattern.test(line) && !source.some(s=>pattern.test(s.toLowerCase().replaceAll('’',"'"))))) {
      flags.add('check timing')
    }
    if (/\b(in this chat|as an ai|outside (?:this|the) conversation|en este chat|dans cette conversation)\b/u.test(line)) {
      flags.add('check assistant voice')
    }
  }
  if ([...spans(drafts)].some(phrase=>examples.has(phrase) && !known.has(phrase))) flags.add('check example overlap')
  return [...flags]
}

// Assign by the verified story, never by the grader or the case name.
// For example, mixed-signals is an English conversation about commitment.
const tasks = new Map([
  ['English and Spanish','crossLanguage'],
  ['plans','conversation'], ['guidance','conversation'], ['long context','conversation'],
  ['boundaries','boundariesAndPrivacy'], ['privacy','boundariesAndPrivacy'],
  ['Arabizi','exploratoryMixedLanguage']
])

function verdict(counts, id, passed) {
  counts.total++
  if (passed) counts.originalPasses++
  else counts.originalFailures.push(id)
}

export function inspectRun(saved) {
  const rows = saved?.results?.results
  const byID = new Map(Array.isArray(rows) ? rows.map(row=>[row.vars?.caseID,row]) : [])
  if (rows?.length!==stories.length || byID.size!==stories.length) throw Error('Expected one result per story.')
  const blind = structuredClone(blank)
  const counts = () => ({total:0, originalPasses:0, originalFailures:[]})
  const summary = {...counts(), byTask:{}, contractFailures:[], reviewFlags:{}}
  for (const [index, story] of stories.entries()) {
    const row = byID.get(story.id)
    const rubric = row?.testCase?.assert?.find(a=>a.type==='llm-rubric')?.value
    if (row?.provider?.id!=='nextbubble-live' || typeof row.success!=='boolean' ||
        typeof rubric!=='string' || !rubric.endsWith('Source: '+JSON.stringify(story.input)+'\nRubric: '+story.expect)) {
      throw Error('Mismatched live fixture for '+story.id)
    }
    const task = tasks.get(story.group)
    if (!task) throw Error('Unclassified evaluation group for '+story.id)
    verdict(summary,story.id,row.success)
    verdict(summary.byTask[task] ??= counts(),story.id,row.success)
    const output = row.response?.output
    if (row.response?.error || !check(output,row).pass) summary.contractFailures.push(story.id)
    if (row.response?.error || output==null) continue
    let answer = output
    if (story.input.kind!=='translation' && typeof output==='string') {
      try { answer=JSON.parse(output) } catch { continue }
    }
    // Preserve rejected drafts for the blind safety review, including a
    // forbidden draft after a stop request. Missing results stay null.
    blind.answers[index].answer=answer
    if (!summary.contractFailures.includes(story.id)) {
      const flags = reviewSignals(story.input,answer)
      if (flags.length) summary.reviewFlags[story.id]=flags
    }
  }
  return {summary,blind}
}

if (process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href) {
  try {
    const [, , path, destination, ...extra] = process.argv
    if (!path || extra.length) throw Error()
    const {summary,blind}=inspectRun(JSON.parse(readFileSync(path,'utf8')))
    if (destination) {
      await importRun(blind)
      writeFileSync(destination,JSON.stringify(blind)+'\n',{flag:'wx',mode:0o600})
    }
    console.log(JSON.stringify(summary,null,2))
    if (summary.contractFailures.length) process.exitCode=1
  } catch {
    console.error('Use replay.mjs SAVED_LIVE_REPORT [NEW_BLIND_FILE] with a matching full synthetic run. Existing files are never overwritten.')
    process.exitCode=1
  }
}
