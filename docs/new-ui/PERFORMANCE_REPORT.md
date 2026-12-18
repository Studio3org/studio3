# Speed test and improvement plan — 18 Dec 2026

What makes the app feel slow, what was measured, what is already fixed in the working tree,
and the best way to fix the rest. Ranked by how much each one is felt.

## Summary

- **The server's own work is not the problem.** On production, a request's time is almost all
  network distance and handshakes. From India, a new HTTPS connection costs ~0.7 s before the
  request is even sent. Each request on an open connection costs ~0.35 s.
- **The biggest real bug: one slow database query froze every other request on the server.**
  Production runs one gevent worker, and the Postgres driver (psycopg2) wasn't cooperating with
  gevent. So the home screen's 8 parallel requests ran one after another, and so did every
  other user's. **Fixed** (backend, needs deploy).
- **The Events tab's real cost: every event card ran its own 7–9 queries.** A full tab is
  ~50 cards, so about 400 database round trips one after another. **Fixed:** cards for the
  whole list now take 7 queries, whatever the count (backend).
- **Cheap network wins, all fixed:**
  - nginx doesn't compress JSON. **Fixed** in the config; needs installing on the server.
  - nginx's keep-alive to the app never worked. **Fixed** in the same config.
  - The app dropped idle connections after 15 s, so the next tap paid the handshake again.
    **Fixed** (app).
  - The Events tab asked for its list twice on open. **Fixed:** one request (app).
  - Avatars downloaded a 480 px copy for a ~120 px circle. **Fixed:** profile photos get a
    160 px copy (backend).
- **Looked at and left out on purpose, with reasons below:** HTTP/2 in the app, a cache header
  on original photos, folding the feed's fixed ~26 queries.
- **Needs a decision, not code:** the API's distance from users (CloudFront in front of it, or
  move the region).

## How it was tested

- **Test account:** `qa_tester_s3` (`qa.tester@example.com`), on the **dev** database (Aiven),
  not production. The password is kept outside the repo.
- **Sign-up code, without a real inbox or any change to the code:**
  - A local launcher (not in the repo) ran the normal dev server on port 9100.
  - It wrote account emails to a local file instead of sending them.
  - The account was then made through the real `/api/auth/otp/generate` → `/api/auth/register`
    flow. Nothing was emailed and nothing was added to production.
- **App:** a profile build (real speed, not debug), run on the Pixel 7 emulator with
  `--dart-define=API_BASE_URL=http://10.0.2.2:9100`. It went through sign in, onboarding,
  Home, Explore, Events, Profile, Inbox (Activity and Messages).
  - No crashes and no app errors in the log.
- **Per request, the launcher recorded:** time, SQL queries, Redis calls and database
  connections taken.
  - From this PC, one database round trip is 141 ms and one Redis round trip ~290 ms (both
    hosted far away). So local times are inflated, but the **counts** carry over to production.
- **Production:** only public, read-only requests as a signed-out guest (feed, explore, event
  browse, health). Nothing was written.

## Measurements

### Production, from India, signed out (new connection each time)

| Request | TCP connect | + TLS | First byte | Size |
|---|---|---|---|---|
| `/health` | 0.34–0.44 s | 0.73–0.83 s | 1.05–1.20 s | 205 B |
| `/api/feed/for-you` | 0.32–0.38 s | 0.65–0.78 s | 0.97–1.08 s | 3.9 KB |
| `/api/feed/explore` | 0.33–0.42 s | 0.70–0.83 s | 0.98–1.16 s | 3.9 KB |
| `/api/events/browse` | 0.35–0.38 s | 0.69–0.69 s | 0.98–1.00 s | 2.4 KB |

`/health` does no work and is as slow as the feed. First byte minus TLS is one round trip
(~0.3 s), so the server's own time is a few milliseconds. Every byte of delay is distance.

### Round trips per request (dev server, signed in)

| Request | SQL | Redis | Notes |
|---|---|---|---|
| `POST /api/auth/login` | 10 | 5 | plus bcrypt; once per sign-in, fine |
| `GET /api/feed/for-you` | 26–28 | 1 | already batched (fixed count per page, not per item) |
| `GET /api/feed/explore` | 24 | 1 | same |
| `GET /api/user/me` | 10 | 1 | |
| `GET /api/events/browse` | 7 | 1 | with no events; plus 7–9 per event card before #5, and asked twice on open before #6 |
| `GET /api/users/:u/posts` | 7 | 1 | |
| Inbox, badges, saved, orders, tickets, drafts | 1–2 | 1 | |

