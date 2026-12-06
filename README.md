# TTB OpsDesk

TTB OpsDesk is an Android-first Flutter application for T & T Brothers. The
current phase includes the animated splash screen and employee sign-in,
registration, password-recovery UI, and a GPS-gated employee dashboard with
activity-summary views and four-tab navigation.
Production authentication and registration remain unavailable until a backend
is configured.

## Requirements

- Flutter stable SDK and Dart
- Android Studio with the Android SDK for Android builds and emulators

## Run

```shell
flutter pub get
flutter run
```
On a fresh launch, the splash screen displays for at least four seconds before
opening Login. Password recovery is available from the Login screen.
Employee registration is also available from Login; submissions clearly report
that registration is not configured until a real backend service is added.
After an employee session opens the dashboard, the app requests foreground
location permission and captures a current GPS fix. Attendance, daily report,
and expense summaries remain unavailable until their data services are
connected; the dashboard does not display sample transactions or attendance
records.

## Offline place labels

The dashboard looks up nearby named POIs and localities from a locally bundled
dataset derived from the Geofabrik Pakistan OpenStreetMap extract
(`pakistan-261130.osm.pbf`, 158,400,002 bytes / 151.06 MiB). The filtered,
compressed app dataset is `assets/data/pakistan_places.json.gz`; mapped-feature
coverage varies and is not guaranteed to include every venue. This snapshot
contains 124,949 named POI/locality records; the compressed asset is 2,278,284
bytes (about 2.17 MiB). Queries run on the device and do not send GPS
coordinates to a geocoding service.

The lookup prefers a mapped POI within 500 m, then a mapped area within 5 km.
City labels are selected from nearby mapped address data, with a mapped city
feature as fallback. Only OpenStreetMap `place=city` records are treated as
cities; towns and municipalities remain localities. It never creates a place
name when the dataset has no match. The data source is OpenStreetMap, licensed
under ODbL; attribution is available from the dashboard's location information
button, and the derived dataset must comply with ODbL attribution and
share-alike requirements.

To regenerate the asset from a current Geofabrik Pakistan PBF extract:

```shell
python -m pip install osmium
python tools/generate_offline_poi.py <pakistan.osm.pbf> assets/data/pakistan_places.json.gz
```

To build a debug APK:

```shell
flutter build apk --debug --target-platform android-arm,android-arm64,android-x64
```

Install `build/app/outputs/flutter-apk/app-debug.apk` on the phone. The command
above includes common ARM phone architectures and x86_64 emulators. For an
update, keep the Android application ID and signing key the same, and increase
the build number after `+` in `pubspec.yaml`. This project currently uses the
local Android debug key for APK signing; keep that key on the build machine to
allow updates to APKs signed with it.

## Validate

```shell
flutter analyze
flutter test
```

## Structure

```text
lib/
  app.dart
  main.dart
  core/
    constants/
    routes/
    theme/
    widgets/
  features/
    auth/
      models/
      screens/
      services/
      widgets/
    splash/screens/
assets/
  images/ttb-logo.png
```

Android application ID: `com.ttb.opsdesk`.

## Backend and real accounts

The app now uses the API for authentication and employee registration in debug
and release builds; there are no built-in demo credentials. The backend is in
`backend/`. Copy `backend/.env.example` to `backend/.env`, then set the MongoDB
Atlas URI, strong random JWT secrets, Cloudinary credentials, and a one-time
`CEO_BOOTSTRAP_KEY`. Keep `.env` private; it is ignored by Git. Never paste
database or Cloudinary secrets into chat or commit them.
If Node reports `querySrv ECONNREFUSED` for an Atlas `mongodb+srv` URI, set
`MONGODB_DNS_SERVERS=1.1.1.1` in `.env` (or use a DNS resolver allowed by your
network) and restart the backend.

Start the backend from a terminal:

```shell
cd backend
npm install
npm run dev
```

In another terminal, enter your initial CEO account details in `backend/.env`
using the `BOOTSTRAP_CEO_*` values and run:

```shell
cd backend
npm run bootstrap:ceo
```

The CEO signs in with the email and password configured during bootstrap; the
first successful sign-in automatically activates that device. Remove the
bootstrap values and `CEO_BOOTSTRAP_KEY` from `.env` after setup. From the CEO
dashboard, use **Create Operations Account** to
create GM Admin, Tentative Sheet Admin, and Store Keeper accounts. Employees
register themselves from the app and require approval. From **All User
Accounts**, the CEO can update account contact details, role, access status, or
password. Each change requires an audit reason and revokes that account's
sessions, so the user must sign in again. Non-CEO users' first devices must be
approved from **Device Approval Requests** before they can access protected
features.

For the Android emulator, the API defaults to `http://10.0.2.2:5000`. For a
physical Android device, use your computer's LAN IP and run:

```shell
flutter run -d <device-id> --dart-define=API_BASE_URL=http://<computer-lan-ip>:5000
```

Use HTTPS for any deployed or non-local environment. Cloudinary uploads remain
server-side; Flutter must never contain Cloudinary API credentials.

Authentication, employee registration/approval, device approval, and the
backend APIs are connected. Some operational screens still use preview or
unconfigured services and are not yet fully integrated with the backend; do
not treat those screens as production-ready. iOS and production deployment
also require platform-specific configuration and testing.
