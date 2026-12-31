# `kalm` CLI contract (GUI ↔ engine)

The GUI never edits files or system settings itself. It runs the bundled CLI
`Kalm.app/Contents/Helpers/kalm` (override for development: env `KALM_CLI=/path/to/executable`).
Exit code 0 = ok. On failure the CLI prints one human-readable line on stderr.

| Command | Meaning |
|---|---|
| `kalm status --json` | Full state, see below. Always exits 0 and is fast (< 1 s). Poll every 3 s while a window/menu is open, 15 s otherwise. |
| `kalm setup` | First-time install or repair. Shows the macOS administrator prompt itself. May take minutes (waits for the user). Exit 3 = user cancelled the prompt. |
| `kalm uninstall` | Restores network settings, removes the certificate, helper and agents (administrator prompt). Exit 3 = cancelled. Does not delete the .app bundle. After success the GUI should offer to move the app to the Trash and quit. |
| `kalm set enabled on\|off` | Master switch. |
| `kalm set country main\|backup\|off` | Method 1. |
| `kalm set adfit main\|backup\|off` | Method 2. |
| `kalm set auto-include on\|off` | Newly found KakaoTalk apps are protected automatically. |
| `kalm set launch-at-login on\|off` | Menu bar app starts at login (blocking engine always does). |
| `kalm app enable\|disable <app path>` | Turn protection on/off for a listed app. |
| `kalm app add <app path>` | Add an app that was not detected (renamed copies). Fails if it is not an .app bundle. |
| `kalm app remove <app path>` | Remove a manually added app. |
| `kalm apply-all` | Re-apply the PAC to every network service. No password. |
| `kalm restart` | Restart the engine. |
| `kalm logs` | Last engine log lines (plain text). |

## `status --json`

```json
{
  "version": "1.0.0",
  "setup": "ready",
  "setup_problems": [],
  "engine_running": true,
  "enabled": true,
  "launch_at_login": true,
  "auto_include": true,
  "methods": {"country": "main", "adfit": "backup"},
  "networks": {"total": 11, "missing": [], "conflicts": []},
  "totals": {"country_rewrites": 3, "ads_blocked": 12},
  "apps": [
    {
      "path": "/Applications/KakaoTalk.app",
      "name": "KakaoTalk",
      "bundle_id": "com.kakao.KakaoTalkMac",
      "version": "26.5.0",
      "enabled": true,
      "manual": false,
      "missing": false,
      "running": true,
      "country_rewrites": 0,
      "ads_blocked": 0,
      "last_login": "2026-12-31T12:24:00+09:00",
      "state": "needs_relaunch"
    }
  ]
}
```

- `setup`: `none` (never installed), `partial` (something is missing → offer repair), `ready`.
- `setup_problems`: subset of `certificate`, `pac`, `helper`, `engine`.
- `networks.conflicts`: services that already use another proxy (company network, other tools). Kalm leaves them alone.
- `apps[].state`: `protected` (working), `needs_relaunch` (enabled, but the app logged in before the
  current settings; quit and reopen it), `waiting` (enabled, app not running, nothing seen yet), `off`.
- `last_login` may be `null`. `missing` = the .app no longer exists at that path.

## Method roles

- `country` rewrites the country in the login response, so KakaoTalk itself does not create ads.
  Takes effect at the next login (reopen the app).
- `adfit` answers requests to the ad servers with an empty response. Takes effect immediately; an empty banner may remain.
- `main` = always active. `backup` = only for apps where the other method did not do the job.
  `off` = never. If the other method is `off`, `backup` behaves like `main`.
- Both `off` = nothing is blocked; the GUI must say so.
