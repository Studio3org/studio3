# Fix before publishing on iOS

What still stops Studio 3 from passing App Store review, found by checking every item of
`docs/new-ui/APPLE_LAUNCH_CHECKLIST.md` on 19 Dec 2026. Checked against `main` (`35db474`,
build 13, in App Store Connect), the branch `fix/ios-launch`, the live server
(`api.studio-3.co`) and the live sites. Numbers in brackets are checklist items.

Already fixed on `fix/ios-launch` (not merged or pushed yet) is listed at the end.

## A. Blocks review: fix before submitting

### A1. The app looks empty to a reviewer [2.2] (client)
Guideline 2.1 (completeness) and 4.2 (minimum functionality). Checked live, as a guest:

| What | Live today | Needed |
| --- | --- | --- |
| Pieces in Explore / For You | 2 posts, at most 1 for sale | 10 to 20 real pieces for sale by real artists |
| Upcoming events | 1, free, "this is Us" (looks like a test) | A few real events, one with paid tickets |
| `artist` review account | 0 pieces, 0 followers, selling not switched on | A piece for sale, a running auction, an upcoming event with tickets, one past order |

**Fix:** the client lists real work, and sets up the `artist` account: switch on selling
(Stripe onboarding), list a piece for sale, start an auction that runs past the review dates,
host an upcoming event with a ticket type, and buy one piece from a second account so it has
an order. Guests can now browse (5.1.1(v)), so an empty feed is the first thing a reviewer
sees.

### A2. The review notes describe content that isn't there [1.6] (client + us)
`docs/new-ui/APP_REVIEW_NOTES.md` says `artist` has "a piece for sale, a running auction, an
upcoming event with tickets and a past order". Not true until A1 is done.

**Fix:** after A1, also create the two test items the notes point to: "App Review test piece"
($1, from a second account; put its handle where the notes say `@[TEST SELLER]`) and "App
Review test event" ($1 refundable ticket, hosted by an account other than `artist`). Then
keep or delete the bracketed Wallet sentence and paste the notes, the `artist` login and a
contact person into App Store Connect → App Review Information. (The notes were brought up to
date on 19 Dec for guest browsing, the camera, location and notifications.)

### A3. The Support URL doesn't exist [2.1] (client)
Guideline 1.5. `https://studiosthree.com/support` answers 200 but the site has no `/support`
page; it shows the home page. A reviewer who opens it finds no support.

**Fix (pick one):** put `https://studiosthree.com/contact` in App Store Connect's Support URL
(a real "Contact Us" page with a message form), or have the client add a `/support` page with
`support@studio-3.co` and the phone number.

### A4. Upload build 14 with the ITMS-90683 fix [1.11, 1.7] (us, on the Mac)
Build 13 was delivered with ITMS-90683 (missing `NSLocationAlwaysAndWhenInUseUsageDescription`).
Fixed on `fix/ios-launch`, with the build number raised to 14.

**Fix:** merge `fix/ios-launch`, then on the Mac: `flutter pub get`, `flutter build ios
--config-only`, `cd ios && pod install`, Xcode → Product → Archive → Validate → Distribute.
Check the upload email no longer lists ITMS-90683, and submit build 14, not 13.

### A5. App Store Connect listing and App Privacy answers [4] (client + us)
Not filled in yet: name, subtitle, description, keywords, iPhone 6.9" and iPad 13"
screenshots, age rating (expect 17+), US only, copyright Third Place Studios LLC.

**Fix:** fill in 4.1. For App Privacy (4.2) answer every type in the privacy manifest:
name, email, phone, user ID, **device ID** (new: the push token), address, precise location,
photos or videos, messages, other user content, purchase history, payment info; all linked
to the user, none for tracking, purpose App Functionality. The answers must match
`ios/Runner/PrivacyInfo.xcprivacy`.

### A6. Test build 14 on a real iPhone (TestFlight) [5, 1.1, 1.4, 1.13] (us + client)
None of the on-device checks have been done. The ones a reviewer is most likely to hit:
- Look around as a guest; Buy, Bid, Follow and Get tickets each ask to log in.
- Each "Privacy Policy" link opens the policy in Safari.
- Share a QR code → Save Image saves it (this crashed before the 17 Nov fix).
- "Don't allow" on each permission; the app keeps working.
- Buy, bid, ticket and refund flows with the test items from A2.
- On an iPad (the app ships for iPad): each tab in portrait and landscape, the scanners,
  the venue map.

