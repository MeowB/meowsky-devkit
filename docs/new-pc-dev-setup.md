# New PC Dev Setup

The repository is the source of truth for editor and shell configuration. Link to the maintained files rather than copying implementations out of this guide.

The DevKit's PowerShell 7 setup and verification target Windows. PowerShell support for Linux and macOS is deferred. For the existing Bash setup on Linux, see [Linux / Ubuntu](#linux--ubuntu).

## Windows

Open PowerShell 7 and run setup from the repository root:

```powershell
.\scripts\install-windows.ps1
# Optional: also check package upgrades.
.\scripts\install-windows.ps1 -Upgrade
```

Windows 11 requires App Installer (`winget.exe`) and a working PowerShell 7 installation on PATH. PowerShell 7.6 LTS is the intended support baseline once verified, and the installer currently accepts any PowerShell 7 release. The installer installs or verifies Git, Node.js, Neovim, tree-sitter, eza, Pandoc, Codex CLI, a compatible GCC/GDB pair, Zig tooling, editor plugins, language servers, and parsers. It copies the managed Neovim configuration, maintains a marked import of [powershell/profile.ps1](../powershell/profile.ps1) in the PowerShell 7 console profile, and verifies the resulting environment in a fresh PowerShell 7 process. Existing Windows PowerShell 5.1 profiles are preserved. Existing healthy tools are reused. Node.js supplies npm for Codex installation when Codex is missing. Package managers may request elevation if a particular package requires it; the installer does not require elevation for its profile or user PATH changes. See [C development](c-development.md) for the compiler, Neovim, and GDB workflow.

Codex natively reads `AGENTS.md` from `CODEX_HOME` (or `~/.codex` when unset) and then applicable project directories. The Windows installer copies the Meowsky template if the global file is missing. If your copy differs, the installer shows both paths. Type `replace` to install the full template and save the original as an `AGENTS.md.meowsky-backup-*` file in the same directory. Press Enter to keep your copy. If input is unavailable, setup keeps your copy and reports it. To run only this step, use `powershell -NoProfile -File features/codex/install-instructions.ps1`. Start a new Codex session to load the installed instructions. Project `AGENTS.md` files can add more specific guidance. [Meowsky template](../features/codex/global-instructions.md)

`MEOWSKY_DEVKIT_HOME` points to this checkout. Keep the checkout available: the profile loads `core/` and `features/` directly. The installer maintains one marked Meowsky import in the PowerShell 7 console profile, updates that import after relocation, and backs up an existing profile before changing it. It removes only legacy imports identified by the historic Meowsky comment; an unmarked import is preserved and reported as an error for review. Open a new PowerShell 7 terminal after installation to inherit persistent PATH and profile changes. Running the same command again is safe and checks the installation again.

Neovim files installed by Meowsky are tracked in `%LOCALAPPDATA%\nvim\.meowsky-managed.json`. A rerun reuses matching files or backs up and updates files that still match the installer's previous hashes. An unrelated or manually edited `init.lua` or C module is left untouched and reported instead of being overwritten.

The Windows workspace defaults to `C:\meowsky` when `WORK_HOME` is unset. Optionally set the user-level `WORK_HOME` to your own absolute path to override it:

```powershell
[Environment]::SetEnvironmentVariable('WORK_HOME', 'C:\meowsky', 'User')
```

Open a new terminal so the setting is inherited. Use your own absolute path on another machine. The installer does not set `WORK_HOME` or create the workspace.

For manual setup, the tool package list is maintained in [scripts/installer/features/packages.ps1](../scripts/installer/features/packages.ps1), and the Zig wrapper implementation is in [scripts/installer/features/zig.ps1](../scripts/installer/features/zig.ps1). The wrappers live under `%LOCALAPPDATA%\nvim-tools` and remove incompatible compiler target arguments. Installing Zig alone does not create them.

The installer handles the following steps automatically. If you need to inspect them, its managed profile import resolves the checkout from the script location; no machine-specific checkout path is required. The installed editor files are `%LOCALAPPDATA%\nvim\init.lua` and `%LOCALAPPDATA%\nvim\lua\meowsky\c.lua`.

