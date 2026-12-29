# Package rename plan: com.gymbuddy.app to com.zellos.gymbuddyapp

Plan only. Nothing in the repo, the consoles or the phone has been changed. Read on 2026-12-17 against `main` at f1716b5.

## Summary

- The code change is small: one line for the smallest version (`applicationId`), and one line on the public invite page.
- The risk is outside the code. Push notifications and Google sign-in are both tied to the package name in Google Cloud. Push already went dark once, from March to July 2026, because an API key restriction did not match the app.
- The build will not compile until a new `google-services.json` with the new package is on disk, so the Firebase console comes first.
- No Edge Function deploy, no migration and no Supabase Auth setting needs to change.
- No test references the package name.

Found in passing: `docs/invite.html` still sends people who do not have the app to the Play listing for `com.gymbuddy.app`. You said that ID is taken on Play. If it is a published listing, anyone who taps "Open Gym Buddy" on the live invite page without the app installed lands on someone else's app. I could not see the listing from here.

---

## 1. Gradle, MainActivity and what has to move

| File:line | Today | Role |
|---|---|---|
| `android/app/build.gradle.kts:42` | `applicationId = "com.gymbuddy.app"` | The ID Play, Firebase, Google Cloud and the phone see. **Must change.** |
| `android/app/build.gradle.kts:12` | `namespace = "com.gymbuddy.app"` | Package for the generated `R` class. Also the base that `.MainActivity` in the manifest resolves against. Users and Play never see it. |
| `android/app/src/main/kotlin/com/gymbuddy/app/MainActivity.kt:1` | `package com.gymbuddy.app` | Must match `namespace`, or the app cannot find its main screen. |

Since AGP 7, `applicationId` and `namespace` are separate settings, so there are two safe options.

**Option A, smallest (recommended for the rename itself):** change only `build.gradle.kts:42`, so the line reads `com.zellos.gymbuddyapp`. Leave the namespace, the folder and the package line alone.
- `.MainActivity` still resolves to `com.gymbuddy.app.MainActivity`, which exists, so the app launches.
- The cost is cosmetic, plus one practical catch. The component name becomes `com.zellos.gymbuddyapp/com.gymbuddy.app.MainActivity`. A merged manifest that shows the old name under the activity is therefore correct. An adb command of the form `am start -n <pkg>/.MainActivity` no longer works, because the `.` expands to the new applicationId. Use `monkey -p com.zellos.gymbuddyapp -c android.intent.category.LAUNCHER 1`, or the full component name.

**Option B, everything named the same (optional tidy, same as prompt 06 did):**
- `build.gradle.kts:12` and `:42`: both lines read `com.zellos.gymbuddyapp`.
- Move `MainActivity.kt` with `git mv` to `android/app/src/main/kotlin/com/zellos/gymbuddyapp/MainActivity.kt`.
- Change line 1 of that file to `package com.zellos.gymbuddyapp`.

The namespace and the package line must change **together**. If you change the namespace and not the package line, the manifest points at `com.zellos.gymbuddyapp.MainActivity`, which does not exist, and the app crashes at launch with ClassNotFoundException. Kotlin does not require the folder to match the package, but `git mv` keeps it readable. `MainActivity` does not use `R`, so the namespace change touches nothing else. `GeneratedPluginRegistrant.java` is generated in `io.flutter.plugins` and is unaffected.

Option A is one line with nothing that can break at runtime. Option B is three mechanical edits with the same runtime behaviour. My suggestion: do A now, and do B in the same branch only if you want the adb `-n …/.MainActivity` commands to keep their short form.

## 2. Every other place the old name appears

### Must change

| Where | Line | What | Change |
|---|---|---|---|
| `docs/invite.html` | 24 | `const APP_ID = 'com.gymbuddy.app';` | Change it to `com.zellos.gymbuddyapp`. It feeds two things. The Play fallback URL (line 74, `details?id=` plus `referrer=invite_code=…`) and the intent link `package=` (line 78). It goes live only when you push `main` (GitHub Pages). See the order of work for timing. |
| `android/app/google-services.json` | n/a | Gitignored (`.gitignore:51`), untracked since commit 4cc243c, on disk only. Today it holds two client entries, for `com.example.gym_buddy_app` and `com.gymbuddy.app`. Neither has an `oauth_client` entry. | Replace it with a fresh download that includes `com.zellos.gymbuddyapp` (section 5). No values were printed. |

### Checked, no change needed

