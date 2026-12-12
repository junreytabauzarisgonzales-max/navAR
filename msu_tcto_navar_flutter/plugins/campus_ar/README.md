# Campus AR

Local Flutter platform-view plugin. Android uses ARCore plus an OpenGL ES camera
background and supplied glTF triangle meshes. iOS uses ARKit world tracking,
SceneKit geometry and `gravityAndHeading` alignment. No third-party cloud API key
is required.

The first accurately located camera position and a detected horizontal ground
plane establish a local GPS-to-world origin. East/north offsets use Earth radius
6,371,000 m and longitude scaled by cos(latitude). The upright gold chevrons
gently bob with their centers 0.95 m above this plane. The destination pin
begins 1.75 m above the target's GPS coordinate, turns once every 16 seconds,
and pulses gold on arrival. These heights are relative to a local plane, not
surveyed building elevations.

Android estimates true rear-camera heading from a magnetic rotation vector
and geomagnetic declination. The camera's world yaw registers geographic north
with the AR frame and smooths that alignment over time. Flutter provides a
Kalman-filtered rear-camera heading when reliable; iOS uses north-aligned
ARKit for world registration and the filtered heading for relative guidance.
The plugin reports tracking and projected pin position to Flutter at up to 10 Hz.

Flutter projects the user onto the active walkway and places up to four
chevrons 2 m apart, starting about 2.5 m ahead and stopping before the turn.
The application advances nodes within 3 m with GPS accuracy within 10 m. If
the world-space trail is unavailable or out of view, Flutter displays the
same chevron design as an on-screen direction cue using reliable GPS and
heading. The same camera preview remains active.
When those readings are unreliable, follow the mini-map or Map view.
Arrival within 5 m changes the destination pin to a pulsing gold highlight.
Recalibration clears old ground geometry.
The AR screen triggers rerouting beyond 8 m from the remaining route line, with
one in-flight request and a 10-second cooldown.

This is GPS/compass registration over local visual AR tracking. It is not a
surveyed, VPS-localized or rooftop anchor. GPS error, compass interference,
terrain changes and inaccuracies in the campus walkway graph affect placement.
No building mesh or real-world depth occlusion is available. Validate outdoors
on campus before relying on placement around walls, stairs or other obstacles.

Run a full Flutter restart on an ARCore-capable Android phone (API 24+) with
Google Play Services for AR, or an ARKit-capable iPhone. Allow camera and
precise location, hold the phone upright, and slowly scan the ground. Use
Recalibrate if the visual/GPS origin drifts. The browser retains camera preview
and map navigation and explicitly reports that native AR is unavailable.

Android build: `flutter build apk --debug`.
For a physical Android phone, follow the [USB setup and campus test steps](../../README.md#test-on-an-android-phone).
Use an HTTPS backend URL for release builds.
iOS build on macOS: `flutter pub get`, `cd ios`, `pod install`, then
`flutter build ios --no-codesign` from the app folder. Camera permission macros
are enabled in the supplied Podfile. Physical-device plane detection, compass
alignment, lifecycle recovery and route corner behavior require field testing.

Use `flutter analyze` and `flutter test` from the app folder for Dart checks.
Verify the trail's placement and transition to the on-screen cue on a device.
