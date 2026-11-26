# StockControl acceptance checklist

Use a disposable Supabase project and the fictional accounts/data from `supabase/seed.sql`. Run each check on a fresh database when checking the seed. Do not use real customer data or share credentials in an Issue.

## Roles and access

- [ ] Manager sees dashboard metrics, costs, team, pending requests, and inventory approvals.
- [ ] Procurement can read suppliers, orders, incoming quantities, and purchase recommendations.
- [ ] Warehouse keeper can perform stock operations only in assigned warehouses.
- [ ] Employee can create a request and sees only their own request history.
- [ ] Employee cannot read `product_costs` or change their own role.

## Stock operations

- [ ] Receipt increases one balance and records an immutable movement; retrying the same operation UUID changes stock once.
- [ ] Issue and write-off fail when quantity exceeds available stock; write-off requires a reason.
- [ ] A return cannot exceed the quantity issued in the linked movement.
- [ ] A transfer decreases the source and increases the destination in one transaction; insufficient source stock changes neither.
- [ ] A receipt image is stored in the private `receipts` bucket and attached to the movement.

## Requests and purchasing

- [ ] Approving a request does not change stock; issuing it does, and a second issue attempt fails.
- [ ] Receiving an order item updates received quantity, order status, balance, and movement together.
- [ ] Retrying a receipt with the same operation UUID does not double-count stock.
- [ ] Recommendations use 30 calendar days, count zero-use days, exclude transfers, include open incoming quantities, and round piece items up.

## Inventory and synchronization

- [ ] A keeper records and submits a count; manager approval creates the required adjustment movements once.
- [ ] A balance changed after counting causes approval to detect a version conflict.
- [ ] A movement made on another client appears after Realtime notification or reconnect refresh.
- [ ] Disconnecting during a write never shows success unless the server confirmed it; reconnect and refresh before retrying.
- [ ] Web and Android can scan a barcode; Windows uses manual product selection.

## Build verification

- [ ] `flutter analyze` and `flutter test` pass.
- [ ] Web, Android, and Windows release builds complete on their supported build hosts.
