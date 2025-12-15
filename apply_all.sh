#!/usr/bin/env bash
set -euo pipefail

# -----------------------------
# Helper: write file safely
# -----------------------------
write_file () {
  local path="$1"
  shift
  mkdir -p "$(dirname "$path")"
  cat > "$path" <<'EOF'
'"$@"'
EOF
}

# -----------------------------
# .gitignore
# -----------------------------
cat > .gitignore <<'EOF'
# dependencies
node_modules

# next
.next
out

# env
.env.local
.env.*.local

# logs
npm-debug.log*
yarn-debug.log*
yarn-error.log*

# OS
.DS_Store
EOF

# -----------------------------
# .env.example
# -----------------------------
cat > .env.example <<'EOF'
NEXT_PUBLIC_SITE_URL=http://localhost:3000

NEXT_PUBLIC_SUPABASE_URL=
NEXT_PUBLIC_SUPABASE_ANON_KEY=
SUPABASE_SERVICE_ROLE_KEY=

RESEND_API_KEY=
EMAIL_FROM="Quiz App <no-reply@yourdomain.com>"

CRON_SECRET=
EOF

# -----------------------------
# vercel.json (optional cron)
# -----------------------------
cat > vercel.json <<'EOF'
{
  "crons": [
    { "path": "/api/cron/reminders", "schedule": "0 * * * *" }
  ]
}
EOF

# -----------------------------
# Supabase helpers
# -----------------------------
mkdir -p src/lib/supabase src/lib/email src/lib/db supabase

cat > src/lib/supabase/client.ts <<'EOF'
import { createBrowserClient } from "@supabase/ssr";

export function supabaseBrowser() {
  return createBrowserClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL!,
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!
  );
}
EOF

cat > src/lib/supabase/server.ts <<'EOF'
import { cookies } from "next/headers";
import { createServerClient } from "@supabase/ssr";

export function supabaseServer() {
  const cookieStore = cookies();

  return createServerClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL!,
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!,
    {
      cookies: {
        getAll: () => cookieStore.getAll(),
        setAll: (all) => {
          all.forEach(({ name, value, options }) => cookieStore.set(name, value, options));
        },
      },
    }
  );
}
EOF

cat > src/lib/supabase/admin.ts <<'EOF'
import { createClient } from "@supabase/supabase-js";

export const supabaseAdmin = createClient(
  process.env.NEXT_PUBLIC_SUPABASE_URL!,
  process.env.SUPABASE_SERVICE_ROLE_KEY!,
  { auth: { persistSession: false } }
);
EOF

# -----------------------------
# Time helpers
# -----------------------------
cat > src/lib/time.ts <<'EOF'
export function startOfDay(d = new Date()) {
  const x = new Date(d);
  x.setHours(0, 0, 0, 0);
  return x.toISOString().slice(0, 10); // YYYY-MM-DD
}

export function startOfWeek(d = new Date()) {
  const x = new Date(d);
  const day = x.getDay(); // 0=Sun
  const diff = x.getDate() - day + (day === 0 ? -6 : 1); // Monday
  x.setDate(diff);
  x.setHours(0, 0, 0, 0);
  return x.toISOString().slice(0, 10);
}
EOF

# -----------------------------
# Email template
# -----------------------------
cat > src/lib/email/templates.ts <<'EOF'
export function assignmentReminderEmail(params: {
  studentName: string;
  classroomName: string;
  title: string;
  subject: string;
  cadence: "daily" | "weekly";
  dueHour: number;
  link: string;
}) {
  const when =
    params.cadence === "daily"
      ? `today by ${params.dueHour}:00`
      : `this week by ${params.dueHour}:00`;

  return {
    subject: `Quiz reminder: ${params.title}`,
    html: `
      <div style="font-family: Arial, sans-serif; line-height: 1.5">
        <h2>Hi ${params.studentName},</h2>
        <p>
          You have a <strong>${params.cadence}</strong> quiz assignment for <strong>${params.classroomName}</strong>.
        </p>
        <ul>
          <li><strong>Assignment:</strong> ${params.title}</li>
          <li><strong>Subject:</strong> ${params.subject}</li>
          <li><strong>Due:</strong> ${when}</li>
        </ul>
        <p>
          <a href="${params.link}" style="display:inline-block;padding:10px 16px;background:#0f172a;color:#fff;border-radius:6px;text-decoration:none">
            Start quiz
          </a>
        </p>
        <p style="color:#64748b;font-size:12px">If you already completed this, you’re all set 👍</p>
      </div>
    `,
  };
}
EOF

