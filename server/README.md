# TakiyaHub API

Node/Express API foundation. This service currently exposes:
- `GET /health`
- `GET /api/v1/me` (validates the Supabase bearer token and reads only the current user's roles)
- `GET /api/v1/features` (enabled feature catalog)

## Local setup
1. Copy `.env.example` to `.env` and supply the Supabase project URL and public anon key.
2. Run `npm install`.
3. Run `npm run dev`.

Do not put a Supabase service-role key in this service's current environment. Future privileged payment and payout routes must be implemented as isolated server-side transactions with strict role checks, idempotency, audit logging and independent approval. Do not enable payment or payout processing until the provider integration and financial controls have been reviewed.
