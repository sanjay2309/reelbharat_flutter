# ReelBharat — App Store Connect submission sheet

Everything Apple will ask for, in the order App Store Connect asks it, with a ready-to-paste value for each field.

**How to use this file.** Work top to bottom. Copy the contents of each fenced block into the named field. Anything written as `[[TOKEN]]` is a business fact that does not exist anywhere in the codebase — fill it in yourself. Do not ship a `[[TOKEN]]` to Apple.

**Tokens used in this file**

| Token | What to replace it with |
| --- | --- |
| `RP Solution LLP` | Registered legal name of the company/proprietorship that owns ReelBharat |
| `RP Solution LLP` | Legal entity name exactly as it appears on the Apple Developer Program account (this is what buyers see as the seller) |
| `Ahmedabad, Gujarat, India` | Full registered postal address |
| `support@reelbharat.com` | Real, monitored support email |
| `+91 90160 60691` | Real support phone number in E.164 form, e.g. +91XXXXXXXXXX |
| `[[GRIEVANCE_OFFICER_NAME]]` | Grievance Officer under the Indian IT Rules |
| `Ahmedabad` | City whose courts have jurisdiction |
| `1 August 2026` | Effective date of the policy/terms |
| `[[APP_REVIEW_CONTACT_NAME]]` | Person Apple can call about the review |
| `[[DEMO_PHONE_10_DIGIT]]` | 10-digit Indian mobile of the live demo account (no +91) |
| `[[DEMO_PASSWORD]]` | Password of that demo account |
| `[[FIREBASE_TEST_PHONE_10_DIGIT]]` | 10-digit number registered as a Firebase test phone number |
| `[[FIREBASE_TEST_OTP_6_DIGIT]]` | The fixed 6-digit code paired with it |
| `[[MARKETING_WEBSITE_URL]]` | Public marketing site, if one exists (optional field — leave blank if not) |

**Verified facts this sheet is built on** (read out of the repo, not assumed):

- Bundle ID `com.reelbharat.app` (`ios/Runner.xcodeproj/project.pbxproj`), iOS deployment target 14.0, `TARGETED_DEVICE_FAMILY = "1,2"` — iPhone **and** iPad today.
- `CFBundleDisplayName` = `Reel Bharat`, `CFBundleName` = `ReelBharat`.
- Flutter `version: 1.0.0+1` in `pubspec.yaml`. Android hardcodes its own `versionCode = 10` / `versionName = "1.8"` in `android/app/build.gradle.kts`, so the pubspec version effectively only reaches the iOS build.
- Login is **phone number + password** (`lib/screens/login_screen.dart`, `lib/providers/auth_provider.dart`). OTP via Firebase Phone Auth (`+91` hardcoded) is used at **registration** and **password reset** only (`lib/screens/otp_verification_screen.dart:141`).
- Sign-in is mandatory to reach any content: `lib/main.dart:85` returns `IntroScreen` unless `auth.isLoggedIn`.
- Delete Account is live at Settings → Delete Account → `POST /user/delete-account` (`lib/screens/settings_screen.dart:173`, `lib/services/api_service.dart:2665`).
- Report a reel is live from the feed with reasons Inappropriate content / Spam / Fraud or Scam / Harassment / Copyright / Other (`lib/screens/home_screen.dart:141`).
- Payments: on iOS, Subscription Plans and Boost are sold **only** through Apple In-App Purchase (`in_app_purchase` / StoreKit 2, `lib/services/iap_service.dart`). Plans are **Non-Renewing Subscriptions** and boosts are **Consumables** (§3.6). Razorpay (`razorpay_flutter`, INR) is used on Android only.
- No analytics, ad, or attribution SDK in `pubspec.yaml`.

---

## 0. Read this first — five things that will get you rejected

Do not open the submission until these are resolved. Each one is a real, verifiable state of the repo today.

### 0.1 Plans and boosts must use In-App Purchase — Guideline 3.1.1 (done in build 5)

Boost Reel and Subscription Plans unlock functionality **inside the app** — extra visibility, more reels, longer validity. Apple classifies that as digital content, and digital content sold in an iOS app must go through In-App Purchase. Build 2 was rejected for selling plans through Razorpay.

Since build 5 the iOS app sells both **only** through StoreKit In-App Purchase (`lib/services/iap_service.dart`, `lib/providers/subscriptions_provider.dart`), and the backend verifies Apple's signed transaction (`POST /plans/activate-subscription-apple`). Razorpay is used on Android only. What is left is App Store Connect work: create every product with the type and ID in **§3.6** — plans as **Non-Renewing Subscriptions**, boosts as **Consumables** — and attach them to the version.

Selling **physical goods between users** is not affected — real-world goods and services stay outside IAP and stay on your own rails. It is only the boost/plan purchases that must move.

### 0.2 Guideline 1.2 UGC controls — mostly closed, one item open

Guideline 1.2 asks for four things from a UGC app (five in practice — see the blockers file). Block-user and the signup agreement gate have now been implemented in this repo; the content-filtering bullet is the one still open.

| Requirement | Status in the code today |
| --- | --- |
| A method for filtering objectionable material | **Missing** — no client-side filter, no acknowledgement gate at signup |
| A mechanism to report offensive content, acted on within 24 hours | Present — **Report reel** from the feed (`POST /reel/report-reel`) and **Report user** from the chat menu (`POST /support/report-user`, saved as a support ticket in the admin panel) |
| The ability to block abusive users | **Present** — block from the reel report sheet and the chat menu; blocked accounts drop out of feed, search and inbox; review/undo under Settings → Blocked Accounts |
| Published contact information so users can reach you | Present once `support@reelbharat.com` is published on the support page |

Both the **Block user** action and the **terms/EULA acknowledgement at registration** (carrying a zero-tolerance line about objectionable content and abusive users) are now implemented — see the blockers file for the file-by-file evidence. What remains for a clean 1.2 answer is the **filtering** bullet: confirm with the backend owner whether the `/reel/*` upload endpoints run any server-side moderation. Apple accepts server-side filtering for this bullet provided you describe it in Review Notes, so if it exists, say so there. Note also that blocks are currently stored on the device only, so they do not follow an account across devices.

### 0.3 `GoogleService-Info.plist` is not in the repo (BLOCKER)

`ios/Runner/` contains no `GoogleService-Info.plist`, and `lib/main.dart` calls bare `Firebase.initializeApp()` with no `firebase_options.dart`. Firebase Auth and Firebase Messaging will not initialise on iOS, which means **registration OTP and push notifications fail on a real device**.

Before any build:

1. In the Firebase console, add an iOS app to project `reel-bharat-407fb` with bundle ID `com.reelbharat.app`.
2. Download `GoogleService-Info.plist` and add it to the **Runner target** in Xcode (target membership ticked, not just dropped in the folder).
3. Add the `REVERSED_CLIENT_ID` from that file as a URL scheme in `Info.plist` — without it, Firebase Phone Auth's reCAPTCHA fallback cannot return to the app. `Info.plist` has no `CFBundleURLTypes` entry at all right now.
4. Upload an **APNs Auth Key (.p8)** to Firebase → Project settings → Cloud Messaging, and enable **Push Notifications** plus **Background Modes → Remote notifications** in Xcode. There is currently no `Runner.entitlements` file in the project.

### 0.4 The app is configured for iPad but is not an iPad app

`TARGETED_DEVICE_FAMILY = "1,2"`. Leave it and Apple reviews on an iPad, requires a 13-inch iPad screenshot set, and expects a working layout in every orientation. This is a phone UI.

