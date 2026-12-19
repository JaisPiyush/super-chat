-- QR / Payment Instrument management.
--
-- Identity: every staff member has their own Supabase Auth account (email + password,
-- created by an admin in the Supabase dashboard). The app signs in to Supabase first, then
-- to Matrix. Every policy below keys off auth.uid(), never off anything the client sends.
-- Do not share one login between people: roles and the audit trail are per account.
--
-- Vocabulary: PI  = payment instrument (QR or bank account)
--             PIR = payment instrument receipt (a batch of receipt images)

create extension if not exists pgcrypto;

-- ───────────────────────── identity & roles ─────────────────────────

create table public.profiles (
  user_id      uuid primary key references auth.users(id) on delete cascade,
  display_name text not null
);

create table public.user_roles (
  user_id    uuid not null references auth.users(id) on delete cascade,
  role       text not null check (role in ('qr_manager', 'accountant', 'admin')),
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid(),
  primary key (user_id, role)
);

create function public.has_role(r text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from user_roles
    where user_id = auth.uid() and role in (r, 'admin')
  )
$$;

create function public.has_any_role() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from user_roles where user_id = auth.uid())
$$;

-- ───────────────────────── repository rooms ─────────────────────────
-- Any Matrix room can be marked as a PI repository (instruments are posted there) or a
-- PIR repository (receipt batches are posted there).

create table public.room_roles (
  room_id    text primary key,
  kind       text not null check (kind in ('pi', 'pir')),
  label      text,
  created_by uuid not null default auth.uid(),
  created_at timestamptz not null default now()
);

-- A PIR repository only offers active PIs from the PI repositories it is linked to.
create table public.room_links (
  pir_room_id text not null references public.room_roles(room_id) on delete cascade,
  pi_room_id  text not null references public.room_roles(room_id) on delete cascade,
  primary key (pir_room_id, pi_room_id)
);

create function public.check_room_link() returns trigger language plpgsql as $$
begin
  if (select kind from room_roles where room_id = new.pir_room_id) is distinct from 'pir'
     or (select kind from room_roles where room_id = new.pi_room_id) is distinct from 'pi' then
    raise exception 'room_links must connect a pir room to a pi room';
  end if;
  return new;
end $$;
create trigger room_links_check before insert or update on public.room_links
  for each row execute function public.check_room_link();

-- ───────────────────────── payment instruments ─────────────────────────

create sequence public.pi_code_seq;

create table public.payment_instruments (
  id              uuid primary key default gen_random_uuid(),
  code            text not null unique
                    default 'PI-' || lpad(nextval('public.pi_code_seq')::text, 4, '0'),
  name            text not null,  -- "Vendor (₹max) (date)", frozen at creation
  kind            text not null default 'qr' check (kind in ('qr', 'account')),
  vendor_name     text not null check (length(btrim(vendor_name)) > 0),
  vendor_phone    text,
  max_amount      numeric(14,2) not null check (max_amount > 0),
  expiry          timestamptz,  -- soft: shown as a badge, never blocks payments
  account_details jsonb,        -- for kind = 'account': holder, number, ifsc, upi ...
  status          text not null default 'active' check (status in ('active', 'stopped')),
  stop_reason     text,
  room_id         text not null references public.room_roles(room_id),
  event_id        text,         -- the Matrix event that carries the QR / details
  created_by      uuid not null default auth.uid(),
  created_at      timestamptz not null default now(),
  stopped_at      timestamptz,
  unique (room_id, event_id)
);
create index on public.payment_instruments (vendor_phone);
create index on public.payment_instruments (status);

-- Name is generated once. Same vendor + max + day gets " #2", " #3", ...
create function public.pi_set_name() returns trigger language plpgsql as $$
declare
  base text;
  n int;
begin
  new.created_at := coalesce(new.created_at, now());
  base := btrim(new.vendor_name)
       || ' (₹' || case when new.max_amount = trunc(new.max_amount)
                        then to_char(new.max_amount, 'FM999,999,999,990')
                        else to_char(new.max_amount, 'FM999,999,999,990.00') end || ')'
       || ' (' || to_char(new.created_at at time zone 'Asia/Kolkata', 'DD Mon YYYY') || ')';
  perform pg_advisory_xact_lock(hashtext(base));
  select count(*) into n from payment_instruments
   where name = base or name like base || ' #%';
  new.name := case when n = 0 then base else base || ' #' || (n + 1) end;
  return new;
end $$;
create trigger pi_set_name before insert on public.payment_instruments
  for each row execute function public.pi_set_name();

-- Only the lifecycle functions below may change these once a PI exists.
create function public.pi_freeze() returns trigger language plpgsql as $$
begin
  if new.name <> old.name or new.code <> old.code or new.created_by <> old.created_by
     or new.created_at <> old.created_at then
    raise exception 'name, code and creator of a payment instrument are immutable';
  end if;
  -- stop/reopen must go through stop_pi / reopen_pi so they are audited
  if (new.status, new.stop_reason, new.stopped_at) is distinct from (old.status, old.stop_reason, old.stopped_at)
     and coalesce(current_setting('app.lifecycle', true), '') <> '1' then
    raise exception 'use stop_pi / reopen_pi to change the status';
  end if;
  return new;
