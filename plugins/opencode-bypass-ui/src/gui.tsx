import { createSignal } from "solid-js"
import { Command, MenuItem, Plugin, Slot } from "@opencode/plugin/gui"
import { BypassActions } from "./ipc"

export default Plugin.define({
  i18n: {
    en: {
      "btn.reset": "Reset free limit",
      "btn.reset.desc": "Rotate WARP; keep this chat — use Continue after",
      "toast.done":
        "Reset done — stay on this chat, tap Continue, then keep talking.",
      "btn.wallpaper": "Wallpapers",
      "btn.wallpaper.desc": "Open wallpaper settings",
      "cmd.reset": "Reset free limit (WARP)",
      "cmd.wallpaper": "Change OpenCode wallpaper",
      "toast.working": "Running limit reset…",
    },
  },

  setup(ctx) {
    const bridge = () => ctx.main(BypassActions)
    const [busy, setBusy] = createSignal(false)

    async function runReset() {
      if (busy()) return
      setBusy(true)
      const pending = ctx.toast.show({
        variant: "loading",
        title: ctx.t("toast.working"),
        persistent: true,
      })
      try {
        const session = ctx.sessions.current()
        const result = await bridge().resetLimit({
          projectDirectory: session?.directory,
        })
        ctx.toast.show({
          variant: result.ok ? "success" : "error",
          title: result.message,
        })
      } catch (error) {
        const message = error instanceof Error ? error.message : String(error)
        ctx.toast.show({ variant: "error", title: message })
      } finally {
        pending.dismiss()
        setBusy(false)
      }
    }

    async function openWallpapers() {
      try {
        ctx.layout.settings("wallpaper")
        return
      } catch {
        /* backdrop settings page missing */
      }
      try {
        await ctx.commands.run("wallpaper.settings")
        return
      } catch {
        /* command not registered */
      }
      try {
        await ctx.commands.run("wallpaper.choose")
        return
      } catch {
        ctx.toast.show({
          variant: "error",
          title:
            "Wallpaper plugin not loaded — enable opencode-backdrop in Settings → Extensions → Plugins, then restart Desktop.",
        })
      }
    }

    const actionStrip = () => (
      <div
        style={{
          display: "flex",
          gap: "6px",
          "align-items": "center",
          "justify-content": "flex-end",
          padding: "4px 8px",
          width: "100%",
          "box-sizing": "border-box",
        }}
      >
        <ctx.ui.Button
          variant="ghost-muted"
          size="small"
          icon="refresh"
          disabled={busy()}
          busy={busy()}
          onClick={() => void runReset()}
        >
          {ctx.t("btn.reset")}
        </ctx.ui.Button>
        <ctx.ui.Button
          variant="ghost-muted"
          size="small"
          icon="image"
          onClick={() => void openWallpapers()}
        >
          {ctx.t("btn.wallpaper")}
        </ctx.ui.Button>
      </div>
    )

    ctx.add(Slot, { at: "window.bottom", order: 0, render: () => actionStrip() })

    ctx.add(Slot, {
      at: "session.panel.end",
      order: 5,
      render: () => (
        <div style={{ display: "flex", gap: "4px", "align-items": "center" }}>
          <ctx.ui.IconButton
            icon="refresh"
            label={ctx.t("btn.reset")}
            disabled={busy()}
            onClick={() => void runReset()}
          />
          <ctx.ui.IconButton
            icon="image"
            label={ctx.t("btn.wallpaper")}
            onClick={() => void openWallpapers()}
          />
        </div>
      ),
    })

    ctx.add(MenuItem, () => ({
      menu: "session.panel",
      id: "limit-reset",
      title: ctx.t("btn.reset"),
      description: ctx.t("btn.reset.desc"),
      icon: "refresh",
      order: 1,
      run: () => void runReset(),
    }))

    ctx.add(MenuItem, () => ({
      menu: "session.panel",
      id: "wallpapers",
      title: ctx.t("btn.wallpaper"),
      description: ctx.t("btn.wallpaper.desc"),
      icon: "image",
      order: 2,
      run: () => void openWallpapers(),
    }))

    ctx.add(Command, () => ({
      id: "reset-limit",
      title: ctx.t("cmd.reset"),
      description: ctx.t("btn.reset.desc"),
      keywords: "warp bypass limit free reset",
      group: ctx.t("btn.reset"),
      featured: true,
      slash: { name: "limit-reset" },
      run: () => void runReset(),
    }))

    ctx.add(Command, () => ({
      id: "wallpapers",
      title: ctx.t("cmd.wallpaper"),
      description: ctx.t("btn.wallpaper.desc"),
      keywords: "wallpaper background backdrop image",
      group: ctx.t("btn.wallpaper"),
      featured: true,
      slash: { name: "wallpaper-ui" },
      run: () => void openWallpapers(),
    }))
  },

  main(ctx) {
    const { spawn } = require("node:child_process") as typeof import("node:child_process")
    const { existsSync } = require("node:fs") as typeof import("node:fs")
    const { join } = require("node:path") as typeof import("node:path")

    function readBypassRoot(): string {
      const fromOpt = pluginOptionsBypassRoot()
      if (fromOpt && existsSync(fromOpt)) return fromOpt
      const fromEnv = process.env.OPENCODE_BYPASS_ROOT
      if (fromEnv && existsSync(fromEnv)) return fromEnv
      const guess = join(
        process.env.USERPROFILE || "",
        "OneDrive",
        "Desktop",
        "opencode bypass",
      )
      return guess
    }

    function pluginOptionsBypassRoot(): string | undefined {
      const raw = ctx.options as { bypassRoot?: unknown } | undefined
      return typeof raw?.bypassRoot === "string" ? raw.bypassRoot : undefined
    }

    function runPowerShell(
      scriptPath: string,
      inApp: boolean,
      projectDirectory?: string,
    ): Promise<{ ok: boolean; message: string }> {
      return new Promise((resolve) => {
        if (!existsSync(scriptPath)) {
          resolve({ ok: false, message: `Script not found: ${scriptPath}` })
          return
        }
        const windir = process.env.SystemRoot || "C:\\Windows"
        const ps = `${windir}\\System32\\WindowsPowerShell\\v1.0\\powershell.exe`
        const root = readBypassRoot()
        const args = [
          "-NoProfile",
          "-ExecutionPolicy",
          "Bypass",
          "-File",
          scriptPath,
        ]
        if (inApp) args.push("-InApp")
        if (projectDirectory) {
          args.push("-ProjectPath")
          args.push(projectDirectory)
        }
        const child = spawn(ps, args, {
          windowsHide: true,
          cwd: root,
          env: {
            ...process.env,
            OPENCODE_BYPASS_ROOT: root,
            ...(projectDirectory
              ? { OPENCODE_WORKSPACE_DIR: projectDirectory }
              : {}),
          },
        })
        let out = ""
        child.stdout?.on("data", (chunk: Buffer) => {
          out += chunk.toString()
        })
        child.stderr?.on("data", (chunk: Buffer) => {
          out += chunk.toString()
        })
        child.on("close", (code) => {
          const tail = out.split(/\r?\n/).filter(Boolean).slice(-3).join(" ")
          if (code === 0) {
            resolve({
              ok: true,
              message:
                tail ||
                "Reset done — stay on this chat, tap Continue, then keep talking.",
            })
          } else {
            resolve({
              ok: false,
              message:
                tail ||
                `Reset failed (exit ${code}). Run setup-opencode-unlimited.ps1 if opencode-unlimited is missing.`,
            })
          }
        })
      })
    }

    ctx.provide(BypassActions, {
      resetLimit: async (input) => {
        const root = readBypassRoot()
        const script = join(root, "reset-free-limit.ps1")
        return runPowerShell(script, true, input?.projectDirectory)
      },
      openWallpapers: async () => ({ ok: true, message: "Open Settings → Wallpapers" }),
    })
  },
})