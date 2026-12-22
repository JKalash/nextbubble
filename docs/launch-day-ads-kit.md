# NextBubble 1.0 — Launch-Day Ads, Attribution & Website Switchover Kit

Execution-ready launch playbook for **NextBubble: Translate Keyboard** (App ID `6846670555`, `com.jkalash.nextbubble`, publisher **Pinklink Services Ltd**).

> [!IMPORTANT]
> **Do not unpause any paid campaign or publish the Reels until App Store 1.0 status flips to `Ready for Distribution` and `https://apps.apple.com/app/id6846670555` opens cleanly on iPhone.** Pre-build everything below as **PAUSED drafts** while Apple App Review runs so Day-1 launch takes under 10 minutes.

### Master Launch Budget & Channel Map

| Priority | Channel | Proof Budget | Attribution Mechanism |
| --- | --- | ---: | --- |
| **1** | **Apple Search Ads Advanced** | **\$100 free credit** (\$0 cash) | Apple `AdServices` token → **RevenueCat** (keyword → trial/paid revenue) |
| **2** | **Grindr Self-Serve** (`selfservice.grindrads.com`) | **€50** initial split test (€25 Var A vs €25 Var B; €50 reserve for winner) | **App Store Connect Campaign Links** (`?pt=...&ct=...&mt=8`) |
| **3** | **Instagram & TikTok Reels** | **€0 organic** → **€30 micro-boost** (gated on organic hold/save KPI) | **App Store Connect Campaign Links** (`ct=ig_reel_bcn_01`, etc.) |

---

## 1. Apple Search Ads (\$100 Free Credit) — Day-1 Campaign Spec

### 1.1 Account & Promo Credit Setup
1. Sign in at `https://searchads.apple.com/` with the Apple Account tied to App Store Connect (`6846670555`).
2. Choose **Apple Search Ads Advanced** (*never* Basic — Basic removes keyword control and breaks keyword-level RevenueCat attribution).
3. Claim the **\$100 (~€92) promotional credit** for new Advanced accounts (applied automatically after adding a billing card; add a valid payment method before campaigns can deliver).
4. **Link Apple Search Ads to RevenueCat (one-time, 3 min):**
   - In Apple Search Ads → **Account Settings → API**, generate/invite an API user (or OAuth client credentials).
   - In **RevenueCat Dashboard → Project Settings → Integrations → Apple Search Ads**, paste the credentials so Campaign, Ad Group, Keyword, and spend sync alongside real Weekly/Annual revenue.

### 1.2 Campaign Structure & Daily Budget Caps

Total daily cap: **€14/day** (~6–7 days of signal on the \$100 / ~€92 free credit — prevents burning the credit in one noisy afternoon).

| Campaign Name | Storefronts | Daily Cap | Audience / Device | Match Strategy | Initial Max CPT |
| --- | --- | ---: | --- | --- | ---: |
| `NB_ES_Exact_Core` | **Spain (ES)** | **€6.00/day** | iPhone only · All users | **Exact Match** (ES + EN bilingual/travel intent) | **€0.85–€1.10** |
| `NB_UKUS_Exact_Travel` | **UK (GB) + US** | **€5.00/day** | iPhone only · All users | **Exact Match** (EN travel, Spanish chat, dating translator intent) | **€0.75–€1.05** |
| `NB_ALL_Discovery` | **ES + GB + US** | **€3.00/day** | iPhone only · All users | **Ad Group A:** Search Match ON (no keywords)<br>**Ad Group B:** Broad Match seeds | **€0.50–€0.65** |

> **Critical anti-cannibalization rule:** Add every exact-match keyword from `NB_ES_Exact_Core` and `NB_UKUS_Exact_Travel` as **Exact-Match Negative Keywords** inside `NB_ALL_Discovery`. That forces Discovery to only bid on *new* search queries while Exact campaigns own known high-intent terms.

### 1.3 Keyword Lists & Initial Max CPT Bids

#### Campaign 1: `NB_ES_Exact_Core` (Spain — Exact Match `[keyword]`)
- **Ad Group 1A · High-Intent Keyboard (`€1.00–€1.10` CPT)**
  - `[teclado traductor]` — €1.10
  - `[traductor teclado]` — €1.10
  - `[translate keyboard]` — €1.10
  - `[translator keyboard]` — €1.05
  - `[teclado traductor whatsapp]` — €1.05
  - `[whatsapp translate keyboard]` — €1.00
  - `[teclado ingles español]` — €0.95
  - `[spanish english keyboard]` — €0.95
  - `[auto translate keyboard]` — €0.95
  - `[ai translate keyboard]` — €0.90
- **Ad Group 1B · Chat & Bilingual Intent (`€0.85–€0.95` CPT)**
  - `[traductor de chat]` — €0.95
  - `[chat translator]` — €0.95
  - `[traductor whatsapp]` — €0.90
  - `[traductor mensajes]` — €0.90
  - `[teclado bilingue]` — €0.85
  - `[bilingual keyboard]` — €0.85
  - `[teclado español ingles]` — €0.85
  - `[traducir mensajes]` — €0.85
