# Pulsechat: Design System

The visual and interaction system for the Pulsechat iOS app, written for SwiftUI on **iOS 17 and later**.
Derived from `pulsechat_ios_native_screens_v2` (HTML + PNG). See [DESCRIPTION.md](DESCRIPTION.md) for product behavior.

> **Placeholders.** The logo (violet rounded square with a pulse glyph), the app icon and any imagery in the mockups will be replaced. Everything here is independent of those assets.

> **Scale note.** The mockups render the phone at about 280 px inner width, roughly **0.72×** a 390 pt iPhone. Raw mockup pixel values are listed as *mock* for reference only. Build with the **iOS values** in this document: Dynamic Type styles, standard control sizes and system spacing.

---

## 1. Design principles

1. **Native first.** Use system components such as `List(.insetGrouped)`, `Picker(.segmented)`, `Toggle`, `TabView`, `.sheet` and `.searchable` before building custom ones. Customize only color and content.
2. **One accent.** Violet is the single brand color. Use it for primary actions, selection, outgoing messages and the active tab. Everything else is neutral.
3. **Text over imagery.** No photos. Identity is carried by usernames, initials avatars and icebreaker quotes, so typography and spacing do most of the work.
4. **Reassure quietly.** Privacy and safety copy goes in small, muted footers under the control it explains, never in alerts.
5. **Calm, round, soft.** Large corner radii, tinted surfaces rather than shadows, and no hard borders on content.

---

## 2. Color

### 2.1 Brand palette

| Token | Hex | Mock usage |
|---|---|---|
| `violet700`: **Accent** | `#6D28D9` | Primary buttons, tint, outgoing bubbles, selected chips, switch on, active tab, Start button, send button, links |
| `violet500` | `#8B5CF6` | Radar pulse rings, orbit dots |
| `violet100` | `#EDE9FE` | Avatar background, radar inner disc |
| `violet50` | `#F5F3FF` | Incoming bubbles, icebreaker and context cards, radar outer disc |

### 2.2 Neutrals

| Token | Hex | Usage | SwiftUI equivalent |
|---|---|---|---|
| `textPrimary` | `#111827` | Body text, titles | `.primary` |
| `textSecondary` | `#6B7280` | Section headers and footers, helper text | `.secondary` |
| `textTertiary` | `#8E8E93` | Cell values, timestamps, inactive tab, placeholders | `Color(.secondaryLabel)` / `.tertiary` |
| `separator` | `#E5E7EB` | Cell dividers, tab bar top border, chip and field borders | `Color(.separator)` |
| `fill` | `#EEEEF0` | Segmented track, search field | `Color(.tertiarySystemFill)` |
| `fillStrong` | `#D1D1D6` | Selected segment border, sheet grabber | `Color(.systemGray4)` |
| `switchOff` | `#E9E9EB` | Toggle off track | system `Toggle` default |
| `backgroundGrouped` | `#F2F2F7` | Form and settings screens | `Color(.systemGroupedBackground)` |
| `background` | `#FFFFFF` | Plain screens, grouped cells, tab bar | `Color(.systemBackground)` / `.secondarySystemGroupedBackground` |
| `scrim` | `#3B3B45` | Backdrop behind page sheets in the mockups | system sheet dimming |

### 2.3 Status

| Token | Hex | Usage |
|---|---|---|
| `online` | `#10B981` | Online dot, "minds online" dot |
| `successText` | `#047857` | "Verified", "Campus" pill text, "Accepted" confirmation |
| `successBg` | `#ECFDF5` | Campus pill background |
| `danger` | `#EF4444` | Tab badge, Block, Cancel search, Delete account. Prefer `Color.red`, the system red, for destructive text. |

### 2.4 Implementation

- Add the brand colors to `Assets.xcassets` as named colors (`Accent`, `Violet500`, `Violet100`, `Violet50`, `Online`, `SuccessText`, `SuccessBg`) with **Any** and **Dark** appearances.
- Set `AccentColor` to `#6D28D9` so system controls pick up the tint automatically: toggles, back buttons, links and the selected tab.
- For neutrals, **use the system semantic colors** from the table above rather than the hex values. They adapt to dark mode and increased contrast for free.

### 2.5 Dark mode (proposed: not in the mockups)

| Token | Light | Dark (proposed) |
|---|---|---|
| Accent | `#6D28D9` | `#8B5CF6` (stays readable on dark backgrounds, white text still passes AA at bold sizes) |
| Violet500 | `#8B5CF6` | `#A78BFA` |
| Violet100 | `#EDE9FE` | `#2E1D6B` |
| Violet50 (incoming bubble, cards) | `#F5F3FF` | `#1D1246` |
| Online | `#10B981` | `#34D399` |
| SuccessText / SuccessBg | `#047857` / `#ECFDF5` | `#6EE7B7` / `#064E3B` |

