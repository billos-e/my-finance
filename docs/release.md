# Release builds

Both builds need the Firebase config installed first (`dart run tool/firebase_config.dart`, see `docs/firebase-config.md`). Run every command from `budget/`.

## Android APK

The release key stays outside git. The gitignored `budget/android/key.properties` points to it:

```properties
storePassword=...
keyPassword=...
keyAlias=upload
storeFile=/absolute/path/to/my-finance-release.jks
```

Without this file, release builds are signed with the debug key; Google sign-in then works only if the debug SHA-1 is registered in Firebase.

```sh
dart run tool/firebase_config.dart
flutter build apk --release
"$ANDROID_HOME/build-tools/34.0.0/apksigner" verify --print-certs build/app/outputs/flutter-apk/app-release.apk | grep SHA-1
```

The printed SHA-1 must be the release one registered in Firebase. For My Finance: `ba9db8690627802611b8ea9314ab12615f3510b1`.

Install `build/app/outputs/flutter-apk/app-release.apk` by opening it on the phone (allow installs from that app), or with `adb install` on it. It installs next to Cashew. Android refuses to replace an app signed with another key: if a debug build of My Finance is installed, back up its data first, then uninstall it.

## PWA

```sh
dart run tool/firebase_config.dart
npx firebase-tools@16 login
npx firebase-tools@16 deploy --only hosting
```

`npx` fetches the Firebase CLI into npm's cache; it needs Node.js 22 or later and installs nothing globally. `login` opens a browser for the Google account that owns the Firebase project; it is needed once per machine. `deploy` builds the PWA (`predeploy` in `firebase.json`) and publishes `build/web` to https://my-finance-billos.web.app.

The deploy also publishes `web/.well-known/assetlinks.json`. With it, Android opens `https://my-finance-billos.web.app/addTransaction…` links straight in the release APK (`autoVerify` in the manifest). It lists the release key's SHA-256: update it if that key changes. Debug builds are not verified and show a chooser.

Before the first Google sign-in on the PWA, add `https://my-finance-billos.web.app` and `https://my-finance-billos.firebaseapp.com` to the authorized JavaScript origins of the web OAuth client (Google Cloud console, APIs & Services, Credentials).
