# Changelog

All notable changes to this configuration are documented here.

---

## [3.5] — 2026-12-20

### Fixed
- `scripts/update-squid-ads.sh` — the HaGeZi list was rewritten **in place**, with no check before
  `squid -k reconfigure` (a truncated or empty download would have silently weakened or disabled ad blocking). It is
  now checked against the `# Number of entries` header (refused if the header is missing), written to `.new`,
  swapped atomically (previous list kept as `.prev`), validated with `squid -k parse` before `reconfigure`, and put
  back on failure. `set -euo pipefail`, temporary file via `mktemp`, quoted heredoc; a summary line goes to the journal.
- `systemd-units/update-squid-ads.service` — no longer started **at boot** (its `[Install]` section had created a
  `multi-user.target.wants` link): it ran before the local resolver answered and failed 9 boots out of 10. Timer only.
- `systemd-units/squid.service.d/squid-z-rock.conf` — openSUSE's `initialize_cache_if_needed.sh` tests for
  `<cache_dir>/00` (ufs layout), which never exists with a rock store, so `squid -z` ran at **every** start (~16 s).
  The drop-in runs `squid -z` only when the rock database is missing.
- `acl/README.md` — rewritten: it still described the pgl.yoyo.org list replaced in May 2026.

### Added
- Drop-ins in service, now versioned: `systemd-units/update-squid-ads.service.d/` (`ordre-dns.conf`, `override.conf`,
  `limite-relances.conf`) and `systemd-units/squid.service.d/limits.conf`.

---

## [3.4] — 2026-07-24

> ⚠️ Committed on 2026-12-20, after the rock migration of 2026-09-21 (commit 98e1de9): `rebuild-squid-cache.sh` targets the
> diskd `swap.state` crash loop and is obsolete with the rock store — kept for history.

### Added
- `scripts/rebuild-squid-cache.sh` — recreate a corrupted Squid cache directory. Fixes the
  crash loop where workers abort with signal 6 (assertion in `Store::Controller::peekAtLocal`
  during `RebuildState`) on a corrupted `swap.state`, making the proxy port hang while direct
  networking and DNS stay healthy. Preserves the corrupted cache as evidence (never deletes),
  and runs `restorecon` so the recreated dir gets `squid_cache_t` (mandatory on SELinux).
- README "Troubleshooting" section documenting the symptom, cause, fix, SELinux gotcha,
  verification, and rollback.

### Notes
- Root cause of the corruption not yet determined; the daily `squid -k rotate` (logrotate)
  amplifies the loop once the store is broken but is not itself the corrupter. Watch for
  recurrence. First observed 2026-07-24 (863 aborts accumulated since 2026-06-20); disk I/O
  was clean.

---

## [3.3] — 2026-04-30

### Added
- ACL `google_admin_ui` (`analytics.google.com`, `tagmanager.google.com`,
  `search.google.com`, `.clients6.google.com`) — whitelist for Google admin tools
  (Search Console, Google Analytics admin UI, Tag Manager admin UI)
- `http_access allow google_admin_ui` placed before `http_access deny CONNECT ads_block`
  — ensures admin UIs reach the upstream Google servers even though the same domains
  may appear in the ad-block list

### Changed
- ACL `yoyo_ads` renamed to `ads_block` — reflects current source list (HaGeZi PRO++,
  not Peter Lowe / pgl.yoyo.org)
- ACL source path: `/etc/squid/acl/pgl_yoyo.domains` → `/etc/squid/acl/hagezi_pro.domains`
- Ad blocking source updated: pgl.yoyo.org (~3,500 domains) → HaGeZi PRO++ (~233,600 domains)
  — significantly broader coverage

### Notes
- Trackers blocked at DNS level (`www.google-analytics.com`, `googletagmanager.com`,
  `doubleclick.net`, …) remain fully blocked — see
  [unbound-tumbleweed-config](https://github.com/crisis1er/unbound-tumbleweed-config)
- Whitelist scope is intentionally narrow: only first-party admin UIs are unblocked,
  third-party tracker beacons stay blocked via DNS

---

## [3.2] — 2026-04-18

### Security
- Added `acl URN proto URN` + `http_access deny URN` — mitigation CVE-2025-54574 (heap buffer overflow RCE via URN)
- Added `acl HTTP_TRACE method TRACE` + `http_access deny HTTP_TRACE` — blocks HTTP TRACE method (XST prevention)
- Both deny rules placed after all `http_access allow` entries — AI/web traffic unaffected
- Removed redundant `cachemgr_passwd` directive — access already restricted via `http_access allow localhost manager` + `http_access deny manager`

### Changed
- Removed `acl gopher_proto proto GOPHER` — Gopher protocol removed from Squid 7.4
- Updated Squid version reference: 6.x → 7.4

---

## [3.1] — 2026-04-13

### Security
- Restricted `squid.conf` permissions to `640` (root:root) — prevents world-readable access to proxy configuration (Lynis SQD-3613)

---

## [3.0] — 2026-04-04

### Added
- ACLs: `ai_zml` (.z.ai), `ai_kimi` (.kimi.ai .moonshot.cn .moonshot.ai)
- ACLs: `vpn_nordvpn` (.nordvpn.com .nordvpn.net) — NordVPN browser extension support
- ACLs: `dev_github` (.github.com .githubusercontent.com .githubassets.com)
- Streaming: extended `streaming_twitch` with full CDN (.twitchscdn.net .jtvnw.net)
- WebSocket (`CONNECT`) support for ZML and Kimi AI services
- `refresh_pattern` for `.iso` and `.img` files (cache up to 1 year)
- Delay pools: ISO/image downloads throttled to 10 MB/s (burst 20 MB)
- `cache deny` entries for ai_zml and ai_kimi

### Changed
- `pipeline_prefetch` set to 0 (was 128) — prevents head-of-line blocking on multi-worker setup
- Removed unused ACL `0.0.0.1-0.255.255.255` (non-standard range, leftover from Squid defaults)

---

## [2.0] — 2026-03-14

### Added
- Initial production configuration
- 4-worker setup with `diskd` cache (1 GB) and `cache_mem` 512 MB per worker
- Full header anonymization (forwarded_for, via, User-Agent replacement)
- Ad blocking via pgl.yoyo.org domain list
- AI services: ChatGPT, Copilot, Gemini, Claude, Perplexity, DeepSeek, Qwen, Grok
- Streaming: YouTube, Twitch, Netflix, Vimeo
- TLS hardening: PROFILE=SYSTEM cipher, NO_SSLv3/TLSv1/TLSv1.1
- DNS via local Unbound (127.0.0.1)
- DoH local endpoint (doh.lan) passthrough
- `collapsed_forwarding on` for concurrent request deduplication
- `cache_replacement_policy heap LFUDA`