# -----------------------------
# Cron reminder route
# -----------------------------
mkdir -p src/app/api/cron/reminders
cat > src/app/api/cron/reminders/route.ts <<'EOF'
import { NextResponse } from "next/server";
import { Resend } from "resend";
import { supabaseAdmin } from "@/lib/supabase/admin";
import { assignmentReminderEmail } from "@/lib/email/templates";
import { startOfDay, startOfWeek } from "@/lib/time";

const resend = new Resend(process.env.RESEND_API_KEY!);

export async function POST(req: Request) {
  const auth = req.headers.get("authorization");
  if (auth !== `Bearer ${process.env.CRON_SECRET}`) {
    return NextResponse.json({ error: "Unauthorized" }, { status: 401 });
  }

  const now = new Date();
  const hour = now.getHours();

  const { data: assignments, error: aErr } = await supabaseAdmin
    .from("classroom_assignments")
    .select("id,title,classroom_id,subject,cadence,due_hour,active,classrooms(name)")
    .eq("active", true);

  if (aErr) return NextResponse.json({ error: aErr.message }, { status: 400 });

  let sent = 0;

  for (const a of assignments ?? []) {
    if (hour < a.due_hour) continue;

    const periodStart = a.cadence === "daily" ? startOfDay(now) : startOfWeek(now);

    const { data: members } = await supabaseAdmin
      .from("classroom_members")
      .select("user_id")
      .eq("classroom_id", a.classroom_id)
      .eq("status", "approved")
      .eq("role", "student");

    for (const m of members ?? []) {
      const { count } = await supabaseAdmin
        .from("assignment_completions")
        .select("*", { count: "exact", head: true })
        .eq("assignment_id", a.id)
        .eq("user_id", m.user_id)
        .eq("period_start", periodStart);

      if ((count ?? 0) > 0) continue;

      const { data: prefs } = await supabaseAdmin
        .from("notification_prefs")
        .select("email_enabled,daily_reminders,weekly_reminders")
        .eq("user_id", m.user_id)
        .maybeSingle();

      if (prefs && !prefs.email_enabled) continue;
      if (a.cadence === "daily" && prefs && !prefs.daily_reminders) continue;
      if (a.cadence === "weekly" && prefs && !prefs.weekly_reminders) continue;

      const { data: profile } = await supabaseAdmin
        .from("profiles")
        .select("full_name,email")
        .eq("id", m.user_id)
        .single();

      if (!profile?.email) continue;

      const classroomName = (a as any).classrooms?.name ?? "Classroom";

      const email = assignmentReminderEmail({
        studentName: profile.full_name || "Student",
        classroomName,
        title: a.title,
        subject: a.subject,
        cadence: a.cadence,
        dueHour: a.due_hour,
        link: `${process.env.NEXT_PUBLIC_SITE_URL}/classrooms/${a.classroom_id}/quiz?assignment=${a.id}`,
      });

      await resend.emails.send({
        from: process.env.EMAIL_FROM!,
        to: profile.email,
        subject: email.subject,
        html: email.html,
      });

      sent++;
    }
  }

  return NextResponse.json({ ok: true, sent });
}
EOF

# -----------------------------
# Minimal README
# -----------------------------
cat > README.md <<'EOF'
# QuizBowl App (Next.js + Supabase + Resend)

## Local setup
1) `npm install`
2) Copy `.env.example` -> `.env.local` and fill values
3) Create Supabase project and run `supabase/schema.sql`
4) `npm run dev`

## Cron reminders
POST `/api/cron/reminders` with header:
`Authorization: Bearer <CRON_SECRET>`
EOF

# -----------------------------
# Supabase schema (starter: core tables for reminders/classrooms)
# -----------------------------
cat > supabase/schema.sql <<'EOF'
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
EOF

echo "✅ Applied: helpers, reminders cron, schema.sql, env example, gitignore, readme."
