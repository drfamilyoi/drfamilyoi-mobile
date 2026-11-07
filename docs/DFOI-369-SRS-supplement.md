# SRS 3.6 supplement — pharmacist directory ranking

Approved by Trần Minh Huy on 5 November 2026; implementation scope DFOI-369. This supplements the supplied Reports 1–3 and SRS 3.6, without editing the original reports. SRS 3.6.6 remains the source for consultation reputation; approved current product choices supersede obsolete wallet/platform wording.

Eligible pharmacists have an approved application matching the current profile/user, PHARMACIST role, no deletion and no suspension. `years_experience` is the current declared field; automatic accrual is outside this ticket.

For valid consultation ratings 1–5, R is the canonical average and v the count. C is the sum of ratings divided by their total count across all eligible pharmacists; C=3 only when that population has no ratings. The score is:

```
weighted = (v*R + 5*C)/(v+5)
score = 0.7*(weighted/5) + 0.3*(min(max(coalesce(years,0),0),10)/10)
```

Order: on-duty first, score descending, valid-rating count descending, actual experience (unknown=0) descending, UUID ascending. The ten-year cap affects score only. Unknown experience must not claim verified zero. No reviews displays Mới. Fees remain the negotiated approved consultation fees and are independent of ranking.

A browse freezes eligible IDs and their exact ordinal plus C/version metadata in PostgreSQL, not backend memory. Ordering remains fixed across routine request polling, reconnection and route return. Explicit refresh starts a new browse. Snapshot lifetime is 15 minutes, at most three snapshots per actor, at most 10,000 candidates per snapshot (larger directories fail explicitly; never truncate silently). No patient data is stored. Random opaque cursor capabilities bind to the actor, snapshot, ranking version and fixed page size; malformed, foreign, expired and mismatched cursors cannot read another browse.

Each page rechecks live eligibility; removed profiles disappear and paging advances over gaps. Refreshed browsing admits newly eligible profiles. Live badges, canonical rating display and current fee may change within a frozen order. Snapshot membership never grants availability, a booking slot or an old price; the existing checkout/confirmation flow continues to check current eligibility/availability and approved fees.

Compatibility: the opt-in `ranking=ranked-v1&cursor=...` directory path uses a dedicated service-only RPC. Legacy directory calls retain UUID `afterId`. Session and pending-request paging are unchanged. New mobile requires snapshot metadata and never silently falls back to old unranked output. Customer specialty/on-duty filters preserve server order. Complaints, notifications, phone verification and multi-device calling retain existing contracts.
