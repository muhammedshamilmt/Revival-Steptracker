# ⚡ RevivalStep Tracker (@revivalSteps)

A hyper-crafted, neo-dark fitness, prayer-walk, routine, and event-tracking Flutter application. RevivalStep combines pure-black AMOLED visuals, fluid haptic feedback, 3D Google Maps navigation & route coverage tracking, in-walk note pinning, community event bookings, and gamified streak progression into a unified mobile experience.

---

## 📱 Visual Showcase & Key Highlights

- **Cinematic Video Onboarding**: High-definition looping video background (`onboarding.mp4`) with smooth multi-stop gradient overlays and typewriter brand reveal (`@revivalSteps`).
- **3D Google Maps Tracking & Coverage**: Real-time Kalman-filtered GPS tracking with native Google Maps 3D extruded buildings (`60°` tilt), Auto-Follow toggle, off-route detection & rerouting, solid `#FF0050` paths, and optional free-run road snapping.
- **Destination Search & Accurate Walking Distances**: Full-rounded borderless destination picker powered by Google Places API (New), Routes API v2 (`computeRoutes` & `computeRouteMatrix`), Geocoding API, and OpenStreetMap Nominatim/Overpass fallbacks.
- **In-Walk Prayer Notes & Community/Private Visibility**: Pin timestamped GPS notes directly onto the map during walks and toggle between `Community` (shared) and `Private` (hidden from community coverage maps).
- **Run Complete Celebration & 3D Covered Map View**: Party-popper confetti celebration, borderless pure-black 3-column metrics card, real Google Maps covered-area preview card, and a full-screen 3D auto-aligned coverage map modal (`kEnableDemoCoveragePathFallback` for stationary/simulator previews, dynamic GPS routes on real walks).
- **Event Covered Area Maps & Routine Timeline**: Interactive 31-day timeline ruler with magnetic month snapping, 3-step modal registration, scalloped QR/barcode digital tickets, and tappable Event Detail location cards opening the event's 3D covered area map.
- **Analytics, Step Counting & Streaks Dashboard**: Dual-mode Dashboard with radial ray gauge animations, 2x2 metric grids, weekly activity heatmaps, native step-counter integration, and prayer-walk history.

---

## 🏗️ Architecture & Directory Layout

