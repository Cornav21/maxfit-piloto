-- ============================================================================
-- MAXFIT FASE 2 — ESQUEMA SUPABASE (PILOTO COACH + ALUMNOS, $0 MXN)
-- Ejecuta este archivo completo en: Supabase -> SQL Editor -> New Query -> Run
-- ============================================================================

-- 1. TABLA DE PERFILES (COACH Y ALUMNOS + MODO EXPRESS / ESPECIALIZADO)
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null,
  full_name text not null default '',
  role text not null default 'athlete' check (role in ('coach', 'athlete')),
  plan text not null default 'especializado' check (plan in ('express', 'especializado')),
  coach_id uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now()
);

-- 2. RUTINAS POR USUARIO Y MES
create table if not exists public.routines (
  id bigserial primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  month_key text not null,
  label text not null,
  note text not null default '',
  days jsonb not null default '[]'::jsonb,
  updated_at timestamptz not null default now(),
  unique(user_id, month_key)
);

-- 3. HISTORIAL DE SESIONES COMPLETADAS + ENCUESTA POST-SESIÓN
create table if not exists public.workout_logs (
  id bigserial primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  client_log_id text not null,
  date_iso timestamptz not null default now(),
  date_label text not null default '',
  month_key text not null default '',
  month_label text not null default '',
  day_name text not null default '',
  total_sets integer not null default 0,
  volume_kg integer not null default 0,
  survey jsonb,
  exercises jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now(),
  unique(user_id, client_log_id)
);

-- 4. EVALUACIONES ANTROPOMÉTRICAS
create table if not exists public.anthro_records (
  id bigserial primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  eval_date date not null,
  peso numeric(5,2) not null,
  grasa numeric(5,2) not null default 0,
  musc_pct numeric(5,2) not null default 0,
  musc_kg numeric(5,2) not null default 0,
  circ jsonb not null default '{}'::jsonb,
  plieg jsonb not null default '{}'::jsonb,
  macros jsonb,
  nutri text not null default '',
  nota text not null default '',
  updated_at timestamptz not null default now(),
  unique(user_id, eval_date)
);

-- 5. CONTROL DE CUOTA MENSUAL DE IA (PROTEGE TU API KEY MAESTRA)
create table if not exists public.ai_usage (
  user_id uuid not null references public.profiles(id) on delete cascade,
  month_key text not null,
  request_count integer not null default 0,
  monthly_limit integer not null default 80,
  updated_at timestamptz not null default now(),
  primary key (user_id, month_key)
);

