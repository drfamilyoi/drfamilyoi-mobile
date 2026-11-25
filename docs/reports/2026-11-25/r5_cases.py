"""Writes the R5 test-case CSVs (same columns as the feature sheets). Run: python r5_cases.py"""
import csv

HEAD = ["Test Case ID", "Test Case Description", "Test Case Procedure", "Expected Results", "Pre-conditions",
        "Round 1", "Test date", "Tester", "Round 2", "Test date", "Tester", "Round 3", "Test date", "Tester"]

ORD_PRE = "Migrations 136 + 138 applied; BE with /api/v1/orders and substitute endpoints deployed; APK from feat/orders-app."
HOST = "Signed in as host A (group with member B). " + ORD_PRE
PH = "Approved pharmacist P1 on duty (P11), P2 on duty with a higher rating. " + ORD_PRE

orders = [
    ("Catalogue & cart (DFOI-456)", None),
    ("Verify the catalogue searches the drug dictionary and shows no price", "1. S66 → 'Mua thuốc'.\n2. Search 'paracetamol'.", "S63 lists dictionary drugs (prescription and OTC). Text 'Giá do nhà thuốc báo sau khi nhận đơn'. No price anywhere.", HOST),
    ("Verify adding a drug to the cart", "1. Open a drug from S63.\n2. Set quantity 2, tap 'Thêm vào giỏ'.", "Toast 'Đã thêm <drug> vào giỏ.'; cart button shows 'Giỏ thuốc (1)'.", HOST),
    ("Verify the cart limit of 30 drugs", "1. Add 30 different drugs.\n2. Try to add a 31st.", "Message 'Giỏ đã đủ 30 thuốc.'; the 31st is not added.", HOST),
    ("Verify changing quantity and removing a line in the cart", "1. Open S65.\n2. Change a quantity, remove another line.", "Quantities and line count update; empty cart shows 'Giỏ đang trống.'", HOST),
    ("Verify delivery needs an address", "1. S65, choose 'Giao tận nơi', clear the address.\n2. Tap 'Gửi cho dược sĩ'.", "Message 'Nhập địa chỉ giao hàng.'; nothing is sent.", HOST),
    ("Verify an interaction warning before sending (AC2)", "1. B takes Warfarin.\n2. Host adds Aspirin, chooses B as the user, taps 'Gửi cho dược sĩ'.", "Sheet 'Có thể có tương tác' lists the conflict with 'Vẫn gửi' and 'Sửa giỏ'. 'Sửa giỏ' sends nothing.", HOST + " B has an ACTIVE Warfarin plan."),
    ("Verify sending the order (AC3)", "1. In the warning sheet tap 'Vẫn gửi' (or send a cart without conflict).", "Toast 'Đã gửi đơn cho dược sĩ. Chưa thanh toán gì cả.'; cart empties; S66 shows the order 'Chờ xác nhận'.", HOST),
    ("Verify only the host can buy for a member", "1. Sign in as member B.\n2. Open S65.", "'Ai sẽ dùng thuốc?' offers only 'Tôi'. (Server: buying for a non-member → forbidden, test136.)", ORD_PRE),
    ("Routing (DFOI-463)", None),
    ("Verify the order goes to the last-consulted pharmacist first (AC1)", "1. A had a consultation with P1.\n2. A sends an order.", "P1 receives push 'Đơn thuốc mới' on channel 'Đơn thuốc'; p59 'Chờ xác nhận' lists it.", PH),
    ("Verify auto-forward after 5 minutes (AC2)", "1. P1 does not accept for 5 minutes.", "The order moves to P2 (push to P2); P1 no longer sees an accept button; history P1 TIMEOUT.", PH),
    ("Verify 'no pharmacy' when the queue is empty (AC3)", "1. Every on-duty pharmacist times out or refuses.", "User gets 'Chưa có nhà thuốc nhận'; S66 shows the order closed.", PH),
    ("Pharmacist inbox (DFOI-457)", None),
    ("Verify accepting an order opens the order chat (AC1)", "1. P1 taps the push or opens p59 → the order.\n2. Tap 'Nhận đơn'.", "Status 'Đang soạn'; the order chat (p19) opens; the user gets 'Nhà thuốc đã nhận đơn'.", PH),
    ("Verify pricing the order (AC2)", "1. p59 detail → 'Lên đơn'.\n2. Enter 2 × 50,000, 1 × 90,000, fee 10,000.\n3. 'Gửi giá cho khách'.", "Status 'Chờ thanh toán'; S66 shows total 200,000 ₫ computed by the server.", PH),
    ("Verify a line can be marked not sold", "1. p60: switch one line off, price the others.", "That line shows '(không bán)' in S66 and is not in the total.", PH),
    ("Verify cancelling needs a reason (AC3)", "1. p59 → 'Huỷ đơn'.\n2. Confirm with an empty reason.", "The dialog does not close; with a reason the order is cancelled and the user is notified.", PH),
    ("Verify 'Không xử lý được' needs a reason", "1. p59 → 'Không xử lý được', leave the reason empty, then fill it.", "Empty reason is refused; with a reason the order becomes 'Không xử lý được' and the chat stays open.", PH),
    ("Verify a paid order cannot be cancelled by the pharmacist (AC4)", "1. Open a paid (Đang giao) order in p59.", "No 'Huỷ đơn' button.", PH),
    ("Substitutes (DFOI-464)", None),
    ("Verify proposing a substitute (A1/A2)", "1. Accepted order with Paracetamol 500mg.\n2. P1 taps 'Thay thuốc' on that line, picks Efferalgan 500mg, quantity 2, note.\n3. 'Gửi đề nghị'.", "p59 line shows 'Đang chờ khách: thay bằng Efferalgan 500mg × 2'; 'Lên đơn' disabled; user gets a push; the order chat has a line about it.", PH),
    ("Verify a drug already on the order cannot be the substitute", "1. Propose a drug that is already another line.", "Error message; nothing changes (server: conflict, test138).", PH),
    ("Verify the user accepts a substitute after an interaction re-check (A3)", "1. User opens S66 (or the order chat banner).\n2. Tap 'Chọn thuốc này'.", "The interaction check runs for the person the order is for; then the line becomes Efferalgan × 2 and the pharmacist gets 'Khách đồng ý…'; 'Lên đơn' is enabled again.", HOST),
    ("Verify the user refuses a substitute", "1. Tap 'Không đồng ý'.", "The line keeps the original drug; the pharmacist is notified and may mark the line not sold or transfer.", HOST),
    ("Verify transferring clears a pending substitute (A5)", "1. Pending substitute.\n2. Pharmacist 'Chuyển nhà thuốc khác' with a reason; user transfers.", "The order goes to the next pharmacy; pending proposal is gone; the old chat is read-only.", PH),
    ("Payment (DFOI-458)", None),
    ("Verify paying an order (AC1/AC2)", "1. S66 → 'Thanh toán 200.000 ₫' → VNPay sandbox → pay.", "Status 'Đang giao'; pharmacist gets 'Đơn thuốc đã thanh toán'; order_payouts row: commission 10,000, net 190,000.", HOST + " P1 has a VERIFIED payout account."),
    ("Verify a repeated gateway callback pays once (AC3)", "1. Replay the same callback.", "ALREADY_CONFIRMED; still one order_payouts row (IT: test136 'AC3: callback lặp').", "IT level, PGlite: scripts/payments/test136.mjs."),
    ("Verify order money is not in the monthly payout (AC4)", "1. Run the payout job for the month.", "No order amount in pharmacist_payouts (IT: test136 'AC4: tiền đơn không vào bảng lương').", "IT level, PGlite: scripts/payments/test136.mjs."),
    ("My orders (DFOI-459)", None),
    ("Verify cancelling before payment (AC1)", "1. Order 'Chờ thanh toán' → 'Huỷ đơn' → confirm.", "Status 'Đã huỷ'; pharmacist notified.", HOST),
    ("Verify receiving the order adds the medicines (AC2)", "1. Order 'Đang giao' → 'Đã nhận hàng'.", "Status 'Đã giao'; toast 'Đã thêm thuốc vào danh sách thuốc của <member>'; the drugs appear in that member's medicine list without times; the chat closes.", HOST),
    ("Verify a paid order offers a complaint, not cancel (AC3)", "1. Open a paid order.", "No 'Huỷ đơn'; 'Khiếu nại' opens S42 and the complaint is linked to the order.", HOST),
    ("Pushes (DFOI-460)", None),
    ("Verify tapping a pharmacist order push opens p59 of that order", "1. App in background, P1 receives ORDER_NEW.\n2. Tap it.", "p59 detail of that order opens.", PH),
    ("Verify tapping a user order push opens S66 of that order", "1. User receives ORDER_PRICED.\n2. Tap it.", "S66 detail of that order opens.", HOST),
    ("Verify an open S66 refreshes on a push", "1. Keep S66 detail open.\n2. Pharmacist prices the order.", "S66 shows the new status and prices without leaving the screen.", HOST),
    ("Verify each push is in the inbox once", "1. User with two phones signed in receives ORDER_PRICED.\n2. Open the notification center.", "Exactly one entry for that event.", HOST + " Two devices signed in."),
]

