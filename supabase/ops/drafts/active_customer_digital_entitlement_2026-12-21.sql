-- Draft-only active-customer entitlement hardening.
-- Applied only to disposable PostgreSQL in CI; not a canonical Live migration.

CREATE OR REPLACE FUNCTION public.can_read_digital_product_file(p_product_folder text)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_product_id uuid;
BEGIN
  IF auth.uid() IS NULL OR p_product_folder IS NULL THEN
    RETURN false;
  END IF;

  -- Disabled accounts must not retain private digital-file access.
  IF NOT EXISTS (
    SELECT 1
    FROM public.profiles buyer_profile
    WHERE buyer_profile.id = auth.uid()
      AND buyer_profile.is_active = true
  ) THEN
    RETURN false;
  END IF;

  BEGIN
    v_product_id := p_product_folder::uuid;
  EXCEPTION WHEN invalid_text_representation THEN
    RETURN false;
  END;

  RETURN EXISTS (
    SELECT 1
    FROM public.orders o
    JOIN public.order_items oi ON oi.order_id = o.id
    JOIN public.payment_records pr ON pr.order_id = o.id
    JOIN public.products p ON p.id = oi.product_id
    JOIN public.profiles seller_profile ON seller_profile.id = p.seller_id
    WHERE o.customer_id = auth.uid()
      AND o.status IN ('paid','processing','completed')
      AND pr.status = 'verified'
      AND pr.amount_minor = o.total_minor
      AND pr.currency = o.currency
      AND p.id = v_product_id
      AND p.delivery_type = 'digital_file'
      AND p.status = 'published'
      AND seller_profile.role = 'seller'
      AND seller_profile.is_active = true
  );
END
$function$;

CREATE OR REPLACE FUNCTION public.get_entitled_product_file(p_product_id uuid)
RETURNS TABLE(bucket_id text, object_path text, original_name text, mime_type text, byte_size bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.profiles buyer_profile
    WHERE buyer_profile.id = auth.uid()
      AND buyer_profile.is_active = true
  ) THEN
    RAISE EXCEPTION 'Active customer account required';
  END IF;

  RETURN QUERY
  SELECT f.bucket_id,f.object_path,f.original_name,f.mime_type,f.byte_size
  FROM public.product_files f
  JOIN public.products p ON p.id = f.product_id
  JOIN public.profiles seller_profile ON seller_profile.id = p.seller_id
  WHERE f.product_id = p_product_id
    AND p.delivery_type = 'digital_file'
    AND p.status = 'published'
    AND seller_profile.role = 'seller'
    AND seller_profile.is_active = true
    AND EXISTS (
      SELECT 1
      FROM public.orders o
      JOIN public.order_items oi ON oi.order_id = o.id
      JOIN public.payment_records pr ON pr.order_id = o.id
      WHERE o.customer_id = auth.uid()
        AND o.status IN ('paid','processing','completed')
        AND pr.status = 'verified'
        AND pr.amount_minor = o.total_minor
        AND pr.currency = o.currency
        AND oi.product_id = p_product_id
    );

  IF NOT FOUND THEN
    RAISE EXCEPTION 'No paid entitlement or file available';
  END IF;
END
$function$;
