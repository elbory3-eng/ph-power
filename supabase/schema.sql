-- PH Power Coach — esquema multiusuario para Supabase/PostgreSQL.
-- Ejecutar en un proyecto Supabase antes de conectar la PWA al backend.

create extension if not exists pgcrypto;

create type public.app_role as enum ('coach', 'client', 'admin');
create type public.client_status as enum ('active', 'paused', 'archived');
create type public.invitation_status as enum ('pending', 'accepted', 'revoked', 'expired');

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  role public.app_role not null default 'client',
  full_name text not null default '',
  phone text,
  avatar_url text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.coach_clients (
  id uuid primary key default gen_random_uuid(),
  coach_id uuid not null references public.profiles(id) on delete cascade,
  client_id uuid references public.profiles(id) on delete set null,
  display_name text not null,
  phone text,
  status public.client_status not null default 'active',
  goal text,
  current_weight_lb numeric(6,2),
  plan_name text,
  next_checkin date,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (coach_id, client_id)
);

create table public.coach_invitations (
  id uuid primary key default gen_random_uuid(),
  coach_client_id uuid not null references public.coach_clients(id) on delete cascade,
  coach_id uuid not null references public.profiles(id) on delete cascade,
  invite_code text not null unique,
  email text,
  status public.invitation_status not null default 'pending',
  expires_at timestamptz not null default (now() + interval '14 days'),
  accepted_at timestamptz,
  created_at timestamptz not null default now()
);

