# Pulsechat v2: Implementation Plan

How we take the current `PulseChat` codebase to the product in [DESCRIPTION.md](DESCRIPTION.md), using the system in [DESIGN.md](DESIGN.md).

**Status:** not started · **Target:** iOS 17+, SwiftUI, Firebase · **Builds:** done by the developer in Xcode. Each phase ends in a buildable, runnable state.

---

## 1. Approach

- **Rework the existing app, don't start over.** Keep the Firebase setup, the MVVM + Combine structure, `ChatServiceProtocol` and the stand-in backend used by the tests (`TestChatServiceStub`). Replace the screens, data model and security rules.
- **Hide features the design doesn't include, don't delete them.** Groups, calls and attachments are hidden from the UI until Decision B is made (§2).
- **One phase at a time.** Each phase has a clear goal, a task list and acceptance criteria. View models get unit tests against the stub backend.
- **Privacy is enforced by the backend.** Anything the spec says is "never shown" must be unreadable by other users at the Firestore rules level, not just hidden in the UI.

---

## 2. Open decisions

| # | Decision | Recommendation | Blocks |
|---|---|---|---|
| **A** | Firebase plan: Spark (free, no server code) or Blaze (pay-as-you-go, Cloud Functions) | **Blaze + Cloud Functions with a budget alert.** On Spark, matching runs on each phone, so other users' age, gender and preferences would be readable. That breaks the privacy promise. Functions also give reliable account deletion, report review and push notifications. | Phase 2, 4, 5 |
|  | | **Decided 2026-12-20: Spark for now.** Presence (`presence/{uid}`: a ~5 km cell and a time) is readable by signed-in users so the phone can count. Revisit before matching (S5) stores private preferences. | |
| **B** | Groups, attachments and calls: remove, or keep as features unlocked after a request is accepted | Remove groups and calls. Remove photo and video sharing to honor "No photos, ever". Possibly keep voice notes after acceptance. | Phase 0 cleanup, Phase 3 |
| **C** | Third onboarding step | A location permission screen (assumed below) | Phase 1 |
| **D** | Allowed campus email domains at launch | A list supplied by the product owner, stored in Firestore config | Phase 1 |
| **E** | Wordmark: "Pulsechat" or "PulseChat" | Follow the design ("Pulsechat") | Phase 0 |
| **F** | Do requests expire? Can skipped matches reappear? | Requests expire after 7 days. Skipped users are excluded for 24 hours. | Phase 2, 3 |

---

## 3. Target architecture

### 3.1 Folder layout

```
PulseChat/
├── App/                PulseChatApp, RootView (onboarding vs. tabs)
├── DesignSystem/       DS.swift (tokens), Components/ (Chip, Avatar, Bubble, Composer,
│                       IcebreakerCard, Badge, Pill, FlowLayout, RadarView)
├── Models/             Profile, Interest, Icebreaker, Match, Conversation, Message, Report
├── Services/
│   ├── AuthService             Apple / Google / campus email link
│   ├── ProfileService          public + private profile (the username is claimed by AuthService)
│   ├── LocationService         coarse geohash only (fills the empty LocationShareManager)
│   ├── MatchService            queue, online counts, match events
│   ├── ChatService             conversations, requests, messages, typing, receipts
│   └── SafetyService           report, block, delete account
├── Features/
│   ├── Onboarding/     SignIn, Identity, Interests, LocationPermission
│   ├── Match/          MatchView, SearchingView, MatchFoundSheet
│   ├── Chats/          InboxView, RequestsView, ChatView, RequestThreadView
│   ├── Safety/         ReportSheet, BlockedListView
│   └── Settings/       SettingsView + detail screens
└── Resources/
```

Each service sits behind a protocol, as `ChatServiceProtocol` does today, so view models can be tested with stubs.

### 3.2 Firestore data model

