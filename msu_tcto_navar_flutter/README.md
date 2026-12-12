# MSU-TCTO NavAR Flutter

Flutter mobile app for MSU-TCTO campus wayfinding and navigation.

The Figma-inspired interface starts with guest access and a getting-started
screen. The campus gallery has photo cards, short descriptions, building and
office views, search, and zone/category filters. Destination details connect
to the map and live GPS walking routes. Navigation offers map or camera view,
with a dark direction HUD and a destination arrival sheet. Supported phones
render floating route chevrons and a destination pin through ARCore/ARKit. See
[Campus AR](plugins/campus_ar/README.md) for calibration and accuracy limits.

Camera and AR guidance use accuracy-weighted Kalman filtering for GPS and
rear-camera heading. Camera mode shows an on-screen direction cue. AR mode
shows up to four upright gold 3D chevrons hovering along the active walkway,
short of the next turn. While AR is scanning or the trail is out of sight, an
on-screen preview of the chevrons points toward the next waypoint when GPS
and heading are reliable. Use the mini-map or Map view when they aren't.

Four destinations currently use labelled campus overview images.
Photo credits are recorded in [SOURCES.md](assets/gallery/SOURCES.md).

## Structure

```text
lib/
  app/          App shell and routing entry points
  core/         Shared configuration and theme
  models/       Data transfer and domain models
  screens/      Feature screens
  services/     API and platform services
  widgets/      Shared UI components
```

Android, iOS and web runners are included. GPS permission is requested for
navigation; the campus center is used only for the initial camera position.
All builds use the [Vercel backend](https://msu-tcto-navar-backend.vercel.app/api/v1/pois)
by default. Run `flutter run` or `flutter build apk --release` without a URL
override to use it. Rebuild and reinstall any existing APK to pick up the new URL.

For local backend development, override the URL at build or run time with
`--dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1` on an Android emulator,
or `--dart-define=API_BASE_URL=http://localhost:8000/api/v1` on web.

The placeholder campus overlay is disabled. Replace `assets/msu_map.png` with
a calibrated north-up raster before enabling `ENABLE_CAMPUS_OVERLAY=true`.
See [implementation notes](../IMPLEMENTATION_NOTES.md) for the required bounds.

Use a Flutter SDK compatible with `pubspec.lock` (Flutter 3.41 or newer).
From this folder:

```powershell
flutter pub get
flutter analyze
flutter test
flutter run
```

### Test a local backend on an Android phone

Use an Android SDK with Platforms 34 and 36 installed. The local compass plugin
compiles against API 34 and the AR plugin compiles against API 36. If you have
multiple SDK installations, point `android/local.properties` at the one with
both platforms using `sdk.dir`.

Start the [backend](../msu_tcto_navar_backend/README.md) on port 8000 and open
`http://localhost:8000/` on your computer to confirm that it reports online.
Enable USB debugging on the phone, connect it by USB, and accept its debugging
prompt. Run these commands from the Flutter folder:

```powershell
adb devices
adb reverse tcp:8000 tcp:8000
flutter run --debug --dart-define=API_BASE_URL=http://localhost:8000/api/v1
```

The USB port forwarding lets the phone reach the backend through its own
`localhost`. Run `adb reverse tcp:8000 tcp:8000` again if the forwarding is lost
after reconnecting.

### Connect to a local backend over Wi-Fi

Connect the phone and PC to the same Wi-Fi network. From the backend folder,
start the read-only API on the PC's Wi-Fi address:

```powershell
.\.venv\Scripts\python.exe -m uvicorn main:create_lan_app --factory --host 192.168.0.164 --port 8000
```

Open `http://192.168.0.164:8000/` in the phone's browser to confirm that the phone
can reach the server. The Windows firewall rule should allow TCP port 8000
from your local Wi-Fi subnet. The backend's admin endpoints are available
through the regular localhost server.

From the Flutter folder, build the APK with the same address:

```powershell
flutter build apk --release --dart-define=API_BASE_URL=http://192.168.0.164:8000/api/v1
```

If the PC's Wi-Fi address changes, update the backend bind address, the Windows
firewall rule, and the Android cleartext host in
[`network_security_config.xml`](android/app/src/main/res/xml/network_security_config.xml),
then rebuild with the new `API_BASE_URL`.

### Walk a test route

On campus, open a destination and start a route with a corner. In Map view,
check that the marker follows your walk and that an intentional detour offers
recalculation. On an ARCore-capable phone with Google Play Services for AR,
grant camera and precise location access and scan the ground. Compare the
arrow with the path through the corner, check guidance after a detour, and
confirm the pin and arrival state at the destination.
