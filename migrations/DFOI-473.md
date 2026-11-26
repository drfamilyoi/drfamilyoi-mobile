# DFOI-473 closed booking pagination

Apply `139_closed_booking_pagination.sql` after the existing booking migration and before using the new backend route. The migration adds a service-role-only read function and keeps the existing booking API unchanged. The mobile closed tab uses `GET /api/v1/bookings/closed` with a Spring Boot bearer token.

The page defaults to 24 records. The next cursor is the last booking ID of the page. Ordering is stable by the selected timestamp and booking ID. The function uses the existing booking visibility status, including overdue requested bookings that have not yet been swept.

## Execution record

- On 26 November 2026, applied migration 139 to hosted Supabase `drfamilyoi-db`. The migration ledger records version `20261126045235`.
- Read-only hosted verification returned two distinct successive pages with the page size set to one. The service role can invoke the function and authenticated app clients cannot call it directly.
- The patched Spring Boot backend returned HTTP success for the pharmacist QA account. That account has no closed bookings.
- `node scripts/payments/test139.mjs` passed four isolated Postgres scenarios, including 121 closed bookings in both sort modes, rejected foreign and open cursors, and least-privilege access.