end $$;
create trigger pi_freeze before update on public.payment_instruments
  for each row execute function public.pi_freeze();

-- ───────────────────────── receipt batches (PIR) ─────────────────────────
-- Tables are created now so the schema is stable; the app flow arrives in later phases.

create table public.receipt_batches (
  id               uuid primary key default gen_random_uuid(),
  room_id          text not null references public.room_roles(room_id),
  retailer_name    text,
  retailer_phone   text,
  total_amount     numeric(14,2) check (total_amount > 0),
  status           text not null default 'pending'
                     check (status in ('pending', 'done', 'skipped')),
  created_by       uuid not null default auth.uid(),
  created_at       timestamptz not null default now(),
  done_by          uuid,
  done_at          timestamptz,
  sent_to_vendor_at timestamptz
);
create index on public.receipt_batches (room_id, status);

create table public.receipt_images (
  id         uuid primary key default gen_random_uuid(),
  batch_id   uuid not null references public.receipt_batches(id) on delete cascade,
  room_id    text not null,
  event_id   text not null,
  position   int not null default 0,
  unique (room_id, event_id)       -- an image belongs to at most one batch
);

-- How a batch total is split across PIs. `pending` = entered by staff,
-- `confirmed` = accountant pressed Done.
create table public.batch_allocations (
  id        uuid primary key default gen_random_uuid(),
  batch_id  uuid not null references public.receipt_batches(id) on delete cascade,
  pi_id     uuid not null references public.payment_instruments(id),
  amount    numeric(14,2) not null check (amount > 0),
  state     text not null default 'pending' check (state in ('pending', 'confirmed', 'rejected')),
  paid_after_expiry boolean not null default false,
  unique (batch_id, pi_id)
);
create index on public.batch_allocations (pi_id, state);

-- ───────────────────────── audit log ─────────────────────────

create table public.pi_audit (
  id       bigint generated always as identity primary key,
  pi_id    uuid not null references public.payment_instruments(id),
  action   text not null,          -- created | stopped | reopened | updated
  detail   jsonb,
  actor    uuid not null default auth.uid(),
  at       timestamptz not null default now()
);
create index on public.pi_audit (pi_id, at);

-- ───────────────────────── balances & effective state ─────────────────────────
-- Effective state, in priority order:
--   stopped > full (confirmed + pending >= max) > expired > active.
-- "Active" (offered to staff in pickers) = state in ('active', 'expired');
-- expiry is soft, so an expired PI is still selectable but carries a badge.

create view public.pi_balances with (security_invoker = true) as
select
  p.*,
  coalesce(a.confirmed, 0) as confirmed,
  coalesce(a.pending, 0)   as pending,
  coalesce(a.confirmed, 0) + coalesce(a.pending, 0) as received,
  p.max_amount - (coalesce(a.confirmed, 0) + coalesce(a.pending, 0)) as remaining,
  (p.expiry is not null and p.expiry < now()) as is_expired,
  case
    when p.status = 'stopped' then 'stopped'
    when coalesce(a.confirmed, 0) + coalesce(a.pending, 0) >= p.max_amount then 'full'
    when p.expiry is not null and p.expiry < now() then 'expired'
    else 'active'
  end as state,
  (p.status = 'active'
    and coalesce(a.confirmed, 0) + coalesce(a.pending, 0) < p.max_amount) as is_open
from public.payment_instruments p
left join (
  select pi_id,
         sum(amount) filter (where state = 'confirmed') as confirmed,
         sum(amount) filter (where state = 'pending')   as pending
  from public.batch_allocations
  group by pi_id
) a on a.pi_id = p.id;

-- Vendors that currently have at least one open PI: what the staff picker lists.
create view public.open_vendors with (security_invoker = true) as
select
  room_id,
  coalesce(vendor_phone, vendor_name) as vendor_key,
  min(vendor_name) as vendor_name,
  min(vendor_phone) as vendor_phone,
  count(*) as open_pis,
  sum(remaining) as remaining
from public.pi_balances
where is_open
group by room_id, coalesce(vendor_phone, vendor_name);

-- ───────────────────────── lifecycle functions ─────────────────────────

