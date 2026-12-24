<div align="center">

<img src="./Payables/Resources/AppIcons/AppIcon.icon/Assets/Payable%20Logo.png" alt="Payables App Logo" width="128" />

# Payables

**Privacy-first subscription, recurring bill & payment plan tracker engineered natively from the ground up for iPhone, iPhone Duo, iPad, Mac, Apple Watch, and Apple Vision Pro — with 100% on-device Apple Intelligence, zero third-party SDKs, and zero developer servers.**

<p>
  <a href="https://github.com/Jhay-EL/Payables-iOS/releases">
    <img src="https://img.shields.io/badge/Release-v1.0-2ea44f?style=for-the-badge&logo=github&logoColor=white" alt="Release v1.0" />
  </a>
  &nbsp;
  <a href="#privacy-security--api-transparency">
    <img src="https://img.shields.io/badge/Privacy-Zero%20Backend%20%7C%20On--Device%20AI-6f42c1?style=for-the-badge&logo=apple&logoColor=white" alt="Privacy: Zero Backend | On-Device AI" />
  </a>
  &nbsp;
  <a href="https://github.com/Jhay-EL/Payables">
    <img src="https://img.shields.io/badge/Android-Companion%20Repo-3DDC84?style=for-the-badge&logo=android&logoColor=black" alt="Payables for Android" />
  </a>
</p>

<p>
  <img src="https://img.shields.io/badge/Swift-SwiftUI%20%2B%20SwiftData-F05138?style=flat-square&logo=swift&logoColor=white" alt="SwiftUI + SwiftData" />
  <img src="https://img.shields.io/badge/Platforms-iOS%20%7C%20iPadOS%20%7C%20macOS%20%7C%20watchOS%20%7C%20visionOS%2026.5%2B-000000?style=flat-square&logo=apple&logoColor=white" alt="Apple Multiplatform 26.5+" />
  <img src="https://img.shields.io/badge/AI-Apple%20Intelligence%20%28FoundationModels%29-AF52DE?style=flat-square" alt="Apple Intelligence FoundationModels" />
  <img src="https://img.shields.io/badge/Sync-Private%20iCloud%20%28CloudKit%29-0A84FF?style=flat-square&logo=icloud&logoColor=white" alt="Private iCloud Sync" />
  <img src="https://img.shields.io/badge/Dependencies-Zero%20Third--Party%20SDKs-10B981?style=flat-square" alt="Zero Third-Party Dependencies" />
  <img src="https://img.shields.io/badge/License-Personal%20Use%20Only-1f6feb?style=flat-square" alt="License: Personal Use Only" />
  <a href="https://buymeacoffee.com/jhayel">
    <img src="https://img.shields.io/badge/Buy%20Me%20a%20Coffee-Support-FFDD00?style=flat-square&logo=buymeacoffee&logoColor=black" alt="Buy Me a Coffee" />
  </a>
</p>

<p>
  <a href="#supported-apple-devices">Supported Devices</a> ·
  <a href="#core-key-features">Core Features</a> ·
  <a href="#privacy-security--api-transparency">Privacy &amp; APIs</a> ·
  <a href="#how-it-was-built">How It Was Built</a> ·
  <a href="#getting-started">Getting Started</a>
</p>

</div>

---

## Why Payables?

Most subscription and bill trackers force you to create an account, link your bank credentials to third-party aggregators, or upload your spending history to remote servers. **Payables was built from scratch to prove a modern personal finance app can be deeply intelligent, multi-device, and completely private:**

- **Local-First + Private iCloud Sync:** All bills, subscriptions, payment plans, price histories, custom icons, categories, and payment methods live in a sandboxed **SwiftData** database synced privately across your own Apple devices via **CloudKit** (`iCloud.jhay.el.Payables`).
- **Zero Developer Servers & Zero Third-Party SDKs:** Built with **100% native Apple frameworks and pure Swift** — no Firebase, no analytics, no ad trackers, no crash-reporting SDKs, and no developer backend. Every optional network request goes directly from your device to the provider you choose and is auditable right here in this repository.
- **100% On-Device AI via Apple Intelligence:** Powered by Apple's **`FoundationModels`** (`SystemLanguageModel` with `@Generable` structured outputs) for savings advice, billing email scanning, logo auto-matching, and price-hike verification — with deterministic local Swift fallbacks whenever Apple Intelligence is unavailable.
- **Zero-API-Key Out-of-the-Box Experience:** Ships with **8,153 bundled offline brand SVG icons** (`theSVG`) and open-source **Frankfurter** live exchange rates so brand recognition and multi-currency conversion work immediately with no account or API key required.

