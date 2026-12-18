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

## Found on the emulator before any change

| # | What happened | Where |
|---|---|---|
| F1 | On the viewer's own event, the page showed **Follow** and **Get tickets**, then turned into "Your event" and **Manage event** 2.5 s later. | backend `optional_auth` |
| F2 | After 15 minutes in the app, every open screen (Events tab, an event, feeds, pieces) answered as for a guest: not the host, nothing saved, not going. The app never refreshed its token for them. | backend `optional_auth`, app `ApiClient` |
| F3 | Pull to refresh on the Events tab sent two browse requests one after the other (~2.6 s instead of ~1.3 s). | app `EventPage._load` |
| F4 | An event's detail took 2.5 s and 17 queries with nothing on its bill. | backend `event_to_dict` |
| F5 | Opening an event from a notification, a link, chat or Saved fetched it, then opened the page, which fetched it again. Nothing on screen meanwhile, and a network error did nothing at all. | app `_openEvent`, `SavedPage` |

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
- **Commit:** backend `2400e55`.

### 2. The app renews its token before it runs out (app) — F2

- **Cause:** with fix 1, the first request after 15 minutes is a 401, then a refresh, then the
  request again: an extra round trip (~0.35 s from India) on the screen being opened.
- **Fix:** `ApiClient` renews the token first when it is within 30 s of its end. It times
  the token by how long it has been on the phone, and by its `exp` while the phone's clock
  agrees with the server's. A phone whose clock is ahead would otherwise renew on every
  request. A request sent while a refresh is in flight waits for the new token.
- **Tests:** `test/api_client_token_renewal_test.dart` (4); `token_refresh_test.dart` passes.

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
