# TTB OpsDesk

TTB OpsDesk is an Android-first Flutter application for T & T Brothers. The
app uses a backend for authentication, employee registration, GPS attendance,
leave, expenses, inventory, notifications, and tentative sheets. Admin access
and device approvals are role-controlled. Password recovery still needs a
configured backend workflow.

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
Employees can register from Login and await administrator approval. After
sign-in, the app requests foreground location permission; attendance captures
GPS only when the user checks in or out.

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
the build number after `+` in `pubspec.yaml`. Debug builds use the machine's
local Android debug key. Release builds never fall back to debug signing: they
are unsigned unless `android/key.properties` and the referenced production
keystore are configured.

Create `android/key.properties` locally (it is Git-ignored) with the production
keystore values:

```properties
storePassword=<keystore-password>
keyPassword=<key-password>
keyAlias=<key-alias>
storeFile=app/<keystore-file>.jks
```

Keep the keystore and passwords private and backed up securely. Without a
valid keystore and properties file, a release build is only an unsigned build
check and must not be distributed.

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
first successful login creates and activates a platform-specific P-256 device
key in Android Keystore or iOS Secure Enclave. Legacy CEO device records are
migrated once when no valid P-256 device key has previously been registered.
Remove the bootstrap values and `CEO_BOOTSTRAP_KEY` from `.env` after setup.
From the CEO dashboard, use **Create Operations Account** to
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

For iOS, run on macOS with Xcode and provide an HTTPS API endpoint:

```shell
flutter run -d <ios-device-id> --dart-define=API_BASE_URL=https://your-api-host
```

Use HTTPS for any deployed or non-local environment. Cloudinary uploads remain
server-side; Flutter must never contain Cloudinary API credentials.

Android and iOS login prove possession of a P-256 device key using a one-use,
two-minute server challenge. Android keys stay in Android Keystore; iOS keys are
created and retained in Secure Enclave and fail closed when it is unavailable.
Both platforms use the same DER SPKI public-key and DER ECDSA signature format.
Device approval and replacement continue to be enforced by the backend. iOS
build and Secure Enclave device validation require macOS with Xcode and a
Secure Enclave-capable iPhone; this Windows workspace cannot build or run them.

Attendance sessions and oversight/corrections, profile edits, leave requests
and approvals, expense submission and review, notifications, inventory
operations, tentative-sheet PDFs, and daily work reports are connected to the
backend. Daily reports support attachments, expense links, reviewer routing,
withdrawal/resubmission, decisions, correction requests, and CEO overrides
with report history and audit entries. Full-day leave counts consecutive
calendar days (maximum five), including weekends and holidays. These workflows
still need end-to-end testing against a deployed staging backend and real
Android devices. The debug APK is not a production release: configure a public
HTTPS API endpoint, production signing, and complete role-based staging tests
before distributing it to clients.

The employee dashboard summary is connected to the authenticated API; verify
its calculations and data against a dedicated staging database before release.
Email-based password recovery still needs an email provider and verified reset
flow.
