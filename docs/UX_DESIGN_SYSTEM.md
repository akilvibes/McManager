# McFiles UX Design System & Interaction Spec

> **Design Goal:** Zero learning curve for someone coming from Windows File Explorer, while looking and feeling **unmistakably native** on macOS and iOS/iPadOS.

---

## 1. Visual Design Principles & Approved References

Anchored directly to the owner's two visual references archived in `docs/assets/`:
- **[`ux_ref_1_home_search_grid.png`](assets/ux_ref_1_home_search_grid.png)** — **Home landing screen** (colorful Quick Access tiles w/ item counts + Recent Files), **Search Results** (`All Types` / `Last 30 Days` / `Any Size` filter pills + Best Match card), **Grid view** (rounded thumbnails w/ checkmark ring), and **Right Preview & Information panel**.
- **[`ux_ref_2_details_transfer_preview.png`](assets/ux_ref_2_details_transfer_preview.png)** — **Chrome/Win11 tab bar** fused with macOS traffic lights, single-row **Command Toolbar** (`+ New ▾`, Cut, Copy, Paste, Rename, Share, Delete, Sort, View, Properties, More), **Breadcrumb Address Bar** below toolbar + inline search, **Pinned Sidebar** (pushpins, This Mac, Cloud Services, colored Tags), **Details view** (`Tags` pill column + **icon-strip right-click menu**), **floating green live Transfer Speed Graph card**, and **Right Preview & Properties panel**.

1. **Home First, Power Immediately:** App lands on **Home** (Quick Access tiles + Recent Files) for zero clutter; every opened folder defaults to **Details** view with sortable columns and folders grouped first.
2. **Calm Chrome, Clear Content:** Native sidebar translucency, hairline dividers, Dark/Light mode + customizable accent themes (*Azure, Midnight Slate, Emerald, Amber, Graphite*).
3. **Filesystem Visibility Without Fear:** Color-coded pills (`APFS`, `exFAT`, `NTFS RO`, `NTFS RW`, `MTP`, `⚠`) so users instantly understand drive state.
4. **Progressive Disclosure:** Single pane by default; Dual-Pane, Storage Usage Visualizer, Duplicate Finder, Preview Panel, and Command Palette are one click away.
5. **Respect Accessibility & Motion:** Full VoiceOver descriptions, keyboard-only operability, Dynamic Type on iOS, WCAG 2.1 AA contrast, and Reduce Motion support.

---

## 2. macOS Main Window Wireframe (Single-Pane Default)

```text
┌──────────────────────────────────────────────────────────────────────────────┐
│ ● ● ●  [ Tab: Projects × ] [ Tab: WD Elements (NTFS) × ] [ + ]   [⌘K Search] │
├──────────────────────────────────────────────────────────────────────────────┤
│  ←   →   ↑   ↻  │  💻 This Mac › SSD-Work › Projects › 2026      │ 🔍 Filter │
├──────────────────────────────────────────────────────────────────────────────┤
│ [ + New ▾ ]  ✂ Cut  ⧉ Copy  📋 Paste  ✎ Rename  🗑 Delete │ Sort▾  View▾ │ ◫ ▤ │
├──────────────────┬───────────────────────────────────────────────────────────┤
│ ⚠ Drive Doctor   │  Samsung T7 (exFAT) failed to mount safely —              │
│   1 drive needs  │  Dirty bit detected.  [ Inspect Safely ]  [ Dismiss ]     │
│   attention      ├─────────────────────────┬────────────┬──────────┬─────────┤
├──────────────────┤ Name                  ▲ │ Modified   │ Type     │ Size    │
│ QUICK ACCESS     ├─────────────────────────┼────────────┼──────────┼─────────┤
│ ★ Desktop        │ 📁 Designs              │ Today 10:12│ Folder   │ --      │
│ ★ Downloads      │ 📁 Footage              │ Dec 29     │ Folder   │ --      │
│ ★ Documents      │ 📁 Scripts              │ Dec 24     │ Folder   │ --      │
│                  │ 🖼 hero-banner.png      │ Today 10:40│ PNG Image│ 4.2 MB  │
│ THIS MAC         │ 📄 SPEC.md              │ Today 09:55│ Markdown │ 48 KB   │
│ ⌂ Home           │ 🎬 demo-cut.mov         │ Dec 28     │ Movie    │ 1.8 GB  │
│ ▦ Applications   │ 🗜 backup.zip           │ Dec 20     │ Archive  │ 312 MB  │
│                  │                         │            │          │         │
│ DRIVES           │  (Folders always first  │            │          │         │
│ ▰ Mac HD   210G  │   natural numeric sort) │            │          │         │
│ ▰ WD NTFS [RO]   │                         │            │          │         │
│ ▰ T7 SSD  [⚠]    │                         │            │          │         │
│                  │                         │            │          │         │
│ NETWORK & CLOUD  │                         │            │          │         │
│ ☁ iCloud Drive   │                         │            │          │         │
│ ⇄ Home NAS (SMB) │                         │            │          │         │
│                  │                         │            │          │         │
│ TAGS / TRASH     │                         │            │          │         │
│ 🗑 Trash         │                         │            │          │         │
├──────────────────┴─────────────────────────┴────────────┴──────────┴─────────┤
│ 7 items  ·  1 selected (4.2 MB)   │  APFS · 210.4 GB free  │ ↗ Copying 1 (62%)│
└───────────────────────────────────┴────────────────────────┴─────────────────┘
```

### Dual-Pane Mode (`⌘⇧D` / `F3`)
Splits the central file area cleanly 50/50 with a draggable divider. The **active pane** displays a subtle accent border at the top of its header bar and drives the shared Toolbar & Status Bar. Drag-and-drop works seamlessly across panes, tabs, and sidebar roots.

