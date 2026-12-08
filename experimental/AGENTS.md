# Neovim configuration (experimental)

A vanilla Neovim config built from scratch on nightly 0.13, using lazy.nvim for
plugins and snacks.nvim as the base layer. It lives beside the old AstroNvim
config in the same repository and is launched with `nv`, which sets
`NVIM_APPNAME=nvim/experimental` so config, data, state and cache are fully
isolated from the main install.

This document is the contract. Read it before changing anything here. Where it
disagrees with the code, the code is wrong.

## Why this config exists

The previous config worked but accumulated several competing approaches to the
same problems: three ways to declare a keymap, options set in four places,
language support smeared across plugin specs. The point of this rewrite is
**one way to do each thing**. A new reader should be able to predict which file
a given behaviour lives in without searching.

Consistency outranks convenience here. A slightly more verbose pattern that is
used everywhere beats a shortcut that is used in half the files.

## Requirements

Neovim **0.13+**, hard-required. `init.lua` refuses to start on anything older
rather than degrading. The nightly is managed by the justfile and installed to
`~/.local/share/nvim-versions/<version>/`, with a `current` symlink that `nv`
follows. The system `/usr/bin/nvim` is left alone and still serves the old
config.

**Treesitter parsers beyond the bundled ones are built, not managed.** There is
no nvim-treesitter: `just install-parser <lang>` compiles one grammar with `cc`
into `stdpath("data")/site`, with its queries, both taken from one pinned
nvim-treesitter commit so they agree. lazy's rtp reset keeps `site`, but
Neovim leaves it off `'rtp'` until the directory exists. A parser only
highlights what injects it — today the ```` ```csharp ```` fence in Roslyn's
hover, which resolves because `lang/csharp` registers `c_sharp` for `cs` and
`csharp`. C# buffers themselves stay on Vim syntax and semantic tokens.

Because 0.13 is a hard floor, **prefer built-ins to plugins**. Use
`vim.lsp.config`/`vim.lsp.enable` rather than `nvim-lspconfig` glue, native
treesitter and native LSP folding, `vim.o` rather than `vim.opt` where the
value is a scalar. A plugin needs to earn its place by doing something the
editor cannot.

## Layout

```
init.lua              version guard, leader, lazy bootstrap, handoff
justfile              nightly install, `nv` alias, maintenance recipes
AGENTS.md             this file (CLAUDE.md is a symlink to it)
lua/
  core/               the configuration itself, no plugins involved
    options.lua       vim.o / vim.opt
    diagnostics.lua   vim.diagnostic.config and the inline-scope toggle
    autosave.lua      writes on leave, focus loss and quit, and suspensions
    codelens.lua      the global code lens state and its suspensions
    copilot/          inline suggestions from copilot-language-server, opt-in
    colorscheme.lua   the remembered colourscheme and its fallback
    keymaps.lua       keymaps that do not belong to a plugin
    autocmds.lua      autocommands
    actions.lua       the <Leader>r provider/action registry
    project_actions/  a project's own actions from .nvim/actions.json, and its server
    statusline.lua    the global statusline and its component registry
    winbar.lua        the per-window path and LSP symbol breadcrumb
    rename.lua        grn and :Rename, previewed as you type
    code_action.lua   resolves a code action into a previewable diff
    spell.lua         spelling fixes for gra, as an in-process server
    workspace_edit.lua  applies an LSP WorkspaceEdit to lines, and diffs it
    session.lua       native project session persistence
    workspace.lua     extra folders beside the project, kept with its session
    terminal.lua      an interactive shell in the shared bottom strip
    tui_panel.lua     an interactive shell in a right split for full-screen apps
    remote/           a server, its projects, and this config installed on it
    open.lua          opens a file from outside in a window that shows files
    macros.lua        the recording indicator and the macro list
    replace.lua       find and replace in a file or the project, previewed
    lang.lua          loader for lua/lang
    utf8_guard.lua    masks invalid UTF-8 in didChange payloads
    pane.lua          the one bottom strip, shared by its occupants
    task/             the execution layer: run, queue, output
    log/              the log console: a tailed log as filterable, clickable entries
  plugins/            global plugin specs, one concern per file
  lang/               per-language modules, one file per language
  user/               per-device overrides (git submodule, optional)
