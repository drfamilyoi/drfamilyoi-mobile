# R3 SRS: updates of 25/11/2026 (DFOI-102 to 106)

Paste each section into the R3 Google Doc as suggestions. Every fact here comes from the code on `mobile/dev` plus
branch `feat/orders-app`, from migrations 130/136/138, and from the live database (read-only, 25/11). Nothing is
from memory.

Scope: medicine sales as built (DFOI-455 to 464), family deputy (DFOI-439), the cron jobs, Sentry (DFOI-447),
Redis cache.

---

## A. Corrections to text already in R3

Parts of R3's medicine-sales use cases (2.2.2 rows 119–135, and 3.1.4 rows 29–30) were written before the module
was built, and the build differs. Fix the text, or mark those use cases as **future scope**. Khoa decides which.

| R3 place | Text now | What the system does (25/11) | Source |
|---|---|---|---|
| UC 119 "Add Product to Cart" | "A cart and an order contain medicines from only one pharmacy." | The user does not choose a pharmacy. The cart holds 1–30 drugs from the national drug dictionary, and the order goes to a routing queue: first the pharmacist who last consulted the user (if on duty), then other on-duty pharmacists by rating. An order that is not accepted within 5 minutes (`platform_settings.order_accept_minutes`) moves to the next pharmacist. | 136 `order_create`, `order_route_next`, `claim_order_timeouts` |
| UC 122 "Checkout & Pay Order" | Pay at checkout | Sending the cart creates an order **without a price** ("Giá do nhà thuốc báo sau khi nhận đơn"). The pharmacist accepts it, then sets a price per line and a delivery fee. Only then can the user pay (VNPay / MoMo / PayOS, online only). | 136 `order_price`, S65, S66 |
| UC 126 "Cancel Order" | "while it is still Pending confirmation" | The user can cancel at any time **before payment** (Pending, Accepted, Awaiting payment). After payment the order cannot be cancelled; the user files a complaint instead. | 136 `order_cancel` (`conflict: a paid order cannot be cancelled`) |
| UC 127 "Re-order Medicine" | — | Not built. | — |
| UC 129 "Send Product Card" | Pharmacist sends a medicine card in chat | Not built as a product card. The pharmacist can propose a **substitute** for an out-of-stock line; the user accepts or refuses it on the order screen or on the card pinned above the order chat (DFOI-464). | 138 `order_substitute_propose` / `_answer` |
| UC 131/133 "Confirm Order" / "Update Order Status" | Pending → Delivering, set by the pharmacist | Statuses are `PENDING → ACCEPTED → AWAITING_PAYMENT → SHIPPING → DELIVERED`, plus `CANNOT_FULFIL` and `CANCELLED`. Payment moves the order to SHIPPING automatically. Only the user moves it to DELIVERED ("Đã nhận hàng"). | 136 |
| UC 134 "Reject Order" | Reject with reason; payment refunded | Before payment the pharmacist marks the order "Không xử lý được" with a required reason (`CANNOT_FULFIL`). The user may then transfer it to another pharmacist ("Chuyển nhà thuốc khác"). A late payment on a closed order is refunded automatically. | 136 `order_refuse`, `order_transfer` |
| 3.1.4 row 29 "Order Payment & Revenue Split" / UC 78 | "adds the remaining amount to the Pharmacist's monthly payout" | Order money does **not** go into the monthly payout. Each paid order makes one `order_payouts` row: 5% commission (`order_commission_rate`), 95% transferred to the pharmacist's verified bank account (simulated). With no verified account the status is `NO_ACCOUNT`. | 136 `confirm_order_payment`, test136 "AC4: tiền đơn không vào bảng lương" |
| 3.1.4 rows 29/30, system function names | `OrderPaymentService`, `OrderReceiptHandler` | These classes do not exist. Use `OrderService` + `confirm_order_payment` (database function) and `order_received` (database function). | BE `service/OrderService.java` |
| 3.1.4 row 9 "OTP Delivery" | "there is no Redis" | Redis exists since 24/11 (Render Key Value `drfamilyoi-cache`), but **not** for OTP: it caches the pharmacist list (30 s), drug/food lookups (24 h), the AI 30-messages-per-hour counter and consultation history (30 s). OTP is unchanged. | BE `docs/redis.md` |

---

## B. DFOI-102 · 3.1.1 Screens Flow: "Mobile App - Medicine Sales"

