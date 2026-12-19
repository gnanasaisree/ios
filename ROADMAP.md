# PulseChat Roadmap

PulseChat is an anonymous, interest-first dating and chat app for iOS: **"Let's meet minds, not just profiles."** No photos and no real names. Users get a handle, pick interests, answer an icebreaker, and are matched with someone nearby or on their campus.

**Tech stack:** SwiftUI · Combine · MVVM · Core Location · Firebase Auth (Google via the GoogleSignIn SDK, and campus email link) · Cloud Firestore · Remote Config · App Check

**Firebase plan:** free **Spark** plan. There are no Cloud Functions, so everything runs in the app, and Firestore security rules plus transactions keep the data honest. Spark's daily limits apply: 50,000 document reads, 20,000 writes and 20,000 deletes per day, and 1 GiB stored.

This file has two parts:
1. **Dating app build:** the foundation, then a checklist for each of the 14 screens (S0 to S12, plus S3b), then the delivery phases.
2. **Chat engine backlog:** the original roadmap for the existing chat code (bugs, rules, reliability). The chat screens S7 to S10 are built on that engine, so its fixes still matter.

---

## Progress at a glance

| # | Screen | Status |
|---|---|---|
| S0 | Splash (loading and routing) | 🟡 Code written and unit-tested, needs a manual check in the app |
| S1 | Sign in | 🟡 Rebuilt to the original design: Google, plus a separate email/username screen. Builds and unit tests pass; sign-in not tested against Firebase yet |
| S2 | Your identity (onboarding 1/3) | 🟡 Built; campus email verification still "Coming soon" |
| S3 | Interests and icebreaker (onboarding 2/3) | 🟡 Built and unit-tested, needs a manual check in the app |
| S3b | Location and distance (onboarding 3/3) | 🟡 Built and unit-tested, needs a manual check in the app |
| S4 | Match tab | 🟡 Built and unit-tested, needs a manual check in the app |
| S5 | Searching | ⬜ Not started |
| S6 | Match found (sheet) | ⬜ Not started |
| S7 | Request sent (waiting) | ⬜ Not started |
| S8 | Chats inbox | 🟡 Partly there (`ConversationListView` needs the request row and new row design) |
| S9 | Incoming request | ⬜ Not started |
| S10 | Ongoing chat | 🟡 Partly there (`ChatRoomView` needs the new header and request gating) |
| S11 | Report and block | ⬜ Not started |
| S12 | Settings | 🟡 Built with unit tests; build and manual check pending |

Key: ⬜ not started · 🟡 in progress or partly there · ✅ done

---

## Foundation

### Decisions to make first
- [x] **Stay on the free Spark plan.** No Cloud Functions; see "Spark plan: what runs where" below.
- [ ] **Change the sign-in method.** Turn on the **Google** and **Email link (passwordless)** providers. Then retire Anonymous Auth, or keep it only for upgrading old accounts.
- [ ] **Decide the scope of the existing chat features.** Calls, attachments and voice notes are already built. Keep them behind a feature flag for matched chats, or hide them for v1 (the designs only show text). Backlog items for calls, CallKit and attachments are blocked on this decision.

### Architecture
- [x] MVVM throughout: Views → ViewModels (`ObservableObject` and `@Published`) → Services (protocols) → Firebase
- [x] `DIContainer` holds all services. Mocks are used for previews and tests.
- [x] `AppRouter` with `AppRoute` (`.splash`, `.signIn`, `.onboarding(step)`, `.main`) replaces the top-level switch in `SessionViewModel`
- [x] Design system: `Color.pulsePurple`, app icon, primary button, chips, segmented control, grouped-form rows and sections (`Core/DesignSystem.swift`)
- [x] Keep one `@main`: build the router into the existing `App/PulseChatApp.swift`. Don't add a file called `PulsechatApp.swift`. The Mac's disk treats it as the same name as `PulseChatApp.swift`, so copying it in would overwrite the current app file.

