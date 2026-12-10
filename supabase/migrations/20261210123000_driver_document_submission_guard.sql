-- SLIDE: prevent drivers from submitting pre-approved or pre-reviewed documents.
-- Keep administrator document review behind the function's internal is_admin() check.

BEGIN;

DROP POLICY IF EXISTS driver_documents_driver_write
ON public.driver_documents;

CREATE POLICY driver_documents_driver_write
ON public.driver_documents
FOR INSERT
TO authenticated
WITH CHECK (
  driver_id = public.current_driver_id()
  AND status = 'pending'::public.document_status
  AND reviewed_by IS NULL
  AND reviewed_at IS NULL
  AND rejection_reason IS NULL
);

REVOKE ALL
ON FUNCTION public.admin_review_document(uuid, text, text)
FROM PUBLIC, anon;

GRANT EXECUTE
ON FUNCTION public.admin_review_document(uuid, text, text)
TO authenticated;

COMMIT;
