import { createHash } from 'node:crypto'

type QuestionRef = { id: string; lessonId: number }
export async function sceneQuestion(id: string): Promise<QuestionRef | undefined> {
  if (!/^S[1-9]\d{2,}-[A-Za-z0-9-]+$/.test(id)) return undefined
  const base = new URL('/storage/v1/object/public/japanese-practice/', process.env.NEXT_PUBLIC_SUPABASE_URL)
  const response = await fetch(new URL('manifest.json', base), { cache: 'no-store', signal: AbortSignal.timeout(8000) })
  if (response.status === 404) return undefined
  if (!response.ok) throw new Error('Course manifest unavailable')
  const manifest = await response.json()
  if (manifest.schemaVersion !== 1 || !Number.isSafeInteger(manifest.version) || manifest.version < 1) {
    throw new Error('Invalid course manifest')
  }
  const result = await fetch(new URL('releases/'+manifest.version+'/course.json', base), {
    cache: 'force-cache', signal: AbortSignal.timeout(8000)
  })
  if (!result.ok) throw new Error('Course release unavailable')
  const data = Buffer.from(await result.arrayBuffer())
  if (createHash('sha256').update(data).digest('hex') !== manifest.courseSHA256) throw new Error('Invalid course digest')
  return (JSON.parse(data.toString('utf8')).textbook.questions as QuestionRef[]).find(question => question.id === id)
}
