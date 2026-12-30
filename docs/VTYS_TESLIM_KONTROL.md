# VTYS teslim kontrol listesi

Bu dal, Saha–Kort Rezervasyon uygulamasının akademik VTYS teslim katmanıdır.

## Çalıştırma sırası

Supabase SQL Editor'de aşağıdaki dosyalar sırayla çalıştırılır:

1. `supabase/migrations/20261228000000_academic_project_layer.sql`
2. `supabase/migrations/20261228000001_safe_academic_sync.sql`
3. `supabase/migrations/20261230000000_finalize_academic_project.sql`

İlk kurulumdan sonra full yönetici oturumuyla:

```sql
CALL academic.sp_sync_from_public_reservations();
```

Web arayüzünden aynı işlem, yeni eklenen **VTYS Akademik Raporları > Public veriyi senkronize et** düğmesiyle de yapılabilir.

## İster matrisi

| İster | Gerçekleştirilen karşılık |
| --- | --- |
| 6+ varlık | `facilities`, `customers`, `reservations`, `closed_slots`, `reservation_payments`, `reservation_documents`, `reservation_status_history`, `admin_accounts` |
| Normalizasyon | Müşteri, tesis, rezervasyon, ödeme, belge ve durum geçmişi ayrı tablolardadır |
| Veri bütünlüğü | PK, FK, UNIQUE, NOT NULL, CHECK, indeks ve `ON DELETE CASCADE` |
| Stored procedure | `sp_sync_from_public_reservations`, `sp_approve_reservation` |
| Stored function | Telefon maskeleme, rezervasyon toplamı, doluluk ve REST senkronizasyon fonksiyonu |
| Trigger | Rezervasyon tutarını otomatik hesaplayan ve durum geçmişi oluşturan iki trigger |
| View | Rezervasyon, günlük özet, gelir, müşteri kullanımı ve boş saat view'ları |
| JWT | Supabase Auth JWT; full/readonly rolü `app_metadata.role` üzerinden kontrol edilir |
| REST API | `/api/academic-health`, `/api/academic-facilities`, `/api/academic-open-slots`; yönetici senkronizasyonu için `POST /api/academic-sync` |
| Ön yüz | Yönetici panelinde VTYS Akademik Raporları bileşeni |
| NoSQL tasarımı | Firestore koleksiyon sözleşmeleri aşağıdaki bölümde tanımlıdır |
| Yedekleme/geri yükleme | `pg_dump` ve `psql` komutları aşağıdaki bölümde tanımlıdır |

## NoSQL koleksiyonları

NoSQL bölümü, ilişkisel rezervasyon kayıtlarını tekrar etmek yerine olay ve yapılandırma verilerini belge tabanlı tutar.

### `reservation_events`

```json
{
  "reservationId": "uuid",
  "eventType": "approved",
  "facilityCode": "tenis",
  "reservationDate": "2026-12-30",
  "actor": "sevval.atahan@saha-kort.local",
  "createdAt": "serverTimestamp"
}
```

### `facility_settings`

```json
{
  "facilityCode": "salon",
  "openingHours": { "start": "08:00", "end": "22:00" },
  "minimumPersonCount": 6,
  "weeklyLimit": 2,
  "active": true,
  "updatedAt": "serverTimestamp"
}
```

Bu koleksiyonlar raporlama için gerekli ilişkisel tabloların yerine geçmez; yüksek değişkenlik gösteren olay ve ayar belgelerini ayrı tutar.

## Yedekleme ve geri yükleme

```bash
# Yedek
pg_dump "$DATABASE_URL" \
  --schema=academic \
  --format=custom \
  --file=academic-backup.dump

# Geri yükleme
pg_restore "$DATABASE_URL" \
  --clean --if-exists \
  --schema=academic \
  academic-backup.dump
```

Canlı veritabanında `--clean` kullanmadan önce mevcut yedeğin doğrulanması gerekir.

## Sunumda gösterilecek ekranlar

1. Tesis seçimi ve rezervasyon formu
2. Aynı saatin ikinci kez alınmasının engellenmesi
3. Yönetici paneli ve kapalı saat
4. VTYS Akademik Raporları ekranı
5. Supabase SQL Editor'de trigger/procedure çağrısı
6. API sağlık kontrolü ve boş saat endpoint'i
