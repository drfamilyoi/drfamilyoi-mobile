# R4 SDD: updates of 25/11/2026 (DFOI-176, 177, 178 / 180 / 181)

Paste as suggestions into the R4 Google Doc. Facts come from the live database (read-only, 25/11), the migrations
and the code on `mobile/dev`, BE `dev` and the feature branches `feat/orders-app`, `feat/order-substitutes` and
`feat/sentry`. Diagrams are Mermaid: paste each block into https://mermaid.live, then export PNG (or render them
with `npx @mermaid-js/mermaid-cli`).

---

## 1. System Design (DFOI-176)

### 1.1 System Architecture: text changes

| Paragraph | Change |
|---|---|
| 1. User Role, Family Host | Add: "can name a deputy who helps manage other members' medicines and invites, and can order medicine for a member." |
| 1. User Role, Family Member | Add: "orders medicine from a pharmacist and confirms receipt." |
| 1. User Role, Pharmacist | Add: "receives medicine orders, prices them and proposes substitutes, and is paid per order (95%)." Replace "set their consultation fee (subject to Admin approval)" with "sets their own consultation fee (free or up to 50,000 VND)" (migrations 131–134 removed the fee-change approval). |
| 3. Backend Layer, pg_cron | The scheduled-work list becomes: "reminders, missed doses, doses taken, expiries, payment reconciliation, refunds, monthly payouts, plan-call timeouts, booking reminders, pharmacist application prechecks and medicine-order routing". |
| 5. Store Data | "(65 tables)" → "(71 tables)". Add a bullet: "Redis (Render Key Value `drfamilyoi-cache`): cache for the pharmacist directory (30 s), drug and food lookups (24 h), consultation history (30 s per user) and the AI 30-messages-per-hour counter. Optional: without it the system works uncached." |
| 6. Deployment & Infrastructure, Sentry | Replace with: "Sentry (sentry.io, three projects: `dfoi-mobile`, `dfoi-api`, `dfoi-web`): unhandled errors, request traces across app → backend, and cron monitors for the payouts, reminders and plan-calls jobs. Request bodies, headers, query strings, cookies, chat and AI text are removed before sending; users are identified by uuid and role only." |
| 6. Deployment & Infrastructure, Render | Add: "and the Redis cache as a Render Key Value instance." |

### 1.2 Package Diagram: additions

