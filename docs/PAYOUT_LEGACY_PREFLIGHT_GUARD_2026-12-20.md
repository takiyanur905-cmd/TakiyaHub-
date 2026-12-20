# Legacy payout preflight query safety check — 2026-12-20

The payout maker-checker draft adds actor and timestamp requirements that existing approved, rejected, or paid requests cannot truthfully satisfy from the old single reviewer field alone.

The query at `supabase/ops/payout_legacy_read_only_preflight.sql` is strictly for a disposable isolated clone after migrations 001–009. It contains two SELECT statements: one aggregate status/evidence summary and one row-level disposition list. It has not been executed against any live project.

A CI source guard now verifies that the file contains exactly two SELECT statements and no SQL mutation/execution statements. This verifies the query text only; it does not execute SQL or establish that any legacy records are safe to backfill.

Never invent historical approver, payer, rejector, or timestamp values. Every legacy approved/paid/rejected row requires evidence-backed disposition before the draft can be validated.
