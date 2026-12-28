# Build with your own Firebase config

My Finance (`com.billose.myfinance`) uses its own Firebase project, `my-finance-billos`, so its Google sign-in, Drive backups and sync never mix with Cashew's. The config files stay out of git. `flutter analyze` and `flutter test` do not need them; building the APK or the PWA does.

## Use your own project

1. Create a Firebase project on the free Spark plan and enable Google sign-in (Authentication).
2. Register an Android app with your applicationId and the SHA-1 of every key that signs your APKs (`cd budget/android && ./gradlew signingReport`). Register a web app.
3. The consent screen needs only `drive.appdata` (backups and sync). Gmail reading and attachment uploads are switched off in `budget/lib/struct/googleAccess.dart`.
4. Download the Android `google-services.json` and save the web app's `firebaseConfig` object as JSON in `firebase-web-config.json`. Put both in `.secrets/firebase/` at the repo root, which git ignores.
5. If your project differs, replace `my-finance-billos` in `budget/.firebaserc`, `budget/firebase.json` and the `my-finance-billos.web.app` links. If your applicationId differs, replace `com.billose.myfinance` everywhere under `budget/android/app/` (`build.gradle`, the manifests' `package` and the Kotlin `package` lines): home-screen widgets look up their classes under the applicationId.

## Build

```sh
cd budget
dart run tool/firebase_config.dart        # or pass another config dir
flutter build apk --debug
flutter build web --dart-define-from-file=firebase-config.json
```

The tool writes `android/app/google-services.json` (read by Android) and `firebase-config.json` (read by the web build, including the web OAuth client used by Google sign-in). Add the same `--dart-define-from-file` flag to `flutter run -d chrome`. `firebase deploy --only hosting` adds it through `firebase.json`.

For Google sign-in on the web, the web OAuth client (auto-created by Firebase) must list your hosting domains and `http://localhost:<port>` under authorized JavaScript origins in the Google Cloud console.

Signed release APK and PWA deployment: `docs/release.md`.

iOS is not built: its Firebase options and OAuth URL scheme are placeholders.
