// SPDX-License-Identifier: MIT
import Foundation

/// Self-contained, zero-external-CDN Progressive Web App assets served by the
/// McFiles Mac Companion over the local network (`ADR-010`: $0 forever, zero expiry).
public enum LocalWebPWAAssets {
    /// Vector app icon used by Safari/Android "Add to Home Screen".
    public static let iconSVG: String = #"""
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 192 192" width="192" height="192">
      <defs>
        <linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
          <stop offset="0%" stop-color="#2563eb"/>
          <stop offset="100%" stop-color="#1d4ed8"/>
        </linearGradient>
        <linearGradient id="folder" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0%" stop-color="#93c5fd"/>
          <stop offset="100%" stop-color="#dbeafe"/>
        </linearGradient>
      </defs>
      <rect width="192" height="192" rx="42" fill="url(#bg)"/>
      <path d="M36 62c0-7.7 6.3-14 14-14h28c4.4 0 8.5 2.1 11.1 5.6l5.4 7.4H142c7.7 0 14 6.3 14 14v56c0 8.8-7.2 16-16 16H52c-8.8 0-16-7.2-16-16V62z" fill="url(#folder)"/>
      <path d="M36 78h120v53c0 8.8-7.2 16-16 16H52c-8.8 0-16-7.2-16-16V78z" fill="#eff6ff" fill-opacity="0.96"/>
      <circle cx="132" cy="112" r="24" fill="#1e40af"/>
      <path d="M122 114a14 14 0 0 1 20 0M126 119a8 8 0 0 1 12 0" fill="none" stroke="#ffffff" stroke-width="3.2" stroke-linecap="round"/>
      <circle cx="132" cy="124" r="2.6" fill="#ffffff"/>
    </svg>
    """#

    /// Web App Manifest for standalone Home Screen installation on iOS and Android.
    public static let manifestJSON: String = #"""
    {
      "name": "McManager Web Explorer",
      "short_name": "McManager",
      "description": "Zero-expiry local wireless file explorer for your Mac's drives.",
      "start_url": "/",
      "scope": "/",
      "display": "standalone",
      "orientation": "any",
      "background_color": "#0f172a",
      "theme_color": "#2563eb",
      "icons": [
        {
          "src": "/icon.svg",
          "sizes": "any",
          "type": "image/svg+xml",
          "purpose": "any maskable"
        }
      ]
    }
    """#

    /// Complete single-file HTML/CSS/JS Explorer PWA with zero external requests.
    public static let indexHTML: String = #"""
    <!DOCTYPE html>
    <html lang="en">
    <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
      <meta name="theme-color" content="#2563eb">
      <meta name="apple-mobile-web-app-capable" content="yes">
      <meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">
      <meta name="apple-mobile-web-app-title" content="McManager">
      <meta name="referrer" content="no-referrer">
      <title>McManager Web Explorer</title>
      <link rel="manifest" href="/manifest.webmanifest">
      <link rel="icon" type="image/svg+xml" href="/icon.svg">
      <link rel="apple-touch-icon" href="/icon.svg">
      <style>
        :root {
          color-scheme: light dark;
          --bg: #f4f6fa;
          --surface: #ffffff;
          --surface-alt: #f8fafc;
          --surface-hover: #eef2ff;
          --border: #e2e8f0;
          --text: #0f172a;
          --text-muted: #475569;
          --text-subtle: #64748b;
          --accent: #2563eb;
          --accent-hover: #1d4ed8;
          --accent-soft: #dbeafe;
          --danger: #dc2626;
          --danger-soft: #fee2e2;
          --ok: #15803d;
          --ok-soft: #dcfce7;
          --warn: #b45309;
          --warn-soft: #fef3c7;
          --radius: 12px;
          --radius-sm: 8px;
          --shadow: 0 1px 3px rgba(15, 23, 42, 0.08), 0 8px 24px rgba(15, 23, 42, 0.06);
          --safe-top: env(safe-area-inset-top, 0px);
          --safe-bottom: env(safe-area-inset-bottom, 0px);
          --safe-left: env(safe-area-inset-left, 0px);
          --safe-right: env(safe-area-inset-right, 0px);
        }

        @media (prefers-color-scheme: dark) {
          :root {
            --bg: #0b1120;
            --surface: #111827;
            --surface-alt: #172033;
            --surface-hover: #1e293b;
            --border: #263244;
            --text: #f1f5f9;
            --text-muted: #cbd5e1;
            --text-subtle: #94a3b8;
            --accent: #3b82f6;
            --accent-hover: #60a5fa;
            --accent-soft: rgba(59, 130, 246, 0.18);
            --danger: #f87171;
            --danger-soft: rgba(239, 68, 68, 0.18);
            --ok: #4ade80;
            --ok-soft: rgba(34, 197, 94, 0.16);
            --warn: #fbbf24;
            --warn-soft: rgba(245, 158, 11, 0.16);
            --shadow: 0 2px 6px rgba(0, 0, 0, 0.35), 0 12px 32px rgba(0, 0, 0, 0.45);
          }
        }

        :root[data-theme="light"] {
          color-scheme: light;
          --bg: #f4f6fa;
          --surface: #ffffff;
          --surface-alt: #f8fafc;
          --surface-hover: #eef2ff;
          --border: #e2e8f0;
          --text: #0f172a;
          --text-muted: #475569;
          --text-subtle: #64748b;
          --accent: #2563eb;
          --accent-hover: #1d4ed8;
          --accent-soft: #dbeafe;
          --danger: #dc2626;
          --danger-soft: #fee2e2;
          --ok: #15803d;
          --ok-soft: #dcfce7;
          --warn: #b45309;
          --warn-soft: #fef3c7;
        }

        :root[data-theme="dark"] {
          color-scheme: dark;
          --bg: #0b1120;
          --surface: #111827;
          --surface-alt: #172033;
          --surface-hover: #1e293b;
          --border: #263244;
          --text: #f1f5f9;
          --text-muted: #cbd5e1;
          --text-subtle: #94a3b8;
          --accent: #3b82f6;
          --accent-hover: #60a5fa;
          --accent-soft: rgba(59, 130, 246, 0.18);
          --danger: #f87171;
          --danger-soft: rgba(239, 68, 68, 0.18);
          --ok: #4ade80;
          --ok-soft: rgba(34, 197, 94, 0.16);
          --warn: #fbbf24;
          --warn-soft: rgba(245, 158, 11, 0.16);
        }

        * {
          box-sizing: border-box;
          -webkit-tap-highlight-color: transparent;
        }

        html, body {
          margin: 0;
          padding: 0;
          min-height: 100%;
          background: var(--bg);
          color: var(--text);
          font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI", system-ui, sans-serif;
          font-size: 15px;
          line-height: 1.4;
        }

