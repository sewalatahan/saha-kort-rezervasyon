# Saha–Kort Rezervasyon Sistemi — Veritabanı Projesi

Bu proje, mevcut saha/kort rezervasyon uygulamasının PostgreSQL ve Supabase tabanlı akademik proje katmanıdır. SOA projesinden bağımsızdır.

## Kullanılan teknoloji

- PostgreSQL / Supabase
- React + Vite
- Vercel
- GitHub

## Çalıştırma

1. Supabase Dashboard > SQL Editor ekranını açın.
2. `supabase/migrations/20261228000000_academic_project_layer.sql` dosyasının tamamını çalıştırın.
3. Ardından `supabase/migrations/20261228000001_safe_academic_sync.sql` dosyasını çalıştırın.
4. `supabase/migrations/20261230000000_finalize_academic_project.sql` dosyasını çalıştırın.
5. Yönetici rolü olan oturumla aşağıdaki senkronizasyon prosedürünü çalıştırın:

```sql
CALL academic.sp_sync_from_public_reservations();
```

5. Sonuçları kontrol edin:

```sql
SELECT * FROM academic.v_reservation_overview;
SELECT * FROM academic.v_daily_facility_summary;
SELECT * FROM academic.v_revenue_by_facility;
SELECT * FROM academic.v_customer_usage;
SELECT * FROM academic.v_open_slots;
```

## İster karşılığı

| İster | Projedeki karşılığı |
| --- | --- |
| En az 6 varlık | facilities, customers, reservations, closed_slots, reservation_payments, reservation_documents, reservation_status_history, admin_accounts |
| Normalizasyon | Tesis, müşteri, rezervasyon, ödeme, belge ve durum geçmişi ayrı varlıklardır |
| Veri bütünlüğü | PK, FK, UNIQUE, NOT NULL, CHECK ve ON DELETE CASCADE kullanıldı |
| En az 5 constraint | Telefon uzunluğu, kişi sayısı, fiyat, durum, kategori, saat aralığı ve benzersiz rezervasyon kısıtları |
| Sorgu performansı | Tarih/tesis, müşteri/tarih, durum, kapalı saat ve ödeme indeksleri |
| 2 stored procedure | `sp_sync_from_public_reservations`, `sp_approve_reservation` |
| 5 view | `v_reservation_overview`, `v_daily_facility_summary`, `v_revenue_by_facility`, `v_customer_usage`, `v_open_slots` |
| 2 kullanıcı tanımlı fonksiyon | `fn_reservation_total`, `fn_facility_occupancy` |
| Maskeleme | `fn_mask_phone` telefon numarasını görünür olmayan biçimde döndürür |
| Yetkilendirme | Hassas tablolar RLS ile korunur; yönetici işlemleri tam rol kontrolüyle yapılır |
| Ön yüz | Mevcut React rezervasyon arayüzü ve canlı Vercel uygulaması |

## Sunumda gösterilecekler

- ER diyagramı
- Supabase tabloları ve ilişkileri
- Bir rezervasyon oluşturma ekranı
- Aynı saatin ikinci kez alınmasını engelleme
- Kapalı saat ve minimum kişi kontrolleri
- Yönetici paneli
- View sonuçlarından en az iki ekran görüntüsü
- Stored procedure ve function örnek çağrıları
- GitHub ve canlı uygulama bağlantıları


## Son teslim dokümanı

İster matrisi, API uçları, NoSQL koleksiyonları ve yedekleme/geri yükleme komutları için [`VTYS_TESLIM_KONTROL.md`](./VTYS_TESLIM_KONTROL.md) dosyasına bakın.
