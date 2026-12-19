# Event page fixes — work log (night of 18–19 Dec 2026)

What was wrong with opening and loading the event pages (the Events tab, an event's page, and
every place that opens one), what was changed, and how each change was checked. Decisions made
along the way, and why, are in [EVENT_PAGE_DECISIONS.md](EVENT_PAGE_DECISIONS.md).

Branches: `fix/event-page` in both repos (app: `studio3`, backend: `Studio3_backend`). One
commit per fix. Nothing is merged or pushed.

## How it was tested

- **Emulator:** a Pixel 7 emulator running a profile build, signed in as the dev test account
  (`qa_tester_s3`). It talks to the backend running locally on port 9100 against the dev
  database. Every request's time and query count is logged.
- **Test data:** three published `[QA]` events hosted by the test account on the dev database
  (`[QA] Open Studio Night`, `[QA] Weekend Print Workshop`, `[QA] Winter Group Show`). The dev
  database had no events before.
- **Automated tests:** backend unit tests (`pytest tests/unit --noconftest`) and app tests
  (`flutter test`) as each change notes.
- **At the end:** the whole app suite on the branch: 1493 passed, 112 skipped, 0 failed
  (`flutter analyze`: no errors). Backend: 509 unit tests passed, ruff clean.

## Found on the emulator before any change

| # | What happened | Where |
|---|---|---|
| F1 | On the viewer's own event, the page showed **Follow** and **Get tickets**, then turned into "Your event" and **Manage event** 2.5 s later. | backend `optional_auth` |
| F2 | After 15 minutes in the app, every open screen (Events tab, an event, feeds, pieces) answered as for a guest: not the host, nothing saved, not going. The app never refreshed its token for them. | backend `optional_auth`, app `ApiClient` |
| F3 | Pull to refresh on the Events tab sent two browse requests one after the other (~2.6 s instead of ~1.3 s). | app `EventPage._load` |
| F4 | An event's detail took 2.5 s and 17 queries with nothing on its bill. | backend `event_to_dict` |
| F5 | Opening an event from a notification, a link, chat or Saved fetched it, then opened the page, which fetched it again. Nothing on screen meanwhile, and a network error did nothing at all. | app `_openEvent`, `SavedPage` |
| F6 | A token refresh took 4.5 s and 13 queries, and it added a Redis session that never went away. | backend `refresh` |
| F7 | Home's event card asked for its event twice at launch. | app `HomeFeedPage` |
| F8 | With a piece up for bids, the event page asked for the event every 12 s even behind another page or with the app in the background. | app `EventDetailPage` |

## Fixes

### 1. An expired token is a 401 on open routes too (backend) — F1, F2