---

## Supported Apple Devices

Payables is not a stretched phone layout. Each Apple platform gets tailored navigation, hardware affordances, and native system extensions from a single multi-target Xcode project (`26.5+`):

| Device / Platform | Target & OS | Native Experience & Optimizations |
| :--- | :--- | :--- |
| **iPhone** | `Payables` · iOS `26.5+` | Compact 4-tab `TabView` (**Dashboard**, **Payables**, **Insights**, **Settings**), Liquid Glass surfaces, Face ID / passcode app lock, Home Screen & Lock Screen widgets, Share Extension, Siri & Spotlight App Shortcuts, and a live 46mm Apple Watch configuration studio. |
| **iPhone Duo (Foldable)** | `Payables` · iOS `27.1+` | Automatic vertical side bar detection (`VerticalBarSupport` via `toolbarVerticalEdge`), adaptive folded/unfolded toolbar placement, and `LockedDualPaneView` with synchronized brand-bleed backdrops (`DualPaneBrandBackdropState`). |
| **iPad** | `Payables` · iPadOS `26.5+` | Balanced dual-pane split workspace pairing the live **Dashboard** / navigation pane alongside **Payables**, **Insights**, **AI Advisor**, or **Price Increase Tracker**, plus full widget and multitasking support. |
| **Mac (macOS Tahoe)** | `Payables` · macOS `26.5+` | App-sandboxed native desktop app with `NavigationSplitView` sidebar, native menu bar commands & keyboard shortcuts (`MacAppCommandCoordinator`), tiered desktop table view & hover cards, unified full-size-content Settings window, macOS Dock icon switching, Touch ID / Password unlock, and `NSBackgroundActivityScheduler`. |
| **Apple Watch** | `PayablesWatch` + `PayablesWatchWidget` · watchOS `26.5+` | Standalone companion app with **dual-channel sync** (`WatchConnectivity` + direct private CloudKit), interactive **Mark Paid / Pause / Resume / Finish** actions, cross-device notification dismissal sync, configurable Up Next window & summary metric, optional wrist privacy masking, and **Watch Face Complications & Smart Stack** (`Circular`, `Corner`, `Rectangular`, `Inline`). |
| **Apple Vision Pro** | `Payables` · visionOS `26.5+` | Spatial dual-pane adaptive layout (`TARGETED_DEVICE_FAMILY = 1,2,7`), **Optic ID** biometric unlock, and on-device Apple Intelligence support. |

---

## Core Key Features

### Subscription, Bill & Payment Plan Tracking
- **Recurring & One-Time Payables:** Track **Weekly**, **Monthly**, **Quarterly**, and **Yearly** bills alongside one-time obligations, complete with `planDetails`, start/end dates, website URLs, notes, and `Active`, `Paused`, and `Finished` states.
- **Fixed-Term Payment Plans & Chronological Schedules:** Built-in `PayablePaymentScheduleCalculator` and `PayablePaymentPlanCard` track installment progress, `paidThroughDate`, remaining balance, and every scheduled payment date — with **per-date manual status overrides** (`PayablePaymentStatusOverride`).
- **Price History with Effective-Date Rules:** Record historical price changes (`PayablePriceHistoryEntry`) and choose exactly how an updated amount applies (**Next Cycle**, **Current Cycle**, **Custom Date**, or **All Payments**).
- **Thoughtful Entry & Lifecycle Ergonomics:** Live visual preview card while adding or editing (`PayableLivePreviewCard`), inline validation, unsaved-changes guard, smart due labels (*"Today"*, *"Tomorrow"*, *"In 3 days"*, *"2 days overdue"*), and quick swipe actions (**Mark Paid**, **Pause/Resume**, **Finish/Reactivate**).
- **Custom Categories & Payment Methods:** Seeded defaults with deterministic UUIDs (`DataSeedHelper`), customizable SF Symbol + hex color categories, and payment methods featuring **13 built-in brand payment icons** (*Visa, Mastercard, Amex, PayPal, Apple Pay, Google Pay, Discover, Venmo, Cash App, Zelle, Klarna, Stripe, Wise*) plus 6 general icons and last-4-digit labels.

