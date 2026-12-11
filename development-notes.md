# Development notes

- Show when startup Git status was verified and flag cached counts when the fetch fails.
- Consider opt-in fast-forward auto-pull at startup for clean branches that are behind.
- Rework `meowsky -h` into a concise command overview. Show each command once, point readers to command-specific help for detailed syntax and examples, and document `meowsky ./ --skip` for launching without repository `AGENTS.md` instructions.
- Show only the final workspace folder name in Alt+Tab for `meowsky ./` and `meowsky bach`.
- Start Meowsky Windows Terminal windows one font-size step smaller, equivalent to `Ctrl+-` once.
- Make `meowsky md *` preview all Markdown files in the current directory.
- Fix relative image paths in `meowsky md` preview. Reproduce with `![Proof](CP05.png)` and place `CP05.png` beside the Markdown file. The image does not display, and clicking its link reports `This link is invalid: CP05.png`. Resolve relative image paths from the Markdown file's directory. The cause is unverified.
- Review the DevKit docs for overlap, stale guidance, and misplaced material.
- Add command suggestions based on shell history to the basic DevKit, matching the autocomplete already available on the laptop.
- Reduce the default PowerShell terminal font size by the equivalent of three Ctrl+- presses so it does not need to be resized on startup.
- Test and challenge the global Codex instructions on both desktop and laptop using the same representative tasks. Compare the behavior and reconcile the global instructions with the DevKit and Bach instructions where applicable, so shared rules stay in sync and Codex behaves consistently on both machines.
- Improve Neovim support for PostgreSQL scripts. Check filetype detection and syntax coloring so SQL structure is easy to read. Add PostgreSQL-aware diagnostics that visibly flag rejected syntax and keep those cues distinct from ordinary highlighting. Reproduce the reported `gg=G` indentation behavior and define a consistent SQL writing style with suitable indentation and formatting tooling.
- Make remote SSH sessions visually obvious in the shell prompt. During desktop-to-laptop testing, both machines were named `Crowbar` and the prompt gave no clear indication that commands were running on the laptop. Show an `SSH` label and the remote hostname, with color as an additional cue. Check which shell Windows OpenSSH starts before choosing where to implement it.
- Investigate why pressing Ctrl+L removes the initial working-directory display while running `clear` leaves it visible. Check what each action invokes before choosing a fix.
