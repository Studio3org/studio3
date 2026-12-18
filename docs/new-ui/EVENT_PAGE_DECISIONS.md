# Event page fixes — decisions (night of 18–19 Dec 2026)

Choices made without asking, as requested ("make decisions, write them down"). Each says what
was decided, why, and how to undo it if you disagree. The work itself is in
[EVENT_PAGE_FIXES.md](EVENT_PAGE_FIXES.md).

## Setup

- **D1. Branches.** Both repos use `fix/event-page`. The app's main was first moved forward to
  `origin/main`, a fast-forward that brings in one commit, "Accounts … phase 3". The app branch
  starts from there. The backend's main was already level with origin. Nothing is pushed or
  merged.
- **D2. The earlier speed work is committed first, on these branches.** It had been kept
  uncommitted, as asked then. It covers the event-page speed work (B54): one browse on open,
  batched event cards, gevent DB, gzip, the 60 s keep-alive, 160 px avatars, the report.
  The new instruction is to commit on new branches, and the event fixes build on that work.
  It went in as separate commits per change, before the new fixes. Undo: drop those commits
  (the first 5 on the backend branch and the first 4 on the app branch).
- **D3. Test data on the dev database.** Three published `[QA]` events hosted by the test
  account, created through the API on the dev server only, never production. They stay, so the
  fixes can be tried on a device. To remove them, the host deletes each one in the app (Manage
  event → Delete), or call `DELETE /api/events/<id>` as the test account.
- **D4. No co-author lines in commits**, as you asked earlier.

## Fixes

- **D5. Expired tokens: fixed on the server, not only in the app.** The server now answers 401
  when a request sends a token that has expired, instead of treating it as a guest. The app
  could have worked around it alone, but the released apps would still get guest answers. The
  server change fixes every released version, because they all refresh on a 401 already.
  Guests send no token, so nothing changes for them.
  - Risk: a client that sends a broken token and wanted the guest answer now gets 401. No
    such client exists. The app and the web build send a token only when signed in.
- **D6. The app renews tokens early by elapsed time and by `exp`.** `exp` alone fails when the
  phone's clock is wrong: ahead means renewing on every request; behind means never renewing
  early. Elapsed time since the token arrived is right either way, and `exp` covers a token
  saved from an earlier session. If a fresh token already looks expired by the phone's clock,
  the app stops using `exp` for that session.