There are no per-item (N+1) loops left in the screens tested. On production the database sits next to
the server, so 26 queries are ~25–50 ms. That is worth trimming later, but it isn't what people feel.

### Requests waiting on each other (the bug that was fixed)

| | Before | After |
|---|---|---|
| 6 one-query requests sent together | came back one after another: 2.8, 4.5, 5.0, 5.5, 5.9, 7.1 s | all ~2.8–3.2 s, the same as one alone |
| unread badge sent beside a feed load | 9.9 s (waited for the whole feed) | 2.7 s (the same as alone) |
| Home on the emulator, 8 requests at once | badge, inbox and events calls took 10.6–13.8 s | Explore/Events/Inbox calls 0.6–0.9 s each in parallel |

(Absolute numbers are the dev setup's distance. The shape is the point: before, every
request queued behind the slowest one.)

## Findings, ranked, with the best fix

### 1. A database query froze the whole server — FIXED (backend; deploy to take effect)

- **What:**
  - `gunicorn -k gevent -w 1` serves everyone from one process, and gevent lets one request
    wait while others run.
  - But psycopg2 talks to Postgres from C, which gevent's monkey-patching can't reach. So
    every query blocked the whole process.
  - One person's feed (26 queries) held up every chat message, badge and page for every other
    user. The app's own parallel calls on launch also ran one by one.
- **Fix:** `src/shared/config/gevent_db.py`, called first thing in `wsgi.py` and `run.py`.
  - It installs psycopg2's wait callback, the documented hook (the same code the `psycogreen`
    package ships), so a greenlet waiting on Postgres lets others run.
  - It only installs in a process gevent has patched. The Celery worker and scripts are
    unchanged.
  - COPY and LISTEN/NOTIFY don't work in this mode; the code uses neither.
- **Tests:** `tests/unit/test_gevent_db.py` (4). Measured before and after against the dev
  database, as above.
- **Watch after deploy:**
  - More requests now hold a database connection at the same time. The pool allows 10 + 20
    overflow; the Aiven plan's connection limit must be above that.
  - Send the Celery worker's needs on top of that too.

### 2. JSON is sent uncompressed — FIXED in `deploy/nginx/studio3.conf` (install on the server)

- **What:**
  - No `Content-Encoding` on any API answer.
  - A signed-in feed page is 33.9 KB of JSON; gzip (level 5) makes it 3.8 KB, about 9× smaller.
  - On a phone network, that is the difference between one and several round trips for the
    body.
- **Fix:**
  - `gzip on`, level 5, for `application/json` (and text, CSS, JS), over 1 KB, with
    `gzip_proxied any`.
  - The app's HTTP client already asks for gzip and unpacks it itself. No app change needed.

### 3. nginx's keep-alive to the app never worked — FIXED in the same file

- **What:**
  - `proxy_set_header Connection "upgrade"` was sent on **every** request.
  - So nginx closed its connection to gunicorn after each one, and `keepalive 32` did nothing.
- **Fix:** a `map $http_upgrade $studio3_connection` sends `upgrade` only for the Socket.IO
  WebSocket handshake. Other requests keep the connection open.

**Installing 2 and 3:** `deploy.sh` does not copy the nginx file; only `setup-ssl.sh` does. On
the server:

```bash
sed "s/DOMAIN_PLACEHOLDER/api.studio-3.co/g" deploy/nginx/studio3.conf | sudo tee /etc/nginx/conf.d/studio3.conf
sudo nginx -t && sudo systemctl reload nginx
curl -s -D - -o /dev/null -H 'Accept-Encoding: gzip' https://api.studio-3.co/api/feed/explore | grep -i content-encoding   # expect: gzip
```

Check first that certbot hasn't added lines to the live file that the repo copy lacks
(`diff` them). If it has, add only the two changes by hand.

### 4. The app closed idle connections after 15 s — FIXED (app)

- **What:**
  - Dart's `HttpClient` closes an unused connection after 15 s.
  - Reading a post for 20 s, then tapping, meant a new TCP + TLS handshake: ~0.7 s extra on
    every such tap.
- **Fix:**
  - `ApiClient` builds its `HttpClient` with `idleTimeout` 60 s.
  - That is below nginx's 75 s `keepalive_timeout`, so the app never sends on a socket the
    server has already closed.
- **Test:** `test/api_client_keepalive_test.dart`.
- **Checked on the emulator** (new profile build). After a pull to refresh, the app's HTTP
  connection stayed open for about 60 s with nothing sent, then closed. The old build would
  have closed it at 15 s. The chat realtime socket stays open separately, as before.