```
revivalstep-tracker/
├── assets/
│   ├── fonts/                              # Fredoka, Quicksand, & Nunito font families
│   ├── images/                             # Social vectors, patterns & icons
│   │   ├── cards/                          # Event artwork cards
│   │   └── emoji/                          # Reaction & milestone badges
│   └── videos/
│       └── onboarding.mp4                  # Cinematic onboarding video
├── lib/
│   ├── main.dart                           # App entrypoint, dotenv loading & dark theme setup
│   ├── models/
│   │   └── onboarding_item.dart            # Data models for onboarding & walkthroughs
│   ├── features/
│   │   └── prayer_walk/                    # Prayer-walk repository, local DB, provider & screens
│   ├── run/
│   │   ├── location_service.dart           # High-accuracy Geolocator stream wrapper
│   │   ├── nav_map_icons.dart              # Destination dot/pin & gold walk-note map sprites
│   │   ├── route_progress_tracker.dart     # Split route progress, road connector & off-route detection
│   │   ├── run_controller.dart             # Kalman-filtered GPS tracking, pace & moving timer
│   │   ├── run_map_controller.dart         # GoogleMapController, 3D tilt, polylines & walk note pins
│   │   ├── run_models.dart                 # TrackPoint, TrackingConfig, WalkNote, WalkVisibility, SavedWalkRecord
│   │   └── run_storage.dart                # Crash-safe NDJSON track & completed_walks.jsonl persistence
│   ├── services/
│   │   ├── google_maps_config.dart         # Runtime .env resolution for Google Maps SDK & APIs
│   │   └── route_navigation_service.dart   # Routes v2, Route Matrix, Places, Geocoding, Roads & OSM fallbacks
│   ├── steps/
│   │   ├── android_step_source.dart        # Android native hardware step sensor adapter
│   │   ├── ios_step_source.dart            # iOS CoreMotion CMPedometer step adapter
│   │   ├── step_controller.dart            # Cross-platform step tracking & calibration state
│   │   └── step_models.dart                # Step metrics and source abstractions
│   ├── screens/
│   │   ├── activity_tracker_screen.dart    # Main HUD activity tracker screen
│   │   ├── dashboard_screen.dart           # Detailed Overview & Streak analytics
│   │   ├── event_detail_screen.dart        # Event details, hosts, attendees & tappable coverage map
│   │   ├── event_registration_sheet.dart   # 3-step modal registration workflow
│   │   ├── event_routine_screen.dart       # Interactive daily routine cards & ruler scrubber
│   │   ├── events_view.dart                # Embedded events controller view
│   │   ├── invite_modal_sheet.dart         # Viral referral & invite friends sheet
│   │   ├── login_screen.dart               # Red-to-black gradient social auth screen
│   │   ├── onboarding_screen.dart          # 6s cinematic video onboarding
│   │   ├── profile_view.dart               # 95% modal profile, settings, vibe & feedback
│   │   ├── run_complete_screen.dart        # Celebration stats, confetti & covered-map preview card
│   │   ├── running_start_screen.dart       # Full-screen 3D Google Maps runner, notes & visibility toggle
│   │   ├── ticket_screen.dart              # Digital event ticket with barcode/QR & export
│   │   ├── user_onboarding_flow_screen.dart# 3-step user setup (Vibe, Age, Referral)
│   │   └── walk_view.dart                  # Standalone walk tracking view
│   ├── theme/
│   │   ├── app_colors.dart                 # Pure black (#000000), surfaces & brand red (#FF0050)
│   │   ├── app_theme.dart                  # Material dark theme configuration
│   │   ├── app_typography.dart             # Fredoka, Quicksand & Nunito text styles
│   │   ├── huge_icons.dart                 # Custom SVG & vector icon bindings
│   │   └── theme.dart                      # Barrel export for theme utilities
│   └── widgets/
│       ├── bold_rounded_icons.dart         # Custom tactile iconography & button styles
│       ├── coverage_map_modal.dart         # Preview card & full-screen 3D auto-aligned coverage map
│       ├── flame_sparks_background.dart    # Animated celebration particle backdrop
│       ├── route_destination_sheet.dart    # Pure-black borderless destination search & walking ETA sheet
│       ├── walk_note_sheet.dart            # GPS note-pinning bottom sheet with reflection chips
│       └── onboarding/
│           └── activity_stats_overlay.dart # Floating stat pills & overlay widgets
├── test/
│   ├── prayer_walk_tracking_test.dart      # Step baseline & pause/resume tracking tests
│   ├── route_progress_tracker_test.dart    # Route progress snapping & remaining distance tests
│   ├── run_tracker_test.dart               # Tracking, distance matrix, coverage map & event map tests
│   ├── step_tracking_test.dart             # Step controller & calibration unit tests
│   └── widget_test.dart                    # Full end-to-end onboarding, event, ticket & dashboard tests
├── .env.example                            # Template for Google Maps Platform keys
└── pubspec.yaml                            # Dependencies, assets & font manifests
```

---

## 🚀 Screen-by-Screen Breakdown

### 1. Cinematic Onboarding & Authentication
* **Files**: `lib/screens/onboarding_screen.dart`, `lib/screens/login_screen.dart`, `lib/screens/user_onboarding_flow_screen.dart`
* **Onboarding**: Plays `assets/videos/onboarding.mp4` with a multi-stop dark gradient veil. Reveals `@revivalSteps` before transitioning cleanly to Login.
* **Authentication**: Vertical `#FF0050` to `#000000` gradient with Google and Apple sign-in actions.
* **Profile Setup**: 3-step onboarding sequence (Vibe Name, Age, Referral Source).

### 2. Main Activity Tracker (HUD)
* **File**: `lib/screens/activity_tracker_screen.dart`
* **Visibility Control**: Audience filter (`Everyone`, `Friends only`, `Just me (Private)`).
* **Live Activity Card**: Displays distance (`km`), current pace (`min/km`), moving time, and calories burned.
* **Bottom Control Dock**: Calendar icon opens **Events & Routine**, center `+` launches the **3D Google Maps Run Screen**, Analytics opens **Dashboard**, and tapping the user pill opens **Profile**.