Fix: **Xcode → Runner target → General → Supported Destinations** → remove iPad, leaving iPhone only (`TARGETED_DEVICE_FAMILY = 1`). No iPad screenshots are then required.

### 0.5 iPhone landscape is allowed but not designed for

`UISupportedInterfaceOrientations` currently lists Portrait, LandscapeLeft and LandscapeRight, while Android is portrait-locked. A reviewer who rotates the device sees a broken layout. Trim the iPhone array:

```xml
<key>UISupportedInterfaceOrientations</key>
<array>
	<string>UIInterfaceOrientationPortrait</string>
</array>
```

---

## 1. App Information

Where: **App Store Connect → My Apps → ReelBharat → App Information**. These values are shared across every version.

### 1.1 Name — 30 characters max

**Recommended — 28 characters:**

```
ReelBharat: Buy & Sell Reels
```

The brand leads, then the two verbs that describe the product; "Buy", "Sell" and "Reels" are indexed from the name field, which carries more search weight than any other field.

**Alternate A — 28 characters:**

```
ReelBharat - Sell with Reels
```

Uses the onboarding headline from `lib/screens/onboarding_screen.dart` verbatim, so store copy and first-run copy match — at the cost of dropping "Buy".

**Alternate B — 29 characters:**

```
ReelBharat: Video Marketplace
```

Clearest to someone who has never heard of the app, but "Marketplace" is a crowded term and it loses the reel/video-ad hook.

> `CFBundleDisplayName` is currently `Reel Bharat` (with a space) while the Android label is `ReelBharat`. Apple does not require the home-screen name to match the store name, but the inconsistency is avoidable — set `CFBundleDisplayName` to `ReelBharat` in `ios/Runner/Info.plist`.

### 1.2 Subtitle — 30 characters max

Where: the version's **App Store** tab (it is localisable, so it lives with the version, not App Information).

**Recommended — 28 characters:**

```
India's own reel marketplace
```

Echoes the in-app tagline "India's Own Reel Market" and adds "India" and "marketplace" as indexed terms the name does not cover.

**Option B — 27 characters:**

```
Video ads for local sellers
```

Best pure keyword value — indexes "video", "ads", "local", "seller". If you use this, switch to the alternate keyword string in §4.4 so you do not spend characters twice.

**Option C — 28 characters:**

```
Post a reel. Sell it faster.
```

Most benefit-led and reads well under the icon, but "reel" and "Sell" already appear in the name, so it adds almost nothing to search.

### 1.3 Bundle ID

Where: App Information → General Information → Bundle ID. Set once at app creation; permanent.

```
com.reelbharat.app
```

Matches `PRODUCT_BUNDLE_IDENTIFIER` in the Xcode project and the Android `applicationId`. Register this identifier under **Certificates, Identifiers & Profiles → Identifiers** with the **Push Notifications** capability enabled before you create the App Store Connect record.

### 1.4 SKU

Where: App Information → General Information → SKU. Never shown to users; cannot be changed later.

```
REELBHARAT-IOS-001
```

Uppercase, no spaces, identifies the product and platform unambiguously in finance and sales reports.

### 1.5 Primary Language

Where: App Information → Localizable Information → Primary Language.

```
English (U.S.)
```

App Store Connect's English localisations are U.S., U.K., Australia and Canada — there is no "English (India)". Choose English (U.K.) instead only if you want British/Indian spellings throughout, and then keep the description consistent with that choice.

### 1.6 Primary Category

Where: App Information → General Information → Category → Primary.

```
Shopping
```

The core loop is browse a listing, contact a seller, transact — that is Shopping, and it is where classifieds and marketplace apps sit, so it is where your competitive set and your category search traffic are.

**Runner-up: Business.** Business would foreground the seller side (a small shop making video ads), but most users browse rather than post, and buyers search inside Shopping. Do not make Social Networking the primary: it is a weaker keyword environment and it signals to review that you are a social product, which raises the Guideline 1.2 bar you are already short on (§0.2).

### 1.7 Secondary Category

```
Business
```

Covers the seller half — business accounts, subscription plans, boosting. Secondary category has no effect on top-chart placement, so there is no downside. Social Networking is the alternative and is defensible given the reel feed and chat, but it invites more moderation scrutiny for no ranking benefit.

### 1.8 Content Rights

Where: App Information → Content Rights Information.

**Question: "Does your app contain, show, or access third-party content?"**

```
Yes
```

Then tick the confirmation that you have all necessary rights or permission to use that content.

Every reel, image, title and chat message is authored by a user, and users may include third-party music or footage in what they upload. That is third-party content by Apple's definition, and answering "No" on a UGC marketplace is a factual misstatement that undermines you if a copyright complaint later arrives. Your rights come from the licence users grant in the Terms — confirm the published Terms (`https://api.reelbharat.com/pages/terms`, served from the backend's `src/public/legal/terms.html`; `store/web/terms.html` is a copy) contain that content-licence clause before ticking the box. Note the in-app report flow already offers **Copyright** as a reason, which is the takedown path Apple expects to exist.

---

## 2. Age Rating

Where: App Information → Age Rating → **Set Age Rating**.

Apple's 2025 revision replaced the old 12+/17+ tiers with **4+, 9+, 13+, 16+, 18+** and split the form into content questions and capability questions. The wording below matches the current form; if a question is phrased slightly differently in your account, answer it on the same facts.

### 2.1 Content questions

| Question | Answer | Why |
| --- | --- | --- |
| Cartoon or Fantasy Violence | None | No games; the app authors no violent content |
| Realistic Violence | None | — |
| Prolonged Graphic or Sadistic Realistic Violence | None | — |
| Profanity or Crude Humor | None | The app authors none; user content is handled by the UGC question, not here |
| Mature/Suggestive Themes | None | — |
| Horror/Fear Themes | None | — |
| Medical/Treatment Information | None | — |
| Alcohol, Tobacco, or Drug Use or References | None | — |
| Simulated Gambling | None | No game mechanics of any kind |
| Sexual Content or Nudity | None | — |
| Graphic Sexual Content and Nudity | None | — |
| Contests | None | Boost is paid placement, not a contest or sweepstake |
| Real-money gambling | No | — |
| Age assurance / parental controls provided by the app | No | There is no age gate today |

Answer the content rows for **what the app itself contains**, not for what a user might theoretically upload. Apple captures user uploads through the UGC capability question below; double-counting there pushes you to 18+ for no reason.

### 2.2 The capability questions that actually decide the rating

**(a) Messaging and Chat**

```
Yes
```

