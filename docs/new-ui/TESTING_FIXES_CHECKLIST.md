# Studio 3: app testing fixes checklist

The 32 fixes from "Studio 3 Discover: App testing fixes checklist" (the shared doc), checked
against this repo on 1 Dec 2026. Each item has what the code does today, the steps to fix it,
the backend part (if any), and the tests to add or change.

How to use it:

- Work in priority order. Tick a step when it is built and its test passes; tick the item's
  **Device** box only once it is checked on both an iPhone and an Android phone (the doc's rule).
- **Backend** steps go into `BACKEND_CHANGES.md` as new B entries (the backend repo is not
  edited here unless the entry is named). Payment and shipping backend work stays on hold.
- Any difference from the design canvas goes in plan 0.3.
- Paths are under `lib/` unless they start with `test/`, `ios/`, `android/` or `backend:`
  (`D:\Studio3_backend\src`). Line numbers are approximate.

## Decisions needed first

All seven decided on 2 Dec 2026. The items below are updated to match.

- [x] **#2 Photo access, when access was refused before.** The picker shows an empty grid with
      one line, "Allow photo access in Settings", as a link that opens the app's page in the
      phone's Settings. No popup.
- [x] **#7 Free events: 2 or 4 per person.** As the ticketing spec ("Studio 3 Events and
      Ticketing: How It Works", Tickets and Buying tickets): a free ticket is a ticket type priced
      0 with its own optional max per order, and "orders with only free tickets skip payment:
      Reserve creates the tickets right away". The server already does both: it enforces
      `max_per_order` (`ticketing_service._priced`), and `place_order` issues a free order at
      once with no payment. **No backend change**; app only.
- [x] **#15 Several answers to "What brings you".** Artist wins: if Artist is among the
      answers, the profile is an artist profile; otherwise collector, then enthusiast. All
      answers are kept (for ranking, e.g. #21).
- [x] **#25 Which "pinned banner"?** Both: the "UPCOMING SHOW" card on profiles and the
      "Pinned banner" section of Edit profile. The server fields stay for now.
- [x] **#29 Map provider.** Apple Maps on iPhone (no key), Google Maps on Android (API key
      needed, restricted to the app's package and signing keys, with billing on Google Cloud).
- [x] **#30 "Doors" time.** As the ticketing spec: an event has a start and an end with its time
      zone, and no doors time. The ticket shows the start time with the zone ("8:00 PM CST"),
      labelled Starts. **No backend change.** Log in plan 0.3 if the `EvTicket` board says Doors.
- [x] **#32 Icon swap scope.** Its own release, after items 1–31 have shipped.

---

## Priority 1: broken or blocking

### 1. Paste the whole sign-in code (Sign in)
Today: the input is a hidden 0×0 `TextField` under the six boxes (`widgets/auth_ui.dart`
`StudioOtpSlots` ~1088, field ~1178–1194), with a tap catcher over the boxes. There is no
paste menu and nothing to paste into; iOS's code suggestion over a hidden field is unreliable.
The formatter would already fill all six boxes once text arrives.
- [x] Give the field a real size laid over the six boxes (transparent text and cursor), so
      long-press shows Paste and the keyboard's code suggestion fills it. (2 Dec: the field
      fills the row, 56 high; no cursor, selection colour or magnifier shows.)
- [x] Paste of a code with spaces or a dash ("123 456", "123-456") keeps the digits only.
- [x] Same widget on sign up, log in and change email (`change_email_page.dart:151`): all three
      use `StudioOtpSlots`, so one change covers them.
- [x] Tests: paste "123456" (Android and iPhone menus), "123 456", "123-456" and "Your code is
      123456." fill all six boxes; the typed code stays invisible in the field
      (`test/new_ui/sign_in_test.dart`, group "pasting the sign-in code"). The other sign-in,
      sign-up and account tests still pass.
- [ ] Device: paste from email, and the iPhone keyboard suggestion. iPhone [ ] Android [ ]

### 2. Photo access when posting (Posting)
Today: `services/permission_service.dart` asks through permission_handler; Scenes ask for photos
**and** videos and pass only if both are granted (`requestMixedGalleryAccess` ~40). Our own
popups: `_PermissionFallback` in `widgets/post_gallery/post_gallery_picker.dart` (~345) and
`widgets/permission_denied_sheet.dart` (from `post_page.dart:288`, `scene_post_page.dart:170`,
`onboarding_page.dart:149`, `scene_set_cover_page.dart:96`, `utils/profile_photo_upload.dart:24`,
`host_flyer_page.dart:139`).
Likely cause of "asks again": `ios/Podfile` sets none of permission_handler's
`PERMISSION_*` switches, and without `PERMISSION_PHOTOS=1` the plugin never reports Photos as
granted on iPhone. "Back to Home" is probably iOS restarting the app after access is changed in
Settings (where our sheet sends people); nothing in the app goes Home.
- [x] `ios/Podfile` `post_install`: `PERMISSION_NOTIFICATIONS=1` in
      `GCC_PREPROCESSOR_DEFINITIONS` (2 Dec). Notifications are the only permission still asked
      through permission_handler; photos moved to photo_manager (next step), the camera is
      mobile_scanner's, location is geolocator's. **Run `pod install` on the Mac** before the
      next iPhone build.
- [x] Check the phone's status first; ask only when not yet decided. Count "Limited" (iPhone
      "Selected photos", Android 14 "Select photos") as granted. (2 Dec: the grid now uses
      photo_manager's own `getPermissionState` / `requestPermissionExtend` in
      `services/photo_library_service.dart`. permission_handler had no photos permission on
      Android 12 and older, so the grid could never open there. iPhone asks only while
      undecided; Android can't tell "never asked" from "refused once", so it asks and Android
      decides whether its prompt shows.)
- [x] Scenes: one request for photos and videos; on iPhone, Photos covers both.
- [x] Remove `_PermissionFallback` and the "Photo access needed" sheet
      (`widgets/permission_denied_sheet.dart` deleted); only the system prompt remains. The
      system pickers (profile photo and cover in sign up and Edit profile, Scene cover) no
      longer ask for access at all: they need none (iPhone PHPicker, Android document picker).
- [x] Refused before (decision #2): the picker shows an empty grid with one line, "Allow photo
      access in Settings", a link to the app's Settings page. Also shown if the library can't
      answer, rather than a spinner. Logged in plan 0.3.
- [x] After access is given, reload the picker in place; the person stays on the screen
      (checked on resume, never asks).
- [x] If iOS restarts the app after a Settings change, reopen on the tab they were on and keep
      the post draft: the Settings link notes the post type and tab (`AppStateStore
      .noteReturnToPost`), and the next launch within 15 minutes jumps to that tab and opens
      posting (`MainShell._resumePosting`). Nothing is picked yet when access is refused, so
      the post type is the whole draft. From Edit piece's Add photos the note also names the
      piece, and the launch reopens that piece's edit, not a new post (5 Dec audit: it opened
      New piece; `tabs_load_on_visit_test.dart`, `photo_access_test.dart`).