### 3. Live 3D Walking/Running Engine & Google Maps Integration
* **Files**: `lib/screens/running_start_screen.dart`, `lib/run/run_controller.dart`, `lib/run/run_map_controller.dart`, `lib/services/route_navigation_service.dart`
* **3D Native Google Maps**: Renders extruded 3D buildings (`tilt: 60°`), clean light native map labels/roads, solid brand-red (`#FF0050`) paths without blur/spread, and an explicit **Auto-Follow** toggle button.
* **Kalman Filter & Route Intelligence**: Smooths GPS jitter with `GpsKalmanFilter`, splits planned routes into traveled grey and upcoming brand-red segments, bridges off-road gaps with a dashed connector, and automatically reroutes via Google Routes API v2 when off-route.
* **Borderless Destination Search**: `RouteDestinationSheet` searches Google Places API (New) (with Geocoding and Nominatim/Overpass fallbacks) and batches accurate road walking distances via `computeRouteMatrix`.
* **In-Walk Notes & Privacy Control**: Tap the floating note button to pin GPS notes via `WalkNoteSheet`, and switch between borderless `Community` and `Private` pills at the top bar (persisted in `SharedPreferences` and enforced by `filterWalksForCommunity`).

### 4. Run Complete Celebration & 3D Coverage Map
* **Files**: `lib/screens/run_complete_screen.dart`, `lib/widgets/coverage_map_modal.dart`
* **Run Complete**: Slide-in celebration with party-popper confetti, 3-column summary metrics (`Calories`, `Steps`, `Moving`) inside a pure-black borderless card, followed directly by `CoverageMapPreviewCard`.
* **3D Auto-Aligned Detail Coverage Map**: Tapping the covered map preview opens `CoverageMapModal` in 3D tilted perspective auto-aligned along the route bearing, complete with a floating **Auto-Align 3D** button, pinned-note camera focusing, and live `Community`/`Private` toggling. Real walks with `>= 2` GPS fixes always render dynamically; stationary/simulator sessions fall back to a local demo loop (`kEnableDemoCoveragePathFallback`).

### 5. Event & Routine Deck, Event Coverage Maps & Ticketing
* **Files**: `lib/screens/event_routine_screen.dart`, `lib/screens/event_detail_screen.dart`, `lib/screens/ticket_screen.dart`, `lib/screens/event_registration_sheet.dart`
* **Routine Deck & Ruler**: Horizontal magnetic month picker, tilted event cards (`Sunrise Harbor 10K`, `Panampilly Morning Stride`, `Greenway Park Step Marathon`, etc.), and 31-day minor-tick timeline ruler.
* **Event Covered Area Map**: Tapping anywhere on the Location card in `EventDetailScreen` (thumbnail, address, `"Get Direction"`, or globe button) opens `CoverageMapModal` showing the event's covered area paths, nearby saved **community** walks (never private walks), and route checkpoints.
* **Tickets & 3-Step Registration**: Scalloped boarding pass with QR/barcode toggle, image export, and 3-step registration sheet.

### 6. Analytics & Streak Dashboard
* **File**: `lib/screens/dashboard_screen.dart`
* **Overview Tab**: Step counter, distance, active time, sleep cards, weekly heatmap, and 2x2 KPI metrics grid.
* **Streak Tab**: Date scrubber, animated radial ray gauge, milestone badges, and daily routines.

---

## 🎨 Design Tokens & Aesthetics

| Token | Value / Spec | Purpose |
| :--- | :--- | :--- |
| **Primary Accent** | `#FF0050` (Brand Crimson) | Route paths, active pills, primary buttons |
| **Primary Light** | `#FF3373` | Distance badges, accent links, glow highlights |
| **Background Dark** | `#000000` (`AppColors.background`) | Pure black AMOLED base & borderless cards |
| **Surface / Subtle Fill** | `#121215` / `#141418` / `#1E1F24` | Pill inputs, note cards & modal containers |
| **Signature Gradient** | `[#FF0050, #8A002B, #2D000E, #000000]` | Auth screens & HUD backdrop |
| **Typography** | `Fredoka`, `Quicksand`, `Nunito` | Rounded, high-readability UI type scale |

---

## 🛠️ Tech Stack & Dependencies

