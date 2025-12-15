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