### Drive Doctor Sheet (Non-Destructive Diagnostic Flow)
- **Header:** Drive icon, physical model/name (e.g., *WD My Passport 2 TB · USB 3.0*), plain-English status badge (*Read-Only: Windows Fast Startup Detected* or *Unmounted: exFAT Dirty Bit*).
- **Diagnostic Checklist:** Step-by-step green/amber/red rows (Link & Power · Partition Map · Filesystem Signature · Dirty/Mount State · Permissions · SMART).
- **Recommended Safe Action Card:** Primary safe button (e.g., **Mount Read-Only & Rescue Files** or **Run Safe Dry-Run Check**) + secondary expandable **Why This Happened** explanation.
- **Explicit Safety Callout:** Never suggests "Initialize / Format" unless the user explicitly enters *Copy-Off & Convert Wizard*.

---

## 3. Adaptive iOS & iPadOS Layouts

### iPhone (Compact Width)
```text
┌──────────────────────────────────┐
│  9:41                       🔋   │
│  ‹ Drives    WD NTFS (via Mac)   │
│  [🔍 Search or filter folder…]   │
├──────────────────────────────────┤
│  ℹ Browsing wirelessly via       │
│    Akilesh's MacBook Pro (LAN)   │
├──────────────────────────────────┤
│  📁 Photos 2026              ›   │
│  📁 Taxes                    ›   │
│  📄 passport-scan.pdf   2.1 MB   │
│  🎬 trip-reel.mov       412 MB   │
├──────────────────────────────────┤
│  [ + New ]  [ Select ]  [ ⋯ ]    │  ← Sticky thumb-friendly bar
└──────────────────────────────────┘
```
- **Swipe Right:** Pin / Share. **Swipe Left:** Rename / Copy / Delete.
- **Long Press:** Full context menu with Quick Look preview, Cut, Copy, Move, Info.
- **If an NTFS USB-C drive is plugged directly into iPhone:** Friendly card explains *"iOS cannot write directly to NTFS drives. Tip: Plug this drive into your Mac running McFiles to browse & edit from your iPhone wirelessly, or convert to exFAT."*

### iPadOS (Regular Width)
- Full `NavigationSplitView` sidebar (Locations, USB-C Drives, Mac Companion, Servers, Favorites).
- Optional **Split Dual-Pane** toolbar toggle.
- Full hardware keyboard shortcut parity with macOS.

---

## 4. Keyboard Shortcut Matrix (**Native macOS Default** vs Optional Windows Preset)

> Visual layout, menus, toolbar, Omnibar, folder-first sorting, and real Cut/Paste **replicate Windows File Explorer**. Default keyboard shortcuts stay **native to macOS** (upgrading Finder with true `⌘X`/`⌘V` move and `⌘L` Omnibar).

| Action | **McFiles Default (Native macOS)** | Optional Windows Preset | Legacy Finder Behavior |
| :--- | :--- | :--- | :--- |
| **Rename selected item** | **`Return`** | `F2` | `Return` |
| **Open selected item** | **`⌘O` / `⌘↓`** | `Return` / `Enter` | `⌘O` |
| **Focus Address Bar (Omnibar)** | **`⌘L` / `⌘⇧G`** | `Alt+D` / `⌘L` | `⌘⇧G` only (modal) |
| **Cut files (real move)** | **`⌘X`** *(ghosts items!)* | `⌘X` *(ghosts items!)* | Not supported! |
| **Copy / Paste** | **`⌘C` / `⌘V`** | `⌘C` / `⌘V` | `⌘C` / `⌘V` |
| **Undo / Redo** | **`⌘Z` / `⌘⇧Z`** | `⌘Z` / `⌘⇧Z` | Limited `⌘Z` |
| **Move to Trash** | **`⌘Delete`** | `Delete` | `⌘Delete` |
| **Permanent Delete (with confirm)** | **`⌥⌘Delete`** | `⇧Delete` | `⌥⌘Delete` |
| **New Folder / New File** | **`⌘⇧N` / `⌘⌥N`** | `⌘⇧N` / `⌘⌥N` | `⌘⇧N` only |
| **Back / Forward / Up** | **`⌘[` / `⌘]` / `⌘↑`** | `Alt+←` / `Alt+→` / `Alt+↑` | `⌘[` / `⌘]` / `⌘↑` |
| **Refresh Directory** | **`⌘R`** | `F5` | None |
| **Quick Look Preview** | **`Space`** | `Space` | `Space` |
| **Toggle Preview Pane** | **`⌥⌘P`** *(or `⌘P`)* | `Alt+P` / `⌘P` | `⇧⌘P` |
| **Toggle Dual-Pane** | **`⌘⇧D`** | `F3` / `⌘⇧D` | Not supported! |
| **Command Palette** | **`⌘⇧P` / `⌘K`** | `⌘⇧P` / `⌘K` | Not supported! |
| **Search / Filter** | **`⌘F`** | `⌘F` | `⌘F` |
| **Show / Hide Hidden Files** | **`⌘⇧.`** | `⌘⇧.` | `⌘⇧.` |
| **Properties / Get Info** | **`⌘I`** | `Alt+Return` / `⌘I` | `⌘I` |
| **New Tab / Close Tab / Reopen** | **`⌘T` / `⌘W` / `⌘⇧T`** | `⌘T` / `⌘W` / `⌘⇧T` | `⌘T` / `⌘W` |
| **Copy POSIX Path** | **`⌥⌘C`** | `⌘⇧C` | `⌥⌘C` |
| **Open in Terminal** | **`⌘⇧'`** | `⌘⇧'` | Not built in |
