-- Allow approved sellers to create and edit only their own product listing fields.
-- Row-level security remains the authority for seller ownership and listing status.
-- Do not grant DELETE or access to moderation/financial columns.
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
