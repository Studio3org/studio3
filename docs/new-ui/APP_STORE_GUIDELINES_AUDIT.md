# Studio 3 iOS: App Store Review Guidelines audit

Every guideline that applies to this app, checked one by one against the app (`main`,
`5763b04`, build `1.0.0+14`), the backend (`Studio3_backend` `main`), the live server and the
live sites, on 19 Dec 2026. The guideline text is Apple's current version, **last updated
16 Oct 2026** (https://developer.apple.com/app-store/review/guidelines/).

What the app is, for the rules: a US-only marketplace and social app for artists. People post
photos and videos, comment, chat one to one and follow. Physical art is sold at a fixed price
or by auction, and tickets to in-person events, all through Stripe. Guests can browse; account
deletion, report and block are in the app; push notifications, location for nearby sellers,
Apple Wallet tickets.

**Pending** means something must still be done. The fix for each is in
`docs/new-ui/fix_before_publish_ios.md` (the item number is given) and the launch checklist.

## Summary of what's pending

| Guideline | What's missing | Risk | Owner | Fix item |
| --- | --- | --- | --- | --- |
| 1.2 | **No filter for objectionable text** in posts, comments, chat, bios, titles | High: a named "must include" | Us (backend + app) | A7 |
| 1.2.1(a), 2.3.6, 5.1.4 | **Minimum age isn't decided or asked**: Terms say 13+, the privacy policy says "intended for adult users" (events 21+); no age question at sign-up; the age rating questionnaire changed (17+ no longer exists) | Medium–high | Client decides, us builds | A8 |
| 2.1, 4.2 | App looks empty; review account has no content | High | Client | A1, A2 |
| 1.5 | Support page built at `studio-3.co/support`; merge, deploy and enter it in App Store Connect | Low once deployed | Us | A3 |
| 1.5 | Wallet passes have no issuer contact details on the back | Low now (Wallet is off), must be done before switching it on | Us (backend) | B6 |
| 2.1, 2.3, 5.1.2 | Build 14 not uploaded; listing, screenshots, App Privacy answers not done | High | Us + client | A4, A5 |
| (launch, not a rule) | Live share pages link to `apps.apple.com/app/id0000000000` and Play `com.example.studio3` | None for review; broken "Get the app" at launch | Server config | B7 |

Everything else below passes.

## 1. Safety

| Guideline | Rule (short) | Status | Evidence |
| --- | --- | --- | --- |
| 1.1 | No objectionable content (defamatory, violent, sexual, etc.) | Pass, depends on moderation | Art may include nudity; covered by reports and the age decision (A8) |
| 1.2 | UGC apps must have: a **filter** for objectionable material, a way to **report** and timely responses, **block**, published **contact** info | **Pending: filter** | Report: pieces, posts, comments, profiles (`content_actions_sheet.dart`) and chat ("Report… a message or this person", `showConversationMenu`). Reports push to every admin (`reports/report_controller.py` `notify_admins`). Block everywhere, including chat. Contact: Settings → Help emails `support@studio-3.co`. **Filter: none.** The only list is reserved usernames (`src/shared/username/blocklist.py`: "admin", "support"…); captions, comments, messages, bios and titles are not checked. |
| 1.2 | No random or anonymous chat, no "hot-or-not" | Pass | Chat is one to one between named accounts |
| 1.2.1(a) | Creator apps: a way to identify content above the app's age rating, and an age restriction based on verified or declared age | **Pending (A8)** | No age question at sign-up; no mature-content flag on pieces |
| 1.4 | Physical harm | N/A | |
| 1.5 | App and Support URL give an easy way to contact you | **Built, deploy left (A3)** | `studio-3.co/support` page added (`37bd71c`); Help in the app works |
| 1.5 | Wallet passes include valid contact information from the issuer | **Pending before Wallet goes on (B6)** | `src/modules/wallet/apple_pass.py` back fields: ticket number, name, address, entry rule; no contact |
| 1.6 | Data security | Pass | HTTPS only (`api_config.dart` `https://api.studio-3.co`); no ATS exceptions in `Info.plist` |
| 1.7 | Reporting criminal activity | N/A | |

## 2. Performance

| Guideline | Rule (short) | Status | Evidence |
| --- | --- | --- | --- |
| 2.1(a) | Complete app, demo account, back end on, no placeholder content | **Pending (A1, A2)** | Live: 2 posts, 1 test event; `artist` has 0 pieces. No "coming soon" or placeholder text found in `lib/` |
| 2.1(b) | In-app purchases complete and visible | N/A | No in-app purchase |
| 2.2 | No betas or demos in the store | Pass | |
| 2.3.1(a) | New features described specifically in Notes for Review | Pass | `APP_REVIEW_NOTES.md` (updated 19 Dec) |
| 2.3.6 | Answer the age rating questions honestly | **Pending (A5, A8)** | New questionnaire (since 31 Jan 2026): ratings are 4+, 9+, 13+, 16+, 18+ |
| 2.3.7–2.3.8 | Name, subtitle, icons, screenshots accurate; metadata for all audiences | Pending (A5) | Listing not filled in |
| 2.3.10 | No other platforms' names or imagery in the app | Pass | Google Wallet badge and link only on Android (`event_wallet_button.dart` `showsFor`); "GPay" label in `collect_checkout.dart` is never shown |
| 2.3.14 (new) | Creative assets fit the app and all audiences | Pending (A5) | Applies to screenshots and previews |
| 2.4.1 | iPad: runs on iPad if it claims to | Pass | 600 pt column; 38 iPad-size acceptance runs pass; TestFlight on iPad done 19 Dec |
| 2.5.1 | Public APIs only | Pass | Flutter plugins; `PKAddPassButton` is public |
| 2.5.2 | No downloaded code | Pass | No code push |
| 2.5.4 | Background modes only for their purpose | Pass | Only `remote-notification` |
| 2.5.14 | Consent before recording | N/A | No recording |
| 2.5.19 (new) | No hidden, dormant or undocumented features | Pass | Only `kDebugMode` code in `main.dart`, compiled out of release; no secret gestures or debug menus |

## 3. Business

| Guideline | Rule (short) | Status | Evidence |
| --- | --- | --- | --- |
| 3.1.1 | Digital content and features through in-app purchase | Pass | Nothing digital is sold: no subscriptions, boosts, tips or premium features in `lib/` |
| 3.1.3(e) | Physical goods and services used outside the app must not use in-app purchase | Pass | Art and in-person event tickets through Stripe |
| 3.1.5 | Cryptocurrency | N/A | |
| 3.2.1(iv) | Wallet passes for tickets | Pass | Ticket passes; Apple's own Add to Wallet button |

## 4. Design

| Guideline | Rule (short) | Status | Evidence |
| --- | --- | --- | --- |
| 4.1 | No copycats | Pass | |
| 4.2 | Minimum functionality, more than a website | Pass in the app; **content pending (A1)** | Native features (camera scanning, Wallet, maps, chat, notifications) |
| 4.3 | Spam | Pass | One app |
| 4.5.4 | Push not required; no marketing without opt-in and an opt-out | Pass | Asked after sign-in (`main.dart` `_startPush`), app works without it; pushes are messages, bids, sales, orders, tickets, and a daily saves-and-follows digest that can be turned off (`dailyDigestEnabled`, Settings) |
| 4.8 | Third-party login needs an equivalent option | N/A | Email and code only |

## 5. Legal

| Guideline | Rule (short) | Status | Evidence |
| --- | --- | --- | --- |
| 5.1.1(i) | Privacy policy in App Store Connect and in the app; says how to revoke consent and request deletion | Pass (in the app); App Store Connect field pending (A5) | Links in sign-up, guest prompt, Settings; the policy covers deletion and rights requests (`privacy@studio-3.co`) |
| 5.1.1(ii) | Consent, purpose strings, a way to withdraw | Pass | All texts accurate after PR #29; permissions can be changed in Settings |
| 5.1.1(iii) | Minimise data; prefer the system picker to full Photos access | Pass, low risk | Posting uses `photo_manager` (needs library access for the in-app grid) and works with Limited access; other pickers use `image_picker` |
| 5.1.1(iv) | Alternatives when permission is refused | Pass | Addresses can be typed; nearby sellers shows a "location off" state; photos can be chosen after allowing |
| 5.1.1(v) | Use without login where possible; account deletion in the app | Pass | "Look around first" (`35db474`); Settings → Delete account |
| 5.1.2(i) | Disclose and get permission for sharing personal data, **including with third-party AI**; don't require push or location | Pass | No AI services in the backend (no OpenAI, Anthropic, Gemini, Bedrock…); data goes only to processors (Stripe, shipping, Firebase) as the policy says |
| 5.1.4 | Kids | **Pending (A8)** | Terms allow 13+, policy says adults |
| 5.1.5 | Location only when relevant, with consent | Pass | When in use only; Always text explains it is never used in the background |
| 5.2 | Intellectual property | Pass | Icons: Iconoir (MIT, licence included) |
| 5.3 | Contests, sweepstakes, gambling | N/A | No contests; auctions of physical art aren't gambling |
| 5.6 | Developer code of conduct | Pass | |

## Upload requirements (App Store Connect, not the guidelines text)

| Requirement | Status |
| --- | --- |
| Purpose strings Apple's scan expects (ITMS-90683) | Fixed in build 14; check the upload email (A4) |
| Privacy manifest and required-reason APIs (ITMS-91053/91061) | Pass on build 13 |
| Export compliance | `ITSAppUsesNonExemptEncryption` = NO |
| Age rating questionnaire (new since 31 Jan 2026) | Pending (A5, A8) |