| Package | Version | Usage |
| :--- | :--- | :--- |
| [`flutter`](https://flutter.dev) | SDK `^3.12.2` | Cross-platform UI framework |
| [`google_maps_flutter`](https://pub.dev/packages/google_maps_flutter) | `^2.10.0` | Native 3D Google Maps SDK (Android & iOS) |
| [`geolocator`](https://pub.dev/packages/geolocator) | `^14.1.2` | Live high-accuracy GPS stream & geodesic math |
| [`http`](https://pub.dev/packages/http) | `^1.2.0` | Routes API v2, Places (New), Geocoding, Roads & OSM calls |
| [`flutter_dotenv`](https://pub.dev/packages/flutter_dotenv) | `^6.0.2` | Runtime loading of `.env` Google Maps keys |
| [`shared_preferences`](https://pub.dev/packages/shared_preferences) | `^2.5.2` | Persisting walk visibility preferences & state |
| [`sqflite`](https://pub.dev/packages/sqflite) / [`path_provider`](https://pub.dev/packages/path_provider) | `^2.4.1` / `^2.1.5` | Local SQLite DB & NDJSON archive files (`completed_walks.jsonl`) |
| [`supabase_flutter`](https://pub.dev/packages/supabase_flutter) | `^2.8.4` | Cloud backend & session integration |
| [`accurate_step_counter`](https://pub.dev/packages/accurate_step_counter) / [`cm_pedometer`](https://pub.dev/packages/cm_pedometer) | `^4.0.0` / `^1.2.0` | Hardware step & CoreMotion pedometer integration |
| [`video_player`](https://pub.dev/packages/video_player) | `^2.14.1` | Background video playback for onboarding |
| [`google_fonts`](https://pub.dev/packages/google_fonts) / [`flutter_svg`](https://pub.dev/packages/flutter_svg) / [`hugeicons`](https://pub.dev/packages/hugeicons) | `^8.2.1` / `^2.4.0` / `^4.4.0` | Typography and vector iconography |

---

## ⚙️ Configuration & Environment Setup

Copy `.env.example` to `.env` in the project root (`.env` is gitignored):

```bash
cp .env.example .env
```

Fill in your Google Maps Platform key(s) in `.env`:

```env
# Enable in Google Cloud Console:
# Maps SDK for Android, Maps SDK for iOS, Routes API (v2),
# Places API (New), Geocoding API, Roads API (optional)

GOOGLE_MAPS_API_KEY=your_google_maps_api_key_here

# Optional platform-restricted overrides
GOOGLE_MAPS_ANDROID_API_KEY=
GOOGLE_MAPS_IOS_API_KEY=
GOOGLE_MAPS_ROUTES_API_KEY=
```

* **Android**: `android/app/build.gradle.kts` reads `.env` and injects `GOOGLE_MAPS_API_KEY` into `manifestPlaceholders`.
* **iOS**: `ios/Runner/AppDelegate.swift` and CocoaPods (`GoogleMaps`) load the iOS API key cleanly from `.env` / `GoogleMaps.xcconfig`.
* **Development Fallbacks**: When API keys are omitted or billing is disabled during development, place search and reverse geocoding fall back gracefully to OpenStreetMap Nominatim/Overpass and direct geodesic route computation.

---

## 🚦 Getting Started

### Prerequisites
- **Flutter SDK**: `>=3.12.2` (Dart 3.x)
- **Xcode & CocoaPods** (for iOS builds on macOS)
- **Android Studio / Android SDK** (for Android builds)

### Installation & Run

1. **Install Flutter packages**:
   ```bash
   flutter pub get
   ```

2. **Install iOS Pods** (macOS / iOS target):
   ```bash
   cd ios && pod install && cd ..
   ```

3. **Verify static analysis**:
   ```bash
   flutter analyze
   ```

4. **Launch the app**:
   ```bash
   flutter run
   ```

---

## 🧪 Testing & Verification

Run the automated test suite across all 5 test files (`prayer_walk_tracking_test.dart`, `route_progress_tracker_test.dart`, `run_tracker_test.dart`, `step_tracking_test.dart`, `widget_test.dart`):

```bash
flutter test
```

*Status*: **`flutter analyze` reports 0 issues and `flutter test` passes all test cases.**

---

## 📄 License

This project is licensed under private proprietary terms for Herald Group / RevivalStep Tracker. All rights reserved.
