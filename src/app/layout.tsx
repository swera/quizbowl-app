import "./globals.css";

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <body className="min-h-screen bg-white text-slate-900">
        <div className="max-w-6xl mx-auto px-6 py-6">
          <nav className="flex justify-between mb-8">
            <a href="/" className="font-semibold">QuizBowl</a>
            <div className="flex gap-4 text-sm">
              <a href="/questions">Quiz</a>
              <a href="/dashboard">Dashboard</a>
              <a href="/classrooms">Classrooms</a>
              <a href="/history">History</a>
              <a href="/parent">Parent</a>
              <a href="/login">Login</a>
              <a href="/logout">Logout</a>
            </div>
          </nav>
          {children}
        </div>
      </body>
    </html>
  );
}

