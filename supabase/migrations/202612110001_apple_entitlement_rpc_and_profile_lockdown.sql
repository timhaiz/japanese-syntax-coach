-- Production migration: lock down client membership column privileges on public.profiles
-- and define public.apply_apple_entitlement matching lib/apple/server.ts.
-- Note: 202611030001_apple_transaction_ownership.sql is an intentionally disabled placeholder
-- retained for offline contract tests; apply this migration directly when enabling Apple IAP.

begin;

alter table public.profiles
  add column if not exists apple_transaction_id text,
  add column if not exists apple_purchase_date timestamptz,
  add column if not exists apple_signed_date timestamptz;

-- Prevent authenticated clients from granting or modifying their own membership fields.
revoke insert, update on public.profiles from public, anon, authenticated;
grant insert (id, display_name, daily_goal), update (display_name, daily_goal)
  on public.profiles to authenticated;

create table if not exists public.apple_entitlement_owners (
  original_transaction_id text primary key check (length(btrim(original_transaction_id)) > 0),
  user_id uuid not null references auth.users(id) on delete cascade,
  latest_transaction_id text,
  latest_product_id text,
  latest_membership_status text check (latest_membership_status in ('active', 'expired')),
  latest_expires_at timestamptz,
  latest_purchase_date timestamptz,
  latest_signed_date timestamptz,
  revoked_transaction_ids text[] not null default '{}',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.apple_entitlement_owners
  add column if not exists latest_transaction_id text,
  add column if not exists latest_product_id text,
  add column if not exists latest_membership_status text,
  add column if not exists latest_expires_at timestamptz,
  add column if not exists latest_purchase_date timestamptz,
  add column if not exists latest_signed_date timestamptz,
  add column if not exists revoked_transaction_ids text[] not null default '{}',
  add column if not exists created_at timestamptz not null default now(),
  add column if not exists updated_at timestamptz not null default now();

alter table public.apple_entitlement_owners
  drop constraint if exists apple_entitlement_owners_latest_membership_status_check;
alter table public.apple_entitlement_owners
  add constraint apple_entitlement_owners_latest_membership_status_check
  check (latest_membership_status is null or latest_membership_status in ('active', 'expired'));

alter table public.apple_entitlement_owners enable row level security;
revoke all on public.apple_entitlement_owners from public, anon, authenticated;

do $$
begin
  if exists (
    select apple_original_transaction_id
    from public.profiles
    where apple_original_transaction_id is not null
    group by apple_original_transaction_id
    having count(distinct id) > 1
  ) then
    raise exception 'Conflicting Apple transaction ownership exists; resolve profiles before applying this migration';
  end if;
end;
$$;

insert into public.apple_entitlement_owners (
  original_transaction_id,
  user_id,
  latest_transaction_id,
  latest_product_id,
  latest_membership_status,
  latest_expires_at,
  latest_purchase_date,
  latest_signed_date
)
select
  p.apple_original_transaction_id,
  p.id,
  p.apple_transaction_id,
  p.apple_product_id,
  case when p.membership_status = 'active' then 'active' else 'expired' end,
  p.membership_ends_at,
  p.apple_purchase_date,
  p.apple_signed_date
from public.profiles p
join auth.users u on u.id = p.id
where p.apple_original_transaction_id is not null
  and length(btrim(p.apple_original_transaction_id)) > 0
on conflict (original_transaction_id) do nothing;

create or replace function public.apply_apple_entitlement(
  p_user_id uuid,
  p_original_transaction_id text,
  p_transaction_id text,
  p_product_id text,
  p_membership_status text,
  p_expires_at timestamptz,
  p_purchase_date timestamptz,
  p_signed_date timestamptz
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_owner public.apple_entitlement_owners%rowtype;
  v_revoked_ids text[];
  v_effective_status text;
begin
  if p_user_id is null
     or p_original_transaction_id is null or length(btrim(p_original_transaction_id)) = 0
     or p_transaction_id is null or length(btrim(p_transaction_id)) = 0
     or p_product_id is null or length(btrim(p_product_id)) = 0
     or p_membership_status is null or p_membership_status not in ('active', 'expired') then
    raise exception 'Required Apple entitlement parameter is missing or invalid';
  end if;

  if not exists (select 1 from auth.users where id = p_user_id) then
    return jsonb_build_object('updated', false, 'reason', 'user-not-found');
  end if;

  insert into public.apple_entitlement_owners (original_transaction_id, user_id)
  values (p_original_transaction_id, p_user_id)
  on conflict (original_transaction_id) do nothing;

  select * into v_owner
  from public.apple_entitlement_owners
  where original_transaction_id = p_original_transaction_id
  for update;

  if not found then
    raise exception 'Apple entitlement owner row unavailable';
  end if;

  -- Never transfer an original transaction chain to a different account.
  if v_owner.user_id <> p_user_id then
    return jsonb_build_object('updated', false, 'reason', 'ownership-conflict');
  end if;

  -- Reject older signed payloads so out-of-order Apple notifications cannot regress state.
  if v_owner.latest_signed_date is not null and p_signed_date is not null
     and p_signed_date < v_owner.latest_signed_date then
    return jsonb_build_object('updated', false, 'reason', 'stale-signed-date');
  end if;

  -- Revocation/refund on a specific transaction ID is sticky and cannot be reactivated.
  if p_membership_status = 'active' and p_transaction_id = any(v_owner.revoked_transaction_ids) then
    return jsonb_build_object('updated', false, 'reason', 'revoked-transaction');
  end if;

  if v_owner.latest_signed_date is not null and p_signed_date is not null
     and p_signed_date = v_owner.latest_signed_date
     and v_owner.latest_transaction_id = p_transaction_id
     and v_owner.latest_membership_status = 'expired'
     and p_membership_status = 'active' then
    return jsonb_build_object('updated', false, 'reason', 'stale-transaction-reactivation');
  end if;

  v_revoked_ids := v_owner.revoked_transaction_ids;
  if p_membership_status = 'expired' and not (p_transaction_id = any(v_revoked_ids)) then
    v_revoked_ids := array_append(v_revoked_ids, p_transaction_id);
  end if;

  v_effective_status := p_membership_status;

  update public.apple_entitlement_owners
  set latest_transaction_id = p_transaction_id,
      latest_product_id = p_product_id,
      latest_membership_status = v_effective_status,
      latest_expires_at = p_expires_at,
      latest_purchase_date = coalesce(p_purchase_date, latest_purchase_date),
      latest_signed_date = coalesce(p_signed_date, latest_signed_date),
      revoked_transaction_ids = v_revoked_ids,
      updated_at = now()
  where original_transaction_id = p_original_transaction_id;

  insert into public.profiles (
    id,
    membership_status,
    membership_ends_at,
    apple_original_transaction_id,
    apple_product_id,
    apple_transaction_id,
    apple_purchase_date,
    apple_signed_date
  ) values (
    p_user_id,
    v_effective_status,
    p_expires_at,
    p_original_transaction_id,
    p_product_id,
    p_transaction_id,
    p_purchase_date,
    p_signed_date
  )
  on conflict (id) do update
  set membership_status = excluded.membership_status,
      membership_ends_at = excluded.membership_ends_at,
      apple_original_transaction_id = excluded.apple_original_transaction_id,
      apple_product_id = excluded.apple_product_id,
      apple_transaction_id = excluded.apple_transaction_id,
      apple_purchase_date = excluded.apple_purchase_date,
      apple_signed_date = excluded.apple_signed_date;

  return jsonb_build_object(
    'updated', true,
    'status', v_effective_status,
    'userId', p_user_id
  );
end;
$$;

revoke all on function public.apply_apple_entitlement(
  uuid, text, text, text, text, timestamptz, timestamptz, timestamptz
) from public, anon, authenticated;

grant execute on function public.apply_apple_entitlement(
  uuid, text, text, text, text, timestamptz, timestamptz, timestamptz
) to service_role;

commit;
