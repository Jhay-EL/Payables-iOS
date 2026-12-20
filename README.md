<div align="center">

<img src="./Payable%20Logo.png" alt="Payables App Logo" width="128" />

# Payables

**Privacy-first subscription & recurring bill tracker built from the ground up for iPhone, iPad, Mac, and Apple Vision Pro — featuring on-device Apple Intelligence, SwiftData + iCloud sync, Face ID / Touch ID / Optic ID app lock, Siri & Shortcuts, and zero developer servers.**

<p>
  <a href="https://github.com/Jhay-EL/Payables-iOS/releases">
    <img src="https://img.shields.io/badge/Release-v1.0-2ea44f?style=for-the-badge&logo=github&logoColor=white" alt="Release v1.0" />
  </a>
  &nbsp;
  <a href="#privacy--app-security-transparency">
    <img src="https://img.shields.io/badge/Privacy-Zero%20Backend%20%7C%20On--Device%20AI-6f42c1?style=for-the-badge&logo=apple&logoColor=white" alt="Privacy: Zero Backend | On-Device AI" />
  </a>
  &nbsp;
  <a href="https://github.com/Jhay-EL/Payables">
    <img src="https://img.shields.io/badge/Android-Companion%20Repo-3DDC84?style=for-the-badge&logo=android&logoColor=black" alt="Payables for Android" />
  </a>
</p>

<p>
  <img src="https://img.shields.io/badge/Swift-SwiftUI%20%2B%20SwiftData-F05138?style=flat-square&logo=swift&logoColor=white" alt="SwiftUI + SwiftData" />
  <img src="https://img.shields.io/badge/Platforms-iOS%20%7C%20iPadOS%20%7C%20macOS%20%7C%20visionOS%2026.5%2B-000000?style=flat-square&logo=apple&logoColor=white" alt="Apple Multiplatform 26.5+" />
  <img src="https://img.shields.io/badge/AI-Apple%20Intelligence%20%28FoundationModels%29-AF52DE?style=flat-square" alt="Apple Intelligence FoundationModels" />
  <img src="https://img.shields.io/badge/Sync-Private%20iCloud%20%28CloudKit%29-0A84FF?style=flat-square&logo=icloud&logoColor=white" alt="Private iCloud Sync" />
  <img src="https://img.shields.io/badge/License-Personal%20Use%20Only-1f6feb?style=flat-square" alt="License: Personal Use Only" />
  <a href="https://buymeacoffee.com/jhayel">
    <img src="https://img.shields.io/badge/Buy%20Me%20a%20Coffee-Support-FFDD00?style=flat-square&logo=buymeacoffee&logoColor=black" alt="Buy Me a Coffee" />
  </a>
</p>

<p>
  <a href="#built-for-every-apple-device">Apple Platforms</a> ·
  <a href="#core-features">Core Features</a> ·
  <a href="#privacy--app-security-transparency">Privacy &amp; Security</a> ·
  <a href="#connected-api-services--zero-backend-transparency">API Transparency</a> ·
  <a href="#architecture--tech-stack">Architecture</a> ·
  <a href="#getting-started">Getting Started</a>
</p>

</div>

---

## Why Payables?

Most bill and subscription trackers require creating an account, linking bank logins to third-party aggregators, or uploading your financial history to cloud servers. **Payables takes the opposite approach — engineered natively for the Apple ecosystem:**

- **100% Local-First & Private iCloud Sync:** All subscriptions, bills, price history, categories, and payment methods live in a sandboxed **SwiftData** store with private **CloudKit** sync across your own Apple devices. API keys are protected in the **Apple Keychain**.
- **Zero Developer Servers & Zero Telemetry:** No developer backend, no analytics SDKs, no crash trackers, and no ads. Every optional network request goes directly from your device over HTTPS to the provider you opt into — verifiable in this repository.
- **100% On-Device AI with Apple Intelligence:** Powered natively by Apple's **`FoundationModels`** framework (`SystemLanguageModel` with `@Generable` structured outputs), with an automatic deterministic on-device fallback on unsupported devices or simulators. Your subscription notes and financial records never leave your device.
- **One Universal Apple Codebase:** Built from the ground up with SwiftUI, SwiftData, Swift Charts, App Intents, and LocalAuthentication to feel completely native on **iPhone, iPad, Mac, and Apple Vision Pro**.

---

## Built for Every Apple Device

