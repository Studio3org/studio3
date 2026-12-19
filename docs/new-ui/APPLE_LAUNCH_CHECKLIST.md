# Studio 3: Apple launch checklist

What still has to be built or set before the iOS app can pass App Store review. Built from
"Studio 3 — Launch Checklist and Status" (Sahil Sinha, 17 Nov 2026) and checked against this
repo (`ui/redesign`) on 17 Nov 2026. The guideline numbers are Apple's App Store Review
Guidelines.

**Checked again 19 Dec 2026** against build 13 (`35db474`, in App Store Connect), then the latest
`main` (`5763b04`: PR #29 merged `fix/ios-launch`, build `1.0.0+14`), and against the live sites
and server (last at 13:00). What is still open before submitting, who owns it and how to fix
it, is in `docs/new-ui/fix_before_publish_ios.md`.

Tick a box when the item is done and checked. Items marked **(us)** are app code or repo
work; **(client)** items need the client's accounts or files.

## 1. App fixes we make (us)

### 1.1 "Save Image" crashes: add the photo-saving permission text (Guideline 2.1)
- [x] In `ios/Runner/Info.plist`, add `NSPhotoLibraryAddUsageDescription` with:
      "Studio3 saves the QR codes you choose to your photo library." (done 17 Nov)
- [x] iPad: the share sheet needs an anchor there or it doesn't open. The QR codes page and
      "Download all" passed none; `QrImageShare` now falls back to the middle of the screen
      (done 17 Nov).
- [x] Tests: `test/new_ui/ios_launch_checklist_test.dart` checks the Info.plist texts and that one
      code and "Download all" send their PNGs with an anchor (5 tests; they fail without the
      fixes).
- [ ] Build, share a QR code, tap Save Image, and check it saves (needs a Mac and an iPhone).

Found: `Info.plist` had `NSPhotoLibraryUsageDescription` (read) but not the "add" key. "Save
Image" is the iOS share sheet's own option (the QR is shared through `share_plus` in
`lib/utils/qr_image_share.dart`), and iOS stops the app when it writes to Photos without that
key.

### 1.2 Stop the encryption question on every upload
- [x] In `ios/Runner/Info.plist`, add `ITSAppUsesNonExemptEncryption` = `NO` (done 17 Nov).
- [x] Checked it's true: the app's only encryption is HTTPS through iOS, plus the
      `cryptography` package used solely to verify the Ed25519 signature on ticket QR codes
      (`lib/services/offline_check_in.dart`). Authentication and signature checks are exempt;
      nothing is encrypted to keep it secret.
- [x] Test: `test/new_ui/ios_launch_checklist_test.dart` fails if the key goes missing or
      turns true.
- [ ] On the next upload, check App Store Connect no longer asks the encryption question
      for the build. If the app later adds its own encryption of data (not HTTPS, not
      signatures), revisit this.

Found: the key was missing, so every upload asked.

### 1.3 Privacy manifest (`PrivacyInfo.xcprivacy`)
- [x] `ios/Runner/PrivacyInfo.xcprivacy` written and added to the Runner target's Resources
      in `ios/Runner.xcodeproj/project.pbxproj` (done 17 Nov).
- [x] `NSPrivacyTracking` false, no tracking domains (no analytics, ads or tracking SDKs).
- [x] Collected data, all linked to the account, none for tracking, purpose App Functionality:
      name, email, phone, user ID, physical address, precise location (lat/lng is sent in
      full for nearby sellers and events), photos or videos, messages (chat), other user
      content (captions, comments), purchase history, payment info (through Stripe).
- [x] **Device ID** added 19 Dec: notifications are built now, and the push token (Firebase
      Cloud Messaging, through its installation ID) is stored with the account
      (`lib/services/device_service.dart`).
