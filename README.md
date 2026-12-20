# CnG Collection

Native SwiftUI iOS Pokémon price checker & portfolio tracker (English singles, Japanese singles, graded slabs, and sealed products) paired with a free-start Cloudflare Worker pricing API.

## Architecture
- **`ios/`** — Native SwiftUI iOS 17+ app (`com.cngproductions.cngcollection`), XcodeGen (`ios/project.yml`), SwiftData portfolio & daily snapshots, Swift Charts interactive history, on-device Apple Vision camera OCR & barcode scanner, one-tap eBay sold comps by grade, and built-in TCGdex fallback.
- **`worker/`** — Cloudflare Worker (`cng-collection-api`) combining TCGdex + tcgcsv.com with KV caching, daily price-history cron (`0 21 * * *`), and a drop-in `PricingProvider` interface for upgrading later to JustTCG or PokemonPriceTracker.
- **`.github/workflows/`** — Automated CI (`ci.yml`: Worker TypeScript/Vitest + macOS Xcode build & Swift unit tests) and manual TestFlight deployment (`ios-testflight.yml`).

## Quick Start
### 1. Deploy the Cloudflare Worker
```bash
cd worker
npm install
npx wrangler kv namespace create PRICE_CACHE
# Paste the returned KV id into worker/wrangler.toml
npx wrangler deploy
```
Then paste your deployed `*.workers.dev` URL into **Portfolio → Settings** inside the app.

### 2. Ship Build 1 to TestFlight
1. Create the app record for `com.cngproductions.cngcollection` (**CnG Collection**) in App Store Connect.
2. Add the 5 repository secrets under **Settings → Secrets and variables → Actions**:
   - `ASC_KEY_ID`
   - `ASC_ISSUER_ID`
   - `ASC_KEY_P8`
   - `IOS_DIST_P12_BASE64`
   - `IOS_DIST_P12_PASSWORD`
3. Run **Actions → CnG Collection to TestFlight → Run workflow**.
