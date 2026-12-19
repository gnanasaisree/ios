# Connecting PulseChat to Firebase

PulseChat runs on Firebase's free **Spark ($0/month)** plan: Firebase Authentication and Cloud Firestore, with no Cloud Functions.

Firebase project: **`pulse-chat-eb317`** · iOS bundle ID: **`com.pulsechat.app`**

## 1. Sign-in providers
In **Build → Authentication → Sign-in method**, turn on:
1. **Google**: the only way to sign in.
2. **Email/Password**: turn it **off**. The app no longer has email or username + password sign-in.
   - Keep **Email link (passwordless sign-in)** under it only if you'll build campus email verification later. The sign-in screen doesn't use it.

**Anonymous** can be turned off. The app treats any leftover anonymous session as signed out.

## 2. Download a new GoogleService-Info.plist
Turning on Google adds a client ID that the current file doesn't have.
1. **Project settings → Your apps → iOS app** → download **GoogleService-Info.plist**.
2. Replace `PulseChat/Resources/GoogleService-Info.plist` with it.
3. Copy its `REVERSED_CLIENT_ID` value (it starts with `com.googleusercontent.apps.`).
4. In Xcode, select the **PulseChat** target → **Build Settings** → set **`GOOGLE_REVERSED_CLIENT_ID`** to that value, for both Debug and Release. It currently holds a placeholder.

Until then, tapping **Continue with Google** shows "Google sign-in isn't set up yet." There's no other way in, so this step is required.

## 3. Campus email links (universal links) — only needed later for campus verification
Sign-in links open `https://pulse-chat-eb317.firebaseapp.com/...`, and iOS hands them to the app.
1. **Project settings → Your apps → iOS app**: fill in your Apple **Team ID** (and the App Store ID once you have one). Firebase Hosting then serves the `apple-app-site-association` file for the `firebaseapp.com` domain.
2. **Authentication → Settings → Authorized domains**: make sure `pulse-chat-eb317.firebaseapp.com` is listed (it is by default).
3. The app target has an **Associated Domains** entitlement (`applinks:pulse-chat-eb317.firebaseapp.com`, in `PulseChat/PulseChat.entitlements`). It needs a paid Apple Developer team. A free personal team can't sign it, so builds to a device will fail with a personal team.

## 4. Campuses — only needed later for campus verification
Campus verification only accepts email domains listed in Firestore. In **Firestore → Data**, create a `campuses` collection with one document per college, using the email domain as the document ID:

| Document ID | Fields |
|---|---|
| `uni.edu` | `name`: "University Name" (string) |

Subdomains are covered: `cs.uni.edu` matches `uni.edu`.

## 5. Firestore rules
Open **Firestore → Rules**, paste the rules from `firestore.rules`, and click **Publish**. They add:
- `usernames/{username}`: keeps usernames unique. Holds only `{uid, createdAt}`, no email. Signed-in users can look up one exact username, but no one can list them. Each name is claimed once by its own account and can never be changed or taken by anyone else. Reserved names (admin, support, pulsechat…) can't be claimed.
- `accounts/{uid}`: each account's username, readable only by its owner. It's created together with the `usernames` entry, which limits every account to one username.
- `users/{uid}`: the public profile. Once the account has a username, `username` and `displayName` must both equal it, so nobody can show a different name.
- public read access to `campuses`
- owner-only access to `users/{uid}/private/...`
- `users/{uid}/private/profile.settings` (Settings → Privacy): only the four known toggles; "My campus only" needs a verified campus.
- `users/{uid}/blocks/{blockedUid}`: people this user blocked, visible only to them.
- Delete account: the owner can delete their `users/{uid}` document. `usernames` and `accounts` are kept, so a deleted user's username is never reused.
- `presence/{uid}` (Match tab online count): `{geohash, geohash4, lastActive}`. Any signed-in user can read it (Spark plan, counted on the phone); only its owner can write it, with the server time.

### 5b. Indexes for the online count
The Match tab counts `presence` with an `in` filter on the area cell plus a time filter, which needs two composite indexes. In **Firestore → Indexes → Composite → Create index**, collection `presence`, scope **Collection**:
1. `geohash` Ascending, `lastActive` Ascending
2. `geohash4` Ascending, `lastActive` Ascending

They're also in `firestore.indexes.json`. Building takes a few minutes. Until they're ready, the Match tab shows "Couldn't check who's online", and the Xcode console (filter `PresenceService`) shows the error with a link that creates the index.

## 6. Clear old test data (once)
Data from earlier builds doesn't fit the new rules. In **Firestore → Data**, delete the `usernames`, `accounts`, `handles` and `users` collections (and `conversations` / `calls` if you want a clean slate). In **Authentication → Users**, delete the old users. Everyone then signs in with Google again and picks a username.

## 7. Run the app
Open the project in Xcode. It fetches the new **GoogleSignIn** Swift package the first time. Then run it (`⌘R`).
