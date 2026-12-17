import fs from 'node:fs'
import path from 'node:path'
import { createHash } from 'node:crypto'
import assert from 'node:assert/strict'
import { chromium } from 'playwright'

const root = process.cwd()
const buildNumber = '202612160002'
const resourceDirectory = path.join(root, 'ios/JapaneseSyntaxCoach/Resources')
const sourceRows = fs.readFileSync(path.join(root, 'content/beginner/drafts.tsv'), 'utf8').trim().split(/\r?\n/)
const headers = sourceRows.shift().split('\t')
const manuscripts = sourceRows.map(line => Object.fromEntries(line.split('\t').map((value, index) => [headers[index], value])))
const coursePackage = JSON.parse(fs.readFileSync(path.join(resourceDirectory, 'builtin-japanese-syntax.json'), 'utf8'))
const course = coursePackage.textbook
const audioManifest = JSON.parse(fs.readFileSync(path.join(resourceDirectory, 'JapaneseAudio/manifest.json'), 'utf8')).sentences
const reviewDir = path.join(root, 'artifacts/apple-review')
const evidence = JSON.parse(fs.readFileSync(path.join(reviewDir, 'content-validation-' + buildNumber + '.json'), 'utf8'))
const sha256 = file => createHash('sha256').update(fs.readFileSync(file)).digest('hex')
assert.equal(evidence.build, buildNumber)
assert.equal(evidence.draftSHA256, sha256(path.join(root, 'content/beginner/drafts.tsv')))
assert.equal(evidence.courseSHA256, sha256(path.join(resourceDirectory, 'builtin-japanese-syntax.json')))
assert.equal(evidence.generatorSHA256, sha256(path.join(root, 'scripts/textbook/build-scenes.py')))
assert.equal(evidence.voiceCreditsSHA256, sha256(path.join(resourceDirectory, 'JapaneseAudio/Voice-Credits.txt')))
assert.equal(Object.keys(audioManifest).length, 48)
for (const [sentence, file] of Object.entries(audioManifest)) {
  assert.equal(file, evidence.audioSHA256ByExample[sentence] + '.mp3')
  assert.equal(sha256(path.join(resourceDirectory, 'JapaneseAudio', file)), evidence.audioSHA256ByExample[sentence])
}
const comparison = evidence.legacyComparison
assert.equal(Object.keys(comparison.filesSHA256).length, 4)
for (const field of ['exactExampleMatches', 'exactScenarioTitleMatches', 'exactPromptMatches', 'exactHintMatches']) {
  assert.equal(comparison[field], 0)
}

const escapeHtml = value => String(value ?? '').replace(/[&<>"']/g, character => ({
  '&': '&amp;',
  '<': '&lt;',
  '>': '&gt;',
  '"': '&quot;',
  "'": '&#39;',
}[character]))
const questionTypes = {
  '助词': 'Particle completion',
  '翻译': 'Translation',
  '选择': 'Sentence selection',
}
const questionGroups = new Map()
const manuscriptGroups = new Map()

for (const question of course.questions) {
  const group = questionGroups.get(question.lessonId) ?? []
  group.push(question)
  questionGroups.set(question.lessonId, group)
}

for (const manuscript of manuscripts) {
  const lessonID = Number(manuscript['课程ID'])
  const group = manuscriptGroups.get(lessonID) ?? []
  group.push(manuscript)
  manuscriptGroups.set(lessonID, group)
}

function questionCard(question) {
  const options = question.options?.length
    ? '<div><b>Options / 选项</b> ' + question.options.map(escapeHtml).join('　　') + '</div>'
    : ''
  return '<div class="question">' +
    '<div class="qid">' + escapeHtml(question.id) + ' · ' + escapeHtml(questionTypes[question.type] ?? question.type) + '</div>' +
    '<div><b>Prompt / 题目</b> ' + escapeHtml(question.prompt) + '</div>' +
    options +
    '<div><b>Answer / 答案</b> ' + escapeHtml(question.answer) + '</div>' +
    '<div class="hint"><b>Teaching note / 讲解</b> ' + escapeHtml(question.hint) + '</div>' +
    '</div>'
}

