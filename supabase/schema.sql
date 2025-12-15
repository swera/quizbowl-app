create extension if not exists pgcrypto;

-- PROFILES
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text,
  email text,
  created_at timestamptz not null default now()
);
alter table public.profiles enable row level security;
create policy "profiles read own" on public.profiles for select using (auth.uid() = id);
create policy "profiles update own" on public.profiles for update using (auth.uid() = id);

-- NOTIFICATION PREFS
create table if not exists public.notification_prefs (
  user_id uuid primary key references auth.users(id) on delete cascade,
  email_enabled boolean not null default true,
  daily_reminders boolean not null default true,
  weekly_reminders boolean not null default true,
  updated_at timestamptz not null default now()
);
alter table public.notification_prefs enable row level security;
create policy "notif prefs read own" on public.notification_prefs for select using (auth.uid() = user_id);
create policy "notif prefs insert own" on public.notification_prefs for insert with check (auth.uid() = user_id);
create policy "notif prefs update own" on public.notification_prefs for update using (auth.uid() = user_id);

-- CLASSROOMS
create table if not exists public.classrooms (
  id uuid primary key default gen_random_uuid(),
  created_by uuid not null references auth.users(id) on delete cascade,
  name text not null,
  join_code text not null unique,
  created_at timestamptz not null default now()
);
alter table public.classrooms enable row level security;

create table if not exists public.classroom_members (
  classroom_id uuid references public.classrooms(id) on delete cascade,
  user_id uuid references auth.users(id) on delete cascade,
  role text not null default 'student' check (role in ('teacher','student')),
  status text not null default 'approved' check (status in ('pending','approved')),
  joined_at timestamptz not null default now(),
  primary key (classroom_id, user_id)
);
alter table public.classroom_members enable row level security;

create or replace function public.is_class_teacher(cid uuid)
returns boolean language sql stable as $$
  select exists (
    select 1 from public.classroom_members m
    where m.classroom_id = cid and m.user_id = auth.uid() and m.role = 'teacher'
  );
$$;

create policy "classrooms: members read" on public.classrooms
for select using (
  exists (select 1 from public.classroom_members m
          where m.classroom_id = classrooms.id and m.user_id = auth.uid())
);

create policy "members: members read" on public.classroom_members
for select using (
  exists (select 1 from public.classroom_members m
          where m.classroom_id = classroom_members.classroom_id and m.user_id = auth.uid())
);

create policy "classrooms: creator insert" on public.classrooms
for insert with check (created_by = auth.uid());

-- ASSIGNMENTS + COMPLETIONS
create table if not exists public.classroom_assignments (
  id uuid primary key default gen_random_uuid(),
  classroom_id uuid not null references public.classrooms(id) on delete cascade,
  title text not null,
  subject text not null,
  cadence text not null check (cadence in ('daily','weekly')),
  due_hour int not null default 18 check (due_hour between 0 and 23),
  active boolean not null default true,
  created_at timestamptz not null default now()
);
alter table public.classroom_assignments enable row level security;

create policy "assignments read members" on public.classroom_assignments
for select using (
  exists (select 1 from public.classroom_members m
          where m.classroom_id = classroom_assignments.classroom_id
            and m.user_id = auth.uid()
            and m.status = 'approved')
);

create policy "assignments teacher manage" on public.classroom_assignments
for all using (public.is_class_teacher(classroom_id));

create table if not exists public.assignment_completions (
  assignment_id uuid references public.classroom_assignments(id) on delete cascade,
  user_id uuid references auth.users(id) on delete cascade,
  period_start date not null,
  completed_at timestamptz not null default now(),
  primary key (assignment_id, user_id, period_start)
);
alter table public.assignment_completions enable row level security;

create policy "assignment completions own" on public.assignment_completions
for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