### 2.6 Contrast

- White on `#6D28D9` has a ratio of about 7.1:1, so it passes AA (and AAA) at every size. Text on outgoing bubbles and buttons is safe.
- `#111827` on `#F5F3FF` has a ratio of about 16:1, so incoming bubbles are safe.
- `#8E8E93` on white has a ratio of about 3.3:1. Use it only for non-essential metadata such as timestamps, never for required instructions.

---

## 3. Typography

The system font is **SF Pro**. Always use Dynamic Type text styles and never fixed sizes.

| Role | Mock | iOS style | Weight | Examples |
|---|---|---|---|---|
| Large title | 28 / 500, tracking -0.02em | `.largeTitle` | `.bold` (system) | Match, Chats, Settings |
| Wordmark | 28 / 500 | `.largeTitle` | `.semibold` | "Pulsechat" on Sign in |
| Sheet title / match username | 18 / 500 | `.title3` | `.semibold` | NightOwl_17 in the match sheet |
| Nav title | 14 / 500 | `.headline` | `.semibold` | Your identity, Interests, Report |
| Body | 13 / 400 | `.body` | regular | Cells, bubbles, icebreaker answer |
| Row title | 14 / 500 | `.body` | `.medium` | Username in chat rows |
| Row subtitle | 12 / 400 | `.subheadline` | regular | Last message preview |
| Chip / segment / control | 12 / 500 | `.subheadline` | `.medium` | Interest chips, segmented labels |
| Section header | 11, muted | `.footnote` | regular | "Privacy", "Pick 3 to 4" (sentence case, not uppercase) |
| Section footer / helper | 11 / 1.4 line height | `.footnote` | regular | Privacy reassurances |
| Caption / timestamp | 11 | `.caption` | regular | "6:51 PM", "Delivered", date separators |
| Badge | 11 | `.caption2` | `.semibold` | Tab badge count |
| Counter | 11–12 | `.caption` + `.monospacedDigit()` | regular | "3 of 4", "40/100", "1,284" |

Rules:
- Use sentence case everywhere, including buttons and section headers.
- Put icebreaker answers in straight quotes: `"Sunrise trek, then a 3-hour nap."`
- Keep the system's default line height, except for helper footers, which may use `.lineSpacing(2)`.

---

## 4. Spacing and layout

Base unit: **4 pt**.

| Token | pt | Usage |
|---|---|---|
| `xxs` | 2 | Icon–label gap in tabs |
| `xs` | 4 | Bubble vertical gap (same sender) |
| `sm` | 8 | Chip gaps, composer item gap, cell inner gap |
| `md` | 12 | Cell horizontal padding, card padding |
| `lg` | 16 | Screen horizontal margin, row padding |
| `xl` | 20 | Group-to-group spacing (system default for `insetGrouped`) |
| `xxl` | 24–32 | Hero spacing (radar, sign-in logo) |

Layout rules:
- Screen side margin is 16 pt. Inset-grouped lists use the system margins.
- Chat inbox separators are inset to align with the text column, after the avatar. This is the `List` default.
- Bubbles have a max width of **76%** of the container.
- Hit targets are at least **44 × 44 pt**. Mock cells at 36 px map to the system default row height of 44 pt.

---

## 5. Shape

| Token | iOS | Mock | Usage |
|---|---|---|---|
| `radiusSm` | 8 | 7–8 | Segmented control (system) |
| `radiusMd` | 10 | 10 | Grouped list sections (system), search field |
| `radiusLg` | 14 | 14 | Primary buttons, icebreaker and context cards |
| `radiusBubble` | 18 | 18 | Message bubbles. The tail corner is **4**: bottom-leading for incoming, bottom-trailing for outgoing. |
| `radiusIcon` | 18 (on 72) | 18 | App-mark tile on Sign in (placeholder) |
| `pill` | `Capsule()` | 999 | Chips, composer field, badges, status pills, Campus pill |
| `circle` | `Circle()` | 50% | Avatars, send button, Start button, radar discs |

Always use `RoundedRectangle(cornerRadius:style: .continuous)`.

**Elevation:** none. Depth comes from tinted surfaces (`violet50`) and system sheets. Don't add drop shadows to cards or bubbles.

---

## 6. Iconography

The mockups use Tabler Icons. **Ship with SF Symbols** using this mapping:

| Mock (Tabler) | SF Symbol | Where |
|---|---|---|
| `activity` | `waveform.path.ecg` | Match tab, Start button, logo placeholder |
| `message-circle` | `bubble.left` / `bubble.left.fill` (selected) | Chats tab |
| `settings` | `gearshape` / `gearshape.fill` (selected) | Settings tab |
| `arrows-shuffle` | `shuffle` | Not used (usernames are typed, not generated) |
| `selector` | `chevron.up.chevron.down` | Pop-up menu value (prompt picker, age) |
| `chevron-left` / `chevron-right` | system back button / `chevron.right` | Navigation, disclosure |
| `circle-check` | `checkmark.circle.fill` | Verified, Accepted |
| `check` | `checkmark` | List selection (Report reasons) |
| `clock` | `clock` | Request sent / waiting |
| `info-circle` | `info.circle` | Chat info |
| `lock` | `lock.fill` | "Private" value |
| `mail` | `envelope` | Use campus email |
| `map-pin` | `location` | Approximate-location note |
| `school` | `graduationcap` | My campus / Campus |
| `search` | `magnifyingglass` | Search (via `.searchable`) |
| `sparkles` | `sparkles` | "You both like" shared interests |
| `x` | `xmark` | Close sheet |
| `arrow-up` | `arrow.up` in a filled circle | Send |
| `brand-google` | Official Google sign-in asset | Continue with Google (follow Google's branding guidelines) |

Icons are sized by text style (`.imageScale(.medium)`) and use the tint color in interactive contexts and `.secondary` in decorative ones.

---

## 7. Components

### 7.1 Buttons

| Variant | Spec | SwiftUI |
|---|---|---|
| **Primary** | Full width, 50 pt tall, `radiusLg`, accent fill, white `.headline` text, optional leading icon | `.buttonStyle(.borderedProminent)` + `.controlSize(.large)` + `.buttonBorderShape(.roundedRectangle(radius: 14))` |
| **Secondary** | Same size, white fill, 1 pt `separator` border, primary text | `.buttonStyle(.bordered)` with `.tint(.primary)` |
| **Text** | Accent text, optional leading icon | `.buttonStyle(.borderless)` |
| **Destructive text** | System red | `Button(role: .destructive)` |
| **Disabled** | 40% opacity, which the system applies | `.disabled(true)` |

### 7.2 Interest chip

- Capsule with 10 pt horizontal and 6 pt vertical padding, and `.subheadline.medium` text.
- **Off:** white fill, 1 pt `separator` border, primary text.
- **On:** accent fill, white text, no border.
- Chips wrap in a flow layout (a custom `Layout`) with 8 pt gaps.
- Selection is capped (3–4). Tapping a fifth does nothing and plays a light haptic, `.sensoryFeedback(.warning)`.
- **Display-only chips**, such as "You both like", always use the On style.

### 7.3 Segmented control

Use the system `Picker(.segmented)` as-is: Nearby / My campus, I am, Show me.

### 7.4 Grouped form and settings list

- `List` with `.listStyle(.insetGrouped)` on `systemGroupedBackground`.
- **Section header:** sentence case, `.footnote`, secondary color. Add `.textCase(nil)` to stop the system uppercasing it.
- **Section footer:** `.footnote`, secondary color. This is where privacy copy goes.
- **Cell types:**
  - `LabeledContent` for a label with a trailing value.
  - `NavigationLink` for disclosure rows.
  - `Toggle` for switches.
  - `Picker(.menu)` for prompt and age.
  - `TextField` for username and email.
- A **Verified** value is `Label("Verified", systemImage: "checkmark.circle.fill")` in `successText`.

### 7.5 Avatar (initials)

| Size | pt | Usage |
|---|---|---|
| S | 28 | Chat nav title |
| M | 44 | Inbox rows |
| L | 64 | Match-found sheet |

- Circle filled with `violet100`. Text is the first two letters of the username, uppercase, in accent at `.medium` weight.
- Text sizes by avatar size: S uses `.caption2`, M uses `.subheadline`, L uses `.title3`.
- **Online dot:** `online` color, about 25% of the avatar's diameter, with a 2 pt background-colored ring, placed bottom-trailing.

> This replaces the current code's multi-color avatar palette. All avatars use violet-on-violet-100 for a calm, uniform inbox.

### 7.6 Badges and pills

| Type | Spec |
|---|---|
| Tab badge | System `.badge(n)` on the tab item, which renders red |
| Count badge (Message requests) | Accent capsule, white `.caption2.semibold`, minimum 20 pt wide |
| Unread dot | 8 pt accent circle, trailing in the inbox row |
| Campus pill | `successBg` capsule, `successText` `.caption2.medium`, 6 pt horizontal padding |
| Status pill ("Waiting for … to accept") | `fill` capsule, `.caption`, secondary text, leading `clock` icon |

### 7.7 Inbox row

```
[Avatar M + online dot]  Username  [Campus pill]              6:51 PM
                         Last message preview…                    •
```
- Username uses `.body.medium`. The preview uses `.subheadline` in secondary, limited to 1 line. The timestamp uses `.caption` in tertiary.
- The preview is prefixed "You: " for your own messages. A pending outgoing request shows `clock` + "Request sent".
- The unread dot sits trailing. When the row is unread, the timestamp turns accent.
- **Message requests** row at the top: an accent circle icon, the title, a count badge and a chevron.

### 7.8 Message bubbles

| | Incoming | Outgoing |
|---|---|---|
| Fill | `violet50` | Accent |
| Text | primary | white |
| Alignment | leading | trailing |
| Tail corner (4 pt) | bottom-leading | bottom-trailing |

- Padding is 12 pt horizontal and 8 pt vertical. Text is `.body`. Max width is 76%.
- Use 4 pt between consecutive bubbles from the same sender and 12 pt when the sender changes.
- **Date separator:** centered `.caption` in tertiary, for example "Today 6:48 PM", shown when the gap between messages is over 1 hour.
- **Delivery status:** `.caption` in tertiary under the last outgoing bubble, reading "Delivered" or "Read". "Read" appears only if both users have read receipts on.
- **Typing indicator:** an incoming bubble containing three animated dots (•••).

### 7.9 Icebreaker / context card

- `violet50` fill, `radiusLg`, 12 pt padding.
- Line 1 is the prompt in `.caption`, secondary. Line 2 is the answer in quotes, `.subheadline`, primary.
- An optional "You both like …" line uses `sparkles` and accent-colored interest names.
- Pinned at the top of request threads, the match sheet and the Match tab "You show up as" preview.

### 7.10 Composer

- A capsule `TextField` with a 1 pt `separator` border, at least 36 pt tall, growing up to 5 lines. It sits next to a 32 pt circular accent **send** button.
- The send button is disabled at 40% opacity when the field is empty.
- **Locked state:** for a pending request, the field is disabled and reads *"You can reply once they accept"*, and the send button is gray.
- **Request action bar:** this replaces the composer on incoming requests. It has three equal text buttons: **Block** (red), **Delete** (primary) and **Accept** (accent, semibold).

> The PNG renders the composer field dark on screens 6 and 10, while the HTML specifies white with a hairline border. Follow the HTML, which matches the native look.

### 7.11 Tab bar

- System `TabView` with three items: **Match** (`waveform.path.ecg`), **Chats** (`bubble.left`) and **Settings** (`gearshape`).
- The active item is tinted accent and inactive items use the system gray. Chats carries the unread badge.

### 7.12 Sheets

| Sheet | Presentation | Chrome |
|---|---|---|
| Match found | `.sheet` with `.presentationDetents([.large])` and `.presentationDragIndicator(.visible)` | Skip (leading text) · ✕ (trailing) |
| Report | `.sheet` containing a `NavigationStack` | Cancel · **Report** (title) · Submit (confirmation, disabled until a reason is picked) |

### 7.13 Radar (Match hero)

A custom view, the only bespoke illustration in the app.

| Layer | Size (iOS, about 1.35× mock) | Fill |
|---|---|---|
| Outer disc | 228 pt | `violet50` |
| Middle disc | 162 pt | `violet100` |
| Start button | 112 pt | Accent with a white icon and the "Start" label (`.subheadline.medium`) |
| Pulse rings | 256 pt container | 2 pt `violet500` stroke |

**Searching state:**
- Discs fade to a 1 pt `separator` ring.
- Two or three 7 pt `violet500` dots orbit slowly.
- The center shrinks to an icon-only accent circle.
- Copy and **Cancel** sit below.

---

## 8. Motion and haptics

| Motion | Spec |
|---|---|
| Radar pulse | Ring scale 0.4 → 1.4, opacity 0.9 → 0, **2.4 s ease-out, repeating**. Stagger 2–3 rings by 0.8 s. |
| Orbit dots | Full rotation in 6–8 s, linear, repeating |
| Toggle / segment / chip | System defaults (about 150 ms) |
| Bubble insert | `.transition(.move(edge: .bottom).combined(with: .opacity))`, spring |
| Sheet | System sheet |
| Typing dots | Each dot fades 0.3 → 1 → 0.3 in a 1.2 s loop, offset by 0.2 s per dot |

**Reduce Motion:** when `accessibilityReduceMotion` is on, replace the pulse and orbit with a static ring, and keep the "Finding…" copy.

**Haptics (`.sensoryFeedback`):**
- `.selection` on chip and segment change.
- `.success` when a match is found and when a request is accepted.
- `.warning` when the chip limit is hit.
- `.impact(.light)` on send.

---

## 9. Voice and content

- **Tone:** warm, casual, short. Lowercase charm appears in the example messages ("haha fair enough"), but UI copy stays in sentence case.
- **Privacy copy:** a single sentence, placed directly under the related control. Phrase it reassuringly: "never shown", "stays private", "approximate".
- **Numbers:** use thousands separators ("1,284"). Distance is always approximate with a tilde ("~3 km away").
- **Usernames:** typed by the user, 3–20 lowercase letters, numbers, dots and underscores, for example `night.owl` or `sam_99`. The design's `QuietComet_42` style is just sample data.
- **Timestamps:** in the inbox, show the time for today, then "Yesterday", then the weekday ("Tue") within the last week, then the date. In a thread, separators read "Today 6:48 PM" or "Yesterday 11:20 PM".
- **Empty states:** use `ContentUnavailableView` with a short, friendly line, for example "No chats yet. Tap Start on Match to meet someone."

---

## 10. Accessibility

- Support Dynamic Type up to AX5. Rows and bubbles must wrap rather than truncate, except the inbox preview, which stays at 1 line.
- **VoiceOver labels:**
  - Avatar: "NightOwl_17, online".
  - Radar Start: "Start matching".
  - Chip: "Music, selected".
  - Send: "Send message".
  - Unread dot: included in the row label as "unread".
- Don't rely on color alone: online is also announced, and Verified has an icon as well as text.
- Make sure all hit targets are at least 44 pt, including the chips, the send button and the ✕.
- Honor Reduce Motion (§8), Increase Contrast (system colors handle this) and Bold Text.

---

## 11. Screen inventory

| # | Screen | Background | Key components |
|---|---|---|---|
| 1 | Sign in | white | Logo tile, wordmark, Primary + Text buttons, footer |
| 2 | Your identity | grouped | Grouped form, segmented ×2, shuffle, Verified value, Primary button |
| 3 | Interests and icebreaker | grouped | Chip flow, counter, prompt menu, text editor + counter |
| 4 | Match | white | Large title, segmented, radar, online count, icebreaker card, tab bar |
| 5 | Searching | white | Radar (searching), copy, destructive text button |
| 6 | Match found | sheet | Grabber, avatar L, card, chips, composer, helper |
| 7 | Request sent | white | Nav + subtitle, pinned card, outgoing bubble, status pill, locked composer |
| 8 | Chats inbox | white | Large title, search, requests row, inbox rows, tab bar |
| 9 | Incoming request | white | Context card, incoming bubble, note, request action bar |
| 10 | Ongoing chat | white | Avatar S title, date separators, bubbles, typing, composer |
| 11 | Report and block | sheet (grouped) | Single-select list, toggles, footer |
| 12 | Settings | grouped | Grouped list: values, toggles, disclosures, destructive row, tab bar |

---

## 12. SwiftUI token sketch

```swift
import SwiftUI

enum DS {
    enum Color {
        static let accent      = SwiftUI.Color("Accent")       // #6D28D9
        static let violet500   = SwiftUI.Color("Violet500")    // #8B5CF6
        static let violet100   = SwiftUI.Color("Violet100")    // #EDE9FE
        static let violet50    = SwiftUI.Color("Violet50")     // #F5F3FF
        static let online      = SwiftUI.Color("Online")       // #10B981
        static let successText = SwiftUI.Color("SuccessText")  // #047857
        static let successBg   = SwiftUI.Color("SuccessBg")    // #ECFDF5
    }
    enum Space {
        static let xxs: CGFloat = 2, xs: CGFloat = 4, sm: CGFloat = 8
        static let md: CGFloat = 12, lg: CGFloat = 16, xl: CGFloat = 20, xxl: CGFloat = 32
    }
    enum Radius {
        static let sm: CGFloat = 8, md: CGFloat = 10, lg: CGFloat = 14
        static let bubble: CGFloat = 18, bubbleTail: CGFloat = 4
    }
    enum Avatar {
        static let s: CGFloat = 28, m: CGFloat = 44, l: CGFloat = 64
    }
    enum Motion {
        static let pulseDuration: Double = 2.4
        static let pulseScale: ClosedRange<CGFloat> = 0.4...1.4
    }
}
```
