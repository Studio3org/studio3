# Studio 3: notifications and push, device test plan

Written 30 Nov 2026, after the push fixes of that day. What the automated tests cover, and the
checks that need a real phone (an iPhone needs a Mac to install a build).

## What changed on 30 Nov (app)

- A push that arrives **while the app is open** now shows. Before, nothing did: Android never
  shows a push itself in the foreground, and iOS needs
  `setForegroundNotificationPresentationOptions`. Now iOS shows its system banner, Android an
  in-app banner with **View** (`PushRouterService.showForeground`).
- **iPhone registers on the first launch.** Registration now waits for Firebase's own
  permission step and for Apple's (APNs) token, up to 5 seconds; before, it could ask too early
  and register nothing until the next launch.
- Debug builds print `Studio3 FCM token: …` to the console, for the Firebase console test.

Server gaps found the same day (sound on iPhone, Android channel, dead tokens) are
BACKEND_CHANGES **B39**. Until B39 ships, an iPhone push arrives **silently** (banner, no
sound).

## Automated (run on every change)

| What | Test |
| --- | --- |
| Where every push type opens (piece, order as buyer or seller, profile, event, chat, Activity, auction results, shipping quote) | `test/app_destination_test.dart` |
| A push with the app open: title and text, View opens it; none without somewhere to go; nothing for a data-only push | `test/new_ui/push_foreground_test.dart` |
| The in-app notification list, its rows, settings and messages | `test/new_ui/notif_activity_test.dart`, `notif_menu_settings_test.dart`, `notif_messages_test.dart`, `flow_inbox_test.dart` |
| iOS push setup: background mode `remote-notification`, push entitlement | `ios/Runner/Info.plist`, `Runner.entitlements` (checked 30 Nov) |

## Before testing on a phone

- [ ] Firebase console → Project settings → Cloud Messaging: the APNs key (.p8) is uploaded
      (iPhone only; without it no iPhone push arrives at all).
- [ ] The phone is signed in to a test account. Two accounts are needed for the "real" checks
      (one does something, the other gets the push).
- [ ] Run a debug build (`flutter run`) and copy the `Studio3 FCM token: …` line.

## Each phone: Android, then iPhone

For each, send a push in each of the three states below. Two ways to send one:
**(a)** Firebase console → Messaging → New campaign → Notification → "Send test message" →
paste the token (add custom data under "Additional options", e.g. `type` = `follow`,
`targetType` = `user`, `targetId` = any, `actorUsername` = a real handle);
**(b)** the real thing: from the second account, follow / like / comment / message the first.

| # | Check | Android | iPhone |
| --- | --- | --- | --- |
| 1 | First launch after sign-in asks to allow notifications (Android 13+, iPhone) | [ ] | [ ] |
| 2 | After allowing, the server has the device: `POST /api/user/me/devices` 200 in the debug console | [ ] | [ ] |
| 3 | **App closed** (swiped away): the push shows; tapping it opens the right screen | [ ] | [ ] |
| 4 | **App in the background**: the push shows; tapping it opens the right screen | [ ] | [ ] |
| 5 | **App open**: Android shows the in-app banner with View; iPhone shows the system banner; View / tapping opens it; nothing jumps on its own | [ ] | [ ] |
| 6 | Sound: plays on Android; on iPhone only after B39 | [ ] | [ ] (B39) |
| 7 | Each type opens the right place: follow → their profile; like/comment → the piece or Scene; sale → the order as seller; outbid / auction won → the result; message → the conversation; daily summary → Activity | [ ] | [ ] |
| 8 | The Activity list (Inbox) shows the same notification, and the inbox dot on Home appears | [ ] | [ ] |
| 9 | Settings → Notifications: turning a type off stops its push (the row still appears in Activity) | [ ] | [ ] |
| 10 | Log out: no more pushes to this phone; log back in: they come again | [ ] | [ ] |
| 11 | Deny the permission (fresh install): the app works; no push, Activity still fills | [ ] | [ ] |
| 12 | Reinstall: the new token registers (step 2 again), the old one gets nothing | [ ] | [ ] |

Note on iPhone builds: `Runner.entitlements` says `aps-environment` = `development`. A debug
build from Xcode uses Apple's sandbox push servers; TestFlight and App Store builds are signed
for production automatically. Firebase sends to both with the one .p8 key.