const lessonPages = course.lessons.map((lesson, lessonIndex) => {
  const sourceEntries = manuscriptGroups.get(lesson.id) ?? []
  const questions = questionGroups.get(lesson.id) ?? []
  const exampleCards = sourceEntries.map(entry => {
    const marked = entry['例句（方括号为练习空格）']
    const particle = marked.match(/\[([^\]]+)\]/)?.[1] ?? ''
    const sentence = marked.replace('[' + particle + ']', particle)
    const grammar = lesson.grammar.find(item => item.example === sentence)
    const relatedQuestions = [
      'S' + lesson.id + '-' + entry['例句ID'] + '-P',
      'S' + lesson.id + '-' + entry['例句ID'] + '-T',
    ].map(id => questions.find(question => question.id === id)).filter(Boolean)
    const grammarNote = grammar
      ? '<div class="note"><b>Grammar pattern / 语法点</b> ' + escapeHtml(grammar.pattern) + '　<b>Connection / 接续</b> ' + escapeHtml(grammar.connection) + '</div>'
      : ''

    return '<section class="example">' +
      '<div class="example-head">Source entry / 来源条目 ' + escapeHtml(entry['例句ID']) + ' · ' + escapeHtml(entry['句型']) + '</div>' +
      '<div class="jp">' + escapeHtml(sentence) + '</div>' +
      '<div class="translation">' + escapeHtml(entry['中文情境译文']) + '</div>' +
      '<div class="note"><b>Scenario / 情境</b> ' + escapeHtml(entry['主题']) + '　<b>Goal / 目标</b> ' + escapeHtml(entry['目标']) + '</div>' +
      '<div class="note"><b>Teaching note / 讲解</b> ' + escapeHtml(entry['接续与讲解']) + '</div>' +
      '<div class="note"><b>Distractors / 干扰助词</b> ' + escapeHtml(entry['备选助词']) + '　<b>Draft credit / 执笔</b> ' + escapeHtml(entry['执笔']) + '　<b>Date / 日期</b> ' + escapeHtml(entry['日期']) + '</div>' +
      '<div class="note"><b>Synthesized audio / 合成音频</b> ' + escapeHtml(audioManifest[sentence] ?? 'not mapped') + '</div>' +
      grammarNote +
      relatedQuestions.map(questionCard).join('') +
      '</section>'
  }).join('')
  const selectionQuestion = questions.find(question => question.type === '选择')

  return '<article class="page lesson-page">' +
    '<header><span>Content origin record · Build ' + buildNumber + '</span><span>Scenario ' + String(lessonIndex + 1).padStart(2, '0') + ' / 24</span></header>' +
    '<h1>情境 ' + (lessonIndex + 1) + ' · ' + escapeHtml(lesson.title) + '</h1>' +
    '<p class="goal"><b>Learning goal / 学习目标</b> ' + escapeHtml(lesson.goal) + '</p>' +
    exampleCards +
    '<section class="selection"><h2>Integrated sentence selection / 情境选句</h2>' + questionCard(selectionQuestion) + '</section>' +
    '<footer><span>Source: dated manuscript and the course content generator</span><span>日句 · 1.0</span></footer>' +
    '</article>'
}).join('')

const audioEntries = Object.entries(audioManifest)
const screens = [
  ['03-scene-practice', 'Open Practice / 练习', 'Sign in with the review account and tap 练习 in the bottom bar. The current scenario offers a five-question session, listening practice and examples. Completing a scenario unlocks the next one. 切换情境 switches between available scenarios.', 'The screenshot shows the second scenario with a test account. A new account starts in the first scenario.'],
  ['04-question-view', 'Try a question / 开始练习', 'Tap 开始练习 · 5 题. This screenshot shows a sentence-selection question from the community radio scenario. The target meaning comes from the first draft entry. Both options come from the two sentences written for that scenario.', 'See page 2, item S101-C. Question order may vary.'],
  ['06-dictation', 'Rebuild a sentence / 听写组句', 'Tap 听写组句, then 播放音频. The app plays the sentence, splits its text into word tiles, and checks the order selected by the learner. This activity reuses the same examples and audio indexed above.', 'Tap 例句与用法 on the practice screen to hear the examples again and see their explanations.'],
]
function walkthrough(index) {
  const [file, title, instructions, note] = screens[index]
  const png = fs.readFileSync(path.join(reviewDir, 'scenes-' + buildNumber, 'Riju-' + file + '-1206x2622.png'))
  return '<section class="walkthrough"><img src="data:image/png;base64,' + png.toString('base64') + '"><div><h2>' +
    escapeHtml(title) + '</h2><p>' + escapeHtml(instructions) + '</p><p>' + escapeHtml(note) +
    '</p><small>iOS simulator · sample progress · build ' + buildNumber + '</small></div></section>'
}
const audioPages = []
for (let start = 0; start < audioEntries.length; start += 16) {
  const rows = audioEntries.slice(start, start + 16).map(([sentence, filename], index) =>
    '<div class="audio-row"><b>' + (start + index + 1) + '. ' + escapeHtml(sentence) + '</b><code>' + escapeHtml(filename) + '</code></div>'
  ).join('')
  audioPages.push(
    '<article class="page audio-page">' +
    '<header><span>Audio source index · Build ' + buildNumber + '</span><span>Recordings ' + (start + 1) + '–' + (start + Math.min(start + 16, audioEntries.length) - start) + ' / 48</span></header>' +
    '<h1>合成语音清单</h1>' +
    '<p class="intro">Each MP3 is synthesized from its matching manuscript sentence with Open JTalk using the NIT ATR503 M001 HTS voice. The complete SHA-256 filename identifies the audio file.</p>' +
    '<div class="audio-grid">' + rows + '</div>' +
    walkthrough(start / 16) +
    '<footer><span>Voice credit: HTS Working Group · Nagoya Institute of Technology · Tokyo Institute of Technology · CC BY 3.0</span><span>Audio index</span></footer>' +
    '</article>'
  )
}

