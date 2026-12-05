import { Schema } from "effect"
import { Ipc } from "@opencode/plugin/gui"

export const BypassActions = Ipc.define({
  id: "opencode-bypass-ui.actions",
  methods: {
    resetLimit: {
      input: Schema.Struct({
        projectDirectory: Schema.optional(Schema.String),
      }),
      output: Schema.Struct({
        ok: Schema.Boolean,
        message: Schema.String,
      }),
    },
    openWallpapers: {
      output: Schema.Struct({
        ok: Schema.Boolean,
        message: Schema.String,
      }),
    },
  },
})