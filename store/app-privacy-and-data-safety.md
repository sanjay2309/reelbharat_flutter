# ReelBharat — App Privacy (Apple) & Data Safety (Google Play)

**App:** ReelBharat / "Reel Bharat" · **Bundle ID / Package:** `com.reelbharat.app`
**Platform:** Flutter (Dart) · Live on Google Play (versionCode 8 / versionName 1.6) · Preparing first iOS App Store submission
**Backend:** `https://api.reelbharat.com/api/v1` (+ `/public` assets, Socket.IO on the same origin)
**Document status:** Ready to transcribe into App Store Connect and Play Console. Every answer below is traceable to a file and line in this repository. Items that cannot be decided from client code are marked **[BACKEND — CONFIRM]** and must be answered by the backend owner before submission.

**Placeholders:** `RP Solution LLP`, `Ahmedabad, Gujarat, India`, `support@reelbharat.com`, `+91 90160 60691`, `[[GRIEVANCE_OFFICER_NAME]]`, `Ahmedabad`, `1 August 2026`, `RP Solution LLP`. Replace all of them before publishing anything derived from this file. Do not guess values.

**Companion documents that must stay consistent with this one:**
- `store/web/privacy-policy.html` → hosted at `https://api.reelbharat.com/pages/privacy-policy`
- `store/web/terms.html` → hosted at `https://api.reelbharat.com/pages/terms`
- `store/web/support.html` → hosted at `https://api.reelbharat.com/pages/support`

If you change an answer here, change the corresponding paragraph in the privacy policy. Apple and Google both compare the label against the policy, and a mismatch is a rejection reason on its own.

---

## 0. Ground truth used to derive these answers

### 0.1 Everything the app sends off the device