- [x] Required-reason APIs. Checked every iOS plugin: all but five ship their own manifest.
      Of those five, two call such APIs, now declared: UserDefaults `CA92.1` (`stripe_ios`)
      and file timestamp `C617.1` (`easy_video_editor` reads a video's creation date).
      `firebase_core`, `printing` and `flutter_wallet_card` call none.
- [x] Re-checked 19 Dec for the plugins added since: `apple_maps_flutter` (venue maps) ships
      no manifest and calls no required-reason API; `path_provider_foundation` 2.6 has no
      native code any more (it reaches Foundation from Dart). Nothing new to declare.
- [x] OpenSSL: plugins now build through Swift Package Manager (only `apple_maps_flutter`
      still comes through CocoaPods, which is why `ios/Podfile.lock` lists only it).
      `flutter_wallet_card` pulls OpenSSL from `krzyzanowskim/OpenSSL-Package` 3.6.x, which
      Xcode fetches; its code never calls OpenSSL.
- [x] Build 13's upload email (19 Dec) named only ITMS-90683 (1.11): no "missing privacy
      manifest" or "missing API declaration" issue (ITMS-91053 / 91061).
- [x] Tests: `test/new_ui/ios_launch_checklist_test.dart` checks the manifest's contents and
      that the Xcode project copies it into the app.
- [ ] On the Mac: Product → Archive, then in Organizer right-click the archive → Generate
      Privacy Report, and check it lists the app's manifest plus each SDK's, OpenSSL's
      included. If an upload email names an API, add its reason here.
- [ ] When a plugin is added or updated, check whether it ships a manifest; if not, declare
      its required-reason APIs here.

Found: there was no privacy manifest in `ios/Runner/`.

### 1.4 "Privacy Policy" on sign-in must open the real policy (Guideline 5.1.1(i))
- [x] The app links to `https://studio-3.co/privacy` (19 Dec, `b9d10ec`): the policy page this
      repo serves (`app/public/privacy.html`, below). studio-3.co is the only site used; no
      links to any other domain. `studio-3.co` redirects to `www.studio-3.co/privacy`, which
      answers 200 with the full policy.
- [x] One shared opener, `lib/utils/privacy_policy.dart` (`kPrivacyPolicyUrl`,
      `openPrivacyPolicy`): opens the policy in the browser, or shows "Could not open the
      browser." Settings → Privacy now uses it too.
- [x] Sign-up agreement (`AuthTermsCheckbox` in `lib/widgets/auth_ui.dart`): "Privacy Policy"
      opened the in-app Terms; it now opens the policy. Terms of Service still opens the
      in-app Terms, and tapping either link doesn't tick the box.
- [x] Legal line (`AuthLegalLine`, same file): "Privacy Policy" was plain text; now a link.
      Not on any screen today, fixed so it's right if it comes back.
- [x] Guest sign-in prompt (`lib/utils/require_login.dart`): "Privacy Policy" was plain text;
      now a link. The sheet stays open behind the browser.
- [x] Tests: `test/new_ui/privacy_policy_link_test.dart` (6: the URL and that this repo serves
      the page, each link, Terms unchanged, the box untouched, the no-browser message).
- [x] On an iPhone (TestFlight): tap each "Privacy Policy" and check Safari shows the policy
      (TestFlight pass done, 19 Dec). Tap one again on build 14: the link moved to studio-3.co.

**Copy on studio-3.co (17 Nov, the user's ask).** studio-3.co is this repo's web app (`app/`,
on Vercel: the live page and assets match `app/dist`).
- [x] `app/public/privacy.html`: the full policy (785 words), "Effective: July 2026", contact
      `privacy@studio-3.co`. Plain HTML, no JavaScript, light and dark, the site's logo and font.
- [x] `/privacy` rewrite to `/privacy.html` above the catch-all in `app/vercel.json` and
      `app/vercel.static.json` (the one copied into builds).
- [x] The page and the rewrite also added to the committed builds `app/dist/` and
      `app/.dist/` (not rebuilt, so nothing else on the site changes).
- [x] Deployed: `https://www.studio-3.co/privacy` shows the policy (checked 19 Dec;
      `studio-3.co/privacy` redirects there).
- [x] The app points at it: `kPrivacyPolicyUrl` in `lib/utils/privacy_policy.dart` (19 Dec).
- [ ] The privacy link in App Store Connect: `https://studio-3.co/privacy`.
- [ ] When the policy changes, change `app/public/privacy.html` and its copies in `app/dist`
      and `app/.dist`.
- Careful: the repo clean-up (1.9) removes `app/dist` from git. If Vercel deploys the
  committed `app/dist` (or `.dist`), that breaks the site. Switch Vercel to build from
  `app/` first.

The policy domain is studio**s**three.com; studiothree.com (no second "s") is a different
business.

### 1.5 iPhone and iPad (decided 17 Nov)
- [x] Decision: the app ships for iPhone **and iPad** (the user's call, 17 Nov). It was
      briefly switched to iPhone only the same day, then put back.
- [x] `TARGETED_DEVICE_FAMILY = "1,2"` in `ios/Runner.xcodeproj/project.pbxproj` (all three
      project configurations, which the Runner target inherits).
- [x] `UISupportedInterfaceOrientations~ipad` in `ios/Runner/Info.plist` keeps all four
      orientations, which iPad multitasking needs.
- [x] Tests: `test/new_ui/ios_launch_checklist_test.dart` checks both.
- [x] The QR share sheet opens on iPad (anchor fix, 1.1).
- [x] **iPad layout** (done 17 Nov, the least-work route): on a window wider than 600 pt
      the app keeps to a centred 600 pt column, margins in the page colour
      (`lib/widgets/wide_screen_column.dart`, wrapped around the Navigator in `lib/main.dart`,
      so pages, sheets, dialogs and toasts all sit in it). Inside it the screen size reads
      600 wide, and side safe-area insets inside the margins are dropped. Phones, and iPad
      windows 600 or narrower (Slide Over, narrow Split View), are untouched. The app's
      portrait lock is ignored by iPadOS for multitasking apps, so landscape iPad shows the
      same column, 1024 tall.
  - [x] Tests: `test/new_ui/wide_screen_column_test.dart` (10: phones and narrow windows
        untouched, iPad portrait and landscape column, insets, sheets inside it, margin
        colour in both themes).
  - [x] Every acceptance screen (`acceptance_19_1_test.dart`, 19 boards) now also runs at
        320 × 1024 (iPad Slide Over, narrower than any phone) and 600 × 1024 (the column in
        iPad landscape): nothing overflows or throws (38 runs pass).
  - [ ] Later, if wanted: real iPad layouts (wider grids, side panels). Needs design.
- [ ] Check every screen on an iPad (or the iPad simulator in Xcode): portrait, landscape,
      Split View and Slide Over. The automatic checks cover the 19 acceptance boards only.
      Look for anything that reads the device size directly instead of the layout, and for
      full-screen media (Reels, the image viewer, the code scanner) inside the column. Add
      the venue map (Apple Maps, new since 17 Nov).
- [ ] Check the camera flows (the piece code scanner, the event ticket scanner) on an iPad.
- [ ] iPad screenshots for the listing (4.1).

### 1.6 Review notes for Apple's reviewer (Guideline 2.1)
- [x] Written fresh in `docs/new-ui/APP_REVIEW_NOTES.md` (18 Nov). The old
      `docs/APP_REVIEW_NOTES.md` the source doc names isn't in this repo. Every statement
      was checked in the app and the live server's code; the file lists the source of each.
  - [x] No "hold" line. Auctions: "Your card is checked and saved at your first bid. Nothing
        is charged unless you win." True to the server (auctions v2: a card check at the first
        bid, only the winner charged at close).
  - [x] Sections on event tickets, Apple Wallet, door check-in and shipping, plus payments
        (why not in-app purchase), user content and safety, account deletion, permissions,
        contact.
  - [x] Payments are live; checkout without a real charge: try every step up to the card
        sheet, or buy a $1 test piece that the seller cancels within 24 hours (full refund).
        Ticket test: a $1 refundable ticket the reviewer refunds from the ticket page.
  - [x] Updated 19 Dec: guests can "Look around first" (1.13), the camera only scans, location
        only while open, notifications. 3,163 characters, under App Store Connect's 4,000.
- [ ] Before submitting: set up the `artist` account's content, the $1 test piece and the $1
      refundable test event, fill in `@[TEST SELLER]`, and remove or keep the Wallet sentence
      (section 1 of the notes file). **Checked live 19 Dec: `artist` has 0 pieces and selling
      is not switched on, so the notes' "a piece for sale, a running auction, an upcoming
      event" is not true yet.**
- [ ] Paste the notes into App Store Connect → App Review Information, with the `artist`
      login (password from the password manager, never in the repo) and a contact person.

### 1.7 Build number
- [x] Raised for each upload: build 6 (18 Nov) … build 13 (`35db474`, uploaded 19 Dec).
      iOS reads it as `CFBundleVersion` / `CFBundleShortVersionString`
      (`$(FLUTTER_BUILD_NUMBER)` / `$(FLUTTER_BUILD_NAME)` in `Info.plist`); Android as
      `versionCode` / `versionName`.
- [x] `pubspec.yaml` now `1.0.0+14` (19 Dec, PR #29): build 13 is in App
      Store Connect, so the fixed binary needs 14.
- [x] Test: `test/new_ui/ios_launch_checklist_test.dart` checks `Info.plist` takes both from
      pubspec and that the build number is at least 14.
- [ ] On the Mac, before Product → Archive: `flutter pub get`, `flutter build ios
      --config-only`, then `cd ios && pod install`, so `ios/Flutter/Generated.xcconfig` says
      `FLUTTER_BUILD_NUMBER=14`.
- [ ] If Google Play already has a build 14 or higher, raise it past the highest there. Each
      upload needs a new, higher number; the version name (1.0.0) can stay until release.

### 1.8 iPhone notifications
- [x] `GoogleService-Info.plist` in `ios/Runner`, bundle id `com.studio3.discover`, in the
      Runner target's Resources (`7421523`, 21 Nov).
- [x] Push Notifications: `aps-environment` in `ios/Runner/Runner.entitlements` (Xcode signs
      it as production for TestFlight and App Store builds).
- [x] Background Modes → Remote notifications: `UIBackgroundModes` = `remote-notification`
      in `Info.plist`.
- [x] Firebase starts at launch (`lib/main.dart`, an 8-second startup step); the push token
      is sent with the account (`device_service.dart`); taps open the right page
      (`push_router_service.dart`).
- [ ] The APNs `.p8` key is uploaded in Firebase (client, 2.3), then on a real iPhone send a
      test notification from Firebase, and one from the app (a message).

### 1.9 Clean the repo (before anyone clones it for the build)
Found tracked in git (checked again 19 Dec, unchanged): `app/.chrome-pd` 479 files (a browser
profile, which may hold saved passwords), `app/dist` 24, `app/.dist` 24, `ios/build` 296,
`android/build` 1.
- [ ] The owner of the browser profile changes the passwords saved in it.
- [ ] Back up the repo, then `git filter-repo --path app/.chrome-pd --invert-paths` and
      force-push (pick a time nobody is pushing).
- [ ] `git rm -r --cached ios/build android/build`, add `/android/build/` to `.gitignore`
      (`/ios/build/` and `app/.chrome-pd/` are already there), commit and push. Remove
      `app/dist` and `app/.dist` only after Vercel builds from `app/` (see 1.4).
- [ ] Everyone clones the repo again.

### 1.10 Microphone text (check only)
- [x] Closed 19 Dec: no `NSMicrophoneUsageDescription`, no audio or video recording in `lib/`
      (videos come from the library), and build 13's upload email didn't ask for it. Add it
      only if a later upload email does.

### 1.11 "Always" location text: ITMS-90683 on build 13 (19 Dec)
- [x] Apple's email for build 13: "Missing purpose string in Info.plist … should contain a
      NSLocationAlwaysAndWhenInUseUsageDescription key". Cause: `geolocator_apple` calls
      `requestAlwaysAuthorization`, but only when the When In Use text is missing; the app has
      that text, so it never asks for Always. Apple's scan flags the call anyway.
- [x] Added `NSLocationAlwaysAndWhenInUseUsageDescription`: "Studio3 uses your location only
      while you are using the app, to fill in shipping addresses and show nearby sellers. It
      never uses your location in the background." (PR #29). The plugin's opt-out
      flag (`BYPASS_PERMISSION_LOCATION_ALWAYS`) can't be set for Swift Package Manager
      builds, so the text is the fix.
- [x] Test fails without it.
- [ ] Upload build 14 and check the email no longer lists ITMS-90683.

### 1.12 Permission texts say what the app really does (Guideline 5.1.1)
- [x] The camera text said "take a photo to post", but the app only scans with the camera
      (piece codes at events, tickets at the door); every photo comes from the library. Now:
      "Studio3 uses the camera to scan the code beside a piece at an event, and for hosts, to
      scan guests' tickets at the door." (19 Dec, PR #29)
- [x] Location (when in use): nearby sellers on Explore, filling in an address, "Use my
      current city" when tagging a post or an event. The text covers these.

### 1.13 Browse without an account (Guideline 5.1.1(v))
- [x] Done in `35db474` (19 Dec): "Look around first" on sign-in; guests browse the feed,
      Explore, pieces, profiles and events; buying, bidding, tickets, following and messages
      ask to log in (`lib/utils/require_login.dart`, 15 places). Tests:
      `flow_guest_login_test.dart`, `phase13_account_test.dart`.
- [x] On TestFlight: as a guest, open each tab and a piece, a profile and an event; tap Buy,
      Bid, Follow and Get tickets and check each asks to log in (TestFlight pass, 19 Dec).

### 1.14 Guideline audit, 19 Dec (`docs/new-ui/APP_STORE_GUIDELINES_AUDIT.md`)
Every guideline checked against the app, backend and live server (Apple's text of 16 Oct 2026).
New pending items:
- [ ] Filter objectionable text before it is posted (Guideline 1.2: "must include"). Nothing
      is filtered today. (Fix: `fix_before_publish_ios.md` A7.)
- [ ] Decide the minimum age, ask it at sign-up, make the Terms (13+ today) and the privacy
      policy ("adult users") agree, and answer the age rating to match (1.2.1(a), 2.3.6). (A8)
- [ ] Issuer contact details on the back of Wallet passes (1.5), before Wallet goes on. (B6)
- [ ] Server: set `APP_STORE_URL` and `PLAY_STORE_URL`; share pages show placeholders. (B7)
- [x] Passing: chat has Report and Block; reports reach admins; no third-party AI (5.1.2(i));
      no hidden features (2.5.19); nothing digital sold (3.1.1); no other platforms' branding
      on iOS (2.3.10); push optional with an opt-out for the digest (4.5.4); HTTPS only.

## 2. What the client must provide (client)

These block review or the features listed. Steps for each are in the source doc.

### 2.1 Before the first upload
- [x] Accept Apple's latest agreement (done 17 Nov).
- [x] Privacy policy live at `https://studio-3.co/privacy` (served from this repo).
- [x] Support page (Guideline 1.5: a working support link is required): built 19 Dec
      (`37bd71c`), `app/public/support.html` served at `https://studio-3.co/support`, with
      `support@studio-3.co`, `privacy@studio-3.co`, common questions in the app's own words,
      and links to the policy and account deletion. Before it, `/support` showed the web
      app's home screen.
- [ ] Deploy studio-3.co (Vercel), check `https://studio-3.co/support` shows the page, then put
      it in App Store Connect as the Support URL.

### 2.2 Real content for the reviewer (Guideline 2.1, completeness)
An empty app is a common rejection. **Checked live 19 Dec**: the Explore and For You feeds
have 2 posts (at most 1 for sale); Events has 1 upcoming event (free, "this is Us", which looks
like a test); the `artist` account has 0 pieces, 0 followers, and selling is not switched on.
- [ ] 10 to 20 real pieces listed for sale by real artists.
- [ ] In the `artist` review account: one piece for sale, one running auction, one upcoming
      event with tickets.
- [ ] One order in that account (bought from a second account).
- [ ] As a new visitor (now possible without an account, 1.13), the home feed, Explore and
      Events don't look empty.

### 2.3 Files and keys that switch features on
- [ ] iPhone notifications: APNs `.p8` key uploaded to Firebase, Push ticked on the app ID.
      (`GoogleService-Info.plist` arrived and is in the app, 1.8.)
- [ ] Apple Wallet: Pass Type ID `pass.co.studio-3.ticket`, `pass.p12` and its password, Team ID.
      Until then the "Add to Apple Wallet" button is hidden (`event_wallet_button.dart`).
- [x] Website link file in the repo: `REPLACE_WITH_TEAM_ID` replaced with `5XVXDNBNKN` in
      `app/public`, `app/dist` and `app/.dist`, and every Vercel config serves it as
      `application/json` (19 Dec, PR #29; tests check both).
- [x] Deployed (19 Dec): `www.studio-3.co/.well-known/apple-app-site-association` answers 200,
      `application/json`, with `5XVXDNBNKN.com.studio3.discover`.
- [ ] Make `studio-3.co/.well-known/apple-app-site-association` answer 200
      itself: today the bare domain redirects (308) to www, and Apple doesn't follow
      redirects for this file, so `applinks:studio-3.co` doesn't open the app. (Vercel →
      Domains: serve `studio-3.co` directly, not as a redirect.) `api.studio-3.co`'s file is
      right already.

## 3. Already in line with the guidelines (checked)

- [x] Account deletion inside the app (5.1.1(v)): `lib/screens/delete_account_page.dart`.
- [x] Report and block people and posts (1.2, user content): `report_reason_sheet.dart`,
      `blocked_users_page.dart`.
- [x] Art and tickets paid through Stripe, not in-app purchase (3.1.3(e) and 3.1.5: physical
      goods and real-world events).
- [x] No Google, Facebook or other third-party sign-in, so Sign in with Apple isn't required
      (4.8).
- [x] Apple Pay is off unless `STRIPE_MERCHANT_IDENTIFIER` is set in `.env` (it isn't). If it
      is turned on, add the Apple Pay capability with that merchant id first.
- [x] Permission texts present: camera, photo library (read and add), location while using
      the app (plus the Always text, 1.11), calendars.
- [x] Guests can browse without an account (5.1.1(v), 1.13).
- [x] The app builds for release on Flutter 3.50; all automatic tests pass.
- [x] The app uses the live server and live payments; the `artist` review login works (17 Nov;
      not re-tried 19 Dec, its password is only in the password manager).

## 4. App Store Connect listing (Guidelines 2.3 and 5.1.2)

### 4.1 Listing
- [ ] App name, subtitle, description, keywords.
- [ ] Screenshots from a 6.9-inch iPhone (1320 × 2868).
- [ ] Screenshots from a 13-inch iPad (2064 × 2752), since the app supports iPad (1.5).
- [ ] Support URL `https://studio-3.co/support` (2.1) and privacy policy URL
      `https://studio-3.co/privacy`. Only studio-3.co links.
- [ ] Age rating: the questionnaire changed (required since 31 Jan 2026): ratings are 4+, 9+,
      13+, 16+, 18+; 17+ no longer exists. Answer it to match the minimum age (1.14).
- [ ] Price Free; United States only (shipping and payouts are US only).
- [ ] Copyright: Third Place Studios LLC.

### 4.2 App Privacy answers
- [ ] Collected: name, email, phone, address, photos and videos, messages, purchases,
      location (only while using the app), payment info through Stripe.
- [ ] Also answer **User ID** and **Other User Content** (captions, comments). The source doc
      leaves these out, but the app collects them and the privacy manifest (1.3) declares
      them.
- [ ] Also answer **Device ID** (the push token, 1.3, added 19 Dec).
- [ ] Location: answer **Precise Location**; the app sends exact coordinates.
- [ ] Every type: linked to the user, not used for tracking, purpose App Functionality. Must
      match the privacy manifest (1.3).

## 5. Test the uploaded build on a real iPhone and iPad (TestFlight)

**Done (19 Dec, reported by the team):** TestFlight pass on a real iPhone and iPad.
- [x] Sign up, log in, log out, reset the password.
- [x] Look around as a guest, then log in from a prompt (1.13).
- [x] Browse the feed and open pieces.
- [x] Buy a piece; check the shipping price and order tracking.
- [x] Place a first bid (card and shipping address).
- [x] Buy an event ticket, open its QR code, refund it.
- [x] Host an event: ticket types, publish, scan a ticket, reschedule.
- [x] Accept an invite and approve a piece request.
- [x] Share a QR code and tap Save Image (1.1).
- [x] Tap "Don't allow" on each permission once; the app still works.
- [x] Delete a throwaway account.
- [ ] Receive a notification and tap it (1.8): only works once the APNs key is in Firebase
      (2.3). Check again then.
- [ ] On build 14, a quick look: a "Privacy Policy" link opens studio-3.co, and the location
      and camera prompts show the new texts.

## 6. Order

1. Now: ~~merge `fix/ios-launch`~~ (merged 19 Dec, PR #29: 1.11, 1.12, build 14, the Device
   ID declaration, the website link file). The client adds content to the live app and the `artist` account
   (2.2). Merge and deploy the studio-3.co links and support page (2.1).
2. Build and upload build 14: Xcode → Product → Archive → Validate → Distribute to App Store
   Connect. Check the upload email (1.11).
3. ~~TestFlight pass (5)~~ (done 19 Dec); a quick look at build 14.
4. Listing and privacy answers (4), then Submit for Review with the review notes and login.
5. Repo clean-up (1.9), Wallet and the studio-3.co link domain can follow; notifications need
   only the APNs key (2.3).
