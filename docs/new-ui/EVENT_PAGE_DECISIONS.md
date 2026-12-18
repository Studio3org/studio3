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
- **D7. Opening an event from its id shows the page at once.** Notifications, links, chat and
  Saved used to wait for the event before opening anything. Now the page opens on a
  placeholder the size of the flyer and loads the event itself. A 404 says "This event is no
  longer available", with no Try again, because trying again can't bring it back. Any other
  failure says "This event didn't load" and offers Try again. Both show on a plain centred
  page with back, because under the tall flyer the message fell below the fold on short
  screens. The old toast on a 404 is gone: a page that opens and explains is clearer than a
  tap that seems to do nothing.
- **D8. Recent events are kept in memory only, 30 of them, for one account.** A reopened event
  paints from the last copy while the fresh one loads.
  - Not on disk: the copy is a convenience while the app is open. An event saved on disk
    would show stale "going" and ticket counts after a cold start, and the browse cache
    already covers a cold start.
  - Keyed by the signed-in email: "your event", going, tickets and saved are per person.
    Signing in as someone else, or out, hides every copy.
  - Get tickets waits for the fresh copy, so ticket types and what's left never come from
    an old answer.
  - Undo: `EventService._details` and `peekDetail`.
- **D9. A second open of the same event within 0.5 s is ignored.** That is long enough to
  catch a double tap and short enough that a deliberate reopen after going back is never
  dropped. A different event always opens.
- **D10. The Events tab loads again when shown after 5 minutes away.**
  - Five minutes, because a list that's a few minutes old is fine, and opening the tab
    shouldn't cost a request every time.
  - The 3-minute browse cache stays as it is; this is about a tab that stays built.
  - The reload is quiet: what's on screen stays until the new answer.
  - It hooks into a shell-wide `onTabShown` that the other tabs can use later; none do yet,
    to keep this change to the event page.
  - Undo: set `EventPage.staleAfter` very high, or remove the `onTabShown` override.
- **D11. A refresh keeps the device's session.** The new refresh token belongs to the same
  Redis session. A new session per refresh leaked one Redis key every 15 minutes of use, for
  good. The existing leaked keys are left to a script (D15), not deleted by a migration or on
  startup.
- **D12. A refresh sends the account, not the profile.** The app only reads the account's own
  fields from a refresh (name, photo, roles, terms, state). The profile's counts and grids
  cost ~10 queries. A test keeps the two payloads identical on every shared key, so nothing
  the app reads changes.
- **D13. New refresh secrets are hashed with SHA-256, and old bcrypt hashes still match.**
  - bcrypt is for passwords people choose. A refresh secret is 256 random bits, so a fast
    hash is just as safe, and the comparison runs in constant time.
  - The old hashes keep working until they rotate out (on each device's next refresh, or
    within the token's 30 days), so nobody is signed out.
  - Passwords still use bcrypt.
- **D14. A refresh is one transaction.** Revoking the old token and storing the new one now
  commit together. That is fewer round trips, and a failed insert can no longer leave a
  device holding only a revoked token. Not changed: two refreshes racing with the same token
  can both succeed, as before. Making the second one fail would sign out a client that
  happened to race. The app already sends one refresh at a time.
- **D15. The session cleanup is a script, dry run by default, not run against any server with
  `--apply`.** Deleting Redis keys on production is your call. Its dry run on dev found 4 to
  delete and 66 in use. It deletes only sessions that no live refresh token points to, and a
  session like that can never refresh again anyway.
- **D16. The auction polling pauses while the page is out of sight.**
  - Every 12 s is kept while the page is visible.
  - A tick is skipped while another page is on top or the app is in the background.
    Coming back asks once, at once, instead of waiting for the next tick.
  - A tick doesn't send a second request while one is still out.
  - Behind a bottom sheet (Choose tickets) it keeps polling, because the page is still
    partly visible.
- **D17. Kept out on purpose.**
  - Pushing a bid to the page instead of polling: there is no channel for it yet, and 12 s
    while visible is fine for a room.
  - Merging the card's 7 queries into the detail's own: they are batched, and the detail's
    fixed cost is now about 12 queries for the host.
  - Doing the same `onTabShown` reload for Home and Explore: separate screens, separate
    change.
