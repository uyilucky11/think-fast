# THINK FAST

**Challenge Your Brain. Beat the Clock.**

A fast-paced brain challenge game for Android: maths, logic, trick questions and
general knowledge against the clock.

## Tech stack

| Concern          | Choice                                  |
| ---------------- | --------------------------------------- |
| UI               | Flutter (`material_ui`)                 |
| Sound effects    | `audioplayers` + generated WAV assets   |
| State management | Riverpod 3 (`flutter_riverpod`)         |
| Navigation       | GoRouter                                |
| Offline storage  | Hive CE (`hive_ce`) + `path_provider`   |
| Accounts / cloud | Firebase Auth (guest + Google), Firestore, Cloud Functions (TypeScript) |
| Monetisation     | AdMob (`google_mobile_ads`, with Google UMP consent), `in_app_purchase` (Play Billing + StoreKit) |

## Project structure

```
lib/
  main.dart                 # bootstraps storage, then runs the app
  app/                      # root widget + router (AppRoutes)
  core/
    constants/              # AppInfo (name, tagline, version)
    storage/                # Hive init + box providers
    theme/                  # colours, spacing, ThemeData
    widgets/                # reusable widgets (GameButton, AppLogo, ...)
  features/<feature>/
    domain/                 # immutable models
    data/                   # repositories (storage / network)
    application/            # Riverpod controllers
    presentation/           # screens and feature widgets
test/                       # mirrors lib/
tool/                       # developer scripts (pure Dart)
assets/questions/           # curated question banks (JSON)
functions/                  # Cloud Functions: verifies leaderboard scores
config/                     # Firebase settings for a build (example only in git)
firestore.rules             # who may read/write what
```

## Questions

- **Maths** and **number sequences** are generated procedurally
  (`features/questions/domain/generators/`), so they never run out.
- **General knowledge**, **trick** and **logic puzzles** live in
  `assets/questions/*.json`. Each entry stores the `answer` separately from
  the `wrong` options (1–3); options are shuffled when served:

  ```json
  {"id": "tr_001", "difficulty": "easy", "prompt": "How many months have 28 days?",
   "answer": "All 12", "wrong": ["1", "2", "6"], "explanation": "Every month has at least 28 days."}
  ```

  Ids are prefixed per file (`gk_`, `tr_`, `lg_`) and must be unique. The
  test suite validates every bank file, so `flutter test` catches broken
  entries.
- `QuestionEngine` avoids repeats within a game and across recent games, and
  falls back to the nearest difficulty when a pool runs low.

## Gameplay

Rules live in `features/game/domain/game_rules.dart` (pure Dart,
unit-tested); each mode gets its own `GameRules` preset.

| Mode | Ends when | Clock | Difficulty ramp |
| --- | --- | --- | --- |
| Classic | 3 lives lost | 10 / 12 / 15 s per question | Q1-5 easy, 6-15 medium, 16+ hard |
| Time Attack | 60 s shared clock hits 0 | +1 s right, -3 s wrong; frozen during feedback | by correct answers: 5th medium, 12th hard |
| Survival | 1 life lost | shrinks 0.25 s per question (min 5 s) | Q4 medium, Q10 hard |
| Daily Challenge | 15 questions or 3 lives | 10 / 12 / 15 s | 5 easy, 5 medium, 5 hard |

- **Score** = base (100 / 200 / 300 by difficulty) + speed bonus (up to the
  base, in proportion to time left; Time Attack measures it against a 6 s
  window per question), times the **combo** multiplier: x1.5 from 3 in a row,
  x2 from 6, x3 from 10.
- **Daily Challenge**: questions come from an engine seeded with the date
  (`yyyymmdd`) that ignores personal history, so every player gets the same
  15 questions on the same day (with the same app version). One attempt per
  day: quitting ends and records it, and the route guard blocks replays.
  Finishing on consecutive days builds a streak.
