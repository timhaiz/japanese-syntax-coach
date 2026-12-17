import { createHash, randomUUID } from 'node:crypto'
import { readFile } from 'node:fs/promises'
import { resolve } from 'node:path'
import { isDeepStrictEqual } from 'node:util'
import { createClient } from '@supabase/supabase-js'

const dir = process.argv[2]
if (!dir || process.argv.slice(3).some(arg => arg !== '--upload')) {
  throw new Error('Usage: node scripts/textbook/publish-scenes.mjs RELEASE_DIRECTORY [--upload]')
}
const bytes = path => readFile(resolve(dir, path))
const sha = data => createHash('sha256').update(data).digest('hex')
const manifestBytes = await bytes('manifest.json')
const manifest = JSON.parse(manifestBytes)
if (manifest.schemaVersion !== 1 || !Number.isSafeInteger(manifest.version) || manifest.version < 1) throw new Error('Invalid version')
const path = 'releases/' + manifest.version + '/course.json'
const courseBytes = await bytes(path)
if (sha(courseBytes) !== manifest.courseSHA256) throw new Error('Course digest mismatch')
const course = JSON.parse(courseBytes).textbook
const offline = JSON.parse(await readFile(new URL('../../ios/JapaneseSyntaxCoach/Resources/builtin-japanese-syntax.json', import.meta.url))).textbook

function checkCompatibility(previous) {
  if (course.id !== previous.id) throw new Error('Course ID changed')
  // Old attempts and offline queues resolve against stable IDs after publication.
  const next = new Map(course.questions.map(q => [q.id, q]))
  for (const old of previous.questions) {
    if (!isDeepStrictEqual(old, next.get(old.id))) throw new Error('Existing question changed: ' + old.id)
  }
  if (previous.lessons.some((lesson, i) => course.lessons[i]?.id !== lesson.id)) throw new Error('Existing lesson order changed')
}

checkCompatibility(offline)
const examples = new Set(course.lessons.flatMap(l => l.grammar.map(g => g.example)))
if (!isDeepStrictEqual(examples, new Set(Object.keys(manifest.audio)))) throw new Error('Incomplete audio manifest')
const objects = [[path, courseBytes, 'application/json']]
for (const hash of new Set(Object.values(manifest.audio))) {
  if (!/^[0-9a-f]{64}$/.test(hash)) throw new Error('Invalid audio hash')
  const path = 'audio/' + hash + '.mp3'
  const data = await bytes(path)
  if (sha(data) !== hash) throw new Error('Audio digest mismatch: ' + path)
  objects.push([path, data, 'audio/mpeg'])
}
console.log('Verified version %d, %d lessons and %d recordings.', manifest.version, course.lessons.length, examples.size)
if (!process.argv.includes('--upload')) process.exit(0)

const url = process.env.NEXT_PUBLIC_SUPABASE_URL
const key = process.env.SUPABASE_SERVICE_ROLE_KEY
if (!url || !key) throw new Error('Set NEXT_PUBLIC_SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY in the publishing environment')
const storage = createClient(url, key, { auth: { persistSession: false } }).storage
const name = 'japanese-practice'
const { data: buckets, error: listed } = await storage.listBuckets()
if (listed) throw listed
const bucket = buckets.find(b => b.id === name)
if (!bucket) {
  const { error } = await storage.createBucket(name, { public: true })
  if (error) throw error
} else if (!bucket.public) throw new Error('The japanese-practice bucket must be publicly readable')
const target = storage.from(name)
const lock = await target.upload('publish.lock', Buffer.from(randomUUID()), { upsert: false })
if (lock.error) throw new Error('Could not acquire the publish lock: ' + lock.error.message)
try {
  const listing = await target.list('', { search: 'manifest.json' })
  if (listing.error) throw listing.error
  if (listing.data.some(row => row.name === 'manifest.json')) {
    const current = await target.download('manifest.json')
    if (current.error) throw current.error
    const previous = JSON.parse(await current.data.text())
    if (previous.version === manifest.version && isDeepStrictEqual(previous, manifest)) {
      console.log('This version is already live.')
    } else if (previous.version >= manifest.version) throw new Error('Publish a higher version number')
    const previousCourse = await target.download('releases/' + previous.version + '/course.json')
    if (previousCourse.error) throw previousCourse.error
    checkCompatibility(JSON.parse(await previousCourse.data.text()).textbook)
  }
  for (const [path, data, contentType] of objects) {
    const added = await target.upload(path, data, { contentType, cacheControl: '31536000', upsert: false })
    if (added.error) {
      const existing = await target.download(path)
      if (existing.error || sha(Buffer.from(await existing.data.arrayBuffer())) !== sha(data)) throw added.error
    }
  }
  const result = await target.upload('manifest.json', manifestBytes, { upsert: true, cacheControl: '0', contentType: 'application/json' })
  if (result.error) throw result.error
  console.log('Published version ' + manifest.version)
} finally {
  const result = await target.remove(['publish.lock'])
  if (result.error) console.error('Release publish.lock after confirming the publisher has stopped:', result.error.message)
}