- **Ad Group 1C · Competitor Exact (`€0.70–€0.85` CPT)**
  - `[itranslate keyboard]` — €0.85
  - `[itranslate]` — €0.75
  - `[deepl]` — €0.70
  - `[teclado google]` — €0.70
  - `[gboard]` — €0.70

#### Campaign 2: `NB_UKUS_Exact_Travel` (UK + US — Exact Match `[keyword]`)
- **Ad Group 2A · Core Keyboard (`€0.95–€1.05` CPT)**
  - `[translate keyboard]` — €1.05
  - `[translator keyboard]` — €1.05
  - `[translation keyboard]` — €1.00
  - `[spanish keyboard translator]` — €1.00
  - `[spanish english keyboard]` — €0.95
  - `[chat translator keyboard]` — €0.95
  - `[whatsapp translator keyboard]` — €0.95
  - `[ai keyboard translator]` — €0.95
- **Ad Group 2B · Travel / Dating / Bilingual Chat (`€0.75–€0.90` CPT)**
  - `[bilingual keyboard]` — €0.90
  - `[chat translator]` — €0.85
  - `[text translator]` — €0.85
  - `[translate text messages]` — €0.85
  - `[dating chat translator]` — €0.80
  - `[flirt in spanish]` — €0.75
  - `[french english keyboard]` — €0.75
  - `[german english keyboard]` — €0.75
  - `[italian english keyboard]` — €0.75
  - `[portuguese english keyboard]` — €0.75
- **Ad Group 2C · Competitor Exact (`€0.75–€0.85` CPT)**
  - `[itranslate keyboard]` — €0.85
  - `[typewise]` — €0.75
  - `[plug ai]` — €0.75
  - `[rizz keyboard]` — €0.75

#### Campaign 3: `NB_ALL_Discovery` (ES + GB + US — Broad Match & Search Match)
- **Ad Group 3A · Search Match (`€0.55` CPT):** Search Match = **ON**, 0 keywords.
- **Ad Group 3B · Broad Match Seeds (`€0.50–€0.65` CPT):** Search Match = **OFF**.
  - `translate keyboard` — €0.65
  - `teclado traductor` — €0.65
  - `chat translator` — €0.60
  - `bilingual keyboard` — €0.55
  - `spanish keyboard` — €0.55
  - `whatsapp translator` — €0.50

### 1.4 Campaign-Wide Negative Keywords (Apply to All 3 Campaigns)

Add as **Broad Match** negatives unless marked `[exact]`:
- **Wrong modality / non-keyboard:** `camera`, `photo`, `foto`, `voice`, `voz`, `audio`, `pdf`, `document`, `documento`, `scanner`, `escaner`, `ocr`, `dictionary`, `diccionario`, `homework`, `tarea`, `subtitles`, `subtitulos`, `offline`, `sin internet`
- **Freebie / wrong intent:** `free`, `gratis`, `gratuito`, `font`, `fonts`, `fuentes`, `theme`, `temas`, `gif`, `sticker`, `stickers`, `sound`, `piano`, `music`, `midi`
- **Unsupported languages (NextBubble 1.0 supports EN, ES, FR, IT, PT, DE only):** `japanese`, `japones`, `korean`, `coreano`, `chinese`, `chino`, `arabic`, `arabe`, `russian`, `ruso`, `hindi`, `turkish`, `thai`, `vietnamese`, `hebrew`, `polish`, `dutch`, `swedish`
- **Wrong platform:** `android`, `samsung`, `windows`, `mac`

### 1.5 How RevenueCat + Apple `AdServices` Attributes Installs to Paid Revenue