-- ============================================================================
-- TRIGGER AUTOMÁTICO: CREA EL PERFIL AL REGISTRARSE UN USUARIO NUEVO
-- ============================================================================
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer set search_path = public
as $$
begin
  insert into public.profiles (id, email, full_name, role, plan)
  values (
    new.id,
    coalesce(new.email, ''),
    coalesce(new.raw_user_meta_data->>'full_name', split_part(coalesce(new.email, ''), '@', 1)),
    'athlete',
    'especializado'
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();

-- ============================================================================
-- FUNCIÓN AUXILIAR SEGURA PARA VERIFICAR SI EL USUARIO ACTUAL ES COACH DE X
-- ============================================================================
create or replace function public.is_coach_of(target_uid uuid)
returns boolean
language sql
stable
security definer set search_path = public
as $$
  select exists (
    select 1
    from public.profiles p
    where p.id = target_uid
      and p.coach_id = auth.uid()
  );
$$;

-- ============================================================================
-- FUNCIÓN RPC ATÓMICA PARA CONSUMIR 1 CONSULTA DE IA (LLAMADA DESDE NETLIFY)
-- ============================================================================
create or replace function public.consume_ai_quota(p_month text)
returns jsonb
language plpgsql
security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_role text;
  v_plan text;
  v_count integer;
  v_limit integer;
begin
  if v_uid is null then
    return jsonb_build_object('allowed', false, 'reason', 'Sesión no válida');
  end if;

  select role, plan into v_role, v_plan
  from public.profiles
  where id = v_uid;

  if v_role is null then
    return jsonb_build_object('allowed', false, 'reason', 'Perfil no encontrado');
  end if;

  if v_role <> 'coach' and v_plan <> 'especializado' then
    return jsonb_build_object('allowed', false, 'reason', 'Tu plan Express no incluye MaxFit AI');
  end if;

  insert into public.ai_usage (user_id, month_key, request_count, monthly_limit)
  values (v_uid, p_month, 0, case when v_role = 'coach' then 250 else 80 end)
  on conflict (user_id, month_key) do nothing;

  select request_count, monthly_limit into v_count, v_limit
  from public.ai_usage
  where user_id = v_uid and month_key = p_month
  for update;

  if v_count >= v_limit then
    return jsonb_build_object('allowed', false, 'reason', 'Límite mensual de consultas IA alcanzado', 'used', v_count, 'limit', v_limit);
  end if;

  update public.ai_usage
  set request_count = request_count + 1, updated_at = now()
  where user_id = v_uid and month_key = p_month;

  return jsonb_build_object('allowed', true, 'used', v_count + 1, 'limit', v_limit);
end;
$$;

-- ============================================================================
-- SEGURIDAD POR FILA (ROW LEVEL SECURITY — CADA QUIEN VE SOLO LO SUYO)
-- ============================================================================
alter table public.profiles enable row level security;
alter table public.routines enable row level security;
alter table public.workout_logs enable row level security;
alter table public.anthro_records enable row level security;
alter table public.ai_usage enable row level security;

-- PROFILES
drop policy if exists "profiles_select" on public.profiles;
create policy "profiles_select" on public.profiles
  for select using (auth.uid() = id or coach_id = auth.uid());

drop policy if exists "profiles_update_self" on public.profiles;
create policy "profiles_update_self" on public.profiles
  for update using (auth.uid() = id)
  with check (auth.uid() = id);

drop policy if exists "profiles_update_by_coach" on public.profiles;
create policy "profiles_update_by_coach" on public.profiles
  for update using (coach_id = auth.uid())
  with check (coach_id = auth.uid());

-- ROUTINES
drop policy if exists "routines_all_owner_or_coach" on public.routines;
create policy "routines_all_owner_or_coach" on public.routines
  for all using (auth.uid() = user_id or public.is_coach_of(user_id))
  with check (auth.uid() = user_id or public.is_coach_of(user_id));

-- WORKOUT LOGS
drop policy if exists "logs_select_owner_or_coach" on public.workout_logs;
create policy "logs_select_owner_or_coach" on public.workout_logs
  for select using (auth.uid() = user_id or public.is_coach_of(user_id));

drop policy if exists "logs_write_owner" on public.workout_logs;
create policy "logs_write_owner" on public.workout_logs
  for insert with check (auth.uid() = user_id);

drop policy if exists "logs_update_owner" on public.workout_logs;
create policy "logs_update_owner" on public.workout_logs
  for update using (auth.uid() = user_id);

-- ANTHRO RECORDS
drop policy if exists "anthro_all_owner_or_coach" on public.anthro_records;
create policy "anthro_all_owner_or_coach" on public.anthro_records
  for all using (auth.uid() = user_id or public.is_coach_of(user_id))
  with check (auth.uid() = user_id or public.is_coach_of(user_id));

-- AI USAGE (solo lectura para el usuario; incremento seguro vía consume_ai_quota)
drop policy if exists "ai_usage_select_self" on public.ai_usage;
create policy "ai_usage_select_self" on public.ai_usage
  for select using (auth.uid() = user_id);

-- ============================================================================
-- ASIGNACIÓN DEL PILOTO (EJECUTA ESTO DESPUÉS DE QUE LOS 6 SE REGISTREN)
-- Reemplaza los correos reales y quita los "--" para correrlo:
-- ============================================================================
-- -- 1) Marcar a Javi y Andrés como Coaches:
-- update public.profiles set role = 'coach', plan = 'especializado'
-- where email in ('javi@correo.com', 'andres@correo.com');
--
-- -- 2) Asignar a Max y Danno con Coach Javi:
-- update public.profiles
-- set coach_id = (select id from public.profiles where email = 'javi@correo.com'),
--     plan = 'especializado'
-- where email in ('max@correo.com', 'danno@correo.com');
--
-- -- 3) Asignar a Juan Pablo y Alumno 4 con Coach Andrés:
-- update public.profiles
-- set coach_id = (select id from public.profiles where email = 'andres@correo.com'),
--     plan = 'especializado'
-- where email in ('juanpablo@correo.com', 'alumno4@correo.com');
