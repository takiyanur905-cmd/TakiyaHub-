-- Restore the direct product-submission path used by app.js.
-- RLS remains the row-level authority: only an active seller may insert
-- their own draft/pending_review listing. Do not grant UPDATE here; product
-- edits require a separate call-site and policy review.
begin;
grant insert on public.products to authenticated;
commit;