Already wired in production builds at [RevenueCatSandbox.swift](file:///Users/jkalash/Desktop/NextBubble/Hosted/App/RevenueCatSandbox.swift#L240-L244):

```swift
Purchases.configure(with: configuration)
if Self.isProductionBuild {
    Purchases.shared.attribution.enableAdServicesAttributionTokenCollection()
}
```

**End-to-end attribution chain (zero ATT pop-up, zero IDFA):**
1. User taps an Apple Search Ad → installs NextBubble 1.0 → opens app and signs in / loads RevenueCat catalog.
2. On `Self.isProductionBuild`, RevenueCat immediately calls Apple's `AdServices` framework (`AAAttribution.attributionToken()`) to collect Apple's signed attribution token.
3. RevenueCat sends that token to Apple's Attribution API using your linked Apple Search Ads credentials, resolving exact `campaignId`, `adGroupId`, `keywordId`, and `conversionType`.
4. When that user buys **Weekly (€4.99 upfront)** or starts/converts **Annual (€39.99, 7-day trial)**, RevenueCat automatically rolls realized net revenue, trial conversion, and LTV back to the exact **Apple Search Ads campaign and keyword** in **RevenueCat → Charts → Filter/Segment by Media Source / Campaign / Ad Group**.
5. **Day-1 sanity check:** After the first 3–5 ASA taps/installs, verify `Apple Search Ads` appears under **RevenueCat → Customers → Attribution** (`campaign`, `adGroup`, `keyword` populated).

---

## 2. Grindr Self-Serve (`selfservice.grindrads.com`) — Campaign Spec

> [!WARNING]
> **Never promote NextBubble from a personal Grindr profile or DMs** (instant account ban). Run all placements exclusively through `https://selfservice.grindrads.com/`.

### 2.1 App Store Connect Campaign Link Registry (Zero-IDFA Tracking)

Before building ads, generate your `<PROVIDER_TOKEN>` once in **App Store Connect → App Analytics → NextBubble (`6846670555`) → Acquisition → Campaigns → Generate a Campaign Link**.

Every paid/organic external link follows Apple's standard format:
`https://apps.apple.com/app/apple-store/id6846670555?pt=<PROVIDER_TOKEN>&ct=<CAMPAIGN_TOKEN>&mt=8`

App Store Connect natively reports **Impressions / Link Taps → Product Page Views → Total Downloads → Paying Users → Proceeds** broken down by `ct` — with **zero ATT prompt, zero IDFA, and zero ad SDK**.

| Channel / Creative | Exact `ct` Token | Full Destination URL Template |
| --- | --- | --- |
| Grindr Variant A (Price contrast) | `grindr_bcn_varA` | `https://apps.apple.com/app/apple-store/id6846670555?pt=<PROVIDER_TOKEN>&ct=grindr_bcn_varA&mt=8` |
| Grindr Variant B (Copy-paste vibe) | `grindr_bcn_varB` | `https://apps.apple.com/app/apple-store/id6846670555?pt=<PROVIDER_TOKEN>&ct=grindr_bcn_varB&mt=8` |
| Instagram Reel 1 (Barcelona dating) | `ig_reel_bcn_01` | `https://apps.apple.com/app/apple-store/id6846670555?pt=<PROVIDER_TOKEN>&ct=ig_reel_bcn_01&mt=8` |
| Instagram Reel 2 (Madrid landlord) | `ig_reel_mad_02` | `https://apps.apple.com/app/apple-store/id6846670555?pt=<PROVIDER_TOKEN>&ct=ig_reel_mad_02&mt=8` |
| TikTok Reel 1 / Reel 2 | `tt_reel_bcn_01` / `tt_reel_mad_02` | `https://apps.apple.com/app/apple-store/id6846670555?pt=<PROVIDER_TOKEN>&ct=tt_reel_bcn_01&mt=8` |
| IG Micro-Boost (€30 winner) | `ig_reel_boost_win` | `https://apps.apple.com/app/apple-store/id6846670555?pt=<PROVIDER_TOKEN>&ct=ig_reel_boost_win&mt=8` |
| Personal IG Story Launch | `ig_story_launch` | `https://apps.apple.com/app/apple-store/id6846670555?pt=<PROVIDER_TOKEN>&ct=ig_story_launch&mt=8` |
| Website (`nextbubble.app`) CTA | `web_nextbubble` | `https://apps.apple.com/app/apple-store/id6846670555?pt=<PROVIDER_TOKEN>&ct=web_nextbubble&mt=8` |

*(Keep every `ct` token ≤40 chars, alphanumeric + `_` only.)*

### 2.2 Targeting, Dayparting & €50 Split-Test Setup

| Setting | Exact Value |
| --- | --- |
| **Platform / OS** | **iOS (iPhone) ONLY** — explicitly exclude Android |
| **Geography** | **Barcelona** (city + 15 km radius) + **Madrid** (city + 15 km radius), Spain |
| **Dayparting** | **Thursday – Sunday, 18:00 – 02:00 CET** (peak evening chat & going-out hours) |
| **Total Test Budget** | **€50.00** total across 4 peak nights (**€25.00 Variant A** vs **€25.00 Variant B**, ~€6.25/day each; hold €50 in reserve for the winning creative) |
| **Placements** | **Full-Screen Interstitial (`320×480`)** + **Medium Rectangle Banner (`300×250`)** in each variant |
| **Frequency Cap** | **2 impressions / user / day** (prevents banner fatigue in dense neighborhoods like Eixample & Chueca) |

### 2.3 Exact Creative File Paths (`marketing/grindr-ads/export/`)

All 8 production PNGs (1× exact spec and 2× Retina, all ≤111 KB) plus the visual QA sheet are ready in `marketing/grindr-ads/export/`:

| Split-Test Arm | Budget | Copy Hook | Placement | 1× Exact Pixel File | 2× Retina File *(use if uploader accepts high-DPI)* | Destination URL (`ct`) |
| --- | ---: | --- | --- | --- | --- | --- |
| **Variant A** *(Price Contrast)* | **€25** | *"Texting in Spanish? Don't pay €40/mo for a 1,000-char limit."* · CTA: `€4.99/wk · Try free on iPhone` | Interstitial `320×480` | [nextbubble-grindr-a-interstitial-320x480.png](file:///Users/jkalash/Desktop/NextBubble/marketing/grindr-ads/export/nextbubble-grindr-a-interstitial-320x480.png) | [nextbubble-grindr-a-interstitial-320x480@2x.png](file:///Users/jkalash/Desktop/NextBubble/marketing/grindr-ads/export/nextbubble-grindr-a-interstitial-320x480@2x.png) | `ct=grindr_bcn_varA` |
| **Variant A** *(Price Contrast)* | *(shared €25)* | Same price-contrast hook | Banner `300×250` | [nextbubble-grindr-a-banner-300x250.png](file:///Users/jkalash/Desktop/NextBubble/marketing/grindr-ads/export/nextbubble-grindr-a-banner-300x250.png) | [nextbubble-grindr-a-banner-300x250@2x.png](file:///Users/jkalash/Desktop/NextBubble/marketing/grindr-ads/export/nextbubble-grindr-a-banner-300x250@2x.png) | `ct=grindr_bcn_varA` |
| **Variant B** *(Vibe / Workflow)* | **€25** | *"Stop copy-pasting into a translator app mid-chat."* · CTA: `Try free on iPhone` | Interstitial `320×480` | [nextbubble-grindr-b-interstitial-320x480.png](file:///Users/jkalash/Desktop/NextBubble/marketing/grindr-ads/export/nextbubble-grindr-b-interstitial-320x480.png) | [nextbubble-grindr-b-interstitial-320x480@2x.png](file:///Users/jkalash/Desktop/NextBubble/marketing/grindr-ads/export/nextbubble-grindr-b-interstitial-320x480@2x.png) | `ct=grindr_bcn_varB` |
| **Variant B** *(Vibe / Workflow)* | *(shared €25)* | Same workflow hook | Banner `300×250` | [nextbubble-grindr-b-banner-300x250.png](file:///Users/jkalash/Desktop/NextBubble/marketing/grindr-ads/export/nextbubble-grindr-b-banner-300x250.png) | [nextbubble-grindr-b-banner-300x250@2x.png](file:///Users/jkalash/Desktop/NextBubble/marketing/grindr-ads/export/nextbubble-grindr-b-banner-300x250@2x.png) | `ct=grindr_bcn_varB` |

- Visual QA sheet (all 4 ads side-by-side): [preview-sheet.png](file:///Users/jkalash/Desktop/NextBubble/marketing/grindr-ads/export/preview-sheet.png)
- **Moderation fallback:** Variant A deliberately omits Grindr's name while contrasting against €40/mo. If Grindr ad review ever rejects Variant A, do not delay launch — shift the full €50 to Variant B (`grindr_bcn_varB`).

#### Next test: variants C and D

Test these against B and drop A. A leads with a competitor's price and a weekly price before anyone knows what the app does.

| Variant | Headline | Files | Campaign token |
| --- | --- | --- | --- |
| **C** | *He's hot. He only texts in Spanish.* | `nextbubble-grindr-c-*` | `grindr_match_c` |
| **D** | *Flirt in Spanish. Still sound like you.* | `nextbubble-grindr-d-*` | `grindr_voice_d` |

**Before spending:** open the App Store link in the storefront you are targeting. On 22 December 2026 the listing returned 404 in every EU storefront checked, Spain included. Check the EU trader status in App Store Connect. Until it is fixed, target only cities whose storefront opens, such as Mexico City.

Judge each ad on trials and purchases per install, not clicks. `node report.mjs` in the Render shell prints today's active people, free limits reached, trials and paying accounts as totals.

### 2.4 48-Hour Kill / Iterate / Scale KPI Thresholds

**Unit Economics Baseline (with Apple Small Business Program 15% commission):**
- **Weekly Pass (€4.99 upfront, no trial):** ~€4.24 net proceeds Week 1 (minus ~€0.09 OpenAI API cost ≈ **€4.15 Week-1 contribution**; ~€8–€12 LTV at 2–3 week avg retention).
- **Annual Plan (€39.99/yr, 7-day trial):** ~€33.99 net proceeds on conversion (minus ~€5–€9/yr OpenAI API cost ≈ **€25–€29 Year-1 contribution**).
- **Blended Target:** At 6–8% paid conversion (mix of Weekly + Annual), expected net LTV per install is **€1.80–€3.20+**.

Evaluate after **48 hours** (Thu + Fri nights, ~€25 total spend across both arms, ~4,000–10,000 impressions):

| Metric | KILL (Pause Immediately) | ITERATE (Fix Funnel / Bid) | SCALE (Double Down + Expand Cities) |
| --- | --- | --- | --- |
| **CTR — Interstitial (`320×480`)** | `< 1.0%` after 1,500+ impr | `1.0% – 2.5%` | **`≥ 3.0%`** |
| **CTR — Banner (`300×250`)** | `< 0.35%` after 2,000+ impr | `0.35% – 0.8%` | **`≥ 1.0%`** |
| **App Store Page → Install Rate** *(ASC Campaign)* | `< 12%` | `12% – 24%` | **`≥ 25%`** |
| **Effective CPI** | `> €4.50` | `€2.50 – €4.50` | **`≤ €2.20`** |
| **Install → Paid / Trial Start** *(Weekly + Annual)* | `< 2%` after 35+ installs | `2% – 5.9%` *(A/B paywall in RevenueCat, check keyboard setup drop-off in TelemetryDeck)* | **`≥ 6%`** |
| **CAC vs. Realized/Projected Net LTV** | `CAC > 1.5× LTV` *(e.g., CAC > €50 for Weekly-heavy cohort)* | `CAC = 0.8× – 1.5× LTV` | **`CAC ≤ 0.7× LTV`** *(Week-1 payback or <30-day payback)* |

**48-Hour Action Rules:**
1. **Pause the losing format or variant:** If Interstitial beats Banner by >2× on CPI (common on Grindr), cut Banner and put 100% of remaining budget into the winning Interstitial variant.
2. **If clicks are strong (`CTR ≥ 2.5%`) but installs are weak (`< 15%`):** Fix the first 2 App Store screenshots / subtitle before spending another euro.
3. **If installs are strong (`CPI ≤ €2.50`) but paid conversion is `2%–5%`:** Check TelemetryDeck funnel (`keyboard_enabled` → `first_keyboard_translate` → `paywall_viewed`) and test a RevenueCat Offering tweak (zero app update needed).
4. **If Winner hits SCALE:** Put the reserved €50 on the winner for Sat/Sun + open **Berlin, Lisbon, Sitges, and Paris** next week.

---

## 3. Instagram & TikTok Reels Launch Spec

Source scripts: [reels-scripts.md](file:///Users/jkalash/Desktop/NextBubble/marketing/grindr-ads/reels-scripts.md).

### 3.1 Filming & Edit Checklist (Both Reels — ~10 min total to film)
- [ ] **Wait for live App Store 1.0** before posting so every profile link and sticker opens the live App Store page.
- [ ] **Format:** `9:16` (`1080×1920`), raw real iPhone screen recording + 1.5s handheld selfie opener (Reel 1) or voiceover (Reel 2). No device frames, no studio lighting, no AI footage.
- [ ] **Staging & privacy:** Use a second test account you control — never show real people's names/photos or another app's logo as a selling point.
- [ ] **Pre-shot state:** Turn Auto-Translate ON for the test chat before rolling so the keyboard top pill visibly reads `Auto · ES`.
- [ ] **The money shot (non-negotiable):** Type in English, **lift thumbs visibly off screen**, hold on the text box through the ~1-second pause while the English turns into Spanish automatically, *then* tap Send — **one continuous uncut take** (never cut from English straight to sent Spanish).
- [ ] **Captions & safe zone:** Bold white sans on dark ink plate, mint (`#5FC3A8`) for Spanish, orange (`#FF8A3D`) for the stressed word. **Hook caption visible on Frame 1** (zero fade-in). Keep all text clear of top `250 px` and bottom `420 px`.
- [ ] **Voice register accuracy:** Reel 1 uses informal `tú` (*"¿te apetece un vermut en Gràcia?"*); Reel 2 uses formal `usted` (*"¿Podría llamarme antes de venir?"*). Match captions to what NextBubble actually outputs.

### 3.2 Exact Posting Schedule & Campaign Links

| Post | Platform | Exact Hook (Frame 1) | Exact Caption & Hashtags | Link / Bio Campaign Token |
| --- | --- | --- | --- | --- |
| **Reel 1** *(Day 1 — Thu 19:00 CET)* | Instagram Reels + TikTok | `POV: your Barcelona match only texts in Spanish` | `stopped copy-pasting into a translator mid-flirt. it's a keyboard, it translates as I type. #barcelona #datingabroad #expatlife #spanish` | IG: `ct=ig_reel_bcn_01`<br>TikTok: `ct=tt_reel_bcn_01` |
| **Reel 2** *(Day 2 — Fri 12:30 CET)* | Instagram Reels + TikTok | `3 months in Madrid. My landlord only texts in Spanish.` | `the expat hack nobody told me: a keyboard that translates while you type. landlord, gestor, the group chat. #expatinspain #madrid #movingtospain #spanish` | IG: `ct=ig_reel_mad_02`<br>TikTok: `ct=tt_reel_mad_02` |
| **Personal Launch Story** *(Day 1 — immediately on approval)* | Personal Instagram Story | 9:16 exported Bubbleprint Story card + 1-line founder note | Add native **Link Sticker** ("Get NextBubble on iPhone") | `ct=ig_story_launch` |

### 3.3 €30 Micro-Boost Gate Criteria (Strict — Do Not Boost Losers)

Wait **24–48 hours** after both Reels go live organically, then check Instagram Insights / TikTok Analytics:

- **Boost Eligibility Rule:** ONLY boost a Reel if it clears **either**:
  - **`> 35%` 3-second hold rate** (3-sec plays ÷ impressions/views), **OR**
  - **`> 5%` saves + shares rate** (`(saves + shares) ÷ views`).
- **If NEITHER reel clears the gate:** Spend **€0** on boosting. Re-shoot the first 1.5 seconds (stronger visual hook / tighter zoom on the live English → Spanish flip) before putting paid spend behind it.
- **If ONE (or both) clears the gate — €30 Boost Setup (Meta Ads Manager, not the IG app Boost button, so iOS targeting works):**
  - **Budget:** **€30 total** (€10/day × 3 days).
  - **Objective:** App Promotion (or Traffic → App Store Campaign Link if running zero-SDK lightweight tracking).
  - **Destination URL:** `https://apps.apple.com/app/apple-store/id6846670555?pt=<PROVIDER_TOKEN>&ct=ig_reel_boost_win&mt=8`
  - **Targeting:** **iOS (iPhone) only**, Language: **English**, Locations: **Barcelona + Madrid** (*Living in* + *Recently in / Traveling in*), Age `21–48`, Placements: **Instagram Reels + Stories only**. (Let the creative self-select; do not over-constrain EU interest targeting.)

---

## 4. Launch-Day Website Switchover Checklist (`nextbubble.app`)

Execute this immediately when App Store 1.0 flips to **Ready for Distribution**. All 4 files below currently hardcode or assert the TestFlight URL (`https://testflight.apple.com/join/SfjNaedV`).

> **Target URL:** Use `https://apps.apple.com/app/id6846670555` (clean canonical URL) — or swap in `https://apps.apple.com/app/apple-store/id6846670555?pt=<PROVIDER_TOKEN>&ct=web_nextbubble&mt=8` if you want website installs tracked separately in App Store Connect Campaigns.

### 4.1 [showcase/index.html](file:///Users/jkalash/Desktop/NextBubble/showcase/index.html)

| Line | Current (TestFlight Beta) | Replace With (App Store 1.0 Live) |
| --- | --- | --- |
| **L30** *(JSON-LD)* | `"url": "https://nextbubble.app/",` | Keep `"url"` and add right below it:<br>`"downloadUrl": "https://apps.apple.com/app/id6846670555",` |
| **L111** *(Top Nav)* | `<a class="pill" href="https://testflight.apple.com/join/SfjNaedV">Try it free</a>` | `<a class="pill" href="https://apps.apple.com/app/id6846670555">Try it free</a>` |
| **L123** *(Hero CTA)* | `<a class="pill large" href="https://testflight.apple.com/join/SfjNaedV">Try it free <svg ...` | `<a class="pill large" href="https://apps.apple.com/app/id6846670555">Download on the App Store <svg ...` *(or keep `Try it free` to match nav)* |
| **L126** *(Hero Note)* | `<small class="beta-note">Join the beta with Apple’s TestFlight app.</small>` | `<small class="beta-note">Free to download on iPhone · iOS 17+</small>` |
| **L190** *(Bubbleprint Eyebrow)* | `<span class="eyebrow">Coming to the beta</span>` | `<span class="eyebrow">Your writing voice</span>` |
| **L221** *(Bottom Join Copy)* | `<p>Open the invite on your iPhone. TestFlight will walk you through installing NextBubble.</p>` | `<p>Download NextBubble from the App Store and enable the keyboard in seconds.</p>` |
| **L223** *(Bottom Join CTA)* | `<a class="pill large" href="https://testflight.apple.com/join/SfjNaedV">Join on TestFlight</a>` | `<a class="pill large" href="https://apps.apple.com/app/id6846670555">Download on the App Store</a>` |

### 4.2 [showcase/screens.html](file:///Users/jkalash/Desktop/NextBubble/showcase/screens.html)

| Line | Current (TestFlight Beta) | Replace With (App Store 1.0 Live) |
| --- | --- | --- |
| **L17** *(Top Nav)* | `<a href="https://testflight.apple.com/join/SfjNaedV">Try it free</a>` | `<a href="https://apps.apple.com/app/id6846670555">Try it free</a>` |

### 4.3 [scripts/website-beta.py](file:///Users/jkalash/Desktop/NextBubble/scripts/website-beta.py)

`website-beta.py` currently rejects any non-TestFlight URL and asserts exact TestFlight copy counts — update these lines so packaging succeeds cleanly for 1.0:

| Lines | Current Assertion / Value | Update To |
| --- | --- | --- |
| **L14** | `default_link = "https://testflight.apple.com/join/SfjNaedV"` | `default_link = "https://apps.apple.com/app/id6846670555"` |
| **L17** | `r'https://testflight[.]apple[.]com/join/[A-Za-z0-9]+'` | `r'https://apps[.]apple[.]com/(?:[a-z]{2}/)?app/(?:apple-store/)?id\d+(?:[?][A-Za-z0-9_=&-]+)?'` |
| **L24–L25** | `copy = 'Open the invite on your iPhone. TestFlight will walk you through installing NextBubble.'`<br>`note = 'Join the beta with Apple’s TestFlight app.'` | Match the new L221 `copy` and L126 `note` strings in `showcase/index.html` verbatim. |
| **L27–L30** | Checks `html.count(anchor) == 3`, `html.count(anchor + '>Try it free') == 2`, `screens.count(anchor) == 1` | Keep exact count checks (update `>Try it free` count if you changed L123 button text to `Download on the App Store`). |
| **L33** | `html.replace(anchor + '>Join on TestFlight</a>', ...)` | `html.replace(anchor + '>Download on the App Store</a>', ...)` |

### 4.4 [scripts/deploy.py](file:///Users/jkalash/Desktop/NextBubble/scripts/deploy.py) *(Don't Forget This!)*

`scripts/deploy.py site` also hardcodes TestFlight validation before invoking `website-beta.py`:

| Lines | Current | Update To |
| --- | --- | --- |
| **L153** | `DEFAULT_INVITE = "https://testflight.apple.com/join/SfjNaedV"` | `DEFAULT_INVITE = "https://apps.apple.com/app/id6846670555"` |
| **L160** | `re.fullmatch(r"https://testflight\.apple\.com/join/[A-Za-z0-9]+", link)` | Allow App Store URL (`r"https://apps\.apple\.com/(?:[a-z]{2}/)?app/(?:apple-store/)?id\d+(?:\?[A-Za-z0-9_=&-]+)?"`) |
| **L175** | `home.count("https://testflight.apple.com/join/") == (3 if link else 0)` | `home.count("https://apps.apple.com/") == (3 if link else 0)` (and assert `"testflight.apple.com" not in home`) |

### 4.5 Verify, Package & Go-Live Smoke Check (2 Minutes)
1. **Verify zero stale TestFlight strings remain:**
   ```bash
   grep -rn "testflight\|SfjNaedV\|Coming to the beta" showcase/
   ```
   *(Expected: 0 matches.)*
2. **Commit & package:**
   ```bash
   python3 scripts/website-beta.py
   # or after committing to main:
   python3 scripts/deploy.py site
   ```
3. **Upload zip to Cloudflare Pages** (`nextbubble.app` direct upload).
4. **Live smoke test on iPhone Safari:**
   - Open `https://nextbubble.app/` → tap top-right CTA, hero CTA, and bottom CTA → confirm all 3 open the live **App Store** sheet for **NextBubble: Translate Keyboard** (not TestFlight).
   - Open `https://nextbubble.app/screens.html` → tap `Try it free` → confirm App Store opens.
   - Open `https://nextbubble.app/privacy` → confirm 200 OK.

---

## 5. Ready-to-Paste Claude Browser Prompt (Parallel Draft Setup While Waiting for App Review)

Copy-paste the block below into a parallel Claude Browser session to pre-create your Apple Search Ads (\$100 credit) and Grindr Self-Serve **PAUSED** draft campaigns while Apple reviews 1.0:

```text
You are helping me pre-stage PAUSED draft ad campaigns for my iOS app "NextBubble: Translate Keyboard" (App Store ID: 6846670555, Bundle ID: com.jkalash.nextbubble, Company: Pinklink Services Ltd) while Apple App Review is running.

STRICT SAFETY RULES:
1. NEVER enter credit card details, authorize payments, or unpause/launch any campaign. Leave EVERY campaign and ad group PAUSED or in DRAFT state.
2. NEVER click Submit/Cancel/Modify on my pending App Store 1.0 release inside App Store Connect.
3. Whenever you hit Apple ID login, 2FA, CAPTCHA, or a billing form, STOP and ask me to complete that step manually, then continue once I confirm.

PHASE 1 — App Store Connect Campaign Link Token (Read-Only):
- Open https://appstoreconnect.apple.com/ → App Analytics → NextBubble (6846670555) → Acquisition → Campaigns → Generate a Campaign Link.
- Copy my exact Provider Token (`pt=<PROVIDER_TOKEN>`) and create/confirm these campaign link URLs:
  - Variant A: https://apps.apple.com/app/apple-store/id6846670555?pt=<PROVIDER_TOKEN>&ct=grindr_bcn_varA&mt=8
  - Variant B: https://apps.apple.com/app/apple-store/id6846670555?pt=<PROVIDER_TOKEN>&ct=grindr_bcn_varB&mt=8
  - IG Reel 1: https://apps.apple.com/app/apple-store/id6846670555?pt=<PROVIDER_TOKEN>&ct=ig_reel_bcn_01&mt=8
  - IG Reel 2: https://apps.apple.com/app/apple-store/id6846670555?pt=<PROVIDER_TOKEN>&ct=ig_reel_mad_02&mt=8
- Report the exact Provider Token back to me.

PHASE 2 — Apple Search Ads Advanced ($100 Free Credit) — ALL PAUSED:
- Open https://searchads.apple.com/ and sign in (pause for me if login/2FA is required).
- Select Apple Search Ads **Advanced** (NOT Basic), verify the $100 promotional credit is available/applied, and link App ID 6846670555.
- If billing setup is required before creating campaigns, pause and let me enter the card myself.
- Create 3 PAUSED campaigns (iPhone only, App Store Search Results placement):
  1. Campaign `NB_ES_Exact_Core` | Storefront: Spain | Daily Budget: €6.00 | Status: PAUSED
     - Ad Group `ES_Keyboard_Exact` (Search Match OFF, Default Max CPT €1.05): Exact Match `[teclado traductor]`, `[traductor teclado]`, `[translate keyboard]`, `[translator keyboard]`, `[teclado traductor whatsapp]`, `[whatsapp translate keyboard]`, `[teclado ingles español]`, `[spanish english keyboard]`, `[auto translate keyboard]`, `[ai translate keyboard]`
     - Ad Group `ES_Chat_Exact` (Search Match OFF, Default Max CPT €0.90): Exact Match `[traductor de chat]`, `[chat translator]`, `[traductor whatsapp]`, `[traductor mensajes]`, `[teclado bilingue]`, `[bilingual keyboard]`, `[teclado español ingles]`, `[traducir mensajes]`
     - Ad Group `ES_Competitors_Exact` (Search Match OFF, Default Max CPT €0.75): Exact Match `[itranslate keyboard]`, `[itranslate]`, `[deepl]`, `[teclado google]`, `[gboard]`
  2. Campaign `NB_UKUS_Exact_Travel` | Storefronts: United Kingdom + United States | Daily Budget: €5.00 | Status: PAUSED
     - Ad Group `UKUS_Keyboard_Exact` (Search Match OFF, Default Max CPT €1.00): Exact Match `[translate keyboard]`, `[translator keyboard]`, `[translation keyboard]`, `[spanish keyboard translator]`, `[spanish english keyboard]`, `[chat translator keyboard]`, `[whatsapp translator keyboard]`, `[ai keyboard translator]`
     - Ad Group `UKUS_Bilingual_Exact` (Search Match OFF, Default Max CPT €0.85): Exact Match `[bilingual keyboard]`, `[chat translator]`, `[text translator]`, `[translate text messages]`, `[dating chat translator]`, `[flirt in spanish]`, `[french english keyboard]`, `[german english keyboard]`, `[italian english keyboard]`, `[portuguese english keyboard]`
     - Ad Group `UKUS_Competitors_Exact` (Search Match OFF, Default Max CPT €0.75): Exact Match `[itranslate keyboard]`, `[typewise]`, `[plug ai]`, `[rizz keyboard]`
  3. Campaign `NB_ALL_Discovery` | Storefronts: Spain + UK + US | Daily Budget: €3.00 | Status: PAUSED
     - Ad Group `Search_Match` (Search Match ON, Default Max CPT €0.55, 0 keywords)
     - Ad Group `Broad_Seeds` (Search Match OFF, Default Max CPT €0.60): Broad Match `translate keyboard`, `teclado traductor`, `chat translator`, `bilingual keyboard`, `spanish keyboard`, `whatsapp translator`
     - Add all Exact Match keywords from Campaigns 1 & 2 as Exact Match Negative Keywords in `NB_ALL_Discovery`.
- Add these Broad Match Negative Keywords to all 3 campaigns: `camera`, `photo`, `foto`, `voice`, `voz`, `audio`, `pdf`, `document`, `documento`, `scanner`, `escaner`, `ocr`, `dictionary`, `diccionario`, `homework`, `tarea`, `subtitles`, `subtitulos`, `offline`, `sin internet`, `free`, `gratis`, `gratuito`, `font`, `fonts`, `fuentes`, `theme`, `temas`, `gif`, `sticker`, `stickers`, `piano`, `music`, `midi`, `japanese`, `japones`, `korean`, `coreano`, `chinese`, `chino`, `arabic`, `arabe`, `russian`, `ruso`, `hindi`, `turkish`, `thai`, `vietnamese`, `hebrew`, `polish`, `dutch`, `swedish`, `android`, `samsung`, `windows`, `mac`.

PHASE 3 — Grindr Self-Serve Draft Campaigns (ALL PAUSED / DRAFT):
- Open https://selfservice.grindrads.com/ and start advertiser signup/login (pause for me at email verification/login/billing).
- Create 2 DRAFT/PAUSED campaigns (or 1 campaign with 2 ad sets) for our €50 split test:
  - Shared targeting: **iOS only (exclude Android)**, Geo: **Barcelona + Madrid, Spain**, Dayparting: **Thu–Sun 18:00–02:00 CET**, Frequency cap: **2 impressions/user/day**.
  - Arm A (`NB_Grindr_ES_VarA` — Budget €25 total):
    - Destination URL: `https://apps.apple.com/app/apple-store/id6846670555?pt=<PROVIDER_TOKEN>&ct=grindr_bcn_varA&mt=8`
    - Ask me to upload (or pick from `/Users/jkalash/Desktop/NextBubble/marketing/grindr-ads/export/`):
      - `nextbubble-grindr-a-interstitial-320x480.png` (or `@2x.png` if accepted)
      - `nextbubble-grindr-a-banner-300x250.png` (or `@2x.png` if accepted)
  - Arm B (`NB_Grindr_ES_VarB` — Budget €25 total):
    - Destination URL: `https://apps.apple.com/app/apple-store/id6846670555?pt=<PROVIDER_TOKEN>&ct=grindr_bcn_varB&mt=8`
    - Ask me to upload (or pick from `/Users/jkalash/Desktop/NextBubble/marketing/grindr-ads/export/`):
      - `nextbubble-grindr-b-interstitial-320x480.png` (or `@2x.png` if accepted)
      - `nextbubble-grindr-b-banner-300x250.png` (or `@2x.png` if accepted)

When done, give me a checklist confirming: (1) my exact ASC `pt` token, (2) all 3 Apple Search Ads campaigns are PAUSED with exact bids/negatives, (3) both Grindr Self-Serve arms are DRAFT/PAUSED, and (4) any manual steps left (card entry / RevenueCat ASA API link).
```
