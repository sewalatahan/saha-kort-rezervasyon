import { createClient } from "@supabase/supabase-js";
import { env } from "node:process";

export default async function handler(req, res) {
  if (req.method !== "POST") return res.status(405).json({ error: "Method not allowed" });

  try {
    const token = req.headers.authorization?.match(/^Bearer\s+(.+)$/i)?.[1];
    if (!token) return res.status(401).json({ error: "JWT gerekli" });

    const url = env.VITE_SUPABASE_URL?.trim();
    const anonKey = env.VITE_SUPABASE_ANON_KEY?.trim();
    if (!url || !anonKey) throw new Error("Supabase public variables are missing");

    const verifier = createClient(url, anonKey, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data: authData, error: authError } = await verifier.auth.getUser(token);
    const role = authData.user?.app_metadata?.role;
    if (authError || !authData.user || role !== "full") {
      return res.status(403).json({ error: "Yalnızca full yönetici çalıştırabilir" });
    }

    const userClient = createClient(url, anonKey, {
      auth: { persistSession: false, autoRefreshToken: false },
      global: { headers: { Authorization: `Bearer ${token}` } },
    });
    const { data, error } = await userClient
      .schema("academic")
      .rpc("fn_sync_from_public_reservations");

    if (error) return res.status(503).json({ error: error.message });
    return res.status(200).json(data || { success: true });
  } catch {
    return res.status(503).json({ error: "Senkronizasyon çalıştırılamadı" });
  }
}
