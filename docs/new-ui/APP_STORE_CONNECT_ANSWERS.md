# App Store Connect: answers ready to enter

For items 5, 6, 8, 9 and 10 of `APP_REJECTION_BLOCKERS.md`. Each answer is checked against
the code on branch `fix/ios-studio-3-links` (19 Dec 2026). Where a field is the client's to
word (the listing), this is a draft they can change.

## 1. URLs (App Information, App Privacy)

| Field | Value | Note |
| --- | --- | --- |
| Support URL | `https://studio-3.co/support` | Live once this branch is merged and Vercel deploys. Check it shows the Support page first. |
| Privacy Policy URL | `https://studio-3.co/privacy` | Same page the app opens. |
| Marketing URL (optional) | `https://studio-3.co` | |
| EULA | Custom: `https://api.studio-3.co/terms` | The Terms of Use the app shows (version 2026-12-19). Or leave Apple's standard EULA; the app's own Terms still apply. |

Only studio-3.co is used.

## 2. Age rating questionnaire (Guideline 2.3.6)

Studio 3 is 18+ (sign-up, Terms 2026-12-19 and the privacy policy all say so). Answer
honestly; the result should be **18+**. If the calculated rating comes out lower, choose the
higher rating so it matches the minimum age.

| Topic | Answer | Why |
| --- | --- | --- |
| User-generated content | **Yes** | Posts, pieces, comments, profiles. |
| Messaging and chat | **Yes** | One-to-one chat between accounts. |
| Unrestricted web access | No | Links open Safari; there is no in-app browser to the open web. |
| Advertising | No | No ads. |
| Parental controls | No | |
| Age assurance | Declared age at sign-up ("I'm 18 or older"), no verification | If asked whether the app restricts by age: yes, declared. |
| Sexual content or nudity | **Infrequent / mild: artistic nudity** | Fine art can include nudity; no sexual content is allowed (Terms). |
| Violence | Infrequent / mild (realistic, in artwork) | Art can depict it; threats are filtered. |
| Profanity or crude humour | Infrequent / mild | People write freely; slurs and threats are filtered. |
| Mature or suggestive themes | Infrequent / mild | Art. |
| Alcohol, tobacco or drug use or references | Infrequent / mild | 21+ events may serve alcohol. |
| Horror or fear themes | None or infrequent | |
| Medical or treatment information, health or wellness | None | |
| Gambling (simulated or real), contests, loot boxes | None | Auctions of physical art are not gambling. |
| Made for kids | No | |

## 3. App Privacy ("nutrition label", Guideline 5.1.2)

Must match `ios/Runner/PrivacyInfo.xcprivacy`. For **every** type below: **Linked to the
user: Yes. Used for tracking: No. Purpose: App Functionality** (nothing else).

| Category | Data type | Collected for |
| --- | --- | --- |
| Contact Info | Name | Account, profile, orders |
| Contact Info | Email Address | Account, sign-in codes, receipts |
| Contact Info | Phone Number | Optional; shipping and delivery updates |
| Contact Info | Physical Address | Shipping a piece |
| Identifiers | User ID | The account |
| Identifiers | Device ID | The push notification token |
| Location | Precise Location | Nearby sellers, filling in an address, tagging a city (only while the app is open) |
| User Content | Photos or Videos | Posting work, chat photos |
| User Content | Emails or Text Messages | Chat messages |
| User Content | Other User Content | Captions, comments, profile text, event text |
| Purchases | Purchase History | Orders and tickets |
| Financial Info | Payment Info | Card handled by Stripe (the card number never reaches our server) |

Not collected: health, fitness, contacts, browsing history, search history, audio, usage data,
diagnostics, crash data (the app has no analytics or crash SDK; Firebase is used only for
push), sensitive info. **Data used to track you: none.**

If an analytics or crash SDK is ever added, these answers and the privacy manifest must change
first.

## 4. Listing (Guidelines 2.3.7, 2.3.14) — draft for the client

| Field | Draft | Limit |
| --- | --- | --- |
| Name | Studio 3 Discover | 30 |
| Subtitle | Collect art, find art shows | 30 |
| Promotional text | Discover independent artists, collect original work and get tickets to shows near you. | 170 |
| Keywords | art,artists,artwork,paintings,collect,auction,gallery,exhibition,events,tickets,local,original | 100 |
| Category | Primary: Lifestyle. Secondary: Shopping | |
| Copyright | 2026 Third Place Studios LLC | |
| Availability | United States only | |
| Price | Free | |

Description (draft):

```
Studio 3 is where independent artists show and sell their work, and where collectors find it.

DISCOVER
Browse original paintings, prints, photography and more from artists across the United States. Follow the artists you love and see their new work first.

COLLECT
Buy a piece at its listed price, or bid in an auction. Shipping is quoted at checkout and handled from the artist's studio to your door.

GO TO SHOWS
Find gallery walks, open studios and exhibitions near you, and get your tickets in the app.

FOR ARTISTS
Post your work, sell it, run auctions and host events with tickets. Check guests in at the door with your phone.

Studio 3 is for people 18 and older.
```

Rules for the listing: no other platforms' names, no prices or "free" in the name or
subtitle, nothing that isn't in the app.

## 5. Screenshots

- Take them after real content is in (item 3), on the live app, from the `artist` account.
- iPhone 6.9" (1320 × 2868) and iPad 13" (2064 × 2752).
- Suggested set: the home feed, a piece with Buy and Bid, Explore, an event with Get tickets,
  a ticket with its QR code, a profile.
- **No nudity in any screenshot or preview** (2.3.14: assets must suit all audiences, even
  for an 18+ app). Choose pieces that don't show it.
