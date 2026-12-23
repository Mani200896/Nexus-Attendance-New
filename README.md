# Nexus Attendance

Flutter Android app source for Nexus Attendance. The Flutter application code (`lib/main.dart`) and dependency manifest (`pubspec.yaml`) are stored directly in the repository. The custom Android manifest and Kotlin bridge are in `android_overlay/`.

## GitHub Actions build

The workflow at `.github/workflows/build.yml` runs on pushes to `main`/`master` and can also be started manually from **Actions → Build Release APK → Run workflow**.

It creates Flutter's standard Android/Gradle scaffolding during CI, overlays the tracked Android manifest and Kotlin files, sets `compileSdk = 35` and `minSdk = 29`, then builds the release APK. This avoids storing a ZIP source archive or running a local extraction script in the build.

Download the generated APK from the workflow run's **Artifacts** section (`Nexus-Attendance-release-apk`).

## Important notes

- Requires Android 10 (API 29) or later.
- Location and camera permissions are required.
- Attendance history is stored locally on each device; there is no server synchronization.
- The APK produced by this workflow uses Flutter's default release signing configuration unless a private release keystore is configured. Do not use a debug/test signing setup for Play Store distribution.
- Test the app on target devices before relying on it for attendance records.
