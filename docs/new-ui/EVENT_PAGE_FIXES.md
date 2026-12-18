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
