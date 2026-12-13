-- =====================================================================
-- LỊCH ÂM GIA ĐÌNH - schema Supabase
-- Chạy toàn bộ file này 1 lần trong Supabase → SQL Editor.
-- Toàn bộ bảng bị khóa (RLS bật, không có policy): trình duyệt chỉ gọi
-- được 4 hàm bên dưới, và 3 hàm trong số đó bắt buộc phải có "token thiết bị"
-- chỉ cấp sau khi nhập đúng mã giới thiệu.
-- =====================================================================

create table if not exists lich_settings (
  key   text primary key,
  value text not null
);

create table if not exists lich_devices (
  id         uuid primary key default gen_random_uuid(),
  token_hash text not null unique,
  name       text not null,
  created_at timestamptz not null default now(),
  last_seen  timestamptz not null default now(),
  revoked    boolean not null default false
);

create table if not exists lich_attempts (
  id bigserial primary key,
  at timestamptz not null default now()
);

create table if not exists lich_events (
  id               uuid primary key default gen_random_uuid(),
  title            text not null check (char_length(title) between 1 and 120),
  kind             text not null default 'khac' check (kind in ('gio','le','sinhnhat','khac')),
  cal              text not null default 'lunar' check (cal in ('lunar','solar')),
  day              int  not null check (day between 1 and 31),
  month            int  not null check (month between 1 and 12),
  leap             boolean not null default false,
  year             int,            -- null = lặp lại hằng năm; có giá trị = chỉ một lần trong năm đó
  base_year        int,            -- năm gốc (năm mất / năm sinh) để tính "lần thứ n", tùy chọn
  note             text check (note is null or char_length(note) <= 1000),
  -- dấu vết
  created_by       text not null,
  created_by_device uuid,
  created_at       timestamptz not null default now(),
  updated_by       text,
  updated_at       timestamptz,
  deleted_at       timestamptz,
  deleted_by       text
);

alter table lich_settings enable row level security;
alter table lich_devices  enable row level security;
alter table lich_attempts enable row level security;
alter table lich_events   enable row level security;
revoke all on lich_settings, lich_devices, lich_attempts, lich_events from anon, authenticated;

-- ---------- hàm nội bộ ----------
create or replace function lich_sha(t text) returns text
language sql immutable as $$ select encode(sha256(convert_to(t, 'utf8')), 'hex') $$;

create or replace function lich_dev(p_token uuid) returns lich_devices
language plpgsql security definer set search_path = public as $$
declare d lich_devices;
begin
  select * into d from lich_devices
   where token_hash = lich_sha(p_token::text) and not revoked;
  if not found then raise exception 'INVALID_TOKEN'; end if;
  update lich_devices set last_seen = now() where id = d.id;
  return d;
end $$;

revoke execute on function lich_sha(text) from public, anon, authenticated;
revoke execute on function lich_dev(uuid)  from public, anon, authenticated;

-- ---------- nhập mã giới thiệu → nhận token thiết bị ----------
create or replace function lich_join(p_code text, p_name text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_hash  text;
  v_token uuid;
  v_fail  int;
  v_name  text := left(btrim(coalesce(p_name, '')), 40);
begin
  if v_name = '' then return jsonb_build_object('error', 'NAME_REQUIRED'); end if;

  delete from lich_attempts where at < now() - interval '1 day';
  select count(*) into v_fail from lich_attempts where at > now() - interval '15 minutes';
  if v_fail >= 10 then return jsonb_build_object('error', 'TOO_MANY'); end if;

  select value into v_hash from lich_settings where key = 'invite_code_hash';
  if v_hash is null or lich_sha(upper(btrim(coalesce(p_code, '')))) <> v_hash then
    insert into lich_attempts default values;
    return jsonb_build_object('error', 'BAD_CODE');
  end if;

  v_token := gen_random_uuid();
  insert into lich_devices (token_hash, name) values (lich_sha(v_token::text), v_name);
  return jsonb_build_object('token', v_token, 'name', v_name);
end $$;

-- ---------- đọc danh sách ----------
create or replace function lich_list(p_token uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  perform lich_dev(p_token);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', e.id, 'title', e.title, 'kind', e.kind, 'cal', e.cal, 'day', e.day,
      'month', e.month, 'leap', e.leap, 'year', e.year, 'base_year', e.base_year,
      'note', e.note, 'created_by', e.created_by, 'created_at', e.created_at,
      'updated_by', e.updated_by, 'updated_at', e.updated_at
    ) order by e.month, e.day)
    from lich_events e where e.deleted_at is null
  ), '[]'::jsonb);