Buyers and sellers chat one-to-one inside the app (Inbox tab and every listing's Chat button, over Socket.IO). Build 2 was rejected under **Guideline 2.3.6** because this was not declared — answer **Yes**. Report user and Block user are in the chat menu.

**(b) User-generated content and social features**

```
Yes — the app includes user-generated content and user-to-user communication
```

Unavoidable, and it must be Yes: users upload videos, write listing text, and chat one-to-one over Socket.IO. Apple then asks whether that content is moderated and what controls exist. Reporting and blocking are both in place now, so "moderated, with controls" is an honest answer once you can also point to a filtering mechanism (server-side counts — see §0.2). With all three, a marketplace of this shape lands at **13+**.

Claiming moderation you cannot demonstrate is exactly the mismatch review catches, and it costs a full review cycle. If instead you declare frequent or unmoderated UGC, the questionnaire escalates you to 16+ or 18+, shrinking your audience for no gain. Fix the controls; do not buy the higher rating.

**(c) Unrestricted web access**

```
No
```

Here is precisely why, so you can defend it if asked. The app embeds `webview_flutter` in exactly two screens — `lib/screens/privacy_policy_screen.dart` and `lib/screens/terms_conditions_screen.dart`. Both call `GET /support/privacy-policy` or `GET /support/terms` on your own backend (`lib/services/api_service.dart:163`), take the `web_url` the API returns, resolve it against `https://api.reelbharat.com` if it is relative, and load that. Inside that view only `https://api.reelbharat.com/pages/…` (and the page the screen itself loaded) can open; every other link opens in Safari, `mailto:`/`tel:` open Mail and Phone, and any other scheme is blocked (`lib/screens/support_webview_screen.dart`, `_onNavigationRequest`). There is no address bar, no arbitrary URL entry, no in-WebView search, and no user-supplied link is ever loaded into it. That is a first-party document viewer, not a browser, so the answer is **No**.

Two conditions keep that answer true, and both are on you:

- Those two endpoints must only ever return **first-party** `web_url` values. The moment `/support/terms` returns a third-party URL, the honest answer becomes Yes.
- If you later handle links that users post, open them with `url_launcher` in Safari (an external browser does not count as in-app web access) rather than routing them into the WebView.

### 2.3 Resulting rating

```
13+
```

Driven entirely by user-generated content plus person-to-person messaging (**Messaging and Chat = Yes**), with every content category answered None. Record it alongside your Google Play rating, which is set through the separate IARC questionnaire and may legitimately produce a different label.

---

## 3. Pricing and Availability

Where: **My Apps → ReelBharat → Pricing and Availability**.

### 3.1 Price

```
Free (INR 0.00)
```

The download is free; monetisation is boost and subscription, sold on iOS as In-App Purchases (§0.1, §3.6). Do not set a paid price.

### 3.2 Availability

```
India only for the first release; expand once IAP pricing and support load are proven
```

The app is India-specific by design — INR pricing, `+91` hardcoded in the OTP flow, State/Area from Indian geography, Hindi and Gujarati voiceover. Restricting availability does **not** hinder App Review: reviewers get access regardless of the storefronts you select, so this costs you nothing. "All countries and regions" is equally acceptable if you want maximum reach; Apple does not reject India-focused apps for being listed globally.

### 3.3 Pre-Orders

```
Off
```

Pre-orders only earn their complexity when there is a marketing push behind a dated launch.

### 3.4 Release option (set on the version)

```
Manually release this version
```

You control the moment it goes live, so a last-minute backend problem means holding the release rather than pulling a live app.

### 3.5 Agreements required before you can submit

Where: **App Store Connect → Business** (formerly Agreements, Tax, and Banking).

| Agreement | Needed | Note |
| --- | --- | --- |
| Apple Developer Program License Agreement / Free Apps | Yes | Accepted at enrolment. Check there is no pending "new terms" banner — that silently blocks submissions. |
| **Paid Applications Agreement** | **Yes** | Required the moment you add In-App Purchase, even though the app itself is free. Needs the legal entity, a **bank account** for payouts, and **tax forms** (US W-8BEN-E for an Indian entity, plus Indian tax details). This has the longest lead time of anything in this document — start it today. |

Until the Paid Applications Agreement shows **Active**, In-App Purchase products cannot be submitted for review and the boost/subscription flows will not work in the sandbox.

### 3.6 In-App Purchase products

Where: **My Apps → ReelBharat → Monetization → In-App Purchases**. Create one product per active plan row in the backend `plans` table.

| What the app sells | App Store Connect type | Product ID |
| --- | --- | --- |
| Subscription Plans (`plan_category = subscription`) | **Non-Renewing Subscription** | `com.reelbharat.app.plan.<id>` |
| Boost (`plan_category = boost`) | **Consumable** | `com.reelbharat.app.boost.<id>` |

- `<id>` is the plan's `plans.id`. If `plans.apple_product_id` is set for a plan, that value is the product ID instead (`PlanItem.storeProductId` in `lib/models/plans_model.dart`; the backend's `findPlanForProduct` accepts both forms).
- **Plans are not auto-renewable.** The app sells each plan as a one-time payment for the period (or number of reels) shown on the plan, and says "Does not renew automatically" beside the Buy button. Do not create them as Auto-Renewable Subscriptions and do not create a subscription group — non-renewing subscriptions do not use one.
- Boosts are bought again each time and are applied to the listing they were bought for.
- Each product needs a reference name, a price, an English display name and description, and a review screenshot, and must be **Ready to Submit** and added to the version before you submit it.
- App Review buys in the **sandbox** against the production backend, and the backend accepts sandbox transactions, so the demo account (§5.4) can complete a purchase.

---

## 4. Version Information — the 1.0 iOS listing

Where: **My Apps → ReelBharat → iOS App → 1.0 Prepare for Submission → App Store tab**.

### 4.1 Promotional Text — 170 characters max

Editable without submitting a new build, so use it for anything time-sensitive.

**159 characters:**

```
Post what you sell as a short reel, add an AI voiceover in English, Hindi or Gujarati, and let buyers find you by scrolling. Chat, save and boost from one app.
```

Leads with the one thing no other classifieds app does (video ad + AI voiceover), names the three real languages from `lib/screens/create_reel_screen.dart`, and stops well short of the limit so it does not truncate on smaller devices.

### 4.2 Description — 4000 characters max

**2616 characters** — the exact text to paste:

```
Your product deserves more than a photo.

ReelBharat is a video-first marketplace built in India. Instead of a flat listing, you post a short vertical reel - your product, in motion, in your own voice - and buyers find it the way they already watch video.

WHAT YOU CAN DO

Post a listing as a reel
Record a video in the app or pick one from your gallery, choose a template, add your title, price and details, and publish. Your reel goes straight into the feed.

Let AI write and speak your ad
ReelBharat can generate a short spoken script for what you are selling, then turn it into a natural voiceover - in English, Hindi or Gujarati. Subtitles are timed for you, and the finished reel is exported ready to post. You can also save it to your phone gallery to share anywhere else.

Discover by scrolling
The home screen is a full-screen vertical reel feed. Swipe for the next listing, filter by category from the slider at the top, or search when you already know what you want.

Talk to the seller
Every listing opens into a real-time one-to-one chat. Ask about condition, price or availability, and get a push notification when someone replies, so you never miss a buyer.

Keep track of everything
Save any listing to Saved Listings and come back to it later. Everything you post stays under My Listings, where you can edit it, repost it or remove it.

Reach more people
Boost a reel to put it in front of more viewers, or take a subscription plan for ongoing visibility. Every plan, its validity and its price are shown in the app before you pay.

Make it yours
Pick the categories you care about, choose your language, switch between light and dark, and set up your profile as an individual seller or as a business.

MADE IN INDIA
ReelBharat is built for Indian buyers and sellers. Sign up with your phone number, verify it by OTP, and choose your State and Area so people near you see what you are selling. Prices are in rupees.

YOU STAY IN CONTROL
Report any reel straight from the feed if something looks wrong. Change your password, review your notifications, and delete your account and its data at any time from Settings.

A NOTE ON SAFETY
ReelBharat is a platform that connects buyers and sellers. Listings are created by users. We are not a party to any transaction, and we do not own, inspect or guarantee any item that is listed. Meet in a safe public place, check what you are buying before you pay, and use your own judgement.

Support: https://api.reelbharat.com/pages/support
Privacy Policy: https://api.reelbharat.com/pages/privacy-policy
Terms & Conditions: https://api.reelbharat.com/pages/terms
```

