-- Seller listing writes must be available to the frontend, but only through
-- explicit column grants and the existing owner/status RLS policies.
-- This migration is code-only until separately approved for the canonical project.
begin;

revoke insert, update on table public.products from public, anon, authenticated;

grant insert (
  seller_id,
  title,
  slug,
  summary,
  description,
  category,
  price_minor,
  delivery_type,
  status
) on table public.products to authenticated;

grant update (
  title,
  slug,
  summary,
  description,
  category,
  price_minor,
  status
) on table public.products to authenticated;

-- RLS policies products_seller_insert and products_seller_update remain
-- authoritative: sellers may submit only their own draft/pending listings and
-- edit only their own draft/rejected listings. Admin moderation uses its RPC.

commit;
