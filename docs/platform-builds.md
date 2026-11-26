# Platform build prerequisites

Run these commands from the repository root after installing Flutter stable and running `flutter pub get`.

## Web

Install Chrome for local development, then run `flutter run -d chrome`. To build static files, run `flutter build web`; the output is in `build/web`.

## Android

Install Android Studio and its Android SDK, install a supported JDK, and accept the SDK licenses with `flutter doctor --android-licenses`. Connect an Android device with USB debugging enabled or start an emulator. Check discovery with `flutter devices`, run with `flutter run -d <device-id>`, and build a release package with `flutter build apk --release`.

## Windows

On Windows, install Visual Studio with the **Desktop development with C++** workload. Check the toolchain with `flutter doctor -v`, then run `flutter run -d windows` or build with `flutter build windows --release`.

CI runs Android and Windows release builds on their respective hosted runners. A local build can fail before compilation if its SDK, JDK, or C++ workload is missing; that does not indicate a Dart analyzer or widget-test failure.
