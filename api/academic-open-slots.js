import { createClient } from "@supabase/supabase-js";
import { env } from "node:process";

export default async function handler(req, res) {
  if (req.method !== "GET") return res.status(405).json({ error: "Method not allowed" });

  try {
    const url = env.VITE_SUPABASE_URL?.trim();
    const key = env.VITE_SUPABASE_ANON_KEY?.trim();
    if (!url || !key) throw new Error("Supabase public variables are missing");

    const client = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });
    let request = client
      .schema("academic")
      .from("v_open_slots")
      .select("facility_code, facility_name, reservation_date, reservation_time, is_available")
      .eq("is_available", true)
      .order("reservation_date")
      .order("reservation_time")
      .limit(300);

    if (req.query?.facility) request = request.eq("facility_code", String(req.query.facility));
    if (req.query?.date) request = request.eq("reservation_date", String(req.query.date));

    const { data, error } = await request;
    if (error) return res.status(503).json({ error: error.message });
    return res.status(200).json({ slots: data });
  } catch {
    return res.status(503).json({ error: "Boş saatler alınamadı" });
  }
}
