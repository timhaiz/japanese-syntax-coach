import { NextResponse } from 'next/server'
import { getAuthenticatedSupabase } from '@/lib/auth/request-supabase'
import { questionForId, type Question } from '@/lib/question-bank'
import { clampLessonAnswered, clampLessonCorrect, completedFromLessonProgress } from '@/lib/utils/lesson-utils'
import { mistakeStateResponse } from '@/lib/learning/mistake-state-api.mjs'

const BUILTIN_TEXTBOOK_ID = 'builtin-japanese-syntax'
const validTextbookId = /^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$/

type NormalizedLegacyProgress = {
  version: 2 | 3
  lessonDone: Record<string, number>
  lessonCorrect: Record<string, number>
  completedLessons: number[]
  mistakes: Question[]
  updatedAt: string
}

type UnsupportedLegacyProgress = {
  status: 'unsupported'
  version: unknown
  raw: unknown
}

type LegacyProgress = NormalizedLegacyProgress | UnsupportedLegacyProgress

function unsupportedLegacyProgress(raw: unknown, version: unknown): UnsupportedLegacyProgress {
  return {status: 'unsupported', version: version ?? null, raw}
}

function normalizeLegacyProgress(metadata: unknown, textbookId: string): LegacyProgress | null {
  if (textbookId !== BUILTIN_TEXTBOOK_ID || !metadata || typeof metadata !== 'object' || Array.isArray(metadata)) return null
  const root = metadata as Record<string, unknown>
  const byTextbook = root.byTextbook && typeof root.byTextbook === 'object' && !Array.isArray(root.byTextbook)
    ? root.byTextbook as Record<string, unknown>
    : null
  const hasScopedSnapshot = Boolean(byTextbook && Object.prototype.hasOwnProperty.call(byTextbook, BUILTIN_TEXTBOOK_ID))
  const raw = hasScopedSnapshot ? byTextbook![BUILTIN_TEXTBOOK_ID] : root
  if (!hasScopedSnapshot && byTextbook && !root.lessonDone) return null
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    return hasScopedSnapshot ? unsupportedLegacyProgress(raw, root.version) : null
  }
  const candidate = raw as Record<string, unknown>
  const version = candidate.version
  const validShape =
    candidate.lessonDone && typeof candidate.lessonDone === 'object' && !Array.isArray(candidate.lessonDone) &&
    candidate.lessonCorrect && typeof candidate.lessonCorrect === 'object' && !Array.isArray(candidate.lessonCorrect) &&
    Array.isArray(candidate.completedLessons) &&
    Array.isArray(candidate.mistakes) &&
    typeof candidate.updatedAt === 'string'
  if ((version !== 2 && version !== 3) || !validShape) {
    return unsupportedLegacyProgress(raw, version)
  }
  const rawDone = candidate.lessonDone as Record<string, unknown>
  const rawCorrect = candidate.lessonCorrect as Record<string, unknown>
  const lessonDone = Object.fromEntries(Object.entries(rawDone).map(([index, value]) => [index, clampLessonAnswered(value)]))
  const lessonCorrect = Object.fromEntries(Object.entries(rawCorrect).map(([index, value]) => [index, clampLessonCorrect(value)]))
  const completedLessons = completedFromLessonProgress(
    lessonDone,
    candidate.completedLessons,
    lessonCorrect,
  )
  const mistakes = (candidate.mistakes as unknown[]).map((item) => {
    const id = item && typeof item === 'object' ? (item as {id?: unknown}).id : undefined
    return typeof id === 'string' ? questionForId(id) : undefined
  }).filter((item): item is NonNullable<ReturnType<typeof questionForId>> => Boolean(item))
  return {
    version: version as 2 | 3,
    lessonDone,
    lessonCorrect,
    completedLessons,
    mistakes,
    updatedAt: candidate.updatedAt as string,
  }
}

