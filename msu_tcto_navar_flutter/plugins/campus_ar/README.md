# Campus AR

Local Flutter platform-view plugin. Android uses ARCore plus an OpenGL ES camera
background and supplied glTF triangle meshes. iOS uses ARKit world tracking,
SceneKit geometry and `gravityAndHeading` alignment. No third-party cloud API key
is required.

The first usable GPS fix near the active route and a tracked camera pose
establish a local GPS-to-world origin. A detected ground plane sets the
height when available; after two seconds the app can estimate it from the
height of an upright phone. East/north offsets use Earth radius
6,371,000 m and longitude scaled by cos(latitude). The wide red chevrons
stay fixed 0.95 m above that level, with amber markers at turns. The destination pin
appears within 20 m, sits 1.1 m above the target's GPS coordinate, turns once every 16 seconds,
and pulses gold on arrival. These heights are relative to a local plane, not
surveyed building elevations.

Android estimates true rear-camera heading from a magnetic rotation vector
and geomagnetic declination. The camera's world yaw registers geographic north
with the AR frame until the visitor taps Realign. Flutter provides a
Kalman-filtered rear-camera heading when reliable; iOS uses north-aligned
ARKit for world registration and the filtered heading for relative guidance.
The plugin reports tracking and projected pin position to Flutter at up to 10 Hz.

Flutter projects the user's live fix onto the nearest remaining leg of the
selected walkway. Cue positions are fixed along that leg and upcoming turns,
about 2 m apart. If anchored arrows are outside the camera view, a text prompt
helps the user turn toward them. When location accuracy or AR tracking is poor,
follow the mini-map or Map view. Arrival at a campus entrance within 5 m
changes the destination pin to a pulsing gold highlight. Realigning rebuilds
the local GPS-to-world origin. The app can recalculate from a different nearby
walkway if the user leaves the current route.

This is GPS/compass registration over local visual AR tracking. It is not a
surveyed, VPS-localized or rooftop anchor. GPS error, compass interference,
terrain changes and inaccuracies in the campus walkway graph affect placement.
No building mesh or real-world depth occlusion is available. Validate outdoors
on campus before relying on placement around walls, stairs or other obstacles.

Run a full Flutter restart on an ARCore-capable Android phone (API 24+) with
Google Play Services for AR, or an ARKit-capable iPhone. Allow camera and
precise location, hold the phone upright, and look along the path. Use
Realign AR if the visual/GPS origin drifts. The browser retains camera preview
and map navigation and explicitly reports that native AR is unavailable.

Android build: `flutter build apk --debug`.
For a physical Android phone, follow the [USB setup and campus test steps](../../README.md#test-on-an-android-phone).
Use an HTTPS backend URL for release builds.
iOS build on macOS: `flutter pub get`, `cd ios`, `pod install`, then
`flutter build ios --no-codesign` from the app folder. Camera permission macros
are enabled in the supplied Podfile. Physical-device plane detection, compass
alignment, lifecycle recovery and route corner behavior require field testing.

Use `flutter analyze` and `flutter test` from the app folder for Dart checks.
On a device, join a walkway mid-route, turn the camera away and back, and
check that the same arrows remain in place and point to the chosen destination.