```
usernames/{username}                { uid, createdAt }                         // uniqueness; no email
accounts/{uid}                      { username, createdAt }                    // owner-only, one per account
users/{uid}                         PUBLIC: username, displayName (= username), interests[], icebreaker{promptID, answer},
                                    geohash5, campusID?, isOnline, lastSeenAt,
                                    settings{showDistance, typingIndicators, readReceipts, requestsFrom}
users/{uid}/private/profile         PRIVATE (owner only): age, gender, showMe, email, campusEmail,
                                    campusVerified, createdAt
users/{uid}/blocks/{blockedUID}     { createdAt }                              // owner only
matchQueue/{uid}                    mode, geohash5|campusID, interests[], gender, showMe, ageBand,
                                    createdAt                                  // owner write; read by Functions only
matches/{matchID}                   participantIDs[], sharedInterests[], distanceBand, mode,
                                    createdAt, skippedBy[]
conversations/{id}                  participantIDs[], state: pending|active|declined,
                                    requesterID, matchID, lastMessage*, unreadCounts{}, typing{},
                                    campus: bool, createdAt, acceptedAt?
conversations/{id}/messages/{mid}   senderID, text, timestamp, readBy[]
reports/{id}                        reporterID, reportedID, conversationID, reason, createdAt
                                    // create-only for clients; read by admins/Functions only
config/app                          interests[], prompts[], campusDomains{domain: campusID}
```

### 3.3 Security rule invariants

- No client can read another user's `private/*`, `blocks/*` or `matchQueue/*` documents, or any `reports` document.
- `users/{uid}` can be written only by its owner. `username` and `displayName` must equal the username in `accounts/{uid}`, which can never change.
- **Pending conversation:** the `requesterID` user can create exactly one message, and only the other participant can set `state` to `active` or `declined`.
- **Active conversation:** both participants can create messages. No one can edit another user's message text. Only the `readBy` field may be updated, and only with the user's own ID.
- `participantIDs` can't change after creation.
- No request or conversation can be created between users where either has blocked the other. Functions check this, and the rules check it where possible.

---

## 4. Phases

Sizes: **S** is under 1 day, **M** is 1–3 days and **L** is 3–5 days, for one developer.

### Phase 0: Foundations
**Goal:** the new app frame on the design system, with the bugs we already know about fixed.

| # | Task | Size | Files |
|---|---|---|---|
| 0.1 | Brand colors in the asset catalog (Any and Dark), `AccentColor` set to `#6D28D9` | S | `Assets.xcassets` |
| 0.2 | `DS.swift` with color, spacing, radius, avatar and motion values | S | `DesignSystem/DS.swift` |
| 0.3 | Components: `InterestChip`, `FlowLayout`, `InitialsAvatar` (S/M/L + online dot), `CountBadge`, `StatusPill`, `CampusPill`, `IcebreakerCard`, `MessageBubble` (tail corner), `ComposerBar` (normal/locked/request-actions) | L | `DesignSystem/Components/*` |
| 0.4 | `RootView`: onboarding flow vs. `TabView` (Match, Chats, Settings) with placeholder screens | S | `App/` |
| 0.5 | Fix: offline failed messages are wiped by the next snapshot. Merge in local failed messages instead of replacing the list. | S | `FirebaseChatService` |
| 0.6 | Fix: message listeners leak. Remove the listener when leaving a chat. | S | `FirebaseChatService` |
| 0.7 | Fix: thread safety. Make the services `@MainActor` and move only file and network work off the main thread. | M | Services |
| 0.8 | Hide groups, calls and attachments from the UI (pending Decision B) | S | Views |
| 0.9 | Previews for every component, in light and dark mode | S | Components |

**Done when:** the app launches into a tab bar using the new colors, every component renders in previews, and the existing tests pass.

### Phase 1: Onboarding and identity
**Goal:** a new user signs in, completes three steps and lands on the Match tab.

