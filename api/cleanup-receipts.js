import { createClient } from "@supabase/supabase-js";
import { env } from "node:process";

export async function cleanDocuments(client, path) {
  const { data, error } = await client.rpc("claim_unused_documents", { p_path: path });
  if (error) throw error;
  const paths = data.map(row => row.document_path);
  if (!paths.length) return;
  const removed = await client.storage.from("dekontlar").remove(paths);
  if (removed.error) throw removed.error;
  const finished = await client.from("pending_reservation_documents")
    .delete().eq("deleting", true).in("path", paths);
  if (finished.error) throw finished.error;
}

export default async function handler(req, res) {
  let path = null;
  if (req.method === "GET") {
    if (!env.CRON_SECRET || req.headers.authorization !== `Bearer ${env.CRON_SECRET}`) {
      return res.status(401).end();
    }
  } else if (req.method === "POST") {
    path = req.body?.path;
    if (typeof path !== "string" || !/^\d{4}-\d\d-\d\d\/[a-f0-9-]{36}\.[a-z0-9]{1,10}$/.test(path)) {
      return res.status(400).end();
    }
  } else {
    return res.status(405).end();
  }
  try {
    const client = createClient(env.VITE_SUPABASE_URL.trim(), env.SUPABASE_SERVICE_ROLE_KEY.trim(), {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    await cleanDocuments(client, path);
    return res.status(204).end();
  } catch {
    return res.status(503).end();
  }
}