Rather than porting a mobile layout across screens, Payables adapts natively to each Apple platform in `ContentView`:

| Platform | Adaptive Layout & Native Optimizations |
| :--- | :--- |
| **iPhone (iOS)** | Compact 4-tab `TabView` (**Dashboard**, **Payables**, **Insights**, **Settings**), Face ID app lock, native `PhotosPicker`, and Siri/Spotlight App Shortcuts. |
| **iPad (iPadOS)** | Dual-pane `NavigationSplitView` pairing the live **Dashboard** sidebar (`320–420pt`) with **Payables**, **Insights**, **AI Advisor**, or **Price Increase Tracker** side by side. |
| **Mac (macOS)** | Desktop multi-column `NavigationSplitView` with `.listStyle(.sidebar)`, native `SidebarCommands()` menu support, `1050×720` default window sizing, Touch ID / Password unlock, and AppKit (`NSImage`) logo rendering. |
| **Apple Vision Pro (visionOS)** | Spatial dual-pane `NavigationSplitView` layout with **Optic ID** biometric unlock and Apple Intelligence support. |

- **Appearance & Localization:** Supports **System**, **Light Mode**, and **Dark Mode** (`AppearanceSettingsView`) and follows Apple's per-app **Language & Region** preferences for dates, numbers, and currency formatting (`LanguageSettingsView`).

---

## Core Features

### Subscription & Bill Management
- **Complete Lifecycle Tracking:** Track recurring subscriptions and one-time bills across **Weekly**, **Monthly**, **Quarterly**, and **Yearly** billing cycles, with plan details, start/end dates, website links, notes, and `Active`, `Paused`, and `Finished` states.
- **Smart Due-Date Engine:** Automatic next-due calculation (`BillingCycle`), overdue/due-today/due-soon detection, relative due labels (*"Today"*, *"Tomorrow"*, *"In 3 days"*, *"2 days overdue"*), quick **Mark as Paid**, pause/resume, and filtered views.
- **Custom Categories & Payment Methods:** Organize payables with customizable categories (SF Symbols + hex colors, seeded with sensible defaults via `DataSeedHelper`) and payment methods with custom icons, colors, and last-4-digit labels.
- **Official Brand Logos & Custom Icons:** Search official brand logos and matching brand colors via the **Brandfetch Brand API** (`BrandfetchService`) or import custom images from your Apple **Photos** library (`PhotosUI` / `PhotosPicker`). Icons are normalized to crisp PNGs (max 512px) and cached locally in Application Support (`CustomIconsStore`).

### Spending Insights, Charts & Price History
- **100% Deterministic On-Device Math:** All totals, monthly equivalent normalizations, multi-currency conversions, and savings calculations run locally in Swift using exact `Decimal` arithmetic — no AI model or remote server is ever used for financial math.
- **Native Swift Charts (`InsightsView`):** Visualize monthly expenditure with an interactive `SectorMark` category breakdown chart, per-category percentage shares, and billing cycle distribution.
- **Price History Tracking:** Record historical price changes per subscription (`PayablePriceHistoryEntry`) to see how services evolve over time.
- **What-If Cancellation Simulator:** Toggle subscriptions off interactively inside **AI Savings Advisor** to see immediate monthly savings, annual savings, and percentage reduction in real time.

### Privacy-First AI Suite (100% On-Device)
- **Apple Intelligence (`FoundationModels`) + Deterministic Fallback:** Automatically runs on-device using `SystemLanguageModel.default` and typed `@Generable` schemas on supported Apple Intelligence devices, and seamlessly falls back to local deterministic analysis when unavailable — completely offline with no API keys required.
- **AI Savings Advisor & Ask AI Q&A (`AiSavingsAdvisorService`):**
  - Generates cached executive summaries, spending verdicts (`Lean`, `Balanced`, `Elevated`, `Heavy`), and actionable saving tips.
  - Deterministically flags **category overlaps** and **high-cost commitments** (`≥ 30%` of monthly spend) so savings estimates are always exact.
  - Ask natural-language questions about your highest expenses, annual totals, upcoming renewals, or potential savings directly inside **AI Advisor**.
