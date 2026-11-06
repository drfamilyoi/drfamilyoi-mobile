# Family membership requirements supplement — DFOI-342

5 November 2026. Current Jira and Huy's approved plan supersede old family group
rules. Source Reports 1/2/3 were consulted; original DOCX files remain unchanged.
This supplement does not invent a new numbered use case.

SRS 3.3.2 formerly permitted multiple hosted groups plus one joined group, Free vs
paid extra-group gates and five/seven-person capacities. 3.3.3 inherited those
capacity/join restrictions; its business-rule cross-references differ from the
appendix numbering. Apply these feature-specific rules rather than guessing BR IDs:

- Create/view/disband (DFOI-38, 207, 342): one membership per account across host and
  member roles; six people including host on every plan. No crown or group upgrade.
  A host cannot transfer or leave; only exact-group disband is available.
- Invite/join (DFOI-204/205/342): capacity checked at issue and atomically at accept;
  pending invitations reserve no seat. Reusable QR/link and recipient-bound one-use
  email retain ownership, expiry and revocation protections.
- Leave (3.3.4 / DFOI-206): confirmation removes membership and caregiver access
  immediately, including formerly frozen groups, with notice to host. No approval wait.
- Data: retain accounts and personal/health records. On disband, the host retains
  their subscription; group benefits end for other members. Used calls are not
  refunded. Remaining-call ownership requires DFOI-374's actual ledger contract;
  342 does not implement pricing/quota permissions from 373/378.
- Existing WIP conflicts: deterministic earliest eligible group globally, host
  first, then existing members; no transfer. Exact-ID manual cleanup only. Over-six
  retained groups require a separate decision.

New approved messages (not claimed present in Appendix 5.3):

| Identifier | Message |
|---|---|
| ALREADY_IN_GROUP | Bạn đang ở trong một nhóm. Hãy rời nhóm hiện tại trước khi tham gia nhóm mới. |
| GROUP_FULL | Nhóm đã đủ 6 thành viên. |
| Count | x/6 thành viên (including host) |
| Host context | Bạn đang là chủ nhóm. Hãy giải tán nhóm hiện tại trước khi tham gia nhóm mới. |

The obsolete free-slot promotion after disband in DFOI-207 is not implemented.
Existing negotiated consultation fees, active sessions and financial facts remain
under their own contracts. End-of-project lifecycle tickets are left alone.
