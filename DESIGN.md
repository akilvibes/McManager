# DESIGN.md — McFiles Design System & Visual Source of Truth

> **Product:** **McFiles** *(Repository: [`akilvibes/McManager`](https://github.com/akilvibes/McManager))*  
> **Visual Baseline:** FileFlow Brand Design System (`docs/assets/brand/`, `docs/design_tokens.json`) + Owner Explorer References (`docs/assets/ux_ref_1_home_search_grid.png`, `docs/assets/ux_ref_2_details_transfer_preview.png`)  
> **Brand Personality:** *Clear. Capable. Calm. Modern. Dependable.*  
> **Tagline:** *Explore. Organise. Get more done.*

---

## 1. Visual Theme & Surface Philosophy
- **Layered atmospheric clarity:** The app icon carries subtle depth (layered blue folder / NVMe connector mark), while **actual UI chrome stays restrained and calm** — translucent native sidebar, hairline `1px` dividers, crisp white/elevated surfaces, zero heavy drop shadows, zero noisy gradients in working file lists.
- **Home First, Details Default:** Landing screen is **Home** (colorful Quick Access tiles + Recent Files — restrained, never cluttered). Every opened folder defaults to **Details** view with sortable columns and folders grouped first.
- **Dual Appearance + Dynamic Themes:** Full **Light** (default), **Dark**, and **System** appearance plus selectable accent themes (`Azure`, `Cyan`, `Purple`, `Emerald`, `Amber`, `Slate`).

---

## 2. Color Palette & Semantic Tokens (`docs/design_tokens.json`)

### Light Theme (Default)
| Token | HEX | Role |
| :--- | :--- | :--- |
| `accent` | `#007AFF` | Primary buttons, active tab indicator, selection ring, links |
| `accent-soft` | `#EAF3FF` | Selected row fill, active sidebar pill, Best Match highlight |
| `accent-secondary` | `#5AC8FA` | Secondary accents, MTP/device highlights |
| `purple` | `#AF52DE` | Optional accent (Pictures tile, Dynamic theme variant) |
| `success` | `#34C759` | APFS / NTFS RW ready, live transfer speed graph, synced badge |
| `warning` | `#FF9500` | NTFS RO, dirty/hibernated flag, MTP conflict warning |
| `danger` | `#FF3B30` | Unreadable SSD *"DO NOT INITIALIZE"*, permanent delete, errors |
| `text-primary` | `#1D1D1F` | Primary filenames, headings, toolbar labels |
| `text-secondary` | `#6E6E73` | Metadata, timestamps, sizes, breadcrumbs |
| `background` | `#F8F9FC` | Window chrome / canvas background |
| `surface` | `#FFFFFF` | Cards, content table, preview panel, menus |
| `divider` | `#E5E5EA` | Hairline separators |

### Dark Theme
| Token | HEX | Role |
| :--- | :--- | :--- |
| `background` | `#17181C` | Deep neutral window canvas |
| `surface` | `#22242A` | Content table, cards, sidebar |
| `elevated-surface` | `#2B2E36` | Context menus, floating Transfer Speed HUD, sheets |
| `text-primary` | `#F5F5F7` | Primary text |
| `text-secondary` | `#A1A1AA` | Metadata & muted labels |
| `divider` | `#383B44` | Hairline separators |
| `accent` | `#0A84FF` | Primary accent calibrated for dark contrast |

> **Accessibility Rule (WCAG 1.4.1):** Never communicate drive health, read-only state, selection, or errors by color alone — always pair with an icon and/or concise text badge (`NTFS RO`, `⚠ Needs Check`, `Selected`).

---

## 3. Typography (Apple Native — Never Bundle System Fonts)
- **Headings / Page Titles:** `SF Pro Display` Semibold (`24–28pt` page title, `15–18pt` section heading).
- **UI & Body:** `SF Pro Text` (`13–14pt` file names Regular/Medium, `11–12pt` metadata).
- **Labels & Badges:** `SF Pro Rounded` Medium/Semibold (pills, Quick Access tile labels).
- **Technical Values:** `SF Mono` with `monospacedDigit()` (`tabular-nums`) for sizes, transfer speeds, hashes, and POSIX paths.
- Always prefer Dynamic Type text styles on iOS/iPadOS.

---

## 4. Layout, Spacing & Elevation
- **Base grid:** `4pt` · Common rhythm: `8, 12, 16, 24, 32pt`.
- **Window anatomy (macOS & iPadOS):**
  1. **Top Tab Bar** (fused with traffic lights, folder favicon per tab, `+` button).
  2. **Command Toolbar** (`48pt` height): `+ New ▾ | Cut | Copy | Paste | Rename | Share | Delete | Sort ▾ | View ▾ | Properties | More ▾`.
  3. **Address / Breadcrumb Bar**: `← → ↑  [This Mac › … › Folder  ▾ ↻]  [Search <Folder> 🔍]`.
  4. **Left Sidebar** (`232pt` default, resizable `200–280pt`): Quick Access (pinned w/ pushpin icons), This Mac / Drives (capacity bar + FS badge), Android/MTP Devices, Cloud Services, Colored Tags, Trash.
  5. **Central Content Area**: Home Dashboard, Search Results, Details (`32pt` compact / `40–48pt` comfortable), Grid, List, Column, or Dual-Pane.
  6. **Right Preview & Properties Panel** (toggleable, resizable): Large thumbnail/Quick Look preview, metadata table, action buttons (`Open With`, `Quick Look`, `Properties`).
  7. **Bottom Status Bar**: Item count, selection count & byte total, toast status, active Transfer pill, volume free space, clickable Filesystem badge.
- **Radii:** `8pt` controls/inputs/buttons · `12pt` cards/tiles/sheets · capsule pills.
- **Context Menu:** Windows-11-style compact icon action strip at top (`Cut`, `Copy`, `Rename`, `Share`, `Delete`) + clean labeled actions below.
- **Floating Transfer HUD:** Compact elevated card showing item count, `From → To`, blue progress bar, **live green speed graph (`SwiftUI Canvas`)**, ETA, `Pause` / `Cancel`.

---

## 5. Iconography & Brand Marks
- **UI Icons:** Single consistent outline family (**SF Symbols**, outline/regular weight by default, filled only for active/selected indicators).
- **App Icon Variants (`docs/assets/mcfiles_official_app_icon.png` & `docs/assets/brand/brand-style-guide.png`):**
  - **Official App Icon (Owner Selected):** Three layered azure-to-cyan folders with subtle wave highlights inside a crisp frosted white macOS/iOS squircle — generated directly into `Apps/McFilesMac/Assets.xcassets/AppIcon.appiconset` (10 PNGs `16..1024`) and `Apps/McFilesiOS/Assets.xcassets/AppIcon.appiconset` (`1024x1024` RGB).
  - Earlier exploration archived at `docs/assets/mcfiles_app_icon.jpg` (dark NVMe concept).
  - Secondary flat/brand marks documented in `brand-style-guide.png`: Default, Filled, Monochrome, Dark Mode, Mark Only, Outline, Minimal.
- **Quick Access Tile Accents:** Documents (`#007AFF`), Pictures (`#AF52DE`), Downloads (`#34C759`), Music (`#FF9500`).

---

## 6. Interaction States & Motion
Every interactive control supports: **Default · Hover · Pressed · Focused (visible ring distinct from selection) · Selected (`accent-soft` + border/accent) · Disabled · Loading · Error**.
- Respect **Reduce Motion** (`@Environment(\.accessibilityReduceMotion)`).
- Keep transitions crisp (`120–180ms` ease-out); never animate large 100k-row list inserts.
- Never show dead buttons, fabricated speeds/ETAs, or silent failures.

---

## 7. Keyboard & Accessibility Baseline
- Full keyboard-only operation for core workflows (navigation, selection, rename, copy/move, search, Quick Look).
- VoiceOver labels & traits on every icon-only toolbar/context button.
- Dual shortcut presets kept in sync with `docs/KEYBOARD_SHORTCUTS.md` and `CommandRegistry.swift`:
  - **Native macOS (`macNative`):** `Return` rename, `⌘O` open, `⌘X/C/V` real cut/copy/paste, `⌘⌫` Trash, `⌘R` refresh, `⌘L`/`⌘⇧G` Omnibar, `Space` Quick Look, `⌘I` Get Info, `⌘⇧.` hidden files.
  - **Windows Explorer (`windowsExplorer`):** `F2` rename, `Return` open, `⌘X/C/V`, `Delete` Trash, `⇧Delete` permanent delete, `F5` refresh, `Alt+D` address bar, `F3` dual pane.