Notes on how it is written, because several choices are deliberate:

- **The hook is one line and it is a contrast**, not a feature. "Your product deserves more than a photo" states the problem the whole app exists to solve before naming a single feature.
- **Every claim maps to code.** Edit/repost/remove match `POST /reel/edit-reel`, `/reel/repost-reel`, `/reel/delete-reel`. "People near you" matches `GET /reel/get-popular-near-me`, which takes `state`, `city` and `area`. The three languages match the script/TTS language map. Nothing here is aspirational padding.
- **No reach claims.** The onboarding string says "Reach millions of buyers across India" — that is fine as in-app aspiration, but stating it in the store description is an unverifiable claim, so it is dropped entirely rather than softened.
- **No keyword stuffing, no platform mentions, no competitor names.** The description is not indexed for search on the App Store, so stuffing it costs readability and buys nothing.
- **Symbols are almost absent.** Plain hyphens, no emoji, no bullet glyphs, no box-drawing. Section headers in caps do the scanning work and survive every locale and font size.
- **The safety paragraph is doing legal work.** It states you are a venue and not a party to transactions, which is the same position your Terms take, and it sits before the links so a reviewer reads it.
- The three URLs at the end are the support/privacy/terms pages the backend serves under `/pages/`; the app's own Privacy Policy and Terms screens load the same pages.

**If you need the 4000 characters later**, the natural expansion points are a "Who it is for" section and a short FAQ — but do not list specific categories, because categories come from the API (`GET` categories) and would become wrong the moment the catalogue changes.

### 4.3 "Short description" — what Apple actually offers

**The App Store has no field called "Short description."** That name comes from Google Play. On the App Store the short-copy slots are the Subtitle and the Promotional Text, so here are all three values you might mean.

**(a) App Store Subtitle — 30 char limit, 28 used:**

```
India's own reel marketplace
```

**(b) App Store Promotional Text — 170 char limit, 159 used:**

```
Post what you sell as a short reel, add an AI voiceover in English, Hindi or Gujarati, and let buyers find you by scrolling. Chat, save and boost from one app.
```

**(c) Google Play "Short description" — 80 char limit, 72 used** (ReelBharat is already live on Play at versionCode 8 / 1.6, so this is the field that name really maps to):

```
Sell with short video reels. Buyers scroll, chat and buy. Made in India.
```

Fits the Play card without truncation, front-loads the differentiator, and closes on the positioning line the app already uses in-product.

### 4.4 Keywords — 100 characters max, comma-separated, no spaces after commas

**Use with the recommended Subtitle "India's own reel marketplace" — 98 characters:**

```
classified,secondhand,used,resell,bazaar,dukaan,vyapar,shopping,seller,local,ad,video,deal,listing
```

**Use with Subtitle Option B "Video ads for local sellers" — 99 characters:**

```
classified,secondhand,used,resell,bazaar,dukaan,vyapar,shopping,marketplace,india,deal,listing,shop
```

The rules that shaped both strings:

- **Separate with commas and no spaces.** A space after a comma is counted as a character and wastes roughly one keyword per string.
- **Never repeat a word that is already in the App Name or Subtitle.** Apple indexes name, subtitle and keywords together, so "reel", "buy", "sell", "reels", "India" and "marketplace" are already covered by the recommended name/subtitle pair and are deliberately absent from string (a). Note how string (b) adds "marketplace" and "india" back precisely because Option B's subtitle drops them.
- **Singular only, never plurals.** Apple matches both forms from one entry, so "listing" also matches "listings" and "deal" also matches "deals". Adding both is a pure waste.
- **No competitor brand names, ever.** Naming another marketplace app in your keywords is a Guideline 5.2 trademark issue and a straightforward rejection.
- **No "app", "free", "best", "top", or your own brand name.** Your brand already ranks from the Name field; the generic superlatives rank for nothing.
- **Apple auto-combines keywords into phrases**, so "video" plus "ad" already covers "video ad" — you never need to spend characters on multi-word phrases.
- The Hinglish terms (`bazaar`, `dukaan`, `vyapar`) are there because that is genuinely how Indian sellers search, and they are unclaimed by the English-language competitive set.

### 4.5 What's New in This Version

**App Store Connect does not show this field for a first release.** "What's New in This Version" only appears once there is a previously published version to compare against, so on 1.0 you will not see it at all. That is expected — do not go hunting for it.

Keep this text ready for the first update (1.0.1 or 1.1), and use it if the field does appear because you numbered the first iOS release above 1.0:

```
Hello, iPhone.

ReelBharat is now on iOS. Post what you are selling as a short vertical reel, add an AI voiceover in English, Hindi or Gujarati, and let buyers discover you by scrolling.

- Full-screen vertical reel feed with category filters and search
- Create a reel from your camera or gallery, with AI script and voiceover
- Real-time chat with buyers and sellers, plus push notifications
- Saved Listings and My Listings to keep track of everything
- Light and dark themes

Found something we should fix? Tell us from Profile then Help & Support.
```

Opens by naming the actual news, lists only what a user can see and touch, and closes with a support route — which quietly reduces one-star "no way to contact anyone" reviews.

### 4.6 Support URL — required

```
https://api.reelbharat.com/pages/support
```

Served by the backend from `src/public/legal/support.html` (`store/web/support.html` is a copy). It goes live with the **next backend deploy** — the old `https://api.reelbharat.com/support` URL returns 404, so do not use it. Apple loads this URL during review, so open it before you submit: it must return a real page — not a 404, not a redirect to a login. Make sure the page shows the support email in plain text, because Guideline 1.2 requires published contact information for a UGC app.

### 4.7 Marketing URL — optional

```
[[MARKETING_WEBSITE_URL]]
```

**Leave this field blank if there is no real marketing site.** It is optional, and a URL that 404s or parks on a domain-for-sale page is a Guideline 2.3.10 rejection. Do not point it at the API host as a placeholder.

### 4.8 Privacy Policy URL — required

```
https://api.reelbharat.com/pages/privacy-policy
```

The same URL the in-app Privacy Policy WebView resolves to (`GET /support/privacy-policy` returns it as `web_url`), so the reviewer sees an identical document in the app and in the listing. It is served from the backend's `src/public/legal/privacy-policy.html`; `store/web/privacy-policy.html` is a copy kept in sync. The old `…/support/privacy-policy` URL returns 404. Apple checks that this URL loads.

### 4.9 Copyright

Where: the version's App Store tab → General Information → Copyright. Enter the year of first publication and the rights holder; App Store Connect renders the © symbol itself.

```
2026 RP Solution LLP
```

Use the same entity that holds the Apple Developer account (`RP Solution LLP`) unless a different company genuinely owns the copyright — a mismatch between the seller name and the copyright line is a question you do not want to answer mid-review.

### 4.10 Version and Build numbering

**Set the App Store Connect "Version" to:**

```
1.0.0
```

**And leave the Flutter pubspec at:**

```yaml
version: 1.0.0+1
```

Here is the situation and why 1.0.0 is right despite Android being on 1.8.

`pubspec.yaml` says `1.0.0+1`, which Flutter maps to `CFBundleShortVersionString = 1.0.0` (the marketing version users see) and `CFBundleVersion = 1` (the build number). Android does **not** read from the pubspec at all — `android/app/build.gradle.kts` hardcodes `versionCode = 10` and `versionName = "1.8"` — so changing the pubspec version affects only iOS. There is no conflict to resolve.