create table public.workout_templates (
  id uuid primary key default gen_random_uuid(),
  coach_id uuid not null references public.profiles(id) on delete cascade,
  name text not null,
  description text,
  routine jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.workout_assignments (
  id uuid primary key default gen_random_uuid(),
  coach_client_id uuid not null references public.coach_clients(id) on delete cascade,
  template_id uuid references public.workout_templates(id) on delete set null,
  routine jsonb not null default '[]'::jsonb,
  starts_on date not null default current_date,
  ends_on date,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table public.workout_logs (
  id uuid primary key default gen_random_uuid(),
  coach_client_id uuid not null references public.coach_clients(id) on delete cascade,
  exercise_name text not null,
  performed_on date not null default current_date,
  sets jsonb not null default '[]'::jsonb,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.cardio_logs (
  id uuid primary key default gen_random_uuid(),
  coach_client_id uuid not null references public.coach_clients(id) on delete cascade,
  performed_on date not null default current_date,
  activity_type text not null default 'Caminata',
  distance_km numeric(6,2),
  duration_minutes numeric(6,2),
  note text,
  created_at timestamptz not null default now()
);

create table public.body_metrics (
  id uuid primary key default gen_random_uuid(),
  coach_client_id uuid not null references public.coach_clients(id) on delete cascade,
  recorded_on date not null default current_date,
  weight_lb numeric(6,2),
  body_fat_percent numeric(5,2),
  waist_cm numeric(6,2),
  notes text,
  created_at timestamptz not null default now(),
  unique (coach_client_id, recorded_on)
);

create index idx_coach_clients_coach on public.coach_clients(coach_id);
create index idx_coach_clients_client on public.coach_clients(client_id);
create index idx_workout_logs_client_date on public.workout_logs(coach_client_id, performed_on desc);
create index idx_cardio_logs_client_date on public.cardio_logs(coach_client_id, performed_on desc);

alter table public.profiles enable row level security;
alter table public.coach_clients enable row level security;
alter table public.coach_invitations enable row level security;
alter table public.workout_templates enable row level security;
alter table public.workout_assignments enable row level security;
alter table public.workout_logs enable row level security;
alter table public.cardio_logs enable row level security;
alter table public.body_metrics enable row level security;

create policy "profiles_read_own" on public.profiles for select
  using (id = auth.uid());

-- Impide que un usuario cambie su propio role (anti escalada de privilegios)
create policy "profiles_update_own" on public.profiles for update
  using (id = auth.uid())
  with check (
    id = auth.uid()
    and role = (select p.role from public.profiles p where p.id = auth.uid())
  );

create policy "coach_manage_clients" on public.coach_clients for all
  using (coach_id = auth.uid()) with check (coach_id = auth.uid());
create policy "client_read_relationship" on public.coach_clients for select
  using (client_id = auth.uid());

create policy "coach_manage_invitations" on public.coach_invitations for all
  using (coach_id = auth.uid()) with check (coach_id = auth.uid());

create policy "coach_manage_templates" on public.workout_templates for all
  using (coach_id = auth.uid()) with check (coach_id = auth.uid());

create policy "relationship_read_assignments" on public.workout_assignments for select
  using (exists (
    select 1 from public.coach_clients cc
    where cc.id = coach_client_id and (cc.coach_id = auth.uid() or cc.client_id = auth.uid())
  ));
create policy "coach_manage_assignments" on public.workout_assignments for all
  using (exists (
    select 1 from public.coach_clients cc
    where cc.id = coach_client_id and cc.coach_id = auth.uid()
  ))
  with check (exists (
    select 1 from public.coach_clients cc
    where cc.id = coach_client_id and cc.coach_id = auth.uid()
  ));

create policy "relationship_read_workout_logs" on public.workout_logs for select
  using (exists (
    select 1 from public.coach_clients cc
    where cc.id = coach_client_id and (cc.coach_id = auth.uid() or cc.client_id = auth.uid())
  ));
create policy "relationship_write_workout_logs" on public.workout_logs for insert
  with check (exists (
    select 1 from public.coach_clients cc
    where cc.id = coach_client_id and (cc.coach_id = auth.uid() or cc.client_id = auth.uid())
  ));
create policy "relationship_update_workout_logs" on public.workout_logs for update
  using (exists (
    select 1 from public.coach_clients cc
    where cc.id = coach_client_id and (cc.coach_id = auth.uid() or cc.client_id = auth.uid())
  ))
  with check (exists (
    select 1 from public.coach_clients cc
    where cc.id = coach_client_id and (cc.coach_id = auth.uid() or cc.client_id = auth.uid())
  ));
create policy "coach_delete_workout_logs" on public.workout_logs for delete
  using (exists (
    select 1 from public.coach_clients cc
    where cc.id = coach_client_id and (cc.coach_id = auth.uid() or cc.client_id = auth.uid())
  ));

create policy "relationship_read_cardio_logs" on public.cardio_logs for select
  using (exists (
    select 1 from public.coach_clients cc
    where cc.id = coach_client_id and (cc.coach_id = auth.uid() or cc.client_id = auth.uid())
  ));
create policy "relationship_write_cardio_logs" on public.cardio_logs for insert
  with check (exists (
    select 1 from public.coach_clients cc
    where cc.id = coach_client_id and (cc.coach_id = auth.uid() or cc.client_id = auth.uid())
  ));
create policy "relationship_delete_cardio_logs" on public.cardio_logs for delete
  using (exists (
    select 1 from public.coach_clients cc
    where cc.id = coach_client_id and (cc.coach_id = auth.uid() or cc.client_id = auth.uid())
  ));

create policy "relationship_read_metrics" on public.body_metrics for select
  using (exists (
    select 1 from public.coach_clients cc
    where cc.id = coach_client_id and (cc.coach_id = auth.uid() or cc.client_id = auth.uid())
  ));
create policy "relationship_add_metrics" on public.body_metrics for insert
  with check (exists (
    select 1 from public.coach_clients cc
    where cc.id = coach_client_id and (cc.coach_id = auth.uid() or cc.client_id = auth.uid())
  ));
create policy "relationship_update_metrics" on public.body_metrics for update
  using (exists (
    select 1 from public.coach_clients cc
    where cc.id = coach_client_id and (cc.coach_id = auth.uid() or cc.client_id = auth.uid())
  ))
  with check (exists (
    select 1 from public.coach_clients cc
    where cc.id = coach_client_id and (cc.coach_id = auth.uid() or cc.client_id = auth.uid())
  ));

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, role, full_name)
  -- Nunca confiar en el rol enviado por el navegador durante el registro.
  -- Un administrador promoverá las cuentas verificadas a coach.
  values (new.id, 'client', coalesce(new.raw_user_meta_data->>'full_name', ''));
  return new;
end;
$$;

create trigger on_auth_user_created after insert on auth.users
for each row execute procedure public.handle_new_user();
