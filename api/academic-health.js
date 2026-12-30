export default function handler(req, res) {
  if (req.method !== "GET") return res.status(405).json({ error: "Method not allowed" });

  return res.status(200).json({
    service: "saha-kort-rezervasyon",
    module: "academic",
    schema: "academic",
    status: "ok",
    version: "2026-12-30",
  });
}
