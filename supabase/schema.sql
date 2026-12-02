-- PT Job Request – Supabase schema
-- All tables are closed to the public API (RLS on, no policies).
-- The web page talks to the database only through the pt_* functions below,
-- which check the employee session token first.

create extension if not exists pgcrypto;

create table if not exists pt_users (
  code text primary key,
  data jsonb not null,          -- name, grade, position, team, roles, active, locked, fails, mustChange, demo, created, lastLogin
  pin text not null,            -- PIN hash made in the browser
  updated_at timestamptz not null default now()
);
create table if not exists pt_sessions (
  token uuid primary key default gen_random_uuid(),
  code text not null references pt_users(code) on delete cascade,
  expires timestamptz not null default now() + interval '12 hours'
);
create table if not exists pt_jobs (
  id text primary key,
  data jsonb not null,
  updated_at timestamptz not null default now(),
  updated_by text
);
create table if not exists pt_kv (
  k text primary key,
  v jsonb,
  updated_at timestamptz not null default now(),
  updated_by text
);
create table if not exists pt_login_log (
  id bigserial primary key,
  at timestamptz not null default now(),
  code text, ok boolean, note text
);
create index if not exists pt_jobs_upd on pt_jobs(updated_at);
create index if not exists pt_kv_upd on pt_kv(updated_at);
create index if not exists pt_users_upd on pt_users(updated_at);

alter table pt_users enable row level security;
alter table pt_sessions enable row level security;
alter table pt_jobs enable row level security;
alter table pt_kv enable row level security;
alter table pt_login_log enable row level security;

-- ---------- helpers ----------
create or replace function pt_me(p_token uuid) returns pt_users
language plpgsql security definer set search_path = public as $$
declare u pt_users;
begin
  select pu.* into u from pt_sessions s join pt_users pu on pu.code = s.code
   where s.token = p_token and s.expires > now();
  if u.code is null then raise exception 'SESSION_EXPIRED'; end if;
  if coalesce((u.data->>'active')::boolean, true) = false or coalesce((u.data->>'locked')::boolean, false) then
    raise exception 'ACCOUNT_DISABLED'; end if;
  update pt_sessions set expires = now() + interval '12 hours' where token = p_token;
  return u;
end $$;

create or replace function pt_has(u pt_users, r text) returns boolean
language sql immutable as $$ select coalesce(u.data->'roles' ? r, false) $$;

create or replace function pt_user_pub(u pt_users) returns jsonb
language sql immutable as $$ select u.data || jsonb_build_object('code', u.code) $$;

