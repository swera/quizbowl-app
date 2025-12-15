"use client";

import { useState } from "react";
import { supabaseBrowser } from "@/lib/supabase/client";

export default function LoginPage() {
  const sb = supabaseBrowser();
  const [email, setEmail] = useState("");
  const [msg, setMsg] = useState("");

  async function login() {
    const { error } = await sb.auth.signInWithOtp({
      email,
      options: { emailRedirectTo: `${process.env.NEXT_PUBLIC_SITE_URL}/auth/callback?next=/dashboard`, },
    });
    if (error) setMsg(error.message);
    else setMsg("Check your email for the login link.");
  }

  return (
    <div className="max-w-md">
      <h1 className="text-3xl font-semibold mb-4">Login</h1>
      <input
        className="border px-3 py-2 w-full mb-3"
        placeholder="you@email.com"
        value={email}
        onChange={(e) => setEmail(e.target.value)}
      />
      <button onClick={login} className="bg-black text-white px-4 py-2 rounded">
        Send Magic Link
      </button>
      {msg && <p className="mt-3 text-sm">{msg}</p>}
    </div>
  );
}

