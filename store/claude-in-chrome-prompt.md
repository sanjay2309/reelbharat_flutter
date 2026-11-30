You are helping me prepare my iPhone app "ReelBharat" for App Store review. I am signed in to App Store Connect in this browser, and my ReelBharat admin panel is open in another tab.

RULES
- Top right of App Store Connect must show "RP Solution LLP". App: ReelBharat, bundle ID com.reelbharat.app, Apple ID 6809382368. If anything is different, stop and tell me.
- Change only the ReelBharat app.
- Never click "Submit for Review", "Add for Review" or any Delete button without my clear "yes" in chat.
- Never type passwords. If a page asks me to sign in, stop and ask me.
- Never make up IDs or prices. Use only what the admin panel shows.

STEP 1 — PLAN LIST (admin panel tab)
Open Plans. For every plan that is Active and not deleted, record: ID, category (subscription or boost), reel duration (seconds), plan type, price (₹), number of reels, validity (months). Show me this table, then continue.

STEP 2 — AGE RATING
Apps → ReelBharat → General → App Information → Age Rating → Edit.
- Yes: Messaging and Chat, User-Generated Content, Social Media, Advertising.
- None / No: every content question (violence, profanity, mature themes, sexual content, drugs, horror, medical, gambling, contests, loot boxes, health), and Unrestricted Web Access.
Click through to the end and Save. Note the final rating.

STEP 3 — PRIVACY POLICY URL
App Information → Privacy Policy URL: https://api.reelbharat.com/pages/privacy-policy → Save.

STEP 4 — EXISTING PRODUCTS
List every product (Reference Name, Product ID, Type, Status) in BOTH places:
- Monetization → In-App Purchases
- Monetization → Subscriptions → "Non-Renewing Subscriptions" → Manage
There is an old product named "ReelBharat" that is probably the wrong type (Non-Consumable). Show me its Product ID and type and ask me before deleting it. Continue with step 5 while you wait for my answer.

STEP 5 — CREATE ONE PRODUCT PER PLAN FROM STEP 1
- category = subscription → Monetization → Subscriptions → "Non-Renewing Subscriptions" → Manage → "+". Type: Non-Renewing Subscription.
  Product ID: com.reelbharat.app.plan.<ID>
  Reference Name: Reels <duration>s - <reels> reels - <validity> months
- category = boost → Monetization → In-App Purchases → "+". Type: Consumable.
  Product ID: com.reelbharat.app.boost.<ID>
  Reference Name: Boost <duration>s - <validity> months - <ID>
- Never choose Non-Consumable. Type each Product ID exactly: lowercase, no spaces. If an ID is already taken, skip that plan and tell me.

On each product's page:
a) Availability: all countries and regions.
b) Price: base country India → the price point equal to the plan's ₹ price. If that exact price is not offered, pick the nearest one and tell me which. Accept the automatic prices for other countries.
c) Localization, English (U.S.):
   - Plans: Display Name "<reels> Reels, <duration>s, <validity> Months". Description "<reels> AI reels up to <duration>s each, valid <validity> months".
   - Boosts: Display Name "Listing Boost <duration>s". Description "Boost one listing for more visibility".
   - Max 30 characters for the name and 45 for the description. Shorten words if needed, but keep the numbers.
d) Leave Offer Codes, Image, Family Sharing and Tax Category as they are. Leave the review Screenshot empty; I will add it.
e) Review Notes:
   - Plans: "One-time purchase (Non-Renewing Subscription): <reels> AI-generated reels of up to <duration> seconds each, valid for <validity> months. Does not renew automatically. To test: Profile → Subscription Plans → choose this plan → Buy Plan. Restore Purchases is on the same screen."
   - Boosts: "One-time consumable purchase that boosts one listing for more visibility. To test: Profile → My Listings → tap Boost on a listing → choose this boost → Buy Boost."
f) Save. Do NOT click Add for Review.

STEP 6 — VERSION PAGE (App Store tab → iOS App 1.0)
a) Support URL: https://api.reelbharat.com/pages/support
b) Description: remove any mention of Razorpay, UPI, paying on a website, or ₹ prices. After the part about AI scripts / voice-over, add: "AI reels need a reel plan, available as an in-app purchase." Do not call plans monthly, recurring or auto-renewing.
c) Build: if build 1.0.0 (4) is listed, select it. For the export-compliance question, choose that the app uses only standard encryption (HTTPS) and is exempt.
d) App Review Information → Notes: replace with the text between the lines. Do not change the Sign-In (demo account) fields.
--------
All digital items in the iOS app are sold only through Apple In-App Purchase. There is no other payment method in the iOS app.
- Reel plans (Non-Renewing Subscriptions): Profile → Subscription Plans → choose a plan → Buy Plan. Restore Purchases is on the same screen.
- Listing boosts (Consumables): Profile → My Listings → tap Boost on a listing → Buy Boost.
- AI reels: Create → Create Reel With Us. The first time, the app asks permission before sending listing details to Google Gemini (script) and Sarvam AI (voice-over).
Posting listings, browsing and chat are free. Users can report reels and users, and block users, from the reel and chat screens.
--------
e) Save. Do NOT add products to the version and do NOT submit.

FINAL REPORT
Give me:
1. the plan table from step 1
2. the age rating result
3. a table of every product you created: Product ID, Type, India price, Display Name, Status
4. the old "ReelBharat" product's ID and type, and whether it was deleted
5. what you changed on the version page
6. anything you skipped or could not do, and why
