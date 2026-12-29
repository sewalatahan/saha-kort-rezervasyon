-- Allow the Supabase SQL Editor (postgres role) and full-role application sessions to run administrative synchronization.
CREATE OR REPLACE FUNCTION academic.fn_is_full_admin()
RETURNS boolean
LANGUAGE sql
STABLE
AS $$
  SELECT current_user IN ('postgres', 'supabase_admin') OR coalesce(auth.jwt() -> 'app_metadata' ->> 'role', '') = 'full';
$$;

-- Make the academic sync safe when legacy public data contains duplicate slots.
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
  ORDER BY academic.fn_normalize_phone(r.phone), r.created_at DESC NULLS LAST, r.id::text DESC
  ON CONFLICT (phone_normalized) DO UPDATE
  SET full_name = EXCLUDED.full_name,
      phone = EXCLUDED.phone,
      updated_at = now();

  WITH ranked_source AS (
    SELECT
      r.*,
      row_number() OVER (
        PARTITION BY lower(trim(r.court_id::text)),
                     r.reservation_date::date,
                     r.reservation_time::time
        ORDER BY r.created_at DESC NULLS LAST, r.id::text DESC
      ) AS slot_rank
    FROM public.reservations r
  )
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
  FROM ranked_source r
  JOIN academic.facilities f
    ON f.facility_code = lower(trim(r.court_id::text))
  JOIN academic.customers c
    ON c.phone_normalized = academic.fn_normalize_phone(r.phone)
  WHERE r.slot_rank = 1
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

  INSERT INTO academic.reservation_payments
    (reservation_id, amount, payment_status, transaction_reference, paid_at)
  SELECT
    r.reservation_id,
    r.total_amount,
    CASE WHEN r.status IN ('approved', 'completed') THEN 'paid' ELSE 'pending' END,
    'SYNC-' || coalesce(r.source_reservation_id, r.reservation_id::text),
    CASE WHEN r.status IN ('approved', 'completed') THEN r.created_at ELSE NULL END
  FROM academic.reservations r
  WHERE r.total_amount > 0
    AND NOT EXISTS (
      SELECT 1
      FROM academic.reservation_payments p
      WHERE p.reservation_id = r.reservation_id
    );

  INSERT INTO academic.reservation_status_history
    (reservation_id, new_status, changed_by, note)
  SELECT r.reservation_id, r.status, current_user, 'İlk senkronizasyon'
  FROM academic.reservations r
  WHERE NOT EXISTS (
    SELECT 1
    FROM academic.reservation_status_history h
    WHERE h.reservation_id = r.reservation_id
  );
END;
$$;