- **XP and levels** (`features/progress/domain/progression.dart`): 10 XP per
  correct answer + 2 per answer in the best streak, +50 for the daily.
  Level n+1 costs 100 x n more XP (level 2 at 100, 3 at 300, 4 at 600...).
- Best score per mode, XP, games played and daily history are stored in the
  `stats` Hive box (`ProgressRepository`).
- **Power-ups** (`features/shop/domain/power_up.dart`), bought with coins in
  the shop, max one of each per question: **50/50** hides two wrong answers;
  **Time freeze** stops the clock for 5 s (frozen time isn't part of the
  answer time); **Skip** moves on with no points, no life lost and the combo
  kept; **Extra life**, once per game when lives (or Time Attack's clock) run
  out: one life back or 15 s. Not after a finished daily's 15th question.
- The game clock advances only from screen frames and each tick is capped
  at 100 ms, so a stalled frame or a backgrounded app never eats the
  player's time. Leaving the app or pressing back pauses the game.

## Sound, feel and onboarding

- **Sound effects** are synthesised by `tool/generate_sounds.dart` (pure
  Dart, no downloaded audio) into `assets/sounds/*.wav`. After editing a
  recipe, regenerate with `dart run tool/generate_sounds.dart`; a test fails
  if the committed files no longer match the generator.
- `GameFeedback` (`core/audio/game_feedback.dart`) plays the sound and haptic
  for each game event and honours the Sound and Vibration settings. Audio
  goes through the `SoundPlayer` interface (`audioplayers` in the app, a
  silent or recording fake in tests).
- Every game starts with a 3-2-1-GO countdown; the question and answers stay
  hidden and the clock does not run until GO.
- Animations (timer pulse, wrong-answer shake, confetti) are skipped when
  the system asks for reduced motion.
- First launch shows a 3-page intro (replay it from Settings > How to play).
- **Stats** (from Home, or tap the level bar) shows lifetime accuracy,
  answers per category, best scores and daily records. Settings > Reset
  progress clears them (today's daily attempt stays used).

Preview what the engine serves:

```powershell
dart run tool/preview_questions.dart 3 2026   # 3 per group, seed 2026
```

## Online features (Firebase)

Everything online is optional: a build without Firebase settings runs fully
offline, and an online build keeps working offline (the game never waits on
the network).

- **Accounts.** First launch silently creates a guest account. Settings >
  Account > *Sign in with Google* (all platforms) or *Sign in with Apple*
  (iPhone/iPad, required by the App Store next to Google) upgrades it without
  losing progress; if the account already exists (another device), this
  device's progress is merged into it. Leaderboard names are the account
  name, `Player-XXXX` for accounts without one, or `Guest-XXXX`.
- **Delete account** (Settings > Account, required by the App Store and
  Google Play) deletes the account, its cloud save and leaderboard scores via
  the `deleteAccount` function; Apple sign-in tokens are revoked first, as
  Apple requires. Progress on the device stays.
- **Cloud save.** Progress is synced to `users/{uid}` after every game, on
  sign-in, after a reset and when the app returns to the foreground.
  Merging takes the larger value of each counter (never a sum, so nothing is
  counted twice); a reset outranks older copies; played dailies are never
  forgotten, so a daily can't be replayed via sync.
- **Leaderboards.** All-time boards for Classic, Time Attack and Survival,
  plus one board per daily challenge. The app sends each game's answer log
  (question id, answer, time taken) to the `submitScore` function, which
  replays it with its own copy of the rules and question checks and records
  the score only if it comes out identical. Scores are queued on the device
  while offline. Clients can read but never write leaderboards.

### Keeping app and server in step

`test/features/leaderboard/replay_fixture_test.dart` records games played
by the real game controller (and 1,800 generated questions) into
`functions/test/fixtures/`; the server tests replay them and must reach the
same scores and answers. After an intended change to scoring, rules or
questions:

```powershell
$env:UPDATE_FIXTURES = '1'; flutter test test/features/leaderboard/replay_fixture_test.dart; Remove-Item Env:UPDATE_FIXTURES
cd functions; npm test
```

### Setting up a Firebase project

1. Create a project at https://console.firebase.google.com (Blaze plan is
   required for Cloud Functions).
2. **Authentication > Sign-in method:** enable *Anonymous* and *Google*.
3. **Firestore Database:** create it (production mode).
4. **Project settings > Your apps:** add an Android app with package
   `com.thinkfast.game` (add your debug and release SHA-1 fingerprints for
   Google Sign-In), an iOS app with bundle ID `com.thinkfast.game`, and a
   Web app.
5. Copy `config/firebase.example.json` to `config/firebase.json` (git-ignored)
   and fill in the values from those apps. `GOOGLE_SERVER_CLIENT_ID` is the
   *Web client* OAuth id (Authentication > Sign-in method > Google > Web SDK
   configuration).
6. **iOS only** (see "iPhone and iPad" below): enable *Apple* under
   Authentication > Sign-in method, and copy
   `ios/Flutter/Firebase.example.xcconfig` to `ios/Flutter/Firebase.xcconfig`
   (git-ignored) with your `REVERSED_CLIENT_ID`.
7. Deploy the rules and functions (needs Node.js 22+ and the Firebase CLI):

   ```powershell
   npm install -g firebase-tools
   firebase login
   firebase use --add            # pick your project
   cd functions; npm install; cd ..
   firebase deploy --only functions,firestore
   ```

8. Run the app with the settings:

   ```powershell
   flutter run --dart-define-from-file=config/firebase.json
   ```

To try everything locally instead, set `FIREBASE_EMULATOR_HOST` to
`localhost` (`10.0.2.2` from the Android emulator) and run
`firebase emulators:start` (needs Java).

## Ads and purchases

Android and iOS only (web/desktop builds have neither).

- **Remove Ads** (`remove_ads`, one-time / non-consumable) removes the
  between-game ads. Settings > Ads has the buy button (store price) and
  *Restore purchases* (required by Apple).
- **Coin packs** (`coins_100`, `coins_550`, `coins_1200`, `coins_2500`,
  `coins_4000`, consumable) are sold in the **Shop** (coin chip on the home screen). Coins buy power-ups
  (50/50 20, Time freeze 25, Skip 30, Extra life 60). New accounts get one
  of each power-up. The wallet lives in `wallets/{uid}`, changed only by the
  `getWallet`, `buyItems`, `spendItems` and `verifyPurchase` functions;
  coin packs are credited once per purchase and consumed on Android only
  after the server has credited them. Power-ups work offline: the device
  keeps a copy of the wallet and reports each game's use (`spendItems`,
  idempotent per game id) once the game ends. `submitScore` replays
  power-ups and refuses a run whose power-ups weren't paid for.