        button, input, select {
          font: inherit;
          color: inherit;
        }

        .hidden { display: none !important; }

        .app-shell {
          min-height: 100dvh;
          display: flex;
          flex-direction: column;
          padding-bottom: calc(74px + var(--safe-bottom));
        }

        .topbar {
          position: sticky;
          top: 0;
          z-index: 20;
          background: var(--surface);
          border-bottom: 1px solid var(--border);
          padding: calc(10px + var(--safe-top)) calc(14px + var(--safe-right)) 10px calc(14px + var(--safe-left));
        }

        .topbar-row {
          display: flex;
          align-items: center;
          gap: 10px;
          max-width: 1120px;
          margin: 0 auto;
        }

        .brand {
          display: flex;
          align-items: center;
          gap: 9px;
          font-weight: 700;
          font-size: 16px;
          white-space: nowrap;
        }

        .brand img {
          width: 26px;
          height: 26px;
          border-radius: 7px;
        }

        .spacer { flex: 1; }

        .icon-btn {
          display: inline-flex;
          align-items: center;
          justify-content: center;
          gap: 6px;
          min-width: 38px;
          height: 38px;
          padding: 0 10px;
          border-radius: var(--radius-sm);
          border: 1px solid var(--border);
          background: var(--surface-alt);
          cursor: pointer;
          font-size: 13px;
          font-weight: 500;
          transition: background 0.12s ease, border-color 0.12s ease;
        }

        .icon-btn:hover { background: var(--surface-hover); }
        .icon-btn:active { transform: scale(0.97); }
        .icon-btn:disabled { opacity: 0.45; cursor: default; }

        .primary-btn {
          background: var(--accent);
          color: #fff;
          border: 1px solid transparent;
          border-radius: var(--radius-sm);
          padding: 10px 16px;
          font-weight: 600;
          cursor: pointer;
          display: inline-flex;
          align-items: center;
          justify-content: center;
          gap: 7px;
          min-height: 40px;
        }

        .primary-btn:hover { background: var(--accent-hover); }

        .danger-btn {
          background: var(--danger);
          color: #fff;
          border: 1px solid transparent;
          border-radius: var(--radius-sm);
          padding: 10px 16px;
          font-weight: 600;
          cursor: pointer;
          min-height: 40px;
        }

        .main-container {
          width: 100%;
          max-width: 1120px;
          margin: 0 auto;
          padding: 14px calc(14px + var(--safe-right)) 24px calc(14px + var(--safe-left));
          display: flex;
          flex-direction: column;
          gap: 12px;
        }

        .volume-strip {
          display: flex;
          gap: 8px;
          overflow-x: auto;
          padding-bottom: 4px;
          scrollbar-width: thin;
        }

        .volume-chip {
          flex: 0 0 auto;
          display: flex;
          flex-direction: column;
          gap: 4px;
          min-width: 158px;
          padding: 10px 12px;
          border-radius: var(--radius);
          border: 1px solid var(--border);
          background: var(--surface);
          cursor: pointer;
          text-align: left;
          transition: border-color 0.15s ease, background 0.15s ease;
        }

        .volume-chip.active {
          border-color: var(--accent);
          background: var(--accent-soft);
        }

        .volume-chip-top {
          display: flex;
          align-items: center;
          justify-content: space-between;
          gap: 8px;
          font-weight: 600;
          font-size: 14px;
        }

        .badge {
          display: inline-flex;
          align-items: center;
          padding: 2px 7px;
          border-radius: 999px;
          font-size: 11px;
          font-weight: 600;
          letter-spacing: 0.02em;
          background: var(--surface-alt);
          color: var(--text-muted);
          border: 1px solid var(--border);
        }

        .badge.rw { background: var(--ok-soft); color: var(--ok); border-color: transparent; }
        .badge.ro { background: var(--warn-soft); color: var(--warn); border-color: transparent; }

        .volume-meta {
          font-size: 11.5px;
          color: var(--text-subtle);
        }

        .meter {
          height: 4px;
          border-radius: 999px;
          background: var(--border);
          overflow: hidden;
        }

        .meter > span {
          display: block;
          height: 100%;
          background: var(--accent);
          border-radius: 999px;
        }

        .omnibar {
          background: var(--surface);
          border: 1px solid var(--border);
          border-radius: var(--radius);
          padding: 8px 10px;
          display: flex;
          flex-wrap: wrap;
          align-items: center;
          gap: 8px;
        }

        .breadcrumbs {
          display: flex;
          align-items: center;
          flex: 1 1 220px;
          min-width: 0;
          overflow-x: auto;
          gap: 2px;
          white-space: nowrap;
        }

        .crumb {
          background: transparent;
          border: none;
          padding: 6px 8px;
          border-radius: 6px;
          cursor: pointer;
          font-size: 13.5px;
          font-weight: 500;
          color: var(--text-muted);
        }

        .crumb:hover { background: var(--surface-hover); color: var(--text); }
        .crumb.current { color: var(--text); font-weight: 650; }
        .crumb-sep { color: var(--text-subtle); font-size: 12px; user-select: none; }

        .filter-row {
          display: flex;
          align-items: center;
          gap: 8px;
          flex-wrap: wrap;
        }

        .search-input {
          flex: 1 1 180px;
          min-width: 140px;
          height: 38px;
          padding: 0 12px;
          border-radius: var(--radius-sm);
          border: 1px solid var(--border);
          background: var(--surface-alt);
          font-size: 14px;
        }

        .search-input:focus {
          outline: 2px solid var(--accent);
          outline-offset: 1px;
        }

        .sort-select {
          height: 38px;
          padding: 0 10px;
          border-radius: var(--radius-sm);
          border: 1px solid var(--border);
          background: var(--surface-alt);
          font-size: 13px;
        }

        .file-card {
          background: var(--surface);
          border: 1px solid var(--border);
          border-radius: var(--radius);
          overflow: hidden;
          box-shadow: var(--shadow);
        }

        .file-header {
          display: none;
          grid-template-columns: minmax(0, 1fr) 150px 100px 116px;
          gap: 8px;
          padding: 9px 14px;
          font-size: 12px;
          font-weight: 600;
          color: var(--text-subtle);
          text-transform: uppercase;
          letter-spacing: 0.04em;
          background: var(--surface-alt);
          border-bottom: 1px solid var(--border);
        }

        .file-row {
          display: flex;
          align-items: center;
          gap: 12px;
          padding: 11px 14px;
          border-bottom: 1px solid var(--border);
          cursor: pointer;
          transition: background 0.1s ease;
        }

