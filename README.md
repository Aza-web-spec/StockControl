# StockControl

Cross-platform Flutter warehouse inventory client backed by Supabase PostgreSQL, Auth, Storage, Realtime, RLS, and transactional RPCs. The app has no local catalogue/demo fallback: without Supabase configuration it shows setup instructions, and every catalogue or activity view reads from Supabase.

## Requirements

- Flutter stable and Dart (the project is suitable for IntelliJ IDEA, Android Studio, or VS Code)
- A Supabase project, or Supabase CLI and Docker for local development
- Android SDK for Android; Chrome for Web; Visual Studio with the **Desktop development with C++** workload for Windows

## Supabase setup

1. Create a Supabase project. Keep the project URL and public anon/publishable key available to the client. Never put a service-role key, database password, or private key in the app, seed, or Git.
2. Apply `supabase/migrations/202611270001_stockcontrol.sql` using the Supabase SQL editor or `supabase db push`. It creates the relational schema, private Storage buckets, RLS policies, auth profile trigger, indexes, and RPC functions.
3. Create twelve fictional test users in **Authentication → Users** (for local Supabase, email confirmation can be disabled). Use fictitious test addresses and passwords that are shared with the instructor out of band. The auth trigger creates their employee profiles. The seed promotes account 1 to manager, account 2 to warehouse keeper, account 3 to procurement, and keeps accounts 4–12 as employees. No credentials are stored in this repository.
4. Run `supabase/seed.sql` only after those Auth users exist. The seed is deterministic and uses fictional names, contacts, stock, and history. It creates three warehouses, eight categories, 100 products, 180 balances, 12 suppliers, 500 base movements plus matched order/request receipts and issues, 25 orders / 75 lines, six inventory sessions / 60 lines, and 30 requests / 60 lines. In local development, start/reset the stack with `supabase db reset --no-seed`, create users in Studio, then run `psql "postgresql://postgres:postgres@localhost:54322/postgres" -f supabase/seed.sql` (or paste the seed into SQL Editor). Automatic seeding is disabled so Auth users are not required before the migration can run.
5. Apply any later migration in `supabase/migrations` after the initial schema migration; the workflow migration adds supplier management and atomic multi-product inventory submission.
6. Generate and upload the 30 product images with the public key and a normal authenticated account:

   ```powershell
   py scripts/product_images.py
   $env:SUPABASE_URL = 'https://YOUR_PROJECT.supabase.co'
   $env:SUPABASE_ANON_KEY = 'YOUR_PUBLIC_ANON_KEY'
   py scripts/product_images.py --upload
   ```

   The script prompts for the account password without saving it. RLS restricts uploads to the product-image or receipt buckets and permitted roles. Product image paths in the seed match `products/SC-001.svg` through `SC-030.svg`.

## Run the app

```powershell
cd StockControl
flutter pub get
flutter run -d chrome --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co --dart-define=SUPABASE_ANON_KEY=YOUR_PUBLIC_ANON_KEY
```

The same compile-time defines work for the Android and Windows targets:

```powershell
flutter run -d windows --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
flutter run -d android --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
```

Build Web with `flutter build web --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...`. Configure the deployed origin in Supabase Auth URL settings. Publish `build/web` to GitHub Pages or Vercel and configure SPA fallback as needed.

## Schema and access

`profiles`, `warehouses`, `warehouse_access`, `categories`, `products`, protected `product_costs`, `stock_balances`, immutable `stock_movements`, suppliers, purchase orders/items, requests/items, inventory sessions/items, and `audit_log` form the data model. All money and quantities use `numeric`; SKU, barcode, product/warehouse, and operation IDs are unique. Database checks reject negative balances and invalid quantities/statuses.

The Flutter client uses only the public anon key. RLS scopes balances, operations, and requests by authenticated user, role, and warehouse membership. Employee policies cannot select `product_costs`; only manager/procurement roles can read that table. Roles are assigned by a privileged operator/seed, never by a self-service profile update. Stock edits go through `perform_stock_operation`, which checks role/access, locks balance rows, blocks insufficient stock, and commits transfer legs together. The operation UUID makes retry requests idempotent. Inventory approval checks captured balance versions and becomes a no-op after approval. Recommendations use actual issue/write-off activity over the last 30 calendar days (including zero-use days in the denominator) and subtract open purchase quantities.

## Roles and workflows

- **Manager:** dashboard and cost metrics, staff/access review, operation history, inventory approval.
- **Warehouse keeper:** product balances, stock receipt/issue/write-off/return/transfer, inventory sessions.
- **Procurement:** supplier and purchase order views and purchasing recommendations.
- **Employee:** request history and request creation through the `create_request` RPC.

The manager dashboard supports warehouse selection and 7/30/90-day movement periods. Managers can update another staff member's role, active state, and warehouse permissions; the server enforces the manager-only change atomically. Procurement and managers can create and edit suppliers. Purchase orders support multiple product lines and partial receipts. Keepers can count multiple products in one inventory session; submission is atomic and managers approve adjustments. Catalogue/balances, operation history, suppliers, orders, requests, team, and inventory lists are live PostgREST reads. Realtime balance, request, and movement changes trigger a server refresh; failed calls show an error and do not report success. On narrow layouts the app switches to a bottom bar; desktop uses a side rail.

Useful RPCs for workflows not yet exposed as a complete guided UI flow:

- `create_request` → `review_request` → `issue_request`
- `create_purchase_order` → `receive_purchase_item`
- `submit_inventory_counts` → manager `approve_inventory` (atomic multi-product count submission)
- `purchase_recommendations` and `dashboard_metrics`

## Verification

```powershell
flutter analyze
flutter test
flutter build web
```

`test/reorder_math_test.dart` checks the 30-day demand formula, safety stock, incoming orders, discrete rounding, fractional units, zero floor, and quantity validation. GitHub Actions runs analyze, tests, and a Web build on pushes and pull requests. A separate platform workflow compiles release APK and Windows desktop targets on pull requests.

For database acceptance checks, try concurrent issues against a low balance (only one can commit), repeat the same operation UUID, transfer between warehouses, approve one inventory session twice, inspect costs as an employee through PostgREST, and confirm a movement from one client refreshes the other. No live Supabase URL or credentials are committed; configure a project before these integration checks.

Run the read-only schema check and authenticated RLS smoke test against a migrated and seeded local project:

```powershell
psql "postgresql://postgres:postgres@localhost:54322/postgres" -v ON_ERROR_STOP=1 -f supabase/tests/stockcontrol_smoke.sql
psql "postgresql://postgres:postgres@localhost:54322/postgres" -v ON_ERROR_STOP=1 -f supabase/tests/rls_authenticated_smoke.sql
```

See [`docs/acceptance-checklist.md`](docs/acceptance-checklist.md) for a complete role-by-role manual walkthrough.