Add two diagrams after the Pharmacist screen flow. PNGs: `flow-user.png`, `flow-pharmacist.png` (sources `.mmd`
next to them).

User flow:

```mermaid
flowchart LR
  S14[S14 Home] --> S66L[S66 Đơn thuốc của tôi]
  S66L -->|Mua thuốc| S63[S63 Mua thuốc<br/>search drug dictionary]
  S63 -->|tap a drug| S64[S64 Drug detail<br/>Thêm vào giỏ]
  S64 -->|Giỏ thuốc| S65[S65 Giỏ thuốc<br/>who uses it, delivery, note]
  S63 -->|Giỏ thuốc| S65
  S65 -->|interaction check, Gửi cho dược sĩ| S66D[S66 Order detail]
  S66L -->|tap an order| S66D
  S66D -->|Nhắn nhà thuốc| CHAT[Order chat<br/>substitute card pinned]
  S66D -->|Chọn thuốc này / Không đồng ý| S66D
  S66D -->|Thanh toán| PAY[Payment page<br/>VNPay / MoMo / PayOS]
  PAY --> S66D
  S66D -->|Đã nhận hàng| S66D
  S66D -->|Khiếu nại| S42[S42 Complaint]
  PUSH((Order push)) -.-> S66D
```

Pharmacist flow:

```mermaid
flowchart LR
  P11[P11 On duty] -->|Đơn thuốc| P59[p59 Order inbox<br/>6 status tabs]
  P59 -->|tap an order| P59D[p59 Order detail]
  PUSH((Order push)) -.-> P59D
  P59D -->|Nhận đơn| P19[p19 Order chat]
  P59D -->|Nhắn khách| P19
  P59D -->|Thay thuốc| PICK[Drug dictionary picker]
  PICK --> P59D
  P59D -->|Lên đơn| P60[p60 Price the order]
  P60 -->|Gửi giá cho khách| P59D
  P59D -->|Không xử lý được / Huỷ đơn<br/>reason required| P59D
```

---

## C. DFOI-103 · 3.1.2 Screen Descriptions: rows to add (after #44)

| # | Feature | Screen | Description |
|---|---|---|---|
| 45 | Medicine Sales | Buy Medicine (S63) | Searches the national drug dictionary (prescription and non-prescription drugs) by name or active ingredient to pick drugs to buy. No prices are shown: "Giá do nhà thuốc báo sau khi nhận đơn". A cart button shows the number of drugs in the cart. |
| 46 | Medicine Sales | Drug Detail to Buy (S64) | Drug detail from the dictionary with "Thêm vào giỏ" and a quantity. The cart holds at most 30 different drugs. |
| 47 | Medicine Sales | Cart (S65) | Lists the drugs and quantities. The user chooses who will use them ("Ai sẽ dùng thuốc?": self, or, for a Family Host, a member of the group), delivery or pickup, the delivery address (pre-filled from the profile) and a note for the pharmacy. "Gửi cho dược sĩ" first runs the drug interaction check against the medicines that person already takes. If there is a conflict, a sheet shows it with "Vẫn gửi" and "Sửa giỏ". Sending charges nothing. |
| 48 | Medicine Sales | My Orders & Order Detail (S66) | Lists the user's orders with code (DHxxxxxx), status and total. The detail shows the pharmacy, who the drugs are for, delivery, each line with its price, the delivery fee and total, and the status history. Actions depend on the status: pay, cancel before payment, transfer to another pharmacy (when the pharmacy could not fulfil it), "Đã nhận hàng" while shipping, complaint after payment, "Nhắn nhà thuốc" (order chat). When the pharmacist proposes a substitute, a card shows "<old drug> → <new drug> × qty" with "Chọn thuốc này" (re-runs the interaction check first) and "Không đồng ý". The screen reloads when an order push arrives. |
| 49 | Pharmacist Workspace | Order Inbox & Detail (p59) | The pharmacist's orders in six tabs: Chờ xác nhận, Đang soạn, Chờ thanh toán, Đang giao, Đã giao, Đã huỷ. Detail: customer, who uses the drugs, delivery, lines and note. Actions: "Nhận đơn" (opens the order chat), "Thay thuốc" on a line (pick a substitute from the dictionary, with quantity and note), "Lên đơn", "Nhắn khách", "Không xử lý được" / "Chuyển nhà thuốc khác" and "Huỷ đơn" (both need a reason). "Lên đơn" is disabled while a substitute waits for the customer. |
| 50 | Pharmacist Workspace | Price the Order (p60) | One row per line: sell / don't sell toggle and unit price (VND), then the delivery fee (delivery orders only). "Gửi giá cho khách" sends it, and the server computes the subtotal and total. The footnote says the pharmacy receives 95% after the customer pays (5% platform fee). |

