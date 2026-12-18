# Connecting PulseChat to Firebase

PulseChat runs entirely on Firebase's free **Spark ($0/month)** plan using **Firebase Anonymous Authentication** and **Cloud Firestore** (`FirebaseChatService`).

## 1. Enable Anonymous Auth & Cloud Firestore
In your Firebase Console for project **`pulse-chat-eb317`**:
1. Open **Build → Authentication → Sign-in method** and enable **Anonymous**.
2. Open **Build → Firestore Database** and ensure your database is created.
3. Open **Firestore → Rules**, paste the rules from `firestore.rules`, and click **Publish**.

## 2. Run the App
- `PulseChat/Resources/GoogleService-Info.plist` is bundled in the `PulseChat` target (`com.pulsechat.app`).
- Launch in Xcode (`⌘R`), sign in with a nickname, open a chat room, and tap **`+`** beside the message box to upload files or folders (up to 10 MB, stored as chunked bytes in Cloud Firestore; folders are automatically zipped and previewable with QuickLook).