- **Region-Aware Price Increase Tracker (`PriceIncreaseTrackerService`):**
  - Scans public Google News RSS feeds (`when:60d`) using only cleaned subscription service names — automatically skipping generic personal bills (e.g., *Rent*, *Mortgage*, *Utilities*, *Insurance*).
  - Automatically scopes queries to each payable's currency region (`US`, `DE/Europe`, `GB`, `CA`, `AU`, `JP`, `CH`, `IN`).
  - Verifies whether articles confirm real subscription price hikes and extracts new prices & effective dates using on-device **Apple Intelligence** or local keyword/regex heuristics.

### Notifications, Siri & Shortcuts
- **Local Due-Date Reminders (`NotificationManager`):** Powered by `UserNotifications` (`UNUserNotificationCenter`), scheduling 9:00 AM advance reminders ahead of each due date, with one-tap test notifications and automatic cleanup when payables are paused, finished, or deleted.
- **Siri, Spotlight & Apple Shortcuts (`PayablesAppIntents`):** Native `AppIntents` and `AppShortcutsProvider` integration lets you check bills hands-free with phrases like:
  - *"Check my Payables"*
  - *"Show upcoming bills in Payables"*
  - *"What subscriptions are due in Payables"*

### Multi-Currency, Backups & Exports
- **Multi-Currency Conversion (`CurrencyConverter`):** Track subscriptions in `USD`, `EUR`, `GBP`, `CAD`, `AUD`, `JPY`, `CHF`, or `INR` with searchable default currency settings and automatic converted monthly equivalents.
- **Portable JSON Backup/Restore & CSV Export (`BackupManager` & `CSVExporter`):** Export full structured JSON backups (categories, payment methods, payables, brand colors, and custom icon references), restore with duplicate-safe UUID merging, or export spreadsheet-ready **CSV** files using native SwiftUI `.fileExporter` and `.fileImporter`.

---

## Privacy & App Security Transparency

Payables is engineered so you can audit every security boundary and network call directly in this repository.

### App Security & Access Controls
| Layer | Implementation |
| :--- | :--- |
| **Biometric & Passcode App Lock** | Opt-in **Face ID**, **Touch ID**, **Optic ID**, or device passcode/password lock (`BiometricAuthManager` via `LocalAuthentication`), with configurable auto-lock timeouts (*Immediately*, *30 seconds*, *1 minute*, *5 minutes*) and identity verification before enabling. |
| **Apple Keychain Storage** | User-configured Brandfetch API keys are stored in the system Keychain (`SecItemAdd` / `SecItemUpdate` / `SecItemCopyMatching`) with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`. |
| **Sandboxed SwiftData + Private iCloud** | All payables, categories, payment methods, and price history live in a local SwiftData store with private **CloudKit** sync tied exclusively to your own Apple Account. |
| **100% On-Device AI** | Both **AI Savings Advisor** and **Price Increase Verification** run locally via Apple Intelligence (`FoundationModels`) or deterministic Swift heuristics — zero prompts, notes, or financial figures are sent to cloud AI providers. |
| **Granular & Full Data Erasure** | Delete active, paused, or finished payables, payment methods, categories, cached AI reports, or wipe everything in one tap via **Settings → About Payables → Erase Data**. |

### Connected API Services & Zero-Backend Transparency

Payables runs **no developer-owned backend or proxy servers**. Every external call goes directly from your Apple device over HTTPS:

| Feature | Endpoint / Provider | Data Sent | Control & Fallback |
| :--- | :--- | :--- | :--- |
| **Brand Logos & Colors** | Brandfetch Brand API (`api.brandfetch.io/v2/brands/{domain}`) & Viewer API (`/v2/viewer`) | Normalized brand domain only (e.g., `netflix.com`) | Strictly user-initiated icon search; supports your own Keychain-stored API key with live usage & quota tracking in **Settings → Brandfetch API**. |
| **Price Increase News** | Google News RSS (`news.google.com/rss/search`) | Cleaned subscription service names only (never amounts, notes, or personal bills) | Strictly user-initiated scan; articles are verified 100% on-device via Apple Intelligence or local heuristics. |
| **Cross-Device Sync** | Apple iCloud (`CloudKit`) | Your SwiftData records encrypted in transit & at rest by Apple | Managed through your private Apple Account; works fully offline locally. |

### Permissions & Entitlements Transparency

| Permission / Capability | Purpose | Default / Opt-In |
| :--- | :--- | :--- |
| `NSFaceIDUsageDescription` | Unlocks Payables via Face ID / Touch ID / Optic ID when App Lock is enabled | **Off by default** (opt-in in Security Settings) |
| `UserNotifications` | Schedules local due-date and advance payment reminders | Runtime permission (opt-in in Notification Settings) |
| `PhotosUI` (`PhotosPicker`) | Imports custom subscription icons without requesting full photo library access | Out-of-process system picker (on user tap only) |
| `CloudKit` & `remote-notification` | Private SwiftData sync across your Apple devices via iCloud | System iCloud capability (local-first offline) |
| `AppIntents` | Exposes on-device Siri & Shortcuts actions without sharing your database externally | On-device OS integration (configurable in Siri & Shortcuts Settings) |

### User Data Controls
- **Zero Collection:** No personal or financial data is ever sent to any developer server.
- **Full Portability:** Export your entire dataset offline as **JSON** or **CSV** anytime via native Apple Files / Finder.
- **Complete Erasure:** Selectively remove categories of records or erase all local app data via **Settings → About Payables → Erase Data**.

---

## Architecture & Tech Stack

### Layered Architecture

```text
UI Layer (SwiftUI Adaptive Views — iPhone TabView, iPad/visionOS SplitView, macOS Sidebar, Swift Charts)
    ↓
