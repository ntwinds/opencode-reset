# OpenCode Warp Bypass

Windows helper for **OpenCode Desktop** when the free message limit hits.

## What it does

1. Sends OpenCode traffic through **Cloudflare WARP** and rotates your egress when the quota is tied to an IPv6 block.
2. Uses **[opencode-unlimited](https://github.com/viralcodex/opencode-unlimited)** to clear stuck limit errors in the local DB (your chat text stays).
3. Installs a Desktop plugin with **Reset free limit** and **Wallpapers** in the UI.

After a reset, stay on the **same chat**, tap **Continue**, and keep talking.

## Features

- One-click **EXE** — install buttons + wallpapers
- **`--reset`** — WARP hop + limit clear without closing Desktop
- In-app **reset** button and `/limit-reset`
- Bundled static + live **wallpapers** (via opencode-backdrop)
- **`configure-warp-opencode.ps1`** — fixes PATH and WARP system mode on Windows

## Use

**Needs:** Windows 10/11, OpenCode Desktop, Cloudflare WARP, Node.js 22+.

1. Download `OpenCode-Warp-Bypass-win-x64.zip` from Releases, extract the folder.
2. Once: `.\setup-opencode-unlimited.ps1` then `.\configure-warp-opencode.ps1`
3. Run `OpenCode-Warp-Bypass.exe` → quit and reopen OpenCode.

| EXE | |
|-----|---|
| (no args) | Install UI plugin |
| `--reset` | Limit reset only |
| `--console` | Show log |

## Build

```powershell
.\build-exe.ps1 -Zip
```

Output: `dist\OpenCode-Warp-Bypass.exe` and `dist\OpenCode-Warp-Bypass-win-x64.zip`. Needs .NET 8 SDK + Node.js.

MIT — [LICENSE](LICENSE)