### Folder layout (target)
```
PulseChat/
├── App/          PulseChatApp, AppRouter, DIContainer
├── Core/         DesignSystem, Extensions
├── Models/       AppUser, MatchRequest, Report, ChatModels (existing)
├── Services/     AuthService, UserService, MatchService, RequestService,
│                 LocationService, PresenceService, NotificationService,
│                 FirebaseChatService (existing)
├── Features/     Splash, Onboarding, Match, Chats, Safety, Settings
│                 (each has its View + ViewModel)
└── Resources/
```

### Firestore data model
- [ ] `users/{uid}` (**public profile**, readable by signed-in users): handle, interests[], icebreaker {prompt, answer}, campusVerified, lastActive
- [ ] `users/{uid}/private/profile` (**owner only**): age, gender, showMe, campusId, geohash, rounded lat/lng, settings {showDistance, typing, readReceipts, requestsFrom}, onboardingStep, onboardingComplete
- [ ] `users/{uid}/blocked/{otherUid}`
- [ ] `handles/{handle}` → uid (keeps handles unique)
- [ ] `matchQueue/{uid}`: mode (nearby | campus), coarse geohash (5 characters, about 5 km), campusId, interests, age, gender, showMe, createdAt, matchedWith. Other users can read these entries, so they hold only coarse location and what matching needs.
- [ ] `requests/{id}`: fromUid, toUid, firstMessage, status (pending | accepted | deleted), createdAt
- [ ] `conversations/{id}` (existing): add `origin: "match"`, `requestId`, and keep `participantIDs`, `unreadCounts`, `typingUserIDs`, `lastMessage*`
- [ ] `reports/{id}`: reporterUid, reportedUid, reason, conversationId, createdAt
- [ ] `campuses/{domain}`: name, emailDomain

### Spark plan: what runs where
Without Cloud Functions, each job the server would have done moves into the app, and security rules check every write.
- [ ] **Handles:** the app generates "AdjectiveNoun_NN" from built-in word lists. Reserving one is a transaction that creates `handles/{handle}`. The rules allow creating it only if it doesn't exist yet and its value is your own uid.
- [ ] **Campus verification:** sign in with the campus email link. Rules allow `campusVerified = true` only when the signed-in account's verified email ends in a domain listed in `campuses/{domain}`.
- [ ] **Matching:** the app queries `matchQueue` by campus or geohash prefix, filters by interests, age, showMe and blocks, then claims a partner in a transaction that sets `matchedWith` on both entries. The rules allow setting another user's `matchedWith` only from empty to your own uid.
- [ ] **Requests:** the sender creates `requests/{id}` (pending). Only the recipient can change it to accepted or deleted. Accepting is one batch: update the request, create the conversation, and write `firstMessage` as its first message, so S7 can switch to S10 in place.
- [ ] **New messages:** the app already updates the preview and unread counts when sending (`updateConversationPreview`).
- [ ] **Notifications:** remote push (FCM) needs a server, so there is none on Spark. Show local notifications only while the app is running, and the inbox badge when it's opened.
- [ ] **Reports:** the app writes `reports/{id}`. You review them by hand in the Firebase console.
- [ ] **Delete account:** the app deletes the user's documents, then calls `Auth.auth().currentUser?.delete()`. This may ask the user to sign in again first.
- [ ] **Clean-up and online count:** no scheduled jobs. Queue entries and presence older than a few minutes are ignored in queries. The online count uses a Firestore `count()` query on recent `lastActive`.
- [ ] **Stay within the daily limits:** throttle typing-indicator and presence writes, and limit query sizes.

### Security rules (dating app additions)
- [ ] Rules for `matchQueue`, `requests`, `handles` and `campusVerified` as described above, so users can't fake matches, requests, handles or campus status.
- [ ] Other users never see any coordinates, age or settings. Only the public profile and the coarse queue entry are readable. The app shows distance rounded, like "~3 km".
- [ ] Replace today's rule that lets any signed-in user read every `users` document.
- [ ] Remove the existing listener that loads every user (`attachUsersListener` / `availableUsers`) and the user picker in `NewConversationSheet`. Matching replaces both.
- [ ] Blocked users can't read your profile or send you requests.
- [ ] Rules reject an age under 18 in the private profile and the queue entry.

---

## Screen-by-screen checklist

