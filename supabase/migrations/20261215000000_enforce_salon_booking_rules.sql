BEGIN;

CREATE OR REPLACE FUNCTION public.enforce_salon_minimum_person_count()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF NEW.court_id = 'salon'
    AND (NEW.person_count IS NULL OR NEW.person_count < 6) THEN
    IF TG_OP = 'UPDATE' THEN
      IF (NEW.court_id, NEW.person_count)
        IS NOT DISTINCT FROM (OLD.court_id, OLD.person_count) THEN
        RETURN NEW;
      END IF;
    END IF;

    RAISE EXCEPTION USING
      ERRCODE = '23514',
      CONSTRAINT = 'salon_minimum_person_count',
      MESSAGE = 'Çok amaçlı salonu ayırmak için en az 6 kişi olmanız gerekiyor.';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS enforce_salon_minimum_person_count ON public.reservations;
CREATE TRIGGER enforce_salon_minimum_person_count
BEFORE INSERT OR UPDATE OF court_id, person_count ON public.reservations
FOR EACH ROW EXECUTE FUNCTION public.enforce_salon_minimum_person_count();

CREATE OR REPLACE FUNCTION public.enforce_salon_organizer_limits()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  booking_date date := NEW.reservation_date::date;
  week_start date := date_trunc('week', booking_date::timestamp)::date;
  organizer_name text := regexp_replace(
    upper(translate(trim(coalesce(NEW.full_name, '')), 'ÇĞİÖŞÜçğıöşüi', 'CGIOSUCGIOSUI')),
    '[[:space:]]+', ' ', 'g'
  );
  organizer_phone text := right(regexp_replace(coalesce(NEW.phone, ''), '[^0-9]', '', 'g'), 10);
  excluded_id public.reservations.id%TYPE;
  weekly_count integer;
  same_day boolean;
  adjacent_day boolean;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    IF (NEW.court_id, NEW.reservation_date, NEW.full_name, NEW.phone)
      IS NOT DISTINCT FROM (OLD.court_id, OLD.reservation_date, OLD.full_name, OLD.phone) THEN
      RETURN NEW;
    END IF;
    excluded_id := OLD.id;
  END IF;

  -- Serialize salon writes across dates, including Sunday/Monday and matches by either contact field.
  PERFORM pg_advisory_xact_lock(hashtextextended('salon_organizer_limits', 0));

  SELECT
    count(*) FILTER (WHERE r.reservation_date::date BETWEEN week_start AND week_start + 6),
    coalesce(bool_or(r.reservation_date::date = booking_date), false),
    coalesce(bool_or(r.reservation_date::date IN (booking_date - 1, booking_date + 1)), false)
  INTO weekly_count, same_day, adjacent_day
  FROM public.reservations AS r
  WHERE r.court_id = 'salon'
    AND r.id IS DISTINCT FROM excluded_id
    AND r.reservation_date::date BETWEEN least(week_start, booking_date - 1)
      AND greatest(week_start + 6, booking_date + 1)
    AND (
      (organizer_name <> '' AND regexp_replace(
        upper(translate(trim(coalesce(r.full_name, '')), 'ÇĞİÖŞÜçğıöşüi', 'CGIOSUCGIOSUI')),
        '[[:space:]]+', ' ', 'g'
      ) = organizer_name)
      OR (length(organizer_phone) = 10 AND
        right(regexp_replace(coalesce(r.phone, ''), '[^0-9]', '', 'g'), 10) = organizer_phone)
    );

  IF same_day THEN
    RAISE EXCEPTION USING ERRCODE = 'P6101', MESSAGE = 'salon_daily_limit';
  ELSIF adjacent_day THEN
    RAISE EXCEPTION USING ERRCODE = 'P6102', MESSAGE = 'salon_consecutive_days';
  ELSIF weekly_count >= 2 THEN
    RAISE EXCEPTION USING ERRCODE = 'P6103', MESSAGE = 'salon_weekly_limit';
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.enforce_salon_organizer_limits() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS check_salon_organizer_limits ON public.reservations;
CREATE TRIGGER check_salon_organizer_limits
BEFORE INSERT OR UPDATE OF court_id, reservation_date, full_name, phone ON public.reservations
FOR EACH ROW WHEN (NEW.court_id = 'salon')
EXECUTE FUNCTION public.enforce_salon_organizer_limits();

COMMIT;