### Spending Insights & Dashboard
- **100% Deterministic Financial Math:** Every total, normalized monthly/annual equivalent, currency conversion, and savings calculation runs locally using exact `Decimal` arithmetic (`SpendingInsightsCalculator`) — AI never invents or approximates your numbers.
- **Interactive Native Swift Charts (`InsightsView`):**
  - Daily, weekly, monthly, and yearly average spending summary.
  - Animated drill-down breakdown by **Category**, **Payment Method**, and **Billing Cycle**.
  - **12-Month Cash Flow Forecast** and **Historical Spend** trends.
  - **Paused & Expiring Savings** tracker and **Recent Price Changes** feed.
  - Interactive segmented **Top 5 Most Expensive** concentration chart.
- **At-a-Glance Dashboard:** Customizable summary cards, quick-add category sheet, and a paginated **Upcoming Payments** carousel (`UpcomingPaymentCardView`).

### On-Device Apple Intelligence Suite
All AI features run locally using Apple's **`FoundationModels`** framework (`SystemLanguageModel.default` + `@Generable` structured outputs) with automatic deterministic Swift fallbacks — zero financial records are ever sent to third-party AI clouds.

- **AI Savings Advisor (`AiAdvisorView` & `AiSavingsAdvisorService`):**
  - Cached executive summaries, spending verdicts (**Lean**, **Balanced**, **Elevated**, **Heavy**), and actionable cost-reduction recommendations.
  - Deterministic detection of **category overlaps** and **high-cost commitments** (`≥ 30%` of monthly spend).
  - Interactive **What-If Cancellation Simulator** showing real-time monthly savings, annual savings, and percentage reduction.
  - Natural-language **Ask AI** composer to query your bills, renewals, and annual totals privately.
- **AI Email Subscription Scanner (`Features/EmailScanner/`):**
  - Discovers recurring bills and subscriptions from receipts directly on-device via **iCloud Mail / Gmail / Custom IMAP**, **Gmail & Outlook OAuth**, or **zero-login manual paths** (**Share Extension**, `.eml` files, pasted email text, or **PDF invoices**).
  - Includes a deterministic `EmailPreFilter`, `SubscriptionDeduplicator` against existing payables, clear privacy disclosure sheet, and an interactive review screen before importing.
- **AI Recap Notifications (`AiSummaryNotificationService`):**
  - Optional weekly (Sunday) and monthly (last day of month) AI spending recaps refreshed in the background via `BGTaskScheduler` (iOS) and `NSBackgroundActivityScheduler` (macOS).
- **Region-Aware Price Increase Tracker (`PriceIncreaseTrackerService`):**
  - Queries public Google News RSS using only cleaned service names (automatically skipping generic personal bills like *Rent*, *Mortgage*, or *Utilities*) scoped to each payable's currency region.
  - Verifies genuine price hikes and extracts new prices, deltas, and effective dates locally on-device.

### Brand Identity & 8,153-Icon Offline Catalog
- **Offline `theSVG` Brand Catalog:** Ships with **8,153 bundled brand vector icons** (`Payables/Resources/TheSVG/thesvg_registry.json.zlib` + `thesvg_icons.pack`) rasterized locally via a pure-Swift `SVGRasterizer` — instant logo search with zero API key and full offline support.
- **Live Auto-Matching (`AutoBrandLogoResolver`):** Automatically resolves matching brand logos and accent colors as you type a new payable name.
- **Optional Brandfetch API & Custom Photos:** Add your own optional Keychain-stored **Brandfetch API** key (with live quota viewer) for niche brands, or pick custom images via Apple `PhotosPicker` (normalized to crisp PNGs and synced across devices via CloudKit `@Attribute(.externalStorage)`).
- **Adaptive Brand Backdrops:** Subtle `PayableBrandBackdropView` ambient color bleed derived from each service's logo and brand color.

### Multi-Currency Live Exchange Rates (33 Currencies)
- **33 ISO-4217 Currencies:** Automatic regional currency detection on first launch covering `USD`, `EUR`, `GBP`, `JPY`, `CAD`, `AUD`, `CHF`, `CNY`, `HKD`, `NZD`, `SEK`, `KRW`, `SGD`, `NOK`, `MXN`, `INR`, `RUB`, `ZAR`, `TRY`, `BRL`, `DKK`, `PLN`, `THB`, `IDR`, `HUF`, `CZK`, `ILS`, `MYR`, `PHP`, `RON`, `BGN`, `HRK`, and `ISK`.
- **Selectable FX Providers:**
  - **Frankfurter** (`api.frankfurter.dev` v2 with automatic v1 failover) — open-source default requiring **no API key**.
  - **FreecurrencyAPI** (`api.freecurrencyapi.com` v1) — optional Keychain-stored API key with live quota tracking and automatic provider failover.
