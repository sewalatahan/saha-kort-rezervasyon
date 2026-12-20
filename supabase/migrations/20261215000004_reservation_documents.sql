BEGIN;

-- Only uploads initiated by this version can be cleaned up. Never scan legacy files.
CREATE TABLE public.pending_reservation_documents (
  path text PRIMARY KEY,
  created_at timestamptz NOT NULL DEFAULT now(),
  deleting boolean NOT NULL DEFAULT false
);
ALTER TABLE public.pending_reservation_documents ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.pending_reservation_documents FROM PUBLIC, anon, authenticated;
GRANT SELECT, DELETE ON public.pending_reservation_documents TO service_role;

CREATE FUNCTION public.begin_reservation_document(p_date date, p_extension text)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  today date := (clock_timestamp() AT TIME ZONE 'Europe/Istanbul')::date;
  doc_path text;
BEGIN
  IF p_date IS NULL OR p_date NOT BETWEEN today AND today + 2
    OR p_extension IS NULL OR p_extension !~ '^[a-z0-9]{1,10}$' THEN
    RAISE EXCEPTION 'Invalid document';
  END IF;
  doc_path := to_char(p_date, 'YYYY-MM-DD') || '/' || gen_random_uuid() || '.' || p_extension;
  INSERT INTO public.pending_reservation_documents(path) VALUES (doc_path);
  RETURN doc_path;
END;
$$;
REVOKE ALL ON FUNCTION public.begin_reservation_document(date,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.begin_reservation_document(date,text) TO anon, authenticated;

CREATE FUNCTION public.can_upload_reservation_document(p_path text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (SELECT FROM public.pending_reservation_documents
    WHERE path = p_path AND NOT deleting AND created_at > now() - interval '1 hour');
$$;
REVOKE ALL ON FUNCTION public.can_upload_reservation_document(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.can_upload_reservation_document(text) TO anon, authenticated;

CREATE POLICY "Upload pending reservation documents" ON storage.objects
FOR INSERT TO anon, authenticated
WITH CHECK (bucket_id = 'dekontlar' AND public.can_upload_reservation_document(name));
CREATE POLICY "Require pending reservation documents" ON storage.objects AS RESTRICTIVE
FOR INSERT TO anon, authenticated
WITH CHECK (bucket_id <> 'dekontlar' OR public.can_upload_reservation_document(name));

-- Consume the pending row in the reservation transaction. Cleanup competes for
-- this same row, so a committed booking cannot lose its file after a timeout.
CREATE FUNCTION public.attach_reservation_document()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  DELETE FROM public.pending_reservation_documents
  WHERE path = NEW.receipt_url AND NOT deleting
    AND created_at > clock_timestamp() - interval '1 hour'
    AND split_part(path, '/', 1) = to_char(NEW.reservation_date::date, 'YYYY-MM-DD');
  IF NOT FOUND OR NOT EXISTS (
    SELECT FROM storage.objects o
    WHERE o.bucket_id = 'dekontlar' AND o.name = NEW.receipt_url
      AND (o.metadata->>'size')::bigint > 0
      AND (o.metadata->>'mimetype' = 'application/pdf' OR o.metadata->>'mimetype' LIKE 'image/%')
  ) THEN
    RAISE EXCEPTION USING ERRCODE = 'P6105', MESSAGE = 'invalid_document';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.attach_reservation_document() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER verify_reservation_document BEFORE INSERT ON public.reservations
FOR EACH ROW EXECUTE FUNCTION public.attach_reservation_document();

-- Only the server can claim documents. Retain failed deletions for the next run.
CREATE FUNCTION public.claim_unused_documents(p_path text DEFAULT NULL)
RETURNS TABLE (document_path text)
LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
  UPDATE public.pending_reservation_documents d SET deleting = true
  WHERE d.path IN (
    SELECT p.path FROM public.pending_reservation_documents p
    WHERE ((p_path IS NOT NULL AND p.path = p_path)
       OR (p_path IS NULL AND p.created_at < now() - interval '1 hour'))
      AND NOT EXISTS (SELECT FROM public.reservations r WHERE r.receipt_url = p.path)
    ORDER BY p.created_at LIMIT 100
    FOR UPDATE OF p
  )
  RETURNING d.path;
$$;
REVOKE ALL ON FUNCTION public.claim_unused_documents(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_unused_documents(text) TO service_role;
COMMIT;