end $$;

-- ---------- thêm / sửa ----------
create or replace function lich_save(p_token uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  d lich_devices := lich_dev(p_token);
  v_id uuid := nullif(p->>'id', '')::uuid;
  r lich_events;
begin
  if v_id is null then
    insert into lich_events (title, kind, cal, day, month, leap, year, base_year, note, created_by, created_by_device)
    values (
      btrim(p->>'title'), coalesce(p->>'kind', 'khac'), coalesce(p->>'cal', 'lunar'),
      (p->>'day')::int, (p->>'month')::int, coalesce((p->>'leap')::boolean, false),
      nullif(p->>'year', '')::int, nullif(p->>'base_year', '')::int,
      nullif(btrim(coalesce(p->>'note', '')), ''), d.name, d.id
    ) returning * into r;
  else
    update lich_events set
      title = btrim(p->>'title'), kind = coalesce(p->>'kind', 'khac'), cal = coalesce(p->>'cal', 'lunar'),
      day = (p->>'day')::int, month = (p->>'month')::int, leap = coalesce((p->>'leap')::boolean, false),
      year = nullif(p->>'year', '')::int, base_year = nullif(p->>'base_year', '')::int,
      note = nullif(btrim(coalesce(p->>'note', '')), ''),
      updated_by = d.name, updated_at = now()
    where id = v_id and deleted_at is null
    returning * into r;
    if not found then raise exception 'NOT_FOUND'; end if;
  end if;
  return jsonb_build_object(
    'id', r.id, 'title', r.title, 'kind', r.kind, 'cal', r.cal, 'day', r.day, 'month', r.month,
    'leap', r.leap, 'year', r.year, 'base_year', r.base_year, 'note', r.note,
    'created_by', r.created_by, 'created_at', r.created_at,
    'updated_by', r.updated_by, 'updated_at', r.updated_at);
end $$;

-- ---------- xóa (xóa mềm, vẫn giữ dấu vết trong DB) ----------
create or replace function lich_delete(p_token uuid, p_id uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare d lich_devices := lich_dev(p_token);
begin
  update lich_events set deleted_at = now(), deleted_by = d.name
   where id = p_id and deleted_at is null;
  return found;
end $$;

grant execute on function
  lich_join(text, text), lich_list(uuid), lich_save(uuid, jsonb), lich_delete(uuid, uuid)
  to anon, authenticated;

-- =====================================================================
-- ĐẶT MÃ GIỚI THIỆU (đổi 'MA-GIA-DINH' thành mã của đại ca; không phân biệt hoa/thường)
-- =====================================================================
-- insert into lich_settings (key, value)
-- values ('invite_code_hash', lich_sha(upper('Quangdaica')))
-- on conflict (key) do update set value = excluded.value;

-- Xem các thiết bị đã vào:      select name, created_at, last_seen, revoked from lich_devices order by created_at;
-- Chặn 1 thiết bị:               update lich_devices set revoked = true where name = 'Tên người đó';
-- Đổi mã (thiết bị cũ vẫn vào):  chạy lại câu insert ở trên với mã mới.
-- Đá hết thiết bị cũ:            update lich_devices set revoked = true;
