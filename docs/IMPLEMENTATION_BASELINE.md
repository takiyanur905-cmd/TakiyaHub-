# TakiyaHub implementation baseline

## Scope
Build only the 18 approved income features, shared platform services, Admin Panel, Customer Dashboard, Seller Dashboard, and release verification. Do not add unrelated product features.

## Approved income features (fixed order)
1. Advertising Revenue
2. Digital Products Marketplace
3. Affiliate Marketing
4. Sponsored Promotion
5. Service Marketplace
6. Classifieds
7. Business Directory
8. Job Marketplace
9. Online Courses
10. Premium Membership
11. SaaS Tools
12. Event Tickets
13. Appointment Booking
14. Physical Products Marketplace
15. Hosting & Domain Reseller
16. Print-on-Demand
17. Lead Generation
18. Paid Newsletter

## Platform architecture
- PostgreSQL on Supabase; server-side API boundary for privileged operations.
- Supabase Auth for identity; RBAC plus Row Level Security for tenant and role boundaries.
- All money is integer BDT paisa (BIGINT), never floating point.
- Shared order, payment, commission, refund, payout, and audit primitives; feature-specific records link to those primitives.
- Immutable double-entry journal. Every posted journal entry must balance; financial rows are not edited directly by browser clients.
- Idempotency keys and database uniqueness constraints protect retryable operations.
- Risky financial/admin actions require separation of duties and a second approval.
- Seller payout is released only after Admin verifies the seller's payable balance and approves a supported payment route. No unverified automatic payout integration is assumed.

## Admin Panel
Overview; feature configuration; users and sellers; products/services/listings; orders; payment verification; commissions; accounting; refunds; payout approvals; reports; moderation; support; notifications; roles/permissions; settings; immutable audit history.

## Customer Dashboard
Profile and security; discovery and purchases; orders and order history; payment status; digital entitlements/downloads; memberships/subscriptions; tickets/bookings; complaints/support; notifications.

## Seller Dashboard
Seller onboarding and verification; listings/products/services; orders and fulfilment; course/event/appointment management where relevant; sales and commission statements; payable balance; payout requests and status; support and notifications.

## Integration and release gate
The planned suite contains 102 tests across feature CRUD/ownership, lifecycle, ledger balancing, payment approval, commissions, refunds, payouts, authentication, RLS, admin controls, concurrency/idempotency, and customer/seller journeys. A release is blocked until migrations apply cleanly, security checks pass, all critical integration tests pass, and external browser smoke tests pass. Never report a test as passed unless it was actually executed and its result recorded.

## Delivery constraints
- No unrelated features.
- No paid service, API, hosting tier, or subscription without upfront price disclosure and explicit user approval.
- Secrets belong in environment variables or the platform secret manager, never in source control.
- Start with a local/test-safe foundation; production credentials and live payment activation are separate release prerequisites.
