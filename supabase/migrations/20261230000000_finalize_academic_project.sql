BEGIN;

-- Akademik katmanın eksik kalan otomasyonlarını tamamlar.
-- Bu dosya ana şemayı silmez; mevcut veriler korunur.

ALTER TABLE academic.customers
  ADD COLUMN IF NOT EXISTS updated_at timestamptz NOT NULL DEFAULT now();

ALTER TABLE academic.reservations
  ADD COLUMN IF NOT EXISTS receipt_path text,
  ADD COLUMN IF NOT EXISTS arrived_at timestamptz,
  ADD COLUMN IF NOT EXISTS approved_at timestamptz;

CREATE OR REPLACE FUNCTION academic.trg_reservation_set_total()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.total_amount := round(
    greatest(coalesce(NEW.person_count, 0), 0) * greatest(coalesce(NEW.unit_price, 0), 0),
    2
  );
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS academic_reservation_set_total ON academic.reservations;
CREATE TRIGGER academic_reservation_set_total
BEFORE INSERT OR UPDATE OF person_count, unit_price
ON academic.reservations
FOR EACH ROW
EXECUTE FUNCTION academic.trg_reservation_set_total();

CREATE OR REPLACE FUNCTION academic.trg_reservation_status_history()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = academic, public
AS $$
DECLARE
  actor_name text;
BEGIN
  actor_name := coalesce(
    nullif(auth.jwt() ->> 'email', ''),
    current_user
  );

  IF TG_OP = 'INSERT' THEN
    INSERT INTO academic.reservation_status_history
      (reservation_id, old_status, new_status, changed_by, note)
    VALUES
      (NEW.reservation_id, NULL, NEW.status, actor_name, 'Rezervasyon oluşturuldu');
    RETURN NEW;
  END IF;

  IF OLD.status IS DISTINCT FROM NEW.status THEN
    INSERT INTO academic.reservation_status_history
      (reservation_id, old_status, new_status, changed_by, note)
    VALUES
      (NEW.reservation_id, OLD.status, NEW.status, actor_name, 'Durum değişikliği');
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS academic_reservation_status_history ON academic.reservations;
CREATE TRIGGER academic_reservation_status_history
AFTER INSERT OR UPDATE OF status
ON academic.reservations
FOR EACH ROW
EXECUTE FUNCTION academic.trg_reservation_status_history();

-- Supabase REST/RPC üzerinden çalıştırılabilen güvenli fonksiyon.
-- SQL Editor'de CALL edilen prosedürün web katmanı karşılığıdır.
CREATE OR REPLACE FUNCTION academic.fn_sync_from_public_reservations()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = academic, public
AS $$
BEGIN
  IF NOT academic.fn_is_full_admin() THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  CALL academic.sp_sync_from_public_reservations();

  RETURN jsonb_build_object(
    'success', true,
    'synced_at', now()
  );
END;
$$;

GRANT EXECUTE ON FUNCTION academic.fn_sync_from_public_reservations()
  TO authenticated;

-- Bu view kişisel veri içermez; boş saat API’si için anonim okunabilir.
GRANT SELECT ON academic.v_open_slots TO anon;

COMMIT;
