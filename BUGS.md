# Auth Flow: Bug Report

**Scope:** splash, sign-in, username and routing code added in PR #1 (`09bc747`, "S0 splash and S1 sign-in"), plus the existing chat code it depends on.
**Method:** code and security-rules review. Nothing was built or run, so the reproduction steps describe expected behavior from the code and still need confirming on a device.
**Date:** 2026-12-19

## 0. Status

**Decision:** one unique, user-typed username, chosen right after Google sign-in, is the user's only and public name. Google is the only way to sign in. The generated handle from `fb0e00e` was removed from S2.

| Bug | Status | How |
|---|---|---|
| BUG-01 | ✅ Fixed | `usernames/{name}` holds only `{uid, createdAt}`; reading needs sign-in. |
| BUG-02 | ✅ Fixed | No email/password accounts, so nothing to verify or squat before verification. |
| BUG-03 | ✅ Fixed | "Choose a username" asks for the username only. No password. |
| BUG-04, BUG-05 | ✅ Fixed (`fb0e00e`) | Onboarding on; S2 is a real screen. |
| BUG-06 | ✅ Fixed | Email/username + password, Create account, Verify email and Forgot password removed. |
| BUG-07 | ✅ Fixed | The username field starts empty. |
| BUG-09 | ✅ Fixed | Anonymous leftovers count as signed out; any account without a username goes to "Choose a username". |
| BUG-10 | ✅ Fixed | The username claim creates `users/{uid}`; S2 writes only the private profile. |
| BUG-11 | ✅ Fixed | A retry that hits an earlier, different name shows that name instead of silently keeping it. |
| BUG-12 | ✅ Decided | User-typed username; the design's `QuietComet_42` is sample data. |
| BUG-13 | ✅ Gone | No email accounts to collide with. |
| BUG-15 | ✅ Fixed (`d0adcb1`) | Sign-in calls the router directly. |
| BUG-08, 14, 16, 17 | Open | Home is still the old chat list (Phase 2). |
| BUG-18, 19 | Open | Dormant / plan. |

**New since `fb0e00e`:**
- 🟡 **Skip to the app for now** (onboarding placeholder) is held only in memory, so relaunching sends the user back to onboarding. Remove it before release.
- 🟢 The age field is a menu with 82 rows; the design shows a stepper.
- ✅ Re-saving S2 after onboarding no longer resets the onboarding progress.
- ✅ The public profile rule now requires `username` and `displayName` to equal the claimed username, so nobody can show a different name.

---

## 1. The intended flow vs. what the code does

**Intended:**

```
Splash ──► Google sign-in ──► Choose a unique username ──► Onboarding questions ──► Home
```

The username is the user's **only** identity: chosen once after Google sign-in, unique across the app, and shown publicly wherever the design says "handle".

**Implemented:**

```
Splash ──┬─► Sign in ──┬─► Continue with Google ──► "Finish setting up" (username AND password)
         │             │                                         │
         │             └─► Sign in with email or username        ▼
         │                   ├─► Create account ──► Verify your email
         │                   └─► Forgot password                 │
         │                                                       ▼
         └──────────────────────────────────────────► Old nickname screen (LoginView)
                                                                 │
                                    (onboarding switched off) ───┘
                                                                 ▼
                                                   Old chat list (ConversationListView)
```

The three biggest differences:
- The app has a full **email/password** system: email/username sign-in, Create account, Verify email and Forgot password. It isn't part of the intended flow, and it is the source of the critical bugs below.
- Google users are **forced to create a password**.
- After the username, users go to the **old nickname screen** instead of onboarding. Then they land on the **old chat list**, which lists every user, instead of Home.

---

## 2. Summary