- **Cause:** `optional_auth` (event browse and detail, the feeds, pieces, posts, comments, a
  user's pieces) treated a request whose token had expired, or whose session had ended, as a
  guest. The access token lasts 15 minutes, so anyone using the app longer than that got
  guest answers on every open screen. The app only refreshes on a 401, so it never did. It
  also takes each answer's `saved` flags as the truth for Saved.
- **Fix:** no token is still a guest; a token that is sent but doesn't hold up is now 401.
  The app (every released version) refreshes on a 401 and asks again.
- **Tests:** `tests/unit/test_optional_auth_stale_token.py` (6).
- **Commit:** backend `7124268`.

### 2. The app renews its token before it runs out (app) — F2

- **Cause:** with fix 1, the first request after 15 minutes is a 401, then a refresh, then the
  request again: an extra round trip (~0.35 s from India) on the screen being opened.
- **Fix:** `ApiClient` renews the token first when it is within 30 s of its end. It times
  the token by how long it has been on the phone, and by its `exp` while the phone's clock
  agrees with the server's. A phone whose clock is ahead would otherwise renew on every
  request. A request sent while a refresh is in flight waits for the new token.
- **Tests:** `test/api_client_token_renewal_test.dart` (4); `token_refresh_test.dart` passes.
- **Commit:** app `c9ffc33`.

### 3. Pull to refresh on the Events tab: one request (app) — F3

- **Cause:** refresh asked for the whole tab, waited for it, then asked for the narrowed view.
  That's two round trips one after the other, the same double request opening the tab had
  (B54).
- **Fix:** `EventPage._refresh` covers pull to refresh, Try again, the double tap on the tab
  and coming back from hosting. On Home / Near me with no search it sends one request, as
  opening does; if that fails, the whole tab asks on its own for the error and Try again. Any
  other view sends both requests together instead of one after the other.
- **Checked:** on the emulator, refresh had been plain browse 1.3 s, then narrowed 1.3 s.
- **Tests:** `event_flow_e2e_test.dart` expects one more browse request after a refresh. The
  Events tab tests pass (37, 1 golden skipped).
- **Commit:** app `92eeffb`.

### 4. Opening an event from its id: at once, one request (app) — F5

- **Cause:** a notification, a link, a chat card or an old Saved entry has only the event's id.
  `openDestination` fetched the event first, with nothing on screen for 1–2 s, then opened
  the page, which fetched it again. A network error did nothing at all, so the tap seemed
  lost. Saved did the same.
- **Fix:** `openEventById` / `EventDetailPage.byId` opens the page at once and the page asks
  for the event, once.
  - While it loads: the flyer's space with back (`EventHeroPlaceholder`), so nothing jumps
    when the event arrives.
  - If the event is gone (404): "This event is no longer available" with back. Before, the
    notification path showed a toast and Saved showed nothing.
  - Any other failure: "This event didn't load", the reason, and Try again.
  - The message is centred on a plain page, so it shows on any screen size; under the tall
    flyer it fell off a wide screen.
- **Tests:** `test/new_ui/ev_open_by_id_test.dart`: opens before the answer, then one request;
  404; offline then Try again.
- **Commit:** app `e300b41`.

### 5. Reopening an event paints the whole page at once; a double tap opens it once (app)

- **Cause:** a card carries no description, map, FAQs or ticket types. Each time an event was
  opened, even one seen a moment ago, those popped in 1–2 s later and moved the page
  around. A double tap on a card pushed the page twice, one over the other.
- **Fix:**
  - `EventService` keeps the last 30 events fetched, in memory, for the signed-in account
    only. Signing in as someone else, or out, hides them, because "your event", going and
    tickets are per person. A reopened event paints from that copy while the fresh one
    loads.
  - Get tickets still waits for the fresh copy, so ticket choices are never from an old
    answer.
  - A second open of the same event within 0.5 s is ignored.
- **Tests:** `ev_open_by_id_test.dart`: reopened while offline shows the whole page and no
  error; double tap opens once; the copy is not shown to another account. Event tests reset
  the copies and the double-tap timer between tests.
- **Commit:** app `ffbf974`.

### 6. Back on the Events tab after a while: it loads again (app)

- **Cause:** the tab stays built once opened, and it only asked the server when it opened or
  when pulled. Coming back to it an hour later showed the same list: an event since
  cancelled, a full one with places again, a new one missing.
- **Fix:** the shell tells a tab when it comes into view (`ScrollsToTopOnDoubleTap.onTabShown`,
  from `MainShell._onPageChanged`). The Events tab loads again, quietly, when its last answer
  is over 5 minutes old (the browse cache keeps 3). What's on screen stays until the new
  answer comes. Other tabs can use the same hook; none do yet.
- **Tests:** `event_flow_e2e_test.dart`: shown again soon, no request; shown again after the
  window, one request.
- **Commit:** app `d98df62`.

### 7. Home's event card: its event asked for once, not twice (app)

- **Found on the emulator:** at launch, `/api/events/<id>` for Home's event card went out
  twice within a few seconds.
- **Cause:** with last time's feed on screen, Home picks the card's event from the Events tab
  and fetches its detail for "Showing work". When the fresh feed arrives with its own pick,
  the same event, Home took it as new and fetched the detail again.
- **Fix:** `HomeFeedPage._adoptFeedEvent` keeps the card when the feed picks the event whose
  detail is already in or on its way. Pull to refresh still asks again.
- **Tests:** `home_feed_flow_test.dart`: the feed then picks the same event, one request. It
  fails on the old code with 2.
- **Commit:** app `1cba6c3`.

### 8. Auction polling pauses while the page is out of sight (app) — F8

- **Cause:** while a piece on the bill is up for bids, the page asks for the event every 12 s
  so the bid stays current. Nothing stopped it when a piece's page was opened on top, or when
  the app went to the background. It kept loading, writing the cache and rebuilding a page
  nobody could see, and a slow answer let the next tick send a second request.
- **Fix:** the page listens to the app's route observer (`didPushNext` / `didPopNext`) and to the
  app's lifecycle (`AppLifecycleListener` hide/show). A tick while hidden is skipped and
  remembered; coming back asks once, at once. Only one poll is out at a time. Behind a bottom
  sheet it keeps polling, since the page still shows.
- **Tests:** `test/new_ui/ev_detail_polling_test.dart` (4): on screen every 12 s; covered then
  back; background then back; a slow answer doesn't stack. The last three fail on the old
  code.
- **Commit:** app `cc53edc`.

### 9. The event detail: the bill's pieces and artists together, and each check asked once (backend) — F4

- **Cause:** the bill read each piece and then its artist, one query each, one after another.
  "Can the viewer edit?" was asked three times and the viewer's ticket count twice.
- **Fix:** `_load_bill` loads the bill's pieces and artists in 2 queries; the edit check and
  ticket count are computed once and passed on. The output is unchanged.
- **Tests:** `tests/unit/test_event_detail_queries.py`: the same bill in 4 queries, against
  many more one at a time.
- **Commit:** backend `d6b4167`.

### 10. The detail reads its ticket types once (backend) — F4

- **Found** by listing the SQL of one detail against the dev database. Ticket types were read 3
  times for the host and twice for a guest, and the host's user row was read twice.
- **Fix:** `event_to_dict` reads the types once and gives them to the ticket fields and the
  waitlist. The waitlist used to read them again for each of its checks. The host's
  commission row and waitlist counts are only read when there are types to show them on.
- **Measured:** the `[QA] Weekend Print Workshop` detail went from 16 queries to 12 for the
  host and from 9 to 8 for a guest.
- **Tests:** `test_event_detail_queries.py`: the same answer with one read, for the host, a
  viewer and a guest, with and without a sold-out type.
- **Commit:** backend `9514b40`.

### 11. Token refresh: same session, lighter, quicker (backend) — F6

Every screen pays for a refresh once its token runs out, so the event page waits on it too.

- **The session:** a refresh started a new Redis session each time and never ended the old one.
  Sessions have no expiry. Now the new tokens belong to the same session. `bc8e587`
- **The answer:** the account's own fields (`auth_user_dict`) instead of the whole profile with
  its ~10 queries. A test checks both give the same value for every key they share.
  `2affa27`
- **The hash:** new refresh secrets use SHA-256 instead of bcrypt (~60 ms twice a refresh).
  Old hashes still match. `c7f4c65`
- **One transaction:** revoke the old token, store the new one and build the reply, then commit
  once. It used to make 3 commits over 4 connections, and the reply reloaded the user the
  first commit had expired. `c723bbc`
- **Measured** against the dev database from here: 13 queries and 4.5 s, then 7 queries on 4
  connections (2.3–5.2 s), now 4 queries on 1 connection (1.1 s).
- **Tests:** `tests/unit/test_refresh_keeps_session.py`, including the commit order.

### 12. Sessions already leaked: a cleanup script (backend) — F6

- `scripts/prune_orphan_sessions.py`: a dry run by default. `--apply` deletes the Redis
  `session:*` keys that no live refresh token points to.
- On dev it found 4 to delete and 66 in use. It has not been run with `--apply` anywhere.
  See decision D15.
- **Commit:** backend `c67afa4`.

## Checked on the emulator

With all of the above on a profile build against the local backend (dev database):

- After 15 minutes away, an open screen gets 401, then a refresh, then the right answer.
  The viewer's own event shows "Your event" and Manage event, never Follow / Get tickets.
- `studio3://event/<id>` opens the page at once on the placeholder, with one request for the
  event, and then shows it whole.
- App launch: the refresh is 4 queries and 1.2 s. Home's event card asks for its event once
  (12 queries).
- Events tab: opening it sends one browse request, and so does a pull to refresh (each next to
  the separate "hosting" request for My events).
- Opened again from a link, an event painted whole (details, location, "Your event") 0.5 s
  after the tap. The server's answer came about 1.9 s later.
- A link to a removed event shows "This event is no longer available" with back, after one
  request (404).
- The Events tab shown again within 5 minutes sends nothing; shown again after more than 5
  minutes, it sends one browse request.
- Not tried on the device: the auction polling (no auction on the dev data); the widget tests
  cover it.

## Commits

App (`studio3`, `fix/event-page`):

| Commit | What |
|---|---|
| `803ced6` | Keep idle API connections for 60 s (B54) |
| `c059ceb` | Events tab: open on one browse request, not two (B54) |
| `de24e40` | Tests: wait for publish to finish (the flaky e2e test) |
| `97327c4` | Docs: speed report (B54) |
| `c9ffc33` | Renew the access token just before it runs out (fix 2) |
| `92eeffb` | Events tab: pull to refresh is one request (fix 3) |
| `e300b41` | Event page: open from an id at once and load it once (fix 4) |
| `ffbf974` | Event page: reopening paints the last copy; a double tap opens it once (fix 5) |
| `d98df62` | Events tab: load again when shown after 5 minutes away (fix 6) |
| `1cba6c3` | Home: don't fetch the event card's event twice (fix 7) |
| `cc53edc` | Event page: pause the auction polling while out of sight (fix 8) |
| `222d68d` | Tests: a Discover test reads the page's `eventId` (follows fix 4) |

Backend (`Studio3_backend`, `fix/event-page`):

| Commit | What |
|---|---|
| `80df9ef` | Database calls wait cooperatively under gevent (B54) |
| `67612f7` | nginx: gzip JSON, keep upstream connections open (B54) |
| `61d87ce` | Event cards in a fixed number of queries (B54) |
| `23d8c40` | A 160 px copy of profile photos (B54) |
| `c490375` | Tests: read config files as UTF-8 |
| `7124268` | An expired token is a 401 on open routes too (fix 1) |
| `d6b4167` | Event detail: the bill together, each check once (fix 9) |
| `bc8e587` | Refresh keeps the device's session (fix 11) |
| `2affa27` | Refresh sends the account's own fields (fix 11) |
| `c7f4c65` | Refresh secrets hashed with SHA-256 (fix 11) |
| `c67afa4` | Script: prune leaked sessions (fix 12) |
| `c723bbc` | Refresh is one transaction (fix 11) |
| `9514b40` | Event detail: ticket types read once (fix 10) |

## To deploy

1. Backend: deploy the branch (no migration). Copy `deploy/nginx/studio3.conf` and
   `nginx -t && systemctl reload nginx` (B54; `deploy.sh` doesn't install it).
2. Run `python scripts/prune_orphan_sessions.py`, check the counts, then run it again with
   `--apply`.
3. Watch the database connections: under gevent more requests hold one at once (pool 10 +
   20 overflow), and the Aiven plan's limit must cover that plus Celery.
4. Optional: the image backfill, for 160 px avatars of older photos (made anyway when next
   shown).
5. App: ships independently. A new app against the old server behaves as before. An old app
   against the new server gets 401 on an expired token, refreshes, and gets the right answer.