| # | Task | Size |
|---|---|---|
| 1.1 | `AuthService`: Sign in with Apple, plus Google sign-in (official GoogleSignIn SDK). Apple's App Store rules require Apple sign-in when Google is offered, so the Sign in screen needs an extra button. | M |
| 1.2 | Sign in screen (screen 1) | S |
| 1.3 | Choose a username (right after Google sign-in): live availability check, reserved names, and a transaction that claims `usernames/{name}` + `accounts/{uid}` and sets the public name | M |
| 1.4 | Identity form (screen 2): age picker with 18+ gate, I am / Show me segmented controls | M |
| 1.5 | Campus verification: an email link to the college address, a domain check against `config/app.campusDomains`, and the Verified state | M |
| 1.6 | Interests and icebreaker (screen 3): chips capped at 4 with counter, prompt menu, 100-character answer with counter | M |
| 1.7 | Step 3: location permission explainer and `LocationService` (coarse geohash only; exact coordinates never stored) | M |
| 1.8 | Write the public and private profile records, and resume onboarding if the app is quit partway through | M |
| 1.9 | Security rules for `users`, `private`, `usernames`, `accounts` and `config` | S |
| 1.10 | Tests for the onboarding view model: validation, chip cap, character counter, age gate | S |

**Done when:** a fresh install can complete onboarding, the username is unique, another account can't read the private profile (checked in the rules emulator), and relaunching goes straight to the tab bar.

### Phase 2: Matching *(needs Decision A)*
**Goal:** Start → Searching → Match found → first message.

| # | Task | Size |
|---|---|---|
| 2.1 | Match tab (screen 4): large title, Nearby / My campus, "You show up as" card | S |
| 2.2 | `RadarView`: discs, pulsing rings, Searching state with orbiting dots, Reduce Motion fallback | M |
| 2.3 | Online counts for the selected mode (Firestore count queries, refreshed every 30 s) | S |
| 2.4 | `MatchService.join/leave queue`: write `matchQueue/{uid}`, clear it on Cancel or when the app goes to the background | S |
| 2.5 | **Cloud Function `pairQueue`:** on a new queue entry, find a compatible partner. Compatible means the same area (geohash5 + neighbors) or campus, mutual gender preferences, and at least one shared interest, preferring more overlap. The function creates `matches/{id}` and removes both queue entries in a single transaction. | L |
| 2.6 | Searching screen (screen 5) that listens for the user's match document, with a timeout and a "no one nearby" state | S |
| 2.7 | Match found sheet (screen 6): avatar, distance band, icebreaker, shared chips, Skip, reply box | M |
| 2.8 | Sending a reply creates `conversations/{id}` with `state: pending` and the first message | S |
| 2.9 | Skip records the skip and excludes that user for 24 hours (Decision F) | S |
| 2.10 | Tests: matching rules in the Functions unit tests; Match view model with the stub | M |

**Done when:** two simulators in the same area are matched within seconds and see each other's username, distance band and shared interests, but never age, gender or preferences.

### Phase 3: Requests and chats
**Goal:** the full request → accept → chat flow.

| # | Task | Size |
|---|---|---|
| 3.1 | Conversation `state` model and rules (one message while pending; only the recipient can accept or decline) | M |
| 3.2 | Inbox (screen 8): search, Message requests row with count, rows with Campus pill, unread dot, "You:" prefix, "Request sent", relative timestamps | M |
| 3.3 | Requests list and incoming request thread (screen 9): context card, Block / Delete / Accept, accepted confirmation | M |
| 3.4 | Outgoing request thread (screen 7): pinned icebreaker, Delivered, waiting pill, locked message box | S |
| 3.5 | Ongoing chat (screen 10): avatar title with distance, unread count on the back button, day separators, bubble spacing, typing indicator, ⓘ chat info | M |
| 3.6 | Read receipts and typing indicators applied both ways according to each user's settings | S |
| 3.7 | "Seen" privacy: the sender isn't told the request was seen until it's accepted (no `readBy` writes while pending) | S |
| 3.8 | Requests expire after 7 days (Function, Decision F) | S |
| 3.9 | Tests: inbox grouping and sorting, request state changes, locked message box | M |

