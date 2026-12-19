# Pulsechat: App Description

> **Tagline:** *Let's meet minds, not just profiles.*

Source of truth: `pulsechat_ios_native_screens_v2` (HTML + PNG, 12 screens). The logo and imagery in the mockups are placeholders and will be replaced. See [DESIGN.md](DESIGN.md) for the visual system.

---

## 1. What it is

Pulsechat is an anonymous, interest-first chat app for iOS. Users are matched one-to-one with people nearby, or with verified students at the same campus, based on shared interests and a short written icebreaker. There are no photos and no real names. Everyone is known only by a unique username they pick right after signing in, such as `night.owl`.

The first message to a new match goes as a **request**. Ongoing chat opens only after the other person accepts. This keeps the inbox free of unwanted messages and gives the recipient control.

## 2. Product principles

| Principle | What it means in the product |
|---|---|
| **Minds over looks** | No profile photos, ever. Matching uses interests and an icebreaker answer. |
| **Private by default** | The username is the only public identifier. Name, email, age, gender and preferences are used only for matching and are never shown. |
| **Approximate, never exact** | Location is shown as a distance band such as "~3 km away". Exact location is never shared. |
| **Consent before conversation** | First contact is a request. The recipient accepts, deletes or blocks, and the sender can't send more until it's accepted. |
| **Safety is one tap away** | Every chat has report and block. Blocking is silent, and blocked people can't find you again. |
| **Feels native** | Standard iOS patterns throughout: grouped forms, segmented controls, page sheets, tab bar and large titles. |

## 3. Audience

- **Primary:** college students and young adults, 18 and over, who want low-pressure conversations with people nearby who share their interests.
- **Campus mode:** students who verify a college email get a **My campus** pool made up only of verified peers from the same college.

## 4. Information architecture

```
Onboarding (first launch)
├── 1. Sign in          Continue with Google
├── 1b. Choose a username   Unique, permanent, the only public name
├── 2. Your identity    Age · I am · Show me · Campus email               (1 of 3)
├── 3. Interests        Pick 3–4 tags · Icebreaker prompt + answer        (2 of 3)
└── 3b. Location        Allow approximate location · Show people within  (3 of 3)

Main app: tab bar
├── Match      Nearby / My campus · Start → Searching → Match found (sheet)
├── Chats      Search · Message requests · Conversations
│   ├── Outgoing request (pending)
│   ├── Incoming request (Accept / Delete / Block)
│   ├── Ongoing chat
│   └── Report & block (page sheet)
└── Settings   You · Privacy · Account
```

## 5. Screens and flows

### Onboarding

