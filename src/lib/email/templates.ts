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