- [x] Tests: granted → no prompt and no popup; not decided → system prompt once; Limited counts
      as granted; refused → Settings line, no prompt, link opens Settings; Android asks and
      lets the system decide; back from Settings fills the grid; the library failing shows the
      line (`test/new_ui/photo_access_test.dart`, photo_manager's channel mocked). Launch
      reopens posting on the noted tab (`tabs_load_on_visit_test.dart`).
- [ ] Device, pieces and Scenes: first ask, already granted, Limited. iPhone [ ] Android [ ]

### 3. Only 1 of several photos shows on the piece (Posting)
Today: upload and server are fine: every photo is sent (`services/post_publish_service.dart`
~171–186) and returned as `images` (backend: `pieces_dao.piece_to_dict`). The bug is the piece
page: `widgets/piece_detail/detail_hero_image.dart` uses the carousel only when there is **no**
`heroImageUrl`, and `models/feed_preview_item.dart` ~374 always sets it, so `galleryImageUrls`
is never shown. The choice is also made once in `initState`.
- [x] Use the carousel whenever there is more than one image (first = the cover), in the order
      posted. (2 Dec: the server always returns the cover as `images[0]`, matching `mediaUrl`.)
- [x] Rebuild it when the full piece arrives after the first paint (`didUpdateWidget`); it
      stays on the photo it was showing. Both piece pages (`piece_detail_page.dart`,
      `available_piece_detail_page.dart`) swap in the full piece, so this covers Home,
      profile and Saved.
- [x] Tests: a piece with 3 images shows "1 of 3" and swipes to all 3 in order; one photo has
      no dots; the full piece arriving later pages in its photos; the piece page itself shows
      "1 of 3" (`test/new_ui/piece_gallery_test.dart`). The existing upload test
      (`post_flow_e2e_test.dart` ~338) stays. All 19 piece-page test files pass. The
      `BuyPieceFull_page` and `PieceNotForSale_page` goldens fail by ~32% before and after
      this change (already broken; left alone).
- [ ] Device: post 3 photos, open the piece from Home, profile and Saved. iPhone [ ] Android [ ]

### 4. Review details shows everything (Posting)
Today: the review (`screens/post_create_page.dart` `_buildReview` ~665 →
`widgets/create_flow/post_review_step.dart`) shows Selling, Price, You receive, auction rows,
Size, Weight, Framing, Location, Medium, Series. Missing: Description, Style, Materials and
tools, Related Scenes, Year, Edition, Signed, Handling notes, Provenance, Made with AI tools,
Packed size, Packing, Item type, shipping materials; Medium shows one even when several are
picked.
- [x] Add every missing field that was filled in; leave out empty ones (no "Not set" rows).
      (2 Dec: `PostReviewRows` in `widgets/create_flow/post_review_step.dart` builds Details and,
      for a sale, a new Shipping card. Long text and lists sit under their label.)
- [x] Medium lists all picked. (It already joined them, "Oil, Acrylic"; now tested.)
- [x] Each row opens its step to edit: rows never opened anything; each card's Edit goes back
      to its step, and the Shipping card's Edit to details. Left as is.
- [x] Log in plan 0.3 if the canvas review board shows fewer rows. (It does: logged.)
- [x] Tests: fill every field, the review shows each value; empty fields leave no row; not for
      sale has no weight, framing or Shipping; long text wraps under its label
      (`post_details_test.dart`, "review shows every field filled in" and group "review rows").
      All posting tests pass. The `PostDetailsProgress`, `PostReview`, `PostSuccess` and
      `ScenePhotoPosted` goldens fail by the same pixels before and after (already broken).
- [ ] Device: for sale, auction and not for sale. iPhone [ ] Android [ ]

### 5. Photos load slowly, scrolling stops (Browsing)
Today: feeds already use `CachedNetworkImage` with `memCacheWidth`. Causes found:
- every post photo is uploaded as a full-size lossless PNG (`post_publish_service.dart`
  ~278, `utils/post_image_renderer.dart` ~139), and the server keeps only the original (no
  small versions);
- nothing loads the next posts' images ahead;
- "scrolling stops": one failed "load more" sets `appendFailed` (`screens/home_feed_page.dart`
  ~198) and `_canLoadMore` (~418) then stays false until pull-to-refresh; a background refresh
  (`_mergeBackgroundPage` ~209) replaces the list with page 1, so a scrolled list can shrink or
  jump.
- [x] Upload JPEG (quality ~85, long edge ≤ 2048) instead of PNG; keep the 3:4 crop as is.
      (2 Dec: `PostImageRenderer` encodes JPEG 85 off the UI thread; the long edge was already
      1920. Pieces, Scenes and event flyers. A see-through photo comes out white.)
- [x] Backend: make small versions on upload (e.g. 480 and 1080 wide) and return them with each
      image; the feed and grids use the small one, the piece page the full one. Written up as
      **B40** in `BACKEND_CHANGES.md` (uploads go straight to S3, so it is an S3 event or a
      worker). Backend built 4 Dec (committed `fdb7208`): the job worker makes 480 and 1080
      JPEGs, returned as `imageSizes` next to `data`. App (5 Dec): `services/image_sizes.dart`
      keeps the map from every response and from the phone's cache; Home, Explore, profile
      grids, series, seller pieces, order rows and every avatar draw the smallest copy at least
      as wide as they decode (within 10 %), the next posts are fetched ahead as that copy, the
      piece page keeps the original. Tests: `image_sizes_test.dart` (10).
- [x] Until then: `memCacheWidth` sized to the tile on every grid. Home, Explore, Saved and the
      profile masonry grid already had it; added to the profile collection grid, seller pieces,
      the series shelf and the series page (new `widgets/sized_network_image.dart`).
- [x] Prefetch the images of the next 6 posts on Home (`FeedImagePrefetch` in
      `utils/feed_paging.dart`), at the card's decode width so the cached image is the one drawn.
- [x] A failed "load more" shows "Couldn't load more" with Try again under the list, and the
      next scroll the person starts asks once more; it never retries in a loop on its own.
      Home (All and Available) and Explore.
- [x] A background refresh (and coming back online) adds new posts on top and refreshes the
      loaded ones in place, without dropping what is loaded below (`mergeFreshFirstPage`).
      Pull-to-refresh at the top still starts over.
- [x] Same check for Explore, Reels and profile grids. Explore: Try again, the merge, and a
      failed refresh no longer empties the grid. Reels: retried on the next swipe already; a
      background refresh now only refreshes the loaded videos in place (never reorders the one
      playing), and a failed refresh keeps them. Profile grids load whole lists (no paging).
- [x] Tests: a failed page shows Try again, doesn't loop, and the next scroll or Try again
      loads it; a fresh first page after scrolling keeps every page and the scroll position;
      the next 6 photos are fetched at the card's width, once each; the merge rule
      (`home_feed_flow_test.dart`). Explore: Try again and the next scroll; a failed refresh
      keeps the grid (`flow_discover_test.dart`). The upload is a JPEG
      (`post_flow_e2e_test.dart`).
- [ ] Device: scroll 100+ posts on mobile data. iPhone [ ] Android [ ]

### 6. Hosted events show, as "My events" (Events)
Today: hosted events are not on the Events tab itself, only a link row inside "Your events"
(`screens/event_page.dart` `_yourEvents` ~261), hidden when empty; a failed request is
swallowed (`screens/my_events_page.dart` ~70), so the row vanishes. Label "Events you host" at
`my_events_page.dart` ~214 and title ~356. Server `scope=hosting` looks right (drafts
included; co-hosted events are not).
- [x] Rename to **"My events"** (row, page title, comments). (3 Dec: the row on Your events
      and the list's title; Your events itself keeps its name.)
- [x] Show the person's hosted events on the Events tab (upcoming first, drafts marked), and
      check the canvas for where they belong. The canvas has no place for them; decided 2 Dec:
      a **My events** sideways row of flyers above Featured, only for someone with an event
      coming up or a draft. Upcoming soonest first, then drafts (the card's line says
      "Draft"), no bookmark; See all opens the whole list (past and cancelled too). The range,
      place and search leave it alone. Kept on the phone, so it paints at once next time
      instead of pushing Featured down. Plan 0.3.
- [x] A failed request shows an error with Try again, not nothing. Events tab: "Your events
      didn't load." with Try again under My events. Your events: the My events row stays with
      "Didn't load", and opening it asks again (its own Try again if that fails too).
- [x] Ask whether co-hosted events count. Yes (2 Dec). Written up as **B41** in
      `BACKEND_CHANGES.md` (`scope=hosting` adds accepted co-hosts, with `viewerCanEdit`);
      backend built 4 Dec (committed `fdb7208`).
      The app part is done: "Co-host · …" on the card, and no Delete for a co-host (the spec:
      co-hosts edit and scan; deleting and cancelling stay the host's).
- [x] Tests: `ev_my_tickets_test.dart` for "My events" and a co-hosted event (no ···);
      `ev_tab_test.dart` "My events" group: above Featured in order, no bookmark, the range
      leaves it alone, See all, a failed then good request through Try again, no row for a
      guest or with nothing coming up; `event_flow_e2e_test.dart`: a failed hosting request
      on Your events shows "Didn't load" and My events loads it, and the Events tab's Try again
      brings the draft in.
- [ ] Device: host account with a draft, a published and a past event. iPhone [ ] Android [ ]

### 7. Ticket limit per person (Events)
Today: free RSVP shows a fixed "One per person" (`screens/host/host_event_page.dart` ~845) and
its editor has no limit. Paid ticket types have a free-text "Max per order"
(`host_ticket_page.dart` ~327 → `perOrderLimit`), which the server already stores
(`TicketType.max_per_order`, 1–50, empty = no limit).
- [x] Ticket type editor: choices **1, 2, 4, No limit** (chips) in place of the text field;
      saved as `perOrderLimit` (null for No limit). (3 Dec: `HostPerOrderChips` in
      `widgets/host/host_widgets.dart`, under a "Max per order" label with one grey line. A
      limit saved before as another number, say 6, keeps a chip of its own.)
- [x] The row on the event's ticket list shows the chosen limit, not "One per person". The free
      card says "One per person" (1), "Up to 4 per order" or "No limit per order"; a type card
      "One per order" or "Up to 4 per order"; Review shows the free one's line too.
- [x] Free events (decision #7, as the spec): the host's free (RSVP) editor gets the same 1, 2,
      4, No limit choice, saved as `perOrderLimit` on the event's free ticket type (price 0),
      created if the event has none. "One per person" shows only when the limit is 1.
      1 stays the plain RSVP (no ticket type, as before); 2, 4 or No limit saves one free
      General Admission type with that limit and the cap as its quantity. An event with that
      one type opens as Free (RSVP), and going back to 1 takes the type off (tickets already
      issued stay valid). No backend change.
- [x] Guest side: a limit of 1 keeps the one-tap Reserve; above 1, Choose tickets shows − and +
      up to the limit and Reserve places a free order (`POST` order, total 0: tickets come back
      at once, no payment screen). Already built with B22; now tested for this case.
- [x] Checkout never lets a buyer pick more than the limit (check `ev_choose_tickets`): + stops
      at the limit (or the places left, if fewer), and the server answers 409 past it.
- [x] Tests: each choice saves the right value; the summary text; a free event with limit 4
      reserves 3 with no payment step (`ticketing_phase3_test.dart` "max per order" group, 5
      tests; `host_test.dart` checks "One per person").
- [ ] Device. iPhone [ ] Android [ ]

### 8. Full event location (Events)
Today: the host's Location row shows the venue name only, on one line with "…"
(`host_event_page.dart` ~567 → `widgets/host/host_widgets.dart` ~217). The event page shows
the address only (`screens/event_detail_page.dart` ~738), the venue name only in the header.
The host's review card already wraps.
- [x] Event page Location: venue name, then the full address, wrapping (no maxLines). (3 Dec:
      the name 15/500, the address 15 Graphite under it. A place search's address starts with
      the venue's name, so `addressAfterVenue` in `models/studio_event.dart` takes it off the
      front rather than say it twice. The section shows with a venue alone, too.)
- [x] Host Location row and publish page: venue name and address, wrapping onto a second line.
      `HostNavRow` takes a grey `detail` line and `wrap`; only Location uses them, the other rows
      keep to one line. Review says "venue, address" once (it repeated the name). Your event is
      live (`HostLive`): Where shows the venue with the address under it (it was the venue
      only).
- [x] Tests: a long venue and address are shown in full, no ellipsis (`ev_detail_test.dart`:
      `addressAfterVenue` and the Location block; `host_test.dart` "a long venue and address"
      group: the Location row, Review, Your event is live).
- [ ] Device, with a long address at the largest text size. iPhone [ ] Android [ ]

### 9. Cover photo reverts in sign up (Sign in)
Today: the server saves every cover to the same file name (backend:
`shared/storage/s3_paths.py` ~37–45), so the second upload returns the same URL and the cached
image keeps the first photo. `utils/profile_photo_upload.dart` ~46 clears only the plain image
cache, so Edit profile likely has the same bug (and the profile photo too).
- [x] After each upload, add `?v=<time>` to the returned URL (the server accepts it) and clear
      the cached image for the old URL. (4 Dec: `uploadPickedPhoto` in
      `utils/profile_photo_upload.dart`; the replaced URL leaves the memory and disk caches.)
- [x] Show the picked file at once while it uploads: the file with a dim layer and the bubble
      loader over it (`widgets/picked_photo.dart`), no full-screen loader; Finish / Save wait
      for it; a failed upload goes back to the photo before and says why.
- [x] Same for profile photo and cover, in sign up and Edit profile (and the Change button on
      the enlarged profile photo).
- [x] Backend: a new file name per upload, **B42** (built 4 Dec, committed `2b1b297`): `avatar-<id>` /
      `banner-<id>`, and the one replaced is deleted once the profile saves the new one (not
      the old fixed `banner.jpg`, which old events may show).
- [x] Tests: two picks in a row show the second (upload mocked), in sign up and Edit profile;
      the loader while it uploads and Finish waiting; a failed upload going back; the fresh URL
      (`profile_photo_upload_test.dart`, 5). Backend: `tests/unit/test_media_keys.py` (pass
      here), `tests/api/test_profile_media_b42.py` (3, needs the test database).
- [x] Follow-up (4 Dec): the profile was slow to show an edit. A save dropped the cached
      profile, so after Edit profile closed the profile showed the old one until another
      `GET /api/user/me` came back, and sign up's photos never reached the cache at all. Now
      `UserService._keepAsMe` caches the profile a save sends back (`updateMe`,
      `changeUsername`, `setOnboardingPhotos`; as sent, nothing carried over), and an uploaded
      photo goes into the photo cache from the file, so it shows without a download.
      Tests: `profile_refresh_test.dart` (2).
- [ ] Device. iPhone [ ] Android [ ]

### 10. Swipe back from a piece page (Browsing)
Today: pieces open with `SlideUpPageRoute` (`utils/slide_up_page_route.dart`, via
`utils/explore_detail_route.dart` ~24), a vertical slide with no back swipe. Also used by
`profile_masonry_grid.dart` ~417, `auction_flow.dart` ~170, `my_sales_page.dart` ~125,
`shipping_quote_ready.dart` ~43.
- [x] Open the piece page with the normal page route (slide from the right, edge swipe back on
      iPhone; system back on Android). (4 Dec: `PiecePageRoute` in `utils/piece_page_route.dart`,
      the app's usual page route; `SlideUpPageRoute` is gone.)
- [x] Same for the other places that use it: Explore and Home (`explore_detail_route.dart`),
      profile grids, auction results, My sales, the shipping quote link. The canvas shows no
      slide-up for any of them (logged in 0.3).
- [x] Tests: `flow_discover_test.dart` expects `PiecePageRoute`; `piece_page_test.dart` (iPhone):
      the piece comes in from the right, a swipe across the photos still changes photo, and an
      edge swipe that starts over the photos goes back to Home.
- [ ] Device: swipe back from a piece opened from Home, Explore, a profile. iPhone [ ] Android [ ]

### 11. "Done" on the keyboard (Posting)
Today: no posting field sets a keyboard action (`widgets/create_flow/listing_details_form.dart`:
Year ~462, Edition ~477, Weight ~253, dimensions ~601). Number keyboards on iPhone have no
return key, so the "Continue" seen is most likely the page's own button riding on top of the
keyboard (`listing_details_form.dart` ~352).
- [x] Every posting text field: keyboard action **Done**, which only closes the keyboard. (4 Dec:
      `StudioUnderlineField` sets Done on every one-line field that sets nothing else; fields
      that set Next keep it. The dimension cells too.)
- [x] Number fields on iPhone: a small "Done" bar above the keyboard
      (`widgets/studio/studio_keyboard_done.dart`). Multi-line fields get it too, since their
      return key adds a line; iPhone only (Android keyboards have their own key).
- [x] The page's Continue stays under the content, not lifted above the keyboard, while typing:
      `PostBottomAction` steps aside while the keyboard is up and is back once it closes (the
      canvas, `HandoffSizes`, asks only that content scrolls clear of the button and keyboard).
- [x] Same check for Scene caption, sign up, Edit profile, host event fields: all are
      `StudioUnderlineField`s (so covered), except the Scene caption and the sign-in code,
      which get the Done bar directly.
- [x] Tests: submitting Year closes the keyboard and stays on the step; on iPhone the Done bar
      sits on the keyboard for Year and Handling notes (not Edition), closes it, and Continue
      is back after (`post_details_test.dart`, 2).
- [ ] Device: every field in Additional details. iPhone [ ] Android [ ]

## Priority 2: flow changes

### 12. No auto-advance on the code screen (Sign in)
Today: the sixth digit submits at once (`widgets/auth_ui.dart` ~642 → `email_code_page.dart`
~166, `signup_page.dart` ~439). The button says "Verify" and is already grey until six digits.
- [x] Remove the submit on the sixth digit (typed or pasted); the button submits. (4 Dec:
      `AuthOtpInput` and `AuthCodeStepBody` have no `onCompleted` now.)
- [x] Button label **Continue**, on sign up and the emailed log-in / reset code. The canvas
      (`SignIn2Code`) shows no button and its note says "submit on the sixth digit": logged in
      0.3.
- [x] Hint text: now "Check your inbox and spam folder. On iPhone the code can fill in
      straight from Mail."
- [x] Tests: six digits do not submit, Continue does, the hint (`flow_sign_in_b30_test.dart`:
      `_typeCode` taps Continue); `flow_sign_up_test.dart` taps Continue after a wrong and a
      right code.
- [ ] Device. iPhone [ ] Android [ ]

### 13. "Create your account" title for a new email (Sign in)
Today: always "Enter your code" (`auth_ui.dart` ~1271). The app already knows: the email check
(`login_page.dart` ~53, `POST /api/auth/email/check`) sends a new email to `SignUpPage`, an
existing one to log in.
- [x] Title parameter on `AuthCodeStepBody`: "Create your account" from `SignUpPage`, "Enter
      your code" from `EmailCodePage` (the default). (4 Dec)
- [x] Tests: both titles: "Enter your code" for a known email's code
      (`flow_sign_in_b30_test.dart`); "Create your account" for a new email
      (`flow_sign_in_b30_test.dart`, `flow_sign_up_test.dart`, `phase13_account_test.dart`,
      `sign_in_test.dart`).
- [ ] Device. iPhone [ ] Android [ ]

### 14. Remove the taste profile step (Sign in)
Today: step 1 of `screens/onboarding/onboarding_page.dart` (`_buildPreferencesStep` ~244,
`_ChipSection` ~398, `_themeOptions` ~49, the step-1 branch of `_next` ~81, step numbering);
`UserService.setOnboardingPreferences` (~253). **The server refuses to finish onboarding
without it** (backend: `modules/user/user_controller.py` ~326).
- [x] Backend (new B entry): `onboarding/complete` no longer requires `taste_preferences`.
      Keep the field (the feed and profile use it). **B43**, built 4 Dec (committed `7b0cbf7`). Until
      it is deployed the app gets past it: when finishing is refused
      for the taste, it saves an empty one and finishes (`UserService.completeOnboarding`).
- [x] Remove the step, its widgets and `setOnboardingPreferences`; renumber the steps (0 what
      brings you, 1 photos). (4 Dec)
- [x] Keep `PostMediumOptions` / `PostStyleOptions` (posting uses them).
- [x] "Skip for now" on the role step: the server requires a role, so Skip saves the neutral
      one (`enthusiast`, Exploring and events) with no answers, and finishing works. Kept, as
      the canvas allows it (`NoteSignIn4Intention`).
- [x] Tests: `flow_sign_up_test.dart` (no taste step), `sign_in_test.dart` (photo step is now
      1), `fixtures/component_boards.dart`; `onboarding_answers_test.dart`: Skip, and Finish
      on a server with and without B43.
- [ ] Device: a new account finishes sign up. iPhone [ ] Android [ ]

### 15. "What brings you to Studio 3?" with several answers (Sign in)
Today: one `_role` (`onboarding_page.dart` `_buildRoleStep` ~220), sent as
`PATCH /api/user/me/role {role}`; the server stores one string (artist, collector, enthusiast).
- [x] Backend (new B entry): a list field (e.g. `roles`), the endpoint accepts a list; `role`
      stays as the main one (decision #15: artist if picked, else collector, else enthusiast),
      set by the server from the list, for older apps. **B44**, built 4 Dec (committed `7b0cbf7`;
      migration 063). The app sends `{role: <main>, roles: [...]}`; a server without it keeps
      the main one.
- [x] App: options toggle; each shows selected; Continue enabled with at least one. (4 Dec:
      `StudioSelectRow(exclusive: false)`, so a screen reader doesn't call it one-of.)
- [x] Readers of `role` (`profile_page.dart` ~221 and ~747, `auth_session.dart` ~111,
      `models/auth_user.dart`) keep using the main role; the list is for ranking. (Unchanged:
      the app stores only the main role.)
- [x] Tests: pick two, both sent, Artist + Collector gives an artist role
      (`flow_sign_up_test.dart`); Continue grey with none and answers toggling on their own
      (`sign_in_test.dart`); a dropped answer not sent, the main-role rule
      (`onboarding_answers_test.dart`).
- [ ] Device. iPhone [ ] Android [ ]

### 16. Resend after 30 seconds (Sign in)
Today: 120 s in both places (`email_code_page.dart:43`, `signup_page.dart:92`); the countdown
text already exists. The server allows a resend after 30 s (3 a minute).
- [x] Both constants to 30 (4 Dec). The server allows 3 sends a minute
      (`otp_service.RESEND_MAX`, `RESEND_WINDOW`), so a send every 30 s stays under it.
- [x] Tests: `flow_sign_up_test.dart`: the countdown starts at 0:30 and Resend code shows once
      it runs out. (`sign_in_test.dart` ~304 checks a code step with no countdown running: no
      change.)
- [ ] Device. iPhone [ ] Android [ ]

### 17. Edit a piece with the full posting flow (Posting)
Today: Edit opens `EditPiecePage` (`screens/edit_piece_page.dart`), a single form, from
`piece_detail_page.dart` ~130, `available_piece_detail_page.dart` ~477, `drafts_page.dart` ~69.
The posting flow (`PostCreatePage`) takes only local photos, no existing piece. The server's
`PATCH /api/pieces/:id` already accepts images.
- [x] `PostCreatePage` edit mode (4 Dec): takes a piece, fills every step (photos, details
      incl. size, weight, year, edition, signed, notes, framing, shipping; availability;
      location, mediums, style, materials, series), last button **"Save changes"**
      ("Publish" for a draft: saves, then goes live). Saved by
      `PostPublishService.saveEdits` → `PieceService.update` (`PATCH /api/pieces/:id`);
      the series move is `removePiece` + `addPiece`/`create`. New screen
      `screens/edit_piece_flow.dart` (`EditPieceFlow`) hosts the steps.
- [x] Cover step takes the piece's photos (fetched to files through the image cache; an
      untouched one keeps its URL, a new or reframed one is uploaded), plus new ones from the
      gallery up to 4; reorder, and remove (a badge on each thumbnail, edit only).
- [x] `EditPiecePage` removed; piece page, available piece page and Drafts open the flow.
- [x] Removed `post_edit_legacy_page.dart`, `post_image_editor_page.dart` and
      `piece_scene_style_editor.dart` (only the legacy page used it); nothing else referred
      to them.
- [x] Payment-related rows stay as they were: Edit offers Fixed price or Not for sale (as
      the old form), sale terms are sent only when changed, a running auction's terms can't
      be changed (its availability step is skipped). The PATCH already takes `images` (the
      kept URLs pass its own-account check); it ignored `aiDisclosed`, fixed in **B45**.
- [x] Tests: `edit_piece_flow_test.dart` (8): the PATCH body (no status, sale terms only
      when changed, emptied fields cleared, auction terms kept), dimensions parsing, the flow
      (remove a photo, change the title, Save changes saves and closes; a draft ends on
      Publish; Back asks before discarding). The `EditPiecePage` tests in
      `convelio_phase8_test.dart` and `post_no_board_test.dart` are gone.
- Not carried over from the old form (plan 0.3): setting Hidden or Draft, and alt text.
- [ ] Device: edit for sale, not for sale, a draft. iPhone [ ] Android [ ]

### 18. Published screen preview (Posting)
Today: `widgets/create_flow/post_result_views.dart` (`_FeedPreview` ~247): a fixed 300 high box
with a cover fit, so the 3:4 photo is cut; only the cover is passed; the dots are fixed.
- [x] Every photo passed (`PostPublishedView.photos`); 3:4 frame (`AspectRatio(3/4)`), each
      shown whole (`BoxFit.contain`; a framed piece photo fills it exactly) (4 Dec).
- [x] Swipe between photos (`PageView`); the dots follow.
- [x] Same in "list for sale later" (`ListDonePage`: every image URL).
- [x] Tests: `post_details_test.dart` "published preview: every photo…": 3 photos → swipe to
      the third, dot 3 active, dot 1 dim; photo box is 3:4.
- [ ] Device. iPhone [ ] Android [ ]

### 19. Series from the profile, not Settings (Profiles)
Today: Settings → Series (`profile_settings_page.dart` ~265 → `/manage-series` →
`manage_series_page.dart`). The Pieces tab shelf (`profile/widgets/profile_series_grid.dart`
`ProfileSeriesShelf` ~257) shows "Series" + See all only when series exist (visitors too).
See all (`profile/profile_all_series_page.dart`) is a 2-column grid, with no "+ New series". New
series today asks name and description only (`create_flow/series_picker_sheet.dart`
`SeriesNewSheet`). The server's create already takes `pieceIds`.
- [x] Removed Series from Settings, the `/manage-series` route and `manage_series_page.dart`
      (4 Dec). `series_editor_page.dart` stays (Edit on the series page).
- [x] Own profile, no series: "Series" heading with **+ New series** on the right, nothing
      under it (`ProfileSeriesShelf.onNewSeries`).
- [x] Own profile, has series: **See all** on the right, series in a row that scrolls sideways
      (as before).
- [x] See all: **+ New series** row at the top (own only), then the 2-column grid, which takes
      the new series.
- [x] New series (`screens/profile/new_series_page.dart`): your pieces as a 3:4 grid, tapped
      in order (numbered), Next · N, then the `SeriesNew` sheet (name, optional
      description); `SeriesService.create(pieceIds:)`. A piece already in a series shows
      "In [series]" and the sheet says it moves.
- [x] Backend **B45** (4 Dec, committed `b326e57`): create checks every piece before saving (no
      empty series left on a bad id), keeps the order, and moves a piece from its old series
      (it used to skip it silently); the profile's pieces list says which series each is in.
- [x] Visitors: the shelf only with at least one series; never + New series.
- [x] "Add to series" in posting untouched (`post_series_test.dart` passes).
- [x] Measured against `ProfileOwn`'s Series row (17/500 heading, 14/500 Graphite link, 44
      target). `ProfileOwnSeries` isn't in `docs/new-ui/reference`, so not compared; logged in
      plan 0.3.
- [x] Tests: `profile_series_new_test.dart` (7): no series, has series, visitor, text scale
      1.4; See all own / visitor; New series picks three pieces (one already in a series) and
      sends them in order.
      `settings_test.dart`: Settings has no Series.
- [ ] Device. iPhone [ ] Android [ ]

### 20. The phone's own share screen (Browsing)
Today: two custom sheets: `widgets/piece_detail/piece_share_sheet.dart` (pieces, Scenes,
posting results, order confirmation) and `widgets/share/share_sheet.dart` (event, QR codes,
host page, series). Profile, Saved, Reels and the host live page already call the system share
directly; copy them.
- [x] Every Share (piece, profile, event, Scene, series, QR codes, host live page) goes
      through `utils/system_share.dart`: `SharePlus.instance.share` with the item's link and an
      iPad anchor (the button just tapped, else the widget, never a zero rect); a failure is a
      toast. Copy link stays in the piece's More sheet. The host live page had no anchor (no
      share screen on iPad at all); fixed. Reels' Share too (5 Dec audit: it called the share
      screen itself, anchored at the screen's corner when the button had no size;
      `flow_reels_test.dart` checks the anchor).
- [x] Links: a Scene's Share sent a piece link built from the Scene's id (opened nothing); now
      `/share/post/<id>`. Profile: `/share/profile/<username>` (was the website, not hosted).
- [x] Backend **B46** (4 Dec, committed `111923f`): share pages show only what a signed-out person
      may see (no draft or hidden pieces, nothing from a private account); a profile page; the
      iPhone app-link file lists Scene and profile links.
- [x] Remove both custom sheets once nothing calls them (`piece_share_sheet.dart`,
      `share/share_sheet.dart` deleted).
- [x] Tests: `system_share_test.dart` (7: each kind's link, the anchor, no zero rect, a failure,
      "is listed"); `host_test.dart` Share event anchored; `profile_own_test.dart` profile link;
      the sheet tests left `phase10_restored_test.dart` and `piece_no_board_test.dart`.
- [ ] Device, iPad too. iPhone [ ] Android [ ]

### 21. Events tab opens on a Home feed (Events)
Today: the tab starts on Today (`screens/event_page.dart` ~66) and moves on to This week or
This month when Today is empty. The server's browse lists upcoming events by date only. A
ranking exists for the home-feed event card (backend: `modules/events/event_discovery.py`
`rank_feed_events`: followed host, then within 80 km, then soonest).
- [x] Backend **B47** (4 Dec, committed `111923f`): `home` on `/api/events/browse` and
      `?scope=home`, ranked by followed artists (host, lineup or work on the bill), saved
      mediums (sign-up and saved pieces), "What brings you" (collectors: auctions, markets,
      pop-ups, work for sale; artists: exhibitions, walks, studio visits, workshops, talks),
      then within 80 km; no history: by day, then distance, then time. Shares `distance_km` and
      `NEAR_KM` with `rank_feed_events` (left as is for the feed card). `?lat=&lng=`, else the
      account's location; blocked hosts left out.
- [x] App: the tab opens on **Home**, which takes All's place (same reach: everything coming
      up); Today, This week and This month stay, as on the canvas. On Home the list is "For
      you" in the server's order and the stand-in Featured is the best fit (the team's pick
      still wins); the other ranges stay by date. The phone's last known position goes along
      only when location is already allowed (`utils/known_position.dart`; never a prompt).
      Screen readers hear "Home, events for you", not a second "Home" beside the tab bar.
- [x] Keep the 30 Nov no-flash behaviour (kept view per filter, now `home`;
      `events_tab_stable_test.dart` passes).
- [x] Tests: `ev_tab_test.dart`: opens on Home, not Today, no All; Home group (5: best fit
      Featured and For you in server order, other ranges by date, an older server without
      `home`, the team's pick stays, `home` and `lat`/`lng` parsing).
- [ ] Device: a new account and an account that follows hosts. iPhone [ ] Android [ ]
- [x] 5 Dec event audit (not committed), checked against the live server's events too:
      - Near me: an event's town came from the address text, which for an OpenStreetMap
        address is a ZIP code or a region ("İç Anadolu Bölgesi" for Sivas on the live
        server), so events never showed under a place. Now the place search's own town is
        sent and kept (**B52**).
      - Featured: the white "Featured" had no shade over the flyer's top, so it was lost on a
        light photo and on the grey while it loads; it now has the event page's (Ink 35 %).
      - Get tickets on a Home feed event card opened Choose tickets from the card, which has
        no ticket types: a paid event offered a free General Admission place (Reserve then
        failed with "This event needs a ticket"), and the bar said Free. The sheet now waits
        for the event; until then the bar says Ticketed, and if the event doesn't load, Get
        tickets asks again.
      - Tests: `ev_tab_test.dart` (the shade), `event_flow_e2e_test.dart` ("Get tickets on a
        feed card…", fails on the old page), `real_location_test.dart`; EvTab golden.

### 22. Crop and adjust photos (Sign in, Edit profile)
Today: profile and cover photos upload as picked (`utils/profile_photo_upload.dart`;
onboarding's own `_uploadPhoto` ~143). No crop package. The posting cover step already has drag
and pinch in a frame (`post_cover_page.dart` ~122–213) and a renderer
(`utils/post_image_renderer.dart`).
- [x] A crop screen after picking (`screens/photo_crop_page.dart`): drag and pinch; the
      profile photo on a square with a round frame (corners dimmed), the cover as wide as the
      profile shows it (390 × 190); thirds over the frame; Cancel and Done; Ink, like the
      posting cover step (`NoteEditProfile`: "same screen style as other image edits").
- [x] Reuses `CropCoverMath` (the cover step's drag and pinch), `PostCropPreview` and
      `PostImageRenderer` (new `maxLongSide`: 1080 for the profile photo, 1920 for the cover);
      uploads the cropped JPEG. A photo that can't be opened says so; a failed crop is a toast.
- [x] One helper, `pickCroppedPhoto` (`utils/profile_photo_upload.dart`), for sign up (the
      form's photo and onboarding's photo and cover), Edit profile (both) and the profile
      photo sheet.
- [x] Backend: nothing to change, checked: the presign takes `image/jpeg` for `profile` and
      `cover`, and the small versions are made from whatever is uploaded (B40, B42).
- [x] Tests: `profile_photo_upload_test.dart` crop group (4): the cover frame's shape and Done
      uploads a JPEG of it after a pinch; the profile photo uploads a 1080 square; Cancel
      uploads nothing and keeps the photo there was; sign up crops before keeping. The upload
      tests pass the picked photo through.
- [ ] Device. iPhone [ ] Android [ ]

## Priority 3: polish and visual updates

### 23. "Invalid code" in red (Sign in)
Today: `widgets/auth_ui.dart` ~1195 draws it in Ink, with no icon. The token exists: `alert`
(#B3261E light, #F2665C dark).
- [x] Text and an alert icon (new `StudioIcons.alert`, a circled !) in `c.alert`, the icon
      beside the first line; read out when it appears. Every code entry shows it (sign in, sign
      up, change email). Other field errors stay in Ink (HandoffRules; plan 0.3).
- [x] Backend **B48** (4 Dec, committed `c1b6be8`): the red words were the server's "Invalid or
      expired OTP."; now "Invalid or expired code." ("Code sent.", "another code" too).
      5 Dec audit (not committed): "OTP verified." and the Redis-down 503 said OTP too; now
      "Code verified." and "Sign-in codes are unavailable for a moment…", and the unit test
      reads every message in the auth routes and the code service.
- [x] Tests: `sign_in_test.dart` (light and dark: red text, red 16 icon beside it (14 + #32's 2), none without
      an error); `flow_sign_in_b30_test.dart` wrong code in the theme's red.
- [ ] Device. iPhone [ ] Android [ ]

### 24. No "Ships from" on pieces not for sale (Browsing)
Today: `widgets/piece_detail/piece_page_sections.dart` ~199 adds it whenever there is a
location; `test/new_ui/piece_not_for_sale_test.dart` ~112 expects it.
- [x] Only for sale or at auction: `FeedPreviewItem.isOnSale` (listed, and live or held for a
      checkout). Not on a piece not for sale, sold, auction won or hidden; Framing and Handling
      stay.
- [x] Backend: no change, checked: `location` (the city the artist chose to show) stays in the
      piece's JSON, since Edit piece fills it in from there, and nothing else reads it as
      "ships from".
- [x] Update that test; add one for for sale. `piece_not_for_sale_test.dart`: no Ships from on
      the page, and the rule for each status (for sale, auction, reserved; not for sale, sold,
      auction won, hidden). `piece_page_test.dart` already checks it on a piece for sale.
- [x] Remove the dead `piece_details_section.dart` / `piece_figma_detail_body.dart` (nothing
      imported them), with the three widgets only they used: `auction_bid_bar.dart`,
      `owner_listing_summary.dart`, `piece_series_card.dart`.
- [ ] Device. iPhone [ ] Android [ ]

### 25. Remove the pinned banner on profiles (Profiles)
- [x] Remove both (decision #25): the "UPCOMING SHOW" card
      (`profile/widgets/profile_upcoming_show.dart` deleted, `ProfileHeader` and the profile
      page no longer take an event) and the "Pinned banner" section of Edit profile (gone,
      with `profile_banner_picker_sheet.dart` and the now unused `labeled_dropdown.dart`). The
      app no longer reads `banner*` or `upcomingEvent` (`UserProfile`) or sends `banner*`
      (`UserService.updateMe`), so a save leaves the server's banner as it is.
- [ ] Backend cleanup of the banner fields: optional, later. Checked: the server still sends
      `banner`, `bannerAutoRule` and `upcomingEvent` on profiles. Kept for now (decision #25),
      because app versions already in the stores show them; drop with a migration once those
      are gone.
- [x] Tests: `flow_profiles_test.dart` (no card in light and dark even when the server sends
      the event), `phase10_account_test.dart` (no Pinned banner, four underline fields),
      `phase13_account_test.dart` (a save sends no `banner*`).
- [ ] Device. iPhone [ ] Android [ ]

### 26. No filters on the Scenes tab (Profiles)
Today: "All" and "Videos" chips (`profile/widgets/profile_tab_content.dart` ~96–130, state
`_sceneFilter` in `profile_page.dart`). The server already returns newest first.
- [x] Remove the chips and the filter state; show all Scenes. `ProfileTabContent` no longer
      takes a filter and `profile_page.dart` has no `_sceneFilter`; the grid gets every Scene
      in the server's order. No board had the chips, so this matches `HandoffProfiles`.
- [x] Backend: no change, checked: `GET /api/users/<username>/posts` (`list_user_posts`) sorts
      by `created_at` newest first, live only (your own drafts too, on your own profile).
- [x] Tests: `acceptance_19_1_test.dart` never checked "Videos", so nothing to update there.
      New in `profile_seller_test.dart` (light and dark): no All, Videos or chip, and every
      Scene, videos and photos, in the order sent.
- [ ] Device. iPhone [ ] Android [ ]

### 27. Album switcher arrow (Posting)
Today: "Recents" is text only (`screens/post_page.dart` `PostPickerHeader` ~373, ~462).
`StudioIcons.chevronDown` exists.
- [x] A small down arrow after the album name; the whole name and arrow open the album list.
      `PostPickerHeader`: `StudioIcons.chevronDown` 18 in Ink (16 + #32's 2), 4 after the name; turns up while
      the list is open (150 ms, at once with reduced motion) and is read out as expanded or
      collapsed. A long album name ellipsizes and keeps the arrow. In New piece / New Scene and
      Edit piece's Add photos. (The Scene draft screen's `PostingBanner` already had one.)
- [x] Backend: none (albums are on the phone).
- [x] Tests: `post_pickers_test.dart` album switcher group (7): size, gap and color in light
      and dark, the name and the arrow both toggle the list, turns up and says expanded, reduced
      motion, a long name, no arrow when the album can't be switched.
- [ ] Device. iPhone [ ] Android [ ]

### 28. Feedback when reordering photos (Posting)
Today: `post_cover_page.dart` ~273: a `ReorderableListView` strip, no haptic, no wiggle.
- [x] Light vibration on pick-up (`HapticFeedback.mediumImpact`), from the strip's
      `onReorderStart`, so only a real pick-up knocks (not a tap, not a lone photo). The picked
      photo also lifts 6 % while held.
- [x] The other photos wiggle gently while dragging (up to 1.5° each way, 280 ms, neighbours
      in opposite step); stop on drop. Off with reduced motion (no wiggle at all; the knock
      stays). Also on Edit piece's photos (the same screen).
- [x] Backend: none.
- [x] Tests: `post_cover_test.dart` reorder feedback group (4): the knock on pick-up, not on a
      tap; the others wiggle within 1.5° in opposite step and keep going, the dragged one
      doesn't, all still after the drop; reduced motion knocks with no wiggle; one photo
      neither.
- [ ] Device. iPhone [ ] Android [ ]

### 29. Live map of the venue (Events)
Today: `EventMapCard` (`widgets/events/event_detail_widgets.dart` ~463) is a drawn plan, no
map. Directions already open Apple Maps or Google Maps. Events have latitude and longitude.
- [x] Decision #29: Apple Maps on iPhone (`apple_maps_flutter` 1.4, no key), Google Maps on
      Android. Android uses `google_maps_flutter_android` and its platform interface rather
      than `google_maps_flutter`, which would also put the Google Maps SDK in the iPhone app.
      The key goes in the manifest through a Gradle placeholder read from
      `android/local.properties` as `MAPS_API_KEY=` (never committed; the line is there,
      empty). Asked 5 Dec: build it all, key to follow; iPhone works now.
- [ ] **Android key:** put it after `MAPS_API_KEY=` in `android/local.properties`, then
      restrict it in Google Cloud to the Maps SDK for Android, package `com.studio3.discover`,
      and the debug and release SHA-1 fingerprints. Until then, Android shows the address
      without a map: the app asks `MainActivity` (`studio3/maps` channel) whether the build has
      a key, so it never draws a blank grey map.
- [x] A small live map with a pin at the venue; the full address under it
      (`widgets/events/event_venue_map.dart`, `EventVenueMap`): 180 tall, radius 14, street
      level (zoom 15), the board's Ink dot over the centre. The map doesn't pan or zoom (it
      would fight the page's scroll). Android draws Google's lite mode (one still image),
      with a quiet dark style in the dark theme; Apple Maps goes dark by itself. The drawn
      `EventMapCard` is gone.
- [x] Tap opens directions (existing `openEventDirections`, to the pin). It reads as a button
      "Map of <venue>", "Opens directions".
- [x] No location: keep the address only. Also with a pin but no map on the phone (Android
      without a key).
- [x] iOS `Info.plist` / Android manifest keys as the package needs; no location permission is
      needed to show a map. iPhone: nothing to add (the user's own location is never shown).
      Android: the `com.google.android.geo.API_KEY` meta-data.
- [x] Backend **B49** (5 Dec, committed `d0378b8`): the server stored any `latitude`/`longitude`
      (a string was a 500; out of range or half a pin was kept). Now both or neither, numbers,
      in range, on create and edit.
- [x] Tests: `ev_detail_test.dart` venue map group (7): the map with a pin in light and dark
      (size, radius, at the pin, dot centred, address under it), a button to directions with
      the map taking no touches, a tap opens directions to the pin, the address alone without
      a pin, the address alone with a pin but no map, a pin with no address; and which phones
      draw it (4): iPhone always, Android only with a key (asked once), no answer is no map,
      elsewhere none.
- [ ] Device. iPhone [ ] Android [ ]

### 30. Ticket as a boarding pass (Events)
Today: `EventTicketCard` (`screens/event_ticket_page.dart` ~368) already has the iridescent
edge, a dashed line (no notches), the QR, type and "Ticket N of M". No logo, no Doors, no age.
- [x] Header stays white; Studio 3 logo top left (mark 22 and wordmark 15); DATE and
      **STARTS** (the start time with its zone, "8:00 PM CST") top right (decision #30, as
      the spec: no doors time). They shrink together rather than wrap on a narrow phone.
- [x] Venue in small capitals above the event name (Mono 10, 0.8 tracking; the name 26/500, up
      to 3 lines). The ticket grows to fit a long name (the pager measures it), so nothing is
      cut off at 375 wide and large text.
- [x] Dashed tear line with notches (20, in the page's ground, so they read as cut out in
      light and dark).
- [x] Ticket type, Age (`ageLimit`: "21+", "18+", "All ages"; left out from an older server),
      Admit "1 of 2".
- [x] QR (150, in a bordered panel) with the ticket number; "Bring your ID" when 21+;
      "Scanned in" and a faded code once used.
- [x] The 2 px iridescent edge drifts slowly (8 s a turn), still with reduced motion.
- [x] Canvas: `EvTicket` ("Events 5: the ticket"); measured against it.
- [x] Backend **B50** (5 Dec, committed `efa0931`): STARTS needs the event's own zone. Events with a
      location store an IANA name, so the app showed every time on the phone's clock with no
      zone (a Dallas 8 PM read 9 PM in New York). The server now sends `timezoneAbbr` and the
      UTC offsets, and every event time in the app (ticket, cards, detail, Your events, Manage)
      reads on the event's clock with its zone.
- [x] Tests: `ev_ticket_test.dart` (fields, 21+ line; boarding pass group: the tear line and
      notches in light and dark, the AGE variants, a long name at 375 and text 1.4, the edge
      drifting and still with reduced motion; the event's clock group, 4), goldens `EvTicket`
      and `EvTicketDark`.
- [ ] Device, with Wallet buttons still working. iPhone [ ] Android [ ]

### 31. Piece QR label download (Events)
Today: `utils/qr_image_share.dart` makes a bare 1024 × 1024 QR. The QR codes list
(`GET /api/events/:id/qr-codes`) has no year, medium or size; the host page's tagged pieces do.
- [x] Label image 600 × 900: white card, thin grey border; logo top left, event name top right;
      artist in small capitals above the title; dashed tear line with half-circle notches;
      Year, Medium, Size; QR; no price. Drawn on a canvas (`utils/qr_label_image.dart`,
      `QrLabelImage`), so it is the same on every phone. A long title stops at 3 lines, a long
      event name at 2, a long medium wraps to 2; a field with nothing to say is left out.
- [x] Used by "Download QR code" on a tagged piece and "Download all", and by "Share code" on
      Codes for the room (`QrImageShare.share` / `shareAll` take labels; the link still goes
      along as text, and the iPad anchor is kept).
- [x] Backend **B51** (5 Dec, committed `efa0931`): year, medium and dimensions on the QR codes list,
      and on each lineup entry, so a saved event's tagged pieces have them too.
- [x] Canvas: `HostQRLabel`; measured against it.
- [x] Tests: `test/qr_image_share_test.dart` (10): the PNG is 600 × 900, ground, border, card
      and the code in Ink where they belong; a long link and the custom scheme encode; long
      text leaves room for the code; what it says, top to bottom; no price; mediums, handle,
      empty fields; sizes with a times sign; from the QR codes list (both size shapes, older
      server); the lineup's facts. `host_test.dart`: both buttons share labels with the facts
      and the event name, no price. The iPad anchor tests (`ios_launch_checklist_test.dart`)
      kept, on labels.
- [ ] Device: save, then print at 4 × 6 in. iPhone [ ] Android [ ]

### 32. Iconoir icons, 2px larger (Whole app)
Today: own SVGs extracted from the boards (`docs/new-ui/ICONS.md`), 157 files under `assets/`,
drawn through `StudioIcon` / `StudioIcons` (62 names), plus 47 direct `SvgPicture` and 51
Material `Icons.*` uses.
- [x] Its own release: items 1–31 are committed; this change is on its own (5 Dec, not
      committed).
- [x] Each `StudioIcons` name maps to the canvas's Iconoir icon (40 glyphs harvested from the
      canvases' `data-iconoir` tags, each identical to Iconoir's file), regular at stroke 1.5.
      Solid only for an active state: saved, liked, selected (`check-circle-solid`) and the
      play glyph on media. The selected tab stays an outline on its pill, as the canvas draws it
      (Iconoir has no solid `home-simple` / `calendar`). No canvas glyph: tickets, Your events
      and the scanner use `qr-code` (as the canvas), auction `hammer`, the photo editor its own
      picks (`ICONS.md`). `SellerIntro`'s payouts row now uses the canvas's `wallet`.
- [x] The SVG files behind `StudioIcons` replaced by Iconoir's own (64 files, licence beside
      them); one set only: the old board icons, `assets/nav`, `assets/piece` and the
      `assets/post` icons deleted, with `NavAssets`, `PostMediaAssets`, three dead widgets and
      four dead create-flow classes. `tool/new_ui/extract_icons.py` retired (it would write the
      old set back).
- [x] Every direct `SvgPicture` icon and all 37 Material `Icons.*` uses moved onto
      `StudioIcon` (create-flow banners, scene editor tools, publish result marks, details
      chevrons, chat, piece page, photo editor, bids…). `SvgPicture` stays only for the brand
      marks and Google's Add to Google Wallet badge.
- [x] Every icon 2px larger: `StudioIcon` defaults to 26, the floating nav 26 (Post "+" 28),
      top-bar icons 24, every sized icon +2 (127 calls). Tap areas stay at least 44 × 44: the
      converted back / close buttons are 44 boxes, the cover-edit pill has `StudioTapArea`
      around its detector. Rows sized by their icon grow 2 (an action row 51 → 53).
- [x] `ICONS.md` rewritten (rules, every name → Iconoir glyph → canvas size and boards, where the
      app differs); plan 0.3 row and tooling row updated. Goldens regenerated (96 changed),
      looked at. Board pixel diffs not re-rendered: the local boards still draw the old icons.
- [x] Tests: `studio_components_test.dart` group "icons" (7): no Material / Cupertino `Icons`
      in `lib/`; `SvgPicture` only in `StudioIcon`, the brand and the Wallet badge; every
      `StudioIcons` file exists and is Iconoir (24 grid, stroke 1.5, outline at the root); every
      file used, licence beside them; solid only for saved / liked / play / selected; 26 by
      default; 44 × 44 taps around a small icon. Size checks updated in six files (2 px
      larger).
- [ ] Device, light and dark. iPhone [ ] Android [ ]

---

## Backend entries to add to BACKEND_CHANGES.md

Write each one up as a new B entry when its item is started.

| Item | Change | Needed for |
| --- | --- | --- |
| 5 | Small versions of every uploaded image: **B40**, built 2026-12-04 (app part built 2026-12-05) | fast feeds |
| 6 | Co-hosted events in `scope=hosting`: **B41**, built 2026-12-04 | My events |
| 9 | A new file name per profile or cover upload: **B42**, built 2026-12-04 | cache safety |
| 14 | `onboarding/complete` no longer requires `taste_preferences`: **B43**, built 2026-12-04 | sign up |
| 15 | A list of "What brings you" answers: **B44**, built 2026-12-04 (migration 063) | ranking |
| 17 | `aiDisclosed` on PATCH, series create: **B45**, built 2026-12-04 | edit, series |
| 20 | Share pages for Scenes and profiles: **B46**, built 2026-12-04 | share links |
| 21 | A ranked `home` section on `/api/events/browse`: **B47**, built 2026-12-04 | Events Home |
| 23 | "code", not "OTP": **B48**, built 2026-12-04 (2 more messages 2026-12-05) | code error |
| 29 | The venue's pin checked: **B49**, built 2026-12-05 | venue map |
| 30 | The event's zone and offsets: **B50**, built 2026-12-05 | STARTS |
| 31 | Year, medium, dimensions in `GET /api/events/:id/qr-codes`: **B51**, built 2026-12-05 | QR label |
| 21 | An event's town from the place search: **B52**, built 2026-12-05 (event audit) | Near me |