**1 · Sign in**
- App mark, the wordmark **Pulsechat** and the tagline.
- **Continue with Google** is the only way to sign in. (Campus email is verified later, on step 2; it isn't a way to sign in.)
- Footer: *"Your name and emails stay private. No photos, ever."*

**1b · Choose a username** (shown once, right after the first Google sign-in)
- One text field. 3 to 20 lowercase letters, numbers, dots and underscores, starting and ending with a letter or number. Checked live for availability.
- Starts empty: never pre-filled from the Google name, which is the user's real name.
- Unique, permanent, and the only name anyone will ever see. Some names (admin, support, pulsechat…) are reserved.
- No password: Google is the only sign-in.

**2 · Your identity** (native grouped form, step 1 of 3)
- **Private, used only for matching:**
  - Age: a stepper or picker. Users must be 18 or over.
  - **I am:** segmented control with Man, Woman and Non-binary.
  - **Show me:** segmented control with Men, Women and Everyone.
  - Footer: *"Never shown on your chats or to anyone. 18+ only."*
- **Campus:** College email, which shows a green ✓ Verified status once confirmed. Footer: *"Unlocks My Campus mode. Your email is never shown."*
- **Continue** is a full-width primary button.

**3 · Interests and icebreaker** (step 2 of 3)
- **Pick 3 to 4** interest chips, with a live "*n* of 4" counter. Selecting a 5th is blocked.
  - Default set: Music, Late night drives, Movies, Tech, Books, Coffee, Gaming, Travel, Food, Fitness, Art.
- **Icebreaker:**
  - The user picks a **prompt** from a menu, such as "A perfect Sunday…" or "Best late night food is…".
  - They write a free-text answer of up to **100 characters**, with a live counter.
- **Continue** (to the location step). The answer is required.
- Prompts (built into the app for now): A perfect Sunday… · Best late night food is… · My unpopular opinion… · The song I have on repeat… · I could talk for hours about… · A small thing that makes my day… · Next place I want to go… · My comfort show is…
- The design's footer *"Location is approximate…"* moves to the location step, where it belongs.

**3b · Location** (3 of 3; no mockup, built from the design system in the style of steps 2 and 3)
- Explains why: *"Pulsechat uses your approximate location to match you with people around you."* Footer: *"Location is approximate. Others see '~3 km away', never your exact spot."*
- **Allow location** shows the system "When in use" prompt, at approximate accuracy by default.
- Once allowed: a **Show people within** slider with steps 5 · 10 · 25 · 50 km (default 10 km), then **Finish setup**.
- Only a 5-character geohash (a cell of about 5 km) and the distance are saved, on the private profile. Exact coordinates are never stored. 5 km is the smallest step for that reason.
- A match needs each person to be inside the other's distance.
- Denied: **Open Settings**. If the campus email is verified, **Continue with My campus only** also finishes onboarding, with no location saved.

### Match tab

**4 · Match**
- Large title **Match**, with a segmented control for **Nearby** and **My campus**.
- The centerpiece is a pulsing radar with a round **Start** button in the middle.
- A live count shows who is online in the current mode: "● 1,284 minds online nearby" for Nearby, or "312 verified peers online" for My campus.
- A preview card shows how you appear to others: *"You show up as QuietComet_42"* followed by your icebreaker answer.

**5 · Searching**
- The radar expands with animated rings and orbiting dots.
- Copy reads *"Finding a mind that clicks…"* and *"Matching on Music, Late night drives, and Tech"*. It lists your selected interests.
- **Cancel** in the danger color.

**6 · Match found** (page sheet with grabber)
- Skip at the top left and a close ✕ at the top right.
- The match's initials avatar with an online dot, their username and an approximate distance.
- Their icebreaker prompt and answer.
- **You both like:** the shared interest chips.
- Composer placeholder: *"Reply to their icebreaker"*.
- Helper text: *"Your first message goes as a request. You can keep chatting once they accept."*

### Chats tab

**8 · Chats inbox**
- Large title **Chats** with a search field.
- **Message requests** row with a count badge. It opens the list of incoming requests.
- Each conversation row shows:
  - An initials avatar, with an online dot when relevant.
  - The username, plus a **Campus** pill for verified campus matches.
  - A last-message preview, prefixed "You:" for your own messages.
  - A relative timestamp: a time, "Yesterday" or a weekday.
  - An unread dot.
- A pending outgoing request shows "🕓 Request sent" as its preview.

**7 · Request sent, waiting**
- The nav subtitle reads "Request pending".
- Their icebreaker is pinned as a card at the top of the thread.
- Your first message shows with a **Delivered** status.
- A status pill reads *"Waiting for NightOwl_17 to accept"*.
- The composer is disabled and reads *"You can reply once they accept"*.

**9 · Incoming request**
- Nav: **‹ Requests**, the username and an approximate distance.
- A context card shows their icebreaker and *"You both like Music and Late night drives"*.
- Their message is shown below the card.
- Privacy note: *"Accept to start chatting. NeonFern_19 won't know you've seen this until you do."*
- Action bar with **Block** (danger), **Delete** and **Accept** (accent).
- Accepting shows the confirmation *"✓ Accepted. Chat moved to your inbox"*.

**10 · Ongoing chat**
- The back button shows the unread count, for example "‹ 2".
- The centered title has a small avatar, the username and distance. An ⓘ button opens chat info, which includes report and block.
- Day separators such as "Yesterday 11:20 PM" and "Today 6:48 PM".
- Messages are incoming and outgoing bubbles with a typing indicator (•••).
- The composer has a send button.

**11 · Report and block** (page sheet)
- Nav: Cancel, **Report** and Submit.
- *"Why are you reporting LunarDrift_31?"* is a single-select list with a checkmark. Options are Spam or bot, Harassment, Inappropriate content and Something else.
- **Also** section with toggles for **Block this person** (on by default) and **Delete this chat**.
- Footer: *"They won't be notified. Blocked people can't send you requests or find you again."*

### Settings tab

**12 · Settings**

| Section | Rows |
|---|---|
| **You** | Username ›, Interests and icebreaker ›, Campus (✓ Verified), Match preferences (🔒 Private ›) |
| **Privacy** | Show approximate distance (toggle), Typing indicators (toggle), Read receipts (toggle, off by default), Requests from (Everyone ›) |
| **Account** | Blocked people (count ›), **Delete account** (destructive) |

## 6. Core concepts and rules

| Concept | Rules |
|---|---|
| **Username** | Picked by the user right after Google sign-in. Unique, can't be changed, and the only public identity. 3–20 lowercase letters, numbers, dots and underscores. |
| **Interests** | 3 to 4 picked from a fixed list. Shared interests are shown on matches and requests. |
| **Icebreaker** | One prompt from a fixed list, with an answer of up to 100 characters. It is shown on your match card, the request card and the "You show up as" preview. |
| **Match modes** | **Nearby**, based on approximate location. **My campus**, made up only of verified college-email users from the same campus. |
| **Distance** | Always shown as an approximate band ("~3 km away"). The user can hide it entirely. |
| **Request** | A message to someone who hasn't accepted you yet. The sender can send only one. The recipient sees it under Message requests and can Accept, Delete or Block. The sender is not told it was read until it's accepted. |
| **Presence** | Online is shown as a green dot. Typing indicators and read receipts can each be turned off. When they're off, the user doesn't see them for others either; this reciprocity is assumed and still needs confirming. |
| **Safety** | Report with a reason, with optional block and delete. Blocking is silent, prevents future requests and removes the user from matching. |
| **Age gate** | Users must be 18 or over. Age and gender are never displayed. |

## 7. Gap vs. the current codebase

The current `PulseChat` code is a general Firebase chat app. Here is how it compares with this spec:

| Area | Current code | Spec |
|---|---|---|
| Identity | Nickname + avatar color, anonymous Firebase auth | Google sign-in, unique username, private age/gender/preferences, optional campus email verification |
| Discovery | Pick from a list of all online users | Matching by interest and location, Nearby or Campus |
| First contact | Direct DM or group creation | Request → accept flow, Message requests inbox |
| Groups | Group rooms supported | One-to-one only (no groups in the design) |
| Attachments | Files, folders, photos, video, voice notes | Not shown. "No photos, ever" suggests photo/media sharing should be removed or limited. |
| Calls | Voice/video call UI (signalling only) | Not in the design |
| Safety | None | Report, block, blocked list, delete chat, delete account |
| Privacy toggles | None | Distance, typing, read receipts, who can send requests |
| Location | `LocationService` (approximate, one fix, stored as a 5-character geohash) | Approximate location for Nearby matching |
| Navigation | Single list + chat stack | Tab bar: Match · Chats · Settings |

## 8. Open questions

1. ~~What is the third onboarding step?~~ **Decided:** location permission with a distance slider (3b).
2. Should media and calls stay as features unlocked after a request is accepted, or be removed to match "No photos, ever"?
3. What is the full prompt list for icebreakers, and can users change their answer later? Settings suggests yes.
4. ~~What matching radius should Nearby use?~~ **Decided:** the user picks 5, 10, 25 or 50 km on step 3b; both people must be within each other's distance. Still open: how distance bands are rounded on cards.
5. Do requests expire? Can a skipped match reappear?
6. Is campus verification an email OTP or a magic link?
7. What does Delete account remove? This needs a data retention policy.
8. Should the wordmark be "Pulsechat" or "PulseChat"? The design uses the first and the code uses the second.