deputy = [
    ("Family deputy (DFOI-439)", None),
    ("Verify the host makes a member deputy", "1. Host A opens S52.\n2. Tap the shield on member B.", "B is marked deputy; S11 shows the deputy badge for B.", "Migration 130 applied. Host A, members B and C."),
    ("Verify the host removes the deputy role", "1. Tap the shield again.", "B is a normal member again.", "B is deputy."),
    ("Verify a member cannot set a deputy", "1. Sign in as C, open the group settings.", "No shield buttons (server: set_family_deputy → 42501).", "B is deputy."),
    ("Verify the deputy sees other members' medicines", "1. Sign in as B.\n2. Open member C.", "C's medicines, schedule, logs and prescription photos are shown. The host's are not.", "B is deputy; C has an ACTIVE plan."),
    ("Verify the deputy edits only when the member allows it", "1. C's can_edit on: B edits a medicine.\n2. can_edit off: B tries again.", "First save succeeds; second shows the no-permission message.", "B is deputy."),
    ("Verify the deputy invites and revokes", "1. B creates an invite code.\n2. B revokes it.", "Invite created (belongs to the host, invited_by = B); revoke succeeds.", "B is deputy."),
    ("Verify the deputy cannot remove members or disband", "1. Sign in as B, open the group settings.", "No remove, disband, plan switches, sections or missed-dose time controls.", "B is deputy."),
    ("Verify missed-dose and dose-taken pushes go to the host only", "1. C misses a dose.", "Host A gets the push; deputy B does not.", "B is deputy; missed-doses cron active."),
    ("Verify a deputy who leaves loses the rights", "1. B leaves the group.\n2. B tries to open C's medicines.", "Access denied.", "B is deputy."),
]

