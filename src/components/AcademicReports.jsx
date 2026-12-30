import { useCallback, useEffect, useState } from "react";
import { supabase } from "../supabase";

const VIEW_CONFIG = [
  { key: "overview", label: "Rezervasyon Özeti", view: "v_reservation_overview", columns: ["facility_name", "full_name", "masked_phone", "reservation_date", "reservation_time", "person_count", "status"] },
  { key: "daily", label: "Günlük Tesis Özeti", view: "v_daily_facility_summary", columns: ["reservation_date", "facility_code", "reservation_count", "total_people", "expected_revenue"] },
  { key: "revenue", label: "Tesis Gelirleri", view: "v_revenue_by_facility", columns: ["facility_code", "reservation_count", "paid_revenue", "refunded_amount"] },
  { key: "customers", label: "Müşteri Kullanımı", view: "v_customer_usage", columns: ["full_name", "masked_phone", "reservation_count", "total_people", "last_reservation_date"] },
];

const LABELS = {
  facility_name: "Tesis",
  facility_code: "Kod",
  full_name: "Ad Soyad",
  masked_phone: "Telefon",
  reservation_date: "Tarih",
  reservation_time: "Saat",
  person_count: "Kişi",
  status: "Durum",
  reservation_count: "Rezervasyon",
  total_people: "Toplam kişi",
  expected_revenue: "Beklenen gelir",
  paid_revenue: "Ödenen",
  refunded_amount: "İade",
  last_reservation_date: "Son rezervasyon",
};

function formatValue(key, value) {
  if (value === null || value === undefined || value === "") return "-";
  if (["expected_revenue", "paid_revenue", "refunded_amount"].includes(key)) {
    return `${Number(value).toLocaleString("tr-TR", { minimumFractionDigits: 2 })} TL`;
  }
  return String(value).slice(0, 16);
}

function ReportTable({ config, rows }) {
  return (
    <div style={{ overflowX: "auto", marginTop: 10 }}>
      <table style={{ width: "100%", borderCollapse: "collapse", fontSize: 13 }}>
        <thead>
          <tr>
            {config.columns.map((column) => (
              <th key={column} style={{ textAlign: "left", padding: 8, borderBottom: "2px solid #cbd5e1", whiteSpace: "nowrap" }}>
                {LABELS[column] || column}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {rows.length === 0 ? (
            <tr><td colSpan={config.columns.length} style={{ padding: 12 }}>Kayıt bulunamadı.</td></tr>
          ) : rows.slice(0, 20).map((row, index) => (
            <tr key={row.reservation_id || row.customer_id || `${config.key}-${index}`}>
              {config.columns.map((column) => (
                <td key={column} style={{ padding: 8, borderBottom: "1px solid #e2e8f0", whiteSpace: "nowrap" }}>
                  {formatValue(column, row[column])}
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
      {rows.length > 20 && <small>İlk 20 kayıt gösteriliyor. Tam liste API üzerinden alınabilir.</small>}
    </div>
  );
}

export default function AcademicReports() {
  const [reports, setReports] = useState({});
  const [loading, setLoading] = useState(false);
  const [syncing, setSyncing] = useState(false);
  const [error, setError] = useState("");

  const loadReports = useCallback(async () => {
    setLoading(true);
    setError("");

    const academic = supabase.schema("academic");
    const results = await Promise.all(
      VIEW_CONFIG.map(async (config) => {
        const { data, error: queryError } = await academic
          .from(config.view)
          .select("*")
          .limit(100);

        return { config, data: data || [], error: queryError };
      })
    );

    const failed = results.find((result) => result.error);
    if (failed) {
      setError(`Raporlar yüklenemedi: ${failed.error.message}`);
    } else {
      setReports(Object.fromEntries(results.map((result) => [result.config.key, result.data])));
    }

    setLoading(false);
  }, []);

  useEffect(() => {
    loadReports();
  }, [loadReports]);

  async function syncAcademicData() {
    setSyncing(true);
    setError("");

    const { error: syncError } = await supabase
      .schema("academic")
      .rpc("fn_sync_from_public_reservations");

    if (syncError) {
      setError(`Senkronizasyon başarısız: ${syncError.message}`);
    } else {
      await loadReports();
      alert("VTYS verileri güncellendi.");
    }

    setSyncing(false);
  }

  return (
    <section style={{ marginTop: 30, padding: 16, border: "1px solid #bfdbfe", borderRadius: 12, background: "#eff6ff" }}>
      <div style={{ display: "flex", justifyContent: "space-between", gap: 12, alignItems: "center", flexWrap: "wrap" }}>
        <div>
          <h3 style={{ margin: 0, color: "#0b2f6b" }}>VTYS Akademik Raporları</h3>
          <p style={{ margin: "6px 0 0", color: "#475569" }}>
            Normalleştirilmiş akademik şemadaki view sonuçları.
          </p>
        </div>
        <div style={{ display: "flex", gap: 8 }}>
          <button onClick={loadReports} disabled={loading}>{loading ? "Yükleniyor…" : "Yenile"}</button>
          <button onClick={syncAcademicData} disabled={syncing} style={{ background: "#0b2f6b", color: "white" }}>
            {syncing ? "Senkronize ediliyor…" : "Public veriyi senkronize et"}
          </button>
        </div>
      </div>

      {error && <p role="alert" style={{ color: "#991b1b", fontWeight: 700 }}>{error}</p>}

      {VIEW_CONFIG.map((config) => (
        <details key={config.key} open={config.key === "overview"} style={{ marginTop: 16, background: "white", padding: 12, borderRadius: 8 }}>
          <summary style={{ cursor: "pointer", fontWeight: 700 }}>{config.label} ({reports[config.key]?.length || 0})</summary>
          <ReportTable config={config} rows={reports[config.key] || []} />
        </details>
      ))}
    </section>
  );
}
