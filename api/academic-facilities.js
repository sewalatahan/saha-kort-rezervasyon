import { createClient } from "@supabase/supabase-js";
import { env } from "node:process";

export default async function handler(req, res) {
  if (req.method !== "GET") return res.status(405).json({ error: "Method not allowed" });

  try {
    const url = env.VITE_SUPABASE_URL?.trim();
    const key = env.VITE_SUPABASE_ANON_KEY?.trim();
    if (!url || !key) throw new Error("Supabase public variables are missing");

    const client = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data, error } = await client
      .schema("academic")
      .from("facilities")
      .select("facility_code, facility_name, facility_type, capacity_min, capacity_max, is_active")
      .eq("is_active", true)
      .order("facility_code");

    if (error) return res.status(503).json({ error: error.message });
    return res.status(200).json({ facilities: data });
  } catch {
    return res.status(503).json({ error: "Tesis bilgileri alınamadı" });
  }
}
