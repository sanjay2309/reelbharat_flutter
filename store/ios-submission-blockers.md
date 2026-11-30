# ReelBharat — iOS submission blockers

**Engineering action list.** Everything that must be true in this repo and in the Apple accounts before an iOS build can pass App Review. Ordered by severity: the things that stop a submission dead come first.

**Companion document:** `store/app-store-connect.md` is the metadata sheet — names, descriptions, keywords, privacy answers, review notes. This file is the code and account work. Where the two overlap, this file is the authority on what to change in the repo.

**Scope of verification.** Every claim below was checked by reading the file named. Nothing here is inferred from the Play Store listing or from the Android build. Where a fact cannot be established from the client, it is marked **CONFIRM** with the name of the role that must answer.

**Placeholder tokens.** `RP Solution LLP`, `Ahmedabad, Gujarat, India`, `support@reelbharat.com`, `+91 90160 60691`, `[[GRIEVANCE_OFFICER_NAME]]`, `Ahmedabad`, `1 August 2026`, `RP Solution LLP` are business facts that exist nowhere in the codebase. Never ship a token to Apple, and never invent a value for one.

---

## Verified baseline

| Fact | Value | Source |
| --- | --- | --- |
| Bundle ID | `com.reelbharat.app` | `ios/Runner.xcodeproj/project.pbxproj:662`, `:684` (Runner Debug/Release) |
| Android applicationId | `com.reelbharat.app` | `android/app/build.gradle.kts` |
| iOS deployment target | 14.0 | `ios/Podfile:2`, `project.pbxproj:458` |
| Device family | `"1,2"` — iPhone **and** iPad | `project.pbxproj:462`, `:591`, `:644` |
| Display name | `Reel Bharat` (iOS) vs `ReelBharat` (Android label) | `ios/Runner/Info.plist`, `android/app/src/main/AndroidManifest.xml` |
| Flutter version string | `1.0.0+1` | `pubspec.yaml:5` |
| Android version | `versionCode = 10`, `versionName = "1.8"` | `android/app/build.gradle.kts` |
| Payments | **Since build 5:** iOS sells plans and boosts only through Apple In-App Purchase; Razorpay is Android-only | `lib/services/iap_service.dart`, `lib/providers/subscriptions_provider.dart` (`usesAppStore`) |
| StoreKit | `in_app_purchase` (StoreKit 2). Plans = **Non-Renewing Subscription** `com.reelbharat.app.plan.<id>`, boosts = **Consumable** `com.reelbharat.app.boost.<id>` (or the plan's `apple_product_id`) | `pubspec.yaml`, `lib/models/plans_model.dart` (`storeProductId`) |
| Firebase iOS config | **absent** — no `GoogleService-Info.plist` anywhere | `find . -name "GoogleService-Info.plist"` returns nothing; `android/app/google-services.json` exists |
| Entitlements file | **absent** | `find ios -name "*.entitlements"` returns nothing |
| Signing team | **not set** — no `DEVELOPMENT_TEAM` in any Runner configuration | `project.pbxproj:652–690` |
| Analytics / ads / attribution SDK | none | `pubspec.yaml` |

> **Discrepancy to note.** The brief for this work said the live Play build is versionCode 8 / versionName 1.6. `android/app/build.gradle.kts` in this branch says **versionCode 10 / versionName 1.8**. The repo is ahead of the brief. Use the repo number, and **CONFIRM** with whoever owns the Play Console which build is actually live before you align the iOS marketing version.

---

## Severity legend

- **BLOCKER** — App Review will reject, or the build will not upload/process at all. Do not submit until resolved.
- **HIGH** — likely rejection, or a rejection that is cheap to pre-empt and expensive to argue.
- **MEDIUM** — will not necessarily be caught on the first pass but is wrong, and Apple can raise it at any time.

---

# BLOCKERS

## B1 — Razorpay is selling digital services. Guideline 3.1.1.

> **Status: resolved in build 5 (Option A).** iOS sells Subscription Plans as **Non-Renewing Subscriptions** and Boost as **Consumables**, through StoreKit only; Razorpay remains on Android. Product IDs and App Store Connect setup: `store/app-store-connect.md` §3.6. The analysis below is kept for the record.

### The problem

The app sells two things through Razorpay, and both of them unlock functionality that is consumed inside the app.

### What the guideline says

**3.1.1 In-App Purchase.** *"If you want to unlock features or functionality within your app, (by way of example: subscriptions, in-game currencies, game levels, access to premium content, or unlocking a full version), you must use in-app purchase. Apps may not use their own mechanisms to unlock content or functionality, such as license keys, augmented reality markers, QR codes, cryptocurrencies and cryptocurrency wallets, etc."*

### Why this app trips it

Not "might". Does.

**Subscription Plans is a hard paywall on the app's core creation feature.** `lib/screens/create_reel_screen.dart:442` runs `_checkSubscription()` before the create flow renders. If there is no active subscription the screen returns `SizedBox.shrink()` (`:2596`) and `Get.off()` throws the user at `SubscriptionScreen` with the notice `'Please subscribe to create reels'` (`:461–465`). `_isSubscriptionActive()` (`:425`) additionally enforces a reel quota (`s.reelsUsed >= s.reelsTotal`) and an expiry date. That is the textbook definition of "unlock features or functionality within your app".

**Boost is paid promotion of a listing inside the feed.** `lib/screens/boost_reel_screen.dart:63` `_payAndBoost()` → `plan_category: 'boost'` plans with `no_of_reels`, `reel_duration`, `validity_months`. The thing the buyer receives is placement in ReelBharat's own feed. It is delivered by ReelBharat's servers, to ReelBharat's app, and consumed while looking at the app.

**The payment rail is unambiguously non-Apple.** `lib/providers/subscriptions_provider.dart:164` `purchasePlanWithRazorpay()` → `ApiService.createRazorpayOrder()` (`lib/services/api_service.dart:2159`) → `RazorpayPaymentService.instance.checkout()` (`lib/services/razorpay_payment_service.dart:57`) → `_razorpay!.open(options)` with `currency: 'INR'` (`lib/core/constants/razorpay_constants.dart:19`) → `ApiService.activateSubscription()` posts `razorpay_payment_id` / `razorpay_signature` to `/plans/activate-subscription` (`api_service.dart:2253`).

And it will actually ship on iOS: `.flutter-plugins-dependencies` lists `razorpay_flutter` in the **ios** plugin set with `native_build: true`, so the Razorpay iOS SDK links into the IPA. A reviewer tapping "Subscribe" gets a Razorpay sheet.

### The carve-outs, addressed directly

You will be tempted by two exceptions. Neither applies. This is a verdict, not a hedge.

**"Reader" apps — 3.1.3(a). Does not apply.** The reader exception covers apps whose *only* function is to let a user access content **previously purchased elsewhere** — magazines, newspapers, books, audio, music, video, professional databases, VoIP, cloud storage. It requires that the app not offer any purchase or sign-up inside the app at all. ReelBharat sells the subscription in-app, the subscription is not "previously purchased content", and a classifieds marketplace is not on the enumerated list. Reader status also has to be applied for via the External Link Account Entitlement and is granted per-app by Apple. There is no version of this argument that survives review.

**"Goods and services outside the app" — 3.1.3(e). Applies to the marketplace, not to the paywall.** The guideline says purchases of goods and services **consumed outside the app** must use a payment method other than IAP. That exception is real and it protects the *core* of ReelBharat: when a buyer pays a seller for a second-hand phone or a plumbing job, that is a physical good or a real-world service and it must **not** go through IAP. Apple would reject you for putting *that* through StoreKit.

But the boost and the subscription are not the physical good. They are ReelBharat selling ReelBharat's own software feature to its own user. The value delivered — the create-reel screen unlocking, a listing being promoted in the feed — is delivered and consumed entirely inside the app, on Apple's platform. Apple draws this line hard and has done for years: a marketplace can take real-world payments off-rail, and the same marketplace must still put seller subscriptions and promoted-listing boosts through IAP. Etsy, eBay, OLX-class apps all sit on this exact line.

**Verdict: Subscription Plans and Boost Reel must go through StoreKit In-App Purchase on iOS. Buyer↔seller transactions for listed goods must not.** Note that the app does not currently process buyer↔seller money at all — the contact path is a `tel:` dialer (`lib/screens/listing_detail_screen.dart:923`, `:1563`) and in-app chat. So today, *every rupee the app takes is a rupee Apple requires through IAP.* That is what makes this a hard blocker rather than a partial one.

### Options

**Option A — Implement StoreKit IAP on iOS, keep Razorpay on Android.**

- *What it costs:* `in_app_purchase` package, a products catalogue in App Store Connect (a **Non-Renewing Subscription** product per plan — no subscription group, because plans are one-time purchases that do not renew; **Consumable** products for each Boost SKU), localised display name + description + review screenshot per product, price tier per territory, backend receipt/JWS verification against Apple's App Store Server API, server-side entitlement reconciliation so the same user's subscription state is correct whichever platform they bought on, restore-purchases UI (Apple requires it for non-consumables and subscriptions), and handling of Apple's server notifications for renewal/cancel/refund.
- *What it costs commercially:* Apple takes 30% (15% under the Small Business Program, which you should apply for — under USD 1M/yr proceeds). Razorpay takes ~2%. Your plan prices are set in whole rupees (`'₹${plan.price}'`, `subscription_screen.dart:546`) and the backend returns paise; Apple price tiers are fixed rungs, so the iOS prices will not exactly match Android.
- *Realistic effort:* 2–4 weeks including backend. The backend work is the long pole — `/plans/activate-subscription` currently only accepts a Razorpay triplet (`api_service.dart:2253–2283`) and would need a parallel Apple path.

**Option B — Ship iOS v1 with the paid features hidden behind a platform check.**

- *What it costs:* a day of Flutter work. No App Store Connect products, no receipt verification, no revenue share.
- *What you lose:* iOS users cannot create reels at all if the subscription gate stays on, and cannot boost. So this option is only viable if the gate is **inverted on iOS** — i.e. iOS users get reel creation free during v1 — not merely if the Subscribe button is hidden. Hiding the button while leaving `_checkSubscription()` redirecting would ship an iOS app where the primary CTA is a dead end. That is a Guideline 2.1 (App Completeness) rejection on its own.
- *Risk:* Apple has, in the past, questioned apps that visibly have a paid tier on another platform but not on iOS. That is not a rejection reason by itself — free-on-iOS is always allowed — but do not reference Android pricing, Razorpay, or an external website anywhere in the iOS UI or metadata (Guideline 3.1.3 anti-steering).

**Option C — External Purchase Link Entitlement (3.1.1(a)).**

- *What it actually requires:* the `com.apple.developer.storekit.external-purchase-link` entitlement, granted by Apple per-app on request, plus the `SKExternalPurchaseLink` Info.plist configuration, plus Apple's mandated system disclosure sheet before the link opens, plus the External Purchase Link Entitlement Addendum signed, plus monthly reporting of external purchases to Apple, plus a commission still payable to Apple (27%/12% under the standard programme).
- *Whether it is realistic here:* **No.** The entitlement is granted storefront-by-storefront. The music-streaming variant is EU/EEA-restricted; the general link entitlement is available in a specific list of storefronts. **India is not in the general availability set for the standard link entitlement**, and ReelBharat's audience is India-first (`+91` is hardcoded at `lib/screens/otp_verification_screen.dart:142`). You would be applying for an entitlement that does not help your actual users, still paying Apple a commission, and adding a reporting obligation. Do not pursue this.

### Recommendation

**Option B for v1, Option A for v2.** Get an iOS presence live now, then add StoreKit in the following release with the App Store Connect products already prepared. The blocker is severe enough that trying to build IAP *and* fix everything else below in one push will cost you a submission cycle you do not need to spend.

### Concrete change for Option B

The clean shape is one flag, read everywhere, so there is exactly one line to flip when IAP lands.

Create `lib/core/config/platform_features.dart`:

```dart
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

/// Single source of truth for platform-gated commerce.
///
/// iOS may not sell digital features through Razorpay (App Store Review
/// Guideline 3.1.1). Until StoreKit IAP ships, iOS runs the create flow
/// without a paywall and hides every purchase surface.
class PlatformFeatures {
  PlatformFeatures._();

  static bool get isIOS => !kIsWeb && Platform.isIOS;

  /// False on iOS: no Razorpay checkout, no Subscribe/Boost buttons,
  /// no Subscription or Boost entries in menus.
  static bool get paidPlansEnabled => !isIOS;

  /// False on iOS: reel creation is not gated behind an active plan.
  static bool get subscriptionGateEnabled => !isIOS;

  /// False on iOS: in_app_update is an Android-only plugin.
  static bool get playStoreUpdateEnabled => !isIOS;
}
```

Four call sites change.

1. **`lib/screens/create_reel_screen.dart:442`** — open the gate, do not just hide the button:

```dart
  Future<bool> _checkSubscription() async {
    // iOS: paid plans are not sold in this build (Guideline 3.1.1),
    // so creation is not gated. Remove when StoreKit IAP ships.
    if (!PlatformFeatures.subscriptionGateEnabled) return true;
    if (widget.editExisting) return true;
    // ...existing body unchanged
  }
```

2. **`lib/screens/profile_screen.dart:45–50`** — drop the `Subscription Plans` menu entry from `_menuItems` when `!PlatformFeatures.paidPlansEnabled`. Build the list conditionally rather than filtering by label string.

3. **`lib/screens/boost_reel_screen.dart`** and every navigation into it (`AppRoutes.boost`, `lib/screens/my_listings_screen.dart`) — hide the Boost affordance. If the route can still be reached by deep link, have `BoostReelScreen.build` return a plain informational screen rather than the plan list.

4. **`lib/screens/home_screen.dart:365`** — guard the Play Store update prompt:

```dart
        if (PlatformFeatures.playStoreUpdateEnabled) {
          Get.find<AppUpdateController>().checkForPlayStoreUpdate();
        }
```

`in_app_update` is Android-only (absent from the `ios` list in `.flutter-plugins-dependencies`), so today the call throws `MissingPluginException` and is swallowed by `catch (_)` in `app_update_controller.dart:21`. It is harmless but it is a dialog that says "open Play Store and update ReelBharat" (`app_update_controller.dart:49`) sitting one plugin-registration accident away from appearing on an iPhone. Guard it.

**Backend requirements for Option B.** None strictly — but `_checkSubscription()` failing open on iOS means the server must not independently reject reel uploads from users without a plan. **CONFIRM with the backend owner:** does the create/upload endpoint enforce the subscription quota server-side? If it does, iOS uploads will fail with a server error after the client lets the user through the whole create flow. If so the backend needs a per-platform bypass: send an `X-Client-Platform: ios` header from `ApiClient._headers()` (`lib/core/api/api_client.dart:39`) and have the server skip the plan check for it. Do not let this be discovered by a reviewer.

**Backend requirements for Option A, when you get there.** `/plans/activate-subscription` must accept an Apple path — a `platform` discriminator plus the StoreKit 2 `signedTransactionInfo` JWS (or the legacy `receipt-data`), verified against Apple's `verifyReceipt` / App Store Server API, with `originalTransactionId` stored as the durable subscription key. It must also consume Apple's App Store Server Notifications V2 (`DID_RENEW`, `EXPIRED`, `REFUND`, `DID_CHANGE_RENEWAL_STATUS`) so an Apple-side cancellation actually revokes the entitlement that `GET /plans/my-subscription` reports back to `_isSubscriptionActive()`.

---

## B2 — User-generated content controls are incomplete. Guideline 1.2.

### What the guideline says

**1.2 User-Generated Content.** *"Apps with user-generated content present particular challenges, ranging from intellectual property infringement to anonymous bullying. To prevent abuse, apps with user-generated content or social networking services must include: a method for filtering objectionable material from being posted to the app; a mechanism to report offensive content and timely responses to concerns; the ability to block abusive users from the service; published contact information so users can easily reach you."*

That is four bullets in the published guideline. A fifth requirement is not in the bullet list but appears in essentially every 1.2 rejection notice Apple sends for a UGC app, and derives from the standard EULA obligation in the Developer Program License Agreement: an in-app agreement gate where the user accepts terms containing a **zero-tolerance policy for objectionable content and abusive users**. Treat it as a fifth requirement, because review does.

### Why this app is squarely in scope

Every content surface is user-generated: the vertical reel feed is user-uploaded video with AI-generated voiceover; listing titles, descriptions and prices are user-typed; 1:1 chat carries user text *and* user images (`POST /chat/upload-image`, `lib/services/api_service.dart:222`); profile photos are user-uploaded. There is no editorial layer between a seller pressing publish and a stranger seeing it.

### Status of each requirement

| # | Requirement | Status | Evidence |
| --- | --- | --- | --- |
| 1 | Method for filtering objectionable material before it is posted | **MISSING** | No client-side filter of any kind. No moderation call before upload anywhere in `lib/screens/create_reel_screen.dart`. **CONFIRM with the backend owner** whether `/reel/*` upload endpoints run any server-side moderation — nothing in the client suggests it, and Apple accepts server-side filtering as satisfying this bullet if you can describe it in Review Notes. |
| 2 | Mechanism to report offensive content | **PRESENT (feed and chat)** — chat menu → *Report user* → `ApiService.reportUser()` → `POST /support/report-user` (saved as a support ticket) | `lib/screens/home_screen.dart:140` `_openReportSheet()` → reasons `Inappropriate content / Spam / Fraud / Scam / Harassment / Copyright / Other` + free-text description → `ApiService.reportReel()` (`lib/services/api_service.dart:203`) → `POST /reel/report-reel`. Wired from the feed action rail at `home_screen.dart:826`, `:1686`. |
| 2b | *Timely responses to concerns* | **UNDOCUMENTED** | No SLA is stated anywhere in the client, in `store/web/terms.html`, or in `store/web/privacy-policy.html`. Apple's rejection template asks for action within 24 hours. |
| 3 | Ability to block abusive users | **PRESENT** | Implemented in this repo. Store: `lib/services/blocked_users_service.dart` (`SharedPreferences`, key `blocked_users_v1`). Entry points: reel report sheet `lib/screens/home_screen.dart` (`_openReportSheet` → *Block this user*) and chat header menu `lib/screens/chat_detail_screen.dart` (`_blockUser`). Enforcement: `lib/providers/reels_provider.dart` `filteredReels`, `lib/screens/search_screen.dart` `_visibleSearchResults`, `lib/screens/chat_list_screen.dart` `_visibleInbox`. Review/undo: `lib/screens/blocked_accounts_screen.dart` via Settings → Blocked Accounts. **Caveat:** device-local only — no `POST /user/block-user` yet, so blocks do not follow the account across devices and the server still accepts messages from a blocked user (the recipient never sees the thread). The "popular near me" strip in `search_screen.dart` cannot be filtered because its API tuple carries no `user_id`. |
| 4 | Published contact information | **PARTIAL** | `lib/screens/support_form_screen.dart` posts to `POST /support/submit-service-request` (`api_service.dart:146`), reachable from Profile → Help & Support (`profile_screen.dart:66`). A form is not "published contact information" — Apple wants a reachable address. `support@reelbharat.com` must appear in plain text on `https://api.reelbharat.com/pages/support` and in the App Store Connect Support URL. |
| 5 | EULA / objectionable-content acknowledgement at signup | **PRESENT** | Implemented in this repo: `lib/screens/register_screen.dart` `_buildTermsGate()` renders a required checkbox above *Create Account* — "I agree to the Terms & Conditions and Privacy Policy, and I understand that ReelBharat has zero tolerance for objectionable content and abusive users." The two links open the existing in-app WebView screens (`TermsConditionsScreen`, `PrivacyPolicyScreen`). `_onRegister()` refuses to proceed to OTP unless `_acceptedTerms` is true. |

**Filtering (1) is the main item still open, and it is not fatal on its own.** Block-user (3) and the signup agreement gate (5) have been implemented — those were the two bullets reviewers test by hand — and requirement 2 now covers chat too: *Report user* sits next to *Block user* in the chat menu. What is left: requirement 1 (filtering) needs a statement from the backend owner about server-side moderation, which Apple accepts if you describe it in Review Notes. Also note the block caveat in row 3: blocks are device-local until a server endpoint exists.

### Minimum implementation

#### 5a. Block user — the big one

**Client — new API methods in `lib/services/api_service.dart`,** alongside `reportReel()` at line 203:

```dart
  /// POST /user/block — JSON: user_id. Hides that user's reels and listings
  /// from this user's feed and stops chat delivery in both directions.
  static Future<({bool success, String message})> blockUser({
    required int userId,
  }) async { /* mirror reportReel()'s shape */ }

  /// POST /user/unblock — JSON: user_id.
  static Future<({bool success, String message})> unblockUser({
    required int userId,
  }) async { /* ... */ }

  /// GET /user/blocked-users — list for the management screen.
  static Future<List<BlockedUser>> blockedUsers() async { /* ... */ }
```

**Client — three entry points, all of which a reviewer will look for:**

1. **Feed.** `lib/screens/home_screen.dart:140` — extend `_openReportSheet()` into a combined sheet with `Report reel` and `Block @<seller>` (destructive styling, confirmation dialog: *"You will not see this person's reels or listings, and they cannot message you."*). The reel model already carries the seller identity used to render the action rail, so the id is in hand at `home_screen.dart:826`.
2. **Chat.** `lib/screens/chat_detail_screen.dart` — an overflow menu in the app bar with `Report` and `Block`. Chat is where harassment actually happens and it has no safety control at all today.
3. **Seller profile.** `lib/screens/user_reels_screen.dart` — same two actions.

**Client — a management surface.** `lib/screens/settings_screen.dart` gains a `Blocked Accounts` row (next to the existing `Delete Account` at `:165`) listing blocked users with an Unblock action. Apple checks that a block is reversible.

**Client — the feed must honour it.** `lib/providers/reels_provider.dart` should drop blocked authors client-side on the current page immediately after a block, so the reviewer sees the effect without a refresh, while the server filters subsequent pages.

**Backend must expose:** `POST /user/block`, `POST /user/unblock`, `GET /user/blocked-users`. Server-side, block must filter the blocker's reel feed, search results, listing detail and chat list, and must reject message delivery in both directions. A client-only block is not a block and Apple has rejected apps for shipping one.

#### 5b. EULA / acknowledgement gate at registration

Minimum viable version, in `lib/screens/register_screen.dart` above the submit button at `:766`:

- A required checkbox, unchecked by default, that blocks submission:
  > I agree to the **Terms & Conditions** and **Privacy Policy**, and I understand that ReelBharat has zero tolerance for objectionable content and abusive users.
- **Terms & Conditions** and **Privacy Policy** as tappable spans opening the existing WebView screens — `TermsConditionsScreen` (`lib/screens/terms_conditions_screen.dart`) and `PrivacyPolicyScreen` (`lib/screens/privacy_policy_screen.dart`), which already resolve `/support/terms` and `/support/privacy-policy` through `ApiService.getSupportWebUrl()` (`api_service.dart:163`). No new plumbing needed.
- Send the acceptance to the server with registration so you can prove it later: add `terms_accepted: true` and `terms_accepted_at` (ISO 8601 UTC) to the register payload. **Backend must accept and store both.**

The Terms page itself (served from the backend's `src/public/legal/terms.html` at `https://api.reelbharat.com/pages/terms`; `store/web/terms.html` is a copy) must contain the zero-tolerance clause, a prohibited-content list, and a statement that accounts posting objectionable content are removed. If the hosted page does not contain it, the checkbox does not satisfy the guideline.

#### 5c. Filtering and the moderation SLA

- Publish the commitment in the Terms page and repeat it verbatim in App Store Connect Review Notes: reports are triaged and acted on **within 24 hours**, offending content removed, repeat offenders' accounts terminated.
- **CONFIRM with the operations owner** that someone is actually watching the `/reel/report-reel` queue on a 24-hour cycle, and who. Apple has re-reviewed apps against a stated SLA.
- If the backend has any automated pre-publish screening (even keyword blocklists on titles/descriptions), get it described in one paragraph for Review Notes — it satisfies bullet 1. If it has none, the honest minimum is a documented pre-publish human or automated review queue; state which.

#### 5d. Age rating

Build 2 was rejected under **Guideline 2.3.6** because the age rating did not declare **Messaging and Chat**. In the age-rating questionnaire answer **Messaging and Chat = Yes** (one-to-one buyer/seller chat) and **User-Generated Content = Yes**; the full answers and resulting rating are in `store/app-store-connect.md` §2. Under-rating a UGC app is itself a 2.3.6 rejection.

---

## B3 — Firebase is not configured for iOS at all. The app will not function. Guideline 2.1.

### The problem

`lib/main.dart:42` calls bare `Firebase.initializeApp()` with no `firebase_options.dart` and no `DefaultFirebaseOptions`. On Android that resolves through `android/app/google-services.json` (present) and the `com.google.gms.google-services` Gradle plugin. On iOS it resolves through `GoogleService-Info.plist` — which **does not exist in this repo**. `find . -name "GoogleService-Info.plist"` returns nothing; `ios/Runner/` contains only `AppDelegate.swift`, `Assets.xcassets`, `Base.lproj`, `GeneratedPluginRegistrant.*`, `Info.plist` and the bridging header.

### What breaks

`Firebase.initializeApp()` throws at launch. Even if it did not, both features that depend on it are dead:

- **Registration OTP.** `lib/screens/otp_verification_screen.dart:141` `FirebaseAuth.instance.verifyPhoneNumber(phoneNumber: '+91${widget.phone}')` is the only way to complete signup and the only way to reset a password. No Firebase → no new accounts on iOS.
- **Push notifications.** `lib/core/notifications/push_notifications_service.dart:52` `initFirebaseMessaging()`, plus the background handler registered at `main.dart:34`.

This is Guideline **2.1 App Completeness** — *"Apps that crash on launch will be rejected"* — and it is a build-blocker, not a review argument.

### Fix

See **§C6 — Firebase iOS configuration** below for the full sequence. In short: add the iOS app to Firebase project `reel-bharat-407fb` with bundle ID `com.reelbharat.app`, download `GoogleService-Info.plist`, add it to the **Runner target** in Xcode with target membership ticked, add the `REVERSED_CLIENT_ID` URL scheme, upload an APNs Auth Key, and enable the Push Notifications capability.

---

## B4 — App Review cannot get past the phone-OTP wall. Guideline 2.1.

### The problem

Two things compound.

**Everything is behind a login.** `lib/main.dart:85`: `return auth.isLoggedIn ? const DashboardScreen() : const IntroScreen();`. There is no guest path — the only "Skip" in the codebase is `onboarding_screen.dart:310`, which skips the onboarding carousel, not the login.

**Account creation requires an SMS to an Indian number.** `otp_verification_screen.dart:142` hardcodes `'+91${widget.phone}'`. An App Review engineer in Cupertino cannot receive that SMS. If the demo account you supply has expired, been deleted, or requires re-verification, the reviewer sees a locked door and files a 2.1 rejection the same day.

### Fix

1. **Provide a working demo account** in App Store Connect → App Review Information: `[[DEMO_PHONE_10_DIGIT]]` and `[[DEMO_PASSWORD]]`. Login is phone + password (`lib/screens/login_screen.dart`), so the reviewer never has to touch OTP for the main path. Verify the account works on a clean device install the day you submit. It must have an **active plan** and **at least one listing** — creating a reel and buying a Boost both need an active plan, and Boost is bought from a listing — plus saved items and at least one chat thread so the reviewer sees a populated app.
2. **Register a Firebase test phone number** — Firebase Console → Authentication → Sign-in method → Phone → *Phone numbers for testing*. Add `[[FIREBASE_TEST_PHONE_10_DIGIT]]` with fixed code `[[FIREBASE_TEST_OTP_6_DIGIT]]`. It must be a `+91` number because of the hardcoded prefix. Put both in Review Notes so the reviewer can exercise the registration flow, which they will, because registration is where your Terms acceptance gate (B2) now lives.
3. **CONFIRM with the backend owner** that the demo account is exempt from any cleanup job that deletes inactive users.

### Related: Guideline 5.1.1(v) Account Sign-In — HIGH, not blocker

*"If your app doesn't include significant account-based features, let people use it without a login."* ReelBharat does have significant account-based features — chat, my listings, saved listings — so requiring an account is defensible. But the **reel feed itself is public browsable content**, and Apple has rejected classifieds apps for gating a public catalogue behind registration.

- **Cheapest mitigation:** state the defence in Review Notes — *"Every surface is tied to a verified seller identity; listings and chat require an account to prevent fraud in a peer-to-peer marketplace."* Often accepted.
- **Robust mitigation:** allow the home feed and listing detail to render unauthenticated, and prompt for login only on chat, save, boost, create and profile. That is a real piece of work (`ApiClient` currently drives an unauthorised-logout path at `api_client.dart:57`), so plan it as v2 unless review pushes back.

Account deletion — the other half of 5.1.1(v) — **is satisfied**: `lib/screens/settings_screen.dart:165–173` → `AuthProvider.deleteAccount()` → `POST /user/delete-account` (`lib/services/api_service.dart:2666`), behind a confirmation dialog with correct destructive copy (`settings_screen.dart:21`).

---

## B5 — The app ships GPL-licensed FFmpeg. Guideline 5.2.1 and the Developer Program License Agreement.

### The problem

`pubspec.yaml:32` depends on `ffmpeg_kit_flutter_new_min_gpl: ^2.1.1`. That is the **GPL** build variant. Its own README states: *"GPL Licensed Libraries: 4 external libraries with GPL license: `vid.stab`, `x264`, `x265`, `xvidcore`"* and *"Licensed under LGPL 3.0 by default, some packages licensed by GPL v3.0 effectively"*. The iOS podspec (`ios/Pods/Local Podspecs/ffmpeg_kit_flutter_new_min_gpl.podspec.json`) has `"default_subspecs": "min-gpl"` and vendors the GPL-built `ffmpegkit.framework` plus the libav* frameworks.

You are actively using the GPL component. `libx264` appears **14 times** across `lib/services/video_audio_merge_service.dart` and `lib/services/video_local_playback_cache.dart` — e.g. `video_audio_merge_service.dart:95–96` (`'-c:v', 'libx264'`) and `:703–704`.

### Why this is an iOS problem specifically

GPLv3 §6 and §10 forbid imposing further restrictions on downstream recipients and forbid the anti-tivoization pattern the App Store's DRM and its licence terms create. Apple's standard EULA and the Developer Program License Agreement impose exactly such restrictions — device-count limits, no redistribution, DRM. The Free Software Foundation has taken this position formally, and Apple has removed GPL-licensed apps from the App Store on receiving a complaint (VLC and GNU Go are the well-known cases). It is enforced by takedown after a complaint rather than by pre-review scanning, which makes it a slow-fuse legal risk rather than a day-one rejection — but the exposure is real, it is asymmetric, and the fix is cheap now and expensive after launch. Guideline **5.2.1 Generally** — *"Make sure your app only includes content that you created or that you have a licence to use"* — is the hook Apple would use.

### Fix

Switch to the LGPL variant, which is App Store-compatible when dynamically linked with the source offer honoured.

1. `pubspec.yaml`: `ffmpeg_kit_flutter_new_min_gpl` → **`ffmpeg_kit_flutter_new_min`** (LGPL 3.0, no x264/x265/vid.stab/xvidcore).
2. Replace every `libx264` with a hardware encoder. On iOS that is `h264_videotoolbox`; on Android, `h264_mediacodec`. This is 14 sites in two files. A single helper is the right shape:

```dart
// lib/services/video_audio_merge_service.dart
static String get _h264Encoder =>
    Platform.isIOS ? 'h264_videotoolbox' : 'h264_mediacodec';
```

3. **Test the output carefully.** VideoToolbox does not accept the same tuning flags as x264 — `-preset`, `-crf` and `-tune` are ignored or rejected; use `-b:v` / `-q:v` instead. Re-verify the whole create-reel pipeline: audio+video merge, subtitle burn-in (`lib/utils/reel_alignment_subtitle.dart`), watermark overlay (`lib/utils/reel_video_watermark_export.dart`, `kReelExportWatermarkAsset = 'assets/images/logo_mark.png'`) and gallery export.
4. LGPL still carries obligations: dynamic linking (FFmpegKit ships as frameworks, so this holds), an attribution notice, and an offer of source for the library. Add an **Open Source Licences** entry under Settings listing FFmpeg/FFmpegKit with the LGPL 3.0 text and a link to the upstream source.

**Escalate to whoever owns legal for ReelBharat before shipping either way.** This is the one item in this document that is a licensing question, not an engineering one, and it applies to the Android build already on Play as well.

---

## B6 — The iOS app icon shows a different product name. Guideline 2.3.7.

### The problem

`ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png` (dated 14 Apr) renders as a black square with a tricolour shutter mark, an Ashoka Chakra inside the play triangle, and the wordmark **"Bharat Reel"** underneath.

The app is called **ReelBharat**. `CFBundleName` is `ReelBharat`, `CFBundleDisplayName` is `Reel Bharat`, the Android label is `ReelBharat`, and the App Store name planned in `store/app-store-connect.md` is `ReelBharat: Buy & Sell Reels`. The icon says something else.

Meanwhile the Android launcher icon (`android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png`, dated 19 Aug) is a completely different, newer mark — transparent background, no wordmark, no chakra. **The iOS icon set is a stale asset from a previous brand iteration.**

### Why it matters

**Guideline 2.3.7 (Accurate Metadata — app name)** and **2.3.8** require the icon, app name and store name to be consistent. An icon bearing a different product name is a metadata rejection, and it is one a reviewer catches in the first three seconds.

Two secondary risks worth raising with legal at the same time: the Ashoka Chakra is a national emblem whose commercial use is constrained in India by the Emblems and Names (Prevention of Improper Use) Act, 1950; and wordmarks baked into icons age badly. The Android mark has already dropped both. **Recommendation: regenerate the iOS icon set from the current Android mark.**

### Fix

1. Export the current brand mark at 1024×1024.
2. **Flatten it onto an opaque background.** iOS app icons must have **no alpha channel** — the Android asset has transparency and App Store Connect will reject the upload for it.
3. Regenerate the whole `AppIcon.appiconset` (all 22 sizes currently present) and replace the files.
4. Drop the wordmark from the icon entirely; the name renders under it on the home screen.

While you are in there: `assets/images/logo.png` is **4.8 MB** for an in-app image. Compress it. It is pure IPA weight.

---

## B7 — The app claims iPad support and allows landscape, and is neither. Guideline 2.4.1 / 4.0.

### The problem

`ios/Runner.xcodeproj/project.pbxproj:462`, `:591`, `:644` — `TARGETED_DEVICE_FAMILY = "1,2"` (iPhone + iPad).

`ios/Runner/Info.plist` `UISupportedInterfaceOrientations` lists Portrait, LandscapeLeft and LandscapeRight. `UISupportedInterfaceOrientations~ipad` adds PortraitUpsideDown. And `lib/main.dart:49–54` calls `SystemChrome.setPreferredOrientations` with all four orientations including both landscapes.

The Android side is portrait-locked: `android:screenOrientation="portrait"` in `android/app/src/main/AndroidManifest.xml`. The Flutter UI is designed at `designSize: Size(390, 844)` (`lib/main.dart:92`) — an iPhone 14-class portrait canvas. A full-bleed vertical reel feed is not an iPad layout and it is not a landscape layout.

### Why it matters

Declaring iPad support means Apple reviews **on an iPad**, requires a 13-inch iPad screenshot set in App Store Connect, and expects a usable layout. Allowing landscape means a reviewer will rotate the device. Either produces a **4.0 Design** or **2.4.1** rejection for a phone-only UI.

### Fix

Xcode → Runner target → General → Supported Destinations → remove iPad, leaving iPhone (`TARGETED_DEVICE_FAMILY = 1`). Then narrow the orientations — see **§C2**. No iPad screenshots are needed once iPad is deselected.

---

## B8 — Export compliance key is missing; every upload will stall. Not a guideline — a processing gate.

`ios/Runner/Info.plist` has no `ITSAppUsesNonExemptEncryption`. Without it, every single build you upload sits in App Store Connect as "Missing Compliance" and cannot be submitted or sent to external TestFlight testers until a human answers the questionnaire by hand. Fix once in the plist — see **§C1**.

---

## B9 — The legal and support URLs must resolve before you submit. Guideline 5.1.1(i) and 2.1.

The app resolves its legal pages at runtime through the API:

- `lib/screens/privacy_policy_screen.dart` → `SupportWebViewScreen(path: '/support/privacy-policy')`
- `lib/screens/terms_conditions_screen.dart` → `/support/terms`
- `ApiService.getSupportWebUrl()` (`lib/services/api_service.dart:163`) does `GET <path>` and reads `data.web_url`; if the endpoint 404s or returns no `web_url`, it returns an **empty string** and the WebView shows a blank page.

A blank Privacy Policy screen is both a **5.1.1(i)** rejection (a privacy policy link is mandatory and must be functional) and a **2.1** rejection (broken link).

The backend serves the three pages from `backend/src/public/legal/*.html` (`store/web/*.html` are copies). Before submission:

1. Deploy the backend, so the latest pages are live.
2. Check these resolve and return HTML over HTTPS (the old `…/support…` URLs return 404):
   - `https://api.reelbharat.com/pages/privacy-policy`
   - `https://api.reelbharat.com/pages/terms`
   - `https://api.reelbharat.com/pages/support` (live after the next deploy)
3. Make the API endpoints return `data.web_url` pointing at them. **CONFIRM with the backend owner** that `GET /support/privacy-policy` and `GET /support/terms` return `{"data": {"web_url": "..."}}` in the live environment, not just locally.
4. Verify each in a real iOS WebView build, not a browser — `SupportWebViewScreen` runs with `JavaScriptMode.unrestricted` (`support_webview_screen.dart:49`) and the pages load under ATS, so any mixed content or plain-`http` asset will fail silently.
5. Paste the same Privacy Policy URL into App Store Connect → App Privacy → Privacy Policy URL, and the support URL into Support URL.

---

# HIGH / MEDIUM issues

## R1 — Live third-party API keys are compiled into the client and committed to git. MEDIUM (security), HIGH (cost).

Three production keys ship inside the IPA, where anyone can extract them from the binary with `strings`:

| Key | File | Value present |
| --- | --- | --- |
| Google Gemini | `lib/core/api/gemini_constants.dart:6` | `AIzaSy…7Slg` — and the file's own comment says *"do not ship production keys in the client"* |
| Sarvam AI | `lib/core/api/sarvam_constants.dart:5` | `sk_smklvp2j_…` — comment says *"move key to backend for production"* |
| Google Places | `lib/core/config/google_keys_local.dart:2` and `lib/core/config/google_keys.local.dart:2` | `AIzaSy…pDh4` |

`.gitignore` lists both `google_keys*.dart` paths under "Local secrets (never commit)" — but `git ls-files` confirms **`lib/core/config/google_keys_local.dart` is tracked**. `.gitignore` has no effect on files already in the index. The Gemini and Sarvam keys were never gitignored at all.

This is not an App Review rejection. It is a billing incident waiting to happen, and Sarvam TTS and Gemini are metered. Actions:

1. Move the Gemini and Sarvam calls behind your own backend so the keys never leave the server. The client would call `POST /reel/generate-script` and `POST /reel/tts` instead of `generativelanguage.googleapis.com` and `api.sarvam.ai` directly.
2. If that cannot happen before submission, at minimum **restrict the Google keys** in Google Cloud Console to the iOS bundle ID `com.reelbharat.app` and the Android package + SHA-1, and cap the Gemini key's quota.
3. `git rm --cached lib/core/config/google_keys_local.dart lib/core/config/google_keys.local.dart`, then rotate all three keys — the old values are in git history.

## R2 — `ios/Podfile.lock` is stale; the iOS build has never been resolved with the current plugin set. HIGH.

`ios/Podfile.lock` lists nine pods: `audioplayers_darwin`, `ffmpeg_kit_flutter_new_min_gpl`, `Flutter`, `image_picker_ios`, `path_provider_foundation`, `shared_preferences_foundation`, `sqflite_darwin`, `url_launcher_ios`, `video_player_avfoundation`.

`.flutter-plugins-dependencies` says the iOS plugin set is **seventeen** — adding `connectivity_plus`, `firebase_auth`, `firebase_core`, `firebase_messaging`, `flutter_local_notifications`, `gal`, `razorpay_flutter`, `share_plus`, `webview_flutter_wkwebview`.

So `pod install` has not been run since Firebase, WebView, Razorpay, gal and local notifications were added — which is consistent with nobody having built for iOS since roughly April. Expect the first `pod install` to surface deployment-target conflicts (Firebase 12.x requires iOS 15+; the Podfile pins `platform :ios, '14.0'`) and `use_frameworks!` interactions with the static FFmpegKit framework.

Budget real time for this. Run `flutter clean && flutter pub get && cd ios && pod install --repo-update` on a Mac before anything else, and raise `platform :ios` if Firebase demands it — the deployment target must also be raised in `project.pbxproj` (`IPHONEOS_DEPLOYMENT_TARGET`, currently 14.0) or the two will disagree.

## R3 — No entitlements file and no background modes. Push will not work. HIGH.

`find ios -name "*.entitlements"` returns nothing, so the Push Notifications capability has never been enabled. `Info.plist` has no `UIBackgroundModes`, so data-only FCM messages cannot wake the app — `_firebaseMessagingBackgroundHandler` (`lib/main.dart:33`) will only ever run for notification-type messages after a tap. Fix in **§C4** and **§C5**.

## R4 — Version string. MEDIUM.

`pubspec.yaml:5` is `version: 1.0.0+1`. `Info.plist` maps `CFBundleShortVersionString` → `$(FLUTTER_BUILD_NAME)` and `CFBundleVersion` → `$(FLUTTER_BUILD_NUMBER)`, so the pubspec value is what Apple sees. Android hardcodes its own `versionCode = 10` / `versionName = "1.8"` in `build.gradle.kts`, so the pubspec version reaches **only** the iOS build. Recommendation in **§C8**.

## R5 — The iOS launch screen is empty. MEDIUM.

`ios/Runner/Assets.xcassets/LaunchImage.imageset/` contains three **68-byte** PNGs — the blank placeholders `flutter create` ships, with the stock `README.md` still beside them. `LaunchScreen.storyboard:22` sets a white background and centres that empty image. Android has a themed `LaunchTheme`; iOS launches to a white void.

Not a rejection on its own, but Apple's Human Interface Guidelines are explicit that launch screens should resemble the first screen, and "blank white screen then a spinner" reads as unfinished under Guideline 4.0. Drop the brand mark into `LaunchImage` at 1x/2x/3x and set the storyboard background to the brand light background `#F5F6F8`.

## R6 — Dead code in the shipping binary. MEDIUM.

`lib/screens/test_screen.dart` defines `TestScreen` and is referenced from nowhere — grep for `TestScreen` / `test_screen` returns only its own definition. Tree-shaking will likely drop it, but a file called `test_screen.dart` in a submission build is avoidable. Delete it.

## R7 — Content rights declaration. MEDIUM.

`assets/video/` bundles `filler_video.mp4`, `video1.mp4`, `video2.mp4`, `video3.mp4` (~2.5 MB total) which appear in the create-reel template flow. App Store Connect asks "Does your app contain, display, or access third-party content?" **CONFIRM with whoever sourced these clips** that ReelBharat holds a licence permitting commercial redistribution. If they came from a stock site, keep the licence receipt — Apple can ask under Guideline 5.2.

---

# REQUIRED PROJECT CHANGES

All plist edits go in `ios/Runner/Info.plist`. The consolidated result is at the end of this section.

## C1 — Export compliance

Add:

```xml
	<key>ITSAppUsesNonExemptEncryption</key>
	<false/>
```

**`false` is correct for this app.** The only cryptography anywhere in it is (a) HTTPS/TLS provided by the operating system — every call goes to `https://api.reelbharat.com` (`lib/core/api/api_constants.dart:6`), `generativelanguage.googleapis.com`, `api.sarvam.ai`, `maps.googleapis.com` and the Razorpay/Firebase SDKs — and (b) `package:crypto`'s MD5, used solely to derive cache filenames (`lib/services/video_local_playback_cache.dart:45`, `:55`). Standard TLS and hashing/authentication both fall within the export exemptions, so the app does not use *non-exempt* encryption. Do not add `ITSEncryptionExportComplianceCode`; that is only for apps holding a CCATS/ERN.

Setting this removes the "Missing Compliance" stall on every upload (B8).

## C2 — Narrow orientations to portrait

**Yes, narrow it.** Three reasons, all verifiable: Android is already portrait-locked (`android:screenOrientation="portrait"`); the Flutter design canvas is `Size(390, 844)` portrait (`lib/main.dart:92`); and the product is a full-bleed vertical reel feed. Allowing landscape only guarantees a reviewer finds a broken layout.

Replace the iPhone array:

```xml
	<key>UISupportedInterfaceOrientations</key>
	<array>
		<string>UIInterfaceOrientationPortrait</string>
	</array>
```

Once iPad is deselected (B7), delete the `UISupportedInterfaceOrientations~ipad` array entirely.

And fix the matching Dart, `lib/main.dart:49–54` — the plist and `SystemChrome` must agree or you get inconsistent rotation behaviour:

```dart
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
  ]);
```

(Drop `portraitDown` too: iPhones do not support upside-down portrait, so it is a no-op that only creates confusion.)

## C3 — Rewrite the purpose strings

The four strings present are all in the third person ("Reel Bharat needs…"), which reads oddly in a system alert, and two of them do not explain what happens to the data — which is exactly what Apple's 5.1.1(ii) reviewers look for. They are thin, not wrong. Rewrite as:

```xml
	<key>NSCameraUsageDescription</key>
	<string>ReelBharat uses the camera so you can record a short video ad for the item or service you are listing. Recording only starts when you tap the record button.</string>

	<key>NSMicrophoneUsageDescription</key>
	<string>ReelBharat uses the microphone to capture sound while you record a video for your listing, and to mix your chosen voiceover into the finished reel.</string>

	<key>NSPhotoLibraryUsageDescription</key>
	<string>ReelBharat needs access to your photos and videos so you can choose an existing clip or image for your listing. Only the files you pick are uploaded.</string>

	<key>NSPhotoLibraryAddUsageDescription</key>
	<string>ReelBharat saves a finished reel to your photo library when you tap Download, so you can share it outside the app.</string>
```

Each names the app, the action that triggers it, and the boundary of the access. That is the shape reviewers accept without a follow-up.

Two notes on completeness: the app requests **no** location permission — `State` and `Area` are typed and picked through Google Places autocomplete (`lib/widgets/area_places_autocomplete_field.dart`, `lib/utils/google_places_geo_utils.dart`), never from device GPS — so **do not** add `NSLocationWhenInUseUsageDescription`. Adding an unused purpose string invites a reviewer to ask why. Likewise, no tracking SDK exists in `pubspec.yaml`, so **do not** add `NSUserTrackingUsageDescription`; adding it without an ATT prompt is itself a rejection.

## C4 — Background modes for push

Add:

```xml
	<key>UIBackgroundModes</key>
	<array>
		<string>remote-notification</string>
	</array>
```

Required for `FirebaseMessaging.onBackgroundMessage` (`lib/main.dart:34`) to deliver data-only messages, and required for the silent push that Firebase Phone Auth uses to verify the app on iOS (see C7).

## C5 — Push Notifications entitlement

There is no `Runner.entitlements` in the project. Create one via Xcode → Runner target → Signing & Capabilities → **+ Capability → Push Notifications** (Xcode writes the file and wires `CODE_SIGN_ENTITLEMENTS` for you). The result should be:

`ios/Runner/Runner.entitlements`
```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>aps-environment</key>
	<string>development</string>
</dict>
</plist>
```

Xcode rewrites `aps-environment` to `production` for Release/Archive builds automatically. Add **Background Modes → Remote notifications** in the same panel, which is the UI equivalent of C4.

## C6 — ATS: remove the 127.0.0.1 exception

Current state:

```xml
	<key>NSAppTransportSecurity</key>
	<dict>
		<key>NSAllowsArbitraryLoads</key>
		<false/>
		<key>NSExceptionDomains</key>
		<dict>
			<key>127.0.0.1</key>
			<dict>
				<key>NSExceptionAllowsInsecureHTTPLoads</key>
				<true/>
				<key>NSIncludesSubdomains</key>
				<false/>
			</dict>
		</dict>
	</dict>
```

**Remove the exception. Keep `NSAllowsArbitraryLoads` false.** Reasons:

1. **It is unused in production.** Every endpoint the app talks to is HTTPS: `https://api.reelbharat.com/api/v1` and `https://api.reelbharat.com/public` (`lib/core/api/api_constants.dart:6`, `:42`), the Socket.IO origin derived from the same base (`:14`), plus Gemini, Sarvam, Google Maps and Razorpay. `socketServerUrlOverride` is empty (`:11`). There is no `http://127.0.0.1` in `lib/`.
2. **It is a review question you do not need.** Any ATS exception can draw a request to justify it, and "we had a local dev server once" is a bad answer on a submission.
3. **It buys nothing.** iOS exempts loopback from ATS anyway.

Replace the whole block with:

```xml
	<key>NSAppTransportSecurity</key>
	<dict>
		<key>NSAllowsArbitraryLoads</key>
		<false/>
	</dict>
```

**Before you do this, verify one thing:** `flutter_video_caching` (`pubspec.yaml:35`, `VideoProxy.init()` at `lib/main.dart:47`) runs a **local HTTP proxy on loopback** to serve cached video to the player. If it binds `127.0.0.1` over plain HTTP, that is exactly what the exception was for. iOS exempts loopback from ATS by default, so removing the entry should be safe — but **test video playback on a physical device after removing it**, and if playback breaks, restore the exception and be ready to explain it in Review Notes. Do not remove it blind.

## C7 — Firebase iOS configuration, APNs, and Sign in with Apple

### GoogleService-Info.plist (blocker B3)

1. Firebase Console → project **`reel-bharat-407fb`** → Add app → iOS → bundle ID `com.reelbharat.app`. App nickname `ReelBharat iOS`.
2. Download `GoogleService-Info.plist`.
3. In Xcode, drag it into the **Runner** group with **"Copy items if needed"** and **Runner target membership ticked**. Dropping the file into `ios/Runner/` on disk without adding it to the target is the single most common way this fails — the file must appear in Build Phases → Copy Bundle Resources.
4. Optionally run `flutterfire configure` to generate `lib/firebase_options.dart` and change `main.dart:42` to `Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform)`. Not required — the plist alone works for bare `initializeApp()` — but it makes the config explicit and version-controlled.
5. Decide whether to commit the plist. It contains an API key, but that key is bundle-ID-restricted and Google's own guidance is that it is not a secret. Committing it keeps CI builds reproducible. Whichever you choose, restrict the key in Google Cloud Console to the iOS bundle ID.

### APNs Auth Key (required for FCM **and** for Phone Auth)

1. Apple Developer → Certificates, Identifiers & Profiles → **Keys** → **+** → name it, tick **Apple Push Notifications service (APNs)** → Continue → Register.
2. Download the `.p8`. **It can be downloaded exactly once.** Store it in the team password manager immediately alongside the **Key ID** (10 chars) and the **Team ID** (10 chars, top-right of the developer portal).
3. Firebase Console → Project settings → **Cloud Messaging** → iOS app configuration → **APNs Authentication Key** → upload the `.p8` with the Key ID and Team ID.

Use a **key**, not a certificate: one key works for both development and production, does not expire, and covers every app in the team. Certificates expire annually and are per-environment.

### App ID capability

Certificates, Identifiers & Profiles → Identifiers → `com.reelbharat.app` → enable **Push Notifications**. Do this *before* creating the provisioning profile, or the profile will not carry the entitlement and the archive will fail to sign.

### Sign in with Apple — **not required**

**Guideline 4.8 Login Services** applies only to apps that *use a third-party or social login service* (Facebook, Google, Twitter, LinkedIn, Amazon, WeChat) to set up or authenticate the user's primary account. ReelBharat does not. Its accounts live on ReelBharat's own backend: registration posts to your own API and login is phone + password (`lib/screens/login_screen.dart`, `lib/providers/auth_provider.dart`), with the JWT stored in `shared_preferences` and attached as `Bearer` by `ApiClient` (`lib/core/api/api_client.dart:35`). Firebase Phone Auth is used **only** to verify possession of the phone number during registration and password reset (`lib/screens/otp_verification_screen.dart:141`) — it is your own first-party OTP transport, not a social identity provider, and the resulting Firebase credential is not the account.

Confirmed by grep: no `google_sign_in`, no `flutter_facebook_auth`, no `sign_in_with_apple` anywhere in `pubspec.yaml`. **Do not add Sign in with Apple.** It would cost real work and buy nothing.

(If a future release adds Google or Facebook login, 4.8 fires immediately and Sign in with Apple — or another qualifying privacy-preserving option — becomes mandatory alongside it.)

## C8 — Firebase Phone Auth on iOS: what Android did not need

The team has just fought Firebase Phone Auth on Android. **iOS is a different verification mechanism entirely.** Android verifies the app with Play Integrity / SafetyNet, invisibly, using the SHA-256 fingerprints registered in the Firebase console. None of that exists on iOS. iOS uses a two-stage path, and both stages need setup that Android did not.

**Stage 1 — silent APNs push (the happy path).** Firebase sends a silent notification to the device; the SDK proves it received it, and the SMS goes out with no user-visible verification step. This requires:

- The **APNs Auth Key uploaded to Firebase** (C7). *Without it, Phone Auth on iOS fails outright or falls straight through to reCAPTCHA every single time.* This is the number-one cause of "verifyPhoneNumber works on Android, does nothing on iOS".
- The **Push Notifications capability** on the App ID and in the entitlements file (C5).
- **`UIBackgroundModes` → `remote-notification`** (C4).
- Method swizzling left enabled. `ios/Runner/AppDelegate.swift` is the bare Flutter template — it does not call `FirebaseApp.configure()` and does not set `FirebaseAppDelegateProxyEnabled` to `NO` in Info.plist. That is correct: the FlutterFire plugins swizzle the delegate and forward the APNs token automatically. **Do not add `FirebaseAppDelegateProxyEnabled = NO`** unless you are prepared to hand-forward the token via `Auth.auth().setAPNSToken(_:type:)`.

**Stage 2 — reCAPTCHA fallback (fires on simulators, on push failure, and whenever APNs is misconfigured).** Firebase opens a web view for a reCAPTCHA challenge and then redirects back into the app using a custom URL scheme. `ios/Runner/Info.plist` has **no `CFBundleURLTypes` key at all**, so today that redirect has nowhere to land and the flow dead-ends.

Add, using the `REVERSED_CLIENT_ID` value from the `GoogleService-Info.plist` you download in C7:

```xml
	<key>CFBundleURLTypes</key>
	<array>
		<dict>
			<key>CFBundleTypeRole</key>
			<string>Editor</string>
			<key>CFBundleURLSchemes</key>
			<array>
				<string>REPLACE_WITH_REVERSED_CLIENT_ID_FROM_GoogleService-Info.plist</string>
			</array>
		</dict>
	</array>
```

It looks like `com.googleusercontent.apps.123456789012-abcdefghijklmnop`. Copy it verbatim from the downloaded plist — do not construct it by hand.

**Two more things Android did not need:**

- **The App Store Connect app record must exist and be linked in Firebase** if you enable App Check with App Attest. Not required for v1; skip App Check for the first submission.
- **Firebase test phone numbers are mandatory for App Review** (see B4). Android reviewers do not exist; Apple's do, and they are not in India. Add `[[FIREBASE_TEST_PHONE_10_DIGIT]]` / `[[FIREBASE_TEST_OTP_6_DIGIT]]` under Authentication → Sign-in method → Phone. The `+91` prefix at `otp_verification_screen.dart:142` means the test number must be Indian.

**A caveat worth knowing:** Firebase Phone Auth's iOS free quota is small and Apple's reviewers will burn a few. Confirm the Firebase project's Blaze billing is active so SMS does not silently stop mid-review.

## C9 — Bundle ID, signing, provisioning

Current state of `ios/Runner.xcodeproj/project.pbxproj`:

- `PRODUCT_BUNDLE_IDENTIFIER = com.reelbharat.app` — correct, matches Android and needs no change (`:662`, `:684`).
- **No `DEVELOPMENT_TEAM` in any Runner configuration.** Archiving will fail until it is set.
- `"CODE_SIGN_IDENTITY[sdk=iphoneos*]" = "iPhone Developer"` (`:567`, `:624`) — the legacy identity name. Modern Xcode expects `Apple Development` / `Apple Distribution`.
- `SUPPORTED_PLATFORMS = iphoneos` on Profile and Release (`:461`, `:641`).
- No `CODE_SIGN_ENTITLEMENTS` (follows from C5).

Required before an upload will succeed:

1. **Apple Developer Program membership active** (see the account section below). Nothing else works first.
2. **App ID registered** — Identifiers → `com.reelbharat.app`, explicit (not wildcard, because you need Push), with **Push Notifications** enabled.
3. **Set the team in Xcode** — Runner target → Signing & Capabilities → Team = `RP Solution LLP`. Leave **Automatically manage signing** ticked; Xcode then creates the Apple Development and Apple Distribution certificates and both provisioning profiles for you. Doing it manually is only worth it for CI. This writes `DEVELOPMENT_TEAM = <10-char Team ID>` into `project.pbxproj` — commit that change.
4. **Apple Distribution certificate** in the team's keychain (automatic signing creates it; only one Distribution cert is needed per team and it is shared).
5. **App Store provisioning profile** for `com.reelbharat.app` carrying the Push entitlement (automatic signing creates it after step 2).
6. **A Mac with Xcode 16 or later.** Apple requires builds compiled with the iOS 18 SDK. You cannot archive or upload from Windows — this repo has been developed on Windows (`my-release-key.jks` at the repo root, Windows paths throughout), so **CONFIRM who owns the Mac** and get it provisioned before the rest of this list is finished.
7. While you are there: `my-release-key.jks` with the password `123456` is committed in `android/app/build.gradle.kts` and at the repo root. Unrelated to iOS, but it is an Android signing key in plaintext in a git repo and someone should deal with it.

## C10 — Version numbers

Set `pubspec.yaml:5` to:

```yaml
version: 1.8.0+1
```

**Reasoning.** For a brand-new App Store app any `CFBundleShortVersionString` ≥ 1.0 is legal, so this is a product decision, not a technical one. Two options:

- **`1.0.0+1`** — signals "first iOS release", which is literally true.
- **`1.8.0+1`** *(recommended)* — keeps one version story across platforms. Support gets a bug report saying "version 1.8" and does not have to ask which OS. Since Android hardcodes its own `versionCode`/`versionName` in `build.gradle.kts`, the pubspec value only feeds iOS, so raising it costs nothing on the Android side. The iOS feature set is a near-superset minus the paid tiers, so calling it 1.8 is not misleading.

**Rules that then apply on every subsequent upload:**

- `CFBundleVersion` (the `+N` build number) must **strictly increase** with every single build uploaded to App Store Connect, including builds that are only ever used for TestFlight and builds that are rejected. It never resets.
- `CFBundleShortVersionString` (the `1.8.0`) must increase for each new App Store *version*, but may stay fixed across many builds of the same version.
- Practically: bump `+1 → +2 → +3` for TestFlight iterations; bump `1.8.0 → 1.9.0` when you ship the next release.

## C11 — The consolidated Info.plist

Everything above, merged. This is the full set of keys that should be added, changed or removed in `ios/Runner/Info.plist`:

```xml
	<!-- ADD: kills the "Missing Compliance" stall on every upload -->
	<key>ITSAppUsesNonExemptEncryption</key>
	<false/>

	<!-- ADD: Firebase Phone Auth reCAPTCHA fallback redirect.
	     Value = REVERSED_CLIENT_ID from GoogleService-Info.plist -->
	<key>CFBundleURLTypes</key>
	<array>
		<dict>
			<key>CFBundleTypeRole</key>
			<string>Editor</string>
			<key>CFBundleURLSchemes</key>
			<array>
				<string>REPLACE_WITH_REVERSED_CLIENT_ID</string>
			</array>
		</dict>
	</array>

	<!-- ADD: FCM background data messages + Phone Auth silent push -->
	<key>UIBackgroundModes</key>
	<array>
		<string>remote-notification</string>
	</array>

	<!-- REPLACE: drop the 127.0.0.1 exception -->
	<key>NSAppTransportSecurity</key>
	<dict>
		<key>NSAllowsArbitraryLoads</key>
		<false/>
	</dict>

	<!-- REPLACE: portrait only, matching Android and the 390x844 design canvas -->
	<key>UISupportedInterfaceOrientations</key>
	<array>
		<string>UIInterfaceOrientationPortrait</string>
	</array>

	<!-- DELETE ENTIRELY: UISupportedInterfaceOrientations~ipad
	     (iPad is being dropped from TARGETED_DEVICE_FAMILY) -->

	<!-- REPLACE: the four purpose strings, per §C3 -->
	<key>NSCameraUsageDescription</key>
	<string>ReelBharat uses the camera so you can record a short video ad for the item or service you are listing. Recording only starts when you tap the record button.</string>
	<key>NSMicrophoneUsageDescription</key>
	<string>ReelBharat uses the microphone to capture sound while you record a video for your listing, and to mix your chosen voiceover into the finished reel.</string>
	<key>NSPhotoLibraryUsageDescription</key>
	<string>ReelBharat needs access to your photos and videos so you can choose an existing clip or image for your listing. Only the files you pick are uploaded.</string>
	<key>NSPhotoLibraryAddUsageDescription</key>
	<string>ReelBharat saves a finished reel to your photo library when you tap Download, so you can share it outside the app.</string>

	<!-- OPTIONAL: align the home-screen name with the brand.
	     Currently "Reel Bharat"; Android label is "ReelBharat". -->
	<key>CFBundleDisplayName</key>
	<string>ReelBharat</string>
```

---

# APPLE DEVELOPER ACCOUNT SETUP

None of the code work matters until these exist. Start the enrolment **first** — it is the longest lead time on the whole list.

## 1. Enrolment type

**Enrol as an Organization, not an Individual.** An Individual account shows the person's own legal name as the seller on every App Store page, cannot use App Store Connect roles or add team members, and cannot be converted to an Organization later without a support case. For a company product with a team, Organization is the only sane choice.

**What an Indian company needs:**

| Requirement | Detail |
| --- | --- |
| Legal entity | A registered company (Pvt Ltd / LLP / OPC) or a registered partnership. **A sole proprietorship generally cannot enrol as an Organization** and is pushed to Individual enrolment — if `RP Solution LLP` is a proprietorship, expect Individual, and expect the proprietor's name to appear as the seller. |
| **D-U-N-S Number** | Mandatory. Free from Dun & Bradstreet at `developer.apple.com/enroll/duns-lookup`. If the entity already has one, look it up there — do not buy one. If it does not, request it: **5 to 30 business days**, sometimes longer for Indian entities. *This is the critical path. Start it today.* The D&B record's legal name and address must match your registration documents **character for character**, including suffixes like "Private Limited". Mismatches are the usual cause of enrolment rejection. |
| Legal entity website | A public site at a domain owned by the entity, with the company name visible. Apple checks it. |
| Authority to sign | The enroling person must be able to bind the company, or Apple will contact someone who can. |
| Fee | USD 99 / year, auto-renewing. |
| Verification call | Apple often phones the number on the D&B record. Make sure someone answers it. |

**Timeline: assume 2–6 weeks from starting the D-U-N-S request to an active account.** Everything else in this document can proceed in parallel.

## 2. Agreements

App Store Connect → **Business** (formerly Agreements, Tax, and Banking). The Account Holder — and only the Account Holder — can accept these.

- **Apple Developer Program License Agreement** — accepted during enrolment. Apple revises it periodically; an unaccepted revision silently blocks uploads, so check this tab when a build "cannot be submitted" for no visible reason.
- **Paid Applications Agreement (Schedule 2)** — **required the moment any paid feature ships.** It applies to free apps with In-App Purchases just as much as to paid downloads. If you take Option B (no IAP in v1) you can skip it for the first submission; if you take Option A, it must be Active before you can even create an IAP product. Signing it requires:
  - **Banking** — an Indian bank account in the **exact legal entity name**, with account number, IFSC, bank name and branch. Apple pays in INR. A personal account for a company entity will be rejected.
  - **Tax forms** — a **US W-8BEN-E** for a non-US entity (this is what establishes treaty benefits and prevents 30% US withholding), plus Indian tax details: PAN, and GSTIN if registered. Get your accountant to fill the W-8BEN-E; the "Limitation on Benefits" section is where non-specialists get it wrong.
  - Contact roles: Financial, Senior, Technical, Legal, Marketing. One person can hold several.
  - **This takes days to weeks to go Active**, especially the bank verification. If IAP is on your roadmap at all, start it now even if v1 ships without it.
- **Small Business Program** — if the entity's proceeds are under USD 1M/year, enrol at `developer.apple.com/app-store/small-business-program/`. Commission drops from 30% to **15%**. Enrolment for a given year has a deadline; do it as soon as the Paid Apps agreement is Active.

## 3. Certificates, identifiers, keys

Certificates, Identifiers & Profiles at `developer.apple.com/account/resources`:

1. **Identifier** — `com.reelbharat.app`, explicit App ID, description "ReelBharat", capability **Push Notifications** enabled.
2. **Apple Distribution certificate** — one per team, shared by everyone who archives. Automatic signing in Xcode creates it. If you create it manually, export the `.p12` **with its private key** and store it in the team password manager; a Distribution certificate without its private key on the build machine is useless.
3. **Apple Development certificate** — per-developer, for device testing.
4. **APNs Auth Key (.p8)** — see C7. **Downloadable exactly once.** Record the Key ID and Team ID with it.
5. **Provisioning profiles** — an iOS App Store profile for `com.reelbharat.app`. Automatic signing manages these; only create them by hand if you are signing on CI.

## 4. App Store Connect app record

App Store Connect → My Apps → **+** → New App:

| Field | Value |
| --- | --- |
| Platforms | iOS |
| Name | per `store/app-store-connect.md` §1.1 (30 char limit) |
| Primary Language | English (U.S.) |
| Bundle ID | `com.reelbharat.app` — select the registered identifier from the dropdown; it will not appear until step 3.1 is done |
| SKU | `REELBHARAT-IOS-001` — internal only, permanent |
| User Access | Full Access |

Then complete, before submission: App Information (categories, content rights, age rating), Pricing and Availability, App Privacy (the data-collection questionnaire — `store/app-store-connect.md` has the answers), and the version page (screenshots, description, keywords, support URL, marketing URL, Review Notes with the demo account from B4).

## 5. TestFlight

**Internal testing** — up to 100 App Store Connect users on your team, across up to 30 devices each. **No Beta App Review**, available minutes after a build finishes processing. Use this to shake out the first real-device build.

**External testing** — up to 10,000 testers by email or public link. Requires **Beta App Review**, which is a lighter pass than App Review but *does* check Guideline 1.2 and 3.1.1. It also requires Beta App Description, feedback email, and — if any IAP exists — an active Paid Applications agreement.

**Use external TestFlight deliberately for B4.** Add a tester who is physically outside India and have them attempt registration. That is the single cheapest way to discover, before Apple does, whether Firebase Phone Auth actually works for a non-Indian reviewer.

Builds expire after 90 days.

## 6. App Store Connect API keys — if you automate uploads

Only needed if uploads run through fastlane, Codemagic, GitHub Actions or `xcrun altool`/`notarytool`. Manual Xcode Organizer uploads do not need them.

App Store Connect → **Users and Access → Integrations → App Store Connect API → Team Keys → +**:

- Name: `reelbharat-ci`
- Access role: **App Manager** (enough to upload and manage TestFlight; do not grant Admin to CI)
- Download the **`.p8` private key — once only**, and record the **Key ID** and the **Issuer ID** (shown at the top of the Keys page, one per team)

Store all three in the CI secret store. For fastlane, that is `app_store_connect_api_key(key_id:, issuer_id:, key_content:)`.

**Individual Keys** (per-user, scoped to that user's apps) are the safer alternative if you only automate one app; Team Keys are simpler if several apps share a pipeline.

---

# DO THIS NEXT

The shortest correct path from today to a submitted build. Items 1–3 are on the critical path and must start immediately because they are gated by other people; everything else can run in parallel.

1. **Request the D-U-N-S Number** for `RP Solution LLP` and start Apple Developer Program **Organization** enrolment. 5–30 business days for D&B, plus Apple's verification. *Nothing downstream can be tested on a device until this exists.* Owner: whoever can bind the company.
2. **Secure a Mac with Xcode 16+.** This repo has never been built for iOS. Confirm who owns the machine and get Flutter, CocoaPods and Xcode installed on it.
3. **Add the iOS app to Firebase project `reel-bharat-407fb`** (bundle `com.reelbharat.app`), download `GoogleService-Info.plist`, create and upload the **APNs Auth Key**, and register the Firebase **test phone number**. Owner: Firebase console admin.
4. **Decide payments: Option A or Option B (§B1).** *Done: Option A shipped in build 5.* This is a business decision, it changes the shape of the next three weeks, and it determines whether you need the Paid Applications agreement before the first submission. Get it decided this week.
5. **Build B2 — the UGC safety set.** Block/unblock endpoints on the backend; block actions in the feed, chat and seller profile; Blocked Accounts in Settings; the Terms acceptance checkbox at registration; the 24-hour moderation SLA written into the hosted Terms page and into Review Notes. This is the largest engineering item that is *not* optional under either payments option. Start it in parallel with 4.
6. **Deploy the backend so the three pages are live** at `https://api.reelbharat.com/pages/privacy-policy`, `/pages/terms` and `/pages/support`, and the API returns `data.web_url` for the first two. Verify inside the app's WebView, not a browser (§B9).
7. **On the Mac: `flutter clean && flutter pub get && cd ios && pod install --repo-update`.** Expect deployment-target conflicts from Firebase against the Podfile's `platform :ios, '14.0'` (§R2). Fix the Podfile and `IPHONEOS_DEPLOYMENT_TARGET` together. Get a debug build running on a physical iPhone before touching anything else.
8. **Apply the Info.plist changes (§C11)**, add the entitlements file with Push Notifications (§C5), set `TARGETED_DEVICE_FAMILY = 1`, set `DEVELOPMENT_TEAM`, fix `lib/main.dart:49` to portrait-only.
9. **Implement the chosen payments path.** *Done: StoreKit In-App Purchase on iOS (build 5) — do not hide Subscription or Boost.* If Option B: add `lib/core/config/platform_features.dart`, open the create-reel gate on iOS, hide Subscription and Boost, guard the `in_app_update` call — and **confirm with the backend owner** that upload endpoints do not independently enforce the plan quota.
10. **Swap `ffmpeg_kit_flutter_new_min_gpl` for the LGPL build** and replace all 14 `libx264` sites with `h264_videotoolbox` / `h264_mediacodec` (§B5). Re-test the entire create-reel pipeline end to end: merge, subtitles, watermark, gallery save. Get legal's sign-off in parallel.
11. **Regenerate the iOS app icon** from the current Android brand mark, flattened with no alpha, wordmark removed (§B6). Replace the LaunchImage placeholders while you are there (§R5).
12. **Rotate the leaked API keys, untrack `google_keys_local.dart`, restrict the Google keys to the bundle ID** (§R1). Do this before the binary is in strangers' hands, not after.
13. **Register the App ID with Push, create the App Store Connect app record**, and archive + upload build `1.8.0+1` to TestFlight.
14. **Internal TestFlight pass** on real devices: registration OTP, push notification delivery, Razorpay surfaces confirmed absent on iOS, video create/merge/export on the new encoder, block and report both working, Privacy Policy and Terms rendering, Delete Account working.
15. **External TestFlight with at least one tester outside India** to prove the OTP path a reviewer will take (§B4).
16. **Complete App Store Connect metadata** from `store/app-store-connect.md`: screenshots (6.9" and 6.5" iPhone only — no iPad), description, keywords, App Privacy answers, age rating with **Messaging and Chat = Yes** (§2 there), the In-App Purchase products (plans = Non-Renewing Subscription, boosts = Consumable, §3.6 there), content rights, export compliance, and Review Notes carrying the demo account (active plan + at least one listing), the Firebase test number and OTP, the moderation SLA, and the PURCHASES paragraph.
17. **Submit.**

---

## Things that could not be determined from the client, and who must answer

| Question | Who must confirm |
| --- | --- |
| Does the backend run any moderation on reels/listings before or after publish? (§B2 bullet 1) | Backend owner |
| Do reel upload endpoints enforce the subscription quota server-side? (§B1, Option B) | Backend owner |
| Do `GET /support/privacy-policy` and `/support/terms` return `data.web_url` in the live environment? (§B9) | Backend owner |
| Is anyone actioning the `/reel/report-reel` queue within 24 hours, and who? (§B2) | Operations owner |
| Which build is actually live on Play — versionCode 8/1.6 per the brief, or 10/1.8 per `build.gradle.kts`? | Play Console owner |
| Are `assets/video/*.mp4` licensed for commercial redistribution? (§R7) | Whoever sourced them |
| Legal entity name, registered address, support email, support phone, grievance officer, jurisdiction city | Business owner — every `[[TOKEN]]` in this file and in `store/web/*.html` |
| Is `RP Solution LLP` a registered company or a proprietorship? (determines Apple enrolment type) | Business owner |
| Is GPLv3 FFmpeg acceptable risk, or is the LGPL swap mandatory? (§B5) | Legal |