obs = [
    ("Observability (DFOI-447)", None),
    ("AC1: Verify an app crash is reported", "1. Build with SENTRY_DSN in env.json.\n2. Throw a test exception.", "Sentry dfoi-mobile shows an issue with environment dev, release, user {id, role}.", "Sentry org drfamilyoi-ch; projects created."),
    ("AC1: Verify a backend error is reported", "1. Call an endpoint that fails with 500 (e.g. stop Supabase access in a test env).", "Sentry dfoi-api shows the exception with release drfamilyoi-backend@<commit>.", "Render has SENTRY_DSN."),
    ("AC1: Verify an admin web error is reported", "1. Trigger an error inside the admin web (ErrorBoundary).", "Sentry dfoi-web shows the issue with user role ADMIN.", "Render static site has VITE_SENTRY_DSN."),
    ("AC2: Verify one trace across app and backend", "1. Send an AI message from S28.\n2. Open Sentry Performance.", "One trace shows the app http.client span and the backend POST /ai/chat transaction.", "Both DSNs set."),
    ("AC3: Verify no personal data is sent", "1. Open an issue in each project.", "No request body, headers, cookies, query string, chat or AI text; user is only id (+ role).", "Issues from the cases above."),
    ("AC4: Verify cron monitors", "1. Wait for plan-calls (every minute) and reminders (every 10 minutes).", "Sentry Crons shows OK check-ins for plan-calls, reminders and payouts-run (daily).", "BE with JobRun check-ins deployed."),
    ("AC5: Verify alerts", "1. Trigger a new high-priority issue.", "Email arrives for the team.", "Default alert rules active."),
    ("AC6: Verify source maps on the web", "1. Build with SENTRY_AUTH_TOKEN.\n2. Trigger an error.", "Stack trace shows original file names; no .map file is served from the site.", "SENTRY_AUTH_TOKEN set on Render (optional)."),
    ("Verify Sentry is off without a DSN", "1. Run the app with env.json without SENTRY_DSN.", "App starts normally; nothing is sent.", "Local build."),
]


