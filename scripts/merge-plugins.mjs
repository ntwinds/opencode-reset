import { readFileSync, writeFileSync, existsSync, mkdirSync, copyFileSync } from "node:fs"
import { join } from "node:path"

const configDir = join(process.env.USERPROFILE, ".config", "opencode")
const configFile = join(configDir, "opencode.jsonc")
const bypassRoot = process.argv[2]?.replace(/\\/g, "/") || ""
const wallFolder = process.argv[3]?.replace(/\\/g, "/") || ""

const uiLine = `    { "package": "./plugins/opencode-bypass-ui", "options": { "bypassRoot": "${bypassRoot}" } }`
const backdropLine = `    { "package": "github:viralcodex/opencode-backdrop#v0.3.1", "options": { "folder": "${wallFolder}" } }`

if (!existsSync(configDir)) mkdirSync(configDir, { recursive: true })

let text = existsSync(configFile)
  ? readFileSync(configFile, "utf8")
  : `{\n  "$schema": "https://opencode.ai/config.json",\n  "plugins": []\n}`

if (!text.includes("opencode-bypass-ui")) {
  if (/"plugins"\s*:\s*\[/.test(text)) {
    text = text.replace(/"plugins"\s*:\s*\[/, `"plugins": [\n${uiLine},`)
  } else {
    text = text.replace(/\}\s*$/, `,\n  "plugins": [\n${uiLine}\n  ]\n}`)
  }
}

if (!text.includes("opencode-backdrop")) {
  if (/"plugins"\s*:\s*\[/.test(text)) {
    text = text.replace(/"plugins"\s*:\s*\[/, `"plugins": [\n${backdropLine},`)
  }
}

const backup = configFile + ".bak-" + Date.now()
if (existsSync(configFile)) copyFileSync(configFile, backup)
writeFileSync(configFile, text, "utf8")
console.log("Updated plugins in", configFile)
if (existsSync(configFile)) console.log("Backup:", backup)