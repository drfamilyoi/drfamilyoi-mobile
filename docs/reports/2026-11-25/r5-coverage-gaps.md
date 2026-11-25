# R5 coverage gaps (DFOI-436), 25/11/2026

I compared the "Test Cases" index (90 functions across 15 feature sheets) with R3's use cases and the screens in
the app. The three new CSVs close three gaps: `r5-medicine-sales.csv` (32 cases), `r5-family-deputy.csv` (9) and
`r5-observability.csv` (9). The gaps below are still open. The ticket names the first three.

| # | Area | R3 | App screens | Current R5 coverage | Draft cases (below) |
|---|---|---|---|---|---|
| 1 | Pharmacist work management | 3.6.2, 3.6.3, 3.6.8 | p10 Availability, p11/p13 Duty, p46/p47/p48 Bookings, p14 Stats | Patient side only ("Pharmacist request list", "Scheduled booking") | TC-PW-01 – 06 |
| 2 | Pharmacist earnings & payouts (pharmacist side) | 3.7.2 | p29 Earnings, p30 Payout history, p32 Payout info, p33 Period | Admin side only ("Pharmacist payouts") | TC-PW-07 – 10 |
| 3 | Feedback & ratings (pharmacist side) | 3.6.6 | p27 Reviews | Patient rating only ("End & rate") | TC-PW-11 – 13 |
| 4 | Account deletion & data export | 3.9.5 | none (`account_requests` exists only as a model) | none | No cases: **not built in the app**. Mark UC 3.9.5 as future scope in R3, or build it first. |
| 5 | Notification preferences | 3.9.4 | S53 → Thông báo | The "Notification Inbox" sheet exists but is not in the index | Add its functions to the index |
| 6 | Group plan sharing (S62) | 3.3.5 | S62 | none | Later round |
| 7 | Admin: drug dictionary, broadcast, fee & commission | 3.8.5, 3.8.6, 3.8.8 | admin web | "Daily health tips" only | Later round |
| 8 | Clinical case review | — | p57, p58 | none | Later round |

Results stay empty until the regression round (Thịnh, DFOI-386…397). Draft cases for gaps 1–3 are in
`r5-pharmacist-work.csv`.
