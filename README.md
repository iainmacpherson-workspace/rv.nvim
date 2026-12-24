# rv for Neovim

This plugin shows an [rv](https://github.com/iainmacpherson-workspace/rv-core) review in your Neovim buffers.

![Old text, new text and a comment in a buffer](doc/review.png)

## Install

You need Neovim 0.11 or later, and Go. The folder that Go uses for programs, usually `~/go/bin`, must be in your `PATH`.

1. Add this plugin with lazy.nvim, which then also installs rv:

   ```lua
   {
     "iainmacpherson-workspace/rv.nvim",
     lazy = false, -- the plugin must run when the agent stops
     opts = {},
   }
   ```

   With a different plugin manager, run `nvim -l build.lua` in the folder of the plugin after each install and update.

2. Add the settings for your agent. The README of rv tells you how.
3. Map your keys. `:help rv-keys` has an example that you can copy.
4. Start Neovim again and run `:checkhealth rv`. It tells you if something is missing.

## Use

Start Neovim and your agent in the folder of your project. When the agent stops, Neovim tells you, and your buffers show the review. `:help rv` describes the rest.

## Tests

Run the tests with `nvim -l tests/run.lua`. They use the `rv` in your `PATH`. To use a different one, write its path in the environment variable `RV`.