**Done when:** A sends a request, B sees it under Message requests, B accepts, and both can chat. Before B accepts, A can't send a second message, and the rules emulator test confirms this.

### Phase 4: Safety and Settings
| # | Task | Size |
|---|---|---|
| 4.1 | Report sheet (screen 11): reasons, Block toggle (on by default), Delete chat toggle, Submit | M |
| 4.2 | Blocking: `blocks` subcollection, rules, removal from matching and requests, hide the conversation | M |
| 4.3 | Settings (screen 12): You / Privacy / Account sections and their detail screens (edit interests and icebreaker, match preferences, requests from) | M |
| 4.4 | Blocked people list with unblock | S |
| 4.5 | Delete account: confirmation, then a Function that removes the profile, username, queue entry and messages, then signs the user out | M |
| 4.6 | Basic report review: reports go to a private collection, with an email or Slack alert from a Function | S |

**Done when:** a blocked user can't match with, request or find the user who blocked them, and a deleted account leaves no readable data behind.

### Phase 5: Polish and release
| # | Task | Size |
|---|---|---|
| 5.1 | Dark mode pass using the proposed values in DESIGN.md §2.5 | S |
| 5.2 | Accessibility: Dynamic Type up to AX5, VoiceOver labels, Reduce Motion, Bold Text, 44 pt hit targets | M |
| 5.3 | Haptics and empty states | S |
| 5.4 | Push notifications through FCM and APNs for a new request, an accepted request and a new message (Function) | M |
| 5.5 | Mark users offline when the app goes to the background or is quit (fixes the "online forever" bug) | S |
| 5.6 | Security rules test suite in the Firebase emulator, run in CI | M |
| 5.7 | App Store preparation: user-generated-content requirements (report, block, contact), privacy nutrition labels, age rating, final logo and assets | M |

---

## 5. What happens to existing code

| Existing | Action |
|---|---|
| `FirebaseChatService` | Split into `AuthService`, `ProfileService`, `ChatService` and `SafetyService`. Reuse the listener and optimistic-send logic. |
| `SessionViewModel`, `LoginView` | Replaced by the onboarding flow |
| `ConversationListView` / view model | Replaced by the Inbox. Reuse the search and filtering pipeline. |
| `ChatRoomView` / view model | Restyled into `ChatView`. Reuse the scroll and typing logic. |
| `CallView`, `VoiceRecorder*`, `AttachmentPackager`, `MediaPickers`, `MediaSendPreviewSheet` | Hidden in Phase 0. Removed or kept per Decision B. |
| `LocationShareManager.swift` (empty) | Replaced by `LocationService` |
| `User.avatarColorHex`, color palette | Removed. All avatars use violet on violet-100. |
| `firestore.rules` | Rewritten to the invariants in §3.3 |
| `PulseChatTests` | Kept and updated as each feature is replaced. The stub backend is extended for the new protocols. |

---

## 6. Testing strategy

- **Unit:** every view model, tested against protocol stubs for validation, state changes and formatting such as timestamps and distance bands.
- **Security rules:** Firebase emulator tests for every invariant in §3.3, in particular that private data is unreadable and that pending conversations allow only one message.
- **Functions:** unit tests for pairing compatibility, request expiry and account deletion.
- **Manual:** two-simulator scripts at the end of each phase (match, request, accept, chat, block, delete).

---

## 7. Risks

| Risk | Mitigation |
|---|---|
| Few users means no matches | Fallback copy ("No one nearby right now. Try My campus."), widening the radius, showing the online count up front |
| Location privacy (narrowing down a user's position by repeated searches from different spots) | Store only geohash5, round distances to bands (~1, ~3, ~5, ~10+ km), never return a raw distance |
| Abuse and harassment | One message per request, one-tap report and block, block on by default when reporting, report alerts |
| Firebase cost on Blaze | Budget alert, count queries instead of reading lists, paged message history |
| App Store rejection | Sign in with Apple, reporting, blocking and contact info for user-generated content, 18+ gate, accurate privacy labels |
