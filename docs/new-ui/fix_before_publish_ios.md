# Fix before publishing on iOS: where we are lagging

What still stops Studio 3 from passing App Store review, from checking every item of
`docs/new-ui/APPLE_LAUNCH_CHECKLIST.md`. **Last checked 19 Dec 2026, 13:00** against the latest
app, `main` at `5763b04` (PR #29 merged, build `1.0.0+14`), the live server (`api.studio-3.co`)
and the live sites; updated later on 19 Dec on branch `fix/ios-studio-3-links` (support page,
studio-3.co links, TestFlight done). Numbers in brackets are checklist items.

**Only studio-3.co is used** for every link (privacy policy, support, app links). Its site is
this repo's `app/` folder, deployed on Vercel.

## Summary

The checklist's app-code items are done and merged. A guideline-by-guideline check
(`docs/new-ui/APP_STORE_GUIDELINES_AUDIT.md`, 19 Dec) found two more things the app must have
(A7, A8). The rest is content, App Store Connect setup, building on the Mac, and testing on
devices.

| # | Lagging item | Blocks review? | Owner | Status 19 Dec |
| --- | --- | --- | --- | --- |
| A1 | Real content in the live app, and the `artist` review account set up | **Yes** | Client | Not started: 2 posts, 1 test event; `artist` has 0 pieces, selling off |
| A2 | Test piece, test event, and the review notes pasted into App Store Connect | **Yes** | Client + us | Waits on A1 |
| A3 | A Support URL that works | **Yes** | Us, then deploy | Built: `studio-3.co/support` (`37bd71c`). Left: merge, deploy, put it in App Store Connect |
| A4 | Build 14 archived and uploaded from the Mac | **Yes** | Us (Mac) | Code ready on `main`; not uploaded yet |
| A5 | App Store listing, screenshots, App Privacy answers | **Yes** | Client + us | Not filled in |
| A6 | TestFlight pass on an iPhone and an iPad | **Yes** (risk) | Us + client | ✅ Done 19 Dec. Left: notifications after B1, quick look at build 14 |
| A7 | Filter for objectionable text in posts, comments, chat (Guideline 1.2) | **Yes** (named requirement) | Us | ✅ Built (backend `7f0de0c`, `321d3c3`; app `e8d8792`, `3b22270`); deploy the server |
| A8 | Minimum age decided, asked at sign-up, and matching the age rating (1.2.1(a), 2.3.6) | **Yes** (risk) | Us | ✅ 18+ built (Terms 2026-12-19); deploy; answer the rating as 18+ |
| B1 | APNs key in Firebase (notifications) | No | Client | Not done; app side finished |
| B2 | `studio-3.co` app links (bare domain redirects to www) | No | Whoever runs Vercel | www fixed and deployed; bare domain still 308 |
| B3 | Repo clean-up (browser profile, build folders) | No | Us + team | Not done |
| B4 | Apple Wallet pass certificate | No | Client | Not done; button hidden until then |
| B5 | Privacy Report check on the Mac | No | Us (Mac) | With A4 |
| B6 | Issuer contact details on Wallet passes (1.5) | Before Wallet goes on | Us (backend) | ✅ Built (`a3afcee`) |
| B7 | Real App Store / Play links on the share pages | No (launch) | Server config | Live pages use placeholders |

**Critical path:** A8 decision → A7 + A8 built → A1 → A2 → A4 (quick look on TestFlight) → A5
→ submit. A3 needs only the merge and a Vercel deploy.

## A. Blocks review: fix before submitting

### A1. The app looks empty to a reviewer [2.2] (client)
Guideline 2.1 (completeness) and 4.2 (minimum functionality). Checked live as a guest (again at
13:00, unchanged since the morning):

| What | Live today | Needed |
| --- | --- | --- |
| Pieces in Explore / For You | 2 posts, at most 1 for sale | 10 to 20 real pieces for sale by real artists |
| Upcoming events | 1, free, "this is Us" (looks like a test) | A few real events, one with paid tickets |
| `artist` review account | 0 pieces, 0 followers, selling not switched on | A piece for sale, a running auction, an upcoming event with tickets, one past order |

**Fix:** the client lists real work and sets up the `artist` account: switch on selling
(Stripe onboarding), list a piece for sale, start an auction that runs past the review dates,
host an upcoming event with a ticket type, and buy one piece from a second account so it has
an order. Guests can browse without an account now (5.1.1(v)), so an empty feed is the first
thing a reviewer sees.

### A2. The review notes describe content that isn't there [1.6] (client + us)
`docs/new-ui/APP_REVIEW_NOTES.md` says `artist` has "a piece for sale, a running auction, an
upcoming event with tickets and a past order". Not true until A1 is done.

**Fix:** after A1, create the two test items the notes point to: "App Review test piece"
($1, from a second account; put its handle where the notes say `@[TEST SELLER]`) and "App
Review test event" ($1 refundable ticket, hosted by an account other than `artist`). Keep or
delete the bracketed Wallet sentence, then paste the notes, the `artist` login and a contact
person into App Store Connect → App Review Information. The notes themselves are up to date
(guest browsing, camera, location, notifications).

### A3. A Support URL that works [2.1] (built; merge and deploy left)
Guideline 1.5. `https://studio-3.co/support` answered 200 but showed the web app's home
screen: the web app has no `/support` route.

**Done (`37bd71c`):** `app/public/support.html` (and its copies in `app/dist`, `app/.dist`),
served at `/support` by a rewrite in every Vercel config. It gives `support@studio-3.co` and
`privacy@studio-3.co`, answers the common questions (sign-in, orders, tickets and refunds,
report and block, deleting the account) using the app's own menu names, and links to the
privacy policy and `studio-3.co/delete-account`. Tests check the page, the copies and the
rewrites.

**Left:** merge, deploy on Vercel, check `https://studio-3.co/support` shows the page, then
enter it as the Support URL in App Store Connect.

### A4. Archive and upload build 14 [1.11, 1.7, 1.3] (us, on the Mac)
Build 13 was delivered with ITMS-90683 (missing "Always" location text). The fix and build
number 14 are on `main`.

**Fix:** on the Mac, from `main`: `flutter pub get`, `flutter build ios --config-only`,
`cd ios && pod install`, then Xcode → Product → Archive → Validate → Distribute. Check:
- the upload email no longer lists ITMS-90683, and lists nothing new;
- Organizer → Generate Privacy Report lists every SDK's manifest, OpenSSL's included (B5);
- App Store Connect doesn't ask the encryption question (1.2).

Submit build 14, not 13.

### A5. App Store Connect listing and App Privacy answers [4] (client + us)
Not filled in: name, subtitle, description, keywords, iPhone 6.9" (1320 × 2868) and iPad 13"
(2064 × 2752) screenshots, age rating (expect 17+), US only, copyright Third Place Studios LLC.

**Fix:** fill in 4.1 (screenshots after A1, so they show real content). For App Privacy (4.2),
answer every type in the privacy manifest: name, email, phone, user ID, **device ID** (the push
token), address, precise location, photos or videos, messages, other user content, purchase
history, payment info; all linked to the user, none for tracking, purpose App Functionality.
The answers must match `ios/Runner/PrivacyInfo.xcprivacy`.

### A6. TestFlight on a real iPhone and iPad [5, 1.1, 1.4, 1.5, 1.13] ✅ Done
Done 19 Dec (reported by the team). Two small things left:
- Notifications can only be checked once the APNs key is in Firebase (B1).
- On build 14, a quick look: a "Privacy Policy" link now opens `studio-3.co/privacy`, and the
  location and camera prompts show the new texts.

### A7. No filter for objectionable text [Guideline 1.2] (us)
Guideline 1.2 says apps with user content "must include: A method for filtering objectionable
material from being posted to the app", next to report, block and contact details. Report,
block (also in chat) and contact are there; the filter isn't. The backend checks nothing that
people write: captions, comments, chat messages, bios, piece and event titles and
descriptions. The only list is reserved usernames (`src/shared/username/blocklist.py`).

**Fix:** a server-side check, in one place, on every endpoint that saves text people write.
It refuses slurs, threats and sexual-violence terms (whole words, case and spacing variants)
with a clear message ("This contains words that aren't allowed on Studio 3"). The app shows
that message where the text was typed. Keep the list narrow: it is an art app, so words like
"nude" or "body" must stay allowed. Add a line to the review notes ("Text is filtered for
slurs and threats before it is posted"). Tests for each endpoint.

### A8. Minimum age not decided or asked [1.2.1(a), 2.3.6, 5.1.4] (client decides, us builds)
- The in-app Terms (`lib/screens/terms_page.dart`) say "You must be at least 13 years old".
- The privacy policy says "the platform is intended for adult users" and "Our ticketed events
  are 21+".
- Sign-up asks no age. Guideline 1.2.1(a) (creator content) asks for "an age restriction
  mechanism based on verified or declared age", and for a way to mark content above the app's
  age rating. Art can include nudity.
- The age rating questionnaire changed (required since 31 Jan 2026): ratings are now 4+, 9+,
  13+, 16+ and 18+; 17+ no longer exists.

**Fix:** the client picks the minimum age (recommended 18+: purchases, chat with strangers, art
that may include nudity, 21+ events, and it matches the policy). Then we: add "I'm 18 or older"
to sign-up (declared age, stored with the acceptance of the Terms), change the Terms to match,
and answer the age rating questionnaire to match (expect 18+). If the client picks 13+
instead, a "mature" flag on pieces and hiding them from under-18s are needed too.

## B. Doesn't block review, but should be done

### B1. Notifications need the APNs key [1.8, 2.3] (client)
The app side is finished (Firebase plist, Push entitlement, background mode, token, tap
routing). Without the APNs `.p8` key in Firebase, iPhones get no notifications. The review
notes mention notifications, so a reviewer may look for them.

**Fix:** the client uploads the APNs key in Firebase → Project settings → Cloud Messaging,
and ticks Push Notifications on the app ID; then send a test notification to an iPhone.

### B2. studio-3.co links don't open the app yet [2.3] (whoever runs Vercel)
Deployed since this morning: `https://www.studio-3.co/.well-known/apple-app-site-association`
now answers 200, as JSON, with the real Team ID. But the app's entitlement lists
`studio-3.co`, and the bare domain still redirects (308) to www; Apple doesn't follow
redirects for this file. `api.studio-3.co` links already work.

**Fix:** in Vercel → Domains, serve `studio-3.co` itself instead of redirecting it to www.
Then `https://studio-3.co/.well-known/apple-app-site-association` should answer 200.

### B3. Clean the repo [1.9] (us, with the team)
Still tracked: `app/.chrome-pd` (479 files, a browser profile that may hold saved passwords),
`ios/build` (296), `app/dist` and `app/.dist` (24 each), `android/build` (1).

**Fix:** the profile's owner changes its saved passwords; back up, `git filter-repo --path
app/.chrome-pd --invert-paths`, force-push at a quiet time; untrack `ios/build` and
`android/build`; untrack `app/dist` and `app/.dist` only after Vercel builds from `app/`;
everyone clones again.

### B4. Apple Wallet [2.3] (client)
The "Add to Apple Wallet" button stays hidden until the server has the pass certificate, so
nothing breaks without it. Needs the Pass Type ID `pass.co.studio-3.ticket`, `pass.p12` and its
password.

### B5. Privacy Report on the Mac [1.3]
Done with A4.

### B6. Wallet passes have no issuer contact details [Guideline 1.5] (us, backend)
1.5: "ensure that Wallet passes include valid contact information from the issuer". The pass
back (`src/modules/wallet/apple_pass.py`) has the ticket number, name, address and entry rule,
but no contact.

**Fix:** add a back field "Questions about this ticket" with `support@studio-3.co` and
(214) 506-0426, and the host's name. Before Wallet is switched on (B4).

### B7. Share pages link to placeholder store listings (server config)
Live `api.studio-3.co/share/...` pages link to `https://apps.apple.com/app/id0000000000` and
`https://play.google.com/store/apps/details?id=com.example.studio3`: `APP_STORE_URL` and
`PLAY_STORE_URL` aren't set on the server, so the code's placeholders show.

**Fix:** on the server set `APP_STORE_URL=https://apps.apple.com/app/id6794667448` (Apple ID
from App Store Connect) and `PLAY_STORE_URL=https://play.google.com/store/apps/details?id=com.studio3.discover`,
and restart. The App Store link works once the app is approved.

## C. Done and merged (PR #29, `main` `5763b04`)

| Commit | What |
| --- | --- |
| `63630a2` | ITMS-90683: added `NSLocationAlwaysAndWhenInUseUsageDescription`, saying the app uses location only while open. `geolocator_apple` calls `requestAlwaysAuthorization` only when the When In Use text is missing, so the app never asks for Always; Apple's scan flags the call anyway. Test fails without it. |
| `265c452` | Build number 14 (13 is in App Store Connect). |
| `4ce1671` | Camera text said "take a photo to post"; the app only scans codes with the camera. Text now says what it's used for (Guideline 5.1.1: purpose strings must be accurate). |
| `1dbdb98` | Review notes: guests can "Look around first", camera and location uses, notifications. 3,163 characters. |
| `d8a4a1a` | studio-3.co app links file: real Team ID (`5XVXDNBNKN`) in `app/public`, `app/dist`, `app/.dist`; every Vercel config serves it as JSON. Tests check both. Live on www since 19 Dec. |
| `8ea2deb` | Privacy manifest declares Device ID (the push token, now that notifications are built). |
| `5792316`, `b9d7b95` | `APPLE_LAUNCH_CHECKLIST.md` checked again on 19 Dec, and this file. |

Not merged yet, branch `fix/ios-studio-3-links`:

| Commit | What |
| --- | --- |
| `b9d10ec` | Privacy Policy link opens `studio-3.co/privacy` (was another domain). |
| `37bd71c` | Support page at `studio-3.co/support` (A3). |
| `5e5edb0` | App: Deactivate or delete account moved to Settings → Account (as Instagram); review notes updated. Help unchanged. |
| `64db8e9` | Website: Help & support (email) in Settings; Delete account under "Account ownership and control"; site rebuilt. |

## D. Checked and passing (no action)

- Photo-saving text, no-encryption key, privacy manifest in the app (no privacy-manifest
  issue in build 13's upload email), required-reason APIs including the plugins added since
  17 Nov (`apple_maps_flutter` calls none; `path_provider_foundation` has no native code now).
- Privacy Policy links open `https://studio-3.co/privacy` (`b9d10ec`), the page this repo
  serves; it is live (redirects to `www.studio-3.co/privacy`, 200). Put the same URL in App
  Store Connect.
- iPhone and iPad targets, iPad orientations, the 600 pt column.
- Guest browsing (5.1.1(v)), account deletion, report and block, Terms agreement at sign-up.
- No third-party sign-in, so Sign in with Apple isn't needed (4.8). Apple Pay is off
  (no merchant id), so no Apple Pay capability is needed.
- Payments through Stripe for physical art and in-person events (3.1.3(e), 3.1.5).
- No microphone use; build 13's email didn't ask for the microphone text.
- Notifications set up in the app (Firebase plist, entitlement, background mode).
- `api.studio-3.co/.well-known/apple-app-site-association` is right (Team ID, bundle id, JSON).
- Automatic tests: `test/new_ui/ios_launch_checklist_test.dart` (22) and the full suite
  (1,502 passed, 112 skipped, 0 failed) pass on what was merged.