export async function GET(request: Request) {
  const textbookId = new URL(request.url).searchParams.get('textbookId') ?? BUILTIN_TEXTBOOK_ID
  if (!validTextbookId.test(textbookId)) {
    return NextResponse.json({ error: 'Invalid textbook ID' }, { status: 400 })
  }
  const authenticated = await getAuthenticatedSupabase(request)
  if ('response' in authenticated) return authenticated.response
  const {supabase, user} = authenticated
  const scenes = new URL(request.url).searchParams.get('course') === 'scenes'
  const legacyProgress = scenes ? null : normalizeLegacyProgress(user.user_metadata?.learning_progress, textbookId)
  const legacyResponse = {
    legacyProgressAvailable: Boolean(legacyProgress),
    legacyProgress,
  }
  if (textbookId !== BUILTIN_TEXTBOOK_ID) {
    return NextResponse.json({
      textbookId,
      textbookScopeAvailable: false,
      localOnly: true,
      dueQuestionIds: [],
      lessons: [],
      knowledgePoints: [],
      metrics: { totalAttempts: 0, incorrectAttempts: 0, errorRate: 0, forgettingRate: 0, correctStreak: 0, topErrorTags: [] },
      ...legacyResponse,
    })
  }

  let atomicMistakes: {mistakeStateAvailable: boolean; mistakeStates?: unknown[]}
  try {
    atomicMistakes = await mistakeStateResponse(supabase, textbookId, process.env.MISTAKE_STATE_V1_ENABLED === '1')
  } catch {
    return NextResponse.json({error: 'Mistake state unavailable', code: 'mistake_state_unavailable'}, {status: 503})
  }

  if (atomicMistakes.mistakeStates) {
    atomicMistakes.mistakeStates = atomicMistakes.mistakeStates.filter(row =>
      (row as { questionId: string }).questionId.startsWith('S') === scenes)
  }
  const reviewSnapshotAt = new Date()
  const load = async (scoped: boolean) => {
    const dueQuery = supabase
      .from('question_review_state')
      .select('question_id,next_review_at')
      .order('next_review_at', { ascending: true })
      .limit(1000)
    if (scenes) dueQuery.like('question_id', 'S%')
    else dueQuery.not('question_id', 'like', 'S%')
    const completedQuery = supabase
      .from('lesson_progress')
      .select('lesson_id,answered_count,correct_count,completed_at')
      .order('lesson_id', { ascending: true })
    if (scenes) completedQuery.gte('lesson_id', 101)
    else completedQuery.lt('lesson_id', 101)
    const masteryQuery = supabase
      .from('knowledge_point_mastery')
      .select('knowledge_point,attempts,correct_attempts,mastery,last_answered_at')
      .order('mastery', { ascending: true })
    const attemptsQuery = supabase
      .from('answer_attempts')
      .select('exercise_id,verdict,error_tags,created_at')
      .order('created_at', { ascending: false })
      .limit(500)

    if (scenes) attemptsQuery.like('exercise_id', 'S%')
    else attemptsQuery.not('exercise_id', 'like', 'S%')
    return Promise.all([
      scoped ? dueQuery.eq('textbook_id', textbookId) : dueQuery,
      scoped ? completedQuery.eq('textbook_id', textbookId) : completedQuery,
      scoped ? masteryQuery.eq('textbook_id', textbookId) : masteryQuery,
      scoped ? attemptsQuery.eq('textbook_id', textbookId) : attemptsQuery,
    ])
  }

  let [due, completed, mastery, attempts] = await load(true)
  let textbookScopeAvailable = true
  const scopeColumnMissing = [due.error, completed.error, mastery.error, attempts.error].some(
    (error) =>
      error &&
      (/textbook_id|42703|schema cache/i.test(error.message) || error.code === '42703'),
  )
  if (scopeColumnMissing && textbookId === BUILTIN_TEXTBOOK_ID) {
    ;[due, completed, mastery, attempts] = await load(false)
    textbookScopeAvailable = false
  } else if (scopeColumnMissing) {
    return NextResponse.json(
      { error: 'Textbook-scoped cloud sync requires the latest database migration.', ...legacyResponse },
      { status: 503 },
    )
  }

  if (due.error || completed.error) {
    return NextResponse.json({ error: 'Unable to load study state', ...legacyResponse }, { status: 500 })
  }
  const lessons = (completed.data ?? []).map((lesson) => ({
    ...lesson,
    answered_count: Math.max(0, Number(lesson.answered_count) || 0),
    correct_count: Math.max(0, Number(lesson.correct_count) || 0),
  }))
  const rows = attempts.error ? [] : attempts.data ?? []
  let streak = 0
  for (const row of rows) {
    if (row.verdict === 'correct') streak++
    else break
  }
  const total = rows.length
  const incorrect = rows.filter((row) => row.verdict !== 'correct').length
  const tagCounts = new Map<string, number>()
  for (const row of rows) {
    for (const tag of row.error_tags ?? []) tagCounts.set(tag, (tagCounts.get(tag) ?? 0) + 1)
  }
  const topErrorTags = [...tagCounts.entries()]
    .sort((a, b) => b[1] - a[1])
    .slice(0, 5)
    .map(([tag, count]) => ({ tag, count }))
  const seenCorrect = new Set<string>()
  let eligibleReviews = 0
  let forgotten = 0
  for (const row of [...rows].reverse()) {
    const questionId = (row as { exercise_id?: string }).exercise_id
    if (!questionId) continue
    if (seenCorrect.has(questionId)) {
      eligibleReviews++
      if (row.verdict !== 'correct') forgotten++
    }
    if (row.verdict === 'correct') seenCorrect.add(questionId)
  }
  const forgettingRate = eligibleReviews ? Math.round((forgotten / eligibleReviews) * 100) : 0

  return NextResponse.json({
    textbookId,
    textbookScopeAvailable,
    ...atomicMistakes,
    dueQuestionIds: (due.data ?? [])
      .filter((item) => Date.parse(item.next_review_at) <= reviewSnapshotAt.getTime())
      .slice(0, 500)
      .map((item) => item.question_id),
    reviewSchedule: (due.data ?? []).map((item) => ({
      questionId: item.question_id,
      dueAt: item.next_review_at,
    })),
    lessons,
    knowledgePoints: mastery.error ? [] : mastery.data ?? [],
    metrics: {
      totalAttempts: total,
      incorrectAttempts: incorrect,
      errorRate: total ? Math.round((incorrect / total) * 100) : 0,
      forgettingRate,
      correctStreak: streak,
      topErrorTags,
    },
    ...legacyResponse,
  })
}
