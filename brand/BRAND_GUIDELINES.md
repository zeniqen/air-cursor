# AirCursor — Brand & Logo Guidelines

## 1. The Mark (Hover Aperture)

- **Idea**: A broken camera-tracking aperture ring opened in the upper-left quadrant where a 45° macOS cursor pointer hovers free—connecting Vision hand tracking, touchless lift, and precision control in two geometric shapes.
- **Versions**:
  - **Horizontal lockup** (`aircursor-logo-horizontal.svg`): Primary header, README, and web masthead.
  - **Stacked lockup** (`aircursor-logo-stacked.svg`): Square cards, splash screens, and presentations.
  - **Symbol** (`aircursor-symbol.svg`): Avatars, app icons, and compact UI badges.
  - **Small-size cut** (`aircursor-symbol-small.svg` / `aircursor-symbol-favicon.svg`): Browser tabs and 16–24 px icons (thicker 46-unit ring).
  - **Wordmark** (`aircursor-wordmark.svg`): Custom geometric sans paths (no live `<text>`).
- **Files**: Use `brand/digital/*.svg` or `brand/digital/*.png` for screens (RGB), and `brand/source/*.svg` as vector masters.

## 2. Clear Space

Keep a clear zone of **1 × cursor notch offset** (or **38 units** on the 256-unit symbol grid = aperture ring thickness) around all sides of the mark. Never place text, borders, or UI chrome inside this margin.

## 3. Minimum Size

| Version | Screen | Print |
|---|---|---|
| Horizontal lockup | 120 px wide | 32 mm wide |
| Stacked lockup | 96 px wide | 25 mm wide |
| Symbol | 16 px (use `aircursor-symbol-favicon.svg` / small cut) | 6 mm |

## 4. Colour Palette

| Name | HEX | RGB | CMYK (approx.) | Pantone (approx.) | Role |
|---|---|---|---|---|---|
| Signal Teal | `#0D8A7E` | `13, 138, 126` | `85 / 12 / 48 / 5` | `3272 C` | Primary tracking aperture on light grounds |
| Obsidian Ink | `#111315` | `17, 19, 21` | `72 / 64 / 60 / 82` | `Black 6 C` | Cursor pointer, wordmark, and dark app-icon tile |
| Bright Mint | `#2DD4BF` | `45, 212, 191` | `66 / 0 / 34 / 0` | `3255 C` | Aperture accent on dark surfaces (`#111315`) |
| Pure White | `#FFFFFF` | `255, 255, 255` | `0 / 0 / 0 / 0` | `—` | Reversed cursor, dark-mode wordmark, monochrome dark |

- **Approved pairs**: Full colour (`#0D8A7E` + `#111315`) on white · Dark surface (`#2DD4BF` + `#FFFFFF`) on `#111315` · One-colour black on light · Thinned white (`aircursor-symbol-white.svg`) on dark/teal.

## 5. Typography

- **Logotype**: Custom geometric sans uppercase (`AIRCURSOR`), constructed directly as vector paths (no font dependency or licence required).
- **UI & Documentation**: System San Francisco (`SF Pro` / `-apple-system`) for native macOS consistency; `SF Mono` for technical readouts.

## 6. Misuse (Don'ts)

- Do not rotate, stretch, or skew the mark or separate the cursor from the aperture angle.
- Do not recolour outside the four approved tokens or add drop shadows, bevels, or gradients.
- Do not place the dark-ink version on dark backgrounds without switching to the `-on-dark` or `-white` artwork.
- Do not recreate the wordmark by typing in a stock font.

## 7. Delivery & Open Items

- **Verified**: All master SVGs audited at 99–100/100 (`svg_audit.py`); PNG and web/macOS icon variants rendered and visually inspected.
- **Open items**: Run a trademark / reverse-image check before public distribution; request CMYK/spot-colour drawdowns if producing physical print merchandise.
