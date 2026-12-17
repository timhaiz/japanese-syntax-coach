import { createHash, randomUUID } from 'node:crypto'
import { mkdir, readFile, writeFile } from 'node:fs/promises'
import { registerHooks } from 'node:module'
import { dirname, resolve } from 'node:path'
import { parseArgs } from 'node:util'
import { createClient } from '@supabase/supabase-js'

const { values, positionals } = parseArgs({
  allowPositionals: true,
  options: { upload: { type: 'boolean' }, output: { type: 'string' }, catalog: { type: 'string' } },
})
const [file, versionText] = positionals
const version = Number(versionText)
if (positionals.length !== 2 || !Number.isSafeInteger(version) || version < 1 ||
    (values.upload && values.output) || Boolean(values.catalog) !== Boolean(values.output)) {
  throw new Error('用法: node scripts/textbook/publish-book.mjs 教材.json 版本号 [--upload | --catalog 现有目录.json --output 输出目录]')
}

registerHooks({
  resolve(specifier, context, nextResolve) {
    if (specifier.startsWith('@/')) {
      return { url: new URL('../../' + specifier.slice(2) + '.ts', import.meta.url).href, shortCircuit: true }
    }
    return nextResolve(specifier, context)
  },
})
const { validateTextbookPackage } = await import('../../lib/textbook-import.ts')
const source = JSON.parse(await readFile(file, 'utf8'))
const { contentHash: suppliedHash, ...input } = source
const validation = validateTextbookPackage(input)
if (!validation.success) throw new Error(validation.errors.join('\n'))
const book = validation.data.textbook
const goodID = id => typeof id === 'string' && /^[a-z0-9][a-z0-9-]{0,79}$/.test(id) && id !== 'builtin-japanese-syntax'
if (!goodID(book.id)) throw new Error('请为新教材使用 1 至 80 位小写字母、数字或连字符 ID，首位为字母或数字，并避开内置教材 ID。')
for (const question of book.questions) {
  if (['选择', '助词'].includes(question.type) && (question.options?.length ?? 0) < 2) {
    throw new Error('选择和助词题至少需要两个选项，题号 ' + question.id)
  }
}

// TextbookPackage hashes the UTF-8 JSON of the typed textbook, recursively sorted by key.
function ordered(value) {
  if (Array.isArray(value)) return value.map(ordered)
  if (value !== null && typeof value === 'object') {
    return Object.fromEntries(Object.keys(value).sort().map(key => [key, ordered(value[key])]))
  }
  return value
}
const sha256 = bytes => createHash('sha256').update(bytes).digest('hex')
const contentHash = sha256(JSON.stringify(ordered(book)))
if (suppliedHash !== undefined && suppliedHash !== contentHash) throw new Error('源文件的 contentHash 与教材内容不符。')
const jsonBytes = data => Buffer.from(JSON.stringify(data) + '\n')
const course = jsonBytes(ordered({ schemaVersion: 1, contentHash, textbook: book }))
if (course.length > 8_000_000) throw new Error('教材包超过 iOS 的 8 MB 限制。')
const entry = { id: book.id, title: book.title, version, sha256: sha256(course) }
if (book.description) entry.summary = book.description
const coursePath = 'library/books/' + book.id + '/' + version + '/course.json'
const catalogPath = 'library/catalog.json'

function mergeCatalog(bytes) {
  const catalog = JSON.parse(bytes)
  if (catalog?.schemaVersion !== 1 || !Array.isArray(catalog.books)) throw new Error('现有教材目录格式无效。')
  const ids = new Set()
  for (const item of catalog.books) {
    if (!goodID(item?.id) || ids.has(item.id) || !Number.isSafeInteger(item.version) || item.version < 1 ||
        typeof item.title !== 'string' || !item.title.trim() || typeof item.sha256 !== 'string' ||
        !/^[0-9a-f]{64}$/.test(item.sha256) || (item.summary != null && typeof item.summary !== 'string')) {
      throw new Error('现有教材目录中有无效或重复的条目。')
    }
    ids.add(item.id)
  }
  const index = catalog.books.findIndex(item => item.id === entry.id)
  if (index < 0) {
    catalog.books.push(entry)
  } else {
    const old = catalog.books[index]
    if (old.version > version || (old.version === version && old.sha256 !== entry.sha256)) {
      throw new Error('已发布的版本不可覆盖，请提高教材版本号。')
    }
    catalog.books[index] = { ...old, ...entry }
    if (!entry.summary) delete catalog.books[index].summary
  }
  const merged = jsonBytes(catalog)
  if (merged.length > 2_000_000) throw new Error('教材目录超过 iOS 的 2 MB 限制。')
  return merged
}

console.log('已校验 %s · v%d · %d 课 · %d 题。', book.title, version, book.lessons.length, book.questions.length)
if (values.output) {
  const catalog = mergeCatalog(await readFile(values.catalog))
  const courseFile = resolve(values.output, coursePath)
  await mkdir(dirname(courseFile), { recursive: true })
  await writeFile(courseFile, course)
  await writeFile(resolve(values.output, catalogPath), catalog)
  console.log('已生成 %s 和 %s。', coursePath, catalogPath)
}
if (values.upload) {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL
  const key = process.env.SUPABASE_SERVICE_ROLE_KEY
  if (!url || !key) throw new Error('发布所需的 NEXT_PUBLIC_SUPABASE_URL 或 SUPABASE_SERVICE_ROLE_KEY 未配置。')
  const bucket = createClient(url, key, { auth: { persistSession: false } }).storage.from('japanese-practice')
  const options = { contentType: 'application/json', cacheControl: '0', upsert: false }
  const lockPath = 'library/publish.lock'
  const locked = await bucket.upload(lockPath, jsonBytes(randomUUID()), options)
  if (locked.error) throw new Error('无法获取教材库发布锁。' + locked.error.message)
  try {
    // Always merge against the latest server copy while holding the catalog lock.
    const current = await bucket.download(catalogPath, { cacheNonce: randomUUID() })
    if (current.error) throw current.error
    const catalog = mergeCatalog(await current.data.text())
    const added = await bucket.upload(coursePath, course, { ...options, cacheControl: '31536000' })
    if (added.error) {
      const existing = await bucket.download(coursePath, { cacheNonce: randomUUID() })
      if (existing.error || sha256(Buffer.from(await existing.data.arrayBuffer())) !== entry.sha256) throw added.error
    }
    const published = await bucket.update(catalogPath, catalog, options)
    if (published.error) throw published.error
    console.log('已上架 %s · v%d。', book.title, version)
  } finally {
    const unlocked = await bucket.remove([lockPath])
    if (unlocked.error) throw new Error('发布锁未清除，请检查 Storage 中的 ' + lockPath + '。' + unlocked.error.message)
  }
}
