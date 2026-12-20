# React + Vite

## Supabase / Vercel yapılandırması

Vercel proje ayarlarında, ilgili deployment ortamı (Production veya Preview) için:

- `VITE_SUPABASE_URL`: Supabase projesinin Project URL değeri.
- `VITE_SUPABASE_ANON_KEY`: Aynı projenin `anon` veya publishable API anahtarı.

Değerleri başında/sonunda boşluk, tırnak veya `Bearer ` öneki olmadan girin.
`secret` ve `service_role` anahtarlarını kullanmayın. Gerçek değerleri kaynak
koda eklemeyin. `Invalid API key` durumunda URL ve anahtarın aynı Supabase
projesine ait olduğunu ve anahtarın hâlâ geçerli olduğunu kontrol edin.
Vite bu değerleri build sırasında yerleştirdiği için değişiklikten sonra
Vercel'de yeni deployment (Redeploy) oluşturun.

Güvenlik hesabının RPC yanıtında `phone` eksikse
`supabase/migrations/20261007000000_security_reservation_phone.sql` migration'ını
Supabase veritabanında uygulayın. Bu migration mevcut güvenlik hesabı ve rol
kontrolünü korur, yanıta telefon alanını ekler.

Kaynaklar: [Vite ortam değişkenleri](https://vite.dev/guide/env-and-mode),
[Supabase API anahtarları](https://supabase.com/docs/guides/api-keys).

This template provides a minimal setup to get React working in Vite with HMR and some ESLint rules.

Currently, two official plugins are available:

- [@vitejs/plugin-react](https://github.com/vitejs/vite-plugin-react/blob/main/packages/plugin-react) uses [Oxc](https://oxc.rs)
- [@vitejs/plugin-react-swc](https://github.com/vitejs/vite-plugin-react/blob/main/packages/plugin-react-swc) uses [SWC](https://swc.rs/)

## React Compiler

The React Compiler is not enabled on this template because of its impact on dev & build performances. To add it, see [this documentation](https://react.dev/learn/react-compiler/installation).

## Expanding the ESLint configuration

If you are developing a production application, we recommend using TypeScript with type-aware lint rules enabled. Check out the [TS template](https://github.com/vitejs/vite/tree/main/packages/create-vite/template-react-ts) for information on how to integrate TypeScript and [`typescript-eslint`](https://typescript-eslint.io) in your project.

## Aynı saate çift rezervasyon düzeltmesi

`supabase/migrations/20261010000000_prevent_duplicate_reservations.sql` dosyasını
Supabase SQL Editor üzerinden çalıştırın (önceki migration'lar uygulanmış olmalı).
Saat kontrolü `21:00` ve `21:00:00` değerlerini aynı saat olarak karşılaştırır.
Ayrı, erişimi kısıtlı bir saat tablosunun birincil anahtarı ve rezervasyon
trigger'ları eşzamanlı kayıtların aynı tesis/tarih/saati almasını engeller.
Mevcut çift kayıtlar silinmez; son kayıt kaldırılana kadar saat dolu kalır.
Arayüz değişikliği için yeni deployment gerekir.

Mevcut çakışmaları yalnızca yetkili SQL Editor'de incelemek için:

```sql
SELECT court_id, reservation_date::date AS reservation_date,
       reservation_time::time AS reservation_time, count(*) AS reservation_count
FROM public.reservations
GROUP BY court_id, reservation_date::date, reservation_time::time
HAVING count(*) > 1;
```

Hangi rezervasyonun korunacağı kontrol edilerek yönetici panelinden çözülmelidir.

## Rezervasyon belgeleri

`20261215000004_reservation_documents.sql` dosyası önceki rezervasyon
migrasyonlarından sonra uygulanır. Eski arayüzün doğrudan yükleme yöntemi bu
migrasyondan sonra çalışmaz. Arayüz, API ve veritabanı geçişini birlikte planlayın.
Açık eski sayfaların yenilenmesi gerekir.

- Vercel'de yalnızca sunucu ortamına `SUPABASE_SERVICE_ROLE_KEY` ve rastgele
  oluşturulmuş `CRON_SECRET` tanımlayın. Bu iki gizli değere `VITE_` öneki
  eklemeyin. Sunucu anahtarı `VITE_SUPABASE_URL` ile aynı projeye ait olmalı.
- Başarısız başvurular için `/api/cleanup-receipts` yalnızca veritabanının
  silinebilir olarak işaretlediği yeni dosyaları Storage API ile siler.
  Vercel zamanlaması her gün 01.15 UTC'de bir saatten eski bekleyen
  kayıtların en eskilerinden en fazla 100 tanesini işler. Eski belgeler taranmaz.
  Kuyruk büyürse çalışma sıklığını veya parti sayısını gözden geçirin.
- `npm run dev` yalnızca Vite arayüzünü başlatır. Temizleme API'sini de
  sınamak için izole test projesinde Vercel Functions çalıştırın. Rezervasyonu
  kabul edilen belgenin açıldığını ve reddedilen belgenin silindiğini doğrulayın.
- Yerel birim testleri için `node --test tests/*.test.js` çalıştırın.