        .file-row:last-child { border-bottom: none; }
        .file-row:hover { background: var(--surface-hover); }

        .file-icon {
          flex: 0 0 36px;
          width: 36px;
          height: 36px;
          border-radius: 9px;
          display: flex;
          align-items: center;
          justify-content: center;
          background: var(--surface-alt);
          color: var(--text-muted);
        }

        .file-icon.dir { background: var(--accent-soft); color: var(--accent); }
        .file-icon.media { background: rgba(168, 85, 247, 0.14); color: #9333ea; }
        .file-icon.doc { background: var(--ok-soft); color: var(--ok); }

        .file-info {
          flex: 1 1 auto;
          min-width: 0;
        }

        .file-name {
          font-weight: 550;
          font-size: 14.5px;
          white-space: nowrap;
          overflow: hidden;
          text-overflow: ellipsis;
        }

        .file-sub {
          font-size: 12px;
          color: var(--text-subtle);
          display: flex;
          gap: 10px;
          margin-top: 2px;
        }

        .file-col-date, .file-col-size {
          display: none;
          font-size: 13px;
          color: var(--text-muted);
          white-space: nowrap;
        }

        .file-actions {
          display: flex;
          align-items: center;
          gap: 4px;
          flex: 0 0 auto;
        }

        .mini-btn {
          width: 34px;
          height: 34px;
          border-radius: 8px;
          border: 1px solid transparent;
          background: transparent;
          color: var(--text-muted);
          display: inline-flex;
          align-items: center;
          justify-content: center;
          cursor: pointer;
        }

        .mini-btn:hover { background: var(--surface-alt); border-color: var(--border); color: var(--text); }
        .mini-btn.danger:hover { background: var(--danger-soft); color: var(--danger); border-color: transparent; }

        .empty-state {
          padding: 46px 20px;
          text-align: center;
          color: var(--text-subtle);
        }

        .status-line {
          display: flex;
          align-items: center;
          justify-content: space-between;
          gap: 10px;
          font-size: 12.5px;
          color: var(--text-subtle);
          padding: 0 4px;
        }

        .bottom-bar {
          position: fixed;
          left: 0;
          right: 0;
          bottom: 0;
          z-index: 25;
          background: var(--surface);
          border-top: 1px solid var(--border);
          padding: 8px calc(12px + var(--safe-right)) calc(8px + var(--safe-bottom)) calc(12px + var(--safe-left));
        }

        .bottom-bar-inner {
          max-width: 1120px;
          margin: 0 auto;
          display: flex;
          align-items: center;
          justify-content: space-around;
          gap: 8px;
        }

        .bar-action {
          flex: 1;
          min-height: 44px;
          border-radius: 10px;
          border: 1px solid var(--border);
          background: var(--surface-alt);
          display: inline-flex;
          align-items: center;
          justify-content: center;
          gap: 6px;
          font-size: 13.5px;
          font-weight: 600;
          cursor: pointer;
        }

        .bar-action.accent {
          background: var(--accent);
          color: #fff;
          border-color: transparent;
        }

        .bar-action:disabled { opacity: 0.45; cursor: default; }

        .pair-wrap {
          min-height: 100dvh;
          display: flex;
          align-items: center;
          justify-content: center;
          padding: 20px;
        }

        .pair-card {
          width: 100%;
          max-width: 420px;
          background: var(--surface);
          border: 1px solid var(--border);
          border-radius: 18px;
          padding: 26px 22px;
          box-shadow: var(--shadow);
          display: flex;
          flex-direction: column;
          gap: 14px;
        }

        .pair-card h1 {
          margin: 0;
          font-size: 20px;
          letter-spacing: -0.02em;
        }

        .pair-card p {
          margin: 0;
          color: var(--text-muted);
          font-size: 14px;
        }

        .pair-input {
          width: 100%;
          height: 44px;
          border-radius: 10px;
          border: 1px solid var(--border);
          background: var(--surface-alt);
          padding: 0 12px;
          font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
          font-size: 13px;
        }

        .error-banner {
          background: var(--danger-soft);
          color: var(--danger);
          padding: 10px 12px;
          border-radius: 10px;
          font-size: 13px;
          font-weight: 500;
        }

        .modal-backdrop {
          position: fixed;
          inset: 0;
          z-index: 50;
          background: rgba(2, 6, 23, 0.68);
          display: flex;
          align-items: center;
          justify-content: center;
          padding: calc(16px + var(--safe-top)) 16px calc(16px + var(--safe-bottom));
        }

        .modal {
          width: 100%;
          max-width: 460px;
          background: var(--surface);
          border: 1px solid var(--border);
          border-radius: 16px;
          box-shadow: var(--shadow);
          overflow: hidden;
          display: flex;
          flex-direction: column;
          max-height: 90dvh;
        }

        .modal.wide { max-width: 920px; }

        .modal-header {
          display: flex;
          align-items: center;
          justify-content: space-between;
          gap: 10px;
          padding: 12px 16px;
          border-bottom: 1px solid var(--border);
        }

        .modal-title {
          font-weight: 650;
          font-size: 15px;
          overflow: hidden;
          text-overflow: ellipsis;
          white-space: nowrap;
        }

        .modal-body {
          padding: 16px;
          overflow: auto;
          display: flex;
          flex-direction: column;
          gap: 12px;
        }

        .modal-body.preview {
          padding: 0;
          background: #020617;
          align-items: center;
          justify-content: center;
          min-height: 220px;
        }

        .modal-body.preview img,
        .modal-body.preview video {
          max-width: 100%;
          max-height: 72dvh;
          display: block;
        }

        .modal-body.preview audio {
          width: min(460px, 92%);
          margin: 32px 0;
        }

        .modal-body.preview iframe {
          width: 100%;
          height: 72dvh;
          border: none;
          background: #fff;
        }

        .modal-body.preview pre {
          width: 100%;
          max-height: 72dvh;
          margin: 0;
          padding: 16px;
          overflow: auto;
          background: var(--surface);
          color: var(--text);
          font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
          font-size: 12.5px;
          line-height: 1.5;
          white-space: pre-wrap;
          word-break: break-word;
        }

        .modal-footer {
          display: flex;
          justify-content: flex-end;
          gap: 8px;
          padding: 12px 16px;
          border-top: 1px solid var(--border);
        }

        .toast {
          position: fixed;
          left: 50%;
          bottom: calc(76px + var(--safe-bottom));
          transform: translateX(-50%);
          z-index: 60;
          background: #0f172a;
          color: #f8fafc;
          padding: 9px 15px;
          border-radius: 999px;
          font-size: 13px;
          font-weight: 500;
          box-shadow: var(--shadow);
          max-width: calc(100vw - 32px);
          text-align: center;
        }

        @media (min-width: 720px) {
          .file-header { display: grid; }
          .file-row {
            display: grid;
            grid-template-columns: minmax(0, 1fr) 150px 100px 116px;
            gap: 8px;
            padding: 9px 14px;
          }
          .file-main {
            display: flex;
            align-items: center;
            gap: 11px;
            min-width: 0;
          }
          .file-sub { display: none; }
          .file-col-date, .file-col-size { display: block; }
          .file-actions { justify-content: flex-end; }
        }
      </style>
    </head>
    <body>
      <!-- Pairing Screen -->
      <section id="pair-view" class="pair-wrap hidden">
        <div class="pair-card">
          <div class="brand">
            <img src="/icon.svg" alt="McManager">
            <span>McManager Web Explorer</span>
          </div>
          <h1>Pair with Your Mac</h1>
          <p>Scan the QR code shown in McManager on your Mac, or paste the pairing token below to browse and stream your drives over local Wi-Fi.</p>
          <div id="pair-error" class="error-banner hidden"></div>
          <form id="pair-form" style="display:flex;flex-direction:column;gap:10px;">
            <input id="pair-token-input" class="pair-input" type="password" autocomplete="off" aria-label="Mac pairing token" placeholder="Paste 64-character pairing token" required>
            <button class="primary-btn" type="submit">Connect</button>
          </form>
          <p style="font-size:12px;color:var(--text-subtle);">Tip: Tap Share → Add to Home Screen in Safari for a zero-expiry app icon. Your token stays only in this session.</p>
        </div>
      </section>

      <!-- Main Explorer View -->
      <div id="app-view" class="app-shell hidden">
        <header class="topbar">
          <div class="topbar-row">
            <div class="brand">
              <img src="/icon.svg" alt="McManager">
              <span id="host-title">McManager</span>
            </div>
            <div class="spacer"></div>
            <button id="theme-btn" class="icon-btn" type="button" title="Toggle theme" aria-label="Toggle theme">Theme</button>
            <button id="disconnect-btn" class="icon-btn" type="button" title="Disconnect">Sign Out</button>
          </div>
        </header>

        <main class="main-container">
          <div id="volume-strip" class="volume-strip" role="tablist" aria-label="Shared drives"></div>

          <div class="omnibar">
            <button id="up-btn" class="icon-btn" type="button" title="Parent folder" aria-label="Up">Up</button>
            <nav id="breadcrumbs" class="breadcrumbs" aria-label="Folder path"></nav>
            <button id="refresh-btn" class="icon-btn" type="button" title="Refresh" aria-label="Refresh">Refresh</button>
          </div>

          <div class="filter-row">
            <input id="search-input" class="search-input" type="search" aria-label="Filter this folder" placeholder="Filter this folder...">
            <select id="sort-select" class="sort-select" aria-label="Sort order">
              <option value="name:asc">Name (A-Z)</option>
              <option value="name:desc">Name (Z-A)</option>
              <option value="modified:desc">Newest first</option>
              <option value="modified:asc">Oldest first</option>
              <option value="size:desc">Largest first</option>
              <option value="size:asc">Smallest first</option>
            </select>
            <button id="hidden-btn" class="icon-btn" type="button" title="Toggle hidden files">Hidden: Off</button>
          </div>

          <div id="error-banner" class="error-banner hidden"></div>

          <section class="file-card" aria-label="Directory contents">
            <div class="file-header">
              <div>Name</div>
              <div>Modified</div>
              <div>Size</div>
              <div style="text-align:right;">Actions</div>
            </div>
            <div id="file-list"></div>
          </section>

          <div class="status-line">
            <span id="status-count">0 items</span>
            <span id="status-volume"></span>
          </div>
        </main>

        <div class="bottom-bar">
          <div class="bottom-bar-inner">
            <button id="upload-btn" class="bar-action accent" type="button">Upload</button>
            <button id="mkdir-btn" class="bar-action" type="button">New Folder</button>
            <input id="upload-input" class="hidden" type="file" multiple>
          </div>
        </div>
      </div>

      <!-- Preview Modal -->
      <div id="preview-modal" class="modal-backdrop hidden" role="dialog" aria-modal="true">
        <div class="modal wide">
          <div class="modal-header">
            <div id="preview-title" class="modal-title">Preview</div>
            <div style="display:flex;gap:8px;align-items:center;">
              <a id="preview-download" class="icon-btn" download style="text-decoration:none;">Download</a>
              <button id="preview-close" class="icon-btn" type="button">Close</button>
            </div>
          </div>
          <div id="preview-body" class="modal-body preview"></div>
        </div>
      </div>

      <!-- Dialog Modal (mkdir / rename / delete confirm) -->
      <div id="dialog-modal" class="modal-backdrop hidden" role="dialog" aria-modal="true">
        <div class="modal">
          <div class="modal-header">
            <div id="dialog-title" class="modal-title">Action</div>
            <button id="dialog-cancel-x" class="icon-btn" type="button">Close</button>
          </div>
          <form id="dialog-form">
            <div class="modal-body">
              <p id="dialog-message" style="margin:0;color:var(--text-muted);font-size:14px;"></p>
              <input id="dialog-input" class="pair-input hidden" type="text" autocomplete="off">
            </div>
            <div class="modal-footer">
              <button id="dialog-cancel" class="icon-btn" type="button">Cancel</button>
              <button id="dialog-submit" class="primary-btn" type="submit">Confirm</button>
            </div>
          </form>
        </div>
      </div>

      <div id="toast" class="toast hidden" role="status" aria-live="polite"></div>

      <script>
        (function () {
          "use strict";

          var TOKEN_KEY = "mcfiles_token";
          var COOKIE_NAME = "mcfiles_token";
          var state = {
            token: "",
            volumes: [],
            volumeId: "",
            path: "",
            entries: [],
            search: "",
            sort: "name:asc",
            showHidden: false,
            toastTimer: null,
            dialogCallback: null
          };

          var el = {
            pairView: document.getElementById("pair-view"),
            pairForm: document.getElementById("pair-form"),
            pairInput: document.getElementById("pair-token-input"),
            pairError: document.getElementById("pair-error"),
            appView: document.getElementById("app-view"),
            hostTitle: document.getElementById("host-title"),
            themeBtn: document.getElementById("theme-btn"),
            disconnectBtn: document.getElementById("disconnect-btn"),
            volumeStrip: document.getElementById("volume-strip"),
            upBtn: document.getElementById("up-btn"),
            breadcrumbs: document.getElementById("breadcrumbs"),
            refreshBtn: document.getElementById("refresh-btn"),
            searchInput: document.getElementById("search-input"),
            sortSelect: document.getElementById("sort-select"),
            hiddenBtn: document.getElementById("hidden-btn"),
            errorBanner: document.getElementById("error-banner"),
            fileList: document.getElementById("file-list"),
            statusCount: document.getElementById("status-count"),
            statusVolume: document.getElementById("status-volume"),
            uploadBtn: document.getElementById("upload-btn"),
            uploadInput: document.getElementById("upload-input"),
            mkdirBtn: document.getElementById("mkdir-btn"),
            previewModal: document.getElementById("preview-modal"),
            previewTitle: document.getElementById("preview-title"),
            previewBody: document.getElementById("preview-body"),
            previewDownload: document.getElementById("preview-download"),
            previewClose: document.getElementById("preview-close"),
            dialogModal: document.getElementById("dialog-modal"),
            dialogTitle: document.getElementById("dialog-title"),
            dialogMessage: document.getElementById("dialog-message"),
            dialogInput: document.getElementById("dialog-input"),
            dialogForm: document.getElementById("dialog-form"),
            dialogSubmit: document.getElementById("dialog-submit"),
            dialogCancel: document.getElementById("dialog-cancel"),
            dialogCancelX: document.getElementById("dialog-cancel-x"),
            toast: document.getElementById("toast")
          };

          function setAuthCookie(token) {
            if (token) {
              document.cookie = COOKIE_NAME + "=" + encodeURIComponent(token) + "; Path=/; SameSite=Strict";
            } else {
              document.cookie = COOKIE_NAME + "=; Path=/; Max-Age=0; SameSite=Strict";
            }
          }

          function saveToken(token) {
            state.token = token;
            if (token) {
              try { sessionStorage.setItem(TOKEN_KEY, token); } catch (_) {}
            } else {
              try { sessionStorage.removeItem(TOKEN_KEY); } catch (_) {}
            }
            setAuthCookie(token);
          }

          function encodeQuery(obj) {
            return Object.keys(obj).map(function (key) {
              return encodeURIComponent(key) + "=" + encodeURIComponent(String(obj[key]));
            }).join("&");
          }

          function extractInitialToken() {
            var hashParams = new URLSearchParams(location.hash.replace(/^#/, ""));
            var queryParams = new URLSearchParams(location.search);
            var urlToken = hashParams.get("token") || queryParams.get("token");
            var hostName = hashParams.get("name") || queryParams.get("name");
            if (hostName) {
              el.hostTitle.textContent = hostName;
            }
            if (urlToken) {
              saveToken(urlToken);
              try { history.replaceState(null, "", location.pathname); } catch (_) {}
              return urlToken;
            }
            try {
              var stored = sessionStorage.getItem(TOKEN_KEY) || "";
              if (stored) {
                setAuthCookie(stored);
                return stored;
              }
            } catch (_) {}
            return "";
          }

          function showToast(message) {
            el.toast.textContent = message;
            el.toast.classList.remove("hidden");
            if (state.toastTimer) clearTimeout(state.toastTimer);
            state.toastTimer = setTimeout(function () {
              el.toast.classList.add("hidden");
            }, 2600);
          }

          function showError(message) {
            if (!message) {
              el.errorBanner.classList.add("hidden");
              el.errorBanner.textContent = "";
              return;
            }
            el.errorBanner.textContent = message;
            el.errorBanner.classList.remove("hidden");
          }

          function showPairView(errorMsg) {
            el.appView.classList.add("hidden");
            el.pairView.classList.remove("hidden");
            if (errorMsg) {
              el.pairError.textContent = errorMsg;
              el.pairError.classList.remove("hidden");
            } else {
              el.pairError.classList.add("hidden");
            }
          }

          function showAppView() {
            el.pairView.classList.add("hidden");
            el.appView.classList.remove("hidden");
          }

          async function apiFetch(url, options) {
            var opts = options ? Object.assign({}, options) : {};
            var headers = new Headers(opts.headers || {});
            if (state.token) {
              headers.set("Authorization", "Bearer " + state.token);
            }
            opts.headers = headers;
            var res = await fetch(url, opts);
            if (res.status === 401) {
              saveToken("");
              showPairView("Session expired or invalid pairing token. Please pair again.");
              throw new Error("Unauthorized");
            }
            return res;
          }

          async function parseJSONResponse(res, fallbackMsg) {
            var text = await res.text();
            var data = {};
            if (text) {
              try {
                data = JSON.parse(text);
              } catch (_) {
                if (!res.ok) {
                  throw new Error(fallbackMsg + " (HTTP " + res.status + ")");
                }
                throw new Error(fallbackMsg);
              }
            }
            if (!res.ok) {
              throw new Error((data && data.error) || fallbackMsg + " (HTTP " + res.status + ")");
            }
            return data;
          }

          function formatBytes(bytes) {
            if (typeof bytes !== "number" || !isFinite(bytes) || bytes < 0) return "--";
            if (bytes === 0) return "0 B";
            var units = ["B", "KB", "MB", "GB", "TB"];
            var idx = Math.min(units.length - 1, Math.floor(Math.log(bytes) / Math.log(1024)));
            var val = bytes / Math.pow(1024, idx);
            return (idx === 0 ? val.toFixed(0) : val.toFixed(val >= 100 ? 0 : 1)) + " " + units[idx];
          }

          function formatDate(iso) {
            if (!iso) return "--";
            var d = new Date(iso);
            if (isNaN(d.getTime())) return "--";
            return d.toLocaleDateString(undefined, { month: "short", day: "numeric", year: "numeric" });
          }

          function currentVolume() {
            for (var i = 0; i < state.volumes.length; i++) {
              if (state.volumes[i].id === state.volumeId) return state.volumes[i];
            }
            return null;
          }

          function updateWritableControls() {
            var vol = currentVolume();
            var locked = !vol || Boolean(vol.isReadOnly);
            el.uploadBtn.disabled = locked;
            el.mkdirBtn.disabled = locked;
            if (vol) {
              var freeLabel = vol.totalBytes > 0 ? (" · " + formatBytes(vol.freeBytes) + " free") : "";
              el.statusVolume.textContent = vol.filesystem + (vol.isReadOnly ? " (RO)" : " (RW)") + freeLabel;
            } else {
              el.statusVolume.textContent = "";
            }
          }

          function renderVolumes() {
            el.volumeStrip.innerHTML = "";
            state.volumes.forEach(function (vol) {
              var btn = document.createElement("button");
              btn.type = "button";
              var isSelected = vol.id === state.volumeId;
              btn.className = "volume-chip" + (isSelected ? " active" : "");
              btn.setAttribute("role", "tab");
              btn.setAttribute("aria-selected", isSelected ? "true" : "false");

              var top = document.createElement("div");
              top.className = "volume-chip-top";
              var title = document.createElement("span");
              title.textContent = vol.name;
              var badge = document.createElement("span");
              badge.className = "badge " + (vol.isReadOnly ? "ro" : "rw");
              badge.textContent = vol.filesystem + (vol.isReadOnly ? " RO" : "");
              top.appendChild(title);
              top.appendChild(badge);
              btn.appendChild(top);

              if (vol.totalBytes > 0) {
                var used = Math.max(0, vol.totalBytes - vol.freeBytes);
                var pct = Math.min(100, Math.round((used / vol.totalBytes) * 100));
                var meter = document.createElement("div");
                meter.className = "meter";
                var fill = document.createElement("span");
                fill.style.width = pct + "%";
                meter.appendChild(fill);
                btn.appendChild(meter);

                var meta = document.createElement("div");
                meta.className = "volume-meta";
                meta.textContent = formatBytes(vol.freeBytes) + " free of " + formatBytes(vol.totalBytes);
                btn.appendChild(meta);
              } else {
                var meta2 = document.createElement("div");
                meta2.className = "volume-meta";
                meta2.textContent = vol.isReadOnly ? "Read-only" : "Read / Write";
                btn.appendChild(meta2);
              }

              btn.addEventListener("click", function () {
                if (state.volumeId !== vol.id || state.path !== "") {
                  state.volumeId = vol.id;
                  state.path = "";
                  renderVolumes();
                  loadDirectory();
                }
              });

              el.volumeStrip.appendChild(btn);
            });
            updateWritableControls();
          }

          function renderBreadcrumbs() {
            el.breadcrumbs.innerHTML = "";
            var vol = currentVolume();
            var rootName = vol ? vol.name : "Root";

            var rootBtn = document.createElement("button");
            rootBtn.type = "button";
            rootBtn.className = "crumb" + (!state.path ? " current" : "");
            rootBtn.textContent = rootName;
            rootBtn.addEventListener("click", function () {
              state.path = "";
              loadDirectory();
            });
            el.breadcrumbs.appendChild(rootBtn);

            var parts = state.path ? state.path.split("/").filter(Boolean) : [];
            var accum = [];
            parts.forEach(function (part, idx) {
              var sep = document.createElement("span");
              sep.className = "crumb-sep";
              sep.textContent = "›";
              el.breadcrumbs.appendChild(sep);

              accum.push(part);
              var targetPath = accum.join("/");
              var btn = document.createElement("button");
              btn.type = "button";
              btn.className = "crumb" + (idx === parts.length - 1 ? " current" : "");
              btn.textContent = part;
              btn.addEventListener("click", function () {
                state.path = targetPath;
                loadDirectory();
              });
              el.breadcrumbs.appendChild(btn);
            });

            el.upBtn.disabled = !state.path;
          }

          function makeIconSVG(kind) {
            var ns = "http://www.w3.org/2000/svg";
            var svg = document.createElementNS(ns, "svg");
            svg.setAttribute("width", "19");
            svg.setAttribute("height", "19");
            svg.setAttribute("viewBox", "0 0 24 24");
            svg.setAttribute("fill", "none");
            svg.setAttribute("stroke", "currentColor");
            svg.setAttribute("stroke-width", "1.9");
            svg.setAttribute("stroke-linecap", "round");
            svg.setAttribute("stroke-linejoin", "round");
            var path = document.createElementNS(ns, "path");
            if (kind === "dir") {
              path.setAttribute("d", "M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z");
            } else if (kind === "media") {
              path.setAttribute("d", "M4 6a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2z M10 9l5 3-5 3z");
            } else {
              path.setAttribute("d", "M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z M14 2v6h6");
            }
            svg.appendChild(path);
            return svg;
          }

          function classifyEntry(entry) {
            if (entry.isDirectory) return "dir";
            var mime = entry.mimeType || "";
            if (mime.indexOf("image/") === 0 || mime.indexOf("video/") === 0 || mime.indexOf("audio/") === 0) {
              return "media";
            }
            if (mime === "application/pdf" || mime.indexOf("text/") === 0) {
              return "doc";
            }
            return "file";
          }

          function sortedFilteredEntries() {
            var q = state.search.trim().toLowerCase();
            var filtered = state.entries.filter(function (item) {
              return !q || item.name.toLowerCase().indexOf(q) !== -1;
            });

            var parts = state.sort.split(":");
            var field = parts[0];
            var dir = parts[1] === "desc" ? -1 : 1;

            filtered.sort(function (a, b) {
              if (a.isDirectory !== b.isDirectory) {
                return a.isDirectory ? -1 : 1;
              }
              var cmp = 0;
              if (field === "size") {
                cmp = (a.sizeBytes || 0) - (b.sizeBytes || 0);
              } else if (field === "modified") {
                cmp = (Date.parse(a.modifiedAt || "") || 0) - (Date.parse(b.modifiedAt || "") || 0);
              } else {
                cmp = a.name.localeCompare(b.name, undefined, { numeric: true, sensitivity: "base" });
              }
              if (cmp === 0) {
                cmp = a.name.localeCompare(b.name, undefined, { numeric: true, sensitivity: "base" });
              }
              return cmp * dir;
            });
            return filtered;
          }

          function downloadURLFor(entry, inline) {
            return "/api/download?" + encodeQuery({
              volume: state.volumeId,
              path: entry.relativePath,
              inline: inline ? "1" : "0"
            });
          }

          function renderEntries() {
            var list = sortedFilteredEntries();
            el.fileList.innerHTML = "";
            el.statusCount.textContent = list.length + (list.length === 1 ? " item" : " items");

            if (list.length === 0) {
              var empty = document.createElement("div");
              empty.className = "empty-state";
              empty.textContent = state.search ? "No matching items in this folder." : "This folder is empty.";
              el.fileList.appendChild(empty);
              return;
            }

            var vol = currentVolume();
            var readOnly = !vol || Boolean(vol.isReadOnly);

            list.forEach(function (entry) {
              var row = document.createElement("div");
              row.className = "file-row";

              var main = document.createElement("div");
              main.className = "file-main";
              main.style.display = "flex";
              main.style.alignItems = "center";
              main.style.gap = "11px";
              main.style.minWidth = "0";
              main.style.flex = "1";

              var kind = classifyEntry(entry);
              var iconWrap = document.createElement("div");
              iconWrap.className = "file-icon " + kind;
              iconWrap.appendChild(makeIconSVG(kind));

              var info = document.createElement("div");
              info.className = "file-info";

              var name = document.createElement("div");
              name.className = "file-name";
              name.textContent = entry.name;

              var sub = document.createElement("div");
              sub.className = "file-sub";
              var subSize = document.createElement("span");
              subSize.textContent = entry.isDirectory ? "Folder" : formatBytes(entry.sizeBytes);
              var subDate = document.createElement("span");
              subDate.textContent = formatDate(entry.modifiedAt);
              sub.appendChild(subSize);
              sub.appendChild(subDate);

              info.appendChild(name);
              info.appendChild(sub);
              main.appendChild(iconWrap);
              main.appendChild(info);

              var colDate = document.createElement("div");
              colDate.className = "file-col-date";
              colDate.textContent = formatDate(entry.modifiedAt);

              var colSize = document.createElement("div");
              colSize.className = "file-col-size";
              colSize.textContent = entry.isDirectory ? "--" : formatBytes(entry.sizeBytes);

              var actions = document.createElement("div");
              actions.className = "file-actions";

              if (!entry.isDirectory) {
                var dlBtn = document.createElement("a");
                dlBtn.className = "mini-btn";
                dlBtn.href = downloadURLFor(entry, false);
                dlBtn.setAttribute("download", entry.name);
                dlBtn.title = "Download";
                dlBtn.setAttribute("aria-label", "Download " + entry.name);
                dlBtn.textContent = "↓";
                dlBtn.style.textDecoration = "none";
                dlBtn.addEventListener("click", function (ev) { ev.stopPropagation(); });
                actions.appendChild(dlBtn);
              }

              if (!readOnly) {
                var renBtn = document.createElement("button");
                renBtn.type = "button";
                renBtn.className = "mini-btn";
                renBtn.title = "Rename";
                renBtn.setAttribute("aria-label", "Rename " + entry.name);
                renBtn.textContent = "✎";
                renBtn.addEventListener("click", function (ev) {
                  ev.stopPropagation();
                  openRenameDialog(entry);
                });
                actions.appendChild(renBtn);

                var delBtn = document.createElement("button");
                delBtn.type = "button";
                delBtn.className = "mini-btn danger";
                delBtn.title = "Delete";
                delBtn.setAttribute("aria-label", "Delete " + entry.name);
                delBtn.textContent = "×";
                delBtn.addEventListener("click", function (ev) {
                  ev.stopPropagation();
                  openDeleteDialog(entry);
                });
                actions.appendChild(delBtn);
              }

              row.addEventListener("click", function () {
                if (entry.isDirectory) {
                  state.path = entry.relativePath;
                  loadDirectory();
                } else {
                  openPreview(entry);
                }
              });

              row.appendChild(main);
              row.appendChild(colDate);
              row.appendChild(colSize);
              row.appendChild(actions);
              el.fileList.appendChild(row);
            });
          }

          async function loadVolumes() {
            showError("");
            var res = await apiFetch("/api/volumes");
            var data = await parseJSONResponse(res, "Failed to load shared drives.");
            if (data.hostName) {
              el.hostTitle.textContent = data.hostName;
            }
            state.volumes = data.volumes || [];
            if (state.volumes.length > 0 && !currentVolume()) {
              state.volumeId = state.volumes[0].id;
              state.path = "";
            }
            renderVolumes();
            if (state.volumeId) {
              await loadDirectory();
            } else {
              renderEntries();
            }
          }

          async function loadDirectory() {
            if (!state.volumeId) return;
            showError("");
            renderBreadcrumbs();
            try {
              var query = encodeQuery({
                volume: state.volumeId,
                path: state.path,
                hidden: state.showHidden ? "1" : "0"
              });
              var res = await apiFetch("/api/list?" + query);
              var data = await parseJSONResponse(res, "Could not read folder.");
              state.entries = data.entries || [];
              renderEntries();
            } catch (err) {
              if (err && err.message !== "Unauthorized") {
                showError(err.message || "Network error while listing folder.");
              }
            }
          }

          function closePreview() {
            el.previewModal.classList.add("hidden");
            el.previewBody.innerHTML = "";
          }

          async function openPreview(entry) {
            var mime = entry.mimeType || "application/octet-stream";
            var inlineURL = downloadURLFor(entry, true);
            var dlURL = downloadURLFor(entry, false);
            el.previewTitle.textContent = entry.name;
            el.previewDownload.href = dlURL;
            el.previewDownload.setAttribute("download", entry.name);
            el.previewBody.innerHTML = "";
            el.previewModal.classList.remove("hidden");

            if (mime.indexOf("image/") === 0) {
              var img = document.createElement("img");
              img.src = inlineURL;
              img.alt = entry.name;
              el.previewBody.appendChild(img);
            } else if (mime.indexOf("video/") === 0) {
              var video = document.createElement("video");
              video.src = inlineURL;
              video.controls = true;
              video.playsInline = true;
              video.preload = "metadata";
              el.previewBody.appendChild(video);
            } else if (mime.indexOf("audio/") === 0) {
              var audio = document.createElement("audio");
              audio.src = inlineURL;
              audio.controls = true;
              el.previewBody.appendChild(audio);
            } else if (mime === "application/pdf") {
              var frame = document.createElement("iframe");
              frame.src = inlineURL;
              frame.title = entry.name;
              el.previewBody.appendChild(frame);
            } else if (mime.indexOf("text/") === 0 || mime === "application/json" || mime === "application/xml") {
              var pre = document.createElement("pre");
              pre.textContent = "Loading...";
              el.previewBody.appendChild(pre);
              try {
                var res = await apiFetch(inlineURL);
                if (!res.ok) throw new Error("Failed to load file preview.");
                var text = await res.text();
                pre.textContent = text.slice(0, 200000);
              } catch (err) {
                pre.textContent = err.message || "Preview unavailable.";
              }
            } else {
              var msg = document.createElement("div");
              msg.className = "empty-state";
              msg.style.color = "#e2e8f0";
              msg.textContent = "Inline preview is not available for this file type (" + mime + "). Use Download to save it.";
              el.previewBody.appendChild(msg);
            }
          }

          function openDialog(opts) {
            el.dialogTitle.textContent = opts.title;
            el.dialogMessage.textContent = opts.message || "";
            el.dialogSubmit.textContent = opts.submitLabel || "Confirm";
            el.dialogSubmit.className = opts.danger ? "danger-btn" : "primary-btn";
            if (opts.input) {
              el.dialogInput.classList.remove("hidden");
              el.dialogInput.value = opts.initialValue || "";
              el.dialogInput.placeholder = opts.placeholder || "";
              el.dialogInput.required = true;
            } else {
              el.dialogInput.classList.add("hidden");
              el.dialogInput.required = false;
            }
            state.dialogCallback = opts.onSubmit;
            el.dialogModal.classList.remove("hidden");
            if (opts.input) {
              setTimeout(function () { el.dialogInput.focus(); el.dialogInput.select(); }, 30);
            }
          }

          function closeDialog() {
            el.dialogModal.classList.add("hidden");
            state.dialogCallback = null;
          }

          function openMkdirDialog() {
            openDialog({
              title: "New Folder",
              message: "Create a folder inside the current directory.",
              input: true,
              placeholder: "Folder name",
              submitLabel: "Create",
              onSubmit: async function (name) {
                var res = await apiFetch("/api/mkdir", {
                  method: "POST",
                  headers: { "Content-Type": "application/json" },
                  body: JSON.stringify({ volume: state.volumeId, path: state.path, name: name.trim() })
                });
                var data = await res.json();
                if (!res.ok) throw new Error(data.error || "Could not create folder.");
                showToast("Folder created");
                await loadDirectory();
              }
            });
          }

          function openRenameDialog(entry) {
            openDialog({
              title: "Rename Item",
              message: "Enter a new name for " + entry.name,
              input: true,
              initialValue: entry.name,
              submitLabel: "Rename",
              onSubmit: async function (newName) {
                var res = await apiFetch("/api/rename", {
                  method: "POST",
                  headers: { "Content-Type": "application/json" },
                  body: JSON.stringify({ volume: state.volumeId, path: entry.relativePath, newName: newName.trim() })
                });
                var data = await res.json();
                if (!res.ok) throw new Error(data.error || "Could not rename item.");
                showToast("Renamed");
                await loadDirectory();
              }
            });
          }

          function openDeleteDialog(entry) {
            openDialog({
              title: "Delete Permanently",
              message: "Delete \"" + entry.name + "\" from your Mac's drive? This cannot be undone.",
              input: false,
              submitLabel: "Delete",
              danger: true,
              onSubmit: async function () {
                var query = encodeQuery({ volume: state.volumeId, path: entry.relativePath });
                var res = await apiFetch("/api/delete?" + query, { method: "DELETE" });
                var data = await res.json();
                if (!res.ok) throw new Error(data.error || "Could not delete item.");
                showToast("Deleted");
                await loadDirectory();
              }
            });
          }

          async function uploadFiles(files) {
            if (!files || files.length === 0) return;
            for (var i = 0; i < files.length; i++) {
              var file = files[i];
              showToast("Uploading " + file.name + " (" + (i + 1) + "/" + files.length + ")...");
              var query = encodeQuery({
                volume: state.volumeId,
                path: state.path,
                name: file.name
              });
              try {
                var res = await apiFetch("/api/upload?" + query, {
                  method: "POST",
                  headers: { "Content-Type": file.type || "application/octet-stream" },
                  body: file
                });
                var data = await res.json();
                if (!res.ok) {
                  throw new Error(data.error || "Upload failed for " + file.name);
                }
              } catch (err) {
                if (err && err.message !== "Unauthorized") {
                  showError(err.message || "Upload failed.");
                }
                return;
              }
            }
            showToast(files.length === 1 ? "Upload complete" : "Uploaded " + files.length + " files");
            el.uploadInput.value = "";
            await loadDirectory();
          }

          // Wire events
          el.pairForm.addEventListener("submit", async function (ev) {
            ev.preventDefault();
            var token = el.pairInput.value.trim();
            if (!token) return;
            saveToken(token);
            try {
              showAppView();
              await loadVolumes();
            } catch (err) {
              if (err && err.message !== "Unauthorized") {
                showPairView(err.message || "Could not connect to Mac Companion.");
              }
            }
          });

          el.disconnectBtn.addEventListener("click", function () {
            saveToken("");
            state.volumes = [];
            state.entries = [];
            el.pairInput.value = "";
            showPairView("");
          });

          el.themeBtn.addEventListener("click", function () {
            var current = document.documentElement.getAttribute("data-theme");
            var next = current === "dark" ? "light" : (current === "light" ? "" : "dark");
            if (next) {
              document.documentElement.setAttribute("data-theme", next);
              el.themeBtn.textContent = next === "dark" ? "Dark" : "Light";
            } else {
              document.documentElement.removeAttribute("data-theme");
              el.themeBtn.textContent = "Theme";
            }
          });

          el.upBtn.addEventListener("click", function () {
            if (!state.path) return;
            var parts = state.path.split("/").filter(Boolean);
            parts.pop();
            state.path = parts.join("/");
            loadDirectory();
          });

          el.refreshBtn.addEventListener("click", function () { loadDirectory(); });
          el.searchInput.addEventListener("input", function () {
            state.search = el.searchInput.value;
            renderEntries();
          });
          el.sortSelect.addEventListener("change", function () {
            state.sort = el.sortSelect.value;
            renderEntries();
          });
          el.hiddenBtn.addEventListener("click", function () {
            state.showHidden = !state.showHidden;
            el.hiddenBtn.textContent = "Hidden: " + (state.showHidden ? "On" : "Off");
            loadDirectory();
          });

          el.uploadBtn.addEventListener("click", function () { el.uploadInput.click(); });
          el.uploadInput.addEventListener("change", function () { uploadFiles(el.uploadInput.files); });
          el.mkdirBtn.addEventListener("click", openMkdirDialog);

          el.previewClose.addEventListener("click", closePreview);
          el.previewModal.addEventListener("click", function (ev) {
            if (ev.target === el.previewModal) closePreview();
          });

          el.dialogCancel.addEventListener("click", closeDialog);
          el.dialogCancelX.addEventListener("click", closeDialog);
          el.dialogModal.addEventListener("click", function (ev) {
            if (ev.target === el.dialogModal) closeDialog();
          });
          el.dialogForm.addEventListener("submit", async function (ev) {
            ev.preventDefault();
            var cb = state.dialogCallback;
            if (!cb) return;
            try {
              await cb(el.dialogInput.value);
              closeDialog();
            } catch (err) {
              closeDialog();
              if (err && err.message !== "Unauthorized") {
                showError(err.message || "Operation failed.");
              }
            }
          });

          document.addEventListener("keydown", function (ev) {
            if (ev.key === "Escape") {
              if (!el.previewModal.classList.contains("hidden")) closePreview();
              if (!el.dialogModal.classList.contains("hidden")) closeDialog();
            }
          });

          // Boot
          var token = extractInitialToken();
          if (token) {
            showAppView();
            loadVolumes().catch(function (err) {
              if (err && err.message !== "Unauthorized") {
                showError(err.message || "Failed to connect.");
              }
            });
          } else {
            showPairView("");
          }
        })();
      </script>
    </body>
    </html>
    """#
}
