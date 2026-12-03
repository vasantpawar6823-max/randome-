# SAVEBOX OS Share Sheet Setup (Android & iOS)

SAVEBOX uses [`receive_sharing_intent`](https://pub.dev/packages/receive_sharing_intent) (`^1.9.0`) and `ShareIntentCoordinator` to capture URLs and text shared from Instagram, YouTube, Facebook, Threads, Pinterest, X, and mobile browsers and open the in-app `QuickSaveSheet`.

---

## 1. Runtime Configuration

Pass your FastAPI saving backend URL alongside your Supabase credentials at run/build time:

```bash
flutter run \
  --dart-define=SAVEBOX_SUPABASE_URL=https://<project>.supabase.co \
  --dart-define=SAVEBOX_SUPABASE_ANON_KEY=<anon-key> \
  --dart-define=SAVEBOX_API_BASE_URL=http://10.0.2.2:8000
```

> **Note:** On the Android emulator, `10.0.2.2` reaches `localhost` on your host machine. On a physical device, use your LAN IP or deployed HTTPS backend URL.

---

## 2. Android Setup & Testing

`android/app/src/main/AndroidManifest.xml` is already configured with:
- `android:launchMode="singleTask"` on `.MainActivity` so incoming shares reuse the active task instead of spawning duplicate activities.
- An `android.intent.action.SEND` intent filter with `android:mimeType="text/*"`.

### Testing Android Share Intents via `adb`

With the app installed on an Android emulator or device:

```bash
adb shell am start \
  -a android.intent.action.SEND \
  -t text/plain \
  --es android.intent.extra.TEXT "Check this out https://youtu.be/dQw4w9WgXcQ?si=test" \
  com.example.savebox
```

(Replace `com.example.savebox` with your configured `applicationId` from `android/app/build.gradle.kts` if customized.)

When delivered (cold start or warm resume), `ShareIntentCoordinator` extracts the text, opens `QuickSaveSheet` pre-filled with the shared URL, shows the detected `PlatformBadge`, and submits to `POST /api/v1/saves/ingest`.

---

## 3. iOS Share Extension Setup (Xcode)

The Swift and plist files are checked into `ios/ShareExtension/`:
- `ios/ShareExtension/ShareViewController.swift` (`RSIShareViewController` subclass)
- `ios/ShareExtension/Info.plist`
- `ios/Runner/Info.plist` (`AppGroupId` and `ShareMedia-$(PRODUCT_BUNDLE_IDENTIFIER)` URL scheme)

Because Xcode target membership lives in `Runner.xcodeproj/project.pbxproj` and Apple Developer provisioning requires macOS/Xcode, complete these steps once on macOS:

1. **Enable Flutter Swift Package Manager** (`receive_sharing_intent` 1.9.0 uses SPM):
   ```bash
   flutter config --enable-swift-package-manager
   ```
2. **Create the Share Extension target in Xcode**:
   - Open `ios/Runner.xcworkspace` in Xcode.
   - Choose **File → New → Target… → Share Extension**.
   - Name it **`ShareExtension`** and set its iOS Deployment Target to match `Runner` (iOS 13.0+).
   - Point the target at `ios/ShareExtension/ShareViewController.swift` and `ios/ShareExtension/Info.plist` (replacing the Xcode-generated template files if prompted).
3. **Link `receive-sharing-intent` to `ShareExtension`**:
   - Select the **`ShareExtension`** target → **General** → **Frameworks and Libraries** → **+**.
   - Add the **`receive-sharing-intent`** library from the `receive_sharing_intent` Swift package.
4. **Configure shared App Group on BOTH targets (`Runner` and `ShareExtension`)**:
   - In **Signing & Capabilities** for both `Runner` and `ShareExtension`, click **+ Capability → App Groups**.
   - Enable the same container ID (e.g. `group.com.savebox.app.share`).
   - In **Build Settings → + → Add User-Defined Setting** for both targets, add `CUSTOM_GROUP_ID` set to that exact App Group container ID.
5. **Fix Build Phases order on `Runner`**:
   - Select the **`Runner`** target → **Build Phases**.
   - Drag **Embed Foundation Extensions** above **Thin Binary** so Xcode resolves the extension framework before thinning.
6. **Test on iOS Simulator or Device**:
   - Share any URL from Safari, YouTube, or Instagram → tap **More** if needed → select **Savebox**.
   - `ShareViewController` (`shouldAutoRedirect() -> true`) forwards the payload over the shared App Group and launches SAVEBOX directly into `QuickSaveSheet`.
