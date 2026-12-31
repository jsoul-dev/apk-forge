# APK Forge — Logo & Brand Guidelines

## 1. The Logo
- **Idea:** *Patched Package* — a chamfered square `.apk` package frame with a solid patch module snapping cleanly into place along a 45° axis, symbolizing automated, in-place Android app patching.
- **Construction:** Pure vector SVG paths on exact 0° / 45° / 60° / 70° / 90° angles and circular arcs. Zero live `<text>`, zero strokes, zero filters, zero gradients.
- **Versions:**
  - **Primary README Hero (Horizontal):** [`assets/logo-light.svg`](../logo-light.svg) (light mode) · [`assets/logo-dark.svg`](../logo-dark.svg) (dark mode, optically thinned for irradiation)
  - **Standalone Symbol:** [`assets/logo-symbol.svg`](../logo-symbol.svg) · dark [`apk-forge-symbol-dark.svg`](apk-forge-symbol-dark.svg) · small-size cut [`apk-forge-symbol-small.svg`](apk-forge-symbol-small.svg)
  - **Stacked Lockup:** [`apk-forge-stacked-light.svg`](apk-forge-stacked-light.svg) · [`apk-forge-stacked-dark.svg`](apk-forge-stacked-dark.svg)
  - **Wordmark Only:** [`apk-forge-wordmark-light.svg`](apk-forge-wordmark-light.svg) · [`apk-forge-wordmark-dark.svg`](apk-forge-wordmark-dark.svg)
  - **One-Colour & Icon Exports:** `apk-forge-symbol-black.svg`, `apk-forge-symbol-white.svg`, `apk-forge-symbol-mono-0070f3.svg`, `apk-forge-symbol-square.svg`, `apk-forge-symbol-favicon.svg`, `apk-forge-symbol-app-icon.svg`, and `apk-forge-horizontal-{black,white,mono-0070f3}.svg`.

## 2. Clear Space
Maintain a minimum clear zone of **1× the patch gap** (equal to the wall thickness of the package frame, or roughly half the cap height of `APK`) on all four sides. Never crowd badges, text, or container edges into this zone.

## 3. Minimum Size
| Version | Screen | Print | Notes |
|---|---|---|---|
| Horizontal lockup | 140 px wide | 35 mm wide | Ideal README display width: 320–420 px |
| Stacked lockup | 96 px wide | 24 mm wide | For square cards & social previews |
| Standalone symbol | 16 px × 16 px | 6 mm × 6 mm | Use `apk-forge-symbol-small.svg` / `-favicon.svg` below 32 px |

## 4. Colour Palette

### Light Backgrounds (Default)
| Name | HEX | RGB | CMYK (approx.) | Pantone (approx.) | Role |
|---|---|---|---|---|---|
| Forge Blue | `#0070F3` | `0 112 243` | `90 54 0 0` | 2175 C | Patch module accent, primary badges |
| Forge Ink | `#0F172A` | `15 23 42` | `90 78 52 68` | 532 C | Package frame, `APK` wordmark |
| Forge Slate | `#334155` | `51 65 85` | `76 58 38 28` | 7545 C | `FORGE` wordmark |

### Dark Backgrounds (e.g. GitHub Dark `#0D1117`)
| Name | HEX | RGB | Role |
|---|---|---|---|
| Spark Blue | `#3B82F6` | `59 130 246` | Dark-mode patch module (5.3:1 contrast on `#0D1117`) |
| Forge Cloud | `#F8FAFC` | `248 250 252` | Optically thinned package frame, `APK` wordmark |
| Forge Silver | `#CBD5E1` | `203 213 225` | `FORGE` wordmark |

**Approved combinations:**
- Light UI (`#FFFFFF` / `#F6F8FA`): `logo-light.svg` or `apk-forge-horizontal-black.svg`
- Dark UI (`#0D1117` / `#0F172A`): `logo-dark.svg` or `apk-forge-horizontal-white.svg`
- Monochrome / embossed / single-ink: `*-black.svg`, `*-white.svg`, or `*-mono-0070f3.svg`

## 5. GitHub README Embed
Use a `<picture>` element with `prefers-color-scheme` so GitHub serves the optically tuned dark or light master automatically:

```html
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/logo-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="assets/logo-light.svg">
  <img src="assets/logo-light.svg" width="380" alt="APK Forge" />
</picture>
```

## 6. Usage Don'ts
- Do not stretch, skew, or rotate the symbol or lockups.
- Do not add drop shadows, outer glows, strokes, or gradients to the flat masters.
- Do not place the light-mode mark on dark backgrounds (always use `logo-dark.svg` or `-white.svg`).
- Do not separate or resize the symbol relative to the wordmark inside a lockup.
- Do not retype `APK FORGE` in a stock font to recreate the wordmark — use the outlined SVG paths.