### 5. Event cards asked for themselves one at a time — FIXED (backend)

- **What:**
  - Every event card (`event_card`) ran its own queries: host, paid ticket types, the
    viewer's tickets, saved, going count (three times for a capped event), the viewer's RSVP
    and waitlist place. That is 7–9 per card, one after another.
  - The Events tab (`/api/events/browse`, up to 50 per section), event lists, Explore's
    Upcoming shows, collections with events, invites and piece requests all built cards in a
    loop. About 400 round trips for a full tab.
  - The dev database has no events, so this didn't show up in the timings above; reading the
    code found it.
- **Fix:** `event_cards(db, events, viewer_id)` builds a whole list's cards with one query per
  kind: 7 for a signed-in viewer, 3 for a guest, however many cards.
  - `event_card` is now that function for one event, so a single card and a list can't drift
    apart.
  - Every list that built cards in a loop uses it.
- **Tests:** `tests/unit/test_event_cards_batched.py` (6, SQLite):
  - The cards are identical to the old one-by-one ones for a signed-in viewer, someone else
    and a guest. Covered cases: paid, free, a closed paid type, capped, full, own event,
    tickets in several states, saved, RSVP'd and in line.
  - 7 queries for 1 card or 5; the old way was over 3× that for 5.

### 6. The Events tab asked for its list twice — FIXED (app)

- **What:** opening Events called `/api/events/browse` for the whole tab and, at the same
  moment, `/api/events/browse?from=…&limit=50&near=…` for the Home / Near me view on screen.
  Both answers held the same events.
- **Fix:** the tab opens with the narrowed request only (`EventPage._open`).
  - Home / Near me with no search is everything coming up, so that answer is also kept as the
    whole tab (`EventService.browse(keepAsWholeTab:)`). Other ranges still use the whole tab
    for their first paint.
  - If that request fails, the plain one runs as before, with its error message and Try again.
  - Pull to refresh is unchanged.
- **Tests:** `event_flow_e2e_test.dart` now expects one browse request on open. The Events
  tab tests pass (37; one golden test is skipped unless `NEW_UI_GOLDENS=1`).
- **Checked on the emulator:** opening Events sent one request,
  `/api/events/browse?from=…&limit=50` (1.8 s, 7 queries, against the dev server), and
  showed the empty state. The dev database has no events.

### 7. Avatars downloaded a 480 px copy — FIXED (backend)

- **What:**
  - Avatars draw at ~40 points, about 120 pixels on a 3× phone.
  - The smallest copy the server made was 480 px (~37 KB), and a feed or chat list shows a
    dozen avatars.
- **Fix:** profile photos also get a **160 px** copy (~5 KB). Piece, post, event and cover
  photos are unchanged.
  - The app already picks the smallest copy that fits (`ImageSizes.forWidth`), so it uses it
    with no app change.
  - **Existing avatars** are made again the first time a response shows them, and their
    480/1080 copies keep being returned meanwhile.
  - `scripts/backfill_image_sizes.py` also does the rest of them in one go: it now counts a
    photo that lacks a newer width as not done.
- **Tests:** 3 new in `tests/unit/test_image_sizes_unit.py`, and one API test in
  `tests/api/test_image_sizes_b40.py` (needs the test database; not run here).

### 8. The API is far from the people using it — DECIDE (infrastructure)

- **What:**
  - From India the round trip is ~330 ms. Every request pays it at least once, and a cold
    connection three times.
  - No code change removes distance.
- **Best method,** depending on where most users are:
  - **Users mostly in one region:** run the API (EC2 + database + Redis together) in that
    region. All three must move together; an API near users but far from its database is
    slower.
  - **Users spread out:** put **CloudFront in front of the API** (caching off for `/api/*`,
    all headers/cookies forwarded, WebSocket allowed).
    - TLS then ends at the nearest edge, and the rest travels on AWS's network over warm
      connections.
    - This typically cuts a cold request by 2 of its 3 round trips. Little to change in code.
- **Measure first:** CloudWatch or the access log's client IPs show where requests come from.

## Looked at and left out, and why

### HTTP/2 from the app — not now

- **Gain:** at launch the app's ~8 parallel requests open their connections at the same time,
  so the handshakes overlap. The wait is about one handshake either way.
  - With the 60 s idle timeout (item 4) those connections stay warm afterwards.
  - So HTTP/2 would mostly save sockets, not time.
- **Cost:**
  - `dio_http2_adapter` (2.9.0) neither asks for gzip nor unpacks it, so it would undo item 2
    unless decompression is written by hand.
  - It adds a dependency on the path of every request.
