## 🚀 Rolling Release (Always Up-to-Date)

This repository operates as a **single continuous release**. Whenever upstream patches update, GitHub Actions rebuilds and updates the respective APK directly in this release.

Browse the [README.md](https://github.com/jsoul-dev/apk-forge/blob/main/README.md) for quick download buttons, architecture details, and setup instructions.

---

### 🔑 Prerequisite: Morphe MicroG v8.0+ (GmsCore)
Required for Google Account login and push notifications on **YouTube**, **YouTube Music**, **Gemini**, **Antigravity**, and **Google Photos**.

📥 **Latest Morphe MicroG Release (v8.0+)**: [MorpheApp/MicroG-RE Releases](https://github.com/MorpheApp/MicroG-RE/releases/latest)

- **Breaking change in v8.0+**: The package name changed from `app.revanced.android.gms` (v7.x and older) to `app.morphe.android.gms` (v8.0+). **YouTube** & **YouTube Music** require v8.0+, and **Gemini** & **Antigravity** recommend v8.0+. v8.0+ installs separately and automatically migrates accounts and settings from an existing older MicroG on first use (install v8.0+ before uninstalling the old one).
- **Google Photos**: Currently targets legacy [MicroG RE 7.x](https://github.com/MorpheApp/MicroG-RE/releases) (`app.revanced.android.gms`), which can remain installed alongside Morphe MicroG v8.0+.
- **Gemini setup**: **Gemini** is only a launcher — install **both** `google-app-arm64-v8a-ryuya0124.apk` and `gemini-arm64-v8a-ryuya0124.apk` alongside Morphe MicroG v8.0+ in the same profile (you can hide the extra `Google (Morphe)` icon from Gemini's settings).

#### Which variant should you download?
- **Recommended (Most modern phones)**: `microg-*-icon-arm64-v8a.apk` (~45 MB)  
  Contains only 64-bit ARM native libraries. Less than half the size of the universal release and optimized for modern devices.
- **Universal (Safe fallback)**: `microg-*.apk` (~112 MB)  
  Contains all architectures (32-bit & 64-bit). Use this if you are unsure which architecture your device supports.
- **Legacy 32-bit phones**: `microg-*-icon-armeabi-v7a.apk` (~43 MB)  
  For older devices with a 32-bit ARM userspace.
- **Hidden Launcher Icon (`-noicon`)**:  
  Variants with `-noicon` (e.g. `microg-*-noicon-arm64-v8a.apk`) are identical in features, but hide the MicroG icon from your launcher/home screen (it can still be accessed via Android Settings &rarr; Apps).

> **Tip**: After installing Morphe MicroG, disable battery optimization for it in Android Settings to ensure background sync and notifications work without interruption.

---

### 📦 Upstream Patch Sources
- **YouTube & YouTube Music**: [MorpheApp/morphe-patches](https://github.com/MorpheApp/morphe-patches/releases/latest)
- **Brave & Brave Beta**: [dh6k/morphe-patches](https://github.com/dh6k/morphe-patches/releases/latest)
- **Facebook**: [SysAdminDoc/Hushfacebook](https://github.com/SysAdminDoc/Hushfacebook/releases/latest)
- **Messenger**: [SysAdminDoc/HushMessenger](https://github.com/SysAdminDoc/HushMessenger/releases/latest)
- **Instagram**: [SysAdminDoc/HushGram](https://github.com/SysAdminDoc/HushGram/releases/latest)
- **TikTok**: [SysAdminDoc/hushfeed](https://github.com/SysAdminDoc/hushfeed/releases/latest)
- **Duolingo, Proton Mail & VPN**: [hxreborn/morphe-patches](https://github.com/hxreborn/morphe-patches/releases/latest)
- **Twitter / X**: [crimera/piko](https://github.com/crimera/piko/releases/latest)
- **Pinterest**: [browzomje/browzomje-patches](https://github.com/browzomje/browzomje-patches/releases/latest)
- **Google Photos**: [k4z3x0r/kazexor-patches](https://github.com/k4z3x0r/kazexor-patches/releases/latest)
- **Gboard**: [jasonwu1994/Gboard-patches](https://github.com/jasonwu1994/Gboard-patches/releases/latest)
- **Discord**: [revenge-mod/revenge-xposed](https://github.com/revenge-mod/revenge-xposed/releases/latest)
- **Gemini (Google + Gemini)**: [ryuya0124/gemini-microg-patches](https://github.com/ryuya0124/gemini-microg-patches/releases/latest)
- **Antigravity**: [ryuya0124/antigravity-microg-patches](https://github.com/ryuya0124/antigravity-microg-patches/releases/latest)
