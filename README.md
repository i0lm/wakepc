# Wake PC

Native SwiftUI app for turning on **DESKTOP-Q9BEPOH** from an iPhone on the same home network. Requires iOS 17 or later and Xcode 16 or later. The PC defaults are already filled in.

## Install with a free Apple ID

1. Unzip the project on your MacBook Pro and open `WakePC.xcodeproj`.
2. In Xcode, open **Xcode → Settings → Accounts** and add your Apple Account if it isn't already there.
3. Select the **WakePC** project in the left sidebar. Under **Targets**, select **WakePC → Signing & Capabilities**. Choose **Automatically manage signing** and select your **Personal Team**.
4. Repeat for the **WakePCWidgetExtension** target, using the same Personal Team.
5. If Xcode says the bundle identifier is unavailable, change the app's identifier from `com.medshbb.wakepc` to something unique, and change the widget's identifier to match with a `.widget` suffix. The widget identifier must start with the app identifier followed by a period.
6. Connect your iPhone to the Mac, unlock it, and trust the Mac. Select the **WakePC** scheme and your iPhone, then press **Run** (⌘R).
7. If prompted, enable **Developer Mode** on the iPhone in **Settings → Privacy & Security → Developer Mode**, and restart.
8. If the iPhone says the developer is untrusted, open **Settings → General → VPN & Device Management**, select your developer app, and trust it.
9. Connect the iPhone to your home Wi-Fi, open **Wake PC**, tap the power button, and allow **Local Network** access.

Apps signed with a free Personal Team expire after **7 days**. Connect the iPhone to the Mac and press **Run** again in Xcode to renew it. Reinstalling over the existing app with the same bundle identifier preserves its settings.

## Prepare the Windows PC

1. Keep the PC connected to the router by Ethernet.
2. In the ASUS BIOS, open **Advanced → APM Configuration** and enable **Power On By PCI-E**. Press F10 to save. If **ErP Ready** is enabled, disable it.
3. **Wake on Magic Packet** is already enabled for the Intel I219-V adapter in Windows.
4. **Turn off Windows Fast Startup:** open **Control Panel → Hardware and Sound → Power Options → Choose what the power buttons do**. Click **Change settings that are currently unavailable**, uncheck **Turn on fast startup (recommended)**, and click **Save changes**.
   - Alternatively, run `powercfg /h off` in Terminal as administrator. This disables hibernation as well as Fast Startup.
5. Shut down Windows and test the app.

## Widget and Siri

- **Lock Screen:** Touch and hold the Lock Screen, tap **Customize → Lock Screen**, tap the widget area, and add **Wake PC**. Choose the circular or rectangular widget.
- **Home Screen:** Touch and hold an empty area, tap **Edit → Add Widget** (or the **+** button), and add **Wake PC**.
- **Siri:** Say **“Wake my PC in Wake PC”** or **“Turn on my PC in Wake PC.”** The **Wake PC** action is also available in the Shortcuts app and can be assigned to the Action Button.

Open the main app and allow Local Network access once before using the widget.

## Settings and limitations

- Settings in the app are saved in the app's standard `UserDefaults`. Widgets always use the verified defaults in `Shared/WakeConfig.swift`, because sharing data between an app and a widget normally requires an App Group, which a free Personal Team doesn't provide. If you change routers and want the widgets to use the new addresses, edit `WakeConfig.default` and rebuild.
- The app sends a 102-byte Wake-on-LAN packet to `192.168.8.255` and `255.255.255.255` on UDP ports 9 and 7. It also sends a direct copy to `192.168.8.110:9`.
- **iOS broadcast restriction:** Apple's [TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy) states that iOS requires the `com.apple.developer.networking.multicast` entitlement to send UDP broadcasts. This project deliberately omits that entitlement so it can be signed with a free Personal Team. iOS may therefore block the broadcast packets. The direct fallback doesn't need that entitlement, but it is less reliable when the PC is off because the router may no longer know its address. Test on the iPhone after installing.
- “Magic packet sent” means iOS accepted the packet for sending. It doesn't confirm that the PC received it.
- The status check tries TCP connections to the PC. Windows Firewall can block these, so “No response” doesn't necessarily mean the PC is off.
- This project was prepared on Linux. Build and test it in Xcode on your Mac.

No paid entitlements, App Groups, third-party packages, or internet services are used.

---

## Build Without a Mac (GitHub Actions + Windows Sideloadly)

You do **not** need your MacBook or a paid Apple Developer account:

1. **Create an empty GitHub repository** (public = unlimited free macOS builds; private = ~200 free macOS minutes/month).
2. **Push this `WakePC` folder** (including `.github/workflows/build-ipa.yml`) to `main`.
3. **Wait ~2–3 minutes** for the **Build Unsigned WakePC IPA** workflow to finish under the **Actions** tab, then download **`WakePC.ipa`** from **Releases** (or **Actions → Artifacts**).
4. **Install from your Windows PC with Sideloadly:**
   - Download and install **Sideloadly** for Windows (`https://sideloadly.io/`) and make sure **iTunes** (non-Microsoft Store version) and **iCloud** for Windows are installed if Sideloadly prompts for them.
   - Plug your iPhone into your Windows PC via USB and tap **Trust** on your iPhone.
   - Open Sideloadly, drag **`WakePC.ipa`** into the IPA box, enter your free Apple ID, and click **Start**.
   - On your iPhone: go to **Settings → General → VPN & Device Management**, tap your Apple ID, and tap **Trust**. (If prompted, enable **Settings → Privacy & Security → Developer Mode**.)
   - Open **WakePC** once and tap **Allow** on the Local Network permission prompt.
5. **Automatic 7-day refresh:** Keep the **Sideloadly Daemon** running in your Windows system tray and enable Wi-Fi sync in iTunes—Sideloadly will automatically re-sign and refresh `WakePC` over home Wi-Fi every 7 days while your PC is on.