Editor package bootstrap commands used by the installer are:

```powershell
nvim --headless "+Lazy! install" +qa
nvim --headless "+MasonInstall clangd typescript-language-server eslint-lsp html-lsp css-lsp json-lsp lua-language-server prisma-language-server" +qa
nvim --headless "+lua require('nvim-treesitter').install({ 'c', 'lua', 'vim', 'vimdoc', 'javascript', 'typescript', 'tsx', 'json', 'html', 'css', 'markdown', 'prisma' }):wait(300000)" +qa
```

The usual Neovim executable directory is `C:\Program Files\Neovim\bin`. Markdown preview also checks `C:\Program Files\Pandoc\pandoc.exe` and `%LOCALAPPDATA%\Pandoc\pandoc.exe`.

If MSYS2 is installed outside its standard location and not discoverable from PATH, pass its directory as `-Msys2Root <absolute-path>`. The installer verifies both the current process and persistent PATH, compiles and debugs a temporary C program, loads C and TypeScript support in headless Neovim, and tests `meowsky` discovery in a new PowerShell process. It reports failures instead of printing a success message. Windows Terminal pane layout, browser previews, and interactive completion/debugging still need a manual smoke test.

After opening a new terminal, check the installed commands with:

```powershell
Get-Command meowsky, gcc, gdb, nvim, codex
where.exe gcc
where.exe gdb
meowsky -h
```

`gcc` and `gdb` should resolve to the same toolchain directory. For isolated checks of profile reconciliation, PATH logic, and installation module wiring without changing user configuration, run `powershell -NoProfile -File tests/verify-windows-installer.ps1` from this checkout. Rerun `scripts/install-windows.ps1` to repair or verify an existing installation; use `-Upgrade` only when you also want package upgrade checks.

### PowerShell directory prompt

In an interactive PowerShell tab, the experimental DevKit prompt prints the current directory once per block. The input line starts with `└─ `, submitted commands start with `│  `, and output keeps its normal formatting. Changing directories or running `pwd` starts a new block. `pwd` still prints the current path as usual.

Run `Set-MeowskyDirectoryPrompt -Enabled $false` to restore your previous prompt for the session. Run `Set-MeowskyDirectoryPrompt` to turn the directory prompt back on. To start future sessions with your previous prompt, set `MEOWSKY_DIRECTORY_PROMPT` to `off` in your user environment or before the DevKit import in your profile. Sessions with a custom Enter binding or PSReadLine Vi mode use their existing prompt.

### PowerShell history suggestions

In Windows Terminal, DevKit shows inline suggestions from your local PowerShell command history. Run a harmless command, then type the first few characters again. Press `Right Arrow` at the end of the line to accept the suggestion or `Tab` to open the completion menu.

If the desktop already loads the DevKit profile, update its checkout and open a fresh PowerShell tab. Run `(Get-PSReadLineOption).PredictionSource` in that tab to verify that it reports `History`.