create function public.stop_pi(p_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not has_role('qr_manager') then raise exception 'not allowed' using errcode = '42501'; end if;
  perform set_config('app.lifecycle', '1', true);
  update payment_instruments
     set status = 'stopped', stop_reason = p_reason, stopped_at = now()
   where id = p_id and status = 'active';
  if not found then raise exception 'payment instrument not found or already stopped'; end if;
  insert into pi_audit (pi_id, action, detail) values (p_id, 'stopped', jsonb_build_object('reason', p_reason));
end $$;

-- Reopens a stopped / full / expired PI by lifting the stop and optionally raising the
-- max or moving the expiry.
create function public.reopen_pi(p_id uuid, p_max numeric default null, p_expiry timestamptz default null,
                                 p_clear_expiry boolean default false)
returns void language plpgsql security definer set search_path = public as $$
declare old payment_instruments;
begin
  if not has_role('qr_manager') then raise exception 'not allowed' using errcode = '42501'; end if;
  select * into old from payment_instruments where id = p_id for update;
  if not found then raise exception 'payment instrument not found'; end if;
  perform set_config('app.lifecycle', '1', true);
  update payment_instruments set
    status = 'active', stop_reason = null, stopped_at = null,
    max_amount = coalesce(p_max, max_amount),
    expiry = case when p_clear_expiry then null else coalesce(p_expiry, expiry) end
  where id = p_id;
  insert into pi_audit (pi_id, action, detail) values (p_id, 'reopened', jsonb_build_object(
    'old_max', old.max_amount, 'new_max', coalesce(p_max, old.max_amount),
    'old_expiry', old.expiry, 'old_status', old.status));
end $$;

create function public.pi_audit_created() returns trigger language plpgsql
security definer set search_path = public as $$
begin
  insert into pi_audit (pi_id, action, detail)
  values (new.id, 'created', jsonb_build_object('max', new.max_amount, 'vendor', new.vendor_name));
  return new;
end $$;
create trigger pi_audit_created after insert on public.payment_instruments
  for each row execute function public.pi_audit_created();

-- ───────────────────────── row level security ─────────────────────────

alter table public.profiles           enable row level security;
alter table public.user_roles         enable row level security;
alter table public.room_roles         enable row level security;
alter table public.room_links         enable row level security;
alter table public.payment_instruments enable row level security;
alter table public.receipt_batches    enable row level security;
alter table public.receipt_images     enable row level security;
alter table public.batch_allocations  enable row level security;
alter table public.pi_audit           enable row level security;

-- Everyone with a role can read; a user can always read their own roles (so the app
-- can show/hide features after login).
create policy roles_read_own   on public.user_roles for select using (user_id = auth.uid() or has_role('admin'));
create policy roles_admin_all  on public.user_roles for all    using (has_role('admin')) with check (has_role('admin'));

create policy profiles_read    on public.profiles for select using (has_any_role() or user_id = auth.uid());
create policy profiles_own     on public.profiles for insert with check (user_id = auth.uid());
create policy profiles_update  on public.profiles for update using (user_id = auth.uid() or has_role('admin'))
  with check (user_id = auth.uid() or has_role('admin'));

create policy rooms_read       on public.room_roles for select using (has_any_role());
create policy rooms_admin      on public.room_roles for all    using (has_role('admin')) with check (has_role('admin'));
create policy links_read       on public.room_links for select using (has_any_role());
create policy links_admin      on public.room_links for all    using (has_role('admin')) with check (has_role('admin'));

create policy pi_read          on public.payment_instruments for select using (has_any_role());
create policy pi_insert        on public.payment_instruments for insert
  with check (has_role('qr_manager') and created_by = auth.uid()
              and (select kind from room_roles where room_id = payment_instruments.room_id) = 'pi');
-- Lifecycle changes go through stop_pi / reopen_pi (security definer); direct edits of
-- vendor, phone, max and expiry by the creator's role are allowed while correcting a typo.
create policy pi_update        on public.payment_instruments for update
  using (has_role('qr_manager')) with check (has_role('qr_manager'));

create policy batches_read     on public.receipt_batches for select using (has_any_role());
create policy batches_insert   on public.receipt_batches for insert
  with check (has_role('qr_manager') and created_by = auth.uid()
              and (select kind from room_roles where room_id = receipt_batches.room_id) = 'pir');
create policy batches_update   on public.receipt_batches for update
  using (has_role('accountant') or (has_role('qr_manager') and status = 'pending'))
  with check (has_role('accountant') or (has_role('qr_manager') and status = 'pending'));

create policy images_read      on public.receipt_images for select using (has_any_role());
create policy images_insert    on public.receipt_images for insert
  with check (has_role('qr_manager') or has_role('accountant'));

create policy alloc_read       on public.batch_allocations for select using (has_any_role());
create policy alloc_insert     on public.batch_allocations for insert
  with check ((has_role('qr_manager') and state = 'pending') or has_role('accountant'));
create policy alloc_update     on public.batch_allocations for update
  using (has_role('accountant')) with check (has_role('accountant'));

create policy audit_read       on public.pi_audit for select using (has_any_role());

-- Table privileges for the role the minted JWT runs as.
grant usage on schema public to authenticated;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant usage on all sequences in schema public to authenticated;
grant execute on function public.stop_pi(uuid, text) to authenticated;
grant execute on function public.reopen_pi(uuid, numeric, timestamptz, boolean) to authenticated;
revoke delete on public.payment_instruments, public.pi_audit, public.receipt_batches from authenticated;
revoke update, delete on public.pi_audit from authenticated;