| ID | Severity | Title |
|---|---|---|
| [BUG-01](#bug-01--anyone-can-read-any-users-email-from-their-username) | 🔴 Critical | Anyone can read any user's email from their username |
| [BUG-02](#bug-02--usernames-can-be-squatted-and-accounts-pre-hijacked-before-email-verification) | 🔴 Critical | Usernames can be squatted, and accounts pre-hijacked, before email verification |
| [BUG-03](#bug-03--google-users-are-forced-to-create-a-password) | 🟠 High (flow) | Google users are forced to create a password |
| [BUG-04](#bug-04--after-the-username-users-go-to-the-old-nickname-screen-not-onboarding) | 🟠 High (flow) | After the username, users go to the old nickname screen, not onboarding |
| [BUG-05](#bug-05--turning-onboarding-on-leads-to-a-dead-end) | 🟠 High (flow) | Turning onboarding on leads to a dead end |
| [BUG-06](#bug-06--email-and-password-sign-in-paths-exist-that-the-flow-doesnt-include) | 🟠 High (flow) | Email and password sign-in paths exist that the flow doesn't include |
| [BUG-07](#bug-07--the-username-is-pre-filled-from-the-users-real-google-name) | 🟠 High (privacy) | The username is pre-filled from the user's real Google name |
| [BUG-08](#bug-08--home-is-the-old-chat-list-which-shows-every-user) | 🟠 High (flow and privacy) | "Home" is the old chat list, which shows every user |
| [BUG-09](#bug-09--users-from-the-previous-build-get-stuck-on-finish-setting-up) | 🟢 Low (testers only) | Users from the previous build get stuck on "Finish setting up" |
| [BUG-10](#bug-10--onboarding-progress-is-lost-if-the-public-profile-doesnt-exist-yet) | 🟡 Medium (latent) | Onboarding progress is lost if the public profile doesn't exist yet |
| [BUG-11](#bug-11--retrying-with-a-different-username-silently-keeps-the-first-one) | 🟡 Medium | Retrying with a different username silently keeps the first one |
| [BUG-12](#bug-12--username-format-doesnt-match-the-designs-handle) | 🟡 Medium | Username format doesn't match the design's handle |
| [BUG-13](#bug-13--google-sign-in-shows-a-generic-error-when-an-email-account-exists) | 🟡 Medium | Google sign-in shows a generic error when an email account exists |
| [BUG-14](#bug-14--the-previous-users-nickname-is-pre-filled-for-the-next-user) | 🟢 Low | The previous user's nickname is pre-filled for the next user |
| [BUG-15](#bug-15--signing-in-again-with-the-same-account-can-do-nothing) | 🟢 Low | Signing in again with the same account can do nothing |
| [BUG-16](#bug-16--the-app-can-still-create-anonymous-users) | 🟢 Low | The app can still create anonymous users |
| [BUG-17](#bug-17--users-stay-online-after-signing-out) | 🟢 Low | Users stay "online" after signing out |
| [BUG-18](#bug-18--campus-email-link-would-sign-into-a-separate-account) | ⚪ Dormant | Campus email link would sign into a separate account |
| [BUG-19](#bug-19--the-roadmap-plans-to-expose-age-and-gender-to-other-users) | ⚪ Plan | The roadmap plans to expose age and gender to other users |

**Severity:**
- 🔴 Must fix before any real user signs up.
- 🟠 Breaks the intended flow or a product promise.
- 🟡 Wrong behavior in specific cases.
- 🟢 Minor.
- ⚪ Not active yet, but will be once that feature is switched on.

---

## 3. Bugs in detail

### BUG-01 · Anyone can read any user's email from their username
**Severity:** 🔴 Critical · **Area:** security rules and data model

**Where**
- `firestore.rules:29-30`: `match /usernames/{username} { allow get: if true; ... }`
- `PulseChat/Services/AuthService.swift:587-591`: each `usernames/{name}` document stores `{ uid, email, createdAt }`.
- `firestore.rules:14-15`: `users/{uid}` can be read, and the collection listed, by any signed-in user.
- `PulseChat/App/AppRouter.swift:83-88`: the nickname screen is pre-filled with the Firebase display name.
- `AuthService.swift:534` and `:642`: the Firebase display name is set to the username.

**What happens**
1. `usernames/{name}` can be read by **anyone, without signing in**. Only the project's public API key is needed, and it ships inside the app.
2. Each of those documents contains the account's **email address**.
3. The public display name in `users/{uid}` defaults to the login username, because the nickname screen is pre-filled with it.

So an attacker can collect the email of every user:

**Steps to reproduce**
1. Sign in with any account.
2. List `users` and collect every `displayName`.
3. For each one, read `usernames/{displayName.lowercased()}` and take its `email` field.

Even without step 2, anyone can check guessed usernames and get the emails back.

**Why it matters**
- It breaks the core promise: *"Your name and emails stay private."*
- It makes the claim in the `sendPasswordReset` comment untrue: *"can't be used to find out who has an account"*.
- Emails tied to an anonymous dating app are sensitive personal data.

**Fix**
- The `email` field exists only to support **username + password sign-in**, which the intended flow doesn't have (see BUG-06). Remove that sign-in path, then:
  - Stop writing `email` to `usernames/{name}`. Store only `{ uid, createdAt }`.
  - Restrict reads: `allow get: if isSignedIn();`. The availability check can run after Google sign-in, because the username step comes after it.
  - The `usernames` documents already written (with emails in them) are test data. Delete them in the reset in [§4a](#4a-test-data-reset).
- Don't use the login username as a hidden default for the public name. Use one identity on purpose (see BUG-12).

---

### BUG-02 · Usernames can be squatted, and accounts pre-hijacked, before email verification
**Severity:** 🔴 Critical · **Area:** account creation, security rules

**Where**
- `AuthService.swift:515-551` (`createUserAndReserveUsername`): the username is claimed right after `createUser`, before the email is verified.
- `firestore.rules:31-49`: the `usernames` and `accounts` create rules never check `request.auth.token.email_verified`.
- `firestore.rules:34-35`: the rules allow `update` and `delete` on neither collection, so a claimed name is **never released**.
- `ROADMAP.md`, S1 section: says this was intentional (*"not for `usernames`, which is claimed before verification"*).

**What happens**
1. **Username squatting.** Anyone can create accounts with throwaway or fake emails and permanently reserve as many usernames as they like. A short script against the Firebase REST API, with no app needed, could take every good name. The rules forbid deleting them, so they never come back.
2. **Account pre-hijacking.** An attacker creates an account with a victim's email, say `victim@gmail.com`, and picks a username. Later the victim signs in with Google:
   - For Gmail addresses, Firebase usually treats Google as authoritative and removes the unverified password, so the victim gets the account. But the **attacker's chosen username stays on it permanently**, and could be offensive.
   - For other domains, the victim gets "email already in use" and can't sign up with Google at all.
3. **The email-verification gate exists only in the app.** "Verify your email" is enforced by app routing alone. No rule checks `email_verified`, so a modified or scripted client can skip it.

**Steps to reproduce (squatting)**
1. Create account with username `alex` and email `nobody@example.com`. Never verify the email.
2. From another device, try to create or claim `alex`: it's taken, permanently.

**Fix**
- In the intended flow (Google only), every account has a verified email. Turn off the Email/Password provider in Firebase and remove the code (BUG-06). This removes the unverified path entirely.
- Defend in the rules anyway. Add this to `usernames`, `accounts`, `users` and every write rule:
  ```
  request.auth.token.email_verified == true
  && request.auth.token.firebase.sign_in_provider == 'google.com'
  ```
- Decide how usernames are released, for example when an account is deleted. Without that, a deleted user's name is burned forever.

---

### BUG-03 · Google users are forced to create a password
**Severity:** 🟠 High (flow) · **Area:** routing, account setup

**Where**
- `PulseChat/Services/LaunchService.swift:76-92`: `needsPassword` is true for any account without the email/password provider. That covers **every** Google user.
- `PulseChat/Features/Splash/SplashViewModel.swift:59-65`: an incomplete `AccountSetupNeeds` sends the user to account setup.
- `PulseChat/Features/SignIn/AccountSetupView.swift:25` and `:47-71`: the screen titled "Finish setting up" asks for a **password + confirm** next to the username.
- `AuthService.swift:653-677`: links an email/password credential to the Google account.

**What happens**

After Google sign-in, the user must pick a username **and** create an 8+ character password before going on. The intended flow has only the username step.

**Why it matters**
- It adds friction the flow doesn't have.
- It adds a second way into every Google account (a password), which brings phishing and credential-stuffing risk.
- It's the only reason the username → email lookup (BUG-01) exists.

**Fix**
- Drop `needsPassword` from `AccountSetupNeeds` and the launch check.
- Turn "Finish setting up" into a **username-only** step: title "Choose a username", no password section, no password copy.
- Remove the password part of `completeAccountSetup`, and simplify the method to `claimUsername(_:)`.

---

### BUG-04 · After the username, users go to the old nickname screen, not onboarding
**Severity:** 🟠 High (flow) · **Area:** routing, feature flags

**Where**
- `PulseChat/App/DIContainer.swift:7`: `var onboardingEnabled: Bool = false`.
- `SplashViewModel.swift:100-103`: with the flag off, no profile leads to `.profileSetup`.
- `PulseChat/App/PulseChatApp.swift:61-63`: `.profileSetup` shows `LoginView`, the old "pick a nickname and avatar color" screen.

**What happens**

Splash → Google → username (+ password) → **nickname + avatar color screen** → old chat list. The user is asked for a *second* name right after choosing a username. The design has no avatar colors either.

**Fix**
- Replace `.profileSetup` and `LoginView` with the onboarding flow. Don't keep both.
- Remove the `onboardingEnabled` flag once onboarding exists. Until then, BUG-05 applies.

---

### BUG-05 · Turning onboarding on leads to a dead end
**Severity:** 🟠 High (flow) · **Area:** onboarding

**Where**
- `PulseChat/Features/Onboarding/OnboardingPlaceholderView.swift`: only shows "Onboarding *n* of 3 … isn't built yet" and a **Sign out** button.

**What happens**

With `onboardingEnabled = true`, every new user ends on a placeholder screen whose only action is Sign out. With it `false`, BUG-04 applies. **Neither setting gives the intended flow.**

**Fix**

Build the onboarding screens (identity → interests and icebreaker → location) and route to Home when they're complete. Until then, keep the flag off in all builds given to testers.

---

### BUG-06 · Email and password sign-in paths exist that the flow doesn't include
**Severity:** 🟠 High (flow) · **Area:** sign-in screen, auth service

**Where**
- `PulseChat/Features/SignIn/SignInView.swift:71-81`: the "Sign in with email or username" button opens `EmailSignInView` (`:115` onward).
- `CreateAccountView` / `CreateAccountViewModel`, `VerifyEmailView` / `VerifyEmailViewModel`, and the Forgot password sheet.
- `AuthService.swift:288-378`: `signIn(identifier:password:)`, `createAccount`, `sendPasswordReset`, `resolveEmail`.
- `AppRoute.verifyEmail`, plus the `needsEmailVerification` checks in `SplashViewModel` and `LaunchService`.
- `FIREBASE_SETUP.md:10`: tells you to enable the Email/Password provider.

**What happens**

The sign-in screen offers a second route with its own account creation, verification and password reset. That's about 900 lines of code and tests outside the intended flow. It directly causes BUG-01 and BUG-02, and the "accounts exist" conflicts in BUG-13.

The design's sign-in screen also had "Use campus email" (meant for campus verification). The PR replaced it with "Sign in with email or username".

**Fix**
- Remove the email/username button and the email sign-in screen, Create account, Verify email, Forgot password, and the `.verifyEmail` route.
- Turn off the **Email/Password** provider in the Firebase console. Removing the UI is not enough: the Firebase API would still allow it.
- Remove the related tests in `SignInViewModelTests.swift`.

---

### BUG-07 · The username is pre-filled from the user's real Google name
**Severity:** 🟠 High (privacy) · **Area:** username step

**Where**
- `PulseChat/Features/SignIn/AccountSetupViewModel.swift:34-40`: *"Start from the account's name when it makes a valid username, e.g. 'sai.sree'"*. The Google display name is turned into `first.last`.
- `AppRouter.swift:84-87`: also pre-fills the nickname screen from the Firebase display name.

**What happens**

A user named "Priya Sharma" is offered the username `priya.sharma`. Many will just tap Continue. Their real name then becomes their public identity, possibly also their public nickname, in an app that promises *"No real names"*.

If the display-name update after claiming (`AuthService.swift:641-643`, completion ignored) fails, the nickname screen is pre-filled with the **real Google name** instead.

**Fix**
- Never use the Google profile name. Suggest a random handle instead (the design's shuffle button with `AdjectiveNoun_NN`), or leave the field empty.
- Don't copy Google's display name into anything public.

---

### BUG-08 · "Home" is the old chat list, which shows every user
**Severity:** 🟠 High (flow and privacy) · **Area:** routing, chat

**Where**
- `PulseChatApp.swift:69-71`: `.main` shows `ConversationListView`.
- `FirebaseChatService.swift:157` and `:609`: `attachUsersListener` loads **every** `users` document.
- `ConversationListView.swift:123`: the New Conversation sheet lists everyone with their online status.

**What happens**

After sign-in, users land on the old chat list. They can browse every registered user and message anyone directly. This skips matching and the request/accept flow, and shows the whole user base.

**Fix**
- Route `.main` to the new Home (the tab bar with Match, Chats and Settings).
- Remove the all-users listener and picker, as `ROADMAP.md` already plans.
- Tighten `users` read rules so documents can't be listed.

---

### BUG-09 · Users from the previous build get stuck on "Finish setting up"
**Severity:** 🟢 Low (only test accounts exist) · **Area:** launch, existing users

**Where**
- `SplashViewModel.swift:53-70` and `LaunchService.swift:76-92`: an **anonymous** Firebase user (from the old nickname app) has no `accounts/{uid}` document, so they are sent to account setup.
- `AuthService.swift:617-619`: `guard let user = Auth.auth().currentUser, let email = user.email else { return Fail(.failed("Not signed in.")) }`.

**Steps to reproduce**
1. Install the previous build and sign in with a nickname (anonymous auth).
2. Update to this build and launch it.
3. You land on "Finish setting up". Tapping Continue shows *"Something went wrong. Please try again."* every time. The only way out is "Use a different account".

**Decision:** all existing accounts, chats and data are test data from earlier versions and can be deleted (confirmed 2026-12-19). No migration is needed.

**Fix**
1. **In the app:** at launch, if `Auth.auth().currentUser?.isAnonymous == true`, sign out and show Google sign-in. Testers' phones still hold anonymous sessions after the data is wiped, so this check is still needed.
2. **Wipe the test data** (see [§4a](#4a-test-data-reset)).
3. **Turn off** the Anonymous provider in Firebase Authentication.

---

### BUG-10 · Onboarding progress is lost if the public profile doesn't exist yet
**Severity:** 🟡 Medium (latent, triggers once onboarding is built) · **Area:** launch

**Where**
- `LaunchService.swift:103-106`: if `users/{uid}` doesn't exist, the result is `nil` **before** `users/{uid}/private/profile` is read.
- `SplashViewModel.swift:101-102`: `nil` means start at `.onboarding(.identity)`.

**What happens**

Onboarding progress (`onboardingStep`) is saved in the private profile. Firestore subcollections can exist without their parent document. So if onboarding writes the private profile first and creates the public `users/{uid}` only at the end, any restart mid-onboarding sends the user back to **step 1**, whatever step was saved.

**Fix**

Read the private profile whether or not the public one exists. Or create `users/{uid}` at the username step, before onboarding starts.

---

### BUG-11 · Retrying with a different username silently keeps the first one
**Severity:** 🟡 Medium · **Area:** username step

**Where**
- `AuthService.swift:632-646`: `.alreadyHasUsername` is treated as success.
- `AccountSetupViewModel.swift`: the username field stays editable after a failed save.

**What happens**
1. The user enters `nightowl`. The claim commits on the server, but the app gets an error, for example from the password step or a dropped connection.
2. The user changes the field to `nightowl_17` and taps Continue again.
3. `claimUsername` reports `.alreadyHasUsername`, which is treated as success. Setup finishes and the user believes they're `nightowl_17`, but the account is **`nightowl`**. The Firebase display name was set to the first name too.

**Fix**

On `.alreadyHasUsername`, read `accounts/{uid}.username` and show it ("Your username is nightowl"). Or lock the field once a claim has gone through.

---

### BUG-12 · Username format doesn't match the design's handle
**Severity:** 🟡 Medium · **Area:** identity model · **Decision:** a unique username typed by the user is the one and only identity (confirmed 2026-12-19)

**Where**
- `AuthService.swift:463-465` and `firestore.rules:33`: usernames must match `^[a-z0-9_.]{3,20}$`, lowercase only.
- `DESIGN.md` / `DESCRIPTION.md`: the public **handle** is generated as `AdjectiveNoun_NN` with a shuffle button, for example `QuietComet_42`, which includes uppercase.
- `ROADMAP.md`: plans a **separate** `handles/{handle}` collection on top of `usernames/`.

**What happens**

The code is heading towards **two identifiers per user**: a typed login username and a generated public handle. The intended flow has one username step. The two formats also conflict: `QuietComet_42` is rejected by the username rules.

**Fix**

The confirmed model is one unique username, typed by the user after Google sign-in and used as the public name everywhere. To apply it:
- **Keep `usernames/{name}` as the only uniqueness record.** Drop the separate `handles/` collection from `ROADMAP.md`.
- **Keep the current format** (`^[a-z0-9_.]{3,20}$`, stored lowercase). It already rejects case-only duplicates such as `NightOwl` vs `nightowl`. If mixed case is wanted for display, store the display form separately and keep the lowercase form as the unique document ID.
- **Add rules the current regex lacks.** Block names that start or end with `.` or `_`, and repeated `..`. Reserve words such as `admin`, `support`, `pulsechat` and `moderator`. Add a basic profanity block list.
- **Use the username as the public name.** Write it to the public profile (`users/{uid}`). Remove the separate nickname (`LoginView`, `displayName` input) and the shuffle/generated-handle idea.
- **Update `DESIGN.md` and `DESCRIPTION.md`.** They still describe a generated `AdjectiveNoun_NN` handle with a shuffle button on the identity step. The username now comes from its own step after sign-in, so the identity step loses its handle row.

---

### BUG-13 · Google sign-in shows a generic error when an email account exists
**Severity:** 🟡 Medium (goes away with BUG-06) · **Area:** Google sign-in

**Where**
- `AuthService.swift:718-743`: `authError(from:)` doesn't handle `.accountExistsWithDifferentCredential`, so it falls into the generic `.failed`.
- `AuthService.swift:44` (the `.emailInUse` message) tells users to "Sign in with Google".

**What happens**

Someone made an email/password account with a non-Gmail address, for example a Google Workspace college account. When they later tap Continue with Google, Firebase refuses with `accountExistsWithDifferentCredential`, and the app shows *"Something went wrong. Please try again."* with no way forward.

**Fix**

Once email/password is removed (BUG-06), this can't happen for new users. For accounts that already exist, map the error and ask the user to sign in the old way once so Google can be linked, or migrate those accounts.

---

### BUG-14 · The previous user's nickname is pre-filled for the next user
**Severity:** 🟢 Low · **Area:** session

**Where:** `PulseChat/ViewModels/SessionViewModel.swift:79` (`signOut()` doesn't reset `nicknameInput` or `selectedColorHex`) and `AppRouter.swift:85` (pre-fills only when the field is empty).

**What happens:** user A signs out and user B signs in on the same phone. B's profile screen opens with **A's nickname** already filled in. This goes away when `LoginView` is replaced (BUG-04).

**Fix:** reset the form fields in `signOut()`.

---

### BUG-15 · Signing in again with the same account can do nothing
**Severity:** 🟢 Low · **Area:** routing

**Where**
- `AppRouter.swift:59-65`: if restoring the session reports an error while on the splash, the router moves to `.signIn` **without signing out of Firebase**.
- `AuthService.swift:159-164`: `userIDPublisher` uses `.removeDuplicates()`.

**What happens**

The user is on the sign-in screen but still signed in to Firebase. Signing in with the same account sends the same user ID, which `removeDuplicates()` drops. The router never moves on, and the button appears to do nothing. Today this can only happen through the anonymous path in BUG-16, so it is rare.

**Fix:** call `authService.signOut()` before showing sign-in in that handler. Or have the router react to sign-in *success*, not only to user ID changes.

---

### BUG-16 · The app can still create anonymous users
**Severity:** 🟢 Low · **Area:** chat service

**Where:** `FirebaseChatService.swift:125` (`connect(as:)` calls `Auth.auth().signInAnonymously` when there's no Firebase user) and `FIREBASE_SETUP.md:13`, which claims *"The app no longer creates new anonymous users."*

**What happens:** if `connect` is ever called without a Firebase user (for example after the account is removed in the console and the local session expires), the app silently creates an **anonymous** account. That account has no username and leads to BUG-09.

**Fix:** remove the anonymous fallback. `connect` should fail if there's no signed-in Google user. Turn off the Anonymous provider now: existing accounts are test data and are being removed (see BUG-09).

---

### BUG-17 · Users stay "online" after signing out
**Severity:** 🟢 Low · **Area:** presence

**Where:** `FirebaseChatService.swift:164-172`. `disconnect()` queues `isOnline: false` (`:169`), then immediately calls `Auth.auth().signOut()` (`:172`).

**What happens:** the queued write is likely sent after sign-out, without a signed-in user, and the rules probably reject it. The user then stays shown as online. Separately, nothing marks users offline when the app is quit.

**Fix:** wait for the presence write to complete before signing out. Mark users offline when the app goes to the background.

---

### BUG-18 · Campus email link would sign into a separate account
**Severity:** ⚪ Dormant (nothing in the UI sends the link yet) · **Area:** campus verification

**Where:** `AuthService.swift:426-448` (`handleOpenURL` calls `Auth.auth().signIn(withEmail:link:)`) and `PulseChat/PulseChat.entitlements` (Associated Domains commented out).

**What happens**
- Campus verification is meant to happen *inside* an existing Google account. But `signIn(withEmail:link:)` **replaces** the current session with a separate campus-email account, which has no username and no onboarding.
- Without Associated Domains, the email link can't open the app at all. It ends on a web page.

**Fix:**
- Use `Auth.auth().currentUser?.link(with: EmailAuthProvider.credential(withEmail:link:))`, or a code-based verification.
- Restore Associated Domains once you have a paid Apple Developer account.

---

### BUG-19 · The roadmap plans to expose age and gender to other users
**Severity:** ⚪ Plan · **Area:** matching design (`ROADMAP.md`)

**Where:** `ROADMAP.md`, Firestore data model, `matchQueue/{uid}`: *"Other users can read these entries"*. Entries include `age, gender, showMe`.

**What happens:** if built as written, any signed-in user could read every searching user's age, gender, preference and coarse location. That contradicts *"Never shown on your chats or to anyone."* It also conflicts with `IMPLEMENTATION.md`, which recommends Cloud Functions (Blaze plan) so queue entries stay private.

**Fix:** decide Spark vs. Blaze before building matching (`IMPLEMENTATION.md` decision A).

---

## 4. Recommended fix order

1. **Strip the flow down to the intended one:** BUG-06, BUG-03, BUG-07.
   - Remove the email/password sign-in, Create account, Verify email, Forgot password and password-linking code.
   - Turn off the Email/Password provider.
   - Make the username screen username-only, with no real-name suggestion.
   - This also removes BUG-13 and most of BUG-01 and BUG-02.
2. **Lock down the rules:** BUG-01, BUG-02.
   - No `email` in `usernames`, and no unauthenticated reads.
   - Require a verified Google sign-in for every write.
   - Clean up the `usernames` documents already written.
3. **Reset test data and fix edge cases:** follow §4a, then BUG-09, BUG-11, BUG-16, BUG-15.
4. **Apply the identity model:** BUG-12. One unique, user-typed username is the public name. Tighten the format rules and remove the nickname screen.
5. **Replace the old screens:** BUG-04, BUG-05, BUG-08, BUG-10, BUG-14.
   - Build the onboarding screens and the new Home.
   - Remove `LoginView`, the onboarding flag and the all-users list.
6. **Before campus verification and matching:** BUG-18, BUG-19, BUG-17.

## 4a. Test data reset

Everything in the Firebase project (`pulse-chat-eb317`) is test data from earlier versions, so start clean. Do this **after** the new rules and code are ready, so nothing writes old-format data again.

1. **Firestore:** delete these collections in the Firebase console, or with `firebase firestore:delete --recursive <collection>`:
   - `users`, including the `private` subcollections
   - `conversations`, including the `messages` and `attachments/…/chunks` subcollections
   - `calls`, `usernames`, `accounts`
2. **Keep** `campuses`, which is configuration, not user data.
3. **Authentication:** delete every user under Authentication → Users.
4. **Sign-in providers:** turn off **Anonymous** and **Email/Password**, and leave only **Google** on.
5. **Rules:** publish the updated `firestore.rules` (BUG-01, BUG-02).
6. **Testers' phones:** delete and reinstall the app, or rely on the anonymous-session check in BUG-09, so no stale session survives.

> Deleting is permanent. Check you're in the right Firebase project before running any `--recursive` delete.

## 5. Questions for the team

1. ~~Username format~~ **Resolved:** a unique, user-typed username (see BUG-12).
2. ~~Existing anonymous accounts~~ **Resolved:** all existing data is test data and will be wiped (see §4a).
3. ~~Can a username be changed?~~ **Decided for now:** no. Still open: is it **released** when an account is deleted? (Currently never.)
4. Which onboarding questions are final? The design shows identity, interests and icebreaker, and the roadmap adds location.
