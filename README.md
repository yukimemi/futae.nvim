<p align="center"><img src="assets/logo.svg" alt="futae" width="400"></p>

# futae.nvim (二重)

A file tree for Neovim, run by [futae](https://github.com/yukimemi/futae).

![futae.nvim: open, rename, copy, trash and undo in the tree](vhs/demo.gif)

Neovim only draws the tree and handles the keys. Reading directories, copying, trashing and undoing happen in a futae process beside it, by the same rules as in futae itself: existing files are never overwritten, copies get their real name only once they are complete, and `u` brings things back.

## Install

Neovim 0.11 or later, and [futae](https://github.com/yukimemi/futae) 0.9.0 or later on `PATH`.

Optional: a [Nerd Font](https://www.nerdfonts.com/) for the icons, and [nvim-web-devicons](https://github.com/nvim-tree/nvim-web-devicons) for those of files. Without the plugin only directories have one. Without a Nerd Font, set `icons = false`.

With [rvpm](https://github.com/yukimemi/rvpm) (recommended):

```sh
rvpm add nvim-tree/nvim-web-devicons # optional
rvpm add yukimemi/futae.nvim --on-cmd '/^Futae.*$/'
```

Or in `config.toml`:

```toml
[[plugins]]
url = "https://github.com/nvim-tree/nvim-web-devicons"

[[plugins]]
url = "https://github.com/yukimemi/futae.nvim"
on_cmd = ["/^Futae.*$/"]
depends = ["nvim-web-devicons"] # optional, as the entry above
```

No `setup()` call is required. To change the [defaults](#configure), add `setup` (rvpm 3.48.0 or later), e.g. `setup = { side = "right" }`.

Keys that open the tree go in the plugin's `init.lua` hook (`rvpm edit yukimemi/futae.nvim --init`):

```lua
vim.keymap.set("n", "<up>", "<cmd>FutaeToggle<cr>", { desc = "File tree" })
vim.keymap.set("n", "<s-up>", "<cmd>FutaeFloat<cr>", { desc = "Floating file tree" })
vim.keymap.set("n", "<s-down>", "<cmd>FutaePanes<cr>", { desc = "Two file trees" })
vim.keymap.set("n", "<c-up>", "<cmd>FutaeResume<cr>", { desc = "File tree as it was left" })
```

Or with [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
  "yukimemi/futae.nvim",
  dependencies = { "nvim-tree/nvim-web-devicons" }, -- optional
  opts = {},
  cmd = { "Futae", "FutaeToggle", "FutaeFloat", "FutaePanes", "FutaeResume" },
  keys = {
    { "<up>", "<cmd>FutaeToggle<cr>", desc = "File tree" },
    { "<s-up>", "<cmd>FutaeFloat<cr>", desc = "Floating file tree" },
    { "<s-down>", "<cmd>FutaePanes<cr>", desc = "Two file trees" },
    { "<c-up>", "<cmd>FutaeResume<cr>", desc = "File tree as it was left" },
  },
}
```

- `:Futae [dir]` shows the tree of a directory, by default the working directory, and goes to the current file.
- `:FutaeToggle` does that, or closes the tree.
- `:FutaeFloat` does the same in a floating window. It closes when a file is opened from it.
- `:FutaePanes` shows two trees side by side in floating windows, or closes them: the working directory on the left, and on the right what was there last. `:FutaePanes [left] [right]` shows other directories. They close when a file is opened.
- `:FutaeResume` shows the tree or the two panes as they were left, or closes them.

## Keys

| Key | |
|---|---|
| `<CR>` `l` | Open the file or directory |
| `h` | Close the directory, or the one around the cursor |
| `<C-x>` `<C-v>` `<C-t>` | Open in a split, a vertical split, a tab |
| `<BS>` `.` | Go up a directory, make this one the root |
| `a` `cw` | Create (a trailing `/` makes a directory), rename |
| `R` | Edit all names in place |
| `D` | Move to the trash |
| `yy` `dd` `p` | Copy, cut, paste |
| `yp` `yn` `yd` | Copy the full path, the name, or the path of the directory it is in to the clipboard |
| `<Space>` `<Esc>` | Mark, clear the marks |
| `u` `<C-c>` | Undo, cancel the running file operation |
| `za` `<C-l>` | Show hidden files, read again |
| `gx` | Open with the default program |
| `q` `?` | Close, show these keys |

With two panes, as in futae:

| Key | |
|---|---|
| `<Tab>` | Go to the other pane |
| `gc` `gm` | Copy or move to the other pane |
| `go` | Show this directory in the other pane |

`gc` and `gm` put files where `p` would in the other pane: next to its cursor, or into the directory it is on if that is open. What was picked up with `yy` or `dd` can be pasted in any of the trees, and `u` undoes the last operation of all of them.

`yy`, `dd`, `yp`, `yn`, `yd`, `gc`, `gm` and `D` act on the marked files, on a visual range, or on the file under the cursor. `yp` and `yn` copy a line for each, `yd` one for each different directory. New and pasted files go next to the cursor, or into the directory it is on if that is open.

`R` turns the tree into a buffer with only the names to edit, with all of Neovim's own keys. `:w` renames, and shows the tree again; `<Esc>` goes back if nothing was changed, and `:e!` takes changes back. Keep one line per file. Names can be swapped, and a directory renamed together with what is in it. One `u` in the tree brings all of them back.

Open buffers follow renamed and moved files. Buffers of trashed files are closed unless they have unsaved changes.

## Configure

The defaults:

```lua
require("futae").setup({
  bin = "futae", -- executable on PATH, or an absolute path
  config = nil, -- futae config file to use instead of the default ones
  side = "left", -- or "right"
  width = 32,
  -- The floating window. Its size is a part of the screen.
  float = { width = 0.5, height = 0.8, border = "rounded" },
  -- The two panes, as if they were one window.
  panes = { width = 0.9, height = 0.8, border = "rounded" },
  icons = true, -- needs a Nerd Font; file icons come from nvim-web-devicons if installed
  follow = true, -- move to the current file when changing buffers
  keys = {}, -- added to the ones above; false removes one
})
```

`keys` maps to an action name or to a function that gets the tree: `keys = { o = "open", ["<Space>"] = false }`. The names are the functions in [actions.lua](lua/futae/actions.lua).

Sorting, hidden files and the question before trashing follow futae's own config: `sort`, `show_hidden` and `confirm_trash`.

The highlight groups are `FutaeDirectory`, `FutaeMarked` and `FutaeCut`.

## Development

The tests need [mini.nvim](https://github.com/echasnovski/mini.nvim) in `deps/mini.nvim`. Those of the tree also need futae 0.9.0 or later. Without one on `PATH` they are skipped; one named by `FUTAE_BIN` has to work, or they fail:

```sh
FUTAE_BIN=/path/to/futae nvim -u NONE -l scripts/run_tests.lua tests/test_tree.lua
```

The GIF above is recorded with `bash vhs/regen.sh`, which needs Docker, or by the **Regenerate demo GIF** workflow. Run on `main`, that opens a pull request with the new one.

## License

MIT.