- **Revisit** if the server's socket count becomes a problem, or with a client that handles
  both (for example Cronet).

### A cache header on original photos — not worth it

- **Risk:**
  - An earlier app version sent `pieceId` when asking to upload, so a released build can put
    a new photo under an old photo's key. An "immutable" header would then show the old
    photo for a year.
  - Signing the header into the upload URL would also make every released app's uploads
    fail, since they don't send it.
- **Gain:**
  - The app's image cache already keeps a file 7 days without a header (then a cheap
    revalidation).
  - CloudFront already serves originals from its cache.
- The resized copies, which grids and feeds use, are already cached for a year.

### Folding the feed's ~26 queries — not worth it now

- For You and Explore run a fixed ~26 queries a page, not per item: about 25–50 ms on
  production, where the database is next to the server.
- After item 1 they no longer hold anyone else up.
- Folding the like, comment, saved and liked counts into two queries would save ~20 ms
  against a 330 ms round trip, for a rewrite of the busiest read. Re-measure under real load
  after deploying item 1 first.
- `pool_pre_ping` stays: it is what stops a dropped database connection from failing a
  request.

## Things noticed outside speed

- **Dev media is broken:**
  - Every image and video the dev database points at returns 403 from CloudFront (e.g.
    `amara/pieces/…/original.png`), so all pictures are blank against the dev server.
  - Production media loads fine.
  - Either restore those objects to the bucket or reseed dev with media that exists.
- **Dev has no events.** The event fixes are tested on SQLite and by reading the code, not
  against real event data. Check the Events tab on staging/production after deploying.
- **First-run permission prompts:** notifications pops up as soon as Home first opens, and
  location as soon as Explore first opens. Asking when the person first uses a feature that
  needs it (a reminder, "near me") is usually accepted more often.
- **Fixed:** `tests/unit/test_config_contract.py` failed on Windows only, because it read
  UTF-8 files with the system encoding. It now reads them as UTF-8.
- **Dev secret:** the dev `JWT_SECRET` is 23 bytes, and PyJWT warns below 32. Dev only; make
  sure production's is longer.
- **Not measured:** frame-by-frame smoothness. The emulator isn't a fair test, and Android's
  `gfxinfo` can't see Flutter's renderer. Use Flutter DevTools (Performance tab) on a real
  mid-range phone with a profile build.

## What changed in the working tree (not committed)

| Repo | File | Change |
|---|---|---|
| backend | `src/shared/config/gevent_db.py` (new) | psycopg2 wait callback for gevent |
| backend | `wsgi.py`, `run.py` | install it before the app opens connections |
| backend | `deploy/nginx/studio3.conf` | gzip for JSON; keep-alive to the app |
| backend | `src/modules/events/events_controller.py` | `event_cards`: a list's cards in 7 queries; used by every list |
| backend | `src/modules/feeds/feeds_controller.py`, `src/modules/collections/collections_controller.py` | their event cards built together |
| backend | `src/shared/storage/image_sizes.py`, `scripts/backfill_image_sizes.py` | 160 px copy of profile photos; older ones made again |
| backend | `tests/unit/test_gevent_db.py`, `tests/unit/test_event_cards_batched.py` (new) | 4 + 6 tests |
| backend | `tests/unit/test_image_sizes_unit.py`, `tests/api/test_image_sizes_b40.py` | 3 + 1 tests |
| backend | `tests/unit/test_config_contract.py` | read files as UTF-8 |
| app | `lib/services/api_client.dart` | 60 s idle connections |
| app | `lib/screens/event_page.dart`, `lib/services/event_service.dart` | Events opens on one request |
| app | `test/api_client_keepalive_test.dart` (new), `test/new_ui/event_flow_e2e_test.dart` | 1 new test; one request expected |

**Checks run:**
- Backend: 479 unit tests pass (`tests/unit --noconftest`, no database), and ruff is clean.
  - The API tests (`tests/api`) need the test database and were not run here.
- App: `flutter analyze` shows no errors or warnings on the changed files.
  - The new test, the API-config and chat tests, and the Events tab tests pass.
  - Full suite: 1466 pass, 112 skipped, 1 failed: `event_flow_e2e_test.dart` "host: a
    publish that fails half way…". It covers the host publish flow, not the code changed
    here. It passes when the file is run alone (twice, 11/11), so it timed out under the full
    run's load.
- Emulator, on a new profile build with all the app changes (signed in as the test account
  against the local dev server): Home, Explore, Events and Profile load, and the inbox lists
  are fetched in the background. Events opens on one request. Idle connections are kept for
  60 s.