| # | Destination | Triggered by | Payload (verified) | Source |
|---|---|---|---|---|
| 1 | `api.reelbharat.com/api/v1` | All app usage | Registration, login, profile, listings, video uploads, chat, search, interactions, support, reports, payments, delete-account | `lib/core/api/api_constants.dart:6`, `lib/services/api_service.dart` |
| 2 | `api.reelbharat.com` (Socket.IO) | Opening a chat | Chat messages, typing, read receipts, conversation + user ids | `lib/services/chat_socket_service.dart:1-70`, `lib/core/api/api_constants.dart:20-40` |
| 3 | Firebase Authentication (Google) | Phone OTP at registration / forgot-password | Phone number, Firebase ID token, Play Integrity / device attestation signals | `lib/screens/otp_verification_screen.dart`, `firebase_auth` in `pubspec.yaml:36` |
| 4 | Firebase Cloud Messaging (Google) | App start / login | FCM registration token (device-level push id) | `lib/screens/login_screen.dart:95`, `lib/screens/otp_verification_screen.dart:336` |
| 5 | `api.reelbharat.com` `POST /reel/generate-script` → our server forwards to Google Gemini | "Create Reel with us" → script step | Listing **title**, listing **location/address text**, **description**, all category field values, duration, language, voice gender | `lib/services/gemini_service.dart:25`; `lib/screens/create_reel_screen.dart` |
| 6 | `api.reelbharat.com` `POST /reel/generate-voice` → our server forwards to Sarvam AI | Voiceover generation | The **full generated script text** (which embeds the seller's name/business name and address), language code, speaker | `lib/services/sarvam_tts_service.dart:24`; `lib/screens/create_reel_screen.dart` |
| 7 | `api.reelbharat.com` `GET /places/autocomplete` and `GET /places/geocode` → our server forwards to Google Places Autocomplete + Geocoding | Typing an Area during registration / edit profile / create reel / search | The user's **raw typed location text**, keystroke by keystroke, and the city + state picked | `lib/utils/google_places_geo_utils.dart:63,98`; `lib/screens/register_screen.dart`, `edit_profile_screen.dart`, `create_reel_screen.dart`, `search_screen.dart` |

Rows 5–7 no longer leave the device for Google or Sarvam directly: the app sends them to our own server, which calls the provider with a server-held key and returns the result. The providers still receive the same content, so they stay listed as processors in §3.1.
| 8 | Razorpay checkout | Subscription / Boost purchase | **Full name, email address, phone number** as prefill, plus amount, order id, plan description — and then the card/UPI credentials the user types into Razorpay's own UI | `lib/screens/subscription_screen.dart:43-48`, `lib/screens/boost_reel_screen.dart:70-75`, `lib/providers/subscriptions_provider.dart:164-205` |
| 9 | `fonts.gstatic.com` (Google Fonts) | First app launch | Device IP address + User-Agent, as an unavoidable side-effect of an HTTP font fetch | `google_fonts: ^8.0.2` (`pubspec.yaml:16`) used in 18 files via `GoogleFonts.spaceGrotesk()` (`lib/core/theme/app_theme.dart:22`) with **no** `fonts:` section in `pubspec.yaml` → runtime download, see §4.9 |

### 0.2 Fields the app actually collects (verified in forms, not assumed)

| Field | Where | Mandatory? | Source |
|---|---|---|---|
| Full name | Registration + Edit Profile | Yes | `lib/services/api_service.dart:2506` |
| Business name | Registration (if user type = business) | Yes for business | `lib/services/api_service.dart:2512` |
| User type (individual / business) | Registration | Yes | `lib/services/api_service.dart:2509` |
| Phone number | Registration, OTP-verified | Yes | `lib/services/api_service.dart:2507` |
| Password | Registration / login / change / reset | Yes | `lib/services/api_service.dart:2508` |
| State + City/Area | Registration + Edit Profile (Google Places) | Yes | `lib/services/api_service.dart:2510-2511` |
| **Email address** | **Edit Profile** (+ Support form + Razorpay prefill) | **Yes, once the Edit Profile form is opened** | `lib/screens/edit_profile_screen.dart:277-282, 380` |
| **Date of birth** | **Edit Profile** | **Yes, once the form is opened** | `lib/screens/edit_profile_screen.dart:285-289, 381` |
| **Gender** (male/female/other) | **Edit Profile** | **Yes, once the form is opened** | `lib/screens/edit_profile_screen.dart:291-293, 382` |
| Profile photo | Edit Profile (multipart `profile_photo`) | No | `lib/services/api_service.dart:2619-2622` |
| FCM token | Automatic on register / login; cleared on logout | Yes (not user-controllable) | `lib/services/api_service.dart:2513, 2687-2693` |

> **Email, date of birth and gender are collected and are mandatory fields on the Edit Profile form.** This is broader than the "phone-only" mental model the project has been working with, it is not currently described in `store/web/privacy-policy.html`, and it is almost certainly missing from the **existing live Play Data safety form**. See §4.4.

### 0.3 First-party behavioural telemetry (there is no analytics SDK, but there *is* telemetry)

`lib/services/api_service.dart` posts per-user interaction events to the app's own backend:

- `/interaction/view-reel` — `reel_id` **plus `user_id` / `viewer_id`** (`api_service.dart:1803-1840`)
- `/interaction/like-count`, `/interaction/share-count`, `/interaction/save-list`, `/interaction/get-saved-listing`
- `/user/save-categories-preferences` — the categories the user chose
- `/reel/search-listings` — the user's `search_txt`, sent with the Bearer JWT (`api_service.dart:610-656`)
- `/reel/get-popular-near-me` — the user's `state` / `city` / `area` used to filter the feed (`api_service.dart:386-443`)

The profile screen renders a `total_views` figure derived from these events (`lib/models/user_model.dart`), which proves the backend aggregates and retains them. **"We have no analytics SDK" is true; "we collect no Usage Data" is false.** See §1.12.

---

# PART 1 — APPLE APP PRIVACY (App Store Connect → App Privacy)

Apple's definition of **Collect**: *"transmitting data off the device in a way that allows you and/or your third-party partners to access it for a period longer than what is necessary to service the transmitted request in real time."*
Apple's definition of **Track**: linking user or device data collected from your app with third-party data for targeted advertising or advertising measurement, or sharing it with a data broker.

Where Apple offers purposes, the six options are: **App Functionality · Analytics · Product Personalization · Developer's Advertising or Marketing · Third-Party Advertising · Other Purposes.**

## Summary card (what the final label will read)

- **Data Used to Track You:** *None.*
- **Data Linked to You:** Contact Info, Coarse Location, User Content, Search History, Identifiers, Purchases, Usage Data, Other Data.
- **Data Not Linked to You:** *None* — every category collected is attached to an authenticated account.
- **ATT prompt:** not required. Do **not** add `NSUserTrackingUsageDescription`.

---

## 1.1 Contact Info — **COLLECTED: YES**

| Sub-type | Collected | Linked to user | Used for tracking | Purposes | Justification (concrete) |
|---|---|---|---|---|---|
| **Name** | **Yes** | **Yes** | No | App Functionality | `full_name` is a required registration field (`api_service.dart:2506`), is shown on listings and in chat, and is passed to Razorpay as `customerName` (`subscription_screen.dart:47`). |
| **Email Address** | **Yes** | **Yes** | No | App Functionality | Mandatory on Edit Profile (`edit_profile_screen.dart:277-282`), sent to `/user/update-profile` (`api_service.dart:2601`), sent again in the Help & Support form (`api_service.dart:146`), and prefilled into Razorpay (`subscription_screen.dart:46`). |
| **Phone Number** | **Yes** | **Yes** | App Functionality | No | Required at registration, verified by Firebase Phone Auth OTP, is the login identifier, and is prefilled into Razorpay as `contact` (`subscription_screen.dart:45`). |
| **Physical Address** | **No** | — | — | — | The app never asks for a postal/mailing address. The State + Area is a market region, declared as Coarse Location (§1.4); a shop address typed into a *listing* is published marketplace content, declared as Other User Content (§1.7). |
| **Other User Contact Info** | **No** | — | — | — | No other contact channel is collected. |

**On passwords:** Apple's taxonomy has **no data type for authentication credentials**, so nothing is declared for the password. Do not force it into "Other Data" — that would misdescribe the label. The password is covered in the privacy policy (§3.3 of `privacy-policy.html`) and is hashed server-side. **[BACKEND — CONFIRM]** that passwords are stored as a salted bcrypt/argon2 hash and never logged.

---

## 1.2 Health & Fitness — **COLLECTED: NO**

No health, fitness, HealthKit, Motion, or medical data of any kind. No `health`/`sensors` plugin in `pubspec.yaml`.

---

## 1.3 Financial Info — **COLLECTED: PARTLY (Payment Info = No)**

| Sub-type | Collected | Linked | Tracking | Purposes | Justification |
|---|---|---|---|---|---|
| **Payment Info** | **No** | — | — | — | See argument below. |
| **Credit Info** | No | — | — | — | No credit score, no lending features. |
| **Other Financial Info** | No | — | — | — | No bank account, salary, or income data is requested anywhere. |

**The Payment Info argument (this is the one a reviewer may probe).** `razorpay_flutter` (`pubspec.yaml:41`) plus the native `com.razorpay:checkout:1.6.41` opens **Razorpay's own PCI-DSS checkout surface**. Card number, CVV, expiry and UPI VPA are typed into Razorpay's UI, are transmitted from the device to Razorpay, and never touch ReelBharat code: `RazorpayPaymentService.checkout()` receives only `keyId`, `amountInPaise`, `description`, `orderId` and the name/email/phone prefill, and receives back only `paymentId`, `orderId` and `signature` (`lib/providers/subscriptions_provider.dart:200-235`). Because the developer can never access the card data and Razorpay's collection of it is exactly what is required to service the transaction, it falls outside Apple's "Collect" definition. **Answer: No.**

If the owner prefers maximum conservatism, declaring **Payment Info = Yes / Linked / Not tracking / App Functionality** is harmless and cannot be called a misdeclaration. It is *not* the answer this document recommends, because it implies ReelBharat holds card data, which it does not.

**Separate, non-privacy risk worth naming here because it can block the build:** Razorpay is used to sell subscriptions and Boost — digital services consumed inside the app. Apple Guideline 3.1.1 requires In-App Purchase for that, and there is **no `in_app_purchase` / StoreKit code anywhere in the project**. That is a submission blocker independent of privacy; it is not resolved by anything in this document.

---

## 1.4 Location — **COLLECTED: YES (Coarse only)**

| Sub-type | Collected | Linked | Tracking | Purposes |
|---|---|---|---|---|
| **Precise Location** | **No** | — | — | — |
| **Coarse Location** | **Yes** | **Yes** | No | **App Functionality, Product Personalization** |

**Precise Location = No, unambiguously.** The app links no Core Location framework, declares no `NSLocationWhenInUseUsageDescription` / `NSLocationAlwaysAndWhenInUseUsageDescription`, and the Android manifest declares no `ACCESS_FINE_LOCATION` or `ACCESS_COARSE_LOCATION` (`android/app/src/main/AndroidManifest.xml:2-8`). No GPS reading is ever taken.

**Coarse Location = Yes — the defensible answer, and here is the argument.** The State and Area are typed by the user into a Google Places autocomplete field and stored on the profile (`register_screen.dart:830`, `edit_profile_screen.dart:303`). Two readings are possible:

- *Reading A (recommended): Coarse Location.* Apple defines Coarse Location as *"information that describes the location of a user or device with lower resolution than a latitude and longitude with three or more decimal places."* The definition is about **what the data describes**, not about which API produced it. "Surat, Gujarat" describes where the user is, at city resolution. It is stored on the account, it is sent to the backend on every feed request (`/reel/get-popular-near-me` filters by `state`/`city`/`area`, `api_service.dart:386-443`), and it therefore personalises what the user sees. Declaring it Coarse Location is accurate and cannot be attacked as under-declaration.
- *Reading B: Other User Content / Other Data.* Arguable — it is self-declared text, not a device measurement. But if a reviewer disagrees, the failure mode is an under-declaration finding, which is the expensive one.

**Take Reading A.** Under-declaration is what gets apps rejected and metadata-rejected; over-declaration costs nothing but a line on the label. `store/web/privacy-policy.html` already frames this the same way in its section 3.4 ("Coarse, user-entered location"), so the label and the policy agree.

**Critical follow-on:** declaring Coarse Location on the nutrition label does **not** oblige you to add a location purpose string. Purpose strings are required only when you call a protected API. **Do not add `NSLocationWhenInUseUsageDescription` to `Info.plist`** — adding a purpose string for a framework the app never links invites the reviewer to ask where the location prompt is, and there isn't one. If App Review queries the mismatch, the answer is: *"The app requests no location permission and never reads device location. The Coarse Location declaration covers the State and Area that users type into their own profile, which we use to show nearby listings."*

---

## 1.5 Sensitive Info — **COLLECTED: NO**

Apple's "Sensitive Info" means racial or ethnic data, sexual orientation, pregnancy or childbirth information, disability, religious or philosophical beliefs, trade union membership, political opinion, genetic information, or biometric data.

**None of these are collected.** The **gender** field on Edit Profile (`male` / `female` / `other`, `edit_profile_screen.dart:63`) is *not* in Apple's sensitive list — it is neither sexual orientation nor biometric data — so it is declared under **Other Data** (§1.14), not here. Do not tick Sensitive Info for it; that would be an inaccurate label in the other direction and can trigger questions about a data flow that does not exist.

---

## 1.6 Contacts — **COLLECTED: NO**

No address-book access. No `contacts_service` / `flutter_contacts` in `pubspec.yaml`, no `READ_CONTACTS` in the Android manifest, no `NSContactsUsageDescription` in `Info.plist`.

---

## 1.7 User Content — **COLLECTED: YES** (the largest category for this app)

| Sub-type | Collected | Linked | Tracking | Purposes | Justification |
|---|---|---|---|---|---|
| **Photos or Videos** | **Yes** | **Yes** | No | App Functionality | The reel video is picked or recorded via `image_picker` and uploaded as multipart to `/reel/create-reel-manual` (`api_service.dart:1592-1626`); the profile photo is uploaded to `/user/update-profile` (`api_service.dart:2619-2622`). |
| **Audio Data** | **Yes** | **Yes** | No | App Functionality | The recorded video carries the user's own soundtrack — `NSMicrophoneUsageDescription` exists precisely because in-app recording captures audio (`ios/Runner/Info.plist:46`) — and that audio is merged and uploaded (`lib/services/video_audio_merge_service.dart`). The AI voiceover itself is synthetic and is not user audio, but the user's recorded audio is enough to require this. |
| **Customer Support** | **Yes** | **Yes** | No | App Functionality | Help & Support posts `name`, `email`, `subject`, `message` to `/support/submit-service-request` (`api_service.dart:130-146`). Report-a-reel posts `reel_id`, `reason`, `description` to `/reel/report-reel` (`api_service.dart:203-214`) — free-text moderation reports belong here too. |
| **Other User Content** | **Yes** | **Yes** | No | App Functionality | Listing title, description, price, per-category field values, the seller's typed shop address, the Gemini-generated script, and **1:1 chat messages** carried over Socket.IO (`lib/services/chat_socket_service.dart`). |
| **Emails or Text Messages** | **No** | — | — | — | See the note below. |
| **Gameplay Content** | No | — | — | — | No game features. |

**On in-app chat — "Other User Content" or "Emails or Text Messages"?** Apple's "Emails or Text Messages" sub-type is written for the contents of the user's *email or SMS*, including subject line, sender and recipients. ReelBharat's chat is neither: it is an in-app buyer↔seller thread carried on the app's own Socket.IO connection, with no email or SMS involved. **Declare chat under Other User Content.** Some messaging apps use the "Emails or Text Messages" box for in-app chat and Apple accepts it; either is survivable, but pick one and make sure `privacy-policy.html` describes chat the same way. **[BACKEND — CONFIRM]** how long chat messages are retained after a conversation ends and whether they survive account deletion — the policy must state a retention period, and this document cannot see it.

**Not collection:** saving the finished watermarked reel to the user's own Photos library via `gal` (`lib/utils/reel_video_download.dart:21-30`) is a *write to the device*, not a transmission off it. Do not let this inflate any answer.

---

## 1.8 Browsing History — **COLLECTED: NO**

Apple defines this as information about content the user viewed **that is not part of the app**, i.e. web browsing. `webview_flutter` is used only to render the app's own hosted Privacy Policy, Terms and Support pages (`lib/screens/support_webview_screen.dart`), and nothing about what the user reads there is transmitted anywhere.

**Do not confuse this with reel viewing.** Which reels a user watches *is* in-app content interaction and is declared under **Usage Data → Product Interaction** (§1.12), not here.

---

## 1.9 Search History — **COLLECTED: YES**

| Sub-type | Collected | Linked | Tracking | Purposes |
|---|---|---|---|---|
| **Search History** | **Yes** | **Yes** | No | App Functionality |

The Search screen POSTs the user's `search_txt` to `/reel/search-listings` (`api_service.dart:610-656`) on an `ApiClient` request that carries the Bearer JWT, so the server can attribute every query to an identified account. The `recent_searches_v1` list in `shared_preferences` (`lib/screens/search_screen.dart:27,437`) is device-local and would not by itself be collection — but the query text leaving the device is.

**[BACKEND — CONFIRM]** whether the server retains search queries (in a search log, an analytics table, or ordinary request logs) beyond servicing the request in real time. If it provably does not, Apple's definition would permit **No**. Absent that confirmation, the correct and safe answer is **Yes** — an API server with default access logging retains them, and this is one of the most commonly missed boxes on the whole form.

---

## 1.10 Identifiers — **COLLECTED: YES**

| Sub-type | Collected | Linked | Tracking | Purposes | Justification |
|---|---|---|---|---|---|
| **User ID** | **Yes** | **Yes** | No | App Functionality | The backend account id and the JWT that represents it, stored in `shared_preferences` and attached to every authenticated call (`lib/core/api/api_client.dart`); a Firebase Auth UID also exists for the phone-verification step. |
| **Device ID** | **Yes** | **Yes** | No | App Functionality | The **FCM registration token** is fetched (`login_screen.dart:95`, `otp_verification_screen.dart:336`) and sent to the backend as `fcm_token` on register, login and logout (`api_service.dart:2513, 2687-2693`). It is a device-level identifier stored against the account, which is exactly what Apple's Device ID sub-type covers. |

**There is no IDFA.** The app links no `AdSupport` framework, uses no advertising SDK, and never calls `ASIdentifierManager` or `ATTrackingManager`. This is why §1.15 can say tracking is None.

**A push token is a Device ID — this is the box most teams forget.** Do not skip it on the grounds that "it's only for notifications"; the purpose is App Functionality, but the collection is real.

---

## 1.11 Purchases — **COLLECTED: YES**

| Sub-type | Collected | Linked | Tracking | Purposes |
|---|---|---|---|---|
| **Purchase History** | **Yes** | **Yes** | No | App Functionality |

Subscription and Boost purchases are created via `/plans/create-order` (`api_service.dart:2158-2177`) and confirmed via the activation call with `razorpay_payment_id`, `razorpay_order_id`, `amount`, `plan_id` and optional `reel_id` (`subscriptions_provider.dart:140-235`). The plan the user holds is surfaced on the profile (`plan_name` in `lib/models/user_model.dart`), so the record is retained against the account.

This is purchase *history*, not payment *instruments* — see §1.3 for why Payment Info stays No.

---

## 1.12 Usage Data — **COLLECTED: YES** (do not answer No here)

| Sub-type | Collected | Linked | Tracking | Purposes |
|---|---|---|---|---|
| **Product Interaction** | **Yes** | **Yes** | No | **App Functionality, Product Personalization** (+ Analytics only if §5 Q6 is answered "yes") |
| **Advertising Data** | **No** | — | — | — |
| **Other Usage Data** | **No** | — | — | — |

The absence of an analytics SDK is not the absence of usage data. The app reports, per authenticated user, which reels were viewed (`/interaction/view-reel` with `user_id`/`viewer_id`, `api_service.dart:1803-1840`), liked (`/interaction/like-count`), shared (`/interaction/share-count`) and saved (`/interaction/save-list`), plus the category preferences chosen (`/user/save-categories-preferences`). Those events are aggregated server-side and returned as the seller's `total_views` and `saved_listing` counts on the profile.

- **App Functionality** — the counts are a product feature sellers see.
- **Product Personalization** — the feed is filtered by the user's chosen categories and their State/Area (`/reel/get-popular-near-me`).
- **Analytics** — tick this **only if** the backend also uses these events for internal product analytics or dashboards. **[BACKEND — CONFIRM]** (§5 Q6). If it does, ticking it is mandatory; if it genuinely does not, leave it off.

**Advertising Data = No** is solid: `pubspec.yaml` contains no ad network, no attribution SDK, and no ad-related native dependency.

---

## 1.13 Diagnostics — **COLLECTED: NO**

| Sub-type | Collected | Justification |
|---|---|---|
| Crash Data | **No** | No Crashlytics, no Sentry, no Bugsnag — `firebase_core`, `firebase_auth` and `firebase_messaging` are the only Firebase packages in `pubspec.yaml:35-37`. |
| Performance Data | **No** | No `firebase_performance`, no APM SDK. |
| Other Diagnostic Data | **No** | The app writes `debugPrint` lines locally (e.g. `api_service.dart:650`); these stay on the device console and are stripped in release. |

Crash reports that Apple itself aggregates and shows you in Xcode Organizer / App Store Connect arrive through Apple's own opt-in pipeline rather than through code in your app, so they do not create a declaration here. **The moment anyone adds Crashlytics, Sentry, Firebase Analytics or Firebase Performance, this section must flip to Yes and the label must be resubmitted.**

---

## 1.14 Other Data — **COLLECTED: YES**

| Data | Collected | Linked | Tracking | Purposes | Justification |
|---|---|---|---|---|---|
| **Date of birth** | **Yes** | **Yes** | No | App Functionality | Mandatory field on Edit Profile, sent as `dob` to `/user/update-profile` (`edit_profile_screen.dart:285-289, 381`). |
| **Gender** | **Yes** | **Yes** | No | App Functionality | Mandatory dropdown on Edit Profile, sent as `gender` (`edit_profile_screen.dart:291-293, 382`). |
| **User type / business name** | **Yes** | **Yes** | No | App Functionality | `user_type` and `business_name` at registration (`api_service.dart:2509-2512`). |
| **Category & language preferences** | **Yes** | **Yes** | No | App Functionality, Product Personalization | `/user/save-categories-preferences`; reel language choice (English / Hindi / Gujarati). |

Declare all of the above as a single **Other Data** entry, described in App Store Connect as *"Profile attributes such as date of birth, gender, account type, and content preferences."*

**Date of birth deserves a second look, not just a label entry.** The date picker allows any date from 1900 to today with **no minimum-age check** (`edit_profile_screen.dart:156-161`), and nothing in the app gates registration on age. If a self-declared minor can create an account, that has consequences for the App Store age rating questionnaire, for Play's Families policy, and for India's DPDP Act children's-data provisions. See §4.12.

---

## 1.15 Data Used to Track You — **NONE**

Tick nothing in the tracking column, for every data type, for these reasons:

1. **No advertising identifier.** No `AdSupport` framework, no `ASIdentifierManager`, no IDFA/IDFV read anywhere in the codebase.
2. **No ad network, no attribution SDK, no data broker.** `pubspec.yaml` contains no AppsFlyer, Adjust, Branch, Facebook SDK, AdMob, or equivalent.
3. **No third-party analytics.** Not even Firebase Analytics — `pubspec.yaml` has `firebase_core`, `firebase_auth`, `firebase_messaging` and nothing else Firebase.
4. **Nothing is joined with third-party data for advertising.** Every off-device recipient (§0.1) receives data to perform a task the user asked for: verify an OTP, deliver a push, write a script, speak a script, resolve a place name, take a payment.
5. **The Razorpay prefill is not tracking.** Sending name/email/phone to a payment processor to complete a transaction the user initiated — and for that processor's own fraud and risk checks — is expressly outside Apple's tracking definition, which carves out data used solely for fraud prevention or security.

**Therefore:** no App Tracking Transparency prompt is required, and **`NSUserTrackingUsageDescription` must NOT be added to `Info.plist`**. Adding it without calling `ATTrackingManager.requestTrackingAuthorization` is itself a rejection risk, and calling ATT when you do no tracking is worse.

---

## 1.16 Optional-disclosure exceptions — none are claimed

Apple lets you omit certain data from the label (data not used for tracking/advertising, collected only occasionally, in an optional feature, with a prominent contextual disclosure and user control). **ReelBharat claims none of these exceptions**, because the data above is collected routinely, is stored against the account, and drives core features. Everything is declared.

---

# PART 2 — GOOGLE PLAY DATA SAFETY

> **The app is already live on Play (versionCode 8).** These are not fresh answers — the existing Data safety form must be *reconciled* against them. Every change to the Data safety section is reviewed by Google and can hold up your next release, so make the edits deliberately and in one pass rather than drip-feeding them. Expect the current form to be missing at least: email address, date of birth, gender, in-app search history, app interactions, and possibly the device push token. Compare field by field before saving.

## 2.0 Play's model differs from Apple's in three ways that matter here

1. **Play splits "Collected" from "Shared".** Apple has no "Shared" flag; everything the app or its partners receive is simply "Collected". Play asks separately whether data is *transferred to a third party*.
2. **Play excludes transfers to service providers from "Sharing".** Google's documented carve-outs from "Sharing" are: transfer to a **service provider processing on the developer's behalf**, transfer for specific legal purposes, transfer initiated by the user (e.g. the OS share sheet), and transfer of fully de-identified data. This is what allows most rows below to answer *Collected: Yes / Shared: No* even though data physically reaches Google, Sarvam and Razorpay. **Re-read the current Play Console help text at submission time — Google revises these definitions.**
3. **Play asks "Required or Optional"; Apple does not.** This forces a judgment the Apple form never asks for, and the answers below are not all "Required" — see §2.2.

## 2.1 Security & practices section

| Question | Answer | Basis / caveat |
|---|---|---|
| **Is all user data encrypted in transit?** | **Yes** | Every endpoint is `https://api.reelbharat.com` (`api_constants.dart:6,44`); Socket.IO derives its origin from that HTTPS base, so it negotiates `wss` (`api_constants.dart:20-40`); iOS ATS is on with `NSAllowsArbitraryLoads=false` and only a `127.0.0.1` dev exception (`ios/Runner/Info.plist:29-43`). No cleartext `http://` endpoint exists in `lib/`. **[BACKEND — CONFIRM]** the server does not accept plain HTTP or redirect from it, and that `usesCleartextTraffic` is not enabled in any Android build variant. |
| **Do you provide a way for users to request that their data be deleted?** | **Yes** | Settings → Delete Account calls `POST /user/delete-account` (`api_service.dart:2664-2666`). **This also satisfies Apple Guideline 5.1.1(v).** |
| **Data deletion URL** (required by Play's account-deletion policy) | **Needs a web page** | Play requires a **publicly reachable URL** — usable without installing the app — where a user can request account and data deletion. In-app deletion alone is not sufficient. Point this at `https://api.reelbharat.com/support` and make sure `store/web/support.html` contains an explicit account-deletion section explaining the in-app path *and* an off-app request route to `support@reelbharat.com`. **Action item before the next Play release.** |
| **What is deleted vs retained on account deletion?** | **[BACKEND — CONFIRM]** | The client cannot see whether `/user/delete-account` hard-deletes or soft-deletes, whether uploaded reel videos are purged from `/public`, whether chat threads survive on the counterparty's side, and whether payment records are retained for statutory accounting periods (they usually must be). Play's form and the privacy policy must state this accurately. See §5 Q1. |
| **Has your app been independently validated against a global security standard?** | **No** | Leave unticked. There is no evidence of an App Defense Alliance MASA audit. Do not tick it aspirationally — it is a verifiable claim. |
| **Committed to Play Families Policy** | **No** (assuming the app is not targeted at children) | But resolve the age-gate question in §4.12 first. |

## 2.2 Data types — the full Play answer set

Legend: **C** = Collected · **S** = Shared · **Eph** = processed ephemerally only · **R/O** = Required / Optional
Purposes use Play's own wording: *App functionality, Analytics, Developer communications, Advertising or marketing, Fraud prevention/security/compliance, Personalisation, Account management.*

### Location
| Type | C | S | Eph | R/O | Purposes | Note |
|---|---|---|---|---|---|---|
| **Approximate location** | **Yes** | **No** ¹ | No | **Required** | App functionality, Personalisation, Account management | State + Area typed at registration and stored on the profile; used to filter `/reel/get-popular-near-me`. Same reasoning as Apple §1.4. |
| Precise location | No | — | — | — | — | No location permission, no Core Location, no GPS. |

¹ **Conditional.** The typed text is sent to our server, which forwards it to Google Places/Geocoding (`GET /places/autocomplete`, `/places/geocode`; `google_places_geo_utils.dart:63,98`), and the selected area is passed — again through our server — to Gemini in the reel brief (`POST /reel/generate-script`). Both are treated as service providers → not "Shared". **If Gemini is running on a free AI Studio key whose terms permit Google to use prompts to improve its products, Google is no longer a processor and this must flip to Shared: Yes.** See §5 Q3 — this is the single most consequential open question in this document.

### Personal info
| Type | C | S | Eph | R/O | Purposes |
|---|---|---|---|---|---|
| **Name** | Yes | No ² | No | **Required** | App functionality, Account management |
| **Email address** | Yes | No ² | No | **Optional** ³ | App functionality, Developer communications, Account management |
| **Phone number** | Yes | No ² | No | **Required** | App functionality, Account management, Fraud prevention/security/compliance |
| **User IDs** | Yes | No | No | **Required** | App functionality, Account management |
| **Address** | **No** | — | — | — | — |
| **Race and ethnicity / Political or religious beliefs / Sexual orientation** | No | — | — | — | — |
| **Other info** | Yes | No | No | **Optional** ³ | App functionality, Personalisation |

² Name, email and phone are transferred to Razorpay as checkout prefill (`subscription_screen.dart:45-47`) and the phone number is transferred to Firebase Authentication for OTP. Both are contracted processors → not "Shared" under Play's service-provider carve-out. **[BACKEND — CONFIRM]** a Razorpay merchant agreement and the Firebase DPA are in force under `RP Solution LLP`.
³ **Optional, not Required** — a user can browse, buy, chat and even post a reel without ever opening Edit Profile. The fields are mandatory *within that form*, but the form itself is voluntary. "Other info" covers **date of birth**, **gender** and **account type (individual/business)**.
**Address = No:** the profile stores only State + Area (declared as Approximate location), and a shop address typed into a *listing* is declared under App activity → Other user-generated content. Do not declare it twice.
**Passwords:** Play has no data type for authentication credentials; nothing is declared, same as Apple.

### Financial info
| Type | C | S | Eph | R/O | Purposes | Note |
|---|---|---|---|---|---|---|
| **User payment info** | **No** | — | — | — | — | Card/UPI details are entered inside Razorpay's own PCI-DSS checkout and never reach app code. Same argument as Apple §1.3. |
| **Purchase history** | **Yes** | **No** ² | No | **Optional** | App functionality, Account management, Fraud prevention/security/compliance | Subscription and Boost records with Razorpay payment/order ids. Optional because purchasing is voluntary. |
| Credit score / Other financial info | No | — | — | — | — | |

### Messages
| Type | C | S | Eph | R/O | Purposes | Note |
|---|---|---|---|---|---|---|
| Emails | No | — | — | — | — | The app sends no email on the user's behalf. |
| SMS or MMS | No | — | — | — | — | The OTP SMS is sent and read by Firebase Auth, not by ReelBharat; the app never requests `READ_SMS` and does not auto-read messages. |
| **Other in-app messages** | **Yes** | **No** | No | **Optional** | App functionality | Buyer↔seller chat over Socket.IO, stored server-side. Optional because chatting is voluntary. **[BACKEND — CONFIRM]** retention (§5 Q2). |

> **Apple/Play divergence:** Apple has no "Messages" category, so chat is filed under **User Content → Other User Content** on the Apple form (§1.7) and under **Messages → Other in-app messages** here. Same data, two different boxes. Do not conclude one form is wrong because it does not mirror the other.

### Photos and videos
| Type | C | S | Eph | R/O | Purposes |
|---|---|---|---|---|---|
| **Photos** | Yes | No | No | **Optional** | App functionality |
| **Videos** | Yes | No | No | **Optional** | App functionality |

Reel videos uploaded to `/reel/create-reel-manual`; profile photo to `/user/update-profile`. Optional because a browsing-only user never uploads either.

### Audio files
| Type | C | S | Eph | R/O | Purposes | Note |
|---|---|---|---|---|---|---|
| **Voice or sound recordings** | **Yes** | **No** ⁴ | No | **Optional** | App functionality | The soundtrack of a user-recorded reel is uploaded with the video. |
| Music files / Other audio files | No | — | — | — | — | |

⁴ The Sarvam TTS output is machine-generated speech derived from the script, not a recording of the user; the *script text* is what is transferred to Sarvam, and that is declared under App activity → Other user-generated content.

### Files and docs · Calendar · Contacts
All **No**. No file picker beyond media, no calendar plugin, no contacts permission.

### App activity
| Type | C | S | Eph | R/O | Purposes | Note |
|---|---|---|---|---|---|---|
| **App interactions** | **Yes** | **No** | No | **Required** | App functionality, Personalisation, *Analytics (conditional — §5 Q6)* | Reel views, likes, shares, saves posted to `/interaction/*` with the user id. Required because a browsing user cannot turn it off. |
| **In-app search history** | **Yes** | **No** | No | **Optional** | App functionality | `search_txt` sent to `/reel/search-listings` under the Bearer JWT. Optional because searching is voluntary. See §5 Q5 on retention. |
| **Other user-generated content** | **Yes** | **No** ⁵ | No | **Optional** | App functionality | Listing titles/descriptions/prices/category fields, the seller's typed shop address, AI-generated scripts, report-a-reel reasons and free text, and Help & Support messages. |
| Installed apps / Other actions | No | — | — | — | — | |

⁵ **Conditional, and this is the row most likely to need "Shared: Yes".** Listing title, address text, description and every category field value are sent to our server, which forwards them to Google Gemini (`POST /reel/generate-script`, `gemini_service.dart:25`), and the resulting script — which embeds the seller's business name and address — is sent to our server, which forwards it to Sarvam AI (`POST /reel/generate-voice`, `sarvam_tts_service.dart:24`). If either vendor's terms at the tier in use permit them to retain or train on that content, they are independent controllers and this becomes **Shared: Yes**. See §5 Q3 and Q4.

### Web browsing
**No.** `webview_flutter` renders only ReelBharat's own hosted policy/terms/support pages.

### App info and performance
Crash logs **No** · Diagnostics **No** · Other app performance data **No**. No crash or performance SDK is present.

### Device or other IDs
| Type | C | S | Eph | R/O | Purposes |
|---|---|---|---|---|---|
| **Device or other IDs** | **Yes** | **No** | No | **Required** | App functionality, Account management |

The FCM registration token is obtained automatically at login/registration and stored against the account (`api_service.dart:2513`). Required because the user cannot opt out of the token being registered; declining the notification permission is a separate matter. No advertising ID is read.

## 2.3 Where the Play answer must differ from the Apple answer — summary

| Topic | Apple | Play | Why |
|---|---|---|---|
| Sharing with Gemini / Sarvam / Razorpay / Firebase | Not asked — no "Shared" flag exists | **Explicitly asked**; answered No on the service-provider carve-out, conditional on §5 Q3/Q4 | Different form models |
| In-app chat | User Content → Other User Content | Messages → Other in-app messages | Play has a Messages category, Apple does not |
| Required vs Optional | Not asked | Asked for every type; email/DOB/gender/photos/videos/search/purchases are **Optional**, phone/name/location/IDs/interactions are **Required** | Play-only question |
| Ephemeral processing | Not asked | Asked; answered **No** everywhere, because everything is persisted server-side | Play-only question |
| Encryption in transit | Not asked | **Yes** | Play-only question |
| Deletion mechanism | Only Guideline 5.1.1(v) in-app requirement | Needs an in-app path **and a public web URL** | Play's account-deletion policy |
| Independent security review | Not asked | **No** | Play-only question |
| Purchase/payment | Purchases → Purchase History = Yes; Payment Info = No | Purchase history = Yes; User payment info = No | Same substance, different labels |
| Search queries | Search History = Yes | In-app search history = Yes | Equivalent |
| Push token | Identifiers → Device ID | Device or other IDs | Equivalent |

---

# PART 3 — THIRD-PARTY SDK / PROCESSOR MATRIX

## 3.1 Transmits data off the device — MUST be reflected in both forms

| Party | What reaches it (verified) | Why | Apple label effect | Play label effect | Processor or controller | Where processed |
|---|---|---|---|---|---|---|
| **ReelBharat backend** `api.reelbharat.com` | Everything: name, business name, user type, phone, email, DOB, gender, password hash input, State/Area, profile photo, reel videos, listing text, chat messages, search queries, interaction events, reports, support tickets, purchase records, FCM token, JWT | The app's own service | Collected across almost every category | Collected; **not** Shared (it is first-party) | **You are the controller.** `RP Solution LLP` | **[BACKEND — CONFIRM]** hosting provider and region (§5 Q7) |
| **Firebase Authentication** (Google) `firebase_auth ^6.5.6` | Phone number, OTP, Firebase UID, ID token, Play Integrity / device-attestation signals | Phone verification at registration and password reset | Contributes to **Contact Info → Phone Number** | Personal info → Phone number, Collected; Shared **No** (processor under the Firebase DPA) | **Processor**, under the Google Cloud/Firebase Data Processing Terms | Google infrastructure, region set by Firebase project `reel-bharat-407fb` — **[BACKEND — CONFIRM]** |
| **Firebase Cloud Messaging** (Google) `firebase_messaging ^16.2.0` | FCM registration token; notification payloads you send | Push notifications | **Identifiers → Device ID** | Device or other IDs, Collected; Shared No | **Processor** | Google infrastructure |
| **Google Gemini** `generativelanguage.googleapis.com` — **called by our server** (app → `POST /reel/generate-script` → Gemini) | Listing **title**, listing **location/address**, **description**, every category field value, duration, language, voice gender | Generates the spoken reel script | Folded into **User Content → Other User Content** and **Coarse Location** | App activity → Other user-generated content + Approximate location. **Shared = No only if Gemini is a processor at the tier in use** | **UNRESOLVED — §5 Q3.** Paid/Cloud tier → processor. Free AI Studio tier → Google may retain/review prompts → **controller, and Shared = Yes** | Google infrastructure, region depends on tier |
| **Sarvam AI** `api.sarvam.ai` — **called by our server** (app → `POST /reel/generate-voice` → Sarvam) | The **entire generated script**, which contains the seller's name/business name and shop address; language code; speaker; model `bulbul:v3` | Text-to-speech voiceover | Folded into **User Content → Other User Content** | App activity → Other user-generated content. Shared **No** if a DPA is in force | **UNRESOLVED — §5 Q4.** Needs a written processing agreement to stay a processor | India (Sarvam is an Indian vendor) — **[BACKEND — CONFIRM]** |
| **Google Places Autocomplete + Geocoding** `maps.googleapis.com` — **called by our server** (app → `GET /places/autocomplete`, `/places/geocode` → Google) | The user's **raw typed location text**, sent to our server as they type, and the city + state picked; our server calls Google with its own key | Resolving State / Area at registration, profile edit, reel creation and search | Contributes to **Coarse Location** | Approximate location, Collected; Shared No (Google Maps Platform terms) | **Processor** under Google Maps Platform terms — **[BACKEND — CONFIRM]** the terms in force | Google infrastructure |
| **Razorpay** `razorpay_flutter ^1.4.5` + native `com.razorpay:checkout:1.6.41` | **Name, email, phone** as prefill; amount, order id, plan description; **and the card/UPI credentials the user types into Razorpay's own UI** | Taking payment for subscriptions and Boost | Name/email/phone already declared under Contact Info; **Payment Info stays No** because the developer never receives it | Personal info (Name/Email/Phone) + Purchase history, Collected; Shared No (payment processor). **User payment info = No** | **Processor** for the transaction; also an independent controller for its own fraud/AML/regulatory obligations | India (RBI-regulated) |
| **Google Fonts** `fonts.gstatic.com` — see §4.9 | Device **IP address**, User-Agent, requested font — an unavoidable side-effect of any HTTP fetch | `GoogleFonts.spaceGrotesk()` downloads the typeface at first launch because no font is bundled | Nothing needs declaring on the Apple label (an IP address seen in the course of serving a request is not a declared data type here) | Nothing needs declaring, **but it is an undisclosed network call to Google on first launch and should be eliminated** | Google, controller for its own service logs | Google infrastructure |
| **`in_app_update` ^4.2.5** (Android only) | Package name, version, Play account context — handled entirely by Google Play services | Android in-app update prompt | **N/A on iOS** — not present in the iOS build | Not a Data safety declaration (Play services acting on Play's own behalf) | Google | Google Play services |

## 3.2 On-device only — transmits NOTHING, so declare NOTHING

Misdeclaring these is a common and self-inflicted error. Adding a data type because "we use a camera library" or "we use ffmpeg" pollutes the label with collection that does not happen and invites questions you cannot answer.

| Package | What it does | Why it is not collection |
|---|---|---|
| `ffmpeg_kit_flutter_new_min_gpl ^2.1.1` | Merges audio + video, burns the watermark and subtitles | Pure local transcoding. No network calls. The output is uploaded by *your* code, and that upload is what is declared. |
| `image_picker ^1.2.1` | Opens the camera / photo library | Hands your code a local file path. The camera and Photos permission prompts are permissions, not collection. |
| `video_player ^2.11.0`, `flutter_video_caching ^1.1.2`, `cached_network_image ^3.4.1` | Play and cache media | Fetch **from your own backend** and cache on device. No third party involved. |
| `gal ^2.3.2` | Saves the finished reel to Photos / Gallery | A *write to the user's device*. The opposite of collection. |
| `path_provider`, `shared_preferences` | Local temp files; JWT, theme and `recent_searches_v1` storage | Never leaves the device. Note: the *search query* separately goes to your API and that **is** declared (§1.9) — the local list is not the reason. |
| `audioplayers ^6.6.0` | Plays local audio during editing | Local playback. |
| `flutter_local_notifications ^21.0.0` | Renders notifications on channel `reelbharat_default` | Display only; the token that makes remote push possible is FCM's and is declared there. |
| `connectivity_plus ^7.1.1` | Online/offline awareness | Reads the local network state; sends nothing. |
| `share_plus ^12.0.1` | OS share sheet | User-initiated transfer — expressly excluded from Play's definition of Sharing and outside Apple's collection definition. |
| `url_launcher`, `webview_flutter` | Open links; render your own hosted policy/terms/support pages | No data is transmitted by the app; the WebView loads first-party URLs. |
| `crypto`, `flutter_svg`, `flutter_screenutil`, `provider`, `get`, `http`, `http_parser`, `socket_io_client`, `cupertino_icons` | Utility and transport libraries | No independent data collection; `http` and `socket_io_client` are the transport for the calls already declared in §3.1. |
| **`elevenlabs_flutter ^0.0.1`** | **Appears unused** | The only reference is a comment in `lib/utils/reel_alignment_subtitle.dart:17,76`; no import or call exists. **Remove it** — see §4.10. |

---

# PART 4 — GOTCHAS SPECIFIC TO THIS APP

### 4.1 Three vendor API keys were hardcoded in the client and committed to git — calls now proxied, **rotate the keys before shipping**

**Status:** the app no longer calls Gemini, Sarvam AI or Google Places/Geocoding from the device. It sends that data to `api.reelbharat.com` (`POST /reel/generate-script`, `POST /reel/generate-voice`, `GET /places/autocomplete`, `GET /places/geocode`), and our server calls the provider with a server-held key. The key files below are gone from `lib/` in the working tree, but the keys are still in git history, so they must still be rotated.

```
lib/core/api/gemini_constants.dart:6      apiKey = 'AIzaSy…OE7Slg'         // Google Gemini
lib/core/api/sarvam_constants.dart:6      apiKey = 'sk_smklvp2j_…yAeHf'     // Sarvam AI
lib/core/config/google_keys.local.dart:2  googlePlacesApiKey = 'AIzaSy…pdGh4'
lib/core/config/google_keys_local.dart:1  (a second, duplicate copy of the same key)
```

Both files are **tracked by git** (`git ls-files lib/core/config/` returns both) despite a `.gitignore` comment that reads *"Local secrets (never commit)"*, and both source files carry their own warning comments (*"do not ship production keys in the client"*, *"move key to backend for production"*) that were never acted on.

Three consequences, in order of severity:

1. **Security.** Any key compiled into a Flutter app can be extracted from the IPA/APK in minutes, and these were live, billable keys shipped in earlier builds. **Rotate all three** — the calls already go through `api.reelbharat.com`. Purging them from git history matters too, but rotation is the part that actually stops the bleeding.
2. **Disclosure.** The device **no longer talks to Google or Sarvam directly**: the app sends the content to our server, which forwards it to the provider, so those requests come from our server rather than from the user's device and pass through our own rate limits. Gemini, Sarvam and Google Places still appear as rows in §3.1 because they still receive the same content — now from our server.
3. **Restrictions.** Places and Geocoding are now called server-side, so the new key never ships in the app. Restrict it in Google Cloud Console to the server's IP address and to the Places and Geocoding APIs.

### 4.2 "We have no analytics SDK" ≠ "we collect no Usage Data"

The most likely single error on the Apple form is answering **No** to Usage Data. The app posts per-user view, like, share and save events to `/interaction/*` (§0.3), and surfaces the aggregate as `total_views` on the profile. First-party telemetry is still Usage Data → **Product Interaction = Yes, Linked to the user.** Same for Play's **App activity → App interactions**.

### 4.3 Search queries leave the device with a Bearer token attached

The `recent_searches_v1` list living in `shared_preferences` makes it tempting to answer "search history stays on the device". It does not: `search_txt` is POSTed to `/reel/search-listings` on an authenticated request (`api_service.dart:610-656`), so the server can tie every query to a named account. **Declare Search History / In-app search history = Yes** unless the backend owner can demonstrate zero retention (§5 Q5).

### 4.4 Email, date of birth and gender are collected — and are probably missing from the live Play form and the privacy policy

`edit_profile_screen.dart:277-293` makes all three mandatory, and `updateProfile()` sends `email`, `dob` and `gender` to the backend (`api_service.dart:2599-2604`). The project has been describing itself as phone-only. **Before submitting:**
- add Email address + "Other info" (DOB, gender) to the Play Data safety form,
- add Contact Info → Email Address and Other Data to the Apple form,
- add a sentence to §3.1/§3.2 of `store/web/privacy-policy.html` naming date of birth and gender, which it currently does not mention outside the reel "voice gender" setting.

### 4.5 Coarse Location: two opposite mistakes are both easy to make

- **Mistake A — declaring nothing** because "we never ask for location permission." The State/Area is stored on the account and filters the feed; that is coarse location data under both taxonomies.
- **Mistake B — adding a location purpose string** to `Info.plist` to "match" the label. The app links no Core Location API; a purpose string for a prompt that never appears creates a mismatch a reviewer will notice. **Declare the data, do not add the string,** and use the prepared answer in §1.4 if App Review asks.

### 4.6 Razorpay receives the user's name, email and phone

`purchasePlanWithRazorpay(contact: user?.mobileNo, email: user?.email, customerName: user?.fullName)` (`subscription_screen.dart:43-48`, `boost_reel_screen.dart:70-75`). This is easy to forget because it looks like a UX convenience. It does not create a *tracking* answer (§1.15) and it does not create a Play *Sharing* answer (processor carve-out), but the privacy policy must name Razorpay as a recipient of contact data, not merely as "the payment gateway".

### 4.7 The FCM token is a Device ID

Fetched at `login_screen.dart:95` and `otp_verification_screen.dart:336`, sent as `fcm_token` on register, login **and logout** (`api_service.dart:2513, 2687-2693`). Teams routinely leave **Identifiers → Device ID** unticked because "it's just for notifications". The purpose is App Functionality; the collection is real and must be declared on both forms.

### 4.8 The live Play form must be reconciled, not overwritten from memory

The app is already published at versionCode 8 with a Data safety form somebody filled in earlier. Open the existing form side by side with §2.2 and diff it field by field. Changes to Data safety are reviewed and can delay a release, so batch every correction into one submission. Do not assume the earlier form was right — §4.2, §4.3 and §4.4 describe three categories it very likely gets wrong.

### 4.9 `google_fonts` will download a typeface from Google at first launch

`GoogleFonts.spaceGrotesk()` is used in 18 files (`lib/core/theme/app_theme.dart:22` onward), `pubspec.yaml` declares **no `fonts:` section**, and the only file in `assets/fonts/` is an undeclared `Roboto-Regular.ttf`. The package therefore falls back to fetching Space Grotesk over the network on first run, sending the device's IP and User-Agent to `fonts.gstatic.com`. Nothing on either store form strictly requires declaring this, but it is an undisclosed third-party call on launch, it makes first paint depend on connectivity, and it is trivially avoided: **bundle the Space Grotesk `.ttf` files under `assets/google_fonts/`, declare them in `pubspec.yaml`, and set `GoogleFonts.config.allowRuntimeFetching = false`.** Do this before the iOS submission.

### 4.10 `elevenlabs_flutter` is an unused dependency that still ships

`pubspec.yaml:31` pulls in `elevenlabs_flutter ^0.0.1`, but the only mentions of ElevenLabs in `lib/` are two comments in `reel_alignment_subtitle.dart` describing the alignment JSON format. A `0.0.1` package with no call sites is dead weight that still lands in the binary and still has to be reasoned about for every privacy review. **Remove it from `pubspec.yaml`.** The same applied to `lib/screens/test_screen.dart`, unrouted dead code that hardcoded the Sarvam endpoint; it has been removed, and no Sarvam endpoint remains in the app.

### 4.11 Two copies of the same Google Places key

`google_keys.local.dart` and `google_keys_local.dart` both define `class GoogleKeysLocal` with the same key; only `google_keys_local.dart` is imported. Delete the orphan when you rotate the key, so the next person does not rotate one and miss the other.

### 4.12 Date of birth with no minimum-age gate

The picker accepts any date from 1900 to today with no age check (`edit_profile_screen.dart:156-161`), and registration has no age gate at all. Consequences: the App Store age-rating questionnaire and Play's target-audience declaration must be answered on the basis that minors *can* register; India's DPDP Act imposes verifiable-parental-consent duties for users under 18; and a UGC marketplace with in-app chat that admits minors attracts extra scrutiny under Apple Guideline 1.2. **Decide the intended minimum age (18 is the usual answer for a marketplace with payments), state it in the Terms, and enforce it.** This is a policy decision the owner must make; it is out of scope for the label itself but it is adjacent enough to belong on this list.

### 4.13 `ITSAppUsesNonExemptEncryption` is missing from `Info.plist`

Not a privacy-label field, but it sits in the same file and blocks every TestFlight upload with an export-compliance prompt until it is set. The app uses only standard HTTPS/TLS, which is exempt. Add:

```xml
<key>ITSAppUsesNonExemptEncryption</key>
<false/>
```

**[LEGAL — CONFIRM]** with `RP Solution LLP` that no non-exempt cryptography was added before you rely on this.

### 4.14 iOS orientation set is wider than Android's

`Info.plist` permits portrait **and both landscape** orientations on iPhone while Android is locked to portrait. This is not a privacy issue, but a vertical reel feed rendered in landscape is exactly the kind of layout defect that produces a Guideline 4.0 rejection with a screenshot attached. Lock iPhone to portrait unless landscape has actually been designed and tested.

### 4.15 Blocking is implemented but device-local

Block-user has now been implemented in this repo (`lib/services/blocked_users_service.dart`, with entry points on the reel report sheet and in the chat header, and review/undo under Settings → Blocked Accounts), and registration now carries a terms acceptance gate with a zero-tolerance line (`lib/screens/register_screen.dart` `_buildTermsGate()`). Report-a-reel already existed (`api_service.dart:203-214`).

**The privacy-relevant point:** the block list is stored **on the device**, in `SharedPreferences` under the key `blocked_users_v1`, holding the blocked account's `user_id` and display name. It is never transmitted. That means:

- Do **not** declare it as collected data in either store's form — nothing leaves the device.
- It is not covered by a server-side deletion request, so note in the privacy policy's retention section that blocks clear when the user clears app data or uninstalls.
- Once a `POST /user/block-user` endpoint exists, the blocked-account list becomes server-held personal data about *another* user's relationship to this account, and both privacy forms must be revisited.

Still open for Guideline 1.2, and tracked in `ios-submission-blockers.md` rather than here: the **filtering** bullet (needs a statement about server-side moderation of `/reel/*` uploads) and the inability to report an individual **chat message** as opposed to a reel.

### 4.16 Do not declare the on-device libraries

`ffmpeg_kit`, `gal`, `image_picker`, `video_player`, `audioplayers`, `path_provider`, `connectivity_plus` and `shared_preferences` transmit nothing (§3.2). Declaring "Photos" because `image_picker` exists, or "Files" because `path_provider` exists, adds collection you cannot justify and makes the rest of the label look careless.

---

# PART 5 — OPEN QUESTIONS THE BACKEND OWNER MUST ANSWER BEFORE SUBMISSION

None of these can be resolved by reading the Flutter client. Each one changes a specific answer above. Do not guess at any of them.

| # | Question | What it changes |
|---|---|---|
| **Q1** | Does `POST /user/delete-account` hard-delete or soft-delete? Are the user's uploaded reel videos purged from `/public`? Do their listings, chat messages, reports and interaction rows go? What is retained for statutory/accounting reasons (payment records almost certainly must be), and for how long? | Play's deletion answers; the deletion and retention sections of `privacy-policy.html`; the Apple 5.1.1(v) response |
| **Q2** | How long are chat messages retained? Do they survive the sender's account deletion on the recipient's side? | §1.7 / §2.2 Messages; the policy's retention section |
| **Q3** | **Which Gemini tier and key type is `AIzaSy…OE7Slg`?** A free AI Studio key means Google may retain and human-review prompts and use them to improve its products — which makes Google an independent controller, makes the listing content a **Play "Shared" = Yes**, and means sellers' listing text and shop addresses are being used for model improvement. A paid Cloud/Vertex tier under the Google Cloud DPA does not. | §2.2 footnotes ¹ and ⁵; §3.1 Gemini row; whether the policy must say "shared with" instead of "processed by" |
| **Q4** | Is there a signed data-processing agreement with Sarvam AI, and what is its retention policy for submitted text? Note the script text contains sellers' names and shop addresses. | §3.1 Sarvam row; Play Sharing for Other user-generated content |
| **Q5** | Does the server log or retain `search_txt` against the user id (in a search table, an analytics store, or ordinary HTTP access logs)? | Whether Search History can be answered No (§1.9). Default assumption is Yes |
| **Q6** | Are `/interaction/*` events used for internal analytics or dashboards, or only to compute the seller-facing view/save counts? | Whether **Analytics** must be ticked alongside App Functionality on Usage Data (§1.12) and App interactions (§2.2) |
| **Q7** | Where is `api.reelbharat.com` hosted (provider, country/region)? Are backups encrypted at rest? Which Firebase project region does `reel-bharat-407fb` use? | The cross-border-transfer section of the privacy policy; India DPDP Act disclosures; §3.1 "Where processed" |
| **Q8** | Are Razorpay merchant terms and the Firebase Data Processing Addendum executed in the name of `RP Solution LLP`? | Whether the Play "service provider" carve-out legitimately applies (§2.0 point 2) |
| **Q9** | Does the server reject plain HTTP, and is HSTS enabled? Is `usesCleartextTraffic` disabled in every Android build variant? | The Play "encrypted in transit = Yes" answer (§2.1) |
| **Q10** | Are passwords stored as salted bcrypt/argon2 hashes, and are they excluded from request logging? | §1.1 note; the security section of the privacy policy |

---

## Submission checklist

- [ ] Rotate the Gemini, Sarvam and Google Places keys — they remain in git history (§4.1, §4.11). Moving the calls behind the backend is done.
- [ ] Answer Q1–Q10 (§5) and fold the answers into this file and `store/web/privacy-policy.html`
- [ ] Replace every `[[PLACEHOLDER]]` in the policy, terms and support pages
- [ ] Publish the three HTML pages at `https://api.reelbharat.com/support/privacy-policy`, `/support/terms` and `/support`, and verify `GET /support/privacy-policy` and `GET /support/terms` return a `data.web_url` the in-app WebView can load
- [ ] Add a public account-deletion request section to the hosted support page and set it as the Play data-deletion URL (§2.1)
- [ ] Reconcile the **existing live** Play Data safety form against §2.2 in one batched edit (§4.8)
- [ ] Enter the Apple App Privacy answers from §1, with **Data Used to Track You = None**
- [ ] Confirm `NSUserTrackingUsageDescription` is **absent** and no location purpose string was added (§1.15, §4.5)
- [ ] Add `ITSAppUsesNonExemptEncryption = false` (§4.13)
- [ ] Bundle Space Grotesk and disable runtime font fetching (§4.9)
- [ ] Remove `elevenlabs_flutter` and `lib/screens/test_screen.dart` (§4.10)
- [ ] Resolve the remaining non-privacy blockers separately: IAP vs Razorpay (Guideline 3.1.1) is the big one; block-user and the signup EULA gate are done — see `ios-submission-blockers.md`

---

*Prepared from a direct reading of the ReelBharat Flutter source at branch `18-08-2026-razorpay-integration`. Every factual claim carries a file and line reference; every claim that could not be verified from client code is marked `[BACKEND — CONFIRM]` and listed in Part 5. Last reviewed: `1 August 2026`.*