- **AndroidManifest files.** There are three: `src/main`, `src/debug` and `src/profile`. None contains the package name, and there is no `package=` attribute. `main` uses `${applicationName}` and `.MainActivity`. The invite intent filter at `src/main/AndroidManifest.xml:36-44` matches the host `jwpbunulswiihkzpjopy.supabase.co` and the path `/functions/v1/invite-redirect`. It has no `autoVerify`, so it is not a verified App Link and has no package dependency.
- **ProGuard/R8.** `android/app/proguard-rules.pro` only keeps `io.flutter.**`, the flutter_local_notifications models and Gson `TypeToken`. It has no app-package rule.
- **Firebase options in Dart.** There is no `lib/firebase_options.dart`, `firebase.json` or `.firebaserc`. `Firebase.initializeApp()` takes no arguments (`lib/main.dart:33`, `lib/services/notification_service.dart:250`) and reads the values the google-services plugin generates from the JSON. Nothing to edit in Dart.
- **Crashlytics.** The Gradle plugin is applied at `build.gradle.kts:8` and has no package setting. It takes the app from `google-services.json`. The new Firebase app gets a new `mobilesdk_app_id`, so the symbols-upload command in `dev/release_build.md:21-24` uses a new value. The doc's wording stays correct and the file needs no edit.
- **Dart code.** No `MethodChannel` or `EventChannel`, no `package_info`, no `packageName`, no `play.google.com` link. The invite share link is `lib/services/invite_service.dart:104`, the Supabase function URL with no package. The Terms and Privacy links point at github.io.
- **Edge Function `supabase/functions/invite-redirect/index.ts`.** No package name. It only redirects to `invite.html` (line 17). **No redeploy needed.** The comment at lines 8-10 talks about an "Android App Link". It is outdated but harmless.
- **Edge Function `send-notification`.** It uses the FCM v1 API with the service account's `project_id` (line 371) and sends no `restricted_package_name`. No change, as long as the new Android app is registered in the **same** Firebase project.
- **Deep links and auth redirects.** There is no custom URL scheme anywhere. `resetPasswordForEmail` (`lib/services/auth_service.dart:177`, `lib/login_screen.dart:113`) and `signUp` pass no `redirectTo` or `emailRedirectTo`. Google sign-in uses `signInWithIdToken` with the Web client as `serverClientId` (`auth_service.dart:8-13, 73, 89`). The token's audience is the Web client, so the Supabase Google provider settings do not change.
- **assetlinks.json.** None exists, and none can, because the link host is `supabase.co`.
- **iOS.** The bundle ID is `com.example.gymBuddyApp` (`ios/Runner.xcodeproj/project.pbxproj:371, 550`). It is out of scope and unaffected.
- **Tests.** `test/` has no reference to the package.

### dev/ and other docs (text only)

The tracked history reports below record what was true then. Leave them as they are:
- `dev/hygiene/06_report.md:28-30, 39, 59`
- `dev/hygiene/06b_report.md:59`
- `dev/hygiene/06b2_device_checks.md:3, 18`

`dev/release_build.md` does not contain the package name, so it needs no edit.

These working docs under the gitignored `dev/audits/` name the old package. Update the ones you still use:

| File | Lines | Why it matters |
|---|---|---|
| `dev/audits/claude/inputs/Launch Gate Checklist.md` | 19 (A6), 64 (D12) | A6 tells you which Firebase app gets the fingerprints. D12 holds a `pm get-app-links` command. A7 (line 20) has no package in it, but it applies to the new app. |
| `dev/audits/claude/inputs/obfuscation_smoke_test_2026-11-17.md` | 30, 43 (`PKG=`), 101, 119-120, 126-127 | The console steps and the JSON checks. |
| `dev/audits/claude/inputs/App Performance Audit 2026-11-16.md` | 162, 218, 226 | The adb commands. Line 218 uses `-n …/.MainActivity`, which needs Option B or the full component name. |
| `dev/audits/cache_first_plan.md` | 159, 162 | The adb commands. Line 162 uses `-n …/.MainActivity`. |
| `dev/audits/cache_first_phase5_phone_check.md` | 26, 30 | The adb commands. |
| `dev/audits/claude/inputs/Phone Checks 2026-11-17.md` | 3 | A record of what was tested. Leave it. |
| `dev/audits/audit-2026-09-29.md` | 667, 736 | A record of what was audited. Leave it. |

The memory note `project_fcm_push_broken.md` records the API key restriction for the old package. It is history and should be read before section 5.

## 3. Play install referrer

The code does not contain the package name. `InviteService.playReferrer` (`lib/services/invite_service.dart:226-229`) calls `PlayInstallReferrer.installReferrer`. That reads the referrer Play stored for whichever app is running, so it follows the new applicationId automatically. The parser `parseInviteReferrer` (line 30) and the read-once flag `install_referrer_checked` (line 76) do not depend on the package either.

It depends on the package **indirectly**, through `docs/invite.html:24`. The Play URL's `id=` must be the new package, or Play installs a different app and our app never gets the `invite_code=` referrer. It also only works for installs that come from Play: a sideloaded APK has no referrer (line 221 handles this). So it cannot be tested until the app is on a Play track.

