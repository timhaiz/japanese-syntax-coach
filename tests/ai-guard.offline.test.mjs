import { test } from 'node:test'
import assert from 'node:assert/strict'
import {
  AI_MAX_INPUT_CHARS,
  buildSkeletonHint,
  checkAiRateLimit,
  clampAiText,
  getCachedGrade,
  setCachedGrade,
} from '../lib/ai-guard.ts'

test('clampAiText trims and bounds oversized inputs', () => {
  assert.equal(clampAiText(null), '')
  assert.equal(clampAiText('  こんにちは  '), 'こんにちは')
  const long = 'あ'.repeat(AI_MAX_INPUT_CHARS + 50)
  assert.equal(clampAiText(long).length, AI_MAX_INPUT_CHARS)
})

test('checkAiRateLimit enforces per-user sliding window and resets after window', () => {
  const userId = 'rate-test-user'
  const base = 1_700_000_000_000
  assert.equal(checkAiRateLimit(userId, base, 2).allowed, true)
  assert.equal(checkAiRateLimit(userId, base + 1000, 2).allowed, true)
  const blocked = checkAiRateLimit(userId, base + 2000, 2)
  assert.equal(blocked.allowed, false)
  assert.ok(blocked.retryAfterSeconds >= 58)
  assert.equal(checkAiRateLimit(userId, base + 61_000, 2).allowed, true)
})

test('grade cache normalizes punctuation and respects TTL', () => {
  const value = {
    verdict: 'mostly_correct',
    correctedAnswer: '私は学生です',
    errorTags: [],
    explanation: 'ok',
  }
  const now = 1_700_000_000_000
  setCachedGrade('私は学生です。', '私は 学生 です', 'hint', value, now)
  assert.deepEqual(getCachedGrade('私は学生です', '私は学生です！', 'hint', now + 1000), value)
  assert.equal(getCachedGrade('私は学生です', '私は学生です', 'hint', now + 11 * 60_000), null)
})

test('buildSkeletonHint extracts token count and particles without leaking answer', () => {
  const hint = buildSkeletonHint('私は 毎朝 コーヒーを 飲みます。', '留意动作对象')
  assert.match(hint, /留意动作对象/)
  assert.match(hint, /参考词块数：约 4 组/)
  assert.match(hint, /留意助词：は \/ を/)
  assert.doesNotMatch(hint, /コーヒー/)
})
