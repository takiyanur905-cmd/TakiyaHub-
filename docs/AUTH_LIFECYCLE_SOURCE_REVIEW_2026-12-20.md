# Authentication lifecycle source review — 2026-12-20

**Status: source inspection and static assertions only. No live Auth calls, emails, test identities, password changes, or database writes were performed.**

## Reviewed frontend paths

- Signup uses Supabase Auth and sends the display name as user metadata.
- Password signup and recovery enforce a minimum of eight characters in the browser.
- Password login uses `signInWithPassword`.
- Password reset redirects to the current application origin and path.
- The Auth state listener detects `PASSWORD_RECOVERY`, exposes the recovery panel, and refreshes the displayed session state.
- Password recovery uses `updateUser({ password })`.
- Logout calls `signOut()`.
- The app stops before creating a Supabase client if URL or public anon/publishable key is absent.
- The default branch browser config was found pointing to a different Supabase project than the connected canonical TakiyaHub project. The current-main follow-up updates it to the canonical project URL and its public publishable key; no service-role credential is included.
- The core migration creates a profile on Auth signup; role defaults to `customer`. The profile trigger uses signup display-name metadata.

## Static regression protection

`scripts/check-auth-lifecycle.js` asserts these source-level contracts and is wired into GitHub Actions. A pass does not prove that confirmation mail or recovery mail is delivered, that redirect URLs are configured correctly in Supabase Auth, or that sessions behave correctly in a real browser.

## Required isolated runtime checks

1. Signup with a controlled test mailbox; verify confirmation email and customer profile creation.
2. Correct and incorrect password login.
3. Logout; verify the session and protected data are no longer visible.
4. Request password recovery; verify the email arrives and its link returns to the deployed app.
5. Set a new password and verify old/new password behavior.
6. Expired, reused, and wrong-account recovery-link negative tests.
7. Cross-account RLS checks for profiles, orders, seller applications, and payout history.
8. Inactive-account behavior and session refresh.

## Release boundary

The canonical TakiyaHub Supabase project is selected for the public browser configuration. Updating `config.js` does not apply migrations or prove hosted Auth, email, Storage, or deployed-domain readiness. Complete isolated Auth and Storage integration checks before enabling user-facing account lifecycle or digital delivery features. No credentials, OTPs, recovery links, or tokens should be shared in chat.
