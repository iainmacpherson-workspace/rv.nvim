# rv for Neovim

This plugin shows an [rv](https://github.com/iainmacpherson-workspace/rv-core) review in your Neovim buffers.

![Old text, new text and a comment in a buffer](doc/review.png)

## Install

You need Neovim 0.11 or later.

1. Install rv. Its README tells you how.
2. Add this plugin, for example with lazy.nvim:

   ```lua
   {
     "iainmacpherson-workspace/rv.nvim",
     lazy = false, -- the plugin must run when the agent stops
     opts = {},
   }
   ```

3. Map your keys. `:help rv-keys` has an example that you can copy.
4. Start Neovim again and run `:checkhealth rv`. It tells you if something is missing.

## Use

Start Neovim and Claude Code in the folder of your project. When the agent stops, Neovim tells you, and your buffers show the review. `:help rv` describes the rest.

## Tests

Run the tests with `nvim -l tests/run.lua`. They use the `rv` in your `PATH`. To use a different one, write its path in the environment variable `RV`.