The two version strings are also completely independent on the two stores; no user ever sees both, and there is no requirement that they match. Starting iOS at 1.0.0 is the honest signal that this is the first iOS release, and it leaves you the entire 1.x range. Jumping straight to 1.8.0 to "match" Android buys nothing and implies eight iOS releases that never happened.

If you would rather keep one mental model across platforms, set `version: 1.8.0+1` instead and note it in the release log — both are defensible, but pick one now and stay consistent.

The rules that actually matter to Apple:

- **Version** (`CFBundleShortVersionString`) must be one to three period-separated integers, e.g. `1.0.0`. Each new App Store version must be numerically higher than the last.
- **Build** (`CFBundleVersion`) must be **unique for every upload within a version**. If TestFlight rejects an upload with "the build number has already been used", bump the build, not the version.
- Do **not** edit `Info.plist` directly — both keys are already `$(FLUTTER_BUILD_NAME)` and `$(FLUTTER_BUILD_NUMBER)`, which is correct. Change the pubspec, or override at build time:

```bash
flutter build ipa --release --build-name=1.0.0 --build-number=2
```

Practical rhythm: every time you upload a new binary for the same 1.0.0 submission, increment only the build number — `1.0.0+1`, `1.0.0+2`, `1.0.0+3`.

---

## 5. App Review Information

Where: the version's App Store tab → **App Review Information**, at the bottom of the page.

### 5.1 Sign-In Required

```
Yes (tick the box)
```

`lib/main.dart:85` returns `IntroScreen` unless the user is logged in, so a reviewer sees nothing without an account. Not providing credentials here is the single most common cause of a Guideline 2.1 "we were unable to review" bounce.

### 5.2 Demo Account — User Name

The field is labelled "User Name", but this app logs in with a phone number, so put the phone number in it.

```
[[DEMO_PHONE_10_DIGIT]]
```

Enter the 10 digits only, with no `+91` and no spaces — `lib/screens/login_screen.dart:77` validates for exactly a 10-digit number and will reject anything else.

### 5.3 Demo Account — Password

```
[[DEMO_PASSWORD]]
```

### 5.4 Preparing the demo account (do this before you submit)

Two separate things are needed, and conflating them is where teams lose a review cycle.

**Login itself does not need OTP.** `AuthProvider.login()` posts phone plus password to `/auth/login` and returns a JWT. So a reviewer can sign in with the credentials above and never see an OTP screen. Create that account on production, keep it active, and give it:

- an **active listing plan** — creating a reel and buying a Boost both require one (buy it in TestFlight with a Sandbox Apple Account; the production backend accepts sandbox purchases);
- **at least one published listing**, so the reviewer can open **My Listings → Boost** and test the boost purchase;
- at least one saved listing and one chat thread, so the app is not an empty shell.

Check the plan has not expired, and its reel quota is not used up, on the day you submit. **Do not delete the account** — deleting an account also removes its listings, and a deleted demo account fails the next review.

**OTP is still reachable, so it must still work for the reviewer.** `lib/screens/otp_verification_screen.dart:141` calls `FirebaseAuth.instance.verifyPhoneNumber(phoneNumber: '+91${widget.phone}')` during registration and password reset. An Apple reviewer in California cannot receive an Indian SMS. If they try to register a new account — and reviewers frequently do, to see the full signup flow — they hit a dead end and file a 2.1 rejection.

Fix it with a Firebase test phone number, which returns a fixed code without sending any SMS:

1. Firebase console → project **reel-bharat-407fb** → **Authentication** → **Sign-in method**.
2. Open the **Phone** provider (it must be enabled).
3. Expand **Phone numbers for testing (optional)**.
4. Add the number in full international form, e.g. `+91[[FIREBASE_TEST_PHONE_10_DIGIT]]`, and pair it with a fixed code such as `[[FIREBASE_TEST_OTP_6_DIGIT]]`.
5. Save. Up to 10 test numbers are supported.

Why this specifically solves the problem: a test number never sends an SMS, never consumes SMS quota, and — importantly on iOS — bypasses APNs silent-push and reCAPTCHA verification entirely, so it works even while §0.3 is still being finished. Use a number that is not a real subscriber's, and remove it once you no longer need it.

Also register the same test number as a real account on your backend if registration checks for an existing user, so the reviewer's path does not fail one step after the OTP succeeds.

### 5.5 Notes for Review

Paste this whole block into **Notes**:

```
ABOUT THE APP
ReelBharat is a video-first classifieds marketplace for India. Sellers post a short vertical video ("reel") advertising a product or service; buyers scroll a full-screen vertical feed, filter by category, search, save listings, and message the seller directly in the app. All goods and services listed are physical, real-world items sold between users.

SIGN IN
Sign-in is required to see any content. Please use the demo account in the fields above.
  Phone number: [[DEMO_PHONE_10_DIGIT]]   (enter the 10 digits only, without +91)
  Password: [[DEMO_PASSWORD]]
Login uses phone number and password only. No OTP is needed to sign in.

IF YOU WANT TO TEST REGISTRATION OR PASSWORD RESET
Those two flows send a one-time code by SMS through Firebase Phone Authentication, and the number format is fixed to India (+91). Because an SMS cannot reach you outside India, we have registered a Firebase test phone number that returns a fixed code without sending an SMS:
  Phone number: [[FIREBASE_TEST_PHONE_10_DIGIT]]   (10 digits only)
  Verification code: [[FIREBASE_TEST_OTP_6_DIGIT]]
Enter that code on the OTP screen and verification will succeed.

WHERE TO FIND THE MAIN FLOWS
  Home (bottom tab 1) - vertical reel feed. Swipe up for the next listing. Category slider at the top. Tap a reel to open the listing detail.
  Search (bottom tab 2) - keyword search across listings.
  Post (bottom tab 3, centre "+") - create a reel: pick or record a video, choose a template, optionally generate an AI script and AI voiceover in English, Hindi or Gujarati, then publish.
  Inbox (bottom tab 4) - real-time one-to-one chat with buyers and sellers.
  Profile (bottom tab 5) - My Listings, Saved Listings, Subscription Plans, Notifications, Settings, Help & Support, Privacy Policy, Terms & Conditions.

PERMISSIONS AND WHEN THEY ARE ASKED
  Camera and Microphone - only when you choose to record a video inside Create Reel.
  Photo Library - only when you pick an existing video, and to save a finished reel to your gallery.
  Notifications - for chat messages and listing activity.
The app requests no location permission. The State and Area on the profile are typed and selected by the user from a Google Places autocomplete list; device GPS is never accessed.

CONTENT MODERATION
Every reel can be reported from the feed: tap the overflow (three dots) on any reel, choose "Report reel", pick a reason (Inappropriate content, Spam, Fraud / Scam, Harassment, Copyright, Other), add a description and submit. Reports go to our moderation queue and are actioned within 24 hours; violating content and the accounts behind it are removed. In a chat, the menu (three dots, top right) has "Report user", which sends a report with a reason to our moderation queue, and "Block user". Users can also block an abusive user from the reel report sheet; blocking hides that user's reels and the conversation with them. Our Terms of Service state a zero-tolerance policy for objectionable content and abusive behaviour, and users accept them at registration.

ACCOUNT DELETION
Account deletion is available in the app at Profile > Settings > Delete Account. It permanently deletes the account and its associated data after a confirmation dialog.

PURCHASES
Subscription Plans (Profile > Subscription Plans) and Boost (Profile > My Listings > Boost) are sold only through Apple In-App Purchase. Plans are Non-Renewing Subscriptions: a one-time payment for the period (or number of reels) shown on the plan, which does not renew automatically. Boosts are Consumables. Restore Purchases is on the Subscription Plans screen. The demo account already has an active plan and a listing, so Boost can be tested on it, and sandbox purchases are accepted. No external payment method or link is offered for digital items.
All transactions for the physical goods and services listed by users happen directly between buyer and seller outside the app.

THIRD-PARTY SERVICES
  Firebase Authentication (phone OTP) and Firebase Cloud Messaging (push).
  Google Gemini - generates the optional AI ad script.
  Sarvam AI - generates the optional AI voiceover.
  Google Places and Geocoding - State and Area lookup from user-typed text.
The app contains no analytics SDK, no advertising SDK, and no tracking or attribution SDK. It does not track users across other companies' apps or websites, so no App Tracking Transparency prompt is presented.

CONTACT
[[APP_REVIEW_CONTACT_NAME]], support@reelbharat.com, +91 90160 60691
Support page: https://api.reelbharat.com/pages/support
Privacy Policy: https://api.reelbharat.com/pages/privacy-policy
Terms & Conditions: https://api.reelbharat.com/pages/terms

Thank you for reviewing ReelBharat.
```