Domain & On-Device Services (AiSavingsAdvisorService, PriceIncreaseTrackerService, BiometricAuthManager, NotificationManager)
    ↓
Data, Export & Integrations (SwiftData @Model Entities, BackupManager, CSVExporter, BrandfetchService, PayablesAppIntents)
    ↓
Apple Platform Storage (SwiftData SQLite + Private CloudKit + Apple Keychain + Application Support Cache)
```

### Project Structure

```text
Payables/
├── App/                                # App entry, adaptive multiplatform shell, macOS commands, AppIntents
│   ├── PayablesApp.swift
│   ├── ContentView.swift
│   ├── MacAppCommandCoordinator.swift
│   └── PayablesAppIntents.swift
├── Core/                               # Shared SwiftData models, design system, security, OSLog logging
│   ├── Models/                         # Payable, BillingCycle, Category, PaymentMethod, PayableFilter, DataSeedHelper
│   ├── DesignSystem/                   # AppAppearanceManager, AppIconManager, Color+Hex, LiquidGlassSearchBar, PayableIconView, NativeDesignSystem/
│   ├── Logging/                        # AppLogger (privacy-safe OSLog categories)
│   └── Security/                       # BiometricAuthManager
├── Services/                           # Cross-feature infrastructure & integrations
│   ├── Sync/                           # CloudKitSyncCoordinator, WidgetSyncCoordinator, CalendarSyncManager
│   ├── Notifications/                  # NotificationManager, AiSummaryNotificationService
│   ├── Currency/                       # CurrencyConverter, FreecurrencyApiClient, FreecurrencyModels, FreecurrencyKeyStore
│   ├── Branding/                       # BrandfetchService, BrandfetchModels, BrandfetchKeyStore, CustomIconsStore, BrandGeneratorService
│   └── DataPortability/                # BackupManager, BackupModels, AndroidBackupConverter, CSVExporter
├── Features/                           # Self-contained vertical feature slices
│   ├── Dashboard/                      # DashboardView (+ Sections), UpcomingPaymentCardView, QuickAddCategorySheet
│   ├── Payables/                       # PayablesListView, NativePayableRow, PayablesFilterViews, PayableDetailView, AddEditPayableSheet (+ Helpers, LivePreviewCard)
│   ├── Organization/                   # CategoryManagerView, PaymentMethodManagerView, CustomIconsPickerView, CustomIconPickerCards
│   ├── Insights/                       # InsightsView (+ Sections/), SpendingInsightsCalculator (+ Models, BreakdownAndForecast, HistoryAndRankings)
│   ├── AiAdvisor/                      # AiAdvisorView, AiSavingsAdvisorService
│   ├── PriceTracker/                   # PriceIncreaseTrackerView, PriceIncreaseTrackerService
│   ├── EmailScanner/                   # Models/, Services/ (Apple Intelligence, PreFilter, Deduplicator, Gmail/Outlook/IMAP/OAuth), Views/
│   └── Settings/                       # SettingsView, General/, Integrations/, DataAndInfo/
├── Resources/AppIcons/                 # 12 native Liquid Glass App Icon Composer (.icon) bundles
└── Assets.xcassets, Info.plist, *.entitlements, PrivacyInfo.xcprivacy

