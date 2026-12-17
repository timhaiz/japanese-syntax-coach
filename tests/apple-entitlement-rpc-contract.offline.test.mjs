import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { updateMembershipFromAppleTransaction } from '../lib/apple/server.ts'

const migration = await readFile(
  new URL('../supabase/migrations/202612110001_apple_entitlement_rpc_and_profile_lockdown.sql', import.meta.url),
  'utf8',
)
const server = await readFile(new URL('../lib/apple/server.ts', import.meta.url), 'utf8')

test('Apple entitlement migration locks down client profile membership writes', () => {
  assert.match(migration, /revoke insert, update on public\.profiles from public, anon, authenticated/i)
  assert.match(migration, /grant insert \(id, display_name, daily_goal\), update \(display_name, daily_goal\)\s+on public\.profiles to authenticated/i)
  for (const restricted of [
    'membership_status',
    'membership_ends_at',
    'apple_original_transaction_id',
    'apple_product_id',
    'apple_transaction_id',
    'apple_purchase_date',
    'apple_signed_date',
  ]) {
    assert.doesNotMatch(
      migration,
      new RegExp(`grant\\s+(?:insert|update)\\s*\\([^)]*\\b${restricted}\\b[^)]*\\)\\s*on\\s+public\\.profiles\\s+to\\s+(?:public|anon|authenticated)`, 'i'),
    )
  }
})

test('apply_apple_entitlement RPC matches lib/apple/server.ts signature and enforces ownership + ordering', () => {
  const expectedParams = [
    'p_user_id',
    'p_original_transaction_id',
    'p_transaction_id',
    'p_product_id',
    'p_membership_status',
    'p_expires_at',
    'p_purchase_date',
    'p_signed_date',
  ]
  for (const param of expectedParams) {
    assert.match(server, new RegExp(`\\b${param}\\b`))
    assert.match(migration, new RegExp(`\\b${param}\\b`))
  }
  assert.match(migration, /create or replace function public\.apply_apple_entitlement/i)
  assert.match(migration, /security definer/i)
  assert.match(migration, /set search_path = pg_catalog, public/i)
  assert.match(migration, /on conflict \(original_transaction_id\) do nothing/i)
  assert.match(migration, /v_owner\.user_id <> p_user_id/i)
  assert.match(migration, /p_signed_date < v_owner\.latest_signed_date/i)
  assert.match(migration, /revoked_transaction_ids/i)
  assert.match(migration, /references auth\.users\(id\) on delete cascade/i)
  assert.match(migration, /grant execute on function public\.apply_apple_entitlement[\s\S]*to service_role/i)
})

test('lib/apple/server.ts requires service role key and rejects mismatched environment', async () => {
  assert.doesNotMatch(server, /SUPABASE_SERVICE_ROLE_KEY \|\| process\.env\.NEXT_PUBLIC_SUPABASE_ANON_KEY/)

  process.env.APPLE_SUBSCRIPTION_PRODUCT_IDS = 'com.juxintong.nihongo.monthly'
  process.env.APPLE_ENVIRONMENT = 'PRODUCTION'
  process.env.NEXT_PUBLIC_SUPABASE_URL = 'https://invalid.example'
  process.env.SUPABASE_SERVICE_ROLE_KEY = ''

  const mismatch = await updateMembershipFromAppleTransaction({
    appAccountToken: '11111111-2222-4333-8444-555555555555',
    originalTransactionId: 'orig-1',
    transactionId: 'tx-1',
    productId: 'com.juxintong.nihongo.monthly',
    expiresDate: Date.now() + 60_000,
    environment: 'Sandbox',
  })
  assert.deepEqual(mismatch, { updated: false, reason: 'environment-mismatch' })

  await assert.rejects(
    updateMembershipFromAppleTransaction({
      appAccountToken: '11111111-2222-4333-8444-555555555555',
      originalTransactionId: 'orig-1',
      transactionId: 'tx-1',
      productId: 'com.juxintong.nihongo.monthly',
      expiresDate: Date.now() + 60_000,
      environment: 'Production',
    }),
    /Supabase service role client is not configured/,
  )
})
