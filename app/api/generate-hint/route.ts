import { NextResponse } from 'next/server'
import { buildSkeletonHint } from '@/lib/ai-guard'

export async function POST(req: Request) {
  const body = (await req.json().catch(() => ({}))) as {
    hint?: string
    standardAnswer?: string
  }
  const hint = buildSkeletonHint(body.standardAnswer ?? '', body.hint)
  return NextResponse.json({ hint, source: 'rule-skeleton' })
}