scripts/check.sh      the gates behind `just check`
```

### Load order

`core` → `plugins` → `lang` → `user`, strictly one-directional. A later layer
may override an earlier one; an earlier layer must never reach forward into a
later one.

| Layer | May depend on | Must not |
| --- | --- | --- |
| `core` | Neovim only | `require` any plugin, name any language |
| `plugins` | `core` | name a specific language or device |
| `lang` | `core`, `plugins` | be device-specific, register global keymaps |
| `user` | anything | be required by anything else |

The practical test: deleting `lua/user` entirely must leave a working config,
and deleting `lua/lang` must leave a working editor.

## `lua/core`

Everything that would still make sense with no plugins installed. If a setting
survives `rm -rf lua/plugins`, it belongs here.

`options.lua`, `keymaps.lua` and `autocmds.lua` are the only places those three
things are declared. A plugin spec may declare keys in its own `keys = {}`
table — that is lazy.nvim's lazy-loading mechanism and is fine — but it must
not write into a shared global keymap table. There is no `polish.lua` and no
late-running fixup file; if something needs to happen after startup, it is a
named autocommand in `autocmds.lua`.

`cheatsheet.lua` is `<F1>` and `:Cheatsheet`: the config's own additions plus
the native patterns it assumes you use instead of a multicursor. It is
hand-written, which means **it goes stale silently** — change a mapping and it
is your job to change the page. It stays in `core` because it is a float and a
scratch buffer with no plugin involved; the one dynamic section reads
`core.actions`, which is also core. Pad columns with `strdisplaywidth`, not
`%-22s`: `æ ø … ·` all break byte-based padding.

## `lua/plugins`

One file per plugin or per tightly-coupled group, returning a `LazySpec`.
Filenames are kebab-case and named after the *concern*, not the vendor:
`git/`, not `gitsigns.lua`, so swapping the implementation does not rename
the file. Lazy imports the directory; no index file lists them.

snacks.nvim is the base layer and replaces what would otherwise be seven
separate plugins (picker, explorer, dashboard, notifier, statuscolumn, terminal,
buffer delete). Before adding a plugin, check whether snacks already does it. If
it does, use snacks even if the dedicated plugin is marginally better — see the
consistency rule above. Git is the one place that answer was overruled, and the
Git section says why.

No spec is added "to try out"; this config is the result of deleting one that
grew that way. The filename states what the plugin is for, which is why the
files are named after concerns.

`colorscheme.lua` is tokyonight, onedark and atom-dark. tokyonight is the
default and the only one loaded eagerly, at `priority = 1000` so it is in place
before any other UI plugin draws; the other two are `lazy = true` and are
brought in by lazy's own `ColorSchemePre` handler when their scheme is named,
which `<Leader>uC` reaches because snacks' picker globs an unloaded plugin's
`colors/` directory. It sets the scheme in `config` rather than leaving it to
`init.lua`; `lazy.setup`'s `install.colorscheme` only themes lazy's own install
window and sets nothing.

**The choice survives the session.** `core/colorscheme.lua` is the one writer:
it reads `stdpath("state")/colorscheme` and applies it, then records every
`ColorScheme` event, so `:colorscheme` typed by hand persists exactly as the
picker does. `core` names no scheme -- the plugin layer passes the default in.
The record is debounced by 300 ms, because the picker previews by *applying*
the scheme under the cursor and so fires one event per keypress; only the last
of them is a choice, and cancelling restores the original as one more event.
Only a name with a `colors/` file on the runtimepath is recorded: teamtype-nvim
fires a bare `ColorScheme` as it loads, whose match is the buffer's file name,
and that once replaced the choice with a path.
A stored scheme that no longer loads falls back to the default and is **left on
disk**, so reinstalling the plugin restores the choice rather than needing it
picked again.

**Renaming a directory carries its buffers along.** snacks' `rename._rename`
re-points only a buffer named exactly `from`, so every buffer inside a moved
folder kept the old path and the next autosave recreated it beside the new one.
`snacks.lua` wraps that private function to rename those buffers first, then
writes the modified ones and re-reads the rest, because a renamed buffer refuses
`:write` with E13 until it has done one or the other. The explorer, its move and
Unity's asset rename all go through it.

**A picker never opens a file in a panel's window.** With no file window left —
the explorer and the agent panel alone on screen — snacks' `Main:find` falls back
to *any* split, and the file replaced the agent in its own window. That window
kept the panel's `winfixwidth`, so from then on the explorer took its columns
from the agent rather than from the editor, and the session carried the pin
forward. `snacks.lua` wraps `actions.jump` (and `confirm`/`edit`, which alias
it): when the main window's buffer is not a file it asks `core.open.window()` for
one, then puts the explorer back at its configured width so the new window gets
the space.

snacks' picker owns `vim.ui.select` (`ui_select` defaults to true), so every
`vim.ui.select` call in this config — `<Leader>r`, any language module's prompt
— renders through it for free.

`focus = "list"` is set on `select` and on the four `lsp_*` location sources,
because those lists are short and rarely need filtering: the cursor starts in
the results, `j`/`k` work with no mode change, and `i` or `/` reaches the
filter when it is genuinely wanted. Pickers that exist to be typed into —
files, grep — keep the default prompt focus, where `<C-j>`/`<C-k>` move the
selection. That split is the rule; apply it to new sources by asking whether
the list is browsed or searched.

The `<Leader>r` menu is the one `select` that is *searched*, and it says so
through `kind`. `core.actions` passes `kind = "action"` — a documented
`vim.ui.select` field, so `core` still names no plugin — and
`picker.sources.select.kinds.action` is where the plugin layer decides what that
means: prompt focus, and `<Tab>`/`<S-Tab>` rebound from `select_and_next`/`prev`
to `list_down`/`list_up`, because a menu with 34 entries across seven categories
is filtered by typing `debug` rather than scrolled to. Multi-selection has no
meaning here — one action runs — so those two keys are free to move the cursor.
That is the mechanism for any future per-kind treatment: a new `kind`, not a
change to the shared `select` config.

`grapple.lua` is the file list: a handful of files per git repository,
persisted to `stdpath("data")/grapple` and reachable by index. It is
deliberately coarse and does not replace marks — marks and `<Leader>sm` still
answer "this exact line". It was chosen over harpoon for the per-repository
scoping and the editable menu; the cost is that upstream has been unmaintained
since 2024-09-29, so the lockfile pin is the version that matters.

**The tags are the tab bar.** There is no bufferline: a list of every open
buffer is the clutter grapple exists to replace. The spec registers a statusline
component that shows the tags as `1 pane.lua  2 winbar.lua`, the current file
highlighted, so the number beside each name is the `<Leader>n` that reaches it.
A tail shared by two tags gets its parent directory. That is why the spec
carries `event = "VeryLazy"` rather than loading on its keys alone: a statusline
expression runs under textlock and cannot load a plugin, so the component shows
nothing until grapple is already loaded.

`nvim-web-devicons` is a dependency rather than a spec of its own. grapple's
`tag_content.lua` raises a hard `error` when it is missing and `icons` is on,
and both snacks and which-key find it too, so one plugin serves all three.

`pairs.lua` is mini.pairs, and it is the one thing here the editor genuinely
cannot do: there is no native auto-pairing. `(`, `[`, `{` and `"` open a pair,
and typing the closing character where one already sits **moves over it** rather
than inserting a second — which is the whole point, since the alternative is
reaching for an arrow key. `'` and `` ` `` are mapped to `false`: an apostrophe
in prose and a C# char literal are the common cases, and neither wants a pair.

**An opening character pairs only when the line says it should.** `pairs.lua`
replaces `MiniPairs.open`, which `closeopen` also goes through, so one wrapper
covers brackets and quotes. It inserts the character alone when the next one is
a word character, a quote, `.`, `$` or `[`; when it is a quote and an odd number
of unescaped ones already stand before the cursor, so `"some text|` then `"`
closes the string; when it is a bracket and the rest of the line has an
unmatched closer, which is what deleting a `(` leaves behind; and inside a
treesitter string node, short of an interpolation. Counting is per line only.
Command-line mode is passed straight through.

It also claims `<BS>` and `<CR>` in insert mode, from its own `ensure_cr_bs` —
backspace inside an empty pair deletes both halves, and `<CR>` between them puts
the closing half on its own line. Both are skipped if a mapping is already
there, so **whoever binds insert-mode `<CR>` has to reproduce `MiniPairs.cr()`**
or brace-and-Enter stops indenting. blink's default preset leaves `<CR>` alone,
which is why nothing fights over it today.

`pairs.lua` binds `<CR>` itself, and falls through to `MiniPairs.cr()`, for
one reason: **in a language that asks, `<CR>` between `{}` puts the opening
brace on its own line too**, so `fn foo() {|}` becomes `fn foo()`, `{`, the
cursor, `}`. A brace with nothing before it on the line, and `()`/`[]`, split
as usual. A language asks through its `plugins` key with
`{ "echasnovski/mini.pairs", opts = { brace_own_line = { cs = true } } }` —
a map rather than a list, because lazy merges `opts` maps and replaces lists.
Only C# asks: Allman is its convention, and every other language keeps the
brace on the line it opened, so `{}` and `<CR>` there is plain `MiniPairs.cr()`.

A prompt is not a buffer: `foo(` typed into a picker is a search term, and
closing it turns the search into something else. `vim.b.minipairs_disable` is
set for `snacks_picker_input` and `snacks_input` from the spec's `init`, not its
`config`, because the picker has already set its filetype by the time the first
`InsertEnter` loads the plugin.

**Zen, `<Leader>Z`, is for reading, not writing.** It is `Snacks.zen` at the
default 120 columns with everything that is not the text turned off: dim, indent
guides, diagnostics, inlay hints, word highlights, the whole gutter and the
winbar. A small fix in insert mode works; a debugging session does not belong
there. The backdrop is solid `Normal`, not the see-through default, so nothing
behind the window shows. Code lens is hidden with `core.codelens.suspend("zen")`
rather than a snacks toggle, because the toggle's `set` clears every suspension,
a review's included. `lang/markdown.lua` adds its own toggle to the list, so a
markdown file is rendered for as long as zen is open.

**`<Leader>z` is the other half of that window: zoom, for working.** It is
`Snacks.zen.zoom()` — the same float, full width and height, with the statusline
and tabline kept, no backdrop, no toggles touched and the full gutter. Diagnostics,
code lens, Copilot and inlay hints all stay on, which is the whole difference
from zen; press it again and the splits are back exactly as they were, because
nothing underneath was resized. snacks keeps **one** window for both, so zoom
closes zen and zen closes zoom.

Two things had to be arranged for it, and both will quietly undo themselves if
moved:

- Zen's bare gutter is applied from its `on_open` rather than through
  `win.wo`. `snacks.win` re-applies `opts.wo` on every update, and zoom inherits
  that table through `Snacks.config.get("zen", …)` — so a `wo`-declared gutter
  could not be undone for zoom by any later assignment. Zoom's own `on_open` and
  `on_close` are stubs for the same reason: without them it would inherit zen's
  and suspend code lens and Copilot for a window meant for working.
- A float gets no winbar, and `core/winbar.lua` is the single writer of that
  row. `core.winbar.force(win)` marks the window with `core_winbar_float` so
  `wants()` stops refusing it for being a float; zoom's `on_open` calls it, which
  is what keeps the crumbs on a zoomed buffer. The diff refusal is untouched —
  the git hud is still the only writer in a review.

`key-hints/` is which-key, disabled by default and toggled with `<Leader>uH`.
Disabling it removes its triggers rather than merely hiding the window, so key
sequences behave exactly as they did before it loaded. The checked-in user
override enables it for this device; deleting `lua/user` restores the default.

`lsp.lua` owns the LSP keymaps. They are in the plugin layer rather than in
`core/keymaps.lua` because they call the snacks picker, and `core` may not
require a plugin. The file registers its `LspAttach` autocommand at import time
and returns only `{ "folke/snacks.nvim", optional = true }` as a dependency
marker. It must not carry `init` or `config`: lazy merges specs with
`Util.merge`, which *replaces* rather than merges function fields, so a second
`init` for snacks here would silently delete the one in `snacks.lua`.

`tools.lua` is mason, and it is the **only** way external tooling is installed
from inside the editor. It is deliberately thin: no `mason-lspconfig`, no
`ensure_installed` list, no bridge of any kind. A server is installed by hand
with `:MasonInstall`, and a language module then finds it on `PATH` exactly as
it would find one installed by a package manager — mason is a downloader, not a
layer that servers are declared through. Declaring a server is still the `lsp`
key in `lua/lang`, and nothing in `lua/lang` may name mason.

The install root is `stdpath("data")/mason`, which under `NVIM_APPNAME` is
`~/.local/share/nvim/experimental/mason` — a different tree from the old
config's, so the two never fight over a version.

**`init.lua` prepends `stdpath("data")/mason/bin` to `PATH`, not mason.** Its
own `PATH` handling runs inside `mason.setup()`, which lazy cannot reach until
`lazy.setup()`, and `lang.specs()` runs before that — a language module probes
for its binary while it is being required, so a spec-driven prepend would
always arrive too late and a mason-installed server would never be detected.
The spec therefore sets `PATH = "skip"`; `init.lua` is the one writer. The
consequence to state plainly: a server installed during a session is picked up
on the **next** start, not immediately.

## `lua/lang`

One file per language, returning a plain declarative table with up to six
known keys and no others:

```lua
---@type lang.Module
return {
  ft = { "rust" },
  lsp = {
    rust_analyzer = { settings = { ... } },
  },
  dap = {
    adapters = { codelldb = { ... } },
    configurations = function(bufnr) ... end,
  },
  plugins = {
    { "mrcjkb/rustaceanvim", ft = "rust", opts = { ... } },
  },
  actions = {
    name = "Rust",
    priority = 80,
    detect = function(ctx) ... end,
    actions = function(ctx) ... end,
  },
  logs = function(ctx) ... end,
}
```

`lsp` is merged into `vim.lsp.config` and enabled; `plugins` are `LazySpec`
fragments handed to lazy.nvim; `actions` is a `<Leader>r` provider; `dap` is
handed to the debug layer; `logs` returns the `core.log.Profile`s the log
console's source list offers in that context.

`lua/core/lang.lua` walks the directory and applies four of the six keys.
`plugins` must be collected before `lazy.setup()`, which needs the whole spec up
front. Neither `lsp` nor `actions` needs a deferral mechanism of its own:
`vim.lsp.enable` already waits for a matching filetype before starting a server,
and an action provider is an inert table until `<Leader>r` resolves the context.
A module whose *implementation* is expensive keeps that cost inside its action
closures, not at the top of the file.

`logs` is the sixth key, added because a log source is a thing a language
provides that no other key could carry: the console's source list has to show
the tablet before it has ever been opened, and an action can only be run, not
listed. It is collected too — `core.lang.log_sources(ctx)` asks every module, in
name order, with a failing one reported and skipped — and only when the list is
opened, so the probing a source needs (`adb devices`, `pm`) costs nothing until
then.

`dap` is the exception, and it is **collected, not applied**: `core.lang.dap_specs()`
returns the declarations and `plugins/debug/adapters.lua` is what hands them to
nvim-dap, because `core` may not require a plugin. A `configurations` **function**
becomes a named `dap.providers.configs` entry — named so re-applying replaces
rather than stacks — and is only asked about buffers whose filetype the module
claims. A `configurations` **table** is appended to `dap.configurations[ft]` for
each of those filetypes instead.

`ft` doubles as the default `filetypes` for every server in `lsp`, so the
filetype list is written once. Language modules never call `lazy.setup`, never
call `vim.lsp.enable` themselves and never register a keymap.

Unknown keys are a hard error: `core.lang` refuses the module and says which
key was wrong, rather than silently ignoring it. A module that fails to load is
reported and skipped — one broken language must not cost you an editor.

A language larger than one screenful gets a directory: `lua/lang/unity/` with
`init.lua` returning the module table and the implementation split beside it.
The six-key contract is unchanged.

## `<Leader>r` — the action system

`<Leader>r` opens the actions valid in the current buffer and project. It is
the **only** entry point a language module gets. This is the rule that keeps
the keymap space from fragmenting the way it did before, where each language
claimed its own prefix and none of them behaved alike.

The registry in `lua/core/actions.lua` owns two types:

```lua
---@class core.ActionProvider
---@field id string           unique, stable
---@field name string         shown as the group heading
---@field priority? integer   higher sorts first
---@field detect fun(ctx): boolean|string   string doubles as a detail line
---@field actions fun(ctx): core.Action[]
---@field status? fun(ctx): string[]        extra lines for :ActionsStatus

---@class core.Action
---@field id string           unique within the provider
---@field label string        imperative, sentence case: "Run the test under the cursor"
---@field detail? string      shown after the label, and searched with it
---@field category? string    groups within a provider: Build, Test, Debug, Inspect
---@field priority? integer
---@field available? boolean|string|fun(ctx): boolean|string
---@field repeatable? boolean set false to keep it out of <Leader>R
---@field run fun(ctx)
```

`available` returning a **string** is the important detail: the action stays
visible and explains why it cannot run right now, instead of silently
vanishing. "No Cargo.toml above this file" teaches; an absent menu entry does
not. Use it.

Prefer the **function** form of `available`. A plain value is evaluated while
the menu is being built and is stale by the time it is read; a function is
re-checked when the menu opens. Check the thing you actually need, not a proxy
for it — the Rust provider once tested `vim.fn.exists ":RustLsp"`, which is a
global command that exists even in a buffer with no client attached, and so
reported ready when nothing could answer.

`<Leader>R` repeats the last executed action. An action that is not meaningfully
repeatable (opening a picker, showing docs) sets `repeatable = false`.

`run` receives a second argument, `opts`, whose only field is `repeated` — true
when `<Leader>R` re-ran the action rather than the menu choosing it. An action that
prompts uses it to skip the prompt and reuse its last answer, which is what makes
`<Leader>R` mean *run it again* rather than *ask me again*. Anything an action
remembers for that purpose must be read **inside** `run`: the closure in the menu
was built before the run that set it.

Categories are drawn from a fixed vocabulary so that muscle memory transfers
between languages: **Open**, **Build**, **Run**, **Test**, **Debug**, **Refactor**,
**Inspect**, **Maintenance**. **Open** starts an outside application on the
project, such as the Unity editor, and runs nothing of the project's own. A Rust build and a Unity compile appear under the same
heading, and the menu lists them in that order rather than alphabetically, so
the shape of the menu does not change with the language. Anything outside the
vocabulary is filed under Inspect and warns once, naming the action. Add a new
category only when nothing existing fits — add it to `M.CATEGORIES` and to this
list, in that order.

Three commands mirror the keys: `:Actions`, `:ActionsRepeat`, `:ActionsStatus`.
The last one explains what was detected and why any unavailable action is
unavailable, and is the first thing to reach for when `<Leader>r` is emptier
than expected.

### A project's own actions

`.nvim/actions.json`, found by walking up from the buffer, adds the actions that
belong to one checkout rather than to a language — a script that syncs the tree
to a Mac and builds there. `core/project_actions/` is the `Project` provider, at
priority 100 so these sort first under their heading. In a git repository with
no file, the provider offers Maintenance → *Create this project's actions file*,
which writes a template and adds `/<prefix>.nvim/` to `info/exclude`: the file is
**the user's, never the repository's**.

In a workspace the menu also lists every other folder's file, each action
labelled with its folder's name, so the iOS app's *Sync and build* is one
`<Leader>r` away from a front-end buffer. Each one still runs in its own
folder.

```json
{ "actions": [ { "label": "Sync to the Mac and build", "category": "Build",
                 "description": "rsync, then xcodebuild", "cmd": ["./scripts/sync-build.sh"] } ] }
```

Keys are `label`, `category`, `cmd` (required) and `description`, `cwd`,
`env`, `errorformat`, `queue`. A `cmd` list is argv; a string is a shell line and
runs through `sh -c` — the argv rule is about language modules quoting paths, and
a hand-written line with `&&` and `ssh` in it is honestly a shell line. Every run
goes through `core.task` after `core.autosave.flush()`, because a script that
copies the tree elsewhere reads the disk, not the buffers. `available` and `run`
re-read the file by label, so `<Leader>R` runs what the file says now.

**It is trusted the way exrc is.** A cloned repository can commit a
`.nvim/actions.json`, and a label says nothing about the command behind it, so an
untrusted or changed file shows one unavailable entry saying so. Writing the file
from this editor trusts it (`vim.secure.trust` on `BufWritePost`); a change made
outside needs `:trust`. `vim.secure.read` cannot be used to ask: it prompts, and
for a file it offers no allow, so the trust database is read directly in its own
`<sha256> <path>` format.

**The file has a server.** `server.lua` is an in-process client on the
`core/spell.lua` pattern, attached by `core_project_actions` to any
`*/.nvim/actions.json`. It publishes syntax errors, unknown keys, missing
required keys, wrong types, categories outside the vocabulary, duplicate labels,
a missing or non-executable program, a missing `cwd`, and a hint on a Run action
that still queues; plus a warning when the file is not hidden from git, whose
`gra` fix adds the exclude, and a note when it is untrusted. Completion offers the
keys not yet set in the object, as snippets, and the categories; hover documents
each key. 0.13 ships no JSON parser, so `json.lua` is a small one that keeps byte
offsets; completion and hover scan the text up to the cursor instead of parsing
it, because the text being typed is usually not valid JSON yet.

## Autosave

`core/autosave.lua` writes every modified file buffer — hidden ones included,
which is what catches a rename or a code action that edited a file you never
looked at — on `BufLeave`, `FocusLost`, `TermEnter` and quit. It never writes on an idle
timer: an idle write per pause was what made it save constantly. It applies to
every file; there is no per-language registration. It skips buffers that are
readonly, in a diff, suspended, named by a URI or under `.git/`, the last so
a Neogit commit message is never written behind your back.
It also skips a buffer whose directory no longer exists: `core_mkdir` creates
missing parents on write, so an autosave would otherwise put a renamed or deleted
folder straight back.

Quitting borrows `'autowriteall'` for the length of the one command, from
`QuitPre`. That is what keeps `:q!` meaning discard, which a flush from
`QuitPre` cannot tell apart from `:q`. It is not left on, because it also
writes on `:!` and `<C-^>` and those writes would reach the Rust watcher as
an explicit `:w`. When any modified buffer is one autosave would skip, the quit
falls back to the ordinary `confirm` dialog. Every write it makes answers
`core.autosave.writing()`.

## Execution

`core.task` runs every external process whose **output you watch** — a build, a
test run, a log tail. A language module never calls
`jobstart` or `:!` for one of those, so that output, queueing and quickfix
behave the same whatever started it.

A short probe read for its *value* is not a task and must not become one: a
pane that opens to show three lines of `adb devices` is noise, and the caller
wants the parsed answer rather than a buffer. Those are a plain
`vim.system(...):wait()` with a timeout — `unity/bridge.lua`'s `git
check-ignore` and everything in `unity/android/device.lua`. The test is whether
a human is meant to read the output, not how long the process runs.

### The log console

`core/log/` is the other way to watch a log: as **entries**, not a terminal. A
`core.task` pty is right for a build, whose output is read once from top to
bottom; a log you watch all afternoon wants its noise filtered out and each
line to go to the code that wrote it, and a pty cannot be parsed into entries.
So a console reads a **file** itself through `vim.uv` — no process, so no task —
or a command's stdout through `vim.system`, which is the one exception to the
rule above, and only for a source whose output is parsed rather than read raw.

A language hands it a `core.log.Profile`: where the lines come from, a parser
that groups lines into entries (`level`, `message`, a `body` of further lines,
the `frames` among them that name a file, and a `location`), the filter a fresh
console starts with, and a `User` pattern that empties it. Everything else is
the console's and works the same for every profile: a `[tag]` at the start of a
message becomes its own column; identical consecutive entries collapse into `×N`;
the filter is words that must all appear, `-word` to exclude — plain
substrings, not fuzzy, because fuzzy matching on long log lines matches nearly
everything; `-e` `-w` `-i` toggle levels and `-s` hides entries that name no
file in the project. **Tags are a filter of their own**, beside the text: `t`
shows only the tag of the entry under the cursor and `t` again shows every tag,
`T` marks several in a list of the tags seen, counted over what the other
filters leave, with `(untagged)` as one of them. `-c` makes the text and the
tags match case; off, which is the default, `[Network]` and `[network]` are one
tag, because both spellings turn up in the same code base. `<CR>` or a double-click goes to the code through
`core.open`, `o` shows the stack, and a cursor on the last line follows new
entries. A linewise yank — `yy`, `Y`, `V` then `y` — copies whole
entries rather than the rows on screen, for pasting into an agent: no
`--:--:--`, the level word only when the message does not already say it, the
location relative to the project and the stack even when it is folded. A
charwise yank is left as it is. A profile with no parser gets one entry per line with a guessed level
and the first `path:line` that exists. A parser may keep adding to an entry it
has already returned — the next render shows the lines — which is how a stack
that arrives a read later still lands under its message.

A command source can be a **function**, asked again on every start, and
`restart = true` starts it again two seconds after it exits; that is what lets a
source resume from where it stopped instead of replaying its backlog. A command
that fails or exits within two seconds is not restarted, so a wrong argument
says so once rather than looping. Reopening a console whose source has ended
starts it again.

**There is one console window, and the sources take turns in it.**
`<Leader>l` shows it or hides it; with nothing open yet it lists the sources
instead. `s` in it lists the open sources, the current one marked, and below
them every source the languages offer here that is not running yet — the
Unity editor's log and one entry per connected device. A source that is not
on screen keeps reading, with its own entries, filters and cursor, so switching
back loses nothing and the editor and the tablet can both be followed through
one play session. They are not merged into one list: the editor's backlog has
no timestamps to interleave by, and it would be filtered back to one source
anyway. `q` stops the source on screen and shows the next most recent one;
the window goes with the last. The console is the one `core.pane` occupant
named `log`, with a window of its own (below). **A source's filters belong to
that source**: they come back with the session, along with every source and
which one was showing, and a source started again after `q` begins with the
profile's defaults. A profile
is rebuilt on restore through its `restore = { module, args }`, as
`require(module).profile(args)`, which is how `core` reopens a language's
console without naming the language.

**A file source never loses the end of a log.** It starts 256 KB from the end
and skips to the first blank line, since a backlog read lands mid-entry. When
the file is replaced — Unity moves `Editor.log` aside each time it starts — the
old handle is read to its end before the new file is opened from the start,
because what an editor wrote just before it froze and was killed is exactly
what the console is for. Entries are capped at 5000; highlighting is a
decoration provider, so only the rows on screen are decorated.

An application that should outlive the editor is neither. *Open the project in
the Unity editor* is `vim.uv.spawn` with `detached = true`, because a pty job is
sent SIGHUP when Neovim exits and Unity dies with unsaved scenes. It writes its
own `Editor.log`, which *Show the editor log* reads, and a running editor for the
project makes the action unavailable rather than starting a second one.

```lua
require("core.task").run {
  name = "cargo build",
  cmd = { "cargo", "build" },
  cwd = workspace_root,
  errorformat = "%f:%l:%c: %trror: %m",
  queue = true,
  focus = false,
  on_exit = function(task) ... end,
}
```

`cmd` is an argv list, never a shell string — no quoting bugs, no shell needed.

**Queueing is the default.** A second task waits for the running one instead of
competing with it for the same target directory. Pass `queue = false` for
something genuinely independent, such as a watcher or a server. An
independent task also never holds the queue: a server that runs all day must
not leave every later build waiting behind it.

**Output is a real pty** (`jobstart` with `term = true`), so colours, progress
bars and interactive prompts work. It lands in `core.pane`, the strip described
below, as the occupant named `task`. There, normal-mode `h` hides it and leaves
the task running. `q` closes the task output and asks before stopping a running
task, with *Keep running* selected by default. Both are normal-mode only, because
in terminal mode those letters are input to the process.

### `core.pane` — the one bottom strip

There is **exactly one bottom window per tab**, full width, `winfixheight` so
other splits cannot squeeze it, and `core.pane` owns it. Anything that wants to
show a scrolling buffer down there registers as a named occupant and claims the
slot; the window is found again by its `core_pane` window variable rather than by
sniffing the buffer, because more than one kind of buffer lives there now.

```lua
require("core.pane").show({
  name = "task",
  bufnr = bufnr,
  close = function() ... end,   -- what `q` means for this occupant
}, { enter = true, insert = false })
```

`h` hides the strip from any occupant, `q` runs that occupant's `close`, and
`<Tab>`/`<S-Tab>` cycle between them. Occupants today are each `terminal <n>`, `task`,
and the debugger's `repl` and `program`. This is why dap-ui is configured with a left panel and no
bottom dock: a second full-width strip would compete with this one, and during a
session you still rebuild — the contract that a failing task opens the pane has
to keep holding while the debugger is up.

**The strip can be split.** `<C-w>v` or `<C-w>s` in a strip window makes
another strip window: `WinNew` marks it `core_pane` (`w:` variables are not
copied by a split), and an occupant that sets `split` decides what it shows,
so splitting a shell starts a new shell beside it rather than showing the same
one twice. `h` closes every strip window, `<Tab>` skips occupants already on
screen in another one, and closing the occupant of one of several windows
closes that window. An occupant with a `title` gets a winbar, which is how two
shells side by side are told apart.

Claiming the slot is the *last* writer's privilege, which is deliberate: a
failing build is what you want to be looking at the moment it fails.

**An occupant can ask for a window of its own** with `own_window`, and the log
console does: a console watched all afternoon was replaced by the first shell
opened over it, and hidden along with that shell by the next `<Leader>t`. Such an
occupant never shares a strip window — anything else that claims the strip takes
a shared window or splits to the left of it, and it splits to the right of the
strip itself — so a failing build still opens beside the log rather than over
it. `<Tab>` neither cycles to it nor away from it, `h` from a shared occupant
and `<Leader>t` hide everything else and leave it, and `h` inside it hides only
it.

**A failing task opens the pane; a succeeding one stays quiet.** Do not add
success notifications.

**`errorformat` is the whole quickfix story.** Give one and the output is parsed
on exit, resolved against the *task's* `cwd` rather than Neovim's — compilers
print paths relative to where they ran. Omit it and quickfix is left alone.

`core.task` registers its own `<Leader>r` provider (show last output, restart,
stop, clear queue) and the commands `:TaskOutput`, `:TaskStop`, `:TaskRestart`.

### Sessions and the terminal

`core.session` stores one native session per Git repository, falling back to the
startup directory outside Git. `VimLeavePre` saves file-backed buffers, tabs,
splits, sizes, folds and local options under `stdpath("state")`. Temporary panes,
terminals and help windows are excluded. `:SessionSave`, `:SessionRestore` and
`:SessionDelete` provide manual control.

**A buffer whose name is a URI never survives a session.** `mksession` writes
`edit diffview://…` for a review that was on screen at exit, and sourcing that
back creates an ordinary *empty* file buffer holding the name. Diffview's
`File.create_buffer` then does `find_named_buffer(fullname)` and returns the
buffer it found without filling it — so quitting once with a review open left
every diff in that project with a blank old side, for good, and the `vim.diff`
that `<Leader>gw`/`<Leader>gk` run compared against nothing. `drop_uri_buffers`
closes and wipes them after a restore, and the save drops the ones no window is
showing; a window still on one belongs to something live, so the exit records it
and the next restore is what throws it away. This is core's business rather than
the git layer's — the rule is about URIs, not about Diffview, and `core` may not
name a plugin.

**A restored window is never pinned.** `localoptions` saves `winfixwidth` and
`winfixheight` with the window, and the panels that own those pins are terminals
and floats the session leaves out — so a pin in the file is one a file window
picked up by accident, and it came back on every start. `release_borrowed_options`
clears both after a restore; each panel sets its own pin when it is created.

**A workspace is the project plus folders you add, and it is kept with the
session.** `core/workspace.lua` stores the added folders in
`stdpath("state")/workspaces/`, keyed by the session's root, so restoring a
project restores its workspace and there are no workspace names to manage. A
folder is added at its git root: `:WorkspaceAdd [dir]`, or with no argument a
picker over every repository `fd` finds under home (plus *Type a path…*).
`<Leader>fw` and `:Workspace` list the folders, jump to one, add or remove.

**The working directory follows the buffer** — `core_workspace` `cd`s on
`BufEnter` into the workspace folder that holds the file, but only while there
are added folders, and only when the buffer differs from the last one it
followed — so a folder chosen on `<Leader>fw`, which just `cd`s, holds until a
file in another folder is entered rather than until the next picker closes. That one rule is what makes scattered repositories cheap:
everything here that reads the cwd, `ctx.cwd` and `.nvim/actions.json` for
`<Leader>r`, Neogit, grapple, a Python venv, a new agent, then means the repository
you are in, unchanged. The session's root is fixed at startup, so moving the cwd
never re-keys the session. `<Leader>ff`, `<Leader>sg`, `<Leader>/` and
`<Leader>sw` pass every folder as `dirs`, and the statusline shows the current
folder's name. `<Leader>sp` replace still sees one folder.

**The explorer shows every folder as its own tree.** snacks' explorer walks one
root, `ctx.filter.cwd`, so `plugins/snacks.lua` replaces the explorer source's
finder with one that runs snacks' own finder once per folder, each with a
`ctx` whose `filter.cwd` is that folder, and concatenates the results. Search
inside the explorer works the same way, so it searches every folder. Each folder
keeps its own git status. Everything else is still keyed by `picker:cwd()`,
which the explorer moves on `DirChanged` and the workspace moves with the
buffer: following the file, the file watcher and `]g` act on the folder you are
in, and another folder's tree refreshes when you write a file in it or enter it.

**A single directory argument means the project, not a directory to browse.**
`nv .` and `nv ~/code/thing` `cd` there, drop the argument and restore that
project's session. The directory *buffer* has to go with it: it is created before
`init.lua` is sourced, and the explorer claims it on the first `BufEnter` and
takes the window the session is about to restore into — so `setup()` wipes it,
which is also why that step runs from `setup()` and not from the `VimEnter`
autocommand. With no stored session the result is the ordinary empty start, the
dashboard rather than the explorer.

**An exit only overwrites a session it is responsible for.** Autosave requires
the session to be *attached* — restored or started clean, or claimed by an
explicit `:SessionSave`/`:SessionRestore` — and requires at least one listed
file-backed buffer to still exist. So `nv one-file.rs` in a project leaves the
stored layout alone, and so does closing a project buffer by buffer before `:q`.
Stdin and diff starts never attach, and `:SessionDelete` detaches, which is what
suppresses the save for that exit.
`core.session.disable()` opts an instance out entirely — no restore on start, no
save on exit — for an editor that is a satellite of another one rather than the
project's own; the user layer calls it for a detach side instance.

`<Leader>t` and `:Terminal` toggle an interactive shell in `core.pane`;
`<Leader>T` and `:TerminalNew` start another. Each shell is its own occupant,
`terminal 1`, `terminal 2` and so on, so `<Tab>`/`<S-Tab>` in the strip cycle
through them beside the tasks. `<Leader>t` brings back the shell entered last
and starts the first one when none is running. `h` hides the strip and keeps
the shell running. `q` closes the shell on screen and asks first if it is busy
or its activity is unclear. Shell prompt markers and Linux process information
identify an idle shell. `<Esc><Esc>` leaves terminal mode. Numbering restarts
once every shell is closed. Each shell's winbar is `Terminal <n>  ·  <its cwd>`,
read live from `/proc/<pid>/cwd`. Hiding the strip with `<Leader>t` remembers
which shells were side by side, and the
next `<Leader>t` brings them all back. Native `:terminal` remains available
when an ordinary unmanaged terminal window is wanted.

**Shells, agents and the cwd are kept with the session**, beside it rather than
in it: `mksession` cannot restore a process, and leaves terminal windows out of
the layout. `core.session.register(name, { save, restore })` adds a part to
`<slug>.json` next to the session file; parts restore after the session is
sourced, in registration order — the cwd, then the shells, then the agents,
which is what puts the strip under the editor and the agent panel full height
beside both. A restored shell is a new process in the directory the old one
was in. The cwd is a part of its own because the restored buffer's `BufEnter`
would otherwise follow straight back to the file's folder.

**`nv <file>` in the bottom terminal opens the file in that editor**, the
way `code <file>` does, rather than nesting a second Neovim. The fish function
the justfile writes sees `$NVIM` and calls `core.terminal.open` through
`--remote-expr`, not plain `--remote`: that is `:drop` in the current window,
which is the strip, and the file would land in the bottom pane. `open` goes
through `core.open`, which the Unity shim uses too. The client prints the expression's result
on stderr, which is why that is discarded. With no arguments, or outside nv,
`nv` starts an editor as before. The bash alias cannot branch and does not do
this.

**A file opened from outside lands in a window that shows files.** `core.open`
is the one place that picks it: the current window, the previous one, then any in
the tab, as long as it is not a float or the strip and its buffer has an empty
`buftype` — so an agent panel, dap-ui or the explorer is never replaced, with no
plugin named. With none, it splits above the strip, or right of a fixed-width
panel at the left edge (the explorer), or left of everything, which keeps a
full-height agent panel where it was. The left panel's pin is lifted for that one
split, because a split beside a pinned window takes its columns from the panel on
the far side. It uses
`:drop`, so a file already on screen is jumped to rather than opened twice. Unity
once opened a double-clicked script over the Claude panel with a plain `:edit`.

It runs `'shell'` unless `core.terminal.set_shell()` names something else, which
the user layer does for fish. `'shell'` itself stays POSIX, because `:!`,
`system()` and every plugin that passes a shell string run through it too.

### TUI panel

`<Leader>uT` and `:TuiPanel` toggle a shell in a right split. Start any app
from its prompt. Quitting the app returns to the same shell. Hiding the split
keeps its shell and app running, and opening it again restores its width. A
visible panel in another tab is focused there. Exiting the shell closes the
panel.

The panel uses the same buffer-local key forwarding as the remote editor.
`<C-q>` returns to an outer file window. Focusing the split resumes terminal
input. The panel also passes `<C-\><C-n>` and `<C-\><C-o>` through for
terminals inside a nested Neovim.

The fish override supplies a panel-local `nv [file]` function that runs the
same Neovim binary as the outer editor. It also accepts `nv --nested [file]`.
Other shells can launch that binary with `"$NVIM_PANEL_NVIM"`. This environment
variable selects the `nested-sessions` directory for the inner editor's project
sessions and is cleared by that editor at startup.

## Servers

`core/remote/` is `<Leader>o`: a list of servers, and **two ways onto one**,
because the two cost very different things and only one of them is free.

- **Quick edit** (`<Leader>of`) opens a single file over `scp://` and needs
  **nothing installed on the server** — sshd's sftp subsystem is the whole
  requirement. You get a buffer, `:w` writes it back, and that is all: no LSP,
  no treesitter beyond the one file, no `<Leader>ff`, no grapple.
- **Full mode** (`<Leader>op`) runs the real thing *on* the server and renders
  it here. That needs nvim and this config there, which `<Leader>oi` installs.

The split is not a limitation of this layer, it is the shape of the problem: a
language server has to run where the code and its toolchain are, and `rg` and
`fd` have no remote mode. Anything that claims otherwise is installing a server
component, which is what full mode does honestly.

It is `core` because it names no plugin and no language. The pickers are
`vim.ui.select`, which snacks owns, exactly as `core.actions` and `core.macros`
use it.

```
core/remote/
  init.lua      the menus, the keys' entry points, the commands, the provider
  hosts.lua     the server list, its projects, and ~/.ssh/config as a source
  ssh.lua       one authenticated connection, shared by everything below
  browse.lua    walking a server for a file or a folder, and searching under one
  files.lua     quick edit: the scp:// buffer
  connect.lua   full mode: the remote editor, the tunnel, --remote-ui
  install.lua   the installer that puts nvim and this config on a server
  clipboard.lua full mode's clipboard, carried as OSC 52 through the client
  health.lua    :checkhealth core.remote
```

**Nothing here is reached by typing a path.** `browse.lua` is the one browser and
both ways in use it: `ls -1Ap` a directory at a time — one entry per line,
directories marked, dotfiles included — with `../`, *Search for a … below here*
and *Type a path…* as the last resort. Its `kind` is the whole difference between
the two callers: `"file"` lists files and folders and ends on a file, `"dir"`
lists only folders and carries *Use this folder* as its first entry, so one
keypress takes the directory you are standing in. Search is `fd`, or `find` where
there is none, six levels deep with `.git`, `node_modules` and `.cache` pruned,
and it lists whichever of the two the `kind` asks for — so a deep file is one
filter away rather than five menus.

**A server's projects are registered, and the Servers list shows them.**
`<Leader>oo` lists each host with its projects indented underneath, so opening
one is a single choice rather than three. A project is registered by opening it,
or without opening it from the host menu's *Register a project…* — the same
browse / find-a-repository / type triple that `<Leader>op` offers. Quick edit
remembers where it was browsing in `host.browsed` rather than in `projects`: the
folder a file happens to sit in is not a project, and registering it filled the
list with noise.

**A tilde is resolved by the server, not by `shellescape`.** `ssh.quote` is the
one quoter for a remote path, and it exists because `shellescape` wraps the whole
string in single quotes, where `~` is a literal directory named `~` — so a typed
`~/code` looked for one of those and reported that the project did not exist.
`"$HOME"/'code'` is what reaches the shell instead.

**One request is one shell script, single-quoted, and the reply is framed.**
`ssh.script` is the only way anything here asks a server a question, and three
properties of it were each paid for:

- The script is `sh -c '<script>'`. ssh joins the command it is given with spaces
  and hands the result to the remote *login* shell, so one round of splitting has
  to be survived, and a single-quoted blob survives it in sh, bash, zsh and fish.
  It was `echo <base64> | base64 -d | sh` before. That needed a decoder the server
  may not have — and when it is missing, `sh` reads an empty pipe, which **exits 0
  with no output**. Every caller read that silence as success: the installer
  reported a config it had never written, the probe reported a server with no
  Neovim and offered to install it again, and the browser crashed on a listing
  that was not there. Nothing but a login shell is needed now.
- The reply is preceded by a printed mark, and only what follows it is the
  answer. A login shell that prints a banner or a motd on stdout otherwise hands
  its first line over as the answer — *Use this folder (Welcome to Ubuntu)*.
- A missing mark is the failure, not the exit status. A script whose last command
  fails still answered (`[ -d x ] && echo DIR || echo FILE` is the common case),
  and a shell that ran nothing still exits 0. So `ssh.script` hands its caller
  `lines` or a `failure` string and never both, and every caller reports the
  failure rather than indexing into an empty list.

The installer is the one caller that does not go through it: its output is watched
in the strip rather than parsed, so it keeps `script_argv` and verifies itself by
the `REMOTE SETUP OK` line its own script ends with. `:checkhealth core.remote`
runs a script on every connected server and reports what came back, which is the
first thing to reach for when a server is quiet.

**One authentication per server, and `ssh.lua` is why.** Every ssh, every scp
and the tunnel ride a single OpenSSH ControlMaster, so browsing a tree is not a
handshake per directory. The socket is `$XDG_RUNTIME_DIR/nvim-remote/%C` —
`%C` hashes the connection parameters, which keeps the path inside the 108-byte
limit a unix socket has and lets one pattern serve every host. `g:netrw_ssh_cmd`
and `g:netrw_scp_cmd` are pointed at the same pattern from `setup()`, so netrw's
own processes join the connection rather than opening their own.

**The master is started in a terminal, and shown only if it stalls.** A
background `vim.system` ssh has no tty, so a password or a 2FA prompt fails
instead of asking. So the master runs in a hidden `core.pane` occupant and is
polled; key auth lands in well under a second and the buffer is released
unseen, and anything slower than 1.5 s is revealed on the assumption that
something is waiting to be answered. That is the whole reason it is a terminal
and not a `vim.system` call — do not simplify it back.

### Quick edit

`<Leader>of` picks a server, browses it in `"file"` mode, and opens the chosen
file as `scp://<dest>//abs/path`. The second slash is load-bearing: netrw reads
one slash after the host as "relative to the remote home" and two as the root.

Two existing core rules already do the right thing here and neither needed a
case for `scp://`:

- `core.autosave` skips a buffer whose name holds a URI, so a remote file is
  **never** written behind your back. You write it, and each write is an scp.
- `core.session` drops URI-named buffers, so a remote file never comes back with
  a restored session as an empty local file of the same name.

That is the trade stated plainly: the convenience this config is built on is
exactly what is switched off out there.

### Full mode

```
server:  setsid nvim --headless --listen $XDG_RUNTIME_DIR/nvim-remote/<slug>.sock
tunnel:  ssh -N -L <local sock>:<remote sock>
local:   nvim --remote-ui --server <local sock>   (a terminal buffer, own tabpage)
```

The remote socket is named from a hash of the project directory, so it is
**deterministic** — and that is a feature, not an implementation detail:
reopening a project finds the editor that is already there and reattaches to it,
rather than starting a second one. Locally the same question is asked of the
*client*: a live UI client for that project means jumping to the tab it is
already in, and a dead one is cleaned up before a new tunnel is built, because it
is the client and not the tunnel that owns a window here. Liveness is `nvim --server … --remote-expr 1`
run on the server, which answers for real where a socket file on disk does not.

**The hash is of the path the server resolved, not the one you named.** The probe
answers with `pwd -P` after it has `cd`ed, and the socket, the session and the
remembered project all use that — otherwise `~/code`, `/home/me/code` and a
symlink to it were three editors for one directory, and the second spelling never
found the first. The probe also reports the server's own
`${XDG_RUNTIME_DIR:-/tmp}`, because that directory is the server's to choose.

**An unanswered probe is not a server without Neovim.** It said `NVIM none` or it
said nothing, and only the first offers the installer; the second reports what the
connection actually said. Treating them alike meant a broken login shell, an ssh
that dropped, or any error on the far side all surfaced as *Neovim is not
installed* and sent you to install it again. For the same reason the offer takes
the thing it is in the way of and retries it: installing in order to open a
project and then being handed nothing is the other half of that bug.

Unix sockets both ends rather than a TCP port: no port to allocate, no race
between picking one and binding it, and nothing listening on a number someone
else may want. The cost is OpenSSH 6.7 (2014) on both sides, which
`:checkhealth core.remote` reports.

**The remote editor outlives this one; the tunnel does not.** It is started with
`setsid nohup … </dev/null &`, so it is not a child of the ssh that asked for
it. `VimLeavePre` kills the tunnels and the control connections and leaves the
servers' editors running, which is what makes a reattach mean something: quitting
here takes the UI client's tab with it and leaves the work on the server to be
reattached to. That is recoverable, where an orphaned remote process with no way
back to it is not. `<Leader>od` is the other end of it and asks which
you meant: *detach, and leave it running there*, or *stop the editor on the
server*.

**It opens in this instance, not a new window.** The UI client runs in a
terminal buffer of its own tabpage. `--remote-ui` sources no config and draws the
remote session whole, so a full tab is the window it wants, and the editor you
are already in is the one it appears in — there is no terminal emulator to
launch, no device seam for naming one, and nothing to place. It replaces a
`vim.uv.spawn` of kitty or `$TERMINAL`, which is why `set_launcher` is gone.

Three things make a nested editor usable, and all three are buffer-local to the
client so nothing outside it changes:

- **The terminal-mode mappings this config installs are sent back through.**
  `<C-h>`/`<C-j>`/`<C-k>`/`<C-l>` are window navigation here and the remote
  editor wants them for its own windows; `j`/`k` are the double-tap escape and
  would leave terminal mode on any `jj` typed out there. They are re-mapped to
  themselves on this buffer alone.
- **`<Esc>` is one of them, and it needs `nowait`.** The global `<Esc><Esc>`
  makes a single press wait out `timeoutlen` — a second of nothing on the key a
  nested editor is driven by — and a buffer-local mapping does not beat a longer
  global one without it. Measured: normal mode within 400 ms with `nowait`, and
  not at all without.
- **`<C-q>` is the way back out**, to the tabpage the client was opened from.
  `<C-\><C-n>` is the native way and still works, but a Danish layout needs AltGr
  for it; nothing in this config claims `<C-q>`, in either instance.

The client's buffer is named `remote://<host><dir>`, the same shape as the
assistant's `agent://`, so the tab label and the statusline say which server and
project it is rather than `term://…//4/…/bin/nvim`.

**The statusline row is given to the remote editor.** `laststatus` is 3, so the
one statusline this editor draws sat directly under a window that already had a
whole editor's own statusline in it — two bottom bars. It goes to 0 while the
client is the current window. Two things that look like over-engineering are
not: it is **re-asserted** rather than set once, because the dashboard hides the
same row and puts it back when it closes, which happens with no window event of
ours; and on the way out only a `laststatus` still reading 0 is restored, since
anything else means another writer moved it while the client was up. Leaving a
client for the dashboard correctly keeps it hidden, and for a file restores 3.
The tabline is deliberately left alone — the git review owns when that row shows.

**`:wqa` inside the remote editor does what it says**: it writes on the server
and ends the session there, so the client exits and its tab closes here.
Locally, `:wqa` with a client open is refused with `E948: Job still running`,
exactly as it is with a `<Leader>t` shell — that is how every terminal in this
config behaves, not something this layer adds. `:wqa!` quits and leaves the
editor on the server running, which is the same detach `<Leader>od` offers.

**The clipboard is this machine's.** A headless editor has no display and a
server rarely has a clipboard tool, so a yank there stayed there. The editor is
started with `NVIM_REMOTE_EDITOR=1`, which `clipboard.lua` reads (and clears, so
nothing started inside it inherits it) to set a `g:clipboard` speaking OSC 52:
a copy is `nvim_ui_send`, which the UI client writes raw into its pty, and the
local terminal buffer hands it to a `TermRequest` handler that sets `+`. A paste
asks the same way and the handler answers with the local `+`, so text copied in
a browser is `p` out there. Linewise survives both directions. With no client
attached, or no answer within two seconds, a paste falls back to the server's own
last copy rather than waiting. **Any** terminal buffer may *write* the
clipboard through OSC 52; only a `remote://` client is answered when it *reads*
it. An editor started before this existed has the old environment, so it needs
`<Leader>od` → stop once. Quick edit needs none of it: its buffer is local.

A remote editor restores **its own** session for that project, like any other
instance of this config, so a cwd stored there is the cwd it comes back in.

**The tab goes when the client does.** A remote editor that quits, a detach, and
a stop all close the client's window — deleting the buffer alone would leave its
tabpage behind showing something else — unless it is the last window of the last
tabpage, which would end the session. A client that exits non-zero is **left on
screen** with its tab, because whatever it printed is the only account of why.

### The installer

`<Leader>oi` runs one script on the server through `core.task`, so its output is
watched in the strip like any other build. The script mirrors the justfile's
`install-nightly`: it checks for `curl`, `tar` and `git`, downloads the nightly
for the server's architecture into `~/.local/share/nvim-versions/<version>` with
a `current` symlink, clones this repository into `~/.config/nvim`, runs
`Lazy! sync` headless, and writes an `nv` helper into `~/.local/bin`.

**The script is single-quoted onto the remote shell**, the same transport as
every other request — see the rule above for why it is not base64'd any more.
**Exit 0 is not success here**: the task checks the output for the
`REMOTE SETUP OK` line the script ends with, because a remote shell that ran
nothing at all still exits 0, and that is exactly how a setup that installed
nothing once reported itself installed.

**`lua/user` is deliberately not cloned.** It is the per-device submodule, a
server is a different device, and the architecture already requires that
deleting it leaves a working config. An existing `~/.config/nvim` that is a
checkout of this repository is pulled; one that is anything else stops the
script rather than being clobbered.

`<Leader>op` on a server with no nvim offers the installer instead of failing,
and a server installed during a session is usable immediately — unlike mason
locally, nothing here probes at startup.

## Debugging

nvim-dap lives in `lua/plugins/debug/`, a directory rather than a file because
lazy's `lsmod` is non-recursive: it enters a subdirectory only through its
`init.lua`, so the siblings there are never mistaken for plugin specs. The
directory name is kebab-case because it is discovered by walk; the files inside
are snake_case because they are `require`d by path.

```
plugins/debug/
  init.lua         the LazySpec, every key, and the config entry point
  session.lua      lifecycle, signs, stepping, stop, the <Leader>r provider
  breakpoints.lua  set/condition/logpoint/mute/clear, and persistence
  inspect.lua      eval float, borrowed K, watch prompt
  ui.lua           the dap-ui panel, the element floats, the REPL
  adapters.lua     codelldb, plus whatever the lang layer declared
  health.lua       :checkhealth plugins.debug
```

**Starting a session is a language's job, never the debug layer's.** A `Debug`
category action is the only way in, because `<Leader>r` is the only entry point a
language module gets. `<F5>` with no session open does not guess — it opens the
Debug actions for the current buffer. The debug layer's own provider is about a
debugger that is already loaded: continue, stop, attach to a process, the
breakpoint set.

**One adapter, one owner**, the same rule as the LSP. A language declares its
adapter through the `dap` key described above; rustaceanvim owns codelldb for
Rust the way it owns rust-analyzer, so `lang/rust` only tells it *which*
codelldb. `adapters.lua` registers plain `codelldb` for everything else, found
through `$CODELLDB`, `PATH` — which includes mason's `bin`, so `:MasonInstall
codelldb` answers here — or `~/.local/share/nvim-dap/codelldb` where `just
install-codelldb` puts it. When none of the three answers, the action stays
visible and says so.

**The UI is a left panel and nothing else.** `breakpoints .15 / stacks .20 /
scopes .40 / watches .25` at 55 columns, opened on attach or launch rather than
on the first stop, because the panel being there is how you know a debugger is.
Under 150 columns it is never built and `<Leader>du` gives the scopes float
instead; `dapui.setup` tears down every window it owns, so that decision is made
once and not revisited on a resize. dap-ui's own vertical resize is unusable —
`WindowLayout:resize` walks its windows with `pairs`, so each pane takes space
from a neighbour that may not have been sized yet and four panes come out as
roughly one. `size_panel()` sets the heights bottom upwards instead, and must
stay.

**The debugged program's own output is an occupant, not a stray window.** codelldb
asks for an integrated terminal through `runInTerminal`, and nvim-dap's default
answer is `belowright new` — a window nothing here manages, which is how the
output went missing the first time this was used for real. `terminal_win_cmd` is
a function instead: it hands nvim-dap a buffer already shown in the strip as
`program`. nvim-dap **pools** terminal buffers and reuses one without asking for a
window again, so a `TermOpen` autocommand re-adopts anything carrying nvim-dap's
`dap-type` buffer variable. Inspect → *Show the program's output* brings it back.

Reading that buffer the instant a process exits shows nothing: the pty has not been
drained yet. That is a test artefact, not a bug — do not "fix" it.

**Stopping is one key and it knows the difference between detach and kill.**
`dap.terminate` is asynchronous, so the panel comes down in `on_done` rather than
on the next line — calling `close()` immediately is why stopping did not always
stop. An `attach` session sits beside a process someone else started, so it is
ended with a `disconnect` request sent directly, never `dap.terminate`: that
sends `terminate` whenever the adapter advertises it and ignores
`disconnect_args`, so `terminateDebuggee = false` never reached the adapter.
The session is then closed **250 ms after** the reply rather than on it, because
nvim-dap kills the adapter the moment the reply lands, and vstuc needs about
15 ms more to close its connection to Unity. Unity leaks the connection either
way — even a clean detach leaves it in `CLOSE-WAIT`, and after enough of them the
editor stops accepting attaches until it is restarted — but a killed adapter
leaves it holding unread data as well. Do not shorten the grace to nothing.
There is no restart key: on an attach session a restart means re-attaching, which
is `<Leader>dq` and then `<Leader>r`, and one honest pair beats one key that
means two things.

At the default INFO level nvim-dap logs the adapter's lifecycle and nothing else,
so an empty log is not evidence that nothing went wrong. Two actions cover that:
Maintenance → *Trace the adapter protocol* sets TRACE and deletes the old log so
what you capture is only the next run, and Inspect → *Show the adapter log* opens
it in the strip. That pair is the first thing to reach for when a session behaves
in a way `:ActionsStatus` cannot explain.

**A session that ends says why.** `exited` / `terminated` / `stopped` / `detached`
each carry their own wording, and the program's exit code when the adapter sends
one, because a bare "session ended" reads as a crash — stepping past the end of
`main` exits the program like any other run, and the panel closing is that, not a
fault.

**Breakpoints outlive the session and the editor.** They are stored per project
under `stdpath("data")/dap/`, named with `vim.fs.slug(cwd)`, and restored when the
debugger loads — which is why the spec carries `event = "VeryLazy"` in a project
that has a store and stays key-loaded everywhere else. Muting is remembering the
set and sending an empty one, because DAP has no disabled breakpoint; clearing
while muted has to forget the muted set too, or the next unmute resurrects what
was thrown away.

**Every breakpoint change is pushed to the adapter by hand.** `dap.breakpoints.get`
drops a buffer from its result as soon as the last breakpoint in it is gone, and
`Session:set_breakpoints` sends nothing when handed an empty table, so "there are
none left anywhere" never reaches the adapter on its own: the signs disappear and
the program goes on stopping where they used to be. `sync()` names the emptied
buffers explicitly. Do not simplify it.

`K` is borrowed for runtime evaluation while a session is live and given back
with `mapset` *inside* the buffer it came from — `lsp.lua` installs its `K`
buffer-locally, so deleting ours would otherwise leave the buffer with no hover.

Deliberately not here: **inline values**. The always-visible scopes panel is the
answer to "what is this worth", and a virtual-text layer would duplicate it while
mis-attributing shadowed names. `nvim-dap-virtual-text` is one spec away if it is
ever missed. **Condition linting and REPL completion** are also left out; the old
config's `debug/condition.lua` and `debug/completion.lua` are reference material
for the day a silently-never-firing conditional breakpoint becomes annoying
enough.

## Git

Three plugins in `lua/plugins/git/`, and the division between them is the whole
design: **gitsigns** is the gutter and the hunk, **Diffview** is where changes
are *read*, **Neogit** is where the repository is *moved*. Anything that
changes a ref, the index outside a hunk, a stash or a remote is Neogit's, and
there is no second spelling for it here — Neogit's own status buffer is one
letter per action, and duplicating those under `<Leader>g` would be the
fragmentation this rewrite removed. snacks' git pickers and lazygit are both
deliberately unused: the three above are buffer-and-window plugins, which is
what makes the layer feel like the editor rather than a TUI in a float.

A directory rather than a file, for the same reason as `plugins/debug/`: lazy's
`lsmod` is non-recursive, so the siblings are only reachable through
`init.lua` and are never mistaken for specs.

```
plugins/git/
  init.lua       the three specs, every global key, the Diffview options
  signs.lua      gitsigns: signs, hunk nav, preview, stage, blame
  review.lua     the hold, the snapshot, the q prompt
  hud.lua        the winbar, conflict counting, resolution marks
  revert.lua     revert at four sizes, keep-these-lines, undo-a-formatter
  conflicts.lua  the merge keys
  nav.lua        walking changes and conflicts, including from the file panel
  goto.lua       gf, settling the review before it opens the file
  image.lua      the picture in the pane, where an image entry was blank
  history.lua    <Leader>gh narrowed to the traced lines, and their context
  status.lua     the branch and +~- counts in the statusline
  keys.lua       the legend along the top of a review
  health.lua     :checkhealth plugins.git
```

`status.lua` is the first user of `core.statusline.register`, which is what
that hook was built for: the branch comes from gitsigns' own
`b:gitsigns_status_dict`, so `core` still names no plugin.

### The review is a transaction

`<Leader>gd` opens a review in which **nothing reaches disk until you say so**.
Reverts apply to the buffer immediately — you see them, `u` undoes them — and
`q` asks Save, Discard or Cancel for the review as a whole. That is the point
of the layer: a revert you regret costs one keypress, not a lost afternoon.

**`'readonly'` is what holds a file back, and nothing else works.** An error
thrown from `BufWritePre` only aborts writes issued through the API — `:w`
typed on the command line prints the error and writes the file anyway. `:write`
refuses a readonly buffer itself, before any autocommand. Consequences, all
handled in `review.lua`:

- Neovim prints `W10: Warning: Changing a readonly file` on the first change to
  each held buffer, and a `FileChangedRO` handler explains it once per review.
  Diffview's own conflict actions surface it as `Error in command line`; only
  our own `diffget`/`diffput` are `silent`.
- **After that warning Neovim sleeps for about a second so it can be read**, once
  per buffer and only with a UI attached — which is why no amount of headless
  verification found it, and why the first `H`, `r` or `R` in every held file
  looked like a hang. Measured 1007.8 ms against 1.0 ms. So every mutation this
  layer makes goes through `review.mutate`, which drops `readonly` for the
  duration and puts it back before returning; re-arming does not re-arm the
  warning, because `b_did_warn` is already set. The hold is about `:write` and is
  unaffected. **A new key that changes a held buffer has to use it** — that is the
  whole reason it exists rather than each caller toggling the option. Its `defer`
  argument is for `conflict_choose_all`, which is `async.void` and can finish on a
  later turn.
- **`confirm = true` is set in `core/options.lua`, so a plain `:w` on a held
  buffer is a dialog rather than `E45`.** Answering yes writes it. That is a
  weaker barrier than the old config had, and it is survivable only because of
  the next point.
- A write that gets past the hold — `:w!`, or a confirmed `:w` — is *accounted
  for*: a `BufWritePost` handler re-arms `readonly`, re-baselines the snapshot
  so `q` no longer counts the file as pending, and says the rest of the review
  is still waiting. If the file still has conflict markers it says that instead.
- Anything asking "was this file writable?" must ask the snapshot, not the live
  option, which is why `M.writable` exists. The revert keys once read
  `vim.bo.readonly` directly and refused every file in a held review.

The snapshot does not carry `autosave` or `autoformat`. Autosave
is suspended through `core.autosave` while a buffer is held and resumed when the
review releases it; any future automatic writer needs the same explicit hook or
a held file can reach disk behind the review's back. An agent is the same hazard
with nothing to suspend, since it writes from outside the editor; see The
assistant for what `<Leader>a` does about it.

`disk_state` is dev, inode, size and mtime to the nanosecond, because an
outside writer changing equally-sized text in the same second must still stop
the review from overwriting it. Every file is preflighted before the first one
is written, so a checkout or a pull mid-review stops the save instead of
half-applying it.

**Staging cannot take part of an in-memory transaction**, so it is blocked
while a review holds a buffer — both in Diffview's file panel (`-` `s` `S` `U`)
and in gitsigns, where `<Leader>gs` and the reset keys check
`review.holds(bufnr)` and explain rather than failing. The one exception is a
merge, which stages *on Save*, so writing and staging cannot come apart: git
counts a resolved-but-unstaged file as still unmerged.

### Reverting, at four sizes and two shapes

`r` is the change under the cursor, `R` the file, `<Leader>gl` the line,
visual `<Leader>gr` the selection — all of them Vim's own `do`/`dp`/`diffget`,
which means they are pending until `q`. They report when nothing happened,
because off a change those commands are silent and there is otherwise no
telling that from a key that did nothing.

The other shape is the formatter's: the file is now almost entirely churn and
the few lines worth keeping are the small part. `<Leader>gk` keeps a selection
and reverts every *other* change in the file; `<Leader>gw` reverts only what
did not alter the text. Ranged `:diffget` cannot express either — both need the
**complement** of a range, several disjoint hunks applied without the earlier
ones renumbering the later — so the hunks come from `vim.diff(…, {result_type =
"indices"})` and are applied bottom-up. The measured off-by-ones: a hunk with a
zero count on one side reports the line it sits *after* on that side, and `0`
means before the first line. A hunk the selection touches at all is kept whole,
because splitting one would claim a line-for-line correspondence that a reflow
has destroyed. Whitespace is compared by joining each side with a single space
and collapsing runs, so a call rewrapped across three lines compares equal while
`foo bar` and `foobar` do not.

### Merge conflicts

`diff3_horizontal` — OURS, RESULT, THEIRS — chosen over `diff4_mixed` so the
pane you edit keeps full height. BASE is therefore not on screen, which is what
`<Leader>cb` is for, and it is a **preview, not a take**. The key once did both —
it replaced the region when `merge.conflictStyle` was `diff3` and otherwise showed
the file — which made it mean two different things depending on a git setting.
Now it always reads stage 1 (`git show :1:`) into a **float**, because a new
window inside the layout is a window Diffview tries to fold into the diff, and
taking from it is `<CR>`: the same accumulating take the side panes have, so
there is no second spelling of "replace this region".

**The float is scoped to the conflict under the cursor**, since the whole ancestor
file from line 1 does not answer "what did *this* start as". The region's own
`ours` content is verbatim from stage 2, so it is located there by text — nearest
occurrence to the region's line, because a block can appear twice — and a
`vim.diff` of stage 1 against stage 2 maps that range back onto the ancestor,
which is then signed and centred. `theirs`/stage 3 is the fallback for a region
whose own side deleted everything. **The stages are read from git, not from the
OURS and THEIRS panes**: Diffview loads those lazily, and a pane that has not been
entered yet holds a single empty line, which is what made the first version of
this find nothing. `to_ancestor` inherits `revert.lua`'s off-by-ones — a hunk with
a zero count on one side reports the line it sits *after*. An add/add conflict has
no stage 1 and says so rather than opening an empty float.

`H`/`L`/`B`/`X` replace a whole region with one side, which is all Diffview
offers. `<CR>` works the other way: the selected lines are copied in **above**
`<<<<<<<` and the region is left standing, so several takes accumulate and `X`
— already "drop both sides" — ends the region. Lines are taken as *text* from
whichever buffer is focused, so the side panes work without mapping their line
numbers onto the file being written, and marker lines are filtered by line
number rather than by looking like markers: a row of `=======` is a heading in
Markdown and a separator only inside a region.

**Resolution marks are extmarks, not signs.** A resolved region has no markers
left, so without them there is nothing to navigate back to and nothing to
check. They carry `virt_text` plus `number_hl_group` for two measured reasons: a
diff background outranks `CursorLine`, an extmark `line_hl_group` and a
char-range `hl_group` at priority 300, so only the sign column, the line-number
highlight and virtual text survive on a changed line — and the sign column
already has git's own signs in it. Extmarks also move with later edits.
`gH`/`gL`/`gB` leave no marks: `conflict_choose_all` is asynchronous and the
positions are gone by the time it returns, and a whole-file take is one
decision that the counter already reports.

**A resolved file stops instead of advancing.** The last conflict going away is
the one moment the resolutions are on screen to be read, so the hud says how
many files are left and waits for `<Tab>`, which walks forward with wrapping —
the next file needing work can be one already walked past. Counting those files
reads the ones the review has not opened, so it happens when a file is opened or
finished and is cached in a buffer variable, never from the winbar, which is
evaluated on every redraw. For the same reason it looks for a loaded buffer **by
name** first: a file resolved earlier is still loaded but its layout has moved
on, and the copy on disk still has the markers.

**The finish shows the staged diff.** The merge panes compare the resolution to
each side, so nothing in the review has shown the merge as a change to your own
branch. "Save and finish" stages, reopens `DiffviewOpen --cached` labelled
`STAGED`, and hands the commit to Neogit only when *that* closes — scheduled,
because Diffview keeps one view per tab and the prompt runs while the merge view
is still open. Neogit's commit editor then shows the same diff under the
message, which is the escape hatch: `<C-c><C-k>` abandons the commit with the
resolutions still staged. It is offered only when nothing is unresolved,
including conflicted files the review never opened, because `git merge
--continue` counts those too.

### Leaving a review at a file

Diffview's `gf`, `<C-w><C-f>` and `<C-w>gf` switch tabs and open the file with
the review still standing behind them, walking straight past the hold on that
exact buffer — you land in your own file, type, and `:w` argues with you. All
three are **taken over** rather than left beside new keys, so the version that
bypasses the transaction is not reachable by accident. `goto.lua` settles the
review through the ordinary `q` path first and opens the file only if that
finished. Everything the jump needs — the entry, its path, the cursor — is read
**before** the close, because all of it is destroyed with the view; the file is
reached by **buffer** whenever it is still loaded, since `:edit` would re-read
from disk and throw away what Save or Discard just settled; the line comes from
the layout's main window, which is the working side; and a merge refuses on a
file that still has markers, because saving would not write it and the jump
would open the copy from disk. "Save and finish" wants this tab, so the jump
stands down rather than racing it.

### Images in a review

An image entry showed **two blank panes**, whatever its status. Diffview's
`vcs/file.lua` runs its binary check *before* the working-tree branch, so an
image — added, modified or deleted — was handed `File._get_null_buffer()`, one
shared empty buffer that both panes point at. snacks never saw the file, and
neither did `:edit`.

`image.lua` gets there first. `File:is_valid()` is `self.bufnr and
nvim_buf_is_valid(self.bufnr)`, and `create_buffer` short-circuits on it before
it asks whether the file is binary, so assigning `file.bufnr` **is** the whole
intervention. It happens on `file_open_pre`, which fires in `DiffView:_set_file`
before `use_entry()` claims the windows. That event reaches the *view's* emitter
and not the `hooks` table, so `view_opened` is what registers the listener — the
same `view.emitter:on(…)` shape Diffview's own `File:post_buf_created` uses.

Everything after that is Diffview's: `Window.open_file` sets the buffer and
*then* calls `attach_buffer`, so `q`, `<Tab>`, `gf`, `r` and the winbar land on
these buffers with nothing re-applied. A nulled side is left alone, so a deleted
image is picture-and-blank and a modified one is the two versions side by side.

The source is the file on disk for the working tree, and for any other revision
a blob extracted into `stdpath("cache")/diffview-images`, named by its **sha** so
an index entry cannot go stale. `adapter:show` is not used — it returns lines,
and a blob has to stay bytes. `cat-file --batch-check` answers the sha and the
size in one process, which is what the 32 MB guard reads. The buffers are
scratch, tracked per view and wiped on `view_closed`: that keeps `review.track`
off them, since `is_file_buffer` rejects a `nofile` buffer, and keeps a
working-tree image out of the session.

**The image is attached on every `BufWinEnter`, not once.** Diffview keeps the
buffer when you move to the next file, and snacks' placement `hide()`s itself as
soon as no window shows it; nothing un-hides a buffer placement, so coming back
drew empty extmarks. Re-attaching is cheap because snacks caches the decoded image.

Nothing here asks `supports_terminal`. A terminal that cannot draw gets snacks'
own note naming the file, which beats a blank; `health.lua` is where that is
reported, along with ImageMagick for the formats that need converting.

This reaches into `file.bufnr` and `file.binary`, two of Diffview's own fields.
That is the bet, and the lockfile pin is what makes it safe — if an update moves
the `is_valid` short-circuit, images go blank again rather than breaking
anything else.

### The history of a line

`<Leader>gh` is `DiffviewFileHistory -L`, so git already picks the commits that
touched the line or selection and follows it as it moves. Each commit opens
showing **only the traced lines**, with everything else folded; `+`/`-` widen
and narrow by ten lines on both sides and `=` toggles the whole file. The
context is per view, so it carries over as you walk to older commits.

**The range is translated to HEAD first.** `git log -L` counts lines in the
committed file, not the buffer, so with one uncommitted line above the cursor it
traced the line below. `history.head_range` diffs `HEAD:<file>` against the
buffer and shifts the range by what was added or removed above it. A line that
exists only in the buffer has no history and says so; a selection that is partly
new is narrowed to the lines that are committed.

Diffview already folds a traced history down to the patch, but `hud.dress`
sets `foldlevel` to 99 on every pane, which opened those folds and showed the
whole file. `history.lua` lays its own manual folds instead, from the hunk
ranges Diffview keeps on `commit.diff`, and lays them twice: after `hud.dress`,
and again on `file_open_post`, because the first time a commit is shown
Diffview builds its zero-context folds *after* the panes have opened and would
otherwise overwrite ours. A side with nothing in the range reports the line it
sits after, and that line is shown as the anchor. With `++base` the hunks
describe a revision that is not on screen, so nothing is folded, the same as
Diffview's own rule.

The keys are buffer-local on the two panes and in the history panel, and only
in a traced history; `<Leader>gH` is unchanged.

### The legend, and the rest

`?` toggles a legend listing the keys for the mode you are in — diff, merge, or
the staged finish — drawn as the **tabline** of the review's tab: `showtabline`
goes to 2 while that tab is current and back to what it was on any other.
Entries drop from the end as the screen narrows, so what survives is the half
that moves you around. It is the tabline because both alternatives failed: a
real window there is one Diffview folds into the layout, and the float it used
to be sat over the last row of every pane, so a change at the end of a file was
hidden under it — no motion scrolls past EOF to uncover that row. The tabline
takes a real screen row without being a window, and `sessionoptions` carries no
`options`, so it never reaches a session.

`enhanced_diff_hl` is **off**. It exists to highlight the changed words inside a
changed line, and `diffopt` already carries `inline:char` on this nightly, which
is the same thing done natively. `linematch:40`, `indent-heuristic` and
`internal` are also defaults here — `health.lua` checks they are still present
rather than setting them, since a local override is the only way they go
missing.

The file panel is left, 35 columns, tree, with `flatten_dirs` and
`folder_statuses = "only_folded"`, because a Rust or Unity tree is deep and
mostly single-child directories. `winbar_info` is off in all three layouts: the
hud is the single writer of that row, the same rule as one adapter, one owner.

**Diffview deletes every buffer-local keymap it set when it detaches a file**,
and two of them — `<Leader>gr` and `<Leader>gR` — are keys gitsigns had already
put on that buffer. So a file you had reviewed once came back with no reset
keys at all for the rest of the session. `signs.remap()` re-applies them from
the `view_closed` hook, `vim.schedule`d because the detach has not happened yet
when the hook runs. Any *new* buffer-local key that collides with one of
Diffview's `view` maps inherits this problem and has to be re-applied there too.

A review lives in its own tabpage, so a failing task **will** open `core.pane`
inside it and take height from the panes. That is deliberate and unsuppressed —
the contract that a failing build shows itself outranks the layout — and if it
turns out to be annoying, the fix is to route the pane to the previous
tabpage, not to silence it.

Two commands, both about a review that went sideways: `:DiffviewClose` is
replaced so a typed close gets the same prompt as `q`, and `:ReviewFinish`
settles a review whose tab was closed directly. There are no other `:Git*`
commands.

Deliberately not ported: the old `git_stash.lua` (Neogit owns stashing),
`diff_keys`' persistence of the legend's hidden state, and gitsigns'
`<Leader>gd` buffer-local override, which existed only to beat an AstroNvim
mapping that no longer exists. Kept from the old stack because each one encodes
a bug already paid for: the `'readonly'` hold, the bottom-up hunk application,
the extmark marks, the `gf` takeover, and the inline-preview `tabstop` fixup —
gitsigns builds that float with `nvim_create_buf` and copies only `filetype`,
while editorconfig sets indent width per file off `BufReadPost`, which a scratch
buffer never fires, so every old line lands `(difference × depth)` columns off.

## The assistant

`lua/plugins/assistant/` is the coding agents, on the `<Leader>a` prefix the keys
table has always reserved: Claude Code and Codex, whichever of `claude` and
`codex` is on `PATH`. `agents.lua` owns their terminals; `coder/claudecode.nvim`
is kept only as the IDE websocket server, so a Claude knows which buffer and
selection you are on and its edits arrive as a diff with accept and deny. Its
`terminal.provider` is a table that opens nothing: claudecode manages one
terminal, and this layer needs several. It is not `none`, because the provider's
`get_active_bufnr` is the only buffer claudecode keeps out of selection tracking,
and with `none` entering an agent told Claude it was *In 1* — the basename of
`agent://claude/1`. The table answers with the current instance's buffer, which
entering any agent makes current. A Claude is started with the server's port in
`CLAUDE_CODE_SSE_PORT` and loopback in `no_proxy`, the same environment
claudecode would give its own terminal, so every Claude instance shares the one
server. Codex has no IDE protocol and gets text only. A directory rather than a
file for the same reason as `plugins/debug/` and `plugins/git/`: lazy's `lsmod`
is non-recursive, so `agents.lua` and `health.lua` are never mistaken for specs.

**The instances come back with the session**, each resuming its own
conversation. A new Claude is started with `--session-id`, so its id is known;
*Continue* takes the newest conversation in the cwd, which is the one the CLI
picks; anything else — *Resume*, or Codex, which takes no id — is found at
exit as the newest conversation in its cwd modified since it started and not
claimed by another instance. Two Claudes resuming in the same directory can
therefore swap conversations, and a `/clear` is not followed. A conversation
whose file is gone starts fresh.

**Several instances, one panel.** Each agent is a terminal buffer named
`agent://<id>/<n>`; one right split per tab shows the *current* one, found again
by its `assistant_panel` window variable. `<Leader>aa` lists the open instances,
newest first, then New, Continue and Resume for each installed agent. `<Leader>af`
shows and focuses the current instance, and hides the panel when it is already
focused. `<Leader>A` is the toggle, the agent's `<Leader>t`: it hides a visible
panel from any window, returning to the window it came from, and otherwise shows
the current instance, starting the first installed agent when none is open. It
is outside the `<Leader>a` prefix because binding the prefix itself would make
every agent key wait out `timeoutlen`. Entering an agent's buffer makes it current. An instance that exits 0 is
forgotten; one that fails stays listed with its exit code, so the error can be
read, until the panel switches away from it or its buffer is deleted — a key
pressed in an exited terminal does that, and the instance leaves the list with it.

**`<Leader>ab` and `<Leader>as` type into the current instance, never all of
them.** claudecode's `at_mentioned` is a broadcast to every connected client, so
with two Claudes open it would reach both. The mention is a bracketed paste —
`@path`, and `#L10-20` for a Claude selection — relative to the instance's cwd,
so it does not open the agent's own `@` file search. `<Leader>as` in a
`snacks_picker_list` sends the picker's selection.

**A workspace reaches the agent as `--add-dir`.** An instance starts in the
current directory, which the workspace follows, and every other workspace folder
is passed as `--add-dir <folder>` — both CLIs spell it the same, and Codex's
`resume` subcommand accepts it too, so the flags go last. Folders added after an
instance starts reach the next one only.

**Claude writes to disk; a review holds its buffers in memory.** This is the
hazard the Git section warns about under a different name — *"whoever adds a
formatter or an autosave has to suspend it here"* — except an agent writes from
outside the editor, so there is nothing to suspend. The decision is to **warn
once per review and allow it**: `<Leader>a` keys that can reach the agent call
`plugins.git.review.held()` first and say how many files are being held off disk.
Once, not every press — the choice is yours to make and restating it is noise.
The call is a `pcall`, the same shape and for the same reason as `roslyn.lua`
reaching for the Unity root: deleting `lua/plugins/git` must leave this working.
`review.held()` exists for this caller alone; `health.lua` checks it still
answers, because a `pcall` that starts failing goes quiet rather than loud.

**A file Claude edits reloads silently only if its buffer is saved.** `'autoread'`
already reloads an unmodified buffer, and claudecode reloads after an accepted
diff — but only unmodified ones — so the reload prompt means unsaved edits were
still in the buffer. `core.autosave.flush()` writes every modified file buffer on
`FocusLost`, `BufLeave` and `TermEnter`: typing into the Claude split, or leaving the editor
for a Claude outside it, settles the buffers first. It goes through the same eligibility check, so a review's
held buffers, a diff and a `readonly` file are still left alone and
`core.autosave.writing()` still reports it as an autosave. A buffer edited
*while* Claude is working is a real conflict and still prompts.

**The terminal is a right split, not `core.pane`.** The strip is last-writer-wins
by design, so a chat you keep open all day would be evicted by every failing
build. A side panel claims nothing `core.pane` owns, and `mksession` leaves
terminal windows out of the layout, so the panel never comes back empty.

Deliberately not here yet: the **explain and discuss** half — a read-only
`claude -p` into a float, with `--restricted` on the deep variant so it can chase
a call into the next file, and a generated `--session-id` so "discuss this" can
resume that exact conversation in the terminal. The treesitter context in the old
`user/ai_explain.lua` is the part worth keeping. It needs no plugin, which is
most of why it can wait. Inline completion is not here either: it is Copilot,
native, and lives in `core/copilot/` — see Completion and inlay hints.

## Collaboration

`lua/plugins/collaboration/` is Teamtype: live co-editing of a folder with other
Neovim and VS Code users, through teamtype-nvim and the `teamtype` daemon. It is
deliberately minimal — no keys, no panel, no peer colours. `<Leader>r` carries
Run → *Share this folder*, *Join a session into this folder* (asks for the code)
and *Stop sharing*, and Inspect → *Follow a teammate*. The daemon is a
`core.task` with `queue = false` and focus, because the first run asks y/N in
the pty and the join code is printed there.

**The plugin loads only where a daemon is running**: on `BufReadPre`/`BufNewFile`
under a `.teamtype/` that holds a `socket`, or when a share starts. `.teamtype/`
outlives the daemon, so the directory alone is not the test, and loading costs
something everywhere: the plugin installs a global no-op `FileChangedShell`. Its
`root_dir` is ours and answers only under a live socket. Buffers already open
when a share starts are attached by replaying `BufRead` inside each of them.

Four things are patched around the plugin, each measured:

- 0.13 removed `vim.lsp.util._get_line_byte_from_position`. Without it no
  teammate's edit was applied and no cursor drawn; `restore_line_byte` puts it
  back only if it is missing.
- Its `open` callback disables writing in **whichever buffer is current** when
  the daemon answers, so a buffer loaded in the background made `:w` a silent
  no-op in an unrelated file. `wrap_connection` runs that callback inside the
  buffer it is about.
- A write is a no-op that leaves the buffer modified, so quitting asked to save
  a file the daemon had already written. A buffer-local `BufWritePre` clears
  `'modified'`; autosave and the quit path then behave as for any file.
- A lost connection leaves the buffers unmodifiable with writes still a no-op.
  The connection's `on_exit` is wrapped to undo both and restore `'autoread'`, so
  after *Stop sharing* the files are ordinary again without a restart.

**Follow is a float, not your cursor.** The plugin's `:TeamtypeFollow` moves your
own cursor and stops at the first key, which is useless while reading. *Follow a
teammate* opens a non-focused float top-right that shows the teammate's file and
moves with their cursor, across files; your windows are untouched. It is a float
because a split inside a review's tab is one Diffview folds into its layout.
Peers are learned by wrapping `teamtype.cursor.set_cursor`, so only a teammate
who has moved since the plugin loaded can be followed.

A review or an agent in a shared folder **warns once per editor session**, from
`User DiffviewViewOpened` and `BufEnter agent://*` — the layer names those events
rather than requiring either plugin. A review holds files in memory while
teammates keep writing them, and an agent's disk writes reach every teammate.

`:checkhealth plugins.collaboration` reports the binary, and any other
`teamtype` it shadows on `PATH`.

## Diagnostics

`core/diagnostics.lua` is the one `vim.diagnostic.config` call, made from
`init.lua` before anything can report a diagnostic. It is core because it names
no plugin and no language: a server-specific opinion is server settings, and a
picker over the list is snacks' business.

**Errors render inline, and only on the cursor's line.** `virtual_lines =
{ current_line = true }` with `virtual_text = false`. The reason is message
length: rustc and roslyn both write several lines with a caret diagram, which
end-of-line virtual text truncates to uselessness and full-file virtual lines
turn into a file where the code is a minority of the screen. Cursor-scoped
expansion is the middle that keeps both. The update is native and happens on
`CursorHold`, so it is paced by `'updatetime'` — 250 here. There is no
`CursorMoved` autocommand to add; `vim/diagnostic/_handlers.lua` owns it.

**They also render while you type, and that costs two things.**
`update_in_insert` is on, because with it off `_display.lua` defers every
publish to `InsertLeave` and nothing at all appears in insert mode. That alone
is not enough: the `current_line` handler renders from `CursorHold`, which has
no insert-mode counterpart in `on_line_hold`, so the block stays under the line
it was last published for while the cursor walks away from it — measured, and
the reason `core_diagnostics` is a `CursorMovedI` autocommand calling
`diagnostics.on_insert_move`. It re-shows only when the *line* changed, not on
every keystroke, and only while the handler is cursor-scoped: widened to every
line by `<Leader>uv` the publish already draws them all, and a re-show per line
would be a whole-file render for nothing.

**An edit in one file re-checks the others.** A pull server (roslyn) is asked
again only about the buffer that changed — Neovim ignores the
`interFileDependencies` flag every roslyn identifier sets — so adding an
overload left the caller's CS1503 standing until it was typed in. On the
`didChange`, `core_diagnostics` marks the client's other buffers stale; 500 ms
after the last change the stale ones on screen are re-pulled, and the rest on
`BufEnter`, only for identifiers that declare the flag. Those requests carry no
`previousResultId`, which is private state, so the server answers in full; a
list identical to the one on screen is dropped rather than set, because
re-setting it redraws every inline block and the other split flickered on each
pause in typing. Not through
`workspace/diagnostic/refresh`: that handler also starts a workspace pull, 8 s
on the Unity solution and immediately re-issued. Listing the identifiers needs
the private `Client:_provider_foreach`, which warns once if it disappears —
the `vim.lsp.diagnostic._refresh` it replaced had already vanished silently,
taking roslyn's re-pull after project load with it.

`<Leader>uv` widens the same handler to every line for the times the whole
file's errors are the question, and says which mode it landed in. It is a
scope toggle, not an on/off — hiding diagnostics entirely is still
`<Leader>ud`.

`<Leader>ue` narrows signs, underlines and the inline block to errors, for the
times warnings are noise. `diagnostics.lua` rebuilds the whole
`vim.diagnostic.config` from its state on every change, so the scope and the
severity filter never overwrite each other. A **review suspends it** the same
way it suspends code lens: `view_enter`/`view_leave` in `plugins/git/init.lua`,
by name, following the tabpage — and an explicit `<Leader>ue` clears every
suspension, so the key always changes what is on screen. The statusline counts
are not filtered; they are the answer to what was hidden.

Signs carry the same two glyphs the statusline counts with, so the gutter and
the status row agree. `severity_sort` is on.

## Code analysis

`lua/plugins/code-analysis/` is SonarQube for IDE — `sonarlint-language-server`
through `sonarlint.nvim` — in **connected mode** against the work server, so the
rules that fire locally are the server's quality profile and an issue resolved
there as won't-fix or false positive stays hidden here too. What it does not
reproduce is the quality gate's *metric* conditions, coverage and duplication:
no local issues means no rule violations, not a green gate. The PR analysis is
still the final word.

**Open buffers only.** The server analyses what it is told is open —
`shouldAnalyseFile` answers from the buffer list — and never the whole project.
The issues are ordinary diagnostics in the client's own namespace, so everything
in Diagnostics above applies to them unchanged.

It is a plugin rather than a native `vim.lsp.config` because the server is not
plain LSP: it asks the client for its token, for which files are open, whether a
file is ignored by git and a dozen other `sonarlint/*` requests, and the plugin
is those handlers. Its one entry point is `setup`, which starts a client per git
root on `FileType` — so it attaches to a review's `diffview://` panes as well,
and `control.lua` detaches it from any buffer that is not a file.

**Opt-in per device**, like Copilot: nothing loads until `lua/user` calls
`require("plugins.code-analysis.control").enable { url = ..., projects = ... }`.
The URL is read from `$SONAR_HOST_URL`; the token from `$SONAR_TOKEN`, or from a
`token` function for a keyring. Neither is ever written into the repository.
`projects` maps a git root to its project key; a root with no entry falls back to
`sonar.projectKey` in a `sonar-project.properties`, and with neither it runs in
local mode on Sonar's default rules. The Unity repository is shared, so its key
belongs in `lua/user`, not in a `.sonarlint/` folder committed for everyone.

**A bound project analyses nothing until its first sync succeeds.** Off the VPN
the server fails with a `NetworkException` that only reaches its log, and the
buffer simply stays clean. `:checkhealth plugins.code-analysis` asks
`api/authentication/validate` with the token — on curl's stdin, never its argv —
and is the first thing to reach for when Sonar is quiet. After one sync the
rules are cached under `~/.sonarlint`.

The plugin layer names no language. A language asks through its `plugins` key
with an `optional` fragment carrying `opts.languages.<name>`: the analyzer jars,
the executables it needs, a function for `init_options` given the install paths
and one for per-root `settings`. `lang/csharp/analysis.lua` is the only one
today: `sonarlintomnisharp.jar` with the bundled OmniSharp, which needs `dotnet`
and is a **second C# process** beside roslyn_ls, loading the same solution —
measured at about twenty seconds to the first issue on a small project.

**On the Unity solution OmniSharp loads projects on demand, and that is set by
hand.** A full load of `display_master.sln` takes about 85 s, past the 60 s the
bridge waits, and the bridge then analyses the file *without C#* and publishes
an empty list — a clean-looking buffer that is simply wrong. The server's own
`omnisharp.enableMsBuildLoadProjectsOnDemand` cannot fix it: it forwards it as
`sonar.cs.internal.loadProjectOnDemand`, one letter off the
`loadProjectsOnDemand` the bridge reads. So `lang/csharp/analysis.lua` passes
`sonarlint.analyzerProperties` itself, and those **replace** the properties the
server computes rather than adding to them, which is why the solution path and
`useNet6` are restated there. On demand, a file is analysed in about 16 s.
Loading the whole solution with a longer timeout was measured too, and agreed
with CI *less*: 19 of the PR's issues in untouched files went missing against 9
on demand — rules that depend on resolved types behave differently with more of
the solution loaded. Neither matches CI exactly; on demand is the closer one.
If the solution load ever times out anyway, `control.lua` sees the log line,
warns, and does not count that analysis. The
install is found at mason's package directory or `$SONARLINT_HOME`, and started
as `java -jar` directly; Java 17 or newer, through `$JAVA_HOME` or `PATH`.

**Progress comes from the log, not the server.** Sonar's own `$/progress` for
an analysis is a begin at 0% and an end with nothing between, which read as
stuck. The analyzers log `3/12 files analyzed` instead, about every ten seconds,
so `control.lua` turns those lines into `report`s on the analysis token through
Neovim's own `$/progress` handler, and the statusline needs no special case. The
steps are coarse: a two-file analysis moves once.

**A publish from an analysis the buffer has outrun is dropped.** Sonar's
`publishDiagnostics` carries no `version`, so Neovim applies whatever arrives,
and an analysis started before the last edit placed every issue on its old line
— measured at 8 of 8 on the wrong line while adding lines. Each publish moved
every underline, sign and inline block below the edit and the next moved them
back, which was the whole window blinking as you typed. `control.lua` records
each buffer's version from the batch's `Starting analysis` log line and drops a
publish when the buffer has changed since; every change starts another
analysis, so the current issues land once typing pauses. A dropped publish
still counts towards *analysed*, because the batch did finish.

**What CI found is a list, not diagnostics.** Inspect → *Show the pull
request's issues on SonarQube* finds the PR whose branch is the current git
branch through `api/project_pull_requests/list`, and opens its open issues in a
picker with the quality gate in the title. The preview is *why* — the rule's
description sections, HTML turned into markdown by `html.lua` — and `<CR>` goes
to the code. Like Unity's compile messages, the report is only as fresh as the
analysis, so in the diagnostic namespace a fixed issue would keep answering `]d`;
the live server already covers what is open. Lines belong to the analysed commit
and drift once you edit. A branch with no PR says *No PR* and nothing else, and
a 404 from that endpoint means the server has no PR support at all: Community
Build reports PRs only with the community branch plugin installed.

**The report is cached, and only the action refreshes it.** Each fetch is
written to `stdpath("state")/sonar/`, one file per repository and branch, and
`<Leader>si` shows that file with its age in the title — no request at all. It
fetches only when nothing is stored for the branch yet, since an empty answer
would teach nothing. `<Leader>si` is a key on the plugin spec rather than in
`core/keymaps.lua`, so it is lazy's key and loads nothing until pressed; on a
device that has not opted in it says so. It is deliberately not folded into
`<Leader>sd`: those are the live diagnostics, and a cached report among them is
the stale-diagnostic problem by another route.

**Fixes are checked against the live analysis, never written back.** Every
time the list opens, each issue whose file Sonar has analysed in this session
is matched against that buffer's live Sonar diagnostics; an issue nothing
matches is *fixed locally* — dimmed, ticked, sorted last and counted in the
title. Matching is by rule and message first, because the message names the
symbol and survives lines moving under an edit, nearest line breaking ties; a
message reworded by a different analyzer version falls back to the same rule
within five lines; ` [+1 location]`, which the server appends to some live
messages, is stripped first.

**Only a file that changed since the fetch can have fixed anything.** The local
analysis sees a different build from CI and disagrees on some rules, so
matching an untouched file would mark real issues fixed. A fetch records `HEAD`
and the files already edited at that moment; *changed* is `git diff` against
that commit, those files, and any buffer with unsaved changes. The analysed
commit from `api/project_analyses/search` is no use as the base: a Bitbucket PR
pipeline analyses a merge with the target, and on PR #82 that commit differed
from the working tree in 98 files.

**"Analysed" means the batch finished, not that something was published.** The
server analyses every open file as one batch and streams issues while it runs,
so mid-batch publishes are partial — taking the first one as the answer marked
73 of 74 issues fixed. `control.lua` wraps the client's `window/logMessage`:
`Starting analysis with configuration` lists the batch's input files,
`Analysis detected N issues` closes it, and the final publish for each file
arrives *after* that line, so a file counts as analysed from the first publish
that follows it (or two seconds later, if none comes). A new batch un-marks its
files until it finishes. The saved report is never changed; the next fetch
replaces it.

**`<Leader>sI` is the live analysis narrowed to your own lines**, for a branch
with no PR yet or a codebase whose existing warnings would bury yours — the same
reason the PR gate looks only at new code. *Changed* is every line that differs
from the merge-base with `origin/HEAD`, committed or not, unsaved edits
included: each buffer is diffed against the base with `vim.diff`, because the
diagnostics sit on the buffer's lines and not the file's. Only an issue that
*starts* on a changed line is listed, which is where CI attributes it too. Every
changed file Sonar handles is loaded hidden, like the re-analyse action below,
and the list waits for their batch, so the first press on a large branch is
slow. Nothing is cached, and it needs no project key — it works in local mode.
`origin/HEAD` is git's own pointer; a clone where it is unset says to run
`git remote set-head origin --auto`. It is also Inspect → *Show Sonar's issues
on the lines I changed*.

Inspect → *Re-analyse the PR report's files locally* is how changed files that
are not open get checked. Sonar analyses open buffers only, so it loads them as
hidden, unlisted buffers with `bufload`, waits up to five minutes for their
batch to finish, and opens the list. They **stay loaded**: unloading one discards its
analysis, which `BufUnload` forgets. Roslyn attaches to them too, so the first
run on a large PR is slow. Quality gate metrics are not re-evaluated; the title
keeps CI's verdict.

Paths in the report are relative to wherever the scanner ran, which for a .NET
solution is often a subdirectory of the repository, so a path that is not under
the root is matched against the tail of `git ls-files`. Since 2026.2 the rules
API strips descriptions from anonymous requests, so without a token the preview
says so rather than showing an empty pane. Everything goes through `api.lua`,
which hands curl the token on stdin, the same as the health check.

`<Leader>r` also carries Inspect → *Show the Sonar connection* and Open → *Open the
project on the SonarQube server*. Resolving an issue on the server and
deactivating a rule are the server's own code actions, on `gra`.

## Format on save

`core/format.lua` runs `vim.lsp.buf.format` from a `core_format_on_save`
`BufWritePre` autocommand. It is **off at startup** and `<Leader>uf` toggles it
for the whole editor, for this session only. It covers every write, autosave's included, so
what reaches disk is formatted. It uses whichever attached server answers
`textDocument/formatting`, and does nothing when none does. Those that have it
switched off — lua_ls and vtsls — stay unformatted. It skips readonly buffers
and diff windows: a review holds its buffers readonly, and reformatting one
would trigger the W10 sleep and shift a diff side away from the other.
`gq` is still the way to format by hand.

## Completion and inlay hints

Completion is **blink.cmp**, and it is explicitly **temporary**. It is the one
plugin here that exists to work around a bug rather than to add capability, so
it carries a removal note at the top of `plugins/completion.lua`. When native
`'autocomplete'` works, delete that file and re-enable the option.

The native path underneath still works and is the fallback: `'complete'` is
`.,o,w,b` so `<C-x><C-o>` and `<C-n>` search the buffer, the LSP (`o` is
omnifunc, which 0.13 points at the server on attach) and other buffers
together, with `completeopt` at `menu,menuone,noselect,popup,fuzzy`. Leave
both set — they cost nothing and they are what the config returns to.

**`'autocomplete'` is off, deliberately.** 0.13 added it, and on this nightly
it corrupts the buffer whenever the LSP is a `'complete'` source: `CompleteDone`
fires with reason `accept` while `complete_info().selected` is `-1`, and the
item's text edit is applied mid-typing. Typing `l`, `e`, `t` in a Rust buffer
produces `include_bytes!(let)`. Bisected: present with `fuzzy` on or off, at
`autocompletedelay` 75 and 400, with `preselect` removed, and with
`commit_characters = false`; absent when `o` is dropped from `'complete'`, and
absent when `'autocomplete'` is off. It is the `'autocomplete'` + LSP-omnifunc
combination, not our settings. Re-test on a newer nightly before re-enabling,
and reproduce with `l`,`e`,`t` in a Rust buffer rather than trusting the option
list.

Note the coupling: `menu`/`menuone`/`noselect` are *ignored* when
`'autocomplete'` is on but *required* for the popup to appear when it is off.
Whoever flips that option has to fix `completeopt` in the same commit.

`vim.lsp.completion.enable(..., { autotrigger = true })` was tried as the
alternative auto-popup path and produced no menu at all. Not understood; it is
not a substitute yet.

blink's auto-brackets run on the item's **kind** only. Its semantic-token
resolution is off because it reads the highlighter's tokens from *before* the
edit: typing `if (` in front of `SetupCamera();` and accepting the field
`isReady` produced `isReady()`, since the stale `SetupCamera` method token still
covered the cursor's column. Kind resolution already bracket-completes methods
from roslyn and lua_ls, and blink blocks Rust and C++ itself.

**Inline suggestions are Copilot, and Copilot is native, not a plugin.** 0.12 added `vim.lsp.inline_completion`, which
draws ghost text from any server answering `textDocument/inlineCompletion`, and
`copilot-language-server` is such a server. copilot.vim and copilot.lua both start
that same server and then draw the text themselves, so neither earns a spec.
`core/copilot/` declares the server, owns the on/off state and its suspensions in
the shape of `core/codelens.lua`, and registers a `<Leader>r` provider whose
Maintenance actions sign in and out. It names a service, not a plugin or a
language, which is why it may live in `core`.

**It is opt-in per device.** Nothing starts it until `lua/user` calls
`require("core.copilot").enable()`, because it is a paid account and that is a
work-vs-home difference. Installing is `:MasonInstall copilot-language-server`;
sign-in shares `~/.config/github-copilot` with every other Copilot client, so a
machine already signed in elsewhere needs nothing more. The server refuses Node
older than 22.13 and mason's npm install leaves out the native binary the
launcher would otherwise fall back to, so on a machine whose system Node is
older `enable { node = ... }` names a newer one; this device passes the newest
nvm one. `:checkhealth core.copilot` checks the binary, the Node version and
whether the server is running.

Accepting is **`<Tab>`**, declared in blink's keymap as `core.copilot.accept()`,
then `snippet_forward`, then `fallback`, so with no ghost text it is the snippet
jump or a plain tab. It once shared `<C-l>` with blink, menu first, and that
lost: the menu is open on nearly every keystroke, so the ghost text was almost
never what `<C-l>` took. Two things on screen need two keys.
`<M-]>`/`<M-[>` cycle candidates. `<Leader>uA` is the global toggle and clears
every suspension, like `<Leader>uc`. Zen and a review suspend it by name, the
former because zen is for reading, the latter because ghost text in a diff pane
pushes the two sides out of line. Commit messages, rebase todos and `.env*`
files are refused in `root_dir`, so the server never sees a secret.

What native does not do is **frecency** — it never learns which candidates you
accept. That, plus a working auto-popup, is what would justify blink.cmp.

Inlay hints are **on by default**, enabled from the `core_inlay_hints`
`LspAttach` autocommand, guarded on the client advertising
`textDocument/inlayHint`. `<Leader>uh` toggles them. Per-server tuning is
server settings, not core's business: rust-analyzer's live in
`lang/rust/init.lua`, trimmed to type, parameter and chaining hints with
closing-brace and lifetime-elision hints off, because those two are what turn
a dense file into noise.

Roslyn's live in `lang/csharp/roslyn.lua` and are **two gates and their
children**, which is the part worth knowing:
`csharp_enable_inlay_hints_for_types` and
`dotnet_enable_inlay_hints_for_parameters` each default to false and each
silently discards the sub-options underneath it. Setting only the children —
which this config did — renders no type hints at all and only literal
parameter hints, so `var thing = GetThing()` was bare. Both gates are open now
and every child under them is stated.

The suppression rule is **exact name match and nothing wider**.
`dotnet_suppress_inlay_hints_for_parameters_that_match_argument_name` is on, so
`SetColor(color)` is bare; the other two are written as `false` rather than
left out, because they are a decision. `..._differ_only_by_suffix` would drop
the hint from `SomeFunction(nameText, 30)` and `..._match_method_intent` from
`SetColor(GetName())`, and both of those are the cases the hints exist for.
Roslyn does not read `GetName()` as matching a `name` parameter, so
`SomeFunction(GetName(), 30)` keeps its `name:` — which is the whole point.

These reach the server at `initialize`, so changing one needs a restart rather
than `<Leader>uh`, and Unity inherits all of it: `unity` declares no `lsp` key
and `csharp` owns roslyn_ls for those buffers.

Code lens is **on by default and global**, unlike the per-buffer inlay hints
above. `core/codelens.lua` is the only writer: it sets the global marker at
startup and `<Leader>uc` flips it for every buffer at once. There is no
`LspAttach` hook for it — `vim.lsp.codelens.enable` with no `bufnr` filter sets
`vim.g._lsp_enabled_codelens`, which is what a client consults as it attaches, so
a buffer opened later inherits the state without one.

A **review suspends it**, as it does the diagnostics filter, because a lens takes a screen row and the two sides of
a diff then stop lining up. `plugins/git/init.lua`'s `view_enter`/`view_leave`
hooks are what do it, so the suspension follows the review's *tabpage* rather
than its lifetime and a file open in another tab keeps its lenses. Suspension is
by name (`core.codelens.suspend`/`resume`), and an explicit `<Leader>uc` clears
every suspension — a key the user pressed outranks one the config suspended,
which is what makes the toggle work inside a review rather than reporting a
state that is not on screen.

0.13's `vim.lsp.codelens.enable` is the `vim.lsp._capability` machinery that
`inlay_hint.enable` uses, so refresh is viewport-driven and resolution is on
demand — the `CursorHold`/`InsertLeave` refresh autocommand every guide tells
you to write is obsolete here. Do not add one. Running a lens is `grx`, a 0.13
default, which is one more reason not to bind bare `gr`.

There is **one** retry, and it is not a refresh loop. A `codeLens/resolve` that
the server answers `-32801 ContentModified` — which rust-analyzer does for the
first lenses in a file while it is still loading the workspace — is logged and
dropped by `codelens.lua`, and the row has already been marked current, so
nothing ever asks again: the lens is a blank placeholder until an edit bumps the
document version. That is the "the lens only appears once I start typing"
symptom. `core_codelens` therefore also watches `LspProgress` with `pattern =
"end"` and, **only** for a buffer that still holds an unresolved lens, toggles
`vim.lsp.codelens.enable` off and on for it, which is the supported way to force
a fresh request. The unresolved check is what keeps this from being the refresh
autocommand the paragraph above forbids: it fires for the server that answered
too early and for nothing else. It asks `core.codelens` first, because a
per-buffer re-enable would otherwise put lenses back in a review the tabpage
hook had just taken them out of.

**Unresolved means on screen and still unresolved 1.5 s later.** Native
resolution is viewport-driven, so every lens scrolled out of view is unresolved
by design; counting those made the check true in nearly every buffer, and since
roslyn and Sonar both report progress after an edit, each `end` wiped every lens
in every visible C# window — the rows vanished and came back, which was the
flicker. The delay lets a resolve that is merely in flight land first. A lens
that failed and was then scrolled away is not retried; the next edit fixes it.

**"Still unresolved" means the same lens, from the same server.** Checking
whether *any* lens was unresolved 1.5 s after the `end` was not enough: every
edit replaces a server's lenses with fresh unresolved ones, so while typing the
answer was nearly always yes, and Sonar — which reports progress on every
analysis and has no lenses — wiped roslyn's lenses each time, about every two
seconds. So the `end` records which of *that client's* on-screen lens objects
are unresolved, and the retry fires only if one of those same objects still is.
A lens an edit replaced never matches; a resolve that was dropped always does.

What the lenses are for is **counts**: references and implementations, the
questions `grr`/`gri` answer but that a count answers without leaving the line.
rust-analyzer's `lens.run`/`lens.debug` are therefore **off**, but only as a
matter of taste: `<Leader>r` carries both, and a lens above every `fn` costs a
screen line each. They work if turned on — rustaceanvim's `ftplugin/rust.lua`
registers `rust-analyzer.runSingle` and routes it through `runnables.run_command`,
which is the executor slot that already lands in `core.task`.

What does need saying is `rust-analyzer.showReferences`: rustaceanvim's handler
for it is `vim.lsp.buf.implementation()` regardless of which lens was run, so a
"3 references" lens navigates to implementations and bypasses the picker. The
lens carries its own locations in `arguments[3]`, so `lang/rust/lens.lua`
replaces the handler and shows those, `focus = "list"`, like the rest of the `gr`
family. It installs from a `FileType rust` autocommand inside a `vim.schedule`,
because rustaceanvim registers its version from an ftplugin on that same event —
scheduling is what puts the override after it instead of under it.

Roslyn's `dotnet_enable_references_code_lens` is on with the caveat written
beside it: `background_analysis` is scoped to `openFiles`, and a reference count
is only as good as the analysis behind it, so a Unity solution will undercount.
That is the honest trade against whole-solution analysis never settling.

Deliberately not built yet: **per-symbol suppression** — hiding the lens or the
hints for one function, one class, or one parameter, stored per project. There
is no seam for it in either API (`enable` filters by buffer and client, nothing
finer), and the two features are not equally cooperative if it is ever wanted:
`inlay_hint.lua` requests with a `nil` handler, so
`vim.lsp.handlers['textDocument/inlayHint']` is a documented place to filter,
while `codelens.lua` passes its own closure and never consults the handler
table. Filtering lenses means patching a private internal or rendering them
ourselves. `plugins/debug/breakpoints.lua` is the precedent for the per-project
store if that day comes.

LSP progress is shown in the global statusline. While idle it lists the clients
attached to the current buffer; while a client is working its current progress
replaces that list. Routine indexing does not produce notifications.

The statusline is native and lives in `core/statusline.lua`. `cmdheight=0`
lets `:`, `/`, `?`, messages and prompts temporarily cover that same final row.
Plugin-owned information is added with `core.statusline.register`, which is how
`plugins/git/status.lua` places the branch and `+`/`~`/`-` counts and
`plugins/grapple.lua` the tag list without making `core` depend on a plugin. A
client whose name is a plugin's internal string is relabelled the same way:
`core.statusline.label_client`, which is how `sonarlint.nvim` reads `sonar`.
The statusline carries the file name only for a window the winbar does not
dress — a terminal, a picker, a panel. A component's text is escaped
unless it sets `raw`, which is what lets the git counts carry their own
highlight groups; a `raw` component is responsible for its own `%%`.

**The path and the code context are the winbar**, `core/winbar.lua`, one row per
window: `l/c/winbar.lua › 󰊕 M.render`. It is a breadcrumb rather than sticky
context lines, because the question is "where am I", and a row of text answers
it without covering code. The symbols are `textDocument/documentSymbol`, so no
language is named and no plugin is involved; both response shapes are handled,
the flat `SymbolInformation[]` nested by range containment. Only containers are
shown — modules, types, functions — and a variable holding a closure is walked
through rather than named. The request is debounced after an edit and cached
per buffer, so moving the cursor only walks the cache. A server that answered
empty while it was still loading is asked again on its `LspProgress` end.

The path is `pathshorten`d, so every directory is one letter: a Unity or Rust
tree is deep enough that the whole path crowded out everything to its right.
`%<` sits at the front, so a narrow split drops the path before the innermost
symbol. Inactive windows render the same crumbs without colour.

**The winbar is window-local and yields.** It is set only on a non-floating
window showing a named file with `buftype` empty, and never in a diff: the git
hud is the single writer of the winbar in a review, and a crumb row on one
side of a plain `:diffthis` would put the two sides out of line. `update`
leaves any local winbar it did not write alone, which is what keeps it off the
hud's windows. `DiffUpdated` is what removes it when a diff starts; nothing
fires on `:diffoff`, so the row comes back on the next enter.

## Rename and code actions

Both show what they will change before they change it, and both are core:
they speak LSP and name no plugin.

**`grn` is `:Rename` with an `inccommand` preview.** The command line opens as
`:Rename oldname`; as you type, the buffers on screen change in place and the
`inccommand=split` window lists every occurrence in every file, with the new
name in it. `<Esc>` leaves nothing behind, because Neovim undoes whatever a
preview callback did. The preview must answer synchronously on every
keystroke, so the positions are asked for **once**, when `grn` is pressed, by
sending `textDocument/rename` with a sentinel name (`old .. "_nvimrenamepreview"`)
and substituting the typed name for the sentinel in the returned edits. That is
what makes the preview exact rather than a guess from references: rust-analyzer
renaming the `x` in `Foo { x }` returns `Foo { x_nvimrenamepreview: x }`, and
the preview shows the field shorthand expanding. `<CR>` sends a **second**,
real rename with the typed name, so the server still validates it, and a
summary names the occurrence and file count — the native rename is silent,
which is how a rename touching an unexpected file goes unnoticed.

The prepared state lives only for the command line `grn` opened: `CmdlineLeave`
clears it on the next tick, which is after `:Rename` has run. A `:Rename` typed
by hand renames without a preview. `grn` is therefore a **global** override —
it needs no buffer-local copy, since with no client it only says so.

A preview needs a UI: headless Neovim skips `inccommand` entirely, even for
`:s`. Test it under a real terminal (tmux works) rather than concluding from a
headless run that it is broken.

**`gra` previews each action as a diff.** The native code action sends
`kind = "codeaction"` through `vim.ui.select`, and `picker.sources.select.kinds.codeaction`
in `plugins/snacks.lua` gives it a preview pane — the per-kind mechanism
`<Leader>r` already uses. The layout is written out whole rather than as a
tweak of the `select` preset, which hides the preview and whose child windows
merge by position. The list carries its own height: left unsized, snacks fits it
to `lines * 0.8 - 10`, which is fractional, and a long Rust list then fails in
`nvim_win_set_config`. `core.code_action` resolves an action that arrived without
an edit (`codeAction/resolve`, which is how rust-analyzer sends nearly all of
them), caches the result per action, and redraws the preview when it lands if
that action is still under the cursor. The diff is `core.workspace_edit`
applying the edit to a copy of the lines — nothing touches a buffer — and is
rendered by snacks' diff previewer. An action that only runs a server command
says so instead of showing an empty pane. Snippet markers (`$0`, `${1:name}`)
are stripped from the previewed text, because rust-analyzer sends snippet
edits and the preview should show what lands, not the template.

## Spelling

Native `'spell'`, English, switched on per window from a `core_spell` `FileType`
autocommand for every file buffer — never a picker, a terminal or a
`diffview://` side. In code, treesitter limits it to comments and strings, so
identifiers are not flagged; `spelloptions=camel` checks the words inside
`myVaraible` and `spellcapcheck` is empty because a comment starting lower case
is not a mistake. `<Leader>us` is the per-window toggle. Words added go to
`stdpath("data")/spell`, outside the repository.

**Fixes are `gra`, from an in-process language server.** `core/spell.lua` is a
`vim.lsp.start` client whose `cmd` is a Lua function rather than a process, and
it answers only `textDocument/codeAction`: the spelling suggestions for the
misspelled word under the cursor, and *Add to the dictionary*. Being a client is
what merges them with the real server's actions in one menu, gives them
`core.code_action`'s diff preview, and makes `gra` answer in a markdown file
that has no server at all. It is one client shared by every buffer, hidden from
the statusline with `core.statusline.hide_client`, and `plugins/lsp.lua` sets
its picker keys only for a client that offers definitions, so a buffer with
only this one keeps the native `gd`.

The word is found with `[s` from one column past the cursor, never with
`spellbadword()` on the word itself: that ignores the regions treesitter and
syntax set and flagged code. `[s` honours them only with a UI attached, so a
headless test finds nothing — test it under tmux.

## Find and replace

`core/replace.lua` is `<Leader>sf` for the current file and `<Leader>sp` for the
project, both prefilled with the word under the cursor or the visual selection.
It opens a panel in a right split, shaped like a Neogit popup: `f` and `r` edit
what to find and the replacement in a one-line float laid over the field, and
the preview below follows every keystroke. `-c` `-w` `-l` are match case, whole
word and literal; the project adds `-.` hidden files, `-i` git-ignored files and
`=i`/`=e` include and exclude globs. `x` skips the line or file under the
cursor, `<CR>` goes to it, `R` replaces what is left and `q` closes. The
switches and globs are stored in `stdpath("state")/replace.json`; the two texts
are not. The defaults are exact: case, whole word and literal all on.

**ripgrep is the only matcher**, for the file as well as the project — the
buffer is sent on stdin, so unsaved text is what is searched. One engine means
the preview and the result cannot disagree, and regex mode is rg's syntax with
`$1` captures, which is what a VS Code search uses. rg's JSON has no
replacement text, so a replacement containing `$` costs a second
`--only-matching --replace` run, joined to the first by path, line and column.

Every match is applied only if its line still reads exactly what the preview
read; one that changed is left alone and counted. A loaded buffer is edited and
left to autosave, so `u` undoes it. A file that was not loaded is read with
`noautocmd`, written and unloaded again — no language server, formatter or
editorconfig runs for each of hundreds of files, and `'undofile'` still records
the change. A readonly buffer, which is what a review's hold is, is refused and
named. Past 5000 matches the search stops and `R` refuses rather than replacing
a set nobody has seen.

## Macros

`core/macros.lua` is the whole of it: `q<letter>` otherwise says nothing, and a
recording left running is how a stray `j` ends up in register `q`. A recording
puts  and the register beside the mode block, from `RecordingEnter` and
`RecordingLeave` in `core/autocmds.lua`. `reg_recording()` still answers *while*
`RecordingLeave` runs, so the redraw that clears the indicator is scheduled
rather than made inside the event.

`<Leader>q` and `:Macros` list the non-empty `a`-`z` registers with their
contents through `vim.fn.keytrans`, so `<Esc>` and `<CR>` read as keys rather
than as control characters, and `<CR>` runs the chosen one. Nothing distinguishes
a macro from a yank -- they are the same register -- so the list hides neither:
the ones recorded in this session carry a mark and sort first, most recent
first, and the rest follow in register order. `RecordingLeave` is what records
that, keyed by the lowercase register, because `qA` appends to `a`.

It is `vim.ui.select` rather than a picker of its own, which snacks owns, so
`core` still names no plugin.

## Keys

Prefixes in use: `<Leader>a` agents (and `<Leader>A` the panel toggle), `<Leader>f` find, `<Leader>s` search (and `sf`/`sp` replace), `<Leader>u` toggles,
`<Leader>w` write, `<Leader>b` buffers, `<Leader>r`/`<Leader>R` actions,
`<Leader>d` the debugger, `<Leader>t`/`<Leader>T` the terminals, `<Leader>l` the log console, `<Leader>q` the macro list,
`<Leader>o` servers, `<Leader>z` fullscreen zoom and `<Leader>Z` zen.
`<Leader>m`/`<Leader>M` and
`<Leader>1`–`<Leader>4`
are grapple. `<Leader>g` is git.

`<Leader>g` carries two layers that mean the same thing by different mechanisms,
which is deliberate: outside a review `<Leader>gr`/`gR` are gitsigns resetting
against the index, and inside one they are a **pending** revert that `q` decides
the fate of. Both roll back; the scope rule (lower is the hunk, upper is the
file) is the same in both. The in-review spellings are Diffview layout keymaps
and are therefore buffer-local to the diff, which is what keeps them from
leaking into ordinary buffers. `<Leader>cb` is the one key outside the documented
prefixes: it exists only in the `diff3`/`diff4` merge layouts, so it claims no
global prefix. `]g`/`[g` walk hunks and fall back to the native `]c`/`[c` inside
a real diff.

`<F5>` `<F10>` `<F11>` `<F12>` are continue and the three steps, duplicating
`<Leader>dc` `dn` `di` `do`. That is the second deliberate duplicate in this
config, on the same reasoning as `gd` for `grd`: the convention is worth more
than the uniqueness, and stepping is the one debug action pressed dozens of times
a minute. Every *other* debug key lives under `<Leader>d` and has exactly one
spelling. `<F1>` is the cheatsheet and is not part of the family.

Constraints that 0.13 and this layout impose, most of which already cost a
mapping once:

- `Q` is |multicursor|, not register replay. `<C-L>` clears cursors by default,
  but `<C-h>`/`<C-j>`/`<C-k>`/`<C-l>` are window navigation here and that takes
  precedence. Clearing moved to `<Esc>`, which wipes the `nvim.multicursor`
  namespace — the documented equivalent. If `<Esc>` is ever rebound, the clear
  has to go somewhere else first.
- `grn` `gra` `grr` `gri` `grt` `grx` are built-in LSP defaults. Binding bare
  `gr` makes all six wait out `timeoutlen`. Do not bind `gr`.
- The whole LSP navigation family lives on the `gr` prefix, including `grd` for
  definition, which 0.13 has no default for — vanilla `gd` is local
  declaration, not LSP. One prefix, one shape. `gd` is kept as an alias for
  `grd` because it is the cross-editor convention; it is the single deliberate
  duplicate in this config.
- `grd` `grr` `gri` `grt` are overridden to run the snacks picker rather than
  filling quickfix, because they all answer "which of these locations did you
  mean". `grn` `gra` `grx` are left alone — they act on the symbol and produce
  no location list. Overriding those would be churn.
- These are the only overridden defaults, and they are set buffer-local on
  `LspAttach`, so the global defaults survive untouched for any buffer without
  a client. `grn` is the exception: it is `core.rename`, global, and says so
  when no client can rename.
- A Danish layout needs AltGr for `|` and `\`, so anything reachable only
  through those gets a leader alternative. `æ ø å` map to `[ ] $` and their
  shifted forms to `{ } ^`, in all of normal, visual and operator-pending.
- **`j`/`k` move in every list.** In the snacks pickers that is plain normal
  mode (hence `focus = "list"`), and `<CR>` confirms — `l` is *not* bound there
  and is still a motion. In the completion menu the same shape is
  `<C-j>`/`<C-k>` with `<C-l>` to accept, because insert mode has no bare
  `j`/`k` to spare. Keep any new list UI on `j`/`k`.
- The `<Leader>r` menu starts in insert mode, so it follows the completion-menu
  shape instead: `<C-j>`/`<C-k>` are snacks' own defaults and still move, with
  `<Tab>`/`<S-Tab>` and the arrow keys added, and `<CR>` confirms. `<Esc>` is
  rebound to cancel in insert mode too: snacks' default cancels from normal mode
  only, so a prompt-focused menu would otherwise take two presses to dismiss
  where every other list here takes one.
- Window splits have no leader keys: `<C-w>v/s/c/o` are the native spelling
  and need no AltGr. `<Leader>w` is write, and detach's keys are `<Leader>W`.
- Insert-mode `<CR>` and `<BS>` belong to mini.pairs, which takes them only if
  nothing else has. Binding either one means reproducing `MiniPairs.cr()` and
  `MiniPairs.bs()` inside the new mapping.
- **Any two of `j`/`k` within 200 ms leave the mode** — `jj` `jk` `kj` `kk`, in
  insert, command-line and terminal mode alike, so the REPL and the prompts
  get it for free. Slower, and both letters are typed. It is not a two-key
  mapping: `inoremap jj` would time out on `timeoutlen`, which moves with the
  key hints, and would hold every lone `j` pending. Each letter is typed at
  once and the second checks the first's timestamp, then sends
  `<BS><C-\><C-n>`. `vim.on_key` counts typed keys so `j`, `x`, `k` does not
  count as a pair, and fed keys never trigger it. `<C-\><C-n>` rather than
  `<Esc>`, because the `<Leader>r` menu binds insert `<Esc>` to cancel, and
  there `jj` is meant to drop into the list so `j`/`k` move. The first letter
  really reaches the buffer (or the pty) before it is erased, so a `jj` still
  marks a buffer modified. It replaces AstroNvim's better-escape plugin.
- The scheme stops at three keys on purpose. `<C-h>` is backspace in insert
  mode and must not be bound. `<C-l>` is safe: there is no `i_CTRL-L`, only
  meanings inside the native completion machinery that blink replaces. It
  accepts the menu only; Copilot's ghost text is `<Tab>`.
- blink's `<C-y>` default is unbound rather than left as an alias, which keeps
  one accept key and restores `i_CTRL-Y` (insert the character above).
  `<C-k>` shadows digraphs (`i_CTRL-K`) only while the menu is open; blink
  falls back to the built-in otherwise.
- The grapple menu is the one place even `j`/`k` are not the whole story. It is
  a real,
  editable buffer — reordering tags is `dd`/`p` and the new order commits when
  the window closes — so `l` stays a motion and `<CR>` selects. Digits `1`–`9`
  are quick-select there, which means **counts do not work in that window**:
  `3G` selects tag 3 and closes rather than moving to line 3.
- The debugger keeps the `j`/`k` rule: `<Leader>dj`/`<Leader>dk` walk the stack
  frames, the dap-ui panes are ordinary buffers where `j`/`k` and `<CR>` already
  work, and the bottom strip cycles its occupants on `<Tab>`.

`timeoutlen` is 1000 while key hints are off. It was 400 globally, which
silently aborted `<Leader>` if you paused to think. Enabling which-key changes
it to 300 while the popup is available and restores the previous value when
the helper is disabled.

Before adding a mapping, check it against the live set rather than the source:

```
:lua for _, m in ipairs(vim.api.nvim_get_keymap("n")) do print(m.lhs) end
```

## `lua/user` — per-device

Intended to become its own git repository, added here as a submodule, so every
machine can link the same fine-tunings while keeping genuinely local ones
local. Consequences that the code must honour:

- `lua/user` may be **absent or empty** — on a fresh clone without
  `--recurse-submodules`, or on a machine that has not run device setup. The
  config must start normally in that case, not error.
- Nothing outside `lua/user` may `require` anything inside it.
- It is loaded last and may override any earlier layer.

`init.lua` loads `lua/user/init.lua` when it exists and reports an error without
preventing the rest of the config from starting. The checked-in example enables
key hints on startup with `require("plugins.key-hints.control").enable()`.

**detach.nvim** is wired here and nowhere else, because it is Hyprland and kitty
and therefore this machine. It lives in its own repository at
`~/code/detach.nvim`, is put on the runtimepath rather than handed to lazy (which
has already run by the time `lua/user` loads), and is skipped when that directory
is absent. One *main* instance owns a group of *side* instances, each an ordinary
`nv` in its own kitty window that you place with Hyprland; the main closing
closes them all, and there is no layout persistence — the main is the session.
`<C-h/j/k/l>` focus the nearest linked instance in that direction at the edge
of the Neovim layout, and do nothing when there is none — never an unrelated
window. A new side starts through the fish `fullscreen` function when it exists.
Hyprland 0.56's Lua config reads `hyprctl dispatch` as a Lua expression, so the
plugin tries `hl.dsp.focus{…}` first and the classic syntax second; `<Leader>Wd` detaches the buffer into a new side, `<Leader>Wn` opens an
empty one, `<Leader>WH/J/K/L` send the buffer to the linked instance in that
direction by window geometry, `<Leader>Wa` sends it back to the main and
`<Leader>Wi` lists the group. A buffer is wiped before it is sent, so the
receiver never meets its swap file; that is why a modified buffer, one shown in
a second window, or one a git review holds is refused instead. A side calls
`core.session.disable()`, since it would otherwise restore or overwrite the
project's session.

The work-only SonarQube connection is opted into here as well; see Code
analysis.

What belongs here: machine-specific paths, per-machine tool locations,
GPU/font/theme preferences, work-vs-home differences. What does not: anything
that would be correct on every machine — that belongs in `core`, `plugins` or
`lang`.

## Style

Lua formatting is enforced by `stylua` using the repository-root
`.stylua.toml`: 120 columns, 2-space indent, double quotes preferred, no
parentheses on single-argument string/table calls, simple statements collapsed.
Lint with `selene` against the repository-root `selene.toml`. Neither is
optional; run both before considering a change finished.

Naming: kebab-case filenames in `plugins/` and `lang/`, because those are
discovered by directory walk and never `require`d by name. snake_case in
`core/` and `user/`, because those are `require`d as module paths.

### Comments

**Write as few comments as possible.** This is a deliberate decision by the
owner of this config, not a style preference to be negotiated or softened. The
default for any new line of Lua is no comment at all.

Do not write:

- comments that restate the code (`-- set the tab width`)
- section banners, file headers, dividers, `-- luacheck:`-style decoration
- module summaries at the top of a file
- notes about what a function does — the name does that
- TODOs, changelog entries, or anything addressed to a future reader in general

A comment is justified only when the code cannot carry the information and its
absence would cause someone to break the line. In practice that is almost
always one of two things: a non-obvious external constraint, or a previous
approach that failed and would otherwise be reintroduced. One sentence, placed
directly above the line it defends.

LuaCATS annotations (`---@class`, `---@param`, `---@type`, `---@field`) are not
comments for this purpose. They are type information that lua_ls consumes, and
they are encouraged — they are the intended replacement for descriptive prose.
Keep them to types; do not smuggle explanation into them.

Naming and structure carry the explanation instead. If a block needs a comment
to be followable, extract it into a named local function and delete the
comment. That refactor is the expected response to the urge to explain.

The mechanical budget is **comments must not exceed 10% of code lines**,
excluding LuaCATS annotation lines. The budget is a ceiling, not a target;
files at 0% are normal and correct.

### Error handling

Fail loudly at startup for anything that makes the config wrong (see the 0.13
guard). Fail softly and explain for anything the user can act on — a missing
`cargo`, an unreachable Unity editor — via `vim.notify` with a `title`, or via
the `available` string on an action.

## Verification

`just check` runs the same gates the old config used, scoped to this directory:
`luac -p` on every file, the comment budget, `stylua --check`, `selene`, and a
headless smoke start that must reach a known marker with no `Error detected` or
stack traceback in the output. A change is not finished until it passes.

`:checkhealth` is expected to be clean. Assumptions this config owns — external
tools, paths, versions — get a health check rather than a comment.

The user loader tolerates `lua/user` being absent.

`stylua` and `selene` are not installed on every machine; `check.sh` reports SKIP
rather than failing, which means a SKIP line is a gate that did **not** run. Do
not read it as a pass.

## Porting from the old config

The old config is `../` (AstroNvim-based, ~18k lines of Lua across 133 files).
It is a **source of ideas and working code, not a target to reproduce**. The
default answer for any given module is "do not port it"; porting is the
exception, justified per module.

- **Done**: the context/action registry → `lua/core/actions.lua`; `danish-keys`
  → `lua/core/keymaps.lua`; `utf8-guard` → `lua/core/utf8_guard.lua`.
- **Done**: the debugger, as `lua/plugins/debug/` — rebuilt rather than ported,
  though `debug.lua`'s stop semantics, `breakpoints.lua`'s adapter sync and
  `ui.lua`'s panel sizing came across because each one encodes a bug already paid
  for. Deliberately left behind: `condition.lua`, `completion.lua`, `names.lua`
  and `repl.lua`. See Debugging above.
- **Rebuild, do not port**: the task/execution layer. The old stack (Overseer
  plus `task_output`, `task_pty`, `task_queue`, `workbench/tasks`, the templates
  and components) is reference material for behaviour, not code to move. It is
  done — see Execution above.
- **Done**: git, as `lua/plugins/git/`, rebuilt from the old stack
  (`diff_review`, `diff_hud`, `diff_keys`, `diff_goto`, `diff_revert`,
  `git_stash`, `plugins/git.lua`, `plugins/neogit.lua`) with the
  `docs/decisions/diff-review.md` findings moved into the Git section above,
  which is now the record. snacks' git pickers and lazygit are deliberately
  **not** used; its git keymaps were removed for this reason. Deliberately left
  behind: `git_stash.lua`, since Neogit owns stashing.
- **Done**: Rust, as `lua/lang/rust/`. rustaceanvim owns the rust-analyzer
  client, so the module has no `lsp` key — a second client from `vim.lsp.enable`
  would fight it. All three rustaceanvim executor slots route into `core.task`.
  Native rust-analyzer diagnostics see the unsaved buffer; check-on-save runs
  `cargo check` whenever `core.autosave` or `:w` writes the file; Clippy remains the explicit *Lint with clippy* action.
  A reload from disk sends no `didSave`, so a file fixed outside the editor —
  Claude's edits included — kept the last check's `rustc` errors until the next
  `:w`; `flycheck.lua` sends `rust-analyzer/runFlycheck` on
  `FileChangedShellPost` for that case.
  `watch.lua` came back smaller: two tasks rather than `cargo watch -x run`, so a
  failed build fills quickfix and leaves the running program alone, and only a
  green one stops it and starts the fresh binary. The trigger is an explicit
  `:w` of a `.rs` or `Cargo.toml` under the root and **never an autosave**, which
  `core.autosave.writing()` exists to tell apart — otherwise the program would
  restart every time you switched buffers. Writes from outside the editor,
  Claude's included, do not trigger it. The build-only mode rebuilds and
  launches nothing, for a host process that reloads a dylib itself.
  Deliberately left behind: `dependencies.lua` (490 lines, crate search UI) is
  deferred until missed;
  `diagnostics.lua` and `project.lua` are dropped outright, since both exist
  only to reconcile bacon-ls against rust-analyzer and there is no bacon-ls
  here. Debugging is rustaceanvim's `debuggables`, wired to the codelldb that
  `adapters.lua` finds; `<Leader>r` carries it under Debug, cursor target and
  `debuggables last`. Those two always launch with an **empty argv**, which is
  why a third action, *Debug a binary with arguments*, builds through `core.task`
  and calls `dap.run` itself after a prompt: a binary that parses arguments exits
  inside the parse when it gets none — clap prints its usage and exits 2 — so
  stepping over that line ends the session and looks exactly like a crash. The
  prompt remembers its last answer per buffer, and the action needs only cargo and
  codelldb, not an attached rust-analyzer, because it does the build and the launch
  itself. `cargo.allFeatures` was dropped: it expands the feature graph so
  everything is indexed under every combination, which costs startup on a real
  workspace for features you usually do not build.
- **Done, natively**: `lsp_progress` needs no port. `core/statusline.lua`
  records `LspProgress` events and redraws the line. `vim.lsp.status()` is not
  used because it *consumes* its messages; it is a stream rather than the state
  the statusline needs on every redraw.
- **Done**: C# and Unity, as `lua/lang/csharp/` and `lua/lang/unity/`. All three
  phases, including tests, `.meta` handling and the editor and Android attach
  paths. See the section below for what each one encodes.
- **Done**: the assistant, as `lua/plugins/assistant/`. `claude.lua` came across
  as the one spec, trimmed by two keymaps and one autocommand. Deliberately left
  behind: `copilot.lua` and `blink-cmp-copilot` (inline completion came back
  later as native `core/copilot/`, with no plugin), and `ai-explain.lua` with
  its CopilotChat dependency — the explain path is deferred rather than dropped,
  and when it lands it goes through the same `claude` CLI rather than a second
  vendor. `user/ai_explain.lua`'s treesitter context and `user/ai_review.lua`'s
  three prompts are the reference material for that day. The justfile's
  `install-codecompanion-agents` and `store-codecompanion-claude-token` were
  deleted with it: they pinned an ACP bridge and a Node 22 runtime for a plugin
  that was never added, and the keyring script they installed never existed.
- **Done, partly**: C and C++, as `lua/lang/cpp/` — build, run and debug only.
  See the section below. Deliberately not yet: `:CppNew` scaffolding,
  "implement in the .cpp", the clangd refactor keys and the blink definition
  source; those are the next C++ port when they are missed.
- **Done, new**: Markdown, as `lua/lang/markdown.lua`. render-markdown.nvim is
  **off by default** and is switched on by zen, which makes zen the reading mode;
  Inspect → *Render the markdown* turns it on outside zen. The cursor line stays
  rendered too — `anti_conceal` off and `concealcursor` at `nc` — because the raw
  text is what turning rendering off is for; insert mode still shows it raw.
  The spec sets `patterns.markdown.disable = false`: the plugin's default strips
  `conceal_lines` from the markdown query for **every** buffer at setup, rendering
  on or off, and every LSP hover then showed its ```` ```csharp ```` fences. It uses the
  `markdown` parsers that ship with 0.13 and the devicons that are already
  installed. The zen toggle is a `snacks.nvim` `opts` fragment in the module's
  `plugins`, because the plugin layer must not name a language.
- **Done, rebuilt**: Python, as `lua/lang/python/`, and JavaScript/TypeScript
  with React, as `lua/lang/typescript/`. See the sections below. From the old
  `python-lsp.lua` only the decision that ruff owns the unused-symbol reports
  came across; pyrefly as a completion-only second server was dropped, since
  one type checker answering completion is enough.
- **Done, new**: Typst, as `lua/lang/typst/`. See the section above.
- **Done, minimal**: Teamtype, as `lua/plugins/collaboration/`. Rebuilt rather
  than ported; the old `user/teamtype/peers.lua` (per-peer colours) and
  `panel.lua` (peer sidebar, mirrors) are left behind, and follow came back as
  one float.
- **Port on demand**: notebooks, inlay hints, hover, and the two
  deferred Rust modules. Port one when it is first missed, rewritten to the
  contracts above rather than copied.
- **Let die**: everything AstroNvim-shaped (`astrocore`, `astrolsp`, `astroui`,
  `community.lua`, `lazy_setup.lua`, `polish.lua`), the compatibility shims in
  `lua/user/compat/`, and `deprecations.lua`. Check `lsp_progress` and
  `lsp_file_events` against 0.13 natives before porting a line of either.
- **Done**: `cheatsheet` → `lua/core/cheatsheet.lua`. This reverses an earlier
  decision to let it die in favour of `<Leader>sk`; the keymap picker lists
  every mapping but teaches none of the native workflows, which is most of what
  the page is for.

Prefer a 0.13 built-in over porting: `textDocument/foldingRange` covers LSP
folding, `vim.net.request()` covers the old `http` provider, `vim.async` covers
async plumbing, `vim.fs.mkdir`/`slug` cover the path helpers, and `'autoread'`
now uses real filesystem watchers.

Check what a built-in actually does before retiring a plugin for it.
`vim.ui.img` is a `set`/`get`/`del` backend taking raw PNG bytes at a row and
column; it does **not** render images in a buffer. `snacks.image` stays for
that — it does the detection, the conversion of non-PNG formats through
ImageMagick, and the placement. Removing it once already broke image rendering.

When porting, rewrite to the new contract. Copying a file across and leaving it
shaped like AstroNvim reintroduces exactly the inconsistency this rewrite
exists to remove.

## C and C++

`lua/lang/cpp/` declares `clangd` natively and one `<Leader>r` provider that
picks **one build system per buffer**: the outermost `CMakeLists.txt` inside the
repository wins, then the nearest Makefile, then the file on its own. Outermost,
because a subdirectory's list is part of the project above it. The provider
also answers in `cmake` and `make` buffers; clangd names its own filetypes and
never attaches there.

Each backend (`cmake.lua`, `make.lua`, `file.lua`) answers the same four
questions — `prepare`, `executables`, `build_executable`, `cwd` — and
`actions.lua` builds Run and Debug on top of them, so *Build and run* means the
same thing in all three. Everything runs through `core.task`; the program is
started only from a green build's `on_exit`, with `queue = false` so a program
left running never holds the next build. Debug is `dap.run` against the plain
`codelldb` that `adapters.lua` registers — there is no `dap` key, because no
configuration can be known before the build. Every build writes the project's
modified buffers first: clangd sees the unsaved buffer, the compiler does not.

**CMake is driven directly, not through cmake-tools**: the old config's plugin
had its own executor that would compete with `core.task`. Build directories are
`build/<BuildType>`, Ninja when it is installed (a generator is only passed to a
fresh directory — CMake refuses to change it), and `compile_commands.json` is
symlinked to the root after every configure so clangd follows the build type;
a regular file already there is left alone. Targets come from the **File API**:
an empty `codemodel-v2` query makes every configure write the reply, which names
each target's artifact and sources. That is how the target that compiles the
current file is offered first, with no parsing of `CMakeLists.txt`.

**Make has no metadata**, so its targets are read from `make -npq` and its
executables are whatever ELF files sit under the root, newest first. Debugging
needs `-g` in the Makefile; nothing here can add it.

The build type, the chosen executable and its arguments are remembered per
root **for the session only**, the same as Rust's watch. `<Leader>R` reuses
them rather than prompting.

A long compiler line wider than the task pane is hard-wrapped by the terminal,
and a wrapped path does not parse into quickfix. That is `core.task`'s pty and
affects every language; CMake shows it first because it compiles by absolute
path.

## C# and Unity

Two modules, not one. `lua/lang/csharp/` is C# on its own and must keep working
with `lua/lang/unity/` deleted; `lua/lang/unity/` is the editor, the project
layout and the tooling around it.

**One server, one owner.** `csharp` declares `roslyn_ls`; `unity` has no `lsp`
key. `roslyn.lua`'s `root_dir` `pcall`s `lang.unity.project` and prefers the
Unity root when there is one, because Unity's `.sln` sits above `Assets/` and
the solution is what makes cross-assembly navigation work. That `pcall` is the
only reference between the two modules and it is the reason it is a `pcall`.

The server binary is found through `$ROSLYN_LS` or `roslyn-language-server` on
`PATH`, and when neither answers the `lsp` key is **absent** rather than
declared — `vim.lsp.enable` on a missing `cmd` warns at every matching
`FileType` forever. `:ActionsStatus` says which of the two was used.
`:MasonInstall roslyn-language-server` is the normal way to satisfy the second;
the env override stays for a copy that came from somewhere else, such as the
one inside the VS Code C# extension. Either way the probe runs at load time, so
a freshly installed server attaches on the **next** start.

`background_analysis` is scoped to `openFiles` on purpose. Whole-solution
analysis on a real Unity project never settles, and the one thing it buys —
diagnostics for files you have not opened — is what Unity's own compile already
tells you. `workspace/projectInitializationComplete` re-requests diagnostics for
attached buffers, because requests made while the workspace was still loading
come back empty and nothing retries them.

**Grouped code actions are answered by the client.** Roslyn sends *Suppress or
configure issues* and every *Fix all* as a command, `roslyn.client.nestedCodeAction`
and `roslyn.client.fixAllCodeAction`, which VS Code's extension implements and
Neovim does not. `roslyn.lua` declares both in the client's `commands` table: the
nested list opens as a second `kind = "codeaction"` select, so it gets the same
diff preview as `gra`, and a fix-all asks for its scope and then
`codeAction/resolveFixAll`. The arguments arrive PascalCase (`NestedCodeActions`,
`FixAllFlavors`), and a nested action is titled by its last step alone — `None`,
`true` — so the list shows its `CodeActionPath` instead.

The `dotnet` build actions are **visible but unavailable** inside a Unity
project, explaining that Unity owns the build. They are not hidden: that is the
`available`-returns-a-string rule doing the teaching.

Unity's `Library/`, `Temp/` and `Logs/` need no picker excludes — every Unity
`.gitignore` already lists them and both `fd` and `rg` honour it.

### What talks to the editor

Three separate channels, and confusing them is the usual way to misread a
symptom:

- **`shim.lua`** is Unity → Neovim for *files*. It writes a fake `code` script
  that Unity is pointed at as its External Script Editor; the script resolves
  a per-project socket (`sha256(root)` under `$XDG_RUNTIME_DIR/nvim-unity`) and
  calls `v:lua.UnityOpenFromEditor` over `--remote-expr`. That global is the one
  `_G` entry this config sets, and it exists because `--remote-expr` can only
  call a global. Pointing Unity at the shim is also what makes Unity bind its
  control socket at all, which is what `messenger.lua` needs.
- **`messenger.lua`** is Neovim → Unity for *commands*: play, stop, pause,
  refresh, and later the test runner. It is Unity's own VS integration
  protocol, little-endian `int32` type + `int32` length + payload over UDP on
  `56000 + (pid % 1000) + 2`, with large replies fetched over a TCP port the
  UDP notice names. The type numbers are the C# enum's implicit values, so
  `M.TYPE` is the wire format and must not be reordered. Nothing is
  acknowledged, so every command goes through `send_checked`, which pings first
  and explains the silence rather than dropping the keypress.
- **`bridge.lua`** is Unity → Neovim for *state*. `:UnityCompanion` became an
  action; it writes a small `[InitializeOnLoad]` C# file into
  `Assets/NvimBridge` and hides it in `.git/info/exclude`, and the editor then
  writes `Library/nvim-unity/{state,diagnostics}.json`. Strictly one way and
  file-based: nothing the bridge does can hang the editor or interfere with a
  build.

`state.lua` watches the *directory*, not the files — each write replaces the
inode and a file watch follows the old one into the bin — plus a 2s liveness
tick, because a crashed editor leaves its state file behind and no file event
will ever say so. A clean quit deletes the file; that is how "closed" is told
from "idle". Notifications are transitions only, and the first read seeds
silently rather than announcing the state Unity was already in.

Unity's compile messages are deliberately **not** `vim.diagnostic` entries.
They are only as fresh as the last compile, so in the diagnostic namespace a
message you have already fixed would answer `]d` and follow you around the
buffer as if it were live. They live in `diagnostics.lua` and appear only when
asked for. `log.lua` prefers them and falls back to scraping `Editor.log` when
the project has no bridge.

**The editor log is read from outside the editor.** The code base this was built
for blocks the main thread for seconds at a time, and Unity's Console is drawn
on that thread, so it shows nothing until the frame ends. The *Unity log* source
is `lang/unity/console.lua`, a `core.log` profile on `Editor.log`, which Unity
keeps writing while the frame is stuck. The bridge is deliberately **not** the
source: it writes from `EditorApplication.update`, which freezes with everything
else. The parser leans on the footer Unity ends a script entry with,
`(Filename: Assets/X.cs Line: 88)`, which is both the end of the entry and its
location; the frames Unity's own logging passes through are dropped from the
stack, and the level is read from the `Debug:LogError`/`LogWarning` frame or an
`…Exception:` message, since the log itself carries no level. Unity's own
chatter runs into the next message without a blank line, so `CHATTER` lists the
line starts that are split off the front of an entry. The console starts in
*source only*, which hides everything that is not a project script's, and it
empties on `User UnityPlayModeEnter`, which `state.lua` fires when play mode
starts — only with the bridge installed, so without it `c` clears by hand.

### Autocommands in a language module

`lua/lang/unity/init.lua` owns a `BufReadPost`/`BufNewFile` autocommand, which
is the one exception to autocommands living in `core/autocmds.lua`: `core` may
not name a language, and the shim socket has to be bound without the user
asking. A language module's autocommands are named `lang_<name>_*`, must be
cheap and idempotent, and must return immediately outside their own projects.
Anything that can wait until `<Leader>r` should wait there instead.

### Tests, assets and attaching

**Tests are the messenger's second job.** `tests.lua` sends `ExecuteTests` with
a `TestMode:FullName` value — `TestRunnerApiListener.ExecuteTests` splits on the
first colon and returns without a word when there is none — and collects
`TestFinished` until `RunFinished`. A suite reports itself alongside its
children, so only a single-element `TestResultAdaptors` is a leaf worth
counting. Failures open the snacks picker the same way compile errors do, not
quickfix, because `log.lua` already set that precedent for "a list of places in
the code".

**A run holds the messenger open.** Unity multicasts results only to clients it
has heard from recently, so `messenger.keepalive_start` pings every two seconds
for the length of a run; without it a run reports its first few tests and then
goes quiet. It stops in `report()`, which is also the only place the in-flight
run is cleared.

`tests.at_cursor` returns a name **or the reason there is none**, and the three
reasons are different problems: not a C# buffer, no `c_sharp` parser installed,
or a cursor that is genuinely not in a method. An action that reports only the
last one sends you looking in the wrong place.

**`.meta` handling has no general hook, and that is the whole design
constraint.** The old config hooked neo-tree's `file_moved`/`file_deleted`
events; snacks' explorer has no event bus, and `BufFilePost` is not a
substitute — `:saveas` and `:file` do not move anything on disk, so carrying a
`.meta` there would strand it. So the supported path is explicit: the Refactor
actions rename and delete, with `assets.rename` going through
`Snacks.rename.rename_file` so the language server hears about it before the
file moves and a C# namespace follows.

Because that leaves a real gap, *List assets with a missing or orphaned `.meta`*
is the safety net for a rename done anywhere else. Both halves matter: an asset
with no `.meta` gets a **new GUID** at the next import and every scene reference
to it breaks, and an orphaned `.meta` is the other end of the same rename.

**Attaching is one adapter and two endpoints.** `dap.lua` owns `vstuc`, found in
the VS Code extension directory, and it is registered in nvim-dap's **function**
form so the four extension directories are globbed when a session starts rather
than on every start of an editor that is not debugging Unity. The editor path is
a `configurations` provider: one `attach` config per running editor, the
buffer's own project first, so a project with one editor open needs no choice.
`projectPath` is the *editor's* project rather than ours, for the case of
attaching to a second one.

`editor.list()` earns its filters on a real machine: a Hub session also runs
`unityhub-bin`, `UnityShaderCompiler`, a licensing client and one
`AssetImportWorker` per core, and the `-batchMode` check plus the
`project or comm == "Unity"` gate is what keeps them out of the attach list.

**The device path is the same attach with a longer piece of string.** Same
adapter, same `attach` request, pointed at a local port `adb` has forwarded.
What differs is that every step fails as "connection refused" at the adapter —
no device, one never authorised, an app that is not running, a build with no
script debugging — so `android/player.lua` checks them in order and the first
failure is the informative one. The port is the hard part: Unity announces it on
its first log line and never again, so on a build that has been up an hour the
announcement has rolled out of the ring buffer. The listening socket is still in
`/proc`, so that is what is trusted and the log is only the tie-breaker when
more than one candidate is in range.

A forward outlives the debugger that asked for it, and whoever binds that port
next inherits a pipe to a tablet, so `release_with_session` tears it down on
four dap events and `VimLeavePre` sweeps whatever is left.

**The device log is the same console as the editor's**, a `core.log` profile in
`android/console.lua`, offered once per connected device in the source list, and
started in the background by the device attach. It reads `adb logcat --uid`, not `--pid`, because the uid survives the
app being restarted and a pid does not — which is what the old `monitor.lua`'s
re-attach timer existed for, and why it stays dead. The uid comes from
`pm list packages -U`, so the app does not have to be running, and it is kept in
the restored console's arguments so a session restores without the tablet. The
command is `wait-for-device logcat` with `restart = true`: a tablet unplugged
and plugged back in reconnects by itself and resumes from the last timestamp it
read. The backlog is `-T <time>`, fifteen minutes back, because with `--uid` a
line count (`-T 2000`) prints nothing at all — measured on Android 16. Filters
are `Unity:V *:W`: everything Unity says, and only warnings and errors from the
rest of the process, which still includes an `AndroidRuntime` crash.

Unity writes one log as several logcat lines with the same stamp, thread and
level, and ends a stack with an empty one; a line with that same key continues
the entry only when it is a frame or the entry already has a stack, so two
different logs in the same millisecond stay two. The level is logcat's own
letter. An IL2CPP release build prints frames with no file and no line —
`CutFillSoundScript.set_IsPaused (System.Boolean value) [0x00000] in <…>:0` — so
the class is looked up among the project's `git ls-files '*.cs'` by file name,
and the member by its declaration: a type before the name, which is what keeps
`IsPaused = pauseStatus;` from winning over `public bool IsPaused`. Getters,
setters and coroutine state machines are reduced to their member first. The
console starts with *source only* off, because most device lines carry no stack
at all; `-s` narrows to the ones that do.

### Where the phases are

Phases 1, 2 and 3 are done. Phase 1: project detection (`Assets/` +
`ProjectSettings/ProjectVersion.txt`, cached per directory), editor and
solution resolution, the Unity asset filetypes, `Editor.log` scraping, the log
tail through `core.task`, and Scripting Reference lookup that prefers the
locally installed docs. Phase 2: the shim, the messenger, the bridge and the
state watcher, plus the play/stop/pause/resume/restart/refresh actions. Phase 3:
tests, `.meta` sidecar handling, and the editor and Android attach paths, all
described above.

`unity` carries `ft = { "cs" }` **only** so the debug layer can filter its
configurations provider by filetype — it still declares no `lsp` key, because
`csharp` owns roslyn_ls for those same buffers.

Nothing from the old integration is outstanding. What was dropped rather than
deferred: the Unity-specific heirline component, `condition.lua` and
`completion.lua` on the debug side, and the logcat restart monitor above.

There are **no `:Unity*` commands**. The old config had eight; here every one
of them is an action, because `<Leader>r` is the only entry point a language
module gets and a second one would be the fragmentation this rewrite removed.

## Python

In Python buffers, normal-mode `K` shows LSP hover documentation. The buffer-local
keyword lookup also uses hover so an early keypress reports server availability.

From a Python buffer, Maintenance → *Set up Python tooling* opens the feature
list. Selecting a missing tool installs it through the existing Mason command
or pinned parser recipe. Restart after installation. Other languages can expose
the same workflow through their own action and `plugins.tools.setup.open`.
Python starts Treesitter on FileType when its parser and highlights are present.
The same parser supplies highlighting for Python fences in Markdown hover text.

`lua/lang/python/` declares **one type checker and ruff**. basedpyright is
preferred and pyright is the fallback; whichever `*-langserver` is on `PATH` at
startup is the one declared, and with neither the `lsp` key holds only ruff, or
is absent. Ruff runs as its own server (`ruff server`) beside it, and when it is
present the checker's `reportUnused*` diagnostics are set to `none` and its
organize-imports is disabled, because ruff reports and fixes the same things
and two copies of every warning is noise. Ruff's hover is turned off for the
same reason. Nothing here formats — no language in this config does.

### The virtual environment follows the buffer

**The `.venv` nearest above the file is the environment, and it is activated
for the whole editor**: `$VIRTUAL_ENV` is set and its `bin` is prepended to
`$PATH`, so `:!python`, a `<Leader>t` shell started afterwards and every
`core.task` see the same interpreter the language server does. It follows
`BufEnter` on a Python file, and `VimEnter`/`DirChanged` for the working
directory — unless the current buffer is a Python file, because a file given on
the command line is entered *before* `VimEnter` and would otherwise be undone by
it. Leaving for a Python file with no `.venv` above it deactivates, so the state
on screen is always the current file's. A shell already running in the pane
keeps the environment it started with; that is how processes work, not a bug.

**A `$VIRTUAL_ENV` inherited from the shell wins and is never touched.** If `nv`
was started from an activated shell, someone chose that environment on purpose,
so nothing is followed and `:checkhealth lang.python` says so.

**The server is told the interpreter rather than finding it on `PATH`.** The
server starts on `FileType`, which fires *before* the `BufEnter` that activates
the environment, so the first Python buffer of a session would start its
checker with the system interpreter. `before_init` sets
`settings.python.pythonPath` from the client's own `root_dir` instead; the
config is deep-copied per client, so two projects keep two interpreters.

**The nearest project is the root.** The project markers (`pyproject.toml`,
`setup.py`, `setup.cfg`, `requirements.txt`, `pyrightconfig.json`) are one
equal-priority group, with `.git` as the fallback. On 0.13 a flat
`root_markers` list is a priority order, so a sub-project with a
`pyrightconfig.json` under a folder with a `requirements.txt` got the parent as
root and the system interpreter; nested, the nearest marker wins and the root
agrees with the `.venv` that is followed.

uv is assumed but not required. A project with a `pyproject.toml` and uv on
`PATH` is a uv project: with no `.venv` yet, its commands go through `uv run`,
which creates one, and the first Python file opened in it says once that
*Sync the environment with uv* exists. It is never run automatically —
it resolves and downloads. Sync and *Create a .venv* re-follow the environment
and restart the servers when they succeed, so the new interpreter is picked up
without a restart of the editor.

The statusline shows `󰌠 <project>` in a Python buffer while an environment is
active, which is how you know the activation happened.

### Running, testing, debugging

Running a file is `core.task` with `queue = false`, the same as a C++ program:
a script that serves forever must not hold the next build. pytest is run as
`python -m pytest` from the project root, so the environment's pytest is the one
that runs. *Run the test under the cursor* finds the enclosing `def test_*` and
its `class` chain by **indentation, not treesitter** — no Python parser ships with
0.13 and none is installed — and `<Leader>R` re-runs the same node ID rather
than whatever the cursor is in now. Tracebacks and pytest's `file:line:` lines
fill quickfix.

Debugging is debugpy, found at session start in this order: `debugpy-adapter`
on `PATH` (`:MasonInstall debugpy`), mason's own debugpy venv, then the
project's interpreter if it can import debugpy. The debuggee is always the
project's interpreter, and `console = "integratedTerminal"` puts the program in
the strip as `program`, the same as codelldb.

## JavaScript and TypeScript

`lua/lang/typescript/` covers `javascript`, `javascriptreact`, `typescript` and
`typescriptreact` — React is not a separate module, because a `.tsx` file is
TypeScript with JSX in it and the same server answers both.

**vtsls is the one TypeScript server**, with no `typescript-language-server`
fallback: one server, one owner, and vtsls is the one that uses the workspace's
own TypeScript (`autoUseWorkspaceTsdk`). Its inlay hints follow the roslyn rule —
every parameter, suppressed only on an exact name match — and its reference and
implementation lenses are on, because code lens here is for counts. vtsls
answers a lens with `editor.action.showReferences`, a VS Code command Neovim
does not have; the client's own `commands` table answers it with the locations
the lens carries, in the picker.

**ESLint is a second server only where there is an ESLint config.** Its root is
the nearest `eslint.config.*` or `.eslintrc*`; a project without one never starts
it. `eslint/confirmESLintExecution` is answered *approved*, or the server
refuses to load the project's own ESLint. Formatting is off, as everywhere.

**The package's scripts are the menu.** Every `package.json` script is an action,
run through the package manager the project uses — `packageManager` first, then
the nearest lockfile, so a workspace member inherits the root's. `dev`, `start`,
`serve`, `preview`, `watch` and `storybook` are filed under Run and are
`queue = false`, since a dev server runs all day; `test*` is Test, the rest is
Build. Lifecycle hooks (`prepare`, `postinstall`, a `pre`/`post` with a sibling)
are hidden, because nobody runs them on purpose.

Tests are vitest or jest, whichever `node_modules/.bin` has. *The test under the
cursor* is the nearest `it(`/`test(` above it, passed to `-t` with regex
characters escaped. A plain `.js` runs with node; a `.ts` with the project's
`tsx`, or with node itself from 23.6, which strips types — on an older node the
action says so rather than failing.

Debugging is js-debug (`:MasonInstall js-debug-adapter`) as `pwa-node` and
`pwa-chrome`. The adapter is told to bind `127.0.0.1` explicitly: it binds
`localhost` otherwise, which can resolve to `::1` while nvim-dap connects over
IPv4, and the session then fails as a refused connection. *Debug the app in a
browser* launches Chrome, Chromium, Brave or Edge against the dev server's URL —
5173 for Vite, 3000 otherwise, remembered per project — and the dev server has
to be running already; starting it is the `dev` script's job.

## Typst

`lua/lang/typst/` is **tinymist and nothing else**: one binary for the language
server, the compiler (`tinymist compile`) and the preview's pages. Mason has no
`typst` package, and tinymist embeds the same compiler, so the CLI is not
needed. Highlighting is Neovim's own `syntax/typst.vim`, deliberately with no
treesitter parser: it already marks prose `@Spell` and code not, so native
spelling and `gra` work on the text unchanged, and tinymist's semantic tokens
sit on top. Formatting is typstyle, through the global `<Leader>uf`.

**A project has one main file.** The root is the git root, else the nearest
folder with a `main.typ`, else the file's own folder. The main file is the one
stored for that root, else the nearest `main.typ` above the file inside the
root; with neither, each file is compiled on its own and the first file opened
in that root says once to run Maintenance → *Set this file as the project's
main file*. The choice is stored in `stdpath("state")/typst/<slug>.json`, the
same naming as the sessions, so it never reaches the repository. On every
`BufEnter` the main is sent to tinymist as `tinymist.pinMain`, which is what
makes an `#include`d chapter resolve against the document it belongs to.

Build → *Compile the document to PDF* writes `<main>.pdf` beside the main file
through `core.task`, after `core.autosave.flush()`. The errorformat reads the
codespan `error:` line and the `┌─ file:line:col` under it and drops the `help:`
trail. Open → *Compile and open the PDF* hands it to `xdg-open`, detached so the
viewer outlives the editor.

**The live preview is pages in a right split, drawn by snacks.image through
kitty.** Inspect → *Show the live preview*. It asks the running tinymist for
`tinymist.exportPng` of **only the page on screen** (`pages = { "<n>" }`), which
renders from the unsaved buffers, so it follows typing without a write — 400 ms
after the last change in any `.typ` buffer. A page that does not compile keeps
the last good picture and the winbar says so. Three things here are load-bearing:

- tinymist writes PNGs only to its `outputPath`, and refuses a multi-page
  document without a `{p}` in it. `before_init` points that path into
  `stdpath("cache")/typst/<slug>/raw/`, which is why the PDF is not exported
  through the server: it would land in the cache too.
- snacks caches a decoded image by its **path**, so a page re-rendered under
  the same name kept showing the old picture. Each changed page is copied to a
  new numbered file and the previous one deleted; identical bytes are skipped.
- snacks hides a placement once no window shows it and never shows it again,
  so the image is re-attached on `BufWinEnter`, as in the git review.

`j`/`k`, `<C-f>`/`<C-b>`, `gg`/`G` turn pages and `q` closes. The buffer is
`typst-preview://<main>`, so the session drops it and `core.open` never opens a
file over it. Entering a `.typ` file of another document switches the preview
to it. There is no source-to-page following yet; tinymist only offers that
through its browser preview.

## Working agreement for agents

- Follow the layer boundaries even when a shortcut is one line shorter. The
  boundaries are the deliverable.
- Do not add a plugin without being asked. Suggest it instead.
- Do not port a module from `../` without being asked.
- Do not reintroduce a framework abstraction (a global `opts.mappings` table, a
  `polish` hook, a community spec index) — these are what was removed.
- Run `just check` before reporting a change complete, and say so if it fails.
- Keep this file current. A structural decision that is not written here will
  be undone by the next change.
