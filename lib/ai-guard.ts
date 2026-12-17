import type { GradeResult } from './ai'

export const AI_MAX_INPUT_CHARS = 500
const RATE_LIMIT_WINDOW_MS = 60_000
const RATE_LIMIT_MAX_REQUESTS = 30
const GRADE_CACHE_TTL_MS = 10 * 60_000
const GRADE_CACHE_MAX_ENTRIES = 500

const userRequests = new Map<string, number[]>()
const gradeCache = new Map<string, { value: GradeResult; expiresAt: number }>()

/**
 * Clamp user-provided AI prompt fields to a safe length so oversized inputs
 * cannot inflate token usage or upstream latency.
 */
export function clampAiText(value: unknown, maxChars = AI_MAX_INPUT_CHARS): string {
  if (typeof value !== 'string') return ''
  const trimmed = value.trim()
  return trimmed.length > maxChars ? trimmed.slice(0, maxChars) : trimmed
}

/**
 * Enforce a per-user sliding-window rate limit for AI endpoints.
 * Falls back to a shared anonymous bucket when membership checks are unconfigured in dev.
 */
export function checkAiRateLimit(
  userId: string | null | undefined,
  now = Date.now(),
  maxRequests = RATE_LIMIT_MAX_REQUESTS,
): { allowed: boolean; retryAfterSeconds: number } {
  const key = userId || '__anonymous__'
  const cutoff = now - RATE_LIMIT_WINDOW_MS
  const timestamps = (userRequests.get(key) ?? []).filter((ts) => ts > cutoff)

  if (timestamps.length >= maxRequests) {
    const oldest = timestamps[0] ?? now
    const retryAfterSeconds = Math.max(1, Math.ceil((oldest + RATE_LIMIT_WINDOW_MS - now) / 1000))
    userRequests.set(key, timestamps)
    return { allowed: false, retryAfterSeconds }
  }

  timestamps.push(now)
  userRequests.set(key, timestamps)
  return { allowed: true, retryAfterSeconds: 0 }
}

const normalizeForCache = (value: string) => value.replace(/[\s。！？!?，,、]/g, '')

function gradeCacheKey(standardAnswer: string, answer: string, context: string): string {
  return `${normalizeForCache(standardAnswer)}::${normalizeForCache(answer)}::${context.slice(0, 80)}`
}

/**
 * Retrieve a cached AI grading result if present and unexpired.
 */
export function getCachedGrade(
  standardAnswer: string,
  answer: string,
  context: string,
  now = Date.now(),
): GradeResult | null {
  const key = gradeCacheKey(standardAnswer, answer, context)
  const entry = gradeCache.get(key)
  if (!entry) return null
  if (entry.expiresAt <= now) {
    gradeCache.delete(key)
    return null
  }
  return entry.value
}

/**
 * Store a validated AI grading result with bounded capacity and TTL.
 */
export function setCachedGrade(
  standardAnswer: string,
  answer: string,
  context: string,
  value: GradeResult,
  now = Date.now(),
): void {
  if (gradeCache.size >= GRADE_CACHE_MAX_ENTRIES) {
    const oldestKey = gradeCache.keys().next().value
    if (oldestKey !== undefined) gradeCache.delete(oldestKey)
  }
  gradeCache.set(gradeCacheKey(standardAnswer, answer, context), {
    value,
    expiresAt: now + GRADE_CACHE_TTL_MS,
  })
}

const COMMON_PARTICLES = ['は', 'が', 'を', 'に', 'で', 'へ', 'と', 'から', 'まで', 'より', 'も', 'の', 'か']

/**
 * Build a non-spoiler structural hint from a standard Japanese sentence when available.
 */
export function buildSkeletonHint(standardAnswer: string, existingHint?: string): string {
  const cleanHint = clampAiText(existingHint, 240)
  const cleanStandard = clampAiText(standardAnswer, 240)
  if (!cleanStandard) {
    return cleanHint || '先回忆句型骨架，再确认主语助词和句尾肯定/否定形式。'
  }

  const tokens = cleanStandard.split(/\s+/).filter(Boolean)
  const foundParticles = COMMON_PARTICLES.filter((p) => cleanStandard.includes(p))
  const parts: string[] = []
  if (cleanHint) parts.push(cleanHint)
  if (tokens.length > 1) parts.push(`参考词块数：约 ${tokens.length} 组`)
  if (foundParticles.length > 0) parts.push(`留意助词：${foundParticles.slice(0, 4).join(' / ')}`)
  return parts.join('；') || '先回忆句型骨架，再替换名词或动词。'
}