- **Smart Local Caching:** 48-hour rate caching, zero-API-call local cross-rate re-basing when switching base currencies, offline short-circuiting, and built-in offline reference rates.

### Widgets, Share Extension, Calendar, Notifications & Siri
- **Home Screen & Lock Screen Widgets (`PayablesWidget`):** Supports `systemSmall`, `systemMedium`, `systemLarge`, `accessoryRectangular`, and `accessoryInline` with `payables://` deep links (`all`, `upcoming/week`, `upcoming/month`, `add`, `payable/<id>`, `scan-shared`) plus an interactive **Widget Preview & Wallpaper Studio** in Settings.
- **Share Extension (`PayablesShareExtension`):** Share billing emails, `.eml` files, or PDF invoices directly from Apple Mail or Files into Payables through an `NSFileCoordinator`-safe App Group handoff (`SharedEmailHandoffStore`) — no inbox login required.
- **Rich Local Notifications (`NotificationManager`):** Independent **Advance** and **Due Date** reminders with customizable times, interruption styles (**Standard**, **Time Sensitive**, **Silent**), notification quick actions (**Mark Paid** and **Snooze 1h**), and cross-device delivered-notification reconciliation via `notificationDismissedAt`.
- **Apple Calendar Sync (`CalendarSyncManager`):** Opt-in EventKit sync that creates clean all-day free events up to 60 days ahead with direct deep links back to each payable.
- **Siri, Apple Shortcuts & Spotlight (`PayablesAppIntents` & `PayableSpotlightIndexer`):**
  - 6 native `AppIntents` with custom visual snippets: **Check Upcoming Payables**, **Get Spending Summary**, **Check Payable Due Date**, **Mark Payable as Paid**, **Add Payable**, and **Open Payable**.
  - Full **CoreSpotlight** indexing so you can jump straight to any subscription from system Search.

### Backup, Export Statements & Android Compatibility
- **Rich Export Formats:**
  - **PDF Statements** (`PDFStatementGenerator` + `PDFStatementCanvas`) for polished printable/archivable billing reports.
  - **Native Excel `.xlsx` Workbooks** (`ExcelWorkbookGenerator` + pure-Swift `MinimalZipWriter`).
  - **Spreadsheet-ready CSV** (`CSVExporter`).
  - **Full JSON Backup & Restore** (`BackupManager`) with embedded Base64 custom icons and duplicate-safe UUID merging.
  - **Single-Payable JSON** export & import (`SinglePayableJSONGenerator`) for sharing individual bills.
