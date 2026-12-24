# rv for Neovim

This plugin shows an [rv](https://github.com/iainmacpherson-workspace/rv-core) review in your Neovim buffers.

![Old text, new text and a comment in a buffer](doc/review.png)

## Install

You need:

- Neovim 0.11 or later.
- [Go](https://go.dev/doc/install), which builds the program `rv`. The folder that Go uses for programs, usually `~/go/bin`, must be in your `PATH`.

1. Add the plugin with lazy.nvim, which then also installs `rv`:

   ```lua
   {
     "iainmacpherson-workspace/rv.nvim",
     lazy = false, -- the plugin must run when the agent stops
     opts = {},
   }
   ```

   With a different plugin manager, run `nvim -l build.lua` in the folder of the plugin after each install and update.

   If only rv has an update, run `:Lazy build rv.nvim` to install it.

2. Add these settings for Claude Code to `~/.claude/settings.json`. If the file already has `permissions` or `hooks`, add the new entries to them.

   ```json
   {
     "permissions": { "allow": ["Read(~/.local/state/rv/**)"] },
     "hooks": {
       "PreToolUse": [
         { "matcher": "Edit|Write",
           "hooks": [{ "type": "command", "command": "rv", "args": ["hook", "claude"] }] }
       ],
       "Stop": [
         { "hooks": [{ "type": "command", "command": "rv", "args": ["hook", "claude"],
                       "asyncRewake": true, "timeout": 86400 }] }
       ],
       "SessionStart": [{ "hooks": [{ "type": "command", "command": "rv", "args": ["hook", "claude"] }] }],
       "UserPromptSubmit": [{ "hooks": [{ "type": "command", "command": "rv", "args": ["hook", "claude"] }] }],
       "Interrupt": [{ "hooks": [{ "type": "command", "command": "rv", "args": ["hook", "claude"] }] }],
       "StopFailure": [{ "hooks": [{ "type": "command", "command": "rv", "args": ["hook", "claude"] }] }],
       "SessionEnd": [{ "hooks": [{ "type": "command", "command": "rv", "args": ["hook", "claude"] }] }]
     }
   }
   ```

   On Windows, change the permission rule to `Read(~/AppData/Local/rv/**)`. This rule lets the agent read your feedback.

3. Map your keys. `:help rv-keys` has an example that you can copy.
4. Start Neovim and Claude Code again.
5. Run `:checkhealth rv` in Neovim. It tells you if something is missing.

## Use

Start Neovim and your agent in the folder of your project. When the agent stops, Neovim tells you, and your buffers show the review. `:help rv` describes the rest.

## Tests

Run the tests with `nvim -l tests/run.lua`. They use the `rv` in your `PATH`. To use a different one, write its path in the environment variable `RV`.