### S0 · Splash (loading) 🟡
**Sections:** purple icon with a pulse glyph and expanding rings · "Pulsechat" wordmark · tagline · spinner · error message with **Try again**
- [x] `SplashView` with the pulse animation, Reduce Motion support and dark mode
- [x] `SplashViewModel`: auth state → user document → route, zipped with a 0.8 s minimum display and a 10 s timeout
- [x] Routing rule: signed out → S1 · no user document → S2 · half-finished onboarding → saved step · onboarded → main tabs
- [x] Friendly offline and timeout messages with retry
- [x] `AppRouter` sends the user back to S1 on any later sign-out
- [x] Unit tests for each route, the error and the timeout
- [x] Add the files to the Xcode project and build the router into the existing `PulseChatApp.swift`
- [ ] Check the splash, sign-in and restored-session flows in the app (a simulator run showed a blank white screen; not yet explained)
- [x] Match the system launch screen to the splash: both use the system background color, so there's no flash. The launch screen shows no logo; the icon appears with the splash.
- [x] Confirm the build and tests pass in Xcode

### S1 · Sign in 🟡
**Sections (original design, DESIGN.md §11):** white background · app mark · "Pulsechat" wordmark · tagline · **Continue with Google** (primary) · **Sign in with email or username** (accent text button) · privacy footer · version
**Email or username screen** (native grouped form): Email or username · Password (show/hide) · **Sign in** · Forgot password? · Create account
- [x] Google Sign-In (GoogleSignIn SDK → `GoogleAuthProvider` credential), in `Services/AuthService.swift`
- [x] Email or username + password. A username is looked up in `usernames/{username}` to find the account email.
- [x] Create account (username checked live, email, password + confirm). Reserves the username in a transaction, and undoes the account if the name was taken meanwhile.
- [x] Forgot password: reset email by email or username, without revealing whether an account exists
- [x] Verify email after Create account: "Verify your email" screen (I've verified, Resend with 60 s cooldown, Use a different account, auto-check on return from Mail). S0 sends unverified email/password accounts back to it. Google accounts skip it: Google creates the account in one tap and has already verified the email (decided 2026-12-19).
- [x] Unique username and password for every account: after signing up with Google, "Finish setting up" asks for a username (claimed in `usernames` + `accounts` in one transaction) and a password (linked to the same Firebase account), so Google users can also sign in with username or email + password, and Forgot password works for them (decided 2026-12-19).
- [ ] Firestore rules: require `request.auth.token.email_verified == true` for profile and chat writes (not for `usernames`, which is claimed before verification)
- [x] Loading, error and disabled states
- [x] `SignInViewModel`, `CreateAccountViewModel`, plus unit tests (`SignInViewModelTests.swift`) and router tests
- [x] Campus email link code kept in `AuthService` for campus verification in S2 (not on the sign-in screen)
- [x] After sign-in the router re-runs the launch check (S0)
- [ ] Firebase console setup: providers, new GoogleService-Info.plist, `GOOGLE_REVERSED_CLIENT_ID`, Team ID, `campuses` documents, publish rules (see `FIREBASE_SETUP.md`)
- [ ] Test on a device and the simulator
- [ ] Retire the nickname flow in `LoginView`. For now it is the "profile setup" screen for signed-in users without a profile, until onboarding (S2) replaces it.

### S2 · Your identity (onboarding 1/3) ⬜
**Sections:** nav bar (Back · "Your identity" · 1 of 3) · Handle field with shuffle · Age stepper · "I am" segmented control · "Show me" segmented control · Campus (college email, Verified badge) · Continue
- [ ] Shuffle generates a handle in the app. Uniqueness check (`handles/{handle}`) debounced at 400 ms, reserved in a transaction on Continue.
- [ ] Age stepper, 18+ only
- [ ] I am: Man / Woman / Non-binary · Show me: Men / Women / Everyone
- [ ] Campus email verification unlocks My Campus mode
- [ ] `IdentityViewModel` with `CombineLatest` form validation and a shared `OnboardingDraft`
- [ ] Save progress (`onboardingStep = 2`)

### S3 · Interests and icebreaker (onboarding 2/3) ⬜
**Sections:** nav bar (2 of 3) · interest chips ("Pick 3 to 4", live counter) · icebreaker prompt picker · answer field with a 0/100 counter · approximate-location note · Continue
- [ ] Chips: Music, Late night drives, Movies, Tech, Books, Coffee, Gaming, Travel, Food, Fitness, Art (3 minimum, 4 maximum)
- [ ] Icebreaker prompts from Remote Config, 100-character limit
- [ ] Save progress (`onboardingStep = 3`)

### S3b · Location (onboarding 3/3) 🟡
- [x] Explain why the app needs location, then request "When in use" permission (approximate accuracy by default)
- [x] Store only a 5-character geohash (about 5 km) on the private profile, never coordinates
- [x] "Show people within" slider: 5 · 10 · 25 · 50 km, default 10, saved as `maxDistanceKm` (private)
- [x] Handle a denied permission: Open Settings, or My campus only when the campus is verified
- [x] Set `onboardingComplete = true` → main app; "Skip to the app for now" removed
- [x] Rules v7: geohash and distance checked, `campusVerified` can't be set by the app
- [ ] Publish rules v7 in the Firebase console
- [ ] Test on a device: allow, deny, Settings round trip, Back to S3

### S4 · Match tab 🟡
**Sections:** "Match" title · Nearby / My campus segmented control · pulsing **Start** button · "● 1,284 minds online nearby" · "You show up as…" card · tab bar (Match / Chats with badge / Settings)
- [x] My campus is disabled until the campus is verified
- [x] Presence heartbeat (`presence/{uid}`, every 60 s while the tab is open) and the online count (active in the last 2 min)
- [x] `MatchViewModel`: mode, online count, "You show up as" card, Start (shows "Matching is coming next" until S5)
- [x] `MainTabView` with an unread badge on Chats; Settings is a placeholder with Sign out until S12
- [x] Online count only counts people within the user's `maxDistanceKm` (geohash cells, approximate square)
- [x] A fresh location fix on opening the tab updates the saved cell if the user moved
- [x] Rules v8 for `presence`
- [ ] Publish rules v8 and create the two `presence` indexes (FIREBASE_SETUP.md §5b)
- [ ] Test on two simulators or devices: each sees the other counted

### S5 · Searching ⬜
**Sections:** "Nearby" title · animated radar · "Finding a mind that clicks…" · "Matching on …" · **Cancel**
- [ ] Write your `matchQueue/{uid}` entry, look for a partner (see "Spark plan: what runs where"), and listen on your entry for `matchedWith` in case someone else claims you first
- [ ] Cancel deletes your queue entry. Delete it too when the app goes to the background.
- [ ] About 60 s timeout with a "Try again" state
- [ ] Nearby matches only people each within the other's `maxDistanceKm` (geohash cells covering the radius)

### S6 · Match found (sheet) ⬜
**Sections:** Skip · ✕ · initials avatar with online dot · handle · "~3 km away" pill · their icebreaker · "You both like" chips · request note · reply composer
- [ ] Skip → back to the queue
- [ ] Send creates `requests/{id}` → S7
- [ ] Large-detent sheet

### S7 · Request sent (waiting) ⬜
**Sections:** header (handle, "Request pending", ⓘ) · pinned icebreaker card · your bubble with "Delivered" · "Waiting for … to accept" banner · disabled composer
- [ ] Listen to `requests/{id}.status`. When accepted, switch to the live chat (S10) in place.
- [ ] "Delivered" on the bubble needs delivery receipts (chat engine backlog, Phase 2), scheduled in delivery phase 4.

### S8 · Chats inbox 🟡
**Sections:** "Chats" title · search bar · **Message requests** row with count · conversation rows (initials, handle, preview, time, unread dot, online dot, Campus badge, "Request sent" status)
- [ ] Add the Message requests row and the incoming-requests list
- [ ] Restyle the rows in `ConversationListView` to the new design
- [ ] Local search, debounced
- [ ] Swipe actions: delete, block, mute

### S9 · Incoming request ⬜
**Sections:** header (← Requests, handle, distance) · their icebreaker and shared interests · their message · privacy note · **Block** · **Delete** · **Accept**
- [ ] No read receipt until accepted
- [ ] Accept runs the accept batch → conversation created → S10
- [ ] Delete is silent. Block writes to `blocked` and removes the request.

### S10 · Ongoing chat 🟡
**Sections:** header (unread count, avatar with online dot, handle and distance, ⓘ) · date separators · incoming and outgoing bubbles · typing indicator · "Message" composer
- [ ] Restyle `ChatRoomView` to the new header and bubble design
- [ ] Fix the typing indicator (see the backlog below) and respect the typing and read-receipt settings
- [ ] Paginate message history
- [ ] ⓘ → profile → Report / Block (S11)

### S11 · Report and block (sheet) ⬜
**Sections:** Cancel / "Report" / Submit · reason list (Spam or bot, Harassment, Inappropriate content, Something else) · "Block this person" toggle (on by default) · "Delete this chat" toggle · "They won't be notified" note
- [ ] Write to `reports`. You review reports by hand in the Firebase console.
- [ ] Blocking filters the person out of matching, requests and the inbox
- [ ] Submit is enabled only after a reason is picked

### S12 · Settings 🟡
**Sections:** **You** (Username, Interests and icebreaker, Campus, Match preferences) · **Privacy** (Show approximate distance, Typing indicators, Read receipts, Requests from) · **Account** (Blocked people, Sign out, Delete account) · Version
- [x] Username row (read-only: can't be changed)
- [x] Interests and icebreaker: the S3 screen in editing mode, with Save
- [x] Campus row: "Coming soon" until campus verification exists, then ✓ Verified
- [x] Match preferences: age, I am, Show me, and the "Show people within" distance (5 · 10 · 25 · 50 km)
- [x] Privacy toggles saved at once to `users/{uid}/private/profile.settings`; "My campus only" needs a verified campus
- [ ] The app respects the privacy settings: distance on match cards (S6), typing and read receipts (S10), requests (S7, S9)
- [x] Blocked people list with Unblock (`users/{uid}/blocks`, created by S11)
- [x] Delete account: confirm → Google re-sign-in → delete blocks, private and public profile, presence → delete the Auth account. The username stays reserved.
- [ ] Delete account also removes the user's chats and requests (once S7–S10 exist)
- [x] Sign out (also clears presence)
- [x] Rules v9: settings checked, blocks owner-only, owner can delete their public profile
- [ ] Publish rules v9; build and test in the app

---

## Delivery phases

| Phase | Weeks | Scope |
|---|---|---|
| 1. Setup | 1 | Auth providers, design system, DI and router, S0 |
| 2. Auth and onboarding | 2–3 | S1, S2, S3, S3b, handle reservation and campus rules |
| 3. Matching | 4–5 | S4, S5, S6, matching in the app plus queue rules, presence |
| 4. Requests and chat | 6–7 | S7–S10, request rules and accept batch, local notifications, plus chat engine Phase 1 fixes and delivery receipts (below) |
| 5. Safety and settings | 8 | S11, S12, blocking everywhere, delete account |
| 6. Hardening | 9–10 | Rules tests, App Check, ViewModel tests, empty, error and offline states, accessibility, TestFlight, App Store review (needs report and block) |

---

## Chat engine backlog (existing code)

The original roadmap for the existing chat engine (`FirebaseChatService`, `ChatRoomView`, `ConversationListView`, calls and attachments). S7–S10 are built on it.


### Phase 1: Correctness & Security

Fix bugs users already hit, and close the holes in the Firestore rules.

#### Bugs
- [ ] **Typing indicator disappears after the first pause.** `ChatRoomViewModel` sends "typing" only when the draft goes from empty to non-empty, and the 2-second debounce then clears it for good. Send "typing" again on keystrokes (throttled), and refresh the timestamp so the 6-second staleness filter on other devices doesn't drop it.
- [ ] **Errors show in the wrong chat room.** Every `ChatRoomViewModel` subscribes to the global `errorPublisher`. Tag errors with a conversation ID, or filter them per room.
- [ ] **Message listeners are never removed.** `messageListeners` grows with every room opened. Detach a room's listener on `onDisappear` (or keep only the most recent rooms).
- [ ] **Unanswered calls never become missed.** Calls hidden on the device after 90 seconds stay `ringing` in Firestore. Mark them `missed` on the caller's side (timeout) and on cleanup.
- [ ] **Composite index for the calls query.** `participantIDs` array-contains combined with `status` in likely needs a composite index. Add `firestore.indexes.json` and document it in `FIREBASE_SETUP.md`.

#### Firestore rules (`firestore.rules`)
- [ ] Messages: only the sender can change `text`. Other participants may update only `status` / `readBy` (use `diff().affectedKeys()`).
- [ ] Conversations: participants may update only `unreadCounts`, `typingUserIDs.<own uid>` and the `lastMessage*` fields. `participantIDs` can't be changed after creation.
- [ ] Conversations: validate the shape of new conversations (participant count limit, required fields).
- [ ] Chunks: limit `data.size()` to 512 KB and limit `index`.
- [ ] Calls: only participants may change `status`, and only through valid transitions.

#### Housekeeping
- [ ] Remove the empty `Services/LocationShareManager.swift` (or implement it in Phase 3).
- [ ] Stop tracking `xcuserdata/` and add a `.gitignore`.
- [ ] Replace deprecated APIs: `AVURLAsset.duration` → `load(.duration)`, `copyCGImage` → `image(at:)`.
- [ ] Fix the outdated doc comment on `ConnectionPillView`.

---

### Phase 2: Reliability & Quality

Make presence, delivery and offline behaviour trustworthy, and test the service layer.

- [ ] **Presence:** update `isOnline` and `lastSeenAt` on `scenePhase` changes (background/foreground), not only on sign-out. Show "last seen" in the UI.
- [ ] **Offline sending:** rely on Firestore's offline persistence (writes queue automatically) instead of marking messages `failed` when `NWPathMonitor` reports no network. Keep `failed` for real server rejections.
- [ ] **Attachment retry:** keep failed attachment uploads as local messages and allow retrying them.
- [ ] **Delivered receipts:** set `delivered` when a recipient's listener receives the message. `MessageStatus.delivered` exists but is never used.
- [ ] **Unread counts:** derive them inside a transaction or batch rather than from the local cache in `updateConversationPreview`.
- [ ] **Download integrity:** check the downloaded chunk count against `attachment.chunkCount` before writing the file.
- [ ] **Thread safety:** keep all subject changes in `FirebaseChatService` on the main thread, or move the service to an actor or `@MainActor`.
- [ ] **Tests:**
  - [ ] Unit tests for `FirebaseChatService` against the Firestore Emulator.
  - [ ] Rules tests (`@firebase/rules-unit-testing`) for every rule added in Phase 1.
  - [ ] Typing-indicator regression test.
- [ ] **CI:** build and test on every PR (GitHub Actions with `xcodebuild test`).

---

### Phase 3: Features

- [ ] **Real calls** *(blocked on the chat-features scope decision in Foundation)*: add a media connection (WebRTC, or a hosted SDK) using the existing `calls/{id}` documents for signaling. Right now calls only show the local camera.
- [ ] **Push notifications:** not possible on the Spark plan (needs a server). Local notifications only; see "Spark plan: what runs where".
- [ ] **CallKit** integration for incoming calls *(blocked on the scope decision)*.
- [ ] **Location sharing** (`LocationShareManager`).
- [ ] **Message actions:** reply, edit, delete, reactions.
- [ ] **Message pagination:** load history in pages (`limit(toLast:)`) instead of the full thread (also listed under S10).

---

### Phase 4: Scale (optional)

- [ ] Move attachments from Firestore chunks to Firebase Storage (raises the 10 MB limit and cuts read/write costs) *(blocked on the scope decision)*.
- [ ] Limit typing-indicator writes to reduce Firestore write volume.
- [ ] Clean up abandoned accounts (onboarding never finished) and old call documents. There are no scheduled jobs on Spark, so do it by hand in the console, or let the app delete its own stale call documents.
- [ ] Add Crashlytics and Analytics.
