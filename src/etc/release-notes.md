## 🚀 Rolling Release (Always Up-to-Date)

This repository operates as a **single continuous release**. Whenever upstream patches update, GitHub Actions rebuilds and updates the respective APK directly in this release.

Browse the [README.md](https://github.com/jsoul-dev/apk-forge/blob/main/README.md) for quick download buttons, architecture details, and setup instructions.

---

### 🔑 Prerequisite: MicroG RE (GmsCore)
Required for Google Account login and push notifications on **YouTube**, **YouTube Music**, **Google Photos**, **Gemini**, and **Antigravity**.

📥 **Latest MicroG RE Release**: [MorpheApp/MicroG-RE Releases](https://github.com/MorpheApp/MicroG-RE/releases/latest)

#### Which variant should you download?
- **Recommended (Most modern phones)**: `microg-*-icon-arm64-v8a.apk` (~43.5 MB)  
  Contains only 64-bit ARM native libraries. Less than half the size of the universal release and optimized for modern devices.
- **Universal (Safe fallback)**: `microg-*.apk` (~108 MB)  
  Contains all architectures (32-bit & 64-bit). Use this if you are unsure which architecture your device supports.
- **Legacy 32-bit phones**: `microg-*-icon-armeabi-v7a.apk` (~41.4 MB)  
  For older devices with a 32-bit ARM userspace.
- **Hidden Launcher Icon (`-noicon`)**:  
  Variants with `-noicon` (e.g. `microg-*-noicon-arm64-v8a.apk`) are identical in features, but hide the MicroG icon from your launcher/home screen (it can still be accessed via Android Settings &rarr; Apps).

> **Tip**: After installing MicroG RE, disable battery optimization for it in Android Settings to ensure background sync and notifications work without interruption.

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
