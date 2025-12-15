# QuizBowl App (Next.js + Supabase + Resend)

## Local setup
1) `npm install`
2) Copy `.env.example` -> `.env.local` and fill values
3) Create Supabase project and run `supabase/schema.sql`
4) `npm run dev`

## Cron reminders
POST `/api/cron/reminders` with header:
`Authorization: Bearer <CRON_SECRET>`