## 4. Release signing

- `android/key.properties` is gitignored (`android/.gitignore:12`). It has four keys: `storePassword`, `keyPassword`, `keyAlias` and `storeFile`. Values were not read out.
- The keystore is `android/app/gym_buddy_release.keystore`. It is gitignored by `**/*.keystore` (`android/.gitignore:13`) and confirmed untracked.
- It is wired in at `android/app/build.gradle.kts:26-39` (it loads `key.properties` from `rootProject`, which is `android/`) and used at `:51` for `release`.

The key does not depend on the package name. Keep using the same keystore. Its SHA-1 is the same one you registered for the old package, so the same fingerprint now has to be registered against the new package (section 5). When you create the Play Console app, enrol in Play App Signing and keep this keystore as the **upload key**.

## 5. What you do outside the code

Do these in this order. Steps a to d must happen before a build can even compile or work.

**a. Back up the current JSON.** Copy `android/app/google-services.json` somewhere outside the repo. It is gitignored and exists only on disk.

**b. Firebase console, in the same project as today** (the one `send-notification`'s service account belongs to):
1. Go to Project settings, Your apps, then Add app, Android, and give the package `com.zellos.gymbuddyapp`.
2. Add the **SHA-1 and SHA-256 of the release keystore**. Get them with `keytool -list -v -keystore android/app/gym_buddy_release.keystore -alias <your alias>`. Fingerprints are not secret, but you do not need to paste them anywhere except the consoles.
3. Download the new `google-services.json` and put it at `android/app/google-services.json`. It lists every app in the project, so the old entries stay. That is fine.
4. Leave the old `com.gymbuddy.app` Firebase app in place until you have uninstalled the old app. Then you may delete it, or keep it. It is harmless either way.

**c. Google Cloud console, APIs and Services, Credentials** (same project). This is what broke push from March to July 2026:
1. **API key restrictions.** Open the API key that the new JSON carries. In the console, compare its last characters with the key list. Under Application restrictions, Android apps, add `com.zellos.gymbuddyapp` with the release SHA-1, the same way `com.gymbuddy.app` is listed today. If Firebase created a **new** key for the new app, give it the same restrictions. If this is missed, the app cannot mint an FCM token (`API_KEY_ANDROID_APP_BLOCKED` in logcat) and **no push reaches the new app**, silently.
2. **OAuth Android client for Google sign-in.** In the project that owns the Web client (`kGoogleWebClientId`), make sure an **Android** OAuth client exists for `com.zellos.gymbuddyapp` with the release SHA-1. Firebase usually creates it when you add the fingerprint in step b. Check that it is there. Without it, the Google button fails on the new app with "Google sign-in did not work". The Web client ID in the code stays the same.

**d. Supabase dashboard.** Nothing to change. There is no custom scheme, so the Auth redirect allowlist does not change. The Google provider accepts the Web client's ID token, which does not change. No Edge Function needs a redeploy.

**e. Play Console, when you create the app:**
1. Create the app with `com.zellos.gymbuddyapp`. **This ID can never be changed once a build is uploaded.**
2. Enrol in Play App Signing on the first upload and keep the current keystore as the upload key.
3. Then copy the **app signing key** SHA-1 and SHA-256 from Test and release, App integrity, App signing, and add them in three places: Firebase (step b2), the API key restriction (step c1) and the OAuth Android client (step c2). Store installs are signed by Google's key, not yours. This is the usual reason push or Google sign-in works on a sideloaded APK but fails on a Play install. It is checklist rows A6 and A7, now for the new package.

## 6. Your phone

The new build installs **next to** the old one, as a separate app with its own icon. Nothing carries across between the two.

What lives only in the old app and is lost:
- **The login.** You sign in again. If you use Google sign-in, that needs step c2 first.
- **SharedPreferences and caches.** That includes the cache-first data, saved copies, the onboarding cache, any stored pending invite code and the referrer-checked flag. The server data (account, streaks, coins, chat, friends) is untouched, because it is keyed to your Supabase user, not the app.
- **Notification permission.** Android asks again. The per-channel notification settings are also reset.
- **The "Open supported links" choice** for the `supabase.co` invite link. That link is unverified, so you get the chooser again until you pick the new app.
- **Battery-optimisation exemptions or other per-app system settings**, if you set any.
- **Locally scheduled notifications** in the old app. They keep firing until it is uninstalled.
- **Crashlytics history.** Crashes before the switch stay under the old Firebase app. New ones go to the new app. The history is split, not lost.

**Pushes go to both apps while both are signed in.** `send-notification` sends to every `device_tokens` row of the user (`index.ts:355-358`), and each app has its own token. To avoid doubles and a stale token:
1. Sign in on the new app and check it gets pushes.
2. **Sign out of the old app.** Sign-out calls `removeToken` before `signOut()` (`auth_service.dart:155-156`), and `removeToken` deletes its token row (`notification_service.dart:593-610`).
3. Uninstall the old app.

If you uninstall without signing out first, the next push to the old token gets `UNREGISTERED`, and `send-notification` deletes that row (`index.ts:395-398`). So it cleans itself up either way.

**Other phones (testers):** anyone else with the old sideloaded build stays on `com.gymbuddy.app` until they install the new one. Once the `invite.html` change is pushed, its Open button asks for the new package. On their phones it then skips the old app and goes to the Play fallback. Give them the new build before or together with that push.

## 7. Order of work, tests and checking without installing

### Order

1. Console steps 5a to 5c. These come first, because the google-services Gradle plugin fails the build with "No matching client found for package name 'com.zellos.gymbuddyapp'" until the new JSON is on disk.
2. Create the branch from `main`, named in the prompt, for example `chore/package-rename`.
3. Edit `android/app/build.gradle.kts:42`, Option A, or Option B (section 1).
4. Edit `docs/invite.html:24`, so `APP_ID` is `com.zellos.gymbuddyapp`. The current value is the ID you said is taken, so it is already wrong for anyone without the app. It goes live only when you push `main`. Time the push for when your testers have the new build (section 6).
5. Run `flutter analyze && flutter test`. Expect no change: nothing in `lib/` or `test/` names the package.
6. Commit. Build the release APK (section below), check it without installing, then hand it to you to install.
7. On the phone: install, sign in, then work through the checks list below. Then sign out of the old app and uninstall it (section 6).
8. Update the `dev/audits/` working docs listed in section 2.
9. Later, Play: steps 5e, then test the referrer and Google sign-in from a closed-track install.

### Tests that could break

- Unit and widget tests: none reference the package, so expect none to break. This includes `invite_service_test.dart`, which tests the referrer parser.
- The build is what can fail. Missing or old JSON gives "No matching client found". Option B with a namespace and package line that do not match compiles, but crashes at launch. It is caught by the merged-manifest check below, not by a test.

### Checking the result without installing (do not build in this turn)

`ANDROID_HOME` is not set in this shell. The SDK path is `sdk.dir` in `android/local.properties`, and that SDK has build-tools 35.0.0 and 35.0.1. The commands below pin 35.0.1. The paths under `build/app` are the ones the last release build actually produced (checked 2026-12-17).

After `flutter build apk --release --obfuscate --split-debug-info=build/symbols`:

```bash
BT="$(grep '^sdk.dir' android/local.properties | cut -d= -f2)/build-tools/35.0.1" && "$BT/aapt2" dump badging build/app/outputs/flutter-apk/app-release.apk | head -1
```
Expect `package: name='com.zellos.gymbuddyapp' versionCode=… versionName=…`. This is the same check as `dev/hygiene/06_report.md:59`.

```bash
grep -n -o '[a-zA-Z:]*="com\.\(gymbuddy\.app\|zellos\.gymbuddyapp\)[^"]*"' build/app/intermediates/merged_manifest/release/processReleaseMainManifest/AndroidManifest.xml
```
Today this shows 8 hits, all `com.gymbuddy.app`:
- `package=`
- `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` (twice)
- `MainActivity`
- four provider authorities (`flutterfirebasemessaginginitprovider`, `flutter.share_provider`, `firebaseinitprovider`, `androidx-startup`)

After the change, expect the following:
- **Option A:** every one of them shows `com.zellos.gymbuddyapp` except `com.gymbuddy.app.MainActivity`.
- **Option B:** all of them show `com.zellos.gymbuddyapp`, and none shows the old name.

The provider authorities and the permission carrying the new ID is also what lets the two apps install side by side. A leftover old authority would block the install.

```bash
BT="$(grep '^sdk.dir' android/local.properties | cut -d= -f2)/build-tools/35.0.1" && "$BT/apksigner" verify --print-certs build/app/outputs/flutter-apk/app-release.apk | grep -i 'SHA-1'
```
The signer SHA-1 must equal the one you registered in steps 5b and 5c. Compare it in the console; there is no need to paste it.

```bash
ls -l build/app/generated/res/processReleaseGoogleServices/values/values.xml
```
This file is rewritten only if the google-services task matched the new package, so check that its timestamp is from the new build. Check its key names only and do not print values.

### Checks once you have installed it

You do the installing. These are text-only checks with no screenshots:
- **Push:** after sign-in, a new `device_tokens` row appears (read-only query by your user id), and a nudge arrives. Logcat shows no `API_KEY_ANDROID_APP_BLOCKED` and no `Failed to get FIS auth token`.
- **Google sign-in:** it works on the sideloaded release build.
- **Invite link:** tapping an invite URL offers the new app in the chooser.
- **Crashlytics:** the new Firebase app shows the install.
