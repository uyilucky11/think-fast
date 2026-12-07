# Privacy answers for the stores

Suggested answers for **Google Play > App content > Data safety** and
**App Store Connect > App Privacy**, based on what this version of the game
does (see `assets/legal/privacy_policy.md` and
`ios/Runner/PrivacyInfo.xcprivacy`). Advertising answers follow Google's
published guidance for the Google Mobile Ads SDK; re-check it when you
submit, and update these answers if you add SDKs (analytics, crash
reporting, ad mediation).

## Google Play: Data safety

- Does the app collect or share user data? **Yes.**
- Is all user data encrypted in transit? **Yes** (HTTPS only).
- Can users request deletion? **Yes**: in the app (Settings > Account >
  Delete account) and by email.

| Data type | Collected | Shared | Optional? | Purposes |
| --- | --- | --- | --- | --- |
| Personal info > Name | Yes (Google/Apple sign-in) | No | Optional | App functionality, Account management |
| Personal info > Email address | Yes (Google/Apple sign-in) | No | Optional | Account management |
| Personal info > User IDs | Yes (account id) | No | Required for online features | App functionality, Fraud prevention |
| Financial info > Purchase history | Yes (Remove Ads, coin packs) | No | Optional | App functionality |
| App activity > Other actions (game progress, scores, answers of submitted games) | Yes | No | Required for online features | App functionality, Fraud prevention |
| App activity > App interactions | Yes (AdMob) | Yes (Google) | Required | Advertising, Analytics, Fraud prevention |
| Location > Approximate location (from IP, AdMob) | Yes | Yes (Google) | Required | Advertising, Fraud prevention |
| Device or other IDs (advertising ID, AdMob) | Yes | Yes (Google) | Required | Advertising, Analytics, Fraud prevention |
| App info and performance > Diagnostics (AdMob) | Yes | Yes (Google) | Required | Analytics, Fraud prevention |

Also in App content: **Ads: Yes**. **Target audience:** choose ages 13+
unless you decide to target children (that brings the Families policy and
different ad settings). **Government/financial/health:** No.

## App Store: App Privacy

**Data used to track you** (only when the player allows tracking on the
system prompt):

- Identifiers > Device ID: Third-Party Advertising

**Data linked to you:**

- Contact info > Name: App Functionality (only with Sign in with Apple/Google)
- Contact info > Email address: App Functionality (as above)
- Identifiers > User ID: App Functionality
- Purchases > Purchase history: App Functionality
- User content > Gameplay content: App Functionality

**Data not linked to you** (Google Mobile Ads SDK):

- Location > Coarse location: Third-Party Advertising
- Usage data > Product interaction, Advertising data: Third-Party Advertising, Analytics
- Diagnostics > Other diagnostic data: Analytics

## Things to keep true

- The privacy policy URL in both stores must point to the hosted copy of
  `assets/legal/privacy_policy.md`, with its placeholders filled in.
- If you add analytics or crash reporting, add them to the policy, the iOS
  privacy manifest and both forms before release.