def write(name, prefix, rows):
    with open(name, "w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f)
        w.writerow(HEAD)
        n = 0
        for desc, proc, *rest in [(r[0], r[1], *r[2:]) for r in rows]:
            if proc is None:
                w.writerow([desc])
                continue
            n += 1
            exp, pre = rest
            w.writerow([f"{prefix}-{n:02d}", desc, proc, exp, pre] + [""] * 9)
    return n


if __name__ == "__main__":
    for name, prefix, rows in [("r5-medicine-sales.csv", "TC-ORD", orders),
                               ("r5-family-deputy.csv", "TC-DEP", deputy),
                               ("r5-observability.csv", "TC-OBS", obs)]:
        print(name, write(name, prefix, rows), "cases")


PW_PRE = "Approved pharmacist P1 signed in (pharmacist mode)."
work = [
    ("Duty & availability", None),
    ("Verify going on duty", "1. P11 → toggle 'Trong ca'.", "Status On Duty; P1 appears in the patients' pharmacist list.", PW_PRE),
    ("Verify a suspended pharmacist cannot go on duty", "1. Admin suspends P1.\n2. P1 tries to toggle on duty.", "Toggle locked; P1 is taken off duty (server trigger 070).", PW_PRE),
    ("Verify weekly availability builds bookable slots", "1. p10: add Monday 08:00–11:00, slot 30 min.\n2. Patient opens S55 for P1.", "Monday slots 08:00, 08:30 … 10:30 appear (≥ 1 hour from now).", PW_PRE),
    ("Booking requests", None),
    ("Verify confirming a booking", "1. p46 'Chờ duyệt' → open a request → 'Xác nhận'.", "Request moves to 'Đã xác nhận'; patient gets BOOKING_CONFIRMED.", PW_PRE + " A pending booking exists."),
    ("Verify rejecting a booking needs a reason", "1. p47 → 'Từ chối' with an empty reason, then with a reason.", "Empty reason refused; with a reason the request closes and the patient sees it.", PW_PRE + " A pending booking exists."),
    ("Verify joining a confirmed booking", "1. 5 minutes before the start, open p48 → join.", "p19 chat of the booking session opens; earlier than 5 minutes the button is disabled (409/4104).", PW_PRE + " A confirmed booking starting soon."),
    ("Earnings & payouts (pharmacist)", None),
    ("Verify this month's earnings", "1. Open p29.", "Lines for plan calls and paid consultations of the month with totals; no order revenue (orders are paid per order).", PW_PRE + " P1 had paid and plan sessions this month."),
    ("Verify payout history and status", "1. Open p30.", "Monthly statements with status Pending approval / Processing / Paid / Failed.", PW_PRE),
    ("Verify a payout account change waits for Admin", "1. p32 → change bank account → submit.", "Status 'Chờ duyệt'; the verified account stays in use until Admin approves.", PW_PRE),
    ("Verify a rejected account change shows the reason", "1. Admin rejects with a reason.\n2. P1 opens p32.", "The reason is shown; P1 can submit again.", PW_PRE),
    ("Reviews", None),
    ("Verify the reviews page", "1. Open p27.", "Average, count, star distribution and the newest reviews first; patients shown by display name only.", PW_PRE + " P1 has rated sessions."),
    ("Verify filtering reviews by stars", "1. p27 → filter 1–2 stars.", "Only 1–2 star reviews are listed; paging loads more.", PW_PRE + " Reviews of several star values."),
    ("Verify a new rating updates the average", "1. Patient rates a finished session 5 stars.\n2. P1 reopens p27.", "Count +1 and the average recalculated.", PW_PRE),
]

if __name__ == "__main__":
    print("r5-pharmacist-work.csv", write("r5-pharmacist-work.csv", "TC-PW", work), "cases")
