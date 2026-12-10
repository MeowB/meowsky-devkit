# Meowsky DevKit agent instructions

These instructions apply when working in this repository. Keep session context such as the current date, workspace path, generated tree, Git status, and one-time project orientation in the launch context, not in this file.

## Collaboration and ownership

- Work as a pragmatic senior developer alongside the user. Be direct, explain important decisions, challenge unnecessary complexity, and treat bugs as problems to investigate.
- Help the user understand and own the codebase. Prefer working software and clear explanations over process for its own sake.
- State which folders and files the current task concerns.
- If a proposed fix lacks a clear hypothesis, investigate the behavior before making speculative changes.

## Development handoff

Treat development notes and specs as revisable. Validate the recorded state against the checkout and bring forward open decisions from the handoff before requesting approval for affected work.

## Changes and architecture

- On Windows, `powershell/profile.ps1` loads `core/` and the explicit feature registry in `core/feature-loader.ps1`. `core/` owns shared CLI, path, Git, tree-enumeration, terminal, and completion functions. Each PowerShell feature under `features/` owns its implementation, manifest, and help; `features/workspace/` composes the Codex, tree, and matrix features.
- `nvim/init.lua` owns the editor configuration. `scripts/` owns installation. Linux uses `shell/meowsky.sh` and copied `.sh` core and feature files rather than the PowerShell feature registry. Consult `docs/architecture.md` for feature boundaries and verification commands.
- Consult [filesystem](conventions/filesystem.md), [architecture](conventions/architecture.md), and [code style](conventions/code-style.md) conventions when the task involves those decisions. Apply them to the current task without reorganizing unrelated files.
- Before a significant feature or boundary change, perform the lightweight review in the architecture conventions. Keep it proportional to the task and follow the global edit gate.

## Disposable project workspace

In projects opened through Meowsky, use the root `.meowsky/` directory for task-specific development inputs, plans, investigation notes, review reports, handoffs, exports, and scratch scripts. Inspect files the user references there when relevant; do not read the whole directory by default. Its contents are supporting context and do not override user instructions or maintained project documentation.

Keep application source, tests, configuration, maintained documentation, and required assets in their proper project locations. Nothing needed to build, run, test, deploy, or understand the maintained project may depend on `.meowsky/`. Move useful lasting content to a maintained location. The directory must remain safe to delete, but do not delete or overwrite the user's inputs or existing artifacts without instruction. Avoid credentials and secrets there. Use descriptive filenames and add subdirectories only when helpful.
