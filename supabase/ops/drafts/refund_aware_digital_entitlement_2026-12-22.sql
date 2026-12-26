-- REFUND-AWARE DIGITAL ENTITLEMENT — REVIEW DRAFT ONLY.
-- Apply after the combined delivery/refund draft and item-level refund allocation
-- schema/RPC. Never apply to Live until independently reviewed and approved.
-- A completed item refund revokes only that order item's digital entitlement.
-- Requested/approved refunds do not revoke access; they reserve the item/payment
-- balance and are handled by the separate delivery-grant reservation guard.

DROP POLICY IF EXISTS takiyah_private_read ON storage.objects;
DROP FUNCTION IF EXISTS public.can_read_digital_product_file(text);

CREATE OR REPLACE FUNCTION public.can_read_digital_product_file(p_product_folder text,p_object_name text)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_product_id uuid;
BEGIN
  IF auth.uid() IS NULL OR p_product_folder IS NULL OR p_object_name IS NULL THEN
    RETURN false;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.profiles buyer_profile
    WHERE buyer_profile.id=auth.uid() AND buyer_profile.role='customer' AND buyer_profile.is_active=true
  ) THEN
    RETURN false;
  END IF;

  BEGIN
    v_product_id:=p_product_folder::uuid;
  EXCEPTION WHEN invalid_text_representation THEN
    RETURN false;
  END;

  RETURN EXISTS (
    SELECT 1
    FROM public.orders o
    JOIN public.order_items oi ON oi.order_id=o.id
    JOIN public.payment_records pr ON pr.order_id=o.id
    JOIN public.products p ON p.id=oi.product_id
    JOIN public.profiles seller_profile ON seller_profile.id=p.seller_id
    WHERE o.customer_id=auth.uid()
      AND o.status IN ('paid','processing','completed')
      AND pr.status IN ('verified','partially_refunded')
      AND pr.amount_minor=o.total_minor
      AND pr.currency=o.currency
      AND p.id=v_product_id
      -- The immutable order-item snapshot is the entitlement contract; current
      -- catalog configuration alone must never rewrite historical delivery type.
      AND oi.delivery_type_snapshot='digital_file'
      AND EXISTS (
        SELECT 1 FROM public.product_files f
        WHERE f.product_id=p.id
          AND f.bucket_id='takiya-product-files'
          AND f.object_path=p_object_name
      )
      AND p.delivery_type='digital_file'
      AND p.status='published'
      AND seller_profile.role='seller'
      AND seller_profile.is_active=true
      -- A settled refund revokes only the exact refunded order item.
      AND NOT EXISTS (
        SELECT 1
        FROM public.refund_request_items rri
        JOIN public.refund_requests rr ON rr.id=rri.refund_request_id
        WHERE rri.order_item_id=oi.id
          AND rr.order_id=o.id
          AND rr.customer_id=o.customer_id
          AND rr.status='completed'
      )
  );
END
$function$;

CREATE OR REPLACE FUNCTION public.get_entitled_product_file(p_product_id uuid)
RETURNS TABLE(bucket_id text,object_path text,original_name text,mime_type text,byte_size bigint)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.profiles buyer_profile
    WHERE buyer_profile.id=auth.uid() AND buyer_profile.role='customer' AND buyer_profile.is_active=true
  ) THEN
    RAISE EXCEPTION 'Active customer account required';
  END IF;

  RETURN QUERY
  SELECT f.bucket_id,f.object_path,f.original_name,f.mime_type,f.byte_size
  FROM public.product_files f
  JOIN public.products p ON p.id=f.product_id
  JOIN public.profiles seller_profile ON seller_profile.id=p.seller_id
  WHERE f.product_id=p_product_id
    AND p.delivery_type='digital_file'
    AND p.status='published'
    AND seller_profile.role='seller'
    AND seller_profile.is_active=true
    AND EXISTS (
      SELECT 1
      FROM public.orders o
      JOIN public.order_items oi ON oi.order_id=o.id
      JOIN public.payment_records pr ON pr.order_id=o.id
      WHERE o.customer_id=auth.uid()
        AND o.status IN ('paid','processing','completed')
        AND pr.status IN ('verified','partially_refunded')
        AND pr.amount_minor=o.total_minor
        AND pr.currency=o.currency
        AND oi.product_id=p_product_id
        -- Require the purchased line's immutable delivery snapshot as well as
        -- the current product type before resolving a downloadable file.
        AND oi.delivery_type_snapshot='digital_file'
        AND NOT EXISTS (
          SELECT 1
          FROM public.refund_request_items rri
          JOIN public.refund_requests rr ON rr.id=rri.refund_request_id
          WHERE rri.order_item_id=oi.id
            AND rr.order_id=o.id
            AND rr.customer_id=o.customer_id
            AND rr.status='completed'
        )
    );

  IF NOT FOUND THEN
    RAISE EXCEPTION 'No paid entitlement or file available';
  END IF;
END
$function$;

DROP POLICY IF EXISTS takiyah_private_seller_upload ON storage.objects;
CREATE POLICY takiyah_private_seller_upload ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id='takiya-product-files'
    AND (storage.foldername(name))[1] IS NOT NULL
    AND EXISTS (
      SELECT 1 FROM public.products p
      JOIN public.profiles seller_profile ON seller_profile.id=p.seller_id
      WHERE p.id::text=(storage.foldername(name))[1]
        AND p.seller_id=(SELECT auth.uid())
        AND p.delivery_type='digital_file'
        AND p.status IN ('draft','pending_review','rejected')
        AND seller_profile.role='seller'
        AND seller_profile.is_active=true
    )
  );

DROP POLICY IF EXISTS takiyah_private_seller_delete ON storage.objects;
CREATE POLICY takiyah_private_seller_delete ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id='takiya-product-files'
    AND (storage.foldername(name))[1] IS NOT NULL
    AND EXISTS (
      SELECT 1 FROM public.products p
      JOIN public.profiles seller_profile ON seller_profile.id=p.seller_id
      WHERE p.id::text=(storage.foldername(name))[1]
        AND p.seller_id=(SELECT auth.uid())
        AND p.delivery_type='digital_file'
        AND p.status IN ('draft','pending_review','rejected')
        AND seller_profile.role='seller'
        AND seller_profile.is_active=true
    )
  );

CREATE POLICY takiyah_private_read ON storage.objects
  FOR SELECT TO authenticated
  USING (
    bucket_id='takiya-product-files'
    AND (
      EXISTS (
        SELECT 1 FROM public.products p
        WHERE p.id::text=(storage.foldername(name))[1]
          AND p.seller_id=(SELECT auth.uid())
      )
      OR public.is_admin()
      OR public.can_read_digital_product_file((storage.foldername(name))[1],name)
    )
  );

REVOKE ALL ON FUNCTION public.can_read_digital_product_file(text,text)
  FROM public,anon;
GRANT EXECUTE ON FUNCTION public.can_read_digital_product_file(text,text)
  TO authenticated,service_role;
REVOKE ALL ON FUNCTION public.get_entitled_product_file(uuid)
  FROM public,anon;
GRANT EXECUTE ON FUNCTION public.get_entitled_product_file(uuid)
  TO authenticated,service_role;