## B. Doesn't block review, but should be done

### B1. Notifications need the APNs key [1.8, 2.3] (client)
The app side is finished (Firebase plist, Push entitlement, background mode, token, tap
routing). Without the APNs `.p8` key in Firebase, iPhones get no notifications. Reviewers
don't usually test them, but the notes now mention them.

**Fix:** the client uploads the APNs key in Firebase → Project settings → Cloud Messaging,
and ticks Push Notifications on the app ID; then send a test notification to an iPhone.

### B2. studio-3.co links don't open the app [2.3] (us + whoever runs Vercel)
The site's app links file said `REPLACE_WITH_TEAM_ID` (fixed on `fix/ios-launch`), and the bare
domain redirects to www, which Apple doesn't follow for this file. `api.studio-3.co` links
already work.

**Fix:** deploy the web app after merging, and in Vercel → Domains serve `studio-3.co`
itself instead of redirecting it to www. Then check
`https://studio-3.co/.well-known/apple-app-site-association` answers 200 with JSON.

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

### B5. Things to check on the Mac once [1.3]
After archiving, Organizer → Generate Privacy Report: every SDK's manifest is listed,
OpenSSL's included (it now comes from `OpenSSL-Package` through Swift Package Manager).

## C. Fixed on `fix/ios-launch` (19 Dec)

Branch off `main`, one commit per fix.

| Commit | What |
| --- | --- |
| `706e07e` | ITMS-90683: added `NSLocationAlwaysAndWhenInUseUsageDescription`, saying the app uses location only while open. `geolocator_apple` calls `requestAlwaysAuthorization` only when the When In Use text is missing, so the app never asks for Always; Apple's scan flags the call anyway. Test fails without it. |
| `acbda65` | Build number 14 (13 is in App Store Connect). |
| `0a82ddb` | Camera text said "take a photo to post"; the app only scans codes with the camera. Text now says what it's used for (Guideline 5.1.1: purpose strings must be accurate). |
| `68d3c95` | Review notes: guests can "Look around first", camera and location uses, notifications. 3,163 characters. |
| `af0363c` | studio-3.co app links file: real Team ID (`5XVXDNBNKN`) in `app/public`, `app/dist`, `app/.dist`; every Vercel config serves it as JSON. Tests check both. |
| `23428f0` | Privacy manifest declares Device ID (the push token, now that notifications are built). |
| `5cf57d4` | Test only: the host publish test waits for publish to finish instead of 14 fixed rounds. It failed on `main` under load (2 runs in 3); cherry-picked from `fix/event-page` (`bf07f1c`), the same change, so both branches merge cleanly. |
| (docs) | `APPLE_LAUNCH_CHECKLIST.md` updated to 19 Dec, and this file. |

## D. Checked and passing (no action)

- Photo-saving text, no-encryption key, privacy manifest in the app (no privacy-manifest
  issue in build 13's upload email), required-reason APIs including the plugins added since
  17 Nov (`apple_maps_flutter` calls none; `path_provider_foundation` has no native code now).
- Privacy Policy links open `https://studiosthree.com/privacy` (live); the copy at
  `https://www.studio-3.co/privacy` is deployed.
- iPhone and iPad targets, iPad orientations, the 600 pt column.
- Guest browsing (5.1.1(v)), account deletion, report and block, Terms agreement at sign-up.
- No third-party sign-in, so Sign in with Apple isn't needed (4.8). Apple Pay is off
  (no merchant id), so no Apple Pay capability is needed.
- Payments through Stripe for physical art and in-person events (3.1.3(e), 3.1.5).
- No microphone use; build 13's email didn't ask for the microphone text.
- Notifications set up in the app (Firebase plist, entitlement, background mode).
- `api.studio-3.co/.well-known/apple-app-site-association` is right (Team ID, bundle id, JSON).
- Automatic tests: `test/new_ui/ios_launch_checklist_test.dart` (22) and the full suite pass.