PayablesWidget/ & PayablesWidgetShared/         # Home Screen & Lock Screen WidgetKit extension + shared snapshot/card code
PayablesShareExtension/ & PayablesShareShared/  # Receipt/email Share Extension + shared App Group handoff store
PayablesTests/                                  # Domain-mirrored unit test suites (Models, DataPortability, Branding, Insights, Widget, Appearance, Currency, EmailScanner, NotificationsAndCalendar)
PayablesUITests/                                # UI & launch tests
```

### Tech Stack

| Category | Technologies |
| :--- | :--- |
| **Language & UI** | Swift, SwiftUI, `@Observable` (Observation), `Swift Charts` |
| **Apple Platforms** | Universal target — **iOS**, **iPadOS**, **macOS**, and **visionOS** `26.5+` |
| **On-Device AI** | Apple Intelligence `FoundationModels` (`SystemLanguageModel`, `LanguageModelSession`, `@Generable`) + deterministic Swift fallback |
| **Persistence & Sync** | `SwiftData` (`@Model`, `ModelContainer`) + private Apple `CloudKit` |
| **Security & Privacy** | `LocalAuthentication` (Face ID / Touch ID / Optic ID), `Security` Framework (Apple Keychain) |
| **OS Integrations** | `AppIntents` (`AppShortcutsProvider` for Siri & Spotlight), `UserNotifications`, `PhotosUI`, `UniformTypeIdentifiers` |
| **Networking & Parsing** | `URLSession` (`async/await`), `XMLParser` (RSS), `Codable` (`JSONDecoder`/`JSONEncoder`) |
| **Testing** | Unit tests (`PayablesTests`) & UI tests (`PayablesUITests`) |

---

## Getting Started

### Prerequisites
- **Xcode** with **iOS / iPadOS / macOS / visionOS 26.5 SDK** support
- **macOS** (Apple Silicon recommended for testing on-device Apple Intelligence `FoundationModels`)
- An Apple device or simulator running **iOS / iPadOS / macOS / visionOS 26.5+**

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

3. **Configure Signing & Capabilities:**
   - Select the `Payables` target → **Signing & Capabilities**.
   - Choose your **Apple Development Team** and adjust the Bundle Identifier if running on a physical device with iCloud / CloudKit enabled.

4. **Optional Brandfetch API Configuration:**
   - Launch the app and go to **Settings → Brandfetch API** to validate and save your own Brandfetch Brand API key securely in the Keychain.
   - Alternatively, you can supply a build-time key via `BRANDFETCH_API_KEY` in `Payables/Info.plist`.
   - All core tracking, AI Savings Advisor, Price Increase Tracker, and photo icon imports work without configuring any API key.

5. **Build, Run & Test:**
   - Select an iPhone, iPad, Mac, or Apple Vision Pro destination in Xcode and press **`⌘R`** to run.
   - Press **`⌘U`** to run the test suite (`PayablesTests` and `PayablesUITests`).

---

## Contributing

Bug reports, localizations, security audits, and pull requests are welcome:

1. Fork the repository and create a feature branch (`git checkout -b feat/your-feature`).
2. Follow Swift and SwiftUI conventions, keep multiplatform compatibility intact across iOS, iPadOS, macOS, and visionOS, and add unit tests where applicable.
3. Open a Pull Request describing the change and how it preserves Payables' local-first privacy guarantees.

Found a bug or privacy concern? Open an issue with steps to reproduce, OS version, Apple device model, and relevant screenshots or logs.

---

## Support & Contact

- **Android Companion App:** [Payables for Android on GitHub](https://github.com/Jhay-EL/Payables) · [Google Play Store](https://play.google.com/store/apps/details?id=com.app.payables&pcampaignid=web_share)
- **Email:** [jl.temporary@outlook.it](mailto:jl.temporary@outlook.it)
- **Buy Me a Coffee:** [buymeacoffee.com/jhayel](https://buymeacoffee.com/jhayel)

## License

Distributed for **Personal Use Only** (All Rights Reserved). Source code is published for transparency and personal auditing; redistribution or commercial use requires express written permission.

<div align="center">
  <br />
  <sub>Developed by <a href="https://github.com/Jhay-EL">Jhay-EL</a> — If Payables helps you stay on top of your bills, consider leaving a star ⭐!</sub>
</div>