Add these packages/classes to the existing diagrams (or draw the three blocks below as a separate "Medicine Sales
and Observability" package diagram).

```mermaid
classDiagram
  namespace Mobile_lib_features {
    class orders_order_api["features/orders/order_api.dart"] {
      Order, OrderItem, OrderSubstitute
      OrderApi, PharmacistOrderApi, HttpOrderApi
      orderPushes
    }
    class orders_cart["features/orders/cart.dart"] {
      Cart (max 30 lines)
    }
    class observability["core/observability/sentry_setup.dart"] {
      configureSentry, scrubEvent, scrubBreadcrumb
      bindSentryUser
    }
  }
  namespace Mobile_lib_screens {
    class screens_orders["screens/orders/"] {
      shop.dart: S63Shop, S64DrugToBuy, S65Cart
      s66_orders.dart: S66OrderList, S66OrderDetail
      order_substitutes.dart: OrderSubstituteCards
    }
    class pharmacist_orders["pharmacist/screens/orders.dart"] {
      P59Orders, P59OrderDetail, P60PriceOrder
    }
  }
  screens_orders ..> orders_order_api
  screens_orders ..> orders_cart
  pharmacist_orders ..> orders_order_api
```

```mermaid
classDiagram
  namespace Backend_com_dfoi_drfamilyoi {
    class controller_OrderController["controller.OrderController"]
    class service_OrderService["service.OrderService"]
    class payment_OrderCheckoutService["payment.OrderCheckoutService"]
    class config_SentryConfig["config.SentryConfig"]
    class jobs_JobRun["jobs.JobRun (Sentry cron check-ins)"]
    class jobs_FcmClient["jobs.FcmClient"]
    class jobs_Inbox["jobs.Inbox"]
  }
  controller_OrderController --> service_OrderService
  controller_OrderController --> payment_OrderCheckoutService
  service_OrderService --> jobs_FcmClient
  service_OrderService --> jobs_Inbox
```

Admin web (`drfamilyoi-frontend/src`): add `sentry.js` and `sentryScrub.js` next to `main.jsx`.

---

## 2. Database Design (DFOI-177)

### 2.1 ERD

Replace the §2 ERD image (it still shows the 01/11 version). Start from Drive `DFOI_ERD_2.drawio` (Thịnh, 17/11)
and add the six tables below with their foreign keys, then export `DFOI_ERD_3.png`. Relationships to draw:

- `orders.user_id`, `orders.for_member_id`, `orders.pharmacist_id`, `orders.cancelled_by` → `users`
- `orders.session_id` → `consultation_sessions`; `consultation_sessions.order_id` → `orders`
- `order_items.order_id` → `orders`; `order_items.commercial_drug_id` → `commercial_drugs`
- `order_pharmacy_history.order_id` → `orders`; `.pharmacist_id` → `users`; `.session_id` → `consultation_sessions`
- `order_payouts.order_id` → `orders`; `.payment_id` → `payments`; `.pharmacist_id` → `users`; `.payout_account_id` → `payout_accounts`
- `payments.order_id`, `reports.order_id` → `orders`
- `pharmacies.pharmacist_id` → `pharmacist_profiles.user_id`
- `ai_flagged_messages.user_id`, `.reviewed_by` → `users`

Remove `pharmacist_fee_change_requests` (dropped by migration 134).

### 2.2 Table Descriptions: new rows (67–72)

Same layout as the existing rows: description, keys, then one line per column.

**67 · public.orders**: A medicine order sent by a user to a pharmacist through the routing queue. Statuses: PENDING, ACCEPTED, AWAITING_PAYMENT, SHIPPING, DELIVERED, CANNOT_FULFIL, CANCELLED. Every rule lives in database functions called by the backend; clients only read through RLS (owner, current pharmacist, or a pharmacist who held it before).
- Primary keys: id
- Foreign keys: user_id (users), for_member_id (users), pharmacist_id (users), session_id (consultation_sessions), cancelled_by (users)

id UUID PK: Primary key
code BIGINT NOT NULL: Order number shown as DHxxxxxx
user_id UUID NOT NULL FK: Buyer
for_member_id UUID FK: Family member the medicines are for (null = the buyer)
pharmacist_id UUID FK: Pharmacist currently holding the order
session_id UUID FK: Order chat (consultation session with free = true)
status TEXT NOT NULL DEFAULT 'PENDING': Order status
delivery_method TEXT NOT NULL: DELIVERY or PICKUP
delivery_address TEXT: Delivery address (DELIVERY only)
delivery_fee_vnd INTEGER NOT NULL DEFAULT 0: Delivery fee set by the pharmacist
subtotal_vnd INTEGER: Sum of the sold lines, computed by the server
total_vnd INTEGER: Subtotal + delivery fee, computed by the server
note TEXT: Customer's note for the pharmacy
cancel_reason TEXT: Why it was cancelled or could not be fulfilled
cancelled_by UUID FK: Who cancelled
routed_at TIMESTAMPTZ: When the current pharmacist received it (start of the 5-minute accept window)
priced_at TIMESTAMPTZ: When it was priced
paid_at TIMESTAMPTZ: When it was paid
delivered_at TIMESTAMPTZ: When the customer confirmed receipt
created_at TIMESTAMPTZ NOT NULL: Creation time
updated_at TIMESTAMPTZ NOT NULL: Last change

**68 · public.order_items**: One line of an order (1–30 per order, no drug twice).
- Primary keys: id
- Foreign keys: order_id (orders), commercial_drug_id (commercial_drugs)

id UUID PK: Primary key
order_id UUID NOT NULL FK: Order
commercial_drug_id UUID NOT NULL FK: Drug from the national dictionary
drug_name TEXT NOT NULL: Drug name at order time
quantity INTEGER NOT NULL: Quantity
unit_price_vnd INTEGER: Unit price typed by the pharmacist when pricing
available BOOLEAN NOT NULL DEFAULT true: false = the pharmacy does not sell this line

After migration 138 runs, add (substitute proposed by the pharmacist, waiting for the customer; cleared on any status change):
substitute_drug_id UUID FK (commercial_drugs): Proposed drug
substitute_name TEXT: Proposed drug name
substitute_quantity INTEGER: Proposed quantity
substitute_note TEXT: Pharmacist's note

**69 · public.order_pharmacy_history**: Every pharmacist an order was routed to. Unique (order, pharmacist): an order never goes back to the same pharmacist.
- Primary keys: id
- Foreign keys: order_id (orders), pharmacist_id (users), session_id (consultation_sessions)

id UUID PK: Primary key
order_id UUID NOT NULL FK: Order
pharmacist_id UUID NOT NULL FK: Pharmacist
session_id UUID FK: Order chat opened for this pharmacist
routed_at TIMESTAMPTZ NOT NULL: When it was routed to this pharmacist
closed_at TIMESTAMPTZ: When this pharmacist stopped holding it
outcome TEXT: ACCEPTED, REFUSED, TIMEOUT, TRANSFERRED, CANCELLED, DELIVERED
reason TEXT: Reason given when refusing or cancelling

**70 · public.order_payouts**: Per-order transfer to the pharmacy after payment. Order money is not part of the monthly payout.
- Primary keys: id
- Foreign keys: order_id (orders), payment_id (payments), pharmacist_id (users), payout_account_id (payout_accounts)

id UUID PK: Primary key
order_id UUID NOT NULL FK: Order
payment_id UUID NOT NULL FK: Payment that paid it
pharmacist_id UUID NOT NULL FK: Pharmacist paid
gross_vnd INTEGER NOT NULL: Order total
commission_rate NUMERIC NOT NULL: Platform rate at payment time (platform_settings.order_commission_rate, 5%)
commission_vnd INTEGER NOT NULL: Platform commission
net_vnd INTEGER: Amount for the pharmacy (95%)
payout_account_id UUID FK: Verified bank account used
bank_name TEXT: Bank at payment time
account_last4 TEXT: Last 4 digits of the account
status TEXT NOT NULL: PAID (simulated transfer) or NO_ACCOUNT (no verified account)
transfer_ref TEXT NOT NULL: Transfer reference (MOCK-<order code>)
created_at TIMESTAMPTZ NOT NULL: Creation time

**71 · public.pharmacies**: The pharmacy a pharmacist belongs to (one per pharmacist), declared at registration (migration 131).
- Primary keys: id
- Foreign keys: pharmacist_id (pharmacist_profiles)

id UUID PK: Primary key
pharmacist_id UUID NOT NULL FK: Pharmacist
name TEXT: Pharmacy name
address TEXT: Address
phone TEXT: Phone
gpp_number TEXT: GPP certificate number
logo_path TEXT: Logo in storage
needs_admin_details BOOLEAN: The pharmacy's details are incomplete and Admin must fill them

**72 · public.ai_flagged_messages**: AI chat questions an Admin should review: caught by the backend safety rule (source RULE) or refused by Gemini (source PROVIDER). Keeps its own copy of the question because the app stores the chat history itself (migration 131).
- Primary keys: id
- Foreign keys: user_id (users), reviewed_by (users)

id UUID PK: Primary key
user_id UUID NOT NULL FK: User who asked
source TEXT NOT NULL: RULE or PROVIDER
reason TEXT NOT NULL: Rule name or Gemini's refusal code
message TEXT NOT NULL: The question (max 2,000 characters)
model TEXT NOT NULL DEFAULT '': Model that answered
created_at TIMESTAMPTZ NOT NULL: When it was flagged
reviewed_at TIMESTAMPTZ: When an Admin reviewed it
reviewed_by UUID FK: Admin
review_note TEXT: Admin's note

### 2.3 Columns to add to existing rows

The live database has these columns that R4's rows don't list (checked 25/11 against every row of §2).

| Table | Column (type) | Description |
|---|---|---|
| family_relationships | section CHARACTER VARYING | Sub-group label set by the host (e.g. Nhà nội, Trẻ em); null = "Chung". Display only (125) |
| family_relationships | is_deputy BOOLEAN NOT NULL DEFAULT false | The member is the group's deputy (130, DFOI-439) |
| family_invites | invited_by UUID FK users | Who sent the invite (host or deputy); the invite still belongs to the host (130) |
| pharmacist_applications | licence_issued_on DATE | Licence issue date |
| pharmacist_applications | precheck_status TEXT, precheck_detail JSONB, precheck_at, precheck_claimed_at TIMESTAMPTZ, precheck_acknowledged_by UUID FK users | Automatic application precheck: RUNNING / PASSED / NEEDS_REVIEW / FAILED, per-item details, timing, Admin acknowledgement of NEEDS_REVIEW (118) |
| pharmacist_applications | pharmacy_name, pharmacy_address, pharmacy_phone, pharmacy_gpp_number, pharmacy_logo_path TEXT | Pharmacy declared at registration (131) |
| pharmacist_profiles | is_clinical_reviewer BOOLEAN NOT NULL DEFAULT false | May assess clinical complaint cases |
| pharmacist_profiles | licence_issued_on DATE | Licence issue date |
| pharmacist_profiles | accepts_free_sessions BOOLEAN NOT NULL DEFAULT false | Receives free consultations from new customers (135) |
| pharmacist_profiles | consultation_setup_completed_at TIMESTAMPTZ, consultation_fee_version BIGINT NOT NULL DEFAULT 1 | Self-set fee setup and its version, used to lock the price a patient saw (132) |
| commercial_drugs | image_url TEXT | Product image |
| medication_logs | taken_by UUID FK users, taken_notified_at TIMESTAMPTZ | Who marked the dose taken, and when the "Đã uống" notification was claimed (117) |
| consultation_sessions | call_source TEXT, call_minutes SMALLINT | Which call pool paid for a plan session and its minute limit (098) |
| consultation_sessions | free BOOLEAN NOT NULL DEFAULT false | Free session: free consultation or an order chat (135/136) |
| consultation_sessions | order_id UUID FK orders | The order this chat belongs to (136) |
| consultation_sessions | consultation_mode TEXT, auto_voice BOOLEAN NOT NULL DEFAULT false | FREE / PLAN / PAID, and whether the call starts as voice automatically (133) |
| consultation_sessions | quota_finalized_at TIMESTAMPTZ | When the plan call was settled |
| consultation_bookings | consultation_mode TEXT | FREE / PLAN / PAID (133) |
| consultation_attachments | plan_request_id UUID FK plan_call_requests | Files attached to a plan-call request (110) |
| call_records | callee_device TEXT | Device that answered first (091) |
| call_records | ended_by UUID FK users | Who hung up (097) |
| subscription_packages | max_group_members INTEGER NOT NULL DEFAULT 6, yearly_price_vnd INTEGER, monthly_call_quota INTEGER NOT NULL DEFAULT 0, trial_calls INTEGER NOT NULL DEFAULT 0, max_call_minutes INTEGER NOT NULL DEFAULT 5, ai_daily_limit INTEGER NOT NULL DEFAULT 5, ai_weekly_limit INTEGER | Plan limits (095, 096, 102) |
| subscriptions | period TEXT NOT NULL DEFAULT 'MONTHLY' | MONTHLY or YEARLY (096) |
| payments | period TEXT | MONTHLY or YEARLY for plan payments |
| payments | plan_request_id UUID FK plan_call_requests | Paid quick-match request (130) |
| payments | order_id UUID FK orders | Order paid (purpose ORDER, 136). Update the `purpose` line to "SUBSCRIPTION, CONSULTATION or ORDER" |
| platform_settings | plan_call_rate_vnd INTEGER DEFAULT 20000, plan_call_long_rate_vnd INTEGER DEFAULT 40000 | Pharmacist pay per plan call (099) |
| platform_settings | kpi_pool_rate NUMERIC DEFAULT 0.05, kpi_weights JSONB, kpi_min_ratings INTEGER DEFAULT 10, kpi_min_rating NUMERIC DEFAULT 4.0 | KPI bonus settings (101) |
| platform_settings | repeat_complaint_threshold INTEGER DEFAULT 3, repeat_complaint_window_days INTEGER DEFAULT 30 | Repeat-complaint flag on a pharmacist |
| platform_settings | order_accept_minutes INTEGER DEFAULT 5, order_commission_rate NUMERIC DEFAULT 0.05 | Order routing window and commission (136) |
| pharmacist_payouts | approved_by UUID FK users, approved_at TIMESTAMPTZ | Admin approval of the monthly statement (101) |
| reports | priority CHARACTER VARYING DEFAULT 'NORMAL', resolved_at TIMESTAMPTZ, category TEXT, queue TEXT, assigned_to UUID FK users, target_pharmacist_id UUID FK users | Complaint triage: priority, category, queue, assignee, pharmacist concerned |
| reports | order_id UUID FK orders | Complaint about an order (136) |
| broadcasts | scheduled_at, updated_at, cancelled_at TIMESTAMPTZ, cancelled_by UUID FK users | Scheduled and cancelled broadcasts |
| plan_call_requests | free BOOLEAN NOT NULL DEFAULT false, consultation_mode TEXT, auto_voice BOOLEAN NOT NULL DEFAULT false | Free request, mode and auto-voice (133, 135) |

---

## 3. Detailed Design (DFOI-178)

### 3.2 Family & Health Profile Management: deputy (DFOI-439)

In the 3.2.1 class diagram, `FamilyRelationship` gets `isDeputy: boolean` and `FamilyInvite` gets `invitedBy: UUID`.
Add `setFamilyDeputy(rel, deputy)` to the family service (database function `set_family_deputy`, host only, others
get 42501 → 403) and `familyDeputies()` (everyone in the group). Add this line to the specification: "A deputy
(while still a member) can view other members' medicines, schedules, logs and prescription photos, add or edit them
when that member's `can_edit` is on, invite by code or email and revoke the group's invites. Only the host removes
members, disbands, changes plan switches, sections and the missed-dose time, or sets deputies. Missed-dose and
dose-taken pushes still go to the host only."

### 3.8 Medicine Sales (new section)

#### 3.8.1 Class Diagram

```mermaid
classDiagram
  class Order {
    UUID id
    long code
    UUID userId
    UUID forMemberId
    UUID pharmacistId
    UUID sessionId
    OrderStatus status
    DeliveryMethod deliveryMethod
    String deliveryAddress
    int deliveryFeeVnd
    Integer subtotalVnd
    Integer totalVnd
    String note
    String cancelReason
    bool hasPendingSubstitute()
  }
  class OrderItem {
    UUID id
    UUID drugId
    String name
    int quantity
    Integer unitPriceVnd
    bool available
  }
  class OrderSubstitute {
    UUID drugId
    String name
    int quantity
    String note
  }
  class OrderPharmacyHistory {
    UUID pharmacistId
    Instant routedAt
    Instant closedAt
    String outcome
    String reason
  }
  class OrderPayout {
    int grossVnd
    decimal commissionRate
    int commissionVnd
    int netVnd
    String status
  }
  class Cart {
    List~line~ lines
    add(drug, quantity)
    setQuantity(drugId, quantity)
    remove(drugId)
    clear()
  }
  class OrderApi {
    <<interface>>
    mine()
    detail(id)
    create(OrderDraft)
    cancel(id)
    transfer(id)
    received(id)
    checkout(id, gateway)
    answerSubstitute(id, itemId, accept)
  }
  class PharmacistOrderApi {
    <<interface>>
    pharmacistOrders()
    accept(id)
    refuse(id, reason)
    price(id, lines, deliveryFee)
    cancelWithReason(id, reason)
    proposeSubstitute(id, itemId, drugId, quantity, note)
  }
  class OrderController {
    POST /api/v1/orders
    GET /api/v1/orders
    POST .../cancel|transfer|received|checkout
    POST .../accept|refuse|price
    POST .../items/itemId/substitute
    POST .../items/itemId/substitute/answer
  }
  class OrderService {
    create() list() detail()
    accept() refuse() price()
    proposeSubstitute() answerSubstitute()
    timeouts()
    send(result)
  }
  Order "1" *-- "1..30" OrderItem
  OrderItem "1" o-- "0..1" OrderSubstitute
  Order "1" *-- "1..*" OrderPharmacyHistory
  Order "1" -- "0..1" OrderPayout
  Cart ..> OrderApi : create
  OrderApi ..> OrderController : HTTPS
  PharmacistOrderApi ..> OrderController : HTTPS
  OrderController --> OrderService
```

Class specifications:

| Class | Responsibility |
|---|---|
| Order | Read model of `orders` + `order_items` returned by `order_dto`. Status and totals come from the server only. |
| OrderItem / OrderSubstitute | One line, and the substitute waiting for the customer's answer (138). |
| Cart | In-memory cart of the app, at most 30 lines; cleared after a successful send. |
| OrderApi / PharmacistOrderApi | App clients of `/api/v1/orders` for the user and the pharmacist; never send an amount computed by the app. |
| OrderController | REST endpoints; reads the caller from the JWT. |
| OrderService | Calls the database functions (`order_create`, `order_accept`, `order_price`, `order_substitute_*`, `claim_order_timeouts`…) and sends the `pushes` they return on channel `orders`, writing one inbox row per recipient. |
| OrderCheckoutService | Opens the gateway payment for an AWAITING_PAYMENT order (`create_order_payment`). |

#### 3.8.2 Send an order and route it

```mermaid
sequenceDiagram
  actor U as User
  participant S65 as S65 Cart
  participant AI as POST /ai/medication-check
  participant API as OrderController/OrderService
  participant DB as order_create + order_route_next
  participant P as Pharmacist (FCM)
  participant CRON as pg_cron orders-routing
  U->>S65: Gửi cho dược sĩ
  S65->>AI: {names, patientId}
  AI-->>S65: conflicts
  alt conflict
    S65-->>U: Có thể có tương tác (Vẫn gửi / Sửa giỏ)
  end
  S65->>API: POST /api/v1/orders {forMemberId?, deliveryMethod, address?, note?, items}
  API->>DB: order_create(actor, args)
  DB->>DB: check 1–30 lines, no duplicate, buy-for-member only by host
  DB->>DB: pick last-consulted on-duty pharmacist, else on-duty by rating
  DB-->>API: order + pushes [ORDER_NEW → pharmacist]
  API->>P: FCM "orders" + inbox row
  API-->>S65: order (PENDING)
  loop every minute
    CRON->>API: POST /jobs/orders/routing
    API->>DB: claim_order_timeouts()
    DB->>DB: not accepted in 5 min → history TIMEOUT, next pharmacist
    DB-->>API: pushes (ORDER_NEW to next, or ORDER_UNASSIGNED to user)
  end
```

#### 3.8.3 Accept, price, pay

```mermaid
sequenceDiagram
  actor Ph as Pharmacist
  participant P59 as p59 / p60
  participant API as OrderController/OrderService
  participant DB as Database functions
  actor U as User (S66)
  participant GW as Gateway (VNPay/MoMo/PayOS)
  Ph->>P59: Nhận đơn
  P59->>API: POST /orders/{id}/accept
  API->>DB: order_accept → ACCEPTED, history ACCEPTED
  DB-->>API: pushes [ORDER_ACCEPTED → user]
  P59-->>Ph: opens order chat (p19)
  Ph->>P59: Lên đơn: price per line, sell or not, delivery fee
  P59->>API: POST /orders/{id}/price {items:[{id, unitPriceVnd, available}], deliveryFeeVnd}
  API->>DB: order_price → server computes subtotal/total → AWAITING_PAYMENT
  DB-->>API: pushes [ORDER_PRICED → user]
  U->>API: POST /orders/{id}/checkout {gateway}
  API->>DB: create_order_payment (amount from the order, never from the app)
  API-->>U: checkoutUrl / qrCode
  U->>GW: pay
  GW->>API: webhook (signature checked)
  API->>DB: confirm_payment → confirm_order_payment
  DB->>DB: SHIPPING, order_payouts: 5% commission, 95% to verified account (or NO_ACCOUNT)
  DB-->>API: pharmacistTokens
  API->>Ph: ORDER_PAID
```

#### 3.8.4 Substitute for an out-of-stock line (DFOI-464)

```mermaid
sequenceDiagram
  actor Ph as Pharmacist
  participant API as OrderService
  participant DB as Database functions
  actor U as User (S66 or order chat)
  participant AI as POST /ai/medication-check
  Ph->>API: POST /orders/{id}/items/{itemId}/substitute {drugId, quantity?, note?}
  API->>DB: order_substitute_propose: holder only, ACCEPTED only, drug not already on the order
  DB->>DB: save substitute_* on the line, note in the order chat
  DB-->>API: pushes [ORDER_SUBSTITUTE → user]
  U->>AI: Chọn thuốc này → re-check {names:[substitute], patientId}
  AI-->>U: conflicts (warn, user may still choose)
  U->>API: POST .../substitute/answer {accept}
  API->>DB: order_substitute_answer: owner only
  alt accept
    DB->>DB: replace drug and quantity on the line, clear its price
  else refuse
    DB->>DB: keep the line, clear the proposal
  end
  DB-->>API: pushes [ORDER_SUBSTITUTE_ANSWERED → pharmacist]
  Note over DB: Trigger: pricing is blocked while a proposal waits; any status change clears proposals
```

#### 3.8.5 Receive the order

```mermaid
sequenceDiagram
  actor U as User
  participant S66 as S66 Order detail
  participant API as OrderService
  participant DB as order_received
  U->>S66: Đã nhận hàng (status SHIPPING)
  S66->>API: POST /orders/{id}/received
  API->>DB: order_received(actor, id)
  DB->>DB: DELIVERED, close the order chat
  DB->>DB: insert medication_plans for the person the order was for (no reminder times yet)
  DB-->>API: pushes [ORDER_DELIVERED → pharmacist]
  API-->>S66: order + addedPlans
  S66-->>U: "Đã thêm thuốc vào danh sách thuốc…"
```

### Placeholders 3.3.1, 3.4.10, 3.5.10 (only if Phú's PNGs from `r4-design/png/update-2026-11-15/` don't arrive)

#### 3.3.1 Medication Management class diagram

```mermaid
classDiagram
  class MedicationPlan {
    UUID id
    UUID patientId
    UUID commercialDrugId
    String customMedicineName
    String dosage
    String instructions
    decimal stockQuantity
    Date startDate
    Date endDate
    String status
    int remindBefore
    bool alarmEnabled
    String scheduleMode
    int mealOffsetMinutes
  }
  class MedicationSchedule {
    UUID id
    UUID planId
    Time reminderTime
    String meal
  }
  class MedicationLog {
    UUID id
    UUID scheduleId
    Date scheduledDate
    Time scheduledTime
    String status
    Instant takenAt
    UUID takenBy
  }
  class HealthProfile {
    Time breakfastTime
    Time lunchTime
    Time dinnerTime
    setMealTimes()
  }
  class MedicationCheck {
    String risk
    List conflicts
    List foods
    List unverified
    checkAll(names, patientId)
  }
  MedicationPlan "1" *-- "1..*" MedicationSchedule
  MedicationSchedule "1" *-- "0..*" MedicationLog
  HealthProfile ..> MedicationSchedule : meal-based times
  MedicationCheck ..> MedicationPlan : before saving
```

#### 3.4.10 AI Chat Question Quota

```mermaid
sequenceDiagram
  actor U as User (S28)
  participant BE as POST /ai/chat
  participant DB as ai_quota_reserve / ai_quota_return
  participant G as Gemini
  U->>DB: rpc my_ai_quota (remaining, resetsAt)
  U->>BE: message
  BE->>BE: SafetyRules (self-harm → fixed reply, no quota)
  BE->>DB: ai_quota_reserve(user): own plan, else group pool, else Free 5 per 7 days
  alt exhausted
    DB-->>BE: none left
    BE-->>U: 429 AI_QUOTA_EXHAUSTED {pool, period, limit, resetsAt, plan, upgradeTo}
  else reserved
    BE->>G: generate (tools: find_drugs, find_foods, find_lifestyle)
    alt Gemini error
      BE->>DB: ai_quota_return(usage)
      BE-->>U: error, message not counted
    else ok
      BE-->>U: answer + risk + citations
    end
  end
```

Paid plans use a 24-hour window from the first message of the pool (110). Free is 5 messages per rolling 7 days.

#### 3.5.10 Quick-Match Call with Plan Calls

```mermaid
sequenceDiagram
  actor U as User (S31)
  participant BE as /api/v1/consultations/plan-calls
  participant DB as plan_call_* functions
  actor Ph as On-duty pharmacists (p15)
  participant CRON as pg_cron plan-calls
  U->>BE: POST plan-calls {topic, note?, attachmentIds?}
  BE->>DB: plan_call_create (one open request per patient)
  BE->>Ph: PLAN_CALL_REQUEST (channel consultation_requests)
  U->>BE: GET plan-calls/{id} every 3 s (keeps the request alive)
  Ph->>BE: POST plan-calls/{id}/accept
  BE->>DB: plan_call_accept: row lock, first wins, others 409 already taken
  DB->>DB: create ACTIVE session + quota_reserve (call deducted on match, 129)
  BE->>U: PLAN_CALL_ACCEPTED {sessionId}
  U->>U: opens chat, calls with the call button
  loop every minute
    CRON->>BE: POST /jobs/plan-calls
    BE->>DB: claim_plan_call_timeouts: end calls over the minute limit, end sessions idle 5 min (115)
  end
```

---

## Jira

- DFOI-176: §1 above. DFOI-177: §2 above (ERD image still to redraw in draw.io).
- DFOI-178: §3.2 deputy + §3.8 Medicine Sales; 3.3.1 / 3.4.10 / 3.5.10 only as a fallback.
- DFOI-180 / 181: diagrams already in the doc (Phú, 16/11). Move to In Review once pasted.
- 179 / 182 (Huy) and 183–186 (unassigned) untouched.