Changes to existing rows:

| # | Change |
|---|---|
| 4 Family Link & Members | Add at the end: "The Host can make a member a **deputy** (shield button on S52). A deputy sees the deputy badge on S11 and can view and edit other members' medicines (where that member allows editing), and invite or revoke invites. Only the Host can remove members, disband the group, change plan switches or set deputies." |
| 25 Notification Center | Add "orders" to the list of notification kinds. |

Rules for 5.1 Business Rules (add if R3 lists rules per feature):

- An order has 1–30 lines, each with a dictionary drug and a quantity. The same drug cannot appear twice.
- Only a Family Host can buy for a member of their own group (`forbidden` otherwise).
- The app never sends an amount. Unit prices are typed by the pharmacist, and the server computes the totals.
- A user cancels only before payment. A pharmacist cancels or refuses only with a reason.
- A substitute must be answered before the order can be priced. Changing the order status clears any pending substitute.
- A paid order pays the pharmacy per order (95%), outside the monthly payout.
- When the user confirms receipt, the drugs are added to the medicine list of the person they were for, without reminder times.

---

## D. DFOI-104 · 3.1.3 Screen Authorization: rows to add / change

The matrix has columns GUEST, MEMBER, HOST, PHARMACIST, ADMIN. A deputy is a MEMBER with extra rights, so mark
deputy rows "X (deputy)" in the MEMBER column instead of adding a column. If the team prefers a DEPUTY column,
the same rows apply.

| Screen / action | GUEST | MEMBER | HOST | PHARMACIST | ADMIN |
|---|---|---|---|---|---|
| **Medicine Sales** | | | | | |
| Search drugs to buy (S63) and view drug detail (S64) | | X | X | | |
| Add, remove or change quantity in cart (S65) | | X | X | | |
| Send the cart to a pharmacist (with interaction check) | | X | X | | |
| Buy for a member of my family group | | | X | | |
| View My Orders & order detail (S66) | | X | X | | |
| Cancel order before payment | | X | X | | |
| Transfer order to another pharmacy (after "cannot fulfil") | | X | X | | |
| Accept or refuse a substitute | | X | X | | |
| Pay an order | | X | X | | |
| Confirm order received | | X | X | | |
| Order chat with the pharmacy | | X | X | X | |
| **Order Management (pharmacist)** | | | | | |
| View order inbox by status tab (p59) | | | | X | |
| Accept an order | | | | X | |
| Propose a substitute for a line | | | | X | |
| Price the order: per-line price, sell or not, delivery fee (p60) | | | | X | |
| Mark "cannot fulfil" or cancel, reason required | | | | X | |
| **Family deputy (DFOI-439)** | | | | | |
| Set or unset a deputy (S52) | | | X | | |
| View other members' medicines, schedules and logs | | X (deputy) | X | | |
| Add or edit another member's medicine (when that member allows editing) | | X (deputy) | X | | |
| Invite by code or email, revoke the group's invites | | X (deputy) | X | | |
| Remove a member, disband the group, plan switches, missed-dose alert time, sections | | | X | | |

Remove or mark as future scope: "Re-order medicine" (row 537), "Update order status (Delivering / ready for
pickup)" (row 566). Change "Cancel order while Pending confirmation" (536) to "Cancel order before payment".

---

## E. DFOI-105 · 3.1.4 Non-Screen Functions: rows to add (after #30)

Live `cron.job` on 25/11 has 14 jobs. Rows 2, 18, 21–26 already cover most of them. These are missing:

| # | Feature | System Function | Description |
|---|---|---|---|
| 31 | Order Routing Timeout | `OrderService.timeouts` (POST /jobs/orders/routing, cron `orders-routing` every minute) | Moves an order that the current pharmacist has not accepted within 5 minutes to the next pharmacist in the queue (last-consulted pharmacist first, then on-duty pharmacists by rating, never the same pharmacist twice). If nobody is left, the order closes as "Chưa có nhà thuốc nhận" and the user is notified. |
| 32 | Order Notifications | `OrderService.send` + `FcmClient` + `Inbox` | Every order event (new, accepted, priced, substitute proposed/answered, cannot fulfil, unassigned, paid, cancelled, delivered) is pushed on the Android channel "Đơn thuốc" (`orders`) with the order id and the recipient's role. One inbox row per person, also for a person with no device. Tapping opens p59 (pharmacist) or S66 (user). |
| 33 | Substitute Guard | `orders_substitute_guard` (database trigger) | Blocks pricing while a substitute is waiting for the customer, and clears pending substitutes whenever the order status changes. |
| 34 | Error & Performance Monitoring | Sentry (`dfoi-mobile`, `dfoi-api`, `dfoi-web`) | The app, the backend and the admin web report unhandled errors and request traces to Sentry. Request bodies, headers, query strings, cookies, chat and AI text are removed before sending, and the user is identified by uuid and role only. Disabled when no DSN is configured. |
| 35 | Scheduled Job Monitoring | `JobRun` + Sentry Cron Monitors | The payouts, reminders and plan-calls jobs check in to Sentry on every run, so a failed, late or missing run raises an alert. |
| 36 | Response Cache | Redis (Render Key Value `drfamilyoi-cache`) | Caches the pharmacist directory (30 s), drug and food lookups for the AI (24 h), consultation history (30 s per user) and counts the AI's 30 messages per hour. If Redis is missing or down, everything works without the cache. |
| 37 | Cron Log Cleanup | `purge-cron-run-details` (pg_cron, daily 03:00 UTC) | Deletes `cron.job_run_details` rows older than one day, so the scheduler's log (six jobs run every minute, so about 10,000 runs a day) does not fill the database. |

---

## F. DFOI-106 · 3.1.5 ERD: Medicine Sales

Draw a separate "Medicine Sales" Chen diagram; don't redraw the full ERD. Entities and relationships (live FKs,
25/11):

- **users** 1 — n **orders** (buyer, `orders.user_id`). The member the order is for is a second relationship, `for_member_id` (0..1).
- **users** (pharmacist) 1 — n **orders** (current holder, `orders.pharmacist_id`, 0..1).
- **orders** 1 — n **order_items**. **commercial_drugs** 1 — n **order_items**.
- **orders** n — n **users** (pharmacist) through **order_pharmacy_history** (one row per pharmacist the order was routed to, with outcome and reason).
- **orders** 1 — 1 **consultation_sessions** (the order chat, `orders.session_id`; the session also points back with `order_id`).
- **orders** 1 — 0..1 **order_payouts**. **payments** 1 — 1 **order_payouts**. **payout_accounts** 1 — n **order_payouts**.
- **orders** 1 — n **payments** (`payments.order_id`, purpose `ORDER`). **orders** 1 — n **reports** (`reports.order_id`).
- **pharmacist_profiles** 1 — 1 **pharmacies** (one pharmacy per pharmacist, `pharmacies.pharmacist_id`).

Entities Description, rows to add:

| # | Entity | Description |
|---|---|---|
| 62 | orders | A medicine order: buyer, the family member it is for, the pharmacist holding it, the order chat, status (PENDING, ACCEPTED, AWAITING_PAYMENT, SHIPPING, DELIVERED, CANNOT_FULFIL, CANCELLED), delivery or pickup with address and fee, subtotal and total computed by the server, note, cancel reason and the time of each step. |
| 63 | order_items | One line of an order: dictionary drug, name, quantity, unit price set by the pharmacist, whether the pharmacy sells it, and a substitute proposed by the pharmacist that waits for the customer's answer. |
| 64 | order_pharmacy_history | Each pharmacist an order was routed to, when, and how it ended (ACCEPTED, REFUSED, TIMEOUT, TRANSFERRED, CANCELLED, DELIVERED) with the reason. An order never goes back to the same pharmacist. |
| 65 | order_payouts | The per-order transfer to the pharmacy after payment: gross amount, 5% commission, net amount, bank account snapshot and status (PAID or NO_ACCOUNT). |
| 66 | pharmacies | The pharmacy of a pharmacist (name, address, phone, GPP number, logo), declared at registration. |
| 67 | ai_flagged_messages | AI chat questions an Admin should look at: a misuse question caught by the backend's safety rule (`RULE`, e.g. drugging someone) or one Gemini refused (`PROVIDER`). Keeps its own copy of the question, the reason and the model, and the Admin's review note. |

Remove `pharmacist_fee_change_requests` (dropped by migration 134 on 24/11). Also add to `family_relationships`:
"`is_deputy`: the member is the group's deputy (DFOI-439)".