const cover = '<article class="page cover">' +
  '<header><span>日句 · App Review supporting record</span><span>Build ' + buildNumber + '</span></header>' +
  '<h1>Full content source record<br><span>完整内容来源记录</span></h1>' +
  '<p class="lead">日句 1.0.0 · Build ' + buildNumber + ' · Guideline 2.1 · China mainland</p>' +
  '<section class="summary"><h2>What this build contains / 当前版本内容</h2>' +
  '<ul><li>One app-specific Japanese grammar practice course with 24 everyday scenarios.</li>' +
  '<li>48 scenario-based Japanese example sentences, recorded in a dated manuscript marked AI-assisted drafting.</li>' +
  '<li>120 generated exercises: 48 particle-completion, 48 translation, and 24 sentence-selection questions.</li>' +
  '<li>48 spoken MP3 examples synthesized from the matching Japanese sentences.</li>' +
  '<li>The app loads this fixed course and its audio from the installed app bundle. It has no in-app content catalogue, content import, package download, or network course update.</li>' +
  '<li>There are no book or magazine titles to browse, book scans or publisher recordings. See pages 2–25 for every exercise and pages 26–28 for audio and screenshots.</li></ul>' +
  '<p>本版本包含一门按生活情境编排的日语语法练习课程，共 24 个情境、48 条例句、120 道练习及 48 段合成语音。应用从安装包读取固定课程和音频，没有内容目录、内容导入、课程包下载或联网更新课程的功能。安装包内不含书页扫描件、书页图片或书籍录音。</p></section>' +
  '<section class="summary"><h2>How the content was produced / 内容生成方式</h2>' +
  '<p>The 48 source entries are in <code>content/beginner/drafts.tsv</code>. Each row records its scenario, learning goal, grammar pattern, Japanese sentence, Chinese meaning, teaching note, particle distractors, AI-assisted drafting credit, and date. Entries are marked “Codex (AI-assisted drafting)” and dated December 12, 2026.</p>' +
  '<p>Before packaging the app, our script creates a particle question and a translation task from each entry. It uses both sentences in each scenario for a third task type, sentence selection. Listening practice splits the same sentences into word tiles.</p>' +
  '<p>All 48 audio clips are synthesized from the matching manuscript sentences with Open JTalk and the NIT ATR503 M001 HTS voice. The voice model is credited to the HTS Working Group, Nagoya Institute of Technology, and Tokyo Institute of Technology under Creative Commons Attribution 3.0. The app includes the attribution text and displays a credit link in its account screen.</p></section>' +
  '<section class="summary"><h2>Other learning aids / 其他辅助功能</h2>' +
  '<p>Kana hints use a local pronunciation table and system transliteration. System speech can read text if a clip is unavailable. The app reuses exercise records for mistake review. Member features can send answers and exercise context to an online service for AI grading and study suggestions. Feedback varies by response.</p></section>' +
  '<section class="summary"><h2>Archive verification / 归档核验</h2>' +
  '<p>We rebuilt the practice data and synthesized all 48 clips again. The data and every MP3 matched the archived build byte for byte.</p>' +
  '<p>We compared scenario titles, Japanese examples, prompts and hints with ' + comparison.stringFields.toLocaleString('en-US') + ' text fields in four legacy project files. After Unicode NFKC normalization and removal of whitespace and punctuation, there were zero whole-field matches in these categories. This check covers those four files only. Common grammar patterns can occur elsewhere.</p></section>' +
  '<footer><span>Source records: dated manuscript · course generator · bundled course and audio manifest</span><span>Overview</span></footer>' +
  '</article>'