Two checks before you paste that text:

- The **CONTENT MODERATION** paragraph describes Report reel, Report user and Block user, and the registration-time terms acceptance. All four are in the app now (§0.2). Report user needs the backend deploy that adds `POST /support/report-user`.
- The **PURCHASES** paragraph is true only once every product in §3.6 exists in App Store Connect and is attached to the version, and the demo account has an active plan and a listing (§5.4).

Everything else in the block is verified against the source and can be pasted as-is.

### 5.6 Contact Information

Where: App Review Information → Contact Information. This is the person Apple calls or emails about *this review*, not general user support.

| Field | Value |
| --- | --- |
| First Name | `[[APP_REVIEW_CONTACT_NAME]]` (first name only) |
| Last Name | `[[APP_REVIEW_CONTACT_NAME]]` (surname only) |
| Phone Number | `+91 90160 60691` — E.164 with country code, e.g. +91XXXXXXXXXX |
| Email | `support@reelbharat.com` |

Use a mailbox somebody reads **daily**. Apple sends rejection detail and reviewer questions here, and an unanswered reviewer question stalls the submission indefinitely rather than failing it visibly.

### 5.7 Attachment

Optional; one file, up to 50 MB.

Attach one only if it removes work for the reviewer. Worth attaching here:

- A **short screen recording** of registration using the Firebase test number, showing the fixed OTP being accepted. This pre-empts the most likely 2.1 bounce.
- A **one-page PDF** of the moderation flow — report sheet, reasons list, blocked-user behaviour — if you are relying on §0.2 being newly shipped.

Do not attach credentials in a file; they belong in the Demo Account fields where the reviewer expects them.

---

## 6. App Privacy

Where: **My Apps → ReelBharat → App Privacy** (a separate section from the version — it is edited independently and published with the next release).

**The full answers live in the companion privacy file in this same `store/` folder.** Work from that document rather than re-deriving anything here; duplicating the label answers in two places is how they drift apart, and a mismatch between your labels, your policy and your actual data flows is a Guideline 5.1.1 problem.

The four things to carry over into this checklist, because other fields depend on them:

| Field | Answer |
| --- | --- |
| Privacy Policy URL | `https://api.reelbharat.com/pages/privacy-policy` (same as §4.8) |
| **Data Used to Track You** | **None** — there is no analytics, ad, attribution or tracking SDK in `pubspec.yaml`, and no data leaves the app for cross-company advertising or measurement |
| Data Linked to You | Yes — name, phone, email, coarse location (State/Area, user-typed), user content, purchases, identifiers |
| Data Not Linked to You | None |

The published policy at that URL must describe exactly the same data as the labels. It is served from the backend's `src/public/legal/privacy-policy.html`; `store/web/privacy-policy.html` in this repo is a copy — keep the two identical.

---

## 7. Assets required

### 7.1 App Icon

| Requirement | Value |
| --- | --- |
| Size | 1024 × 1024 pixels |
| Format | PNG (or JPEG), flattened |
| Colour space | sRGB or Display P3 |
| Alpha channel | **None** — must be fully opaque |
| Corners | **Square** — do not round them yourself |
| Layers, padding, transparency | None |
| Where it comes from | The `AppIcon` asset catalog inside the binary, not an upload in App Store Connect |

Current state: `ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png` is present, is exactly 1024 × 1024, and is PNG colour type 2 (RGB, **no alpha**) — so it already satisfies the hard rules. Verify any replacement the same way:

```bash
python -c "import struct;d=open('ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png','rb').read();print(struct.unpack('>II',d[16:24]),'colortype',d[25])"
```

Colour type must print `2` (RGB) or `0` (greyscale). A `6` means RGBA and the upload will be rejected with "Invalid large app icon… can't be transparent nor contain an alpha channel".

Two design notes specific to this icon: iOS masks it to a squircle, so keep the ReelBharat mark inside the middle ~80% or the corners will clip it; and because the brand primary `#E85D2C` is a warm orange, check it still reads against both the light and dark home-screen wallpapers rather than only on white.

### 7.2 Screenshots

Where: the version's App Store tab → Previews and Screenshots, per display size.

**Which sizes you must upload.** App Store Connect now scales down from the largest size, so you no longer need one set per device:

| Display size | Portrait pixel dimensions | Required? |
| --- | --- | --- |
| **iPhone 6.9"** | **1320 × 2868** or **1290 × 2796** | **Yes — this is the only mandatory iPhone set** |
| iPhone 6.5" | 1242 × 2688 or 1284 × 2778 | No — auto-scaled from 6.9" |
| iPhone 5.5" | 1242 × 2208 | No longer required |
| iPad 13" | 2064 × 2752 or 2048 × 2732 | **Only if the app supports iPad** |

**Declaring iPhone-only.** The project currently ships `TARGETED_DEVICE_FAMILY = "1,2"`, which means iPad is supported and the 13-inch iPad set becomes mandatory. To go iPhone-only: **Xcode → Runner target → General → Supported Destinations → remove iPad** (leaving iPhone), rebuild, and upload. App Store Connect reads device support from the binary — there is no toggle in the web UI — and once the iPad build is gone the iPad screenshot slot disappears with it.

**How many.** Minimum 1 per required display size; maximum 10. Upload **6**. The first three are what appears in search results before anyone taps through, so they carry most of the weight.

**Which screens of this app to shoot, in this order:**

1. **The vertical reel feed** (Home), mid-scroll, showing a real listing with its price and the category slider at the top. This is the product in one image — lead with it.
2. **Listing detail**, showing the price, the seller and the Chat action. Answers "what happens when I tap".
3. **Create Reel — the AI step**, with the generated script visible and the language selector showing English / Hindi / Gujarati. This is the differentiator no competitor screenshot has.
4. **Chat**, a short real-looking buyer/seller exchange about an item. Proves the transaction actually completes inside the app.
5. **Search and categories**, showing results for a common query. Reassures buyers the catalogue is real.
6. **Profile with My Listings / Saved Listings**, showing several posted items. Closes the loop for the seller persona.

Shoot them on a 6.9-inch simulator (iPhone 16 Pro Max) in light mode, with a clean status bar (full signal, full battery, 9:41). Use real seeded listings — placeholder text and grey boxes read as an unfinished app to reviewers and users alike.

**Captions.** Burn a short caption into the top ~20% of each image, above the device frame or above the UI:

1. "Sell it in a reel, not a photo"
2. "Buyers message you directly"
3. "AI writes and speaks your ad"
4. "Chat, agree, done"
5. "Search anything, near you"
6. "Every listing in one place"

Four to six words each, sentence case, one idea per screenshot, and no caption that merely names the screen ("Home Screen" teaches nobody anything). Keep the type large enough to read in the search-results thumbnail, which is where most people will actually see it, and keep the brand orange for emphasis rather than for whole lines of text.

### 7.3 App Preview video — optional

| Spec | Value |
| --- | --- |
| Length | 15–30 seconds (hard limits) |
| Count | Up to 3 per display size |
| Resolution (6.9" portrait) | 1290 × 2796, or 886 × 1920 |
| Format | .mov, .m4v or .mp4 |
| Codec | H.264 or Apple ProRes 422 |
| Frame rate | 30 fps |
| Max size | 500 MB |
| Audio | Optional; it is muted on first autoplay, so the video must work silently |
| Capture rule | Must be footage of the app itself — no live action, no hands, no marketing montage |

**Is it worth doing for this app? Yes, more than for most apps** — and this is the rare case where that is genuinely true rather than a default recommendation. ReelBharat is a video product whose whole pitch is motion; a static screenshot of a paused reel actively undersells it. A 20-second preview that shows a thumb swiping the feed, then a reel being created with the AI voiceover playing, communicates more than all six screenshots together.

Two practical notes: it autoplays muted, so put the voiceover moment on screen as visible subtitles rather than relying on sound; and record it from the simulator or a device screen recording, then trim to exactly the swipe → create → publish arc. Skip it only if it would delay the submission — screenshots alone are sufficient to ship.

---

## 8. Declarations before you hit Submit

### 8.1 Export Compliance

Every upload triggers "Does your app use encryption?" unless you answer it once in `Info.plist`. Add this key so the question stops appearing and no build sits waiting on a manual answer:

```xml
<key>ITSAppUsesNonExemptEncryption</key>
<false/>
```

Place it anywhere inside the top-level `<dict>` of `ios/Runner/Info.plist`.

**Why `false` is correct here.** The key does not ask whether you use encryption — every app does. It asks whether you use encryption that is **not exempt** under US export regulations. ReelBharat's cryptography is entirely:

- **HTTPS/TLS** to `api.reelbharat.com`, Firebase, Gemini, Sarvam, Google Places and Razorpay — this is the standard exemption, and `NSAllowsArbitraryLoads` is already `false`, so all production traffic is TLS.
- **Platform-provided crypto** through iOS itself and through Firebase's SDKs.
- The Dart `crypto: ^3.0.6` package, which computes **hashes** (MD5/SHA). Hashing is not encryption and is explicitly outside scope.

None of that is proprietary or non-standard, so `false` is accurate. With the key set to `false`, App Store Connect also skips the follow-up questions about proprietary algorithms and the France availability declaration.

**When this answer would change:** if you ever add your own encryption implementation, encrypt user files at rest with a non-platform algorithm, or ship a VPN/secure-messaging feature. Then it becomes `true`, and you owe an annual self-classification report and possibly a CCATS/ERN. Do not set `true` "to be safe" — it creates compliance obligations you do not have.

### 8.2 Content Rights declaration at submission

```
Yes — the app contains third-party content, and I have the necessary rights or permission
```

Same answer as §1.8, restated at submission time. It is true because the catalogue is entirely user-generated, and your rights come from the licence in your Terms.

### 8.3 Advertising Identifier (IDFA)

**Question: "Does this app use the Advertising Identifier (IDFA)?"**

```
No
```

Verified: `pubspec.yaml` contains no ad network, no attribution SDK, no Firebase Analytics, no AppsFlyer/Adjust/Branch, and no MMP of any kind. Nothing in the app serves ads, attributes installs, or measures ad performance.

Answering `No` while a dependency quietly links `AdSupport.framework` is a common and avoidable rejection — a transitive pod can pull it in without you knowing. Verify after `pod install`:

```bash
grep -rl "AdSupport\|ASIdentifierManager" ios/Pods/ 2>/dev/null
```

An empty result confirms `No`. If something does show up, identify which pod it is before answering — and if it is genuinely unused by your code, the fix is to remove or replace that dependency, not to change the answer.

### 8.4 App Tracking Transparency — no prompt required

You do **not** need `NSUserTrackingUsageDescription` in `Info.plist`, and you must **not** call `ATTrackingManager.requestTrackingAuthorization`.

ATT is required only when an app tracks — Apple's definition being linking user or device data collected in your app with data collected by **other companies'** apps, websites or offline properties for advertising or measurement, or sharing that data with a data broker. ReelBharat does none of that:

- No advertising SDK, no ad network, no ad serving anywhere in the project.
- No analytics SDK at all — Firebase Analytics is not in `pubspec.yaml`; only Auth and Messaging are.
- No attribution or measurement SDK, no data broker integration.
- The identifiers that do exist — the server user id, the FCM push token, the JWT in `shared_preferences` — are first-party, used to run the service, and are never combined with data from another company's properties.
- Razorpay, Gemini, Sarvam, Google Places and Firebase are processors performing a function you requested (take a payment, generate a script, synthesise speech, resolve an address, deliver a push). Sending data to a processor for your own purposes is not tracking.

Consequences to keep consistent across the submission: **Data Used to Track You must be "None"** in App Privacy (§6), and adding an ATT prompt anyway would be worse than useless — Apple rejects ATT prompts shown by apps that do not actually track.

If you later add an ad network or an attribution SDK, all of this reverses at once: you add the usage description, you show the prompt before any tracking, you revise the labels, and you revise the privacy policy.

### 8.5 Account deletion — already satisfied

Guideline 5.1.1(v) requires any app that supports account creation to also support account deletion from within the app. **This is already implemented**, so no work is needed — just make sure the reviewer can find it.

| | |
| --- | --- |
| Where the user finds it | Profile → Settings → **Delete Account** (shown in destructive red) |
| Code | `lib/screens/settings_screen.dart:173`, confirmation dialog at `:19` |
| Backend | `POST /user/delete-account` (`lib/services/api_service.dart:2665`) |
| Behaviour | Confirmation dialog → Cancel or Delete → account and associated data removed |

What the backend does: `POST /user/delete-account` marks the account deleted and, in the same transaction, removes all of that account's reels from the feed, search, profile pages and listing detail (`backend/src/app/controllers/userController.js`). Logging in again with that phone number fails, and registering again creates a new, empty account (Apple has begun testing this by re-logging-in afterwards). The path is stated in the Notes for Review (§5.5). Do not offer "email us to delete your account" as the mechanism — an in-app path is mandatory and you already have one.

---

## 9. Build and upload

Quick reference, since several of these bite on a first iOS release.

```bash
flutter clean
flutter pub get
cd ios && pod install && cd ..
flutter build ipa --release --build-name=1.0.0 --build-number=1
```

Then upload `build/ios/ipa/*.ipa` with **Transporter** (or Xcode → Product → Archive → Distribute App).

| Item | Value / note |
| --- | --- |
| Signing | Automatic signing with the team that owns `com.reelbharat.app`; the identifier must exist in Certificates, Identifiers & Profiles with Push Notifications enabled |
| Capabilities to enable | Push Notifications; Background Modes → Remote notifications |
| Missing file | `ios/Runner/GoogleService-Info.plist` must be added to the Runner target first (§0.3) |
| Deployment target | 14.0, set by the Podfile because ffmpeg_kit requires it — do not lower it |
| Bitcode | Not applicable; Apple removed it |
| First upload latency | Allow 15–60 minutes for processing before the build appears in the version |
| TestFlight | Run at least one internal TestFlight install on a real device before submitting — Firebase phone auth and push both fail silently in the simulator |

---

## 10. Submission checklist

Every field in this document, in submission order. Tick as you go.

### Apple Developer account

| # | Field / task | Where | Done |
| --- | --- | --- | --- |
| 1 | Apple Developer Program membership active | developer.apple.com | ☐ |
| 2 | Identifier `com.reelbharat.app` registered, Push Notifications enabled | Certificates, Identifiers & Profiles | ☐ |
| 3 | APNs Auth Key (.p8) created and uploaded to Firebase | Keys → Firebase Cloud Messaging | ☐ |
| 4 | Developer Program License Agreement current (no pending terms banner) | App Store Connect → Business | ☐ |
| 5 | **Paid Applications Agreement active** (entity + bank + tax) | App Store Connect → Business | ☐ |

### Blockers from §0

| # | Field / task | Where | Done |
| --- | --- | --- | --- |
| 6 | Boost/Subscription sold only through In-App Purchase on iOS (done in build 5) | App code | ☐ |
| 7 | Block user (feed + chat) and Report user (chat) implemented | App code | ☐ |
| 8 | Terms/EULA acknowledgement added at registration | App code | ☐ |
| 9 | `GoogleService-Info.plist` added to the Runner target | `ios/Runner/` | ☐ |
| 10 | `REVERSED_CLIENT_ID` URL scheme added | `Info.plist` | ☐ |
| 11 | Push Notifications + Background Modes capabilities enabled | Xcode | ☐ |
| 12 | Supported Destinations set to iPhone only | Xcode → General | ☐ |
| 13 | iPhone orientations trimmed to portrait | `Info.plist` | ☐ |
| 14 | `ITSAppUsesNonExemptEncryption` = `false` added | `Info.plist` | ☐ |
| 15 | `CFBundleDisplayName` aligned to `ReelBharat` (optional) | `Info.plist` | ☐ |

### App Information

| # | Field | Limit | Value | Done |
| --- | --- | --- | --- | --- |
| 16 | Name | 30 | `ReelBharat: Buy & Sell Reels` (28) | ☐ |
| 17 | Subtitle | 30 | `India's own reel marketplace` (28) | ☐ |
| 18 | Bundle ID | — | `com.reelbharat.app` | ☐ |
| 19 | SKU | — | `REELBHARAT-IOS-001` | ☐ |
| 20 | Primary Language | — | English (U.S.) | ☐ |
| 21 | Primary Category | — | Shopping | ☐ |
| 22 | Secondary Category | — | Business | ☐ |
| 23 | Content Rights | — | Yes, rights held | ☐ |
| 24 | Age Rating questionnaire completed — **Messaging and Chat = Yes**, User-Generated Content = Yes | — | Result 13+ | ☐ |

### Pricing and Availability

| # | Field | Value | Done |
| --- | --- | --- | --- |
| 25 | Price | Free | ☐ |
| 26 | Availability | India (or all territories) | ☐ |
| 27 | Pre-Orders | Off | ☐ |
| 28 | Release option | Manually release | ☐ |
| 28a | In-App Purchases created per §3.6 — plans = Non-Renewing Subscription, boosts = Consumable, IDs `com.reelbharat.app.plan.<id>` / `com.reelbharat.app.boost.<id>` (or `apple_product_id`), all attached to the version | Ready to Submit | ☐ |

### Version 1.0 — App Store tab

| # | Field | Limit | Value | Done |
| --- | --- | --- | --- | --- |
| 29 | Promotional Text | 170 | §4.1 (159) | ☐ |
| 30 | Description | 4000 | §4.2 (2616) | ☐ |
| 31 | Keywords | 100 | §4.4 (98) | ☐ |
| 32 | What's New | 4000 | Not shown on 1.0; text ready in §4.5 | ☐ |
| 33 | Support URL | — | `https://api.reelbharat.com/pages/support` | ☐ |
| 34 | Marketing URL | — | `[[MARKETING_WEBSITE_URL]]` or blank | ☐ |
| 35 | Privacy Policy URL | — | `https://api.reelbharat.com/pages/privacy-policy` | ☐ |
| 36 | Copyright | — | `2026 RP Solution LLP` | ☐ |
| 37 | Version | — | `1.0.0` | ☐ |
| 38 | Build | — | `1` (unique per upload) | ☐ |

### Hosted pages (must load before submitting)

| # | Page | URL | Done |
| --- | --- | --- | --- |
| 39 | Privacy Policy live | `https://api.reelbharat.com/pages/privacy-policy` | ☐ |
| 40 | Terms live | `https://api.reelbharat.com/pages/terms` | ☐ |
| 41 | Support page live (after the next backend deploy), shows the support email | `https://api.reelbharat.com/pages/support` | ☐ |
| 42 | `GET /support/privacy-policy` and `/support/terms` return a first-party `web_url` | API | ☐ |

### App Review Information

| # | Field | Value | Done |
| --- | --- | --- | --- |
| 43 | Sign-In Required | Yes | ☐ |
| 44 | Demo User Name | `[[DEMO_PHONE_10_DIGIT]]` | ☐ |
| 45 | Demo Password | `[[DEMO_PASSWORD]]` | ☐ |
| 46 | Demo account created with an **active plan** and **at least one listing**, seeded, and left active (§5.4) | Production | ☐ |
| 47 | Firebase test phone number + fixed code configured | Firebase → Auth → Phone | ☐ |
| 48 | Notes for Review pasted, checks under the block done | §5.5 | ☐ |
| 49 | Contact First / Last name | `[[APP_REVIEW_CONTACT_NAME]]` | ☐ |
| 50 | Contact Phone | `+91 90160 60691` | ☐ |
| 51 | Contact Email | `support@reelbharat.com` | ☐ |
| 52 | Attachment (optional demo video / moderation PDF) | — | ☐ |

### App Privacy

| # | Field | Value | Done |
| --- | --- | --- | --- |
| 53 | Privacy labels completed from the companion privacy file | App Privacy | ☐ |
| 54 | Data Used to Track You | None | ☐ |
| 55 | Privacy Policy URL matches §4.8 | App Privacy | ☐ |

### Assets

| # | Asset | Spec | Done |
| --- | --- | --- | --- |
| 56 | App Icon 1024×1024, no alpha, square corners | In the binary's asset catalog | ☐ |
| 57 | iPhone 6.9" screenshots ×6 | 1320×2868 or 1290×2796 | ☐ |
| 58 | Captions burned in, story order per §7.2 | — | ☐ |
| 59 | iPad 13" screenshots | Only if iPad support kept | ☐ |
| 60 | App Preview video (optional, recommended) | 15–30s, 1290×2796 | ☐ |

### Final declarations

| # | Declaration | Answer | Done |
| --- | --- | --- | --- |
| 61 | Export Compliance | No non-exempt encryption (`false`) | ☐ |
| 62 | Content Rights | Yes, third-party content, rights held | ☐ |
| 63 | Advertising Identifier (IDFA) | No | ☐ |
| 64 | ATT prompt / `NSUserTrackingUsageDescription` | Not added — not required | ☐ |
| 65 | Account deletion in-app | Satisfied: Settings → Delete Account | ☐ |
| 66 | Build uploaded, processed, and TestFlight-tested on a real device | — | ☐ |
| 67 | Build attached to version 1.0 | — | ☐ |
| 68 | Submit for Review | — | ☐ |
