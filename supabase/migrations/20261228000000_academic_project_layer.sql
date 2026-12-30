BEGIN;

CREATE SCHEMA IF NOT EXISTS academic;

CREATE OR REPLACE FUNCTION academic.fn_normalize_phone(p text)
RETURNS text
LANGUAGE sql
IMMUTABLE
AS 'SELECT right(regexp_replace(coalesce(p, ''''), ''[^0-9]'', '''', ''g''), 10);';

CREATE OR REPLACE FUNCTION academic.fn_mask_phone(p text)
RETURNS text
LANGUAGE sql
IMMUTABLE
AS 'SELECT CASE
  WHEN length(academic.fn_normalize_phone(p)) < 10 THEN ''Gizli''
  ELSE left(academic.fn_normalize_phone(p), 3) || ''****'' ||
       right(academic.fn_normalize_phone(p), 3)
END;';

CREATE OR REPLACE FUNCTION academic.fn_is_full_admin()
RETURNS boolean
LANGUAGE sql
STABLE
AS $$
  SELECT current_user IN ('postgres', 'supabase_admin') OR coalesce(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'full';
$$;

CREATE TABLE IF NOT EXISTS academic.facilities (
  facility_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_code text NOT NULL UNIQUE,
  facility_name text NOT NULL,
  facility_type text NOT NULL CHECK (facility_type IN ('court', 'hall')),
  capacity_min integer NOT NULL DEFAULT 1 CHECK (capacity_min > 0),
  capacity_max integer CHECK (capacity_max IS NULL OR capacity_max >= capacity_min),
  default_unit_price numeric(10,2) NOT NULL DEFAULT 0 CHECK (default_unit_price >= 0),
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS academic.customers (
  customer_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  full_name text NOT NULL CHECK (length(trim(full_name)) >= 2),
  phone text NOT NULL,
  phone_normalized text NOT NULL UNIQUE CHECK (length(phone_normalized) = 10),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS academic.reservations (
  reservation_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  source_reservation_id text UNIQUE,
  facility_id uuid NOT NULL REFERENCES academic.facilities(facility_id),
  customer_id uuid NOT NULL REFERENCES academic.customers(customer_id),
  reservation_date date NOT NULL,
  reservation_time time NOT NULL,
  person_count integer NOT NULL CHECK (person_count > 0),
  category text CHECK (category IS NULL OR category IN ('ogrenci', 'yetiskin', 'lisansli', 'lisanssiz')),
  unit_price numeric(10,2) NOT NULL DEFAULT 0 CHECK (unit_price >= 0),
  total_amount numeric(10,2) NOT NULL DEFAULT 0 CHECK (total_amount >= 0),
  status text NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'approved', 'rejected', 'cancelled', 'completed')),
  receipt_path text,
  arrived_at timestamptz,
  approved_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (facility_id, reservation_date, reservation_time)
);

CREATE TABLE IF NOT EXISTS academic.closed_slots (
  closed_slot_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES academic.facilities(facility_id),
  close_date date NOT NULL,
  start_time time NOT NULL,
  end_time time NOT NULL,
  reason text NOT NULL CHECK (length(trim(reason)) >= 3),
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (start_time < end_time)
);

CREATE TABLE IF NOT EXISTS academic.reservation_payments (
  payment_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  reservation_id uuid NOT NULL REFERENCES academic.reservations(reservation_id) ON DELETE CASCADE,
  amount numeric(10,2) NOT NULL CHECK (amount > 0),
  payment_status text NOT NULL DEFAULT 'pending'
    CHECK (payment_status IN ('pending', 'paid', 'refunded')),
  payment_method text NOT NULL DEFAULT 'bank_transfer'
    CHECK (payment_method IN ('bank_transfer', 'cash', 'card')),
  transaction_reference text UNIQUE,
  paid_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS academic.reservation_documents (
  document_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  reservation_id uuid NOT NULL REFERENCES academic.reservations(reservation_id) ON DELETE CASCADE,
  storage_path text NOT NULL UNIQUE,
  document_type text NOT NULL CHECK (document_type IN ('receipt', 'identity', 'other')),
  uploaded_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS academic.reservation_status_history (
  history_id bigserial PRIMARY KEY,
  reservation_id uuid NOT NULL REFERENCES academic.reservations(reservation_id) ON DELETE CASCADE,
  old_status text,
  new_status text NOT NULL,
  changed_by text NOT NULL,
  changed_at timestamptz NOT NULL DEFAULT now(),
  note text
);

CREATE TABLE IF NOT EXISTS academic.admin_accounts (
  admin_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  display_name text NOT NULL,
  email text NOT NULL UNIQUE,
  role_name text NOT NULL CHECK (role_name IN ('full', 'readonly')),
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO academic.facilities
  (facility_code, facility_name, facility_type, capacity_min, capacity_max, default_unit_price)
VALUES
  ('tenis', 'Tenis Kortu', 'court', 1, 4, 163),
  ('salon', 'Çok Amaçlı Salon / Voleybol', 'hall', 6, 20, 48)
ON CONFLICT (facility_code) DO UPDATE
SET facility_name = EXCLUDED.facility_name,
    facility_type = EXCLUDED.facility_type,
    capacity_min = EXCLUDED.capacity_min,
    capacity_max = EXCLUDED.capacity_max,
    default_unit_price = EXCLUDED.default_unit_price;

INSERT INTO academic.admin_accounts (display_name, email, role_name)
VALUES
  ('Ebru Erdemir', 'ebru.erdemir@saha-kort.local', 'full'),
  ('Şevval Atahan', 'sevval.atahan@saha-kort.local', 'full'),
  ('Güvenlik', 'guvenlik@saha-kort.local', 'readonly')
ON CONFLICT (email) DO UPDATE
SET display_name = EXCLUDED.display_name,
    role_name = EXCLUDED.role_name;

CREATE INDEX IF NOT EXISTS idx_academic_reservations_date_facility
  ON academic.reservations (reservation_date, facility_id);
CREATE INDEX IF NOT EXISTS idx_academic_reservations_customer_date
  ON academic.reservations (customer_id, reservation_date);
CREATE INDEX IF NOT EXISTS idx_academic_reservations_status
  ON academic.reservations (status);
CREATE INDEX IF NOT EXISTS idx_academic_closed_slots_lookup
  ON academic.closed_slots (facility_id, close_date, start_time, end_time);
CREATE INDEX IF NOT EXISTS idx_academic_payments_reservation
  ON academic.reservation_payments (reservation_id, payment_status);

CREATE OR REPLACE VIEW academic.v_reservation_overview AS
SELECT
  r.reservation_id,
  f.facility_name,
  c.full_name,
  academic.fn_mask_phone(c.phone) AS masked_phone,
  r.reservation_date,
  r.reservation_time,
  r.person_count,
  r.category,
  r.total_amount,
  r.status,
  r.created_at
FROM academic.reservations r
JOIN academic.facilities f ON f.facility_id = r.facility_id
JOIN academic.customers c ON c.customer_id = r.customer_id;

CREATE OR REPLACE VIEW academic.v_daily_facility_summary AS
SELECT
  r.reservation_date,
  f.facility_code,
  f.facility_name,
  count(*)::integer AS reservation_count,
  coalesce(sum(r.person_count), 0)::integer AS total_people,
  coalesce(sum(r.total_amount), 0)::numeric(10,2) AS expected_revenue
FROM academic.reservations r
JOIN academic.facilities f ON f.facility_id = r.facility_id
WHERE r.status <> 'cancelled'
GROUP BY r.reservation_date, f.facility_code, f.facility_name;

CREATE OR REPLACE VIEW academic.v_revenue_by_facility AS
SELECT
  f.facility_code,
  f.facility_name,
  count(DISTINCT r.reservation_id)::integer AS reservation_count,
  coalesce(sum(p.amount) FILTER (WHERE p.payment_status = 'paid'), 0)::numeric(10,2) AS paid_revenue,
  coalesce(sum(p.amount) FILTER (WHERE p.payment_status = 'refunded'), 0)::numeric(10,2) AS refunded_amount
FROM academic.facilities f
LEFT JOIN academic.reservations r ON r.facility_id = f.facility_id
LEFT JOIN academic.reservation_payments p ON p.reservation_id = r.reservation_id
GROUP BY f.facility_code, f.facility_name;

CREATE OR REPLACE VIEW academic.v_customer_usage AS
SELECT
  c.customer_id,
  c.full_name,
  academic.fn_mask_phone(c.phone) AS masked_phone,
  count(r.reservation_id)::integer AS reservation_count,
  coalesce(sum(r.person_count), 0)::integer AS total_people,
  max(r.reservation_date) AS last_reservation_date
FROM academic.customers c
LEFT JOIN academic.reservations r ON r.customer_id = c.customer_id
GROUP BY c.customer_id, c.full_name, c.phone;

CREATE OR REPLACE VIEW academic.v_open_slots AS
SELECT
  f.facility_code,
  f.facility_name,
  d.slot_date::date AS reservation_date,
  s.slot_time::time AS reservation_time,
  NOT EXISTS (
    SELECT 1
    FROM academic.reservations r
    WHERE r.facility_id = f.facility_id
      AND r.reservation_date = d.slot_date::date
      AND r.reservation_time = s.slot_time::time
      AND r.status NOT IN ('cancelled', 'rejected')
  ) AS is_available
FROM academic.facilities f
CROSS JOIN generate_series(
  current_date,
  current_date + 6,
  interval '1 day'
) AS d(slot_date)
CROSS JOIN generate_series(
  timestamp '2000-01-01 08:00',
  timestamp '2000-01-01 21:00',
  interval '1 hour'
) AS s(slot_time)
WHERE f.is_active;

-- Eski sürüm farklı giriş parametresi adı kullanmış olabilir.
-- PostgreSQL input parametre adını CREATE OR REPLACE ile değiştirmeye izin vermez.
DROP FUNCTION IF EXISTS academic.fn_reservation_total(uuid);
DROP FUNCTION IF EXISTS academic.fn_facility_occupancy(uuid, date, date);

CREATE OR REPLACE FUNCTION academic.fn_reservation_total(p_reservation_id uuid)
RETURNS numeric(10,2)
LANGUAGE sql
STABLE
AS $$
  SELECT coalesce(total_amount, person_count * unit_price, 0)::numeric(10,2)
  FROM academic.reservations
  WHERE reservation_id = p_reservation_id;
$$;

CREATE OR REPLACE FUNCTION academic.fn_facility_occupancy(
  p_facility_id uuid,
  p_start_date date,
  p_end_date date
)
RETURNS numeric(5,2)
LANGUAGE sql
STABLE
AS $$
  SELECT CASE
    WHEN p_end_date < p_start_date THEN 0::numeric
    ELSE round(
      100.0 * count(*) FILTER (WHERE r.status NOT IN ('cancelled', 'rejected'))
      / greatest((p_end_date - p_start_date + 1) * 14, 1),
      2
    )
  END
  FROM academic.reservations r
  WHERE r.facility_id = p_facility_id
    AND r.reservation_date BETWEEN p_start_date AND p_end_date;
$$;

CREATE OR REPLACE PROCEDURE academic.sp_sync_from_public_reservations()
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = academic, public
AS $$
BEGIN
  IF NOT academic.fn_is_full_admin() THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  INSERT INTO academic.customers (full_name, phone, phone_normalized)
  SELECT DISTINCT ON (academic.fn_normalize_phone(r.phone))
    trim(r.full_name),
    r.phone,
    academic.fn_normalize_phone(r.phone)
  FROM public.reservations r
  WHERE nullif(trim(r.full_name), '') IS NOT NULL
    AND length(academic.fn_normalize_phone(r.phone)) = 10
  ORDER BY academic.fn_normalize_phone(r.phone), r.created_at DESC
  ON CONFLICT (phone_normalized) DO UPDATE
  SET full_name = EXCLUDED.full_name,
      phone = EXCLUDED.phone,
      updated_at = now();

  INSERT INTO academic.reservations (
    source_reservation_id, facility_id, customer_id, reservation_date,
    reservation_time, person_count, category, unit_price, total_amount,
    status, receipt_path, arrived_at, approved_at, created_at
  )
  SELECT
    r.id::text,
    f.facility_id,
    c.customer_id,
    r.reservation_date::date,
    r.reservation_time::time,
    greatest(coalesce(r.person_count, 1), 1),
    r.category,
    coalesce(r.unit_price, 0),
    coalesce(r.total_price, 0),
    CASE
      WHEN coalesce(r.arrived, false) THEN 'completed'
      WHEN coalesce(r.is_approved, false) THEN 'approved'
      ELSE 'pending'
    END,
    r.receipt_url,
    r.arrived_at,
    CASE WHEN r.is_approved THEN r.created_at ELSE NULL END,
    r.created_at
  FROM public.reservations r
  JOIN academic.facilities f ON f.facility_code = lower(trim(r.court_id::text))
  JOIN academic.customers c
    ON c.phone_normalized = academic.fn_normalize_phone(r.phone)
  ON CONFLICT (source_reservation_id) DO UPDATE
  SET facility_id = EXCLUDED.facility_id,
      customer_id = EXCLUDED.customer_id,
      reservation_date = EXCLUDED.reservation_date,
      reservation_time = EXCLUDED.reservation_time,
      person_count = EXCLUDED.person_count,
      category = EXCLUDED.category,
      unit_price = EXCLUDED.unit_price,
      total_amount = EXCLUDED.total_amount,
      status = EXCLUDED.status,
      receipt_path = EXCLUDED.receipt_path,
      arrived_at = EXCLUDED.arrived_at,
      approved_at = EXCLUDED.approved_at;

  INSERT INTO academic.reservation_payments (reservation_id, amount, payment_status, transaction_reference, paid_at)
  SELECT
    r.reservation_id,
    r.total_amount,
    CASE WHEN r.status IN ('approved', 'completed') THEN 'paid' ELSE 'pending' END,
    'SYNC-' || coalesce(r.source_reservation_id, r.reservation_id::text),
    CASE WHEN r.status IN ('approved', 'completed') THEN r.created_at ELSE NULL END
  FROM academic.reservations r
  WHERE r.total_amount > 0
    AND NOT EXISTS (
      SELECT 1 FROM academic.reservation_payments p
      WHERE p.reservation_id = r.reservation_id
    );

  INSERT INTO academic.reservation_status_history (reservation_id, new_status, changed_by, note)
  SELECT r.reservation_id, r.status, current_user, 'İlk senkronizasyon'
  FROM academic.reservations r
  WHERE NOT EXISTS (
    SELECT 1 FROM academic.reservation_status_history h
    WHERE h.reservation_id = r.reservation_id
  );
END;
$$;

-- Eski sürüm prosedür parametre adlarını farklı tutmuş olabilir.
DROP PROCEDURE IF EXISTS academic.sp_approve_reservation(uuid, text);

CREATE OR REPLACE PROCEDURE academic.sp_approve_reservation(
  p_reservation_id uuid,
  p_actor text DEFAULT NULL
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = academic, public
AS $$
DECLARE
  old_status text;
  actor_name text := coalesce(nullif(trim(p_actor), ''), coalesce(auth.jwt() ->> 'email', current_user));
BEGIN
  IF NOT academic.fn_is_full_admin() THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  SELECT status INTO old_status
  FROM academic.reservations
  WHERE reservation_id = p_reservation_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Reservation not found';
  END IF;

  UPDATE academic.reservations
  SET status = 'approved', approved_at = now()
  WHERE reservation_id = p_reservation_id;

  INSERT INTO academic.reservation_status_history
    (reservation_id, old_status, new_status, changed_by, note)
  VALUES
    (p_reservation_id, old_status, 'approved', actor_name, 'Yönetici onayı');
END;
$$;

REVOKE ALL ON ALL TABLES IN SCHEMA academic FROM PUBLIC, anon, authenticated;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA academic FROM PUBLIC, anon, authenticated;
REVOKE ALL ON ALL PROCEDURES IN SCHEMA academic FROM PUBLIC, anon, authenticated;

GRANT USAGE ON SCHEMA academic TO authenticated;
GRANT SELECT ON academic.facilities TO anon, authenticated;
GRANT SELECT ON academic.v_reservation_overview,
               academic.v_daily_facility_summary,
               academic.v_revenue_by_facility,
               academic.v_customer_usage,
               academic.v_open_slots
TO authenticated;
GRANT EXECUTE ON FUNCTION academic.fn_mask_phone(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION academic.fn_reservation_total(uuid),
                 academic.fn_facility_occupancy(uuid, date, date)
TO authenticated;
GRANT EXECUTE ON PROCEDURE academic.sp_sync_from_public_reservations() TO authenticated;
GRANT EXECUTE ON PROCEDURE academic.sp_approve_reservation(uuid, text) TO authenticated;

ALTER TABLE academic.customers ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.reservations ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.closed_slots ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.reservation_payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.reservation_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.reservation_status_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.admin_accounts ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS academic_admin_customers ON academic.customers;
DROP POLICY IF EXISTS academic_admin_reservations ON academic.reservations;
DROP POLICY IF EXISTS academic_admin_closed_slots ON academic.closed_slots;
DROP POLICY IF EXISTS academic_admin_payments ON academic.reservation_payments;
DROP POLICY IF EXISTS academic_admin_documents ON academic.reservation_documents;
DROP POLICY IF EXISTS academic_admin_history ON academic.reservation_status_history;
DROP POLICY IF EXISTS academic_admin_accounts ON academic.admin_accounts;

CREATE POLICY academic_admin_customers ON academic.customers
FOR SELECT TO authenticated USING (academic.fn_is_full_admin());
CREATE POLICY academic_admin_reservations ON academic.reservations
FOR SELECT TO authenticated USING (academic.fn_is_full_admin());
CREATE POLICY academic_admin_closed_slots ON academic.closed_slots
FOR SELECT TO authenticated USING (academic.fn_is_full_admin());
CREATE POLICY academic_admin_payments ON academic.reservation_payments
FOR SELECT TO authenticated USING (academic.fn_is_full_admin());
CREATE POLICY academic_admin_documents ON academic.reservation_documents
FOR SELECT TO authenticated USING (academic.fn_is_full_admin());
CREATE POLICY academic_admin_history ON academic.reservation_status_history
FOR SELECT TO authenticated USING (academic.fn_is_full_admin());
CREATE POLICY academic_admin_accounts ON academic.admin_accounts
FOR SELECT TO authenticated USING (academic.fn_is_full_admin());

COMMIT;


-- Re-apply least-privilege grants after the schema-wide revokes above.
GRANT USAGE ON SCHEMA academic TO authenticated;
GRANT SELECT ON academic.facilities TO anon, authenticated;
GRANT SELECT ON academic.v_reservation_overview,
               academic.v_daily_facility_summary,
               academic.v_revenue_by_facility,
               academic.v_customer_usage,
               academic.v_open_slots
TO authenticated;
GRANT EXECUTE ON FUNCTION academic.fn_mask_phone(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION academic.fn_reservation_total(uuid),
                 academic.fn_facility_occupancy(uuid, date, date)
TO authenticated;
GRANT EXECUTE ON PROCEDURE academic.sp_sync_from_public_reservations() TO authenticated;
GRANT EXECUTE ON PROCEDURE academic.sp_approve_reservation(uuid, text) TO authenticated;