const html = '<!doctype html><html lang="en"><meta charset="utf-8"><style>' +
  '.walkthrough{display:flex;align-items:center;gap:8mm;background:#f2f7f4;margin-top:6mm;padding:4mm 6mm}.walkthrough img{height:108mm;width:auto;border:.25mm solid #d7e4dc}.walkthrough small{color:#52675b}.walkthrough p{line-height:1.55}' +
  '@page{size:A4 portrait;margin:0}*{box-sizing:border-box}html,body{margin:0;padding:0;color:#16382b;font-family:"Noto Sans SC","Hiragino Sans","PingFang SC",sans-serif;font-size:9.2pt;line-height:1.42}' +
  '.page{width:210mm;height:297mm;padding:13mm 14mm 12mm;page-break-after:always;position:relative;overflow:hidden;background:#fff}.page:last-child{page-break-after:auto}' +
  'header,footer{display:flex;justify-content:space-between;gap:10mm;color:#53675c;font-size:7.3pt;border-bottom:1px solid #c4d7cc;padding-bottom:2.5mm}footer{position:absolute;left:14mm;right:14mm;bottom:9mm;border-bottom:0;border-top:1px solid #c4d7cc;padding:2.5mm 0 0}' +
  'h1{font-size:22pt;line-height:1.2;margin:8mm 0 4mm;color:#173c2e}h1 span{font-size:15pt;color:#527163}h2{font-size:11.5pt;margin:0 0 2.2mm;color:#1d5540}.lead{font-size:11pt;margin:0 0 5mm}' +
  '.summary{margin:0 0 4mm;padding:3mm 4mm;background:#f2f7f4;border-left:1.2mm solid #4e9071;break-inside:avoid}.summary p{margin:0 0 2mm}.summary p:last-child{margin-bottom:0}.summary ul{margin:1mm 0 2mm;padding-left:5mm}.summary li{margin:0 0 1mm}' +
  '.goal{background:#edf5f0;padding:2.5mm 3mm;margin:0 0 3mm}.example{border:.3mm solid #d7e4dc;border-radius:2mm;padding:2.6mm 3mm;margin:0 0 2.6mm;break-inside:avoid}.example-head{font-size:8pt;font-weight:bold;color:#317050;margin-bottom:1mm}' +
  '.jp,.audio-row b{font-family:"Noto Sans CJK JP","Hiragino Sans","Yu Gothic",sans-serif}.jp{font-size:12pt;font-weight:600;margin:0 0 1mm}.translation{font-size:9pt;color:#305c46;margin-bottom:1mm}.note{margin:.5mm 0;font-size:7.8pt;color:#3f584a}' +
  '.question{margin-top:1.2mm;padding:1.4mm 2mm;background:#f5f8f6;font-size:7.6pt;break-inside:avoid}.qid{font-weight:bold;color:#236746;margin-bottom:.4mm}.hint{color:#52675b;margin-top:.4mm}.selection{margin-top:2.3mm}.selection h2{margin-bottom:1mm}' +
  '.audio-page h1{font-size:19pt}.intro{font-size:8pt;margin:0 0 4mm}.audio-grid{display:grid;grid-template-columns:1fr 1fr;gap:2.4mm 4mm}.audio-row{border-bottom:.25mm solid #d9e4dd;padding:1mm 0;break-inside:avoid}.audio-row b{display:block;font-size:8pt;margin-bottom:.5mm}.audio-row code{display:block;font-family:monospace;font-size:6.1pt;color:#53675c;overflow-wrap:anywhere}.cover footer{font-size:6.5pt}' +
  '</style><main>' + cover + lessonPages + audioPages.join('') + '</main></html>'

const outputPath = path.join(root, 'output/pdf/Content-Origin-' + buildNumber + '.pdf')
fs.mkdirSync(path.dirname(outputPath), { recursive: true })
const browser = await chromium.launch({ executablePath: '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', headless: true })
try {
  const page = await browser.newPage({ viewport: { width: 1200, height: 1600 } })
  await page.setContent(html, { waitUntil: 'load' })
  const overflows = await page.evaluate(() => Array.from(document.querySelectorAll('article')).flatMap((sheet, i) => {
    const footer = sheet.querySelector('footer')
    return footer.previousElementSibling.getBoundingClientRect().bottom > footer.getBoundingClientRect().top - 4 ? [i + 1] : []
  }))
  assert.deepEqual(overflows, [], 'Content overlaps the footer on pages ' + overflows.join(', '))
  await page.pdf({ path: outputPath, preferCSSPageSize: true, printBackground: true, displayHeaderFooter: false })
} finally {
  await browser.close()
}
console.log(outputPath)