Windows PowerShell 5.1 includes PSReadLine 2.0.0, which predates history predictions. If the loaded version from `(Get-Module PSReadLine).Version` is older than 2.1, run `Install-Module -Name PSReadLine -Scope CurrentUser -Force` in that PowerShell edition, then open a fresh tab. [Microsoft PSReadLine documentation](https://learn.microsoft.com/powershell/scripting/learn/shell/using-predictors)

### Python for C tests

The Windows installer reuses a working Python 3.7 or later on persistent PATH. If needed, it installs Python 3.13 through WinGet. The final verification compiles a temporary C program and runs `meowsky test` in a fresh PowerShell 7 process.

If setup reports a Python PATH problem, open a fresh PowerShell window and run `where.exe python` and `python --version`. If the Windows Store alias takes precedence over an installed interpreter, disable that alias under **App execution aliases** or move the Python directory ahead of it on PATH, then rerun setup.

### PowerShell profile execution policy

On a fresh machine, if Windows blocks the installer because scripts are disabled, run:

```powershell
pwsh.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\install-windows.ps1
```

The process-only bypass lets setup run; it does not enable profiles in future terminals. During profile setup, the installer checks persistent policies for PowerShell 7. If all persistent scopes are undefined, it configures and verifies `CurrentUser RemoteSigned`, which allows local profile scripts without administrator permission. Reruns preserve that setting. Existing explicit policies are preserved. A restrictive or signed-script-only policy stops setup with guidance; organization policies require administrator review.

For an existing installation whose profile fails to load, inspect `Get-ExecutionPolicy -List`. If permitted, run `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` in the affected PowerShell edition, then `. $PROFILE`, or open a fresh pane. This matches the [PowerShell execution-policy documentation](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_execution_policies).

## Daily Windows workflow

```powershell
meowsky -h
meowsky
meowsky dev
meowsky bach
meowsky launchpad
meowsky my-app
meowsky ./
meowsky codex ./
meowsky ptree 5
meowsky ptree -h
meowsky identity apply meo-matrix --target terminal
meowsky animate matrix
meowsky animate cat
meowsky md .\README.md
meowsky pdf .\docs\spec.pdf
```

On Windows, the workspace defaults to `C:\meowsky`; an optional `WORK_HOME` override must be an absolute path. Bare `meowsky` and `meowsky dev` ensure `WORK_HOME` and `dev/` exist, creating only missing directories and refusing files at those paths. They do not initialize Git repositories or create personal records. File and Codex paths are checked as typed, then under `WORK_HOME`. `meowsky .` and `./` always use the current directory, even when `WORK_HOME` is unset.

`meowsky bach` and `meowsky launchpad` check only their respective repositories under `WORK_HOME`. If a checkout is missing, the command shows the exact clone command and stops. For a valid checkout, it fetches origin and suggests `git pull --ff-only` when behind; it never clones or pulls automatically. Each then opens one Windows Terminal tab with Codex on the left (70%) and interactive PowerShell on the right (30%). Both panes start in the selected repository; Codex receives that project's startup prompt and initial focus. The shell remains available for browsing files, opening documents, and running commands. No editor, development server, Matrix, status, or tree pane starts automatically. Bachelor reads its `current.md` first if it exists and retrieves only relevant older records; Launchpad reads its repository instructions and runs `node dist/cli.js briefing`. Missing state is reported, not fabricated. Original PDFs and Word documents in Bachelor's `references/` may be read but must not be changed without an explicit request. The agent may draft communication, but only the user communicates with people. These launch commands do not initialize Git repositories or configure remotes.

When you want written continuity across sessions, use the optional [district continuity convention](district-continuity.md). You decide when records are created or updated; the installer and launcher do not create records.

The development (`meowsky .` / `./`) fullscreen layout has three panes: Codex on the left (40%), and Matrix animation above status on the right (60%). It starts `meowsky animate matrix`; stop it with `Ctrl+C` to use the pane's shell, then run `meowsky animate cat` there if wanted. The cat scales to a compact portrait in a smaller pane. Status shows the project path and startup Git summary. The active Terminal palette supplies green Matrix glyphs and status header, a cyan project path, and green/yellow clean/dirty working-tree status. Other text uses the default foreground; no project or Codex color override is applied.

Windows Terminal's command line can select a profile for a pane, but it has no per-pane font-size argument. Font-size actions affect the focused pane interactively. Meowsky does not change font settings; the cat is designed for the current profile and pane size.

The Windows installer configures `Alt+Shift+-` and `Alt+Shift++` to split using the focused pane's current directory. It preserves existing split directions and permission options, backs up changed Terminal settings beside `settings.json`, and leaves unrelated settings intact. Open Terminal once before installing; missing or ambiguous settings stop this step with instructions. If several settings files exist, set `WT_SETTINGS_DIR` to the intended settings directory before retrying. Explicit profile, command-line, or starting-directory overrides on these shortcuts require manual review. Shared shortcut arrays and duplicate bindings also require separate, unambiguous bindings first.

Meowsky's PowerShell profile reports the filesystem directory at each prompt using OSC 9;9, even when `WT_SESSION` is missing. It wraps the existing prompt once per session; a prompt replacement loaded afterwards must retain directory reporting. Profiles launched with `-NoProfile` do not receive this integration. After installation, open a fresh PowerShell pane, change into a nested directory, use both split shortcuts, and run `Get-Location` in each new pane. New panes should start in that nested directory. Splitting while an application is running uses the last directory reported by the shell. This follows [Microsoft's directory-inheritance guidance](https://learn.microsoft.com/en-us/windows/terminal/tutorials/new-tab-same-directory).

`ptree [level]` remains available independently. Feature help lives at `features/<name>/help.txt`: PowerShell supports `meowsky <command> -h` and `-Help`. Bare `meowsky -h`, `help`, and `--help` display global help.

Legacy `project-colors.json` files are ignored and left untouched. `meowsky color` remains an explanatory compatibility command. Apply terminal colors through `meowsky identity apply <id> --target terminal`. Markdown previews use the system temporary directory under `meowsky-preview`. Windows Codex uses [its session-context resource](../features/codex/codex-orientation.md), retaining a context-only fallback when the primary template cannot be found. The prompt contains a startup date, root, top-level tree, Git summary, and startup instructions. Codex reads the available `current.md`, `spec.md`, and `goal.md` from the first folder containing any of them, checking `dev/` before `development/`. If both folders lack these files, Codex gives a brief orientation from README and relevant docs. Durable rules come from native `AGENTS.md` discovery. Detailed conventions are read only when relevant.

If splits open in the wrong directory, check `$global:MeowskyTerminalPromptInstalled` in the original pane. A missing prompt wrapper can indicate a blocked profile (see execution policy above) or a shell launched with `-NoProfile`. Some Terminal launch paths leave `WT_SESSION` unset; directory reporting still works in those panes. See [Microsoft's default-terminal environment issue](https://github.com/microsoft/terminal/issues/13006).

If a split unexpectedly requests administrator permission, open Terminal Settings and turn off **Run this profile as Administrator** for the affected profile, including any inherited profile default. Duplicate mode reuses that profile. The installer preserves personal profile elevation preferences; setting up directory inheritance does not disable them.

## Linux / Ubuntu

```bash
bash ./scripts/install-linux.sh
```

The installer copies the shell bootstrap and its core and feature files into `${XDG_CONFIG_HOME:-$HOME/.config}/meowsky`, copies the editor configuration, and adds the runtime import to `.bashrc` and `.zshrc`. It installs the existing apt/npm dependencies and bootstraps Neovim. It installs the global Codex template if `${CODEX_HOME:-$HOME/.codex}/AGENTS.md` is missing. If the existing file differs, type `replace` to back it up and install the template, or press Enter to keep it. Open a new terminal afterwards. [Shell bootstrap](../shell/meowsky.sh)

```bash
export WORK_HOME="$HOME/work" # optional; persist in your shell rc
meowsky
meowsky my-app
meowsky ./
meowsky md ./README.md
meowsky pdf ./docs/spec.pdf
```

Linux retains its smaller command set, context-only Codex prompt, tmux layout and session reattachment. It does not add PowerShell color, matrix, direct Codex or help commands. Tree output uses eza when available, otherwise find. Previews use xdg-open.

## Editor verification

Open Neovim, inspect `:checkhealth`, `:Lazy`, and `:Mason`, and edit TypeScript/TSX to verify highlighting, completion and diagnostics. Open a C file to check `:LspInfo`, `:CBuild`, and C highlighting.

The configuration defines no custom key mappings. Verify native controls: `:w` saves, `u` undoes, `Ctrl+R` redoes, and `v` starts visual selection. Plugins may supply their own defaults. The installer copies `nvim/init.lua` and its C module to `%LOCALAPPDATA%\nvim`; update the installed copies and restart Neovim to apply configuration changes.

See [architecture.md](architecture.md) for ownership, dependencies and regression verification.
