# Studio 3 iOS: fixes needed to avoid rejection

The fixes App Review would reject Studio 3 for if they are missing. Taken from the guidelines
audit (`APP_STORE_GUIDELINES_AUDIT.md`, 19 Dec 2026, Apple's guidelines of 16 Oct 2026). The
details for each item are in `fix_before_publish_ios.md` (item numbers in brackets).

Tick each box when it is done **and checked**. Submit only when every box in section 1 is
ticked.

**Status, 19 Dec 2026 (evening):** items 1 and 2 are built (branch `fix/ios-studio-3-links` in
both repos, waiting for merge and deploy). The answers for 5, 6, 8, 9 and 10 are written out in
`APP_STORE_CONNECT_ANSWERS.md`, ready to enter. Items 3, 4 and 7 need the client and the Mac.
Decisions: `IOS_REJECTION_FIX_DECISIONS.md`.

| # | Fix | Guideline | Owner | Done |
| --- | --- | --- | --- | --- |
| 1 | Filter objectionable text | 1.2 | Us | ✅ Built; deploy the server |
| 2 | Minimum age decided, asked at sign-up, and consistent | 1.2.1(a), 5.1.4 | Us | ✅ 18+ built; deploy; client's legal check of the policy line |
| 3 | Real content in the app | 2.1(a), 4.2 | Client | ☐ |
| 4 | Review account and review notes that match the app | 2.1(a) | Client + us | ☐ |
| 5 | Support URL that works | 1.5 | Us | 🟡 Built; merge, deploy, enter |
| 6 | Privacy policy URL in App Store Connect | 5.1.1(i) | Us | 🟡 Ready to enter |
| 7 | Build 14 (or later) uploaded with a clean upload email | 2.1, ITMS-90683 | Us (Mac) | ☐ |
| 8 | Age rating questionnaire answered | 2.3.6 | Us + client | 🟡 Answers written |
| 9 | App Privacy answers match the app | 5.1.2 | Us + client | 🟡 Answers written |
| 10 | Listing and screenshots accurate | 2.3.7, 2.3.14 | Client + us | 🟡 Draft written; screenshots after item 3 |

---

## 1. Must fix before submitting

### 1. Filter objectionable text (Guideline 1.2) [A7]
Apple: apps with user content "must include a method for filtering objectionable material from
being posted". Report, block and contact are there; a filter is not. Today nothing people write
is checked.

- [x] One server-side check (`src/shared/moderation/text_filter.py`), used by every endpoint
      that saves text people write:
  - [x] post and piece captions, titles and descriptions
  - [x] comments
  - [x] chat messages (REST and the live socket)
  - [x] profile name and bio (and the other profile fields, usernames, sign-up name)
  - [x] event titles and descriptions (and FAQs, ticket types, messages to guests), series
- [x] It refuses slurs, threats and hate slogans (whole words, any case, common spacing and
      spelling tricks). Art words like "nude" or "body" stay allowed.
- [x] The server answers with a clear message ("This contains words that aren't allowed on
      Studio 3"); the app shows it where the text was typed and keeps the text.
- [x] Backend tests for each endpoint; app tests for the message.
- [x] Review notes say text is filtered for slurs and threats.
- [ ] Server deployed with it.

### 2. Minimum age (Guidelines 1.2.1(a), 5.1.4) [A8]
The in-app Terms say 13+, the privacy policy says "intended for adult users" and events are 21+,
and sign-up asks nothing. Apple asks creator apps for an age restriction based on declared or
verified age.

- [x] **Minimum age: 18+** (decision R3).
- [x] Sign-up asks for it: "I'm 18 or older and agree to the Terms…" (declared age), recorded
      with the Terms version (2026-12-19). Sign-up can't finish without it. Existing accounts
      are asked again (app and website).
- [x] In-app Terms (`lib/screens/terms_page.dart`) and the server's `/terms` say 18+.
- [x] Privacy policy (`app/public/privacy.html` and its copies) says 18+.
- [ ] Client's legal owner reads the new policy and Terms lines.
- [ ] Server and studio-3.co deployed with it.

### 3. Real content in the app (Guidelines 2.1(a), 4.2) [A1]
Guests can browse now, so an empty feed is the first thing the reviewer sees. Live on 19 Dec:
2 posts, 1 test event ("this is Us").

- [ ] 10 to 20 real pieces for sale by real artists, in Explore and For You.
- [ ] A few real upcoming events, at least one with paid tickets.
- [ ] Nothing that looks like test data (rename or remove "this is Us").
- [ ] Checked as a guest: home, Explore and Events don't look empty.

### 4. Review account and review notes (Guideline 2.1(a)) [A1, A2]
The review notes promise content the `artist` account doesn't have yet (0 pieces, selling off).

- [ ] `artist` account: selling switched on (Stripe onboarding finished).
- [ ] `artist`: one piece for sale.
- [ ] `artist`: one auction running past the review dates.
- [ ] `artist`: one upcoming event with a ticket type.
- [ ] `artist`: one past order (bought from a second account).
- [ ] "App Review test piece" ($1, from a second account) and "App Review test event" ($1
      refundable ticket, hosted by an account other than `artist`), as the notes describe.
- [ ] In `APP_REVIEW_NOTES.md`: `@[TEST SELLER]` replaced, the bracketed Wallet sentence kept or
      deleted, under 4,000 characters.
- [ ] App Store Connect → App Review Information: the notes pasted, the `artist` login (from the
      password manager, never in the repo), a contact name, phone and email.
- [ ] The `artist` login checked on the live app just before submitting.

### 5. Support URL that works (Guideline 1.5) [A3]
Built on branch `fix/ios-studio-3-links` (`37bd71c`): `studio-3.co/support`, with the support
email and common questions.

- [ ] Branch merged into `main`.
- [ ] studio-3.co deployed (Vercel).
- [ ] `https://studio-3.co/support` opens the Support page in a browser (not the web app's home
      screen).
- [ ] Entered in App Store Connect → App Information → Support URL.

### 6. Privacy policy URL (Guideline 5.1.1(i)) [A5]
The policy is in the app already (sign-up, guest prompt, Settings → Privacy) and opens
`https://studio-3.co/privacy`.

- [ ] Entered in App Store Connect → App Privacy → Privacy Policy URL:
      `https://studio-3.co/privacy`.
- [ ] Only studio-3.co links are used.

### 7. Upload build 14 or later (Guideline 2.1, ITMS-90683) [A4]
Build 13 was flagged for the missing "Always" location text; the fix is in build 14.

- [ ] Build from `main` **after** `fix/ios-studio-3-links` is merged (it holds the studio-3.co
      privacy link and the new place for Delete account).
- [ ] On the Mac: `flutter pub get`, `flutter build ios --config-only`, `cd ios && pod install`,
      Xcode → Archive → Validate → Distribute.
- [ ] The upload email lists no issues (no ITMS-90683, nothing new).
- [ ] Quick look on TestFlight: a "Privacy Policy" link opens studio-3.co; Settings → Account →
      Deactivate or delete account opens; the camera and location prompts show the new texts.
- [ ] The build selected for review is this one, not build 13.

### 8. Age rating questionnaire (Guideline 2.3.6) [A5, A8]
The questionnaire changed (required since 31 Jan 2026): ratings are 4+, 9+, 13+, 16+ and 18+;
17+ no longer exists.

- [ ] Answered honestly after item 2: user content, chat with strangers, purchases, possible
      artistic nudity. Expected result: 18+.
- [ ] The rating matches the minimum age in sign-up, the Terms and the policy.

### 9. App Privacy answers (Guideline 5.1.2) [A5]
They must match the app and `ios/Runner/PrivacyInfo.xcprivacy`.

- [ ] Every type answered: name, email, phone, user ID, device ID (push token), address, precise
      location, photos or videos, messages, other user content, purchase history, payment info.
- [ ] Each: linked to the user, not used for tracking, purpose App Functionality.
- [ ] No third-party AI receives user data (true today); if that changes, it must be disclosed.

### 10. Listing and screenshots (Guidelines 2.3.7, 2.3.14) [A5]
- [ ] Name, subtitle, description and keywords say what the app does; no other platforms'
      names, no prices or "free" claims in the name.
- [ ] Screenshots taken after item 3, so they show real content: iPhone 6.9" (1320 × 2868) and
      iPad 13" (2064 × 2752), since the app runs on iPad.
- [ ] Screenshots and any preview suit every audience (no nudity in them).
- [ ] US only; copyright Third Place Studios LLC.

---

## 2. Only if switched on before submitting

- [x] **Apple Wallet (Guideline 1.5) [B4, B6]:** built: every pass's back says "Questions about
      this ticket: Studio 3 · support@studio-3.co". (Was: if the pass certificate is added and
      the "Add to Apple Wallet" button appears, every pass must carry the issuer's contact details
      (`support@studio-3.co`, the phone number) on its back (`src/modules/wallet/apple_pass.py`).
      While Wallet is off, the button is hidden and this is not needed.
- [ ] **Notifications [B1]:** the review notes mention notifications. Without the APNs key in
      Firebase, iPhones get none and a reviewer may call the feature broken. Upload the key, or
      take notifications out of the review notes.

## 3. Not a rejection risk (do for launch)

- studio-3.co without www redirects, so its links don't open the app yet [B2].
- Share pages link to placeholder store listings (`APP_STORE_URL`, `PLAY_STORE_URL`) [B7].
- Repo clean-up [B3].

## 4. Already passing (no action)

Report and block (including chat), reports reach admins, account deletion in the app (Settings →
Account → Deactivate or delete account), guest browsing, privacy policy in the app, accurate
permission texts, privacy manifest, no third-party sign-in (no Sign in with Apple needed),
physical goods and events through Stripe (no in-app purchase needed), nothing digital sold, no
hidden features, push optional with an opt-out, HTTPS only, iPad layout and TestFlight on iPhone
and iPad (19 Dec).