- **Android Payables Migration (`AndroidBackupConverter`):** Directly import backups exported from [Payables for Android](https://github.com/Jhay-EL/Payables) — preserving categories, payment methods, brand logos, colors, and price histories.

### Liquid Glass Design System & Personalization
- **Visual Styles (`AppAppearanceManager`):** **System**, **Light**, and **Dark** themes; **Standard**, **Translucent**, and iOS 26 **Liquid Glass** surfaces; **8 Accent Presets** + custom hex picker + system accent; **6 Ambient `MeshGradient` presets** (*Adaptive, Ocean, Aurora, Sunset, Violet, Rose*); **3 Icon Badge styles** (*Gradient, Tinted, Mono*); **Comfortable / Compact** list density; customizable default launch tab and Dashboard panel visibility.
- **12 Alternate App Icons (`AppIconManager`):** Native Apple Icon Composer (`.icon`) Liquid Glass bundles (*Default, Dark, Glass, Glass Dark, Pride, Pride Dark, Red, Red Dark, Emerald, Violet, Sunset, Mono*) — including macOS Dock icon switching.
- **Per-App Language & Region:** Follows Apple's per-app localization settings for dates, numbers, and currency display.

---

<a id="privacy--app-security-transparency"></a>

## Privacy, Security & API Transparency

Every security boundary, entitlement, and network endpoint in Payables is open for inspection in this repository. You can also view the app's privacy policy in [docs/privacy-policy.html](./docs/privacy-policy.html).

### Security & Privacy Architecture

| Layer | Implementation |
| :--- | :--- |
| **Biometric & Passcode Lock** | Opt-in **Face ID**, **Touch ID**, **Optic ID**, or device passcode/password lock (`BiometricAuthManager` via `LocalAuthentication`), configurable auto-lock timeouts, OAuth-flow suppression, and macOS window-deactivation lock. |
| **Apple Keychain Secrets** | Optional API keys (Brandfetch, FreecurrencyAPI) and email credentials are stored exclusively in the system Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`) with no plaintext fallback in Release builds. |
| **Sandboxed SwiftData + Private iCloud** | All user data lives locally in SwiftData with private **CloudKit** sync (`iCloud.jhay.el.Payables`) tied strictly to your own Apple Account, including multi-device deduplication (`CloudKitSyncCoordinator`). |
| **100% On-Device AI** | All AI analysis, email parsing, logo matching, and price-hike verification run locally via `FoundationModels` or deterministic Swift code. |
| **Privacy Manifests & Encryption Compliance** | Dedicated `PrivacyInfo.xcprivacy` manifests ship in all 5 executable targets (Main App, Widgets, Share Extension, Watch App, Watch Complications); `ITSAppUsesNonExemptEncryption = false`. |
| **Granular & Complete Erasure** | Selectively wipe active, paused, or finished payables, categories, payment methods, cached AI reports, or erase all data in **Settings → About Payables → Erase Data**. |

### Connected API Services (Zero Developer Backend)

Payables runs **no developer-owned servers or proxies**. Every optional request goes directly from your Apple device over HTTPS:

| Feature | Provider / Endpoint | Data Sent | Opt-In & Offline Behavior |
| :--- | :--- | :--- | :--- |
| **Live Exchange Rates (Default)** | Frankfurter (`api.frankfurter.dev` v2 / v1) | Base currency code only (e.g., `USD`) | Open-source, **no API key required**; 48h cache + local cross-rate re-basing + offline fallback. |
| **Live Exchange Rates (Optional)** | FreecurrencyAPI (`api.freecurrencyapi.com/v1`) | Base currency code + your Keychain API key | Strictly opt-in in **Settings → Integrations**; includes live quota tracking & failover. |
| **Brand Logos (Optional Fallback)** | Brandfetch (`api.brandfetch.io/v2/brands/{domain}`) | Normalized domain only (e.g., `netflix.com`) | Strictly user-initiated; **8,153 bundled offline `theSVG` icons** work without any network calls. |
| **Price Increase News** | Google News RSS (`news.google.com/rss/search`) | Cleaned service names only (never prices, notes, or personal bills) | Strictly user-initiated scan; articles are verified 100% on-device. |
| **Email Scanner (Optional)** | User's IMAP server, Gmail API, or Microsoft Graph (OAuth) | Only when user connects an inbox and triggers a scan | Completely opt-in; zero-login Share Extension / `.eml` / PDF / paste import works fully offline. |
| **Cross-Device Sync** | Apple iCloud (`CloudKit`) | Your SwiftData records encrypted by Apple | Private Apple Account container; app works 100% offline locally. |

### Permissions & Entitlements

| Capability / Permission | Purpose | Default State |
| :--- | :--- | :--- |
| `NSFaceIDUsageDescription` | Unlocks Payables via Face ID / Touch ID / Optic ID | **Off by default** (opt-in in Security Settings) |
| `UserNotifications` + Time Sensitive | Local due-date, advance, and AI recap reminders with quick actions | Runtime opt-in |
| `NSCalendarsFullAccessUsageDescription` | Opt-in EventKit sync of upcoming bills to Apple Calendar | **Off by default** (opt-in in Integrations) |
| `PhotosUI` (`PhotosPicker`) | Out-of-process custom icon import without full library permission | On user tap only |
| `CloudKit` & `remote-notification` | Private SwiftData sync across iPhone, iPad, Mac, Vision Pro, and Watch | System iCloud (local-first offline) |
| App Groups (`group.jhay.el.Payables`) | Shares widget snapshots, Watch preferences, and Share Extension handoffs locally | On-device shared container |
| `BGTaskScheduler` | Background refresh for widgets, FX rates, and weekly/monthly AI recaps | System-scheduled |
| `AppIntents` & `CoreSpotlight` | On-device Siri, Shortcuts, and system Search indexing | On-device OS integration |

---

## How It Was Built

Payables was engineered as a **pure-Swift, zero-third-party-dependency multiplatform Apple workspace** consisting of **146 Swift source files** across **5 executable targets**, **4 shared source modules**, and **125 Swift Testing unit tests** organized across 11 domain suites.

### Engineering Highlights
- **Zero Third-Party Dependencies:** Even specialized formats — vector SVG rasterization (`SVGRasterizer`), native `.xlsx` spreadsheet generation (`ExcelWorkbookGenerator` + `MinimalZipWriter`), PDF statement canvas rendering (`PDFStatementCanvas`), IMAP client (`ImapEmailScannerClient`), and OAuth coordinator (`OAuthSessionCoordinator`) — are implemented cleanly in native Swift & Apple frameworks.
- **Xcode Synchronized Groups & Feature-First Modularity:** Uses modern Xcode `PBXFileSystemSynchronizedRootGroup` folders with clear vertical feature slices (`Features/`) separated from shared infrastructure (`Services/`), design tokens (`Core/`), and cross-target shared modules (`PayablesModelsShared/`, `PayablesWidgetShared/`, `PayablesShareShared/`, `PayablesWatchShared/`).
- **Dual-Channel Watch Architecture:** Apple Watch stays fast and independent by combining `WatchConnectivity` (instant local relay from iPhone) with direct private `CloudKit` SwiftData sync (`WatchCloudSyncManager`) so it keeps working even when your iPhone is away.
- **Privacy-Safe Diagnostics (`AppLogger`):** Structured `OSLog` categories across sync, notifications, widgets, AI, currency, and Watch connectivity without leaking sensitive financial values.
- **Comprehensive Swift Testing Suite:** **125 `@Test` cases** across 11 domain suites (12 test files) covering core models, payment schedules, spending insights, currency math & FX failover, backup/restore & Android conversion, PDF/XLSX/CSV/JSON exports, branding & SVG matching, email scanning & deduplication, App Intents & Spotlight, notifications & calendar sync, Watch sync, widgets, and appearance/icons.

### Layered Architecture

```text
Adaptive UI Layer (SwiftUI — iPhone TabView, iPhone Duo LockedDualPane, iPad/visionOS SplitView, macOS Tahoe Desktop, watchOS Companion, WidgetKit)
    ↓
Feature & On-Device Intelligence Layer (SpendingInsightsCalculator, AiSavingsAdvisorService, AppleIntelligenceEmailScannerService, PriceIncreaseTrackerService, AutoBrandLogoResolver)
    ↓
Services & Data Portability Layer (CloudKitSyncCoordinator, WatchSyncCoordinator, WidgetSyncCoordinator, CalendarSyncManager, NotificationManager, CurrencyConverter, BackupManager, PDF/XLSX/CSV/JSON Exporters)
    ↓
Apple Platform Persistence & Security (SwiftData + Private CloudKit · App Groups · Apple Keychain · LocalAuthentication · EventKit · CoreSpotlight)
```

### Targets & Modules

| Target / Folder | Kind | Role |
| :--- | :--- | :--- |
| `Payables` | Multiplatform App | Main app for iOS, iPadOS, macOS, and visionOS (`jhay.el.Payables`). |
| `PayablesWidget` | WidgetKit Extension | Home Screen & Lock Screen widgets (`jhay.el.Payables.PayablesWidgetExtension`). |
| `PayablesShareExtension` | Share Extension | Imports shared emails, `.eml`, and PDFs from Mail/Files (`jhay.el.Payables.PayablesShareExtension`). |
| `PayablesWatch` | watchOS App | Standalone Apple Watch companion app (`jhay.el.Payables.watchkitapp`). |
| `PayablesWatchWidget` | watchOS WidgetKit | Watch Face Complications & Smart Stack (`jhay.el.Payables.watchkitapp.PayablesWatchWidgetExtension`). |
| `PayablesModelsShared` | Shared Sources | Core SwiftData models (`Payable`, `Category`, `PaymentMethod`, `BillingCycle`) shared by app & watch. |
| `PayablesWidgetShared` | Shared Sources | Widget snapshots, summary math, and card views shared by main app preview & WidgetKit extension. |
| `PayablesShareShared` | Shared Sources | `NSFileCoordinator`-safe App Group handoff store for the Share Extension. |
| `PayablesWatchShared` | Shared Sources | Watch sync DTOs, deep links, summary calculator, and shared store. |
| `PayablesTests` / `PayablesUITests` | Test Targets | 125 Swift Testing unit tests across 11 domain suites + UI launch tests. |

### Project Structure

```text
Payables-iOS/
├── Payables/
│   ├── App/                        # PayablesApp, ContentView, MacAppCommandCoordinator, PayablesAppIntents
│   ├── Core/
│   │   ├── DesignSystem/           # AppAppearanceManager, AppIconManager, VerticalBarSupport, LiquidGlassSearchBar, NativeDesignSystem/
│   │   ├── Logging/                # AppLogger (privacy-safe OSLog categories)
│   │   ├── Models/                 # DataSeedHelper, PayableFilter
│   │   └── Security/               # BiometricAuthManager
│   ├── Features/
│   │   ├── AiAdvisor/              # AiAdvisorView, AiSavingsAdvisorService
│   │   ├── Dashboard/              # DashboardView (+ Sections), UpcomingPaymentCardView, QuickAddCategorySheet
│   │   ├── EmailScanner/           # Models/, Services/ (Apple Intelligence, PreFilter, Deduplicator, IMAP, Gmail/Outlook OAuth), Views/
│   │   ├── Insights/               # InsightsView (+ Sections/), SpendingInsightsCalculator (+ Models, Breakdown, Forecast, History)
│   │   ├── Organization/           # CategoryManagerView, PaymentMethodManagerView, CustomIconsPickerView
│   │   ├── Payables/               # PayablesListView, PayableDetailView, AddEditPayableSheet, PayablePaymentScheduleCalculator, ExportPayableSheet
│   │   ├── PriceTracker/           # PriceIncreaseTrackerView, PriceIncreaseTrackerService
│   │   └── Settings/               # General/, Integrations/ (AI, Watch, Brandfetch, Freecurrency), DataAndInfo/
│   ├── Services/
│   │   ├── Branding/               # TheSVGCatalogService, SVGRasterizer, AutoBrandLogoResolver, BrandGeneratorService, BrandfetchService, CustomIconsStore
│   │   ├── Currency/               # CurrencyConverter, FreecurrencyApiClient (Frankfurter + FreecurrencyAPI), FreecurrencyKeyStore
│   │   ├── DataPortability/        # BackupManager, AndroidBackupConverter, PDFStatementGenerator, ExcelWorkbookGenerator, MinimalZipWriter, CSVExporter, SinglePayableJSONGenerator
│   │   ├── Intents/                # PayableAppEntity, PayableSpotlightIndexer, PayablesIntentDataStore, PayablesIntentSnippets
│   │   ├── Notifications/          # NotificationManager, AiSummaryNotificationService
│   │   └── Sync/                   # CloudKitSyncCoordinator, WatchSyncCoordinator, WidgetSyncCoordinator, CalendarSyncManager
│   ├── Resources/
│   │   ├── AppIcons/               # 12 native Liquid Glass Icon Composer (.icon) bundles
│   │   └── TheSVG/                 # 8,153 bundled offline brand SVG icons (thesvg_registry.json.zlib + thesvg_icons.pack)
│   └── Assets.xcassets, Info.plist, Payables*.entitlements, PrivacyInfo.xcprivacy
├── PayablesModelsShared/           # Shared SwiftData entities (Payable, Category, PaymentMethod, BillingCycle)
├── PayablesWidget/ & PayablesWidgetShared/
├── PayablesShareExtension/ & PayablesShareShared/
├── PayablesWatch/ & PayablesWatchShared/ & PayablesWatchWidget/
├── PayablesTests/                  # 11 domain suites (Appearance, Branding, Currency, DataPortability, EmailScanner, Insights, Intents, Models, NotificationsAndCalendar, Watch, Widget)
├── PayablesUITests/                # UI & launch tests
└── docs/privacy-policy.html        # App Store privacy policy
```

### Tech Stack

| Category | Technologies |
| :--- | :--- |
| **Language & UI** | Swift, SwiftUI, `@Observable` (Observation), `Swift Charts`, `MeshGradient` |
| **Apple Platforms** | iOS, iPadOS, macOS, watchOS, and visionOS `26.5+` (plus iOS `27.1+` iPhone Duo vertical bar support) |
| **On-Device AI** | Apple Intelligence `FoundationModels` (`SystemLanguageModel`, `LanguageModelSession`, `@Generable`) + deterministic Swift fallback |
| **Persistence & Sync** | `SwiftData`, private `CloudKit`, `WatchConnectivity`, App Groups |
| **System Extensions** | `WidgetKit`, Share Extension, `AppIntents` (`AppShortcutsProvider`), `CoreSpotlight`, `EventKit`, `UserNotifications`, `BackgroundTasks` |
| **Security & Privacy** | `LocalAuthentication` (Face ID / Touch ID / Optic ID), `Security` Framework (Apple Keychain), `PrivacyInfo.xcprivacy`, macOS App Sandbox |
| **Custom Engines** | Pure-Swift SVG rasterizer, `.xlsx` + ZIP generator, PDF statement renderer, IMAP/OAuth clients, XML RSS parser |
| **Testing & Diagnostics** | Swift Testing (`@Test`, 125 unit tests), `XCUITest`, `OSLog` |

---

## Getting Started

### Prerequisites
- **Xcode** with **iOS / iPadOS / macOS / watchOS / visionOS 26.5 SDK** support
- **macOS** (Apple Silicon recommended for testing on-device Apple Intelligence `FoundationModels`)
- An Apple device or simulator running **26.5+**

### Local Setup

1. **Clone the repository:**
   ```bash
   git clone https://github.com/Jhay-EL/Payables-iOS.git
   cd Payables-iOS
   ```

2. **Open the project in Xcode:**
   ```bash
   open Payables.xcodeproj
   ```

3. **Configure Signing & Capabilities (for physical devices):**
   - Select your **Apple Development Team** across `Payables`, `PayablesWidgetExtension`, `PayablesShareExtension`, `PayablesWatch`, and `PayablesWatchWidgetExtension`.
   - If building for a physical device with your own team, update the Bundle Identifiers, iCloud Container (`iCloud.jhay.el.Payables`), and App Group (`group.jhay.el.Payables`) consistently across all 5 targets.

4. **Zero API Keys Needed to Start:**
   - **Brand Logos** work immediately offline using the bundled **8,153-icon `theSVG` catalog**.
   - **Live Multi-Currency Conversion** works immediately via open-source **Frankfurter** (no key required).
   - **Optional Keys:** You can optionally add your own **Brandfetch** or **FreecurrencyAPI** keys inside **Settings → Integrations**, stored securely in the Apple Keychain.

5. **Build, Run & Test:**
   - Pick an **iPhone**, **iPad**, **Mac**, **Apple Watch**, or **Apple Vision Pro** destination in Xcode and press **`⌘R`** to run.
   - Press **`⌘U`** to run the full test suite (`PayablesTests` and `PayablesUITests`), or run via CLI:
     ```bash
     xcodebuild -project Payables.xcodeproj -scheme Payables -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
     ```

---

## Contributing

Bug reports, localizations, security audits, and pull requests are welcome:

1. Fork the repository and create a feature branch (`git checkout -b feat/your-feature`).
2. Follow Swift and SwiftUI conventions, preserve multiplatform compatibility across iOS, iPadOS, macOS, watchOS, and visionOS, and add Swift Testing unit tests where applicable.
3. Open a Pull Request describing your change and confirming it preserves Payables' local-first, zero-backend privacy guarantees.

Found a bug or privacy concern? Open an issue with steps to reproduce, OS version, Apple device model, and relevant screenshots or logs.

---

## Support & Contact

- **Android Companion App:** [Payables for Android on GitHub](https://github.com/Jhay-EL/Payables) · [Google Play Store](https://play.google.com/store/apps/details?id=com.app.payables&pcampaignid=web_share)
- **Privacy Policy:** [docs/privacy-policy.html](./docs/privacy-policy.html)
- **Email:** [jl.temporary@outlook.it](mailto:jl.temporary@outlook.it)
- **Buy Me a Coffee:** [buymeacoffee.com/jhayel](https://buymeacoffee.com/jhayel)

## License

Distributed for **Personal Use Only** (All Rights Reserved). Source code is published for transparency and personal auditing; redistribution or commercial use requires express written permission.

<div align="center">
  <br />
  <sub>Developed by <a href="https://github.com/Jhay-EL">Jhay-EL</a> — If Payables helps you stay on top of your bills, consider leaving a star ⭐!</sub>
</div>
