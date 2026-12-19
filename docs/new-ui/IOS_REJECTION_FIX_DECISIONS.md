# iOS rejection fixes — decisions (19 Dec 2026)

Choices made without asking, as requested ("make all decisions on your own, list them as we do
for events"). Each says what was decided, why, and how to undo it if you disagree. The list
being worked through is [APP_REJECTION_BLOCKERS.md](APP_REJECTION_BLOCKERS.md).

## Setup

- **R1. Branches.** Both repos use `fix/ios-studio-3-links`, as asked ("in this branch only").
  The app branch already held the studio-3.co links, the support page and the settings moves.
  The backend branch starts from `main` (`9514b40`, which has the event-page work). Small
  commits, no co-author lines.
- **R2. What could be fixed in code, was; the rest is ready to enter.** Of the ten items, the
  text filter (1), the minimum age (2) and the Wallet contact (Wallet section) are code. The
  URLs (5, 6), age rating (8), App Privacy (9) and listing (10) are App Store Connect forms:
  their answers are written out in [APP_STORE_CONNECT_ANSWERS.md](APP_STORE_CONNECT_ANSWERS.md).
  Content (3), the review account (4) and the upload (7) need the client, production data and
  the Mac; nothing was created on production.

## Minimum age (item 2)

- **R3. 18+.** It matches what the privacy policy already said ("intended for adult users"),
  21+ events, purchases, chat between strangers, and art that may include nudity. 13+ would
  have needed a "mature" flag on pieces and hiding them from minors, which is more code, more
  moderation and more review risk. Undo: change `kMinimumAge` (app), `MINIMUM_AGE` (web) and
  the Terms texts, and bump the Terms version again.
- **R4. Declared age, not verified.** Apple's rule (1.2.1(a)) accepts "verified or declared
  age". Verification (ID checks) costs money per check and puts people off signing up; it can
  come later if needed.
- **R5. The declaration is part of agreeing to the Terms, not a separate field.** The sign-up
  box now reads "I'm 18 or older and agree to the Terms of Service and Privacy Policy". The
  Terms (version **2026-12-19**) say you must be 18 and that agreeing confirms it. The server
  already records which Terms version each account agreed to and when, so that record is the
  declaration.
  - No database change and no migration: Aiven is untouched.
  - Bumping the version makes the app and the website ask **every existing account** again,
    with the new wording ("agreeing confirms you are 18 or older"). Existing accounts are
    covered too, not only new ones.
  - Older app builds send the same `acceptedTerms` flag, so nothing breaks for them. Their
    sign-up box doesn't mention the age, but the Terms they agree to do.
  - Undo: a separate `ageConfirmedAt` column would need a migration; not worth it unless
    lawyers ask for it.
- **R6. The privacy policy was changed to say 18+** (studio-3.co/privacy, "Effective: December
  2026"). It said "not directed to children under 13"; the Terms, the app and the policy must
  agree. **The client should have whoever owns their legal text read the new paragraph.**
- **R7. Guests can still browse without an account.** Browsing is required by Apple
  (5.1.1(v)); the 18+ App Store rating is what keeps the app off younger people's devices with
  parental controls on.

## Text filter (item 1)

- **R8. On the server, one shared check, before anything is saved.**
  `src/shared/moderation/text_filter.py`. Every client (app, website, older app versions) is
  covered at once, and there is one list to keep up. The app has no copy of the list.
- **R9. Narrow on purpose.** It refuses slurs, threats aimed at someone ("I'll kill you",
  "kys", "hope you die") and a few hate slogans. It does not refuse "nude", "naked", "body",
  "blood", "kill" or "rape" on their own, because art titles use them ("The Rape of Europa").
  Apple asks for a filter, not a swear-word ban; a broad list would refuse real artists' work
  and look broken to the reviewer. Reports and the 24-hour review cover the rest.
- **R10. It sees through the usual tricks:** case, accents, look-alike digits and symbols
  (`f4ggot`), Cyrillic letters that look Latin, stretched letters (`niggggger`), spaced or dotted
  letters (`n i g g e r`), zero-width characters, plurals. It matches whole words, so
  "Scunthorpe", "spicy", "raccoon" and "Niger" are fine.
- **R11. Speed.** The list compiles into one regular expression when the server starts. A
  check is a few linear passes over the text, no database or network call: under 5 ms for a
  2,000-character text (a test checks it). It runs before the database session opens, so a
  refused request costs almost nothing.
- **R12. Where it runs:** posts (caption, location); pieces (title, caption and every detail
  field); comments; chat (start, send, and the live socket); profile (name, bio, pronouns,
  location, website, handles, category, tags); the sign-up name; usernames (replacing the
  `badword` placeholder list); the seller location; events (title, description, venue,
  address, city, FAQs); ticket names and what they include; the cancel and reschedule messages
  sent to guests; series names and descriptions.
- **R13. Where it doesn't, and why:**
  - Collections: private to their owner.
  - Report details and the "why are you leaving" note: only staff read them.
  - Admin endpoints: staff.
  - Inquiries: those routes aren't switched on (`src/app.py`).
  - The order cancel reason the artist gives: it is in the payments code, which is on hold.
  - Shipment tracking numbers: not free text anyone reads as a message.
- **R14. The chat socket got the REST rules too.** Messages sent over the live connection had
  no trim and no length limit; they now get the same trim, 2,000-character cap and filter as
  the REST send.
- **R15. One message for every refusal:** "This contains words that aren't allowed on Studio
  3. Please change it and try again." It doesn't repeat the word or say which rule, so it
  can't be used to probe the list. The response also carries `code: objectionable_text` and the
  field, so clients can tell it apart from other errors.
- **R16. The person never loses what they typed.** Checked every screen that saves text:
  - Chat and comments: the text goes back in the box; the toast now gives the server's reason
    instead of "Couldn't send".
  - Posting a Scene: it showed "the connection dropped" with no way back to the caption; it now
    stays on the details step with the reason.
  - Account → Name and Phone: the sheet closed before saving; it now comes back with the
    rejected text.
  - New series (profile): the sheet comes back with the name and description.
  - New series in the piece flow: editing no longer takes the piece out of its old series
    before the new one exists; posting a new piece says it is up but the series wasn't made.
  - Pieces, events, ticket types, cancel and reschedule, profile edit, series edit, sign-up:
    already showed the server's message and kept the text.
  - Website: comments and chat already showed the server's message and kept the text.
- **R17. The Terms and the review notes say text is filtered.** So the reviewer reads it in
  the notes, and users read it in the rules they agree to.

## Wallet passes (only matters once Wallet is on)

- **R18. Support email on the back of every pass,** Apple and Google: "Questions about this
  ticket: Studio 3 · support@studio-3.co". No phone number: the one in the review notes is a
  contact for Apple, not a public support line.

## Support and settings (done earlier on this branch)

- **R19. Support URL is studio-3.co/support**, a static page in this repo, with the support
  and privacy emails and common questions. Only studio-3.co is used anywhere.
- **R20. The app's Help row is unchanged** (it emails support), as asked. The website got
  "Help & support", which does the same.
- **R21. Delete account lives under Settings → Account** in the app and under "Account
  ownership and control" on the website, as Instagram does. The review notes and both
  "how to delete your account" pages give the new path.

## Not done, and why

- Content, the review account, the test items, the build upload and TestFlight's quick look:
  they need the client, production data or the Mac (`APP_REJECTION_BLOCKERS.md` items 3, 4, 7).
- Entering the App Store Connect answers: they are written out, ready to paste.
- Deploying: merging the PRs deploys nothing by itself; the server needs a deploy (no
  migration), and studio-3.co a Vercel deploy.