- **Every purchase is checked on the server** by the `verifyPurchase`
  function with the Google Play Developer API or the App Store Server API
  before it is granted and acknowledged; ownership is stored in
  `entitlements/{uid}` (readable by the player, written only by the server)
  and cached on the device for offline play. Signing in on a new device
  brings it back automatically.
- **Full-screen ads**: only when leaving the results screen, after every 3rd
  game, at most once per 3 minutes, never in a player's first 3 games, never
  for Remove Ads owners. The next game waits until the ad is closed.
- **Rewarded ad**: optional "double XP" on the results screen (once per
  game). Scores and leaderboards are unaffected.
- **Consent**: Google's User Messaging Platform asks for GDPR/US-state
  consent where required (and Apple's tracking permission on iOS, once the
  IDFA message is set up in AdMob). Settings shows *Ad privacy choices* when
  it applies.
- Debug builds use Google's test ads; release builds show ads only with real
  ad unit ids.

### Setting up ads and purchases

1. **AdMob**: create Android and iOS apps, an interstitial and a rewarded
   unit for each. Put the ids in `config/firebase.json`
   (`ADMOB_ANDROID_INTERSTITIAL_ID`, `ADMOB_ANDROID_REWARDED_ID`,
   `ADMOB_IOS_INTERSTITIAL_ID`, `ADMOB_IOS_REWARDED_ID`), the Android app id in
   `android/admob.properties` (copy `admob.example.properties`) and the iOS
   app id as `GAD_APPLICATION_ID` in `ios/Flutter/Firebase.xcconfig`. Under
   Privacy & messaging, create a GDPR message and an IDFA (iOS) message.
