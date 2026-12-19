# QR / Payment Instrument management: build checklist

Last updated: 2026-12-20. Tick items as they are finished.

## Problem (why this exists)
Vendors send QR codes / bank details that each accept a fixed max amount. Staff distribute them
to retailers via WhatsApp; receipts come back in personal chats, get forwarded to an accountant
group, are ledgered, then must be sent back to the vendor. Failures: staff forget receipts,
accountant misses receipts while scrolling, nobody can see the remaining balance of a QR, and
nobody knows which retailers hold a QR when it has to be stopped.

## Vocabulary
- **PI**: payment instrument (QR or bank account).
- **PIR**: payment instrument receipt, a batch of receipt images from one customer.
- **PI repository**: any Matrix room marked as where PIs are posted (today "JTC Personal").
- **PIR repository**: any Matrix room marked as where receipt batches are posted (today "JTC Payments").

## Decisions already made (do not re-ask)
- Stack: FluffyChat fork (package `compose`) on Synapse with the mautrix-whatsapp bridge, plus Supabase.
- Login order: Supabase sign in first, then Matrix. One Supabase account per person
  (email + password), never shared. Policies use `auth.uid()`. No edge function.
- Roles (a user can hold several): `qr_manager`, `accountant`, `admin`. `admin` passes every check.
  `qr_manager` creates PIs and forwards receipts. `accountant` marks receipts Done.
- Repository rooms are configurable by `admin`, not hard-coded. A PIR repository is linked to the
  PI repositories it serves; its picker lists only PIs from those.
- PI name: `Vendor (₹max) (creation date)`, frozen at creation; ` #2` suffix on collision.
- PI states: `active`, `expired` (soft, badge only, still selectable), `full`, `stopped`.
  "Open" = not stopped and received < max. Reopening is allowed (qr_manager/admin), audited.
- A late receipt may still be recorded against an inactive PI; it is flagged, never blocked.
- Balance = Confirmed (accountant pressed Done) + Pending (entered by staff when forwarding).
- Receipt batch = one customer/retailer, N images, ONE total amount entered after PI selection.
  Several PIs selected means the total is split per PI. PI selection is optional.
- Every image sent into a repository room asks first: PIR / PI / normal message.
- Images sent straight from the WhatsApp app have no database row: they show as "Untagged" and can
  be converted. The database row (keyed by Matrix event id) is the source of truth, not the event.
- Matrix events carry hidden metadata under a namespaced key (e.g. `com.jtc.payment_instrument`);
  the WhatsApp bridge drops it, so captions must be human readable.
- Scale: about 30 PIs and 200 receipts a day.

## Phase 1: PIs and balances
- [x] Supabase schema: roles, repository rooms, PIs, balances view, stop/reopen functions, RLS, audit log
      (`supabase/migrations/20261220000000_qr_management.sql`, tested on a scratch Postgres)
- [x] Schema also holds receipt batch tables for later phases
- [ ] **Apply the migration to the cloud project** (user runs `supabase db push`)
- [ ] Create the first admin row in `user_roles` (needs the admin's Supabase user id)
- [x] Supabase login screen + gate before the Matrix login, offline escape after a connection error
- [x] Roles loaded after sign in (`SupabaseService.roles`)
- [ ] Widget test for the login screen written (`test/supabase_login_test.dart`) but **not yet run**
- [ ] Real sign in verified against the cloud project (URL known, needs a staff account)
- [ ] Show the real failure reason on the login screen (timeout vs bad key vs DNS), not one generic message
- [ ] Investigate debug assertion "unfinished batch edits" (EditableText dispose) seen once at startup
- [ ] Data layer: PI model, repository (list, create, stop, reopen, balances)
- [ ] Entry point: a QR tab/button in the chat list, visible only with a role
- [ ] PI list screen: filter (active/full/expired/stopped), search, progress bar, expiry badge
- [ ] PI detail screen: image, vendor, balance, payments, audit history, Stop / Reopen
- [ ] Admin setting: mark a room as PI or PIR repository, link PIR to PI repositories
- [ ] PI composer: long-press an image in a chat, "Send as Payment Instrument"
      (vendor and phone prefilled from the chat contact, max amount, optional expiry)
- [ ] Composer posts a readable caption plus hidden metadata and creates the database row
- [ ] "Always ask" sheet when sending an image into a PI repository
- [ ] Convert an untagged image in a PI repository into a PI

## Phase 2: Distribution and lifecycle
- [ ] Assign a PI to a retailer (retailer from WhatsApp contacts)
- [ ] "Who holds this PI" list on the detail screen
- [ ] Stop flow: stop with reason, show retailers to notify, warn on new assignments
- [ ] Expiry indicators everywhere a PI appears (soft, never blocks)
- [ ] Reopen with new max / expiry

## Phase 3: Receipts
- [ ] "Always ask" sheet in a PIR repository: PIR or normal message (camera, gallery, forward)
- [ ] Multi-select images, one batch screen: retailer (prefilled), PI or vendor picker, total amount
- [ ] Vendor picker lists only vendors with an open PI; split amounts across several PIs
- [ ] Post the batch with a readable caption and hidden metadata; create batch, images, pending allocations
- [ ] Untagged images in a PIR repository: badge and "Convert to receipt"
- [ ] Accountant swipe view (all unprocessed batches, Skip / Done) showing retailer, vendor, amount
- [ ] Done: confirm allocations (accountant may correct the amount), add the reaction on every image
- [ ] Auto-forward the batch to the vendor's chat, with retry and an "unsent" list
- [ ] Flag "paid after expiry" and over-payment warnings

## Phase 4: Reports and extras
- [ ] Daily mismatch report (receipts not sent, PIs with unconfirmed pending money)
- [ ] OCR of amount / UTR from receipt screenshots, duplicate detection (optional)
- [ ] Translations for the new screens (currently hard-coded English)

## How to run on the emulator
Needs `SUPABASE_URL` and `SUPABASE_ANON_KEY` from `.env` (the publishable key only; never ship the
service-role key):

    flutter run -d emulator-5554 --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...

Without a key the Supabase login is skipped and the app behaves as before. A Supabase on the Mac is
`http://10.0.2.2:PORT` from the emulator.
