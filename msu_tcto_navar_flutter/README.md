# MSU-TCTO NavAR Flutter

Flutter mobile app for MSU-TCTO campus wayfinding and navigation.

The Figma-inspired interface starts with guest access and a getting-started
screen. The campus gallery has photo cards, short descriptions, building and
office views, search, and zone/category filters. Destination details connect
to the map and live GPS walking routes. Navigation offers map or camera view,
with a dark direction HUD and a destination arrival sheet. Supported phones
render floating route chevrons and a destination pin through ARCore/ARKit. See
[Campus AR](plugins/campus_ar/README.md) for calibration and accuracy limits.

Tap a gallery destination to see its details, then tap **Start Navigation**
to open guidance right away. The app starts AR on supported phones and uses
Map view otherwise. It uses your GPS to join the nearest mapped walkway, even
midway along it, and follows it in the direction of the selected destination.
Tap **Route options** to switch between
the mapped Main Gate → Registrar branches.
AR mode places wide red chevrons at waist height along the selected walkway,
including nearby segments around a turn. Amber marks an upcoming turn and a
large red pin appears near the entrance. Tap the mini-map to open the full
Map, or Information to check the destination's floor and office notes.
Hold the phone upright and look along the walkway. AR aligns automatically
as GPS and tracking become available; a text prompt helps you find arrows
outside the camera view. Use **Realign AR** if the placement drifts. While
away from mapped paths, use the mini-map to find the highlighted walkway.
Camera mode always uses that destination bearing. The mini-map shows the
walking route when available.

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

### Add Home from the combined campus KML

The campus portion of the combined KML is already in the campus API. To add
its separate Home path to your local build, run from the Flutter directory:

```powershell
python .\tools\import_ar_test_route.py --home 'C:\path\to\MSU TCTO campus routes_destinations.kml'
flutter build apk --release --dart-define-from-file=.navar-test/home.json
```

Open **Get started → Home → Start Navigation** while near the Home path. The
app joins the sketch from your GPS and guides you to the Home end pin. This
path works offline; the KML does not connect it to campus. The generated
configuration and personalized APK contain the Home coordinates; share only
a campus build if you want to distribute the app.

### Walk a private AR test route

Export one walking path and one destination pin as KML. From the Flutter
directory, run:

```powershell
python .\tools\import_ar_test_route.py 'C:\path\to\your-test-route.kml'
flutter build apk --release --dart-define-from-file=.navar-test/route.json
```

Tap **Get started → AR Test Destination → Start Navigation**. It is pinned at
the top of the gallery alongside the campus destinations. The test route uses real phone
GPS with the drawn path, turns, and arrival marker. Its 2D map shows the path
and GPS position without downloading base-map tiles.
Both the generated route file and any APK built from it contain the private
coordinates. Build without that flag for campus-only distribution. GPS and
compass accuracy still affect AR, especially on short routes.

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