-- ---------- login ----------
create or replace function pt_login(p_code text, p_hash text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u pt_users; maxf int; t uuid; f int;
begin
  select * into u from pt_users where code = p_code;
  if u.code is null then
    insert into pt_login_log(code, ok, note) values (p_code, false, 'ไม่พบรหัส');
    return jsonb_build_object('error', 'ไม่พบรหัสพนักงานนี้'); end if;
  if coalesce((u.data->>'active')::boolean, true) = false then
    return jsonb_build_object('error', 'บัญชีนี้ถูกปิดใช้งาน ติดต่อผู้ดูแลระบบ'); end if;
  if coalesce((u.data->>'locked')::boolean, false) then
    return jsonb_build_object('error', 'บัญชีถูกล็อกเพราะกรอก PIN ผิดหลายครั้ง ติดต่อหัวหน้างานหรือผู้ดูแลระบบเพื่อปลดล็อก'); end if;
  select coalesce((v->>'maxFail')::int, 5) into maxf from pt_kv where k = 'authCfg';
  maxf := coalesce(maxf, 5);
  if u.pin <> p_hash then
    f := coalesce((u.data->>'fails')::int, 0) + 1;
    update pt_users set data = data || jsonb_build_object('fails', f, 'locked', f >= maxf), updated_at = now() where code = p_code;
    insert into pt_login_log(code, ok, note) values (p_code, false, case when f >= maxf then 'บัญชีถูกล็อก' else 'PIN ผิด' end);
    if f >= maxf then return jsonb_build_object('error', format('กรอก PIN ผิด %s ครั้ง บัญชีถูกล็อกแล้ว ติดต่อผู้ดูแลระบบ', maxf)); end if;
    return jsonb_build_object('error', format('PIN ไม่ถูกต้อง (เหลืออีก %s ครั้งก่อนบัญชีถูกล็อก)', maxf - f));
  end if;
  update pt_users set data = data || jsonb_build_object('fails', 0, 'lastLogin', now()), updated_at = now() where code = p_code returning * into u;
  delete from pt_sessions where expires < now();
  insert into pt_sessions(code) values (p_code) returning token into t;
  insert into pt_login_log(code, ok, note) values (p_code, true, 'เข้าสู่ระบบ');
  return jsonb_build_object('token', t, 'user', pt_user_pub(u));
end $$;

create or replace function pt_logout(p_token uuid) returns void
language sql security definer set search_path = public as $$ delete from pt_sessions where token = p_token $$;

create or replace function pt_set_pin(p_token uuid, p_old text, p_new text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u pt_users;
begin
  u := pt_me(p_token);
  if p_old is not null and u.pin <> p_old then return jsonb_build_object('error', 'PIN ปัจจุบันไม่ถูกต้อง'); end if;
  update pt_users set pin = p_new, data = data || '{"mustChange":false,"demo":false}'::jsonb, updated_at = now() where code = u.code;
  insert into pt_login_log(code, ok, note) values (u.code, true, 'ตั้ง PIN ใหม่');
  return jsonb_build_object('ok', true);
end $$;

-- ---------- read ----------
create or replace function pt_load(p_token uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u pt_users;
begin
  u := pt_me(p_token);
  return jsonb_build_object(
    'me', pt_user_pub(u),
    'now', now() - interval '5 seconds',
    'jobs', coalesce((select jsonb_agg(data) from pt_jobs), '[]'::jsonb),
    'kv', coalesce((select jsonb_object_agg(k, v) from pt_kv), '{}'::jsonb),
    'users', coalesce((select jsonb_agg(pt_user_pub(x)) from pt_users x), '[]'::jsonb),
    'loginLog', case when pt_has(u, 'admin') then coalesce((select jsonb_agg(jsonb_build_object('at', at, 'code', code, 'ok', ok, 'why', note) order by id desc) from (select * from pt_login_log order by id desc limit 300) l), '[]'::jsonb) else '[]'::jsonb end);
end $$;

create or replace function pt_changes(p_token uuid, p_since timestamptz) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u pt_users;
begin
  u := pt_me(p_token);
  return jsonb_build_object(
    'now', now() - interval '5 seconds',
    'jobs', coalesce((select jsonb_agg(data) from pt_jobs where updated_at > p_since), '[]'::jsonb),
    'kv', coalesce((select jsonb_object_agg(k, v) from pt_kv where updated_at > p_since), '{}'::jsonb),
    'users', coalesce((select jsonb_agg(pt_user_pub(x)) from pt_users x where updated_at > p_since), '[]'::jsonb));
end $$;

-- ---------- write ----------
-- full/steps editors, registrars, supervisors, members and admins may save jobs; viewers may not
create or replace function pt_save_jobs(p_token uuid, p_jobs jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u pt_users; j jsonb; n int := 0;
begin
  u := pt_me(p_token);
  if not (pt_has(u,'admin') or pt_has(u,'supervisor') or pt_has(u,'registrar') or pt_has(u,'member')) then
    raise exception 'NO_PERMISSION'; end if;
  for j in select * from jsonb_array_elements(p_jobs) loop
    insert into pt_jobs(id, data, updated_at, updated_by) values (j->>'id', j, clock_timestamp(), u.code)
      on conflict (id) do update set data = excluded.data, updated_at = clock_timestamp(), updated_by = u.code;
    n := n + 1;
  end loop;
  return jsonb_build_object('ok', n);
end $$;

create or replace function pt_delete_job(p_token uuid, p_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u pt_users;
begin
  u := pt_me(p_token);
  if not (pt_has(u,'admin') or pt_has(u,'supervisor')) then raise exception 'NO_PERMISSION'; end if;
  delete from pt_jobs where id = p_id;
  insert into pt_kv(k, v, updated_at, updated_by) values ('deleted:' || p_id, to_jsonb(now()), now(), u.code)
    on conflict (k) do update set v = excluded.v, updated_at = now();
  return jsonb_build_object('ok', true);
end $$;

create or replace function pt_set_kv(p_token uuid, p_kv jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u pt_users; r record;
begin
  u := pt_me(p_token);
  for r in select * from jsonb_each(p_kv) loop
    -- settings and lists: admin / supervisor only; order links: admin / supervisor
    if not (pt_has(u,'admin') or pt_has(u,'supervisor')) then raise exception 'NO_PERMISSION'; end if;
    if r.key = 'authCfg' and not pt_has(u,'admin') then raise exception 'NO_PERMISSION'; end if;
    insert into pt_kv(k, v, updated_at, updated_by) values (r.key, r.value, clock_timestamp(), u.code)
      on conflict (k) do update set v = excluded.v, updated_at = clock_timestamp(), updated_by = u.code;
  end loop;
  return jsonb_build_object('ok', true);
end $$;

-- admin: create / edit user (p_pin null = keep PIN)
create or replace function pt_save_user(p_token uuid, p_user jsonb, p_pin text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u pt_users; c text := p_user->>'code'; d jsonb := p_user - 'code' - 'pin';
begin
  u := pt_me(p_token);
  if not pt_has(u,'admin') then raise exception 'NO_PERMISSION'; end if;
  if exists(select 1 from pt_users where code = c) then
    update pt_users set data = data || d, pin = coalesce(p_pin, pin), updated_at = now() where code = c;
  else
    if p_pin is null then raise exception 'PIN_REQUIRED'; end if;
    insert into pt_users(code, data, pin) values (c, d, p_pin);
  end if;
  return jsonb_build_object('ok', true);
end $$;

create or replace function pt_delete_user(p_token uuid, p_code text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u pt_users;
begin
  u := pt_me(p_token);
  if not pt_has(u,'admin') or p_code = u.code then raise exception 'NO_PERMISSION'; end if;
  delete from pt_users where code = p_code;
  insert into pt_kv(k, v, updated_at, updated_by) values ('deletedUser:' || p_code, to_jsonb(now()), now(), u.code)
    on conflict (k) do update set v = excluded.v, updated_at = now();
  return jsonb_build_object('ok', true);
end $$;

-- first run only: works while pt_jobs is empty; caller must be an admin
create or replace function pt_bootstrap(p_token uuid, p_jobs jsonb, p_kv jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u pt_users;
begin
  u := pt_me(p_token);
  if not pt_has(u,'admin') then raise exception 'NO_PERMISSION'; end if;
  if exists(select 1 from pt_jobs) then return jsonb_build_object('error', 'มีข้อมูลงานในฐานข้อมูลแล้ว'); end if;
  perform pt_save_jobs(p_token, p_jobs);
  perform pt_set_kv(p_token, p_kv);
  return jsonb_build_object('ok', jsonb_array_length(p_jobs));
end $$;

-- only the pt_* functions are callable from the web page
revoke all on all tables in schema public from anon, authenticated;
revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function pt_login(text, text), pt_logout(uuid), pt_set_pin(uuid, text, text), pt_load(uuid),
  pt_changes(uuid, timestamptz), pt_save_jobs(uuid, jsonb), pt_delete_job(uuid, text), pt_set_kv(uuid, jsonb),
  pt_save_user(uuid, jsonb, text), pt_delete_user(uuid, text), pt_bootstrap(uuid, jsonb, jsonb) to anon, authenticated;
-- Tooling self-claim: atomic, first click wins
create or replace function pt_claim_tooling(p_token uuid, p_id text, p_name text, p_open text, p_log jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare u pt_users; cur text; n int;
begin
  u := pt_me(p_token);
  if not pt_has(u,'member') or coalesce(u.data->>'team','') <> p_name then raise exception 'NO_PERMISSION'; end if;
  update pt_jobs set data = data || jsonb_build_object('tooling', p_name, 'toolClaimedAt', p_log->>'at', 'toolClaimedBy', u.code,
           'log', coalesce(data->'log','[]'::jsonb) || jsonb_build_array(p_log)),
         updated_at = clock_timestamp(), updated_by = u.code
   where id = p_id and data->>'tooling' = p_open;
  get diagnostics n = row_count;
  if n = 0 then
    select data->>'tooling' into cur from pt_jobs where id = p_id;
    return jsonb_build_object('error', 'งานนี้มีคนรับไปแล้ว (' || coalesce(cur,'–') || ')');
  end if;
  return jsonb_build_object('ok', true);
end $$;
revoke execute on function pt_claim_tooling(uuid, text, text, text, jsonb) from public;
grant execute on function pt_claim_tooling(uuid, text, text, text, jsonb) to anon, authenticated;