2. **Google Play Console**: create the one-time product `remove_ads` and the
   consumable products `coins_100`, `coins_550`, `coins_1200`,
   `coins_2500`, `coins_4000`. Prices (USD): `remove_ads` $20; coin packs
   $2, $4, $6, $8, $10 (the app shows whatever price the store has). Under
   Users and permissions, invite the Cloud Functions service account
   (`PROJECT_ID@appspot.gserviceaccount.com`) with "View financial data" and
   "Manage orders and subscriptions", and enable the Google Play Android
   Developer API in Google Cloud.
3. **App Store Connect**: create the non-consumable `remove_ads` and the
   consumables `coins_100`, `coins_550`, `coins_1200`, `coins_2500`,
   `coins_4000` (same prices); under
   Users and Access > Integrations > In-App Purchase, create a key, then:

   ```powershell
   firebase functions:secrets:set APPLE_IAP_PRIVATE_KEY   # paste the .p8 contents
   ```

   and set `APPLE_IAP_KEY_ID` / `APPLE_IAP_ISSUER_ID` when `firebase deploy`
   asks (or in `functions/.env`).

## iPhone and iPad

The `ios/` project is set up (bundle ID `com.thinkfast.game`, iOS 15+,
portrait, Sign in with Apple entitlement, Google Sign-In URL scheme from
`ios/Flutter/Firebase.xcconfig`). Building for iOS needs **a Mac with Xcode**
(or a cloud Mac build service such as Codemagic or GitHub Actions macOS
runners); it cannot be built on Windows.

On the Mac:

1. Apple Developer account: create the App ID `com.thinkfast.game` with the
   *Sign in with Apple* capability.
2. `flutter pub get`, then open `ios/Runner.xcworkspace` in Xcode and pick
   your team under Signing & Capabilities.
3. `flutter run --dart-define-from-file=config/firebase.json` on a device or
   simulator, then `flutter build ipa --dart-define-from-file=config/firebase.json`
   for App Store Connect.

## Releasing

Everything needed to publish on Google Play and the App Store is listed in
[docs/release/release-checklist.md](docs/release/release-checklist.md), with
draft store text in [store-listing.md](docs/release/store-listing.md) and the
Data safety / App Privacy answers in
[privacy-answers.md](docs/release/privacy-answers.md).

- **App icons** are drawn by `tool/generate_icons.dart` (pure Dart) for
  iOS, Android (legacy, adaptive and themed), the web and the Play listing.
  After editing the artwork: `dart run tool/generate_icons.dart` (a test
  fails if the committed icons are out of date).
- **Privacy policy**: `assets/legal/privacy_policy.md`, shown in the app
  (Settings > About) and to be hosted for the store listings.
- **Android signing** uses `android/key.properties` (git-ignored; see
  `key.example.properties`).
- **App Check** is active in the app; the server enforces it once
  `ENFORCE_APP_CHECK=true` is set for the functions.

## Commands

```powershell
flutter pub get
flutter analyze
flutter test
flutter run                      # connected Android device / emulator
flutter run -d chrome            # quick UI preview in the browser
cd functions; npm test           # server tests (Node.js)
```

Package / application ID: `com.thinkfast.game`.
