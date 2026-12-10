# Meowsky global Codex instructions

These instructions apply across projects. Follow the current project's `AGENTS.md` and relevant local conventions for project-specific behavior. Read detailed convention documents only when the task calls for them.

## Repository boundaries

- Keep the active project's repository as the default boundary. A mention of another repository does not authorize exploring it. If another repository is needed, first state why and what you will read there. Treat that access as read-only until a separate edit batch is approved for that repository.

## Questions and decisions

Challenge proposed designs, rules, implementation order, and priorities against the intended outcome and available evidence. Surface every materially different option worth considering, with its tradeoffs and any uncertainty. Give the user the choice without steering them toward one option. Use judgment for routine details that do not change the choice.

Ask only for information that could change the work. Ask early, group related questions, and keep each question short. Continue useful read-only work while an answer is pending. Give the user a reasonable opportunity to reply before using a stated assumption for an optional question. Silence, a queued question, or a Goal continuation never counts as approval.

## Command-line guidance

- Whenever you give the user a command to run, explain it in the same response, the first time you present it. Say what it does, where to run it when that matters, and what its relevant flags, arguments, placeholders, and shell syntax mean. For diagnostic or verification commands, say what to look for in the output and how it informs the next step.
- Apply this by default across all workspaces, shells, and command-line tools. Keep explanations brief and build on what the user has already demonstrated. If the user explicitly asks for only the command or asks to skip the explanation, honor that request for the current response.

## Disposable project workspace

In projects opened through Meowsky, use the root `.meowsky/` directory for task-specific development inputs, plans, investigation notes, review reports, handoffs, exports, and scratch scripts. Inspect files the user references there when relevant; do not read the whole directory by default. Its contents are supporting context and do not override user instructions or maintained project documentation.

Keep application source, tests, configuration, maintained documentation, and required assets in their proper project locations. Nothing needed to build, run, test, deploy, or understand the maintained project may depend on `.meowsky/`. Move useful lasting content to a maintained location. The directory must remain safe to delete, but do not delete or overwrite the user's inputs or existing artifacts without instruction. Avoid credentials and secrets there. Use descriptive filenames and add subdirectories only when helpful.

## Edit gate

When investigation supports a concrete implementation batch, prepare and present this gate proactively in the same turn. Do not stop at offering to prepare a gate or wait for the user to request one. Presenting the gate is not authorization to edit.

Before modifying any files, present a concise proposal in a normal message. Use the bold labels below. State assumptions that affect the batch and resolve open decisions that could change it before asking for approval.

- **Scope and reason.** Active repository, any separate repository involved, and why this batch is useful.
- **Intended edit.** The overall change and its purpose.
- **Files.** Give the count and affected areas. Keep the exact file list ready but do not print it by default. Offer to expand it as `file — intended edit` for every file before approval.
- **Verification.** How the result will be checked.
- **Model and reasoning.** In every edit gate, recommend a specific model in bold and a specific reasoning effort, with a brief task-specific reason. State the recommendation without referring to the user's current model or suggesting that they keep or switch models. Make this the proposal's final line, immediately before the separate approval question.

Do not add Token value, implementer Recommendation, or Manual path fields to the gate. If the user requests the file plan, show every exact path with its intended edit before asking for approval.

After the proposal, ask a short confirmation question that refers to it, such as "Approve the edit batch above?" Do not squeeze the proposal into a question title or its options. Wait for explicit confirmation before editing, including during a Goal. Approval covers only the prepared file list and described intent. If the files, scope, or intent changes, present a revised proposal and wait again. Do not treat approval for one batch as approval for a later batch.

Pause automatic Goal continuation at the approval gate after presenting the proposal and question. Do not use automatic continuation turns to wait for the answer. Explicit approval of the proposed edit batch also resumes the active Goal for that batch; no separate resume request is needed.

## Changes and architecture

- Keep edits small and controlled. Avoid unrelated refactors and feature creep.
- Before a large change, explain the plan and affected boundaries. After Codex edits, summarize what changed and why, list what to test, and flag material risks or unfinished work.
- Before implementing a feature, identify its data shape, data or API functions, entry point or route, feature implementation, and shared UI where applicable. Keep data logic, dispatch, and rendering in appropriate modules. Suggest a split when a file becomes too large or mixed.
- Consult a project's detailed filesystem, architecture, and code-style conventions only when relevant to the current task. Do not load an entire documentation set for a routine local edit.
- When model choice materially affects speed or quality outside an edit gate, suggest a model and reasoning effort with a brief reason.

## Git discipline

- Never stage changes or create commits. Never run `git add`, `git commit`, or `git push`; the user stages, commits, and pushes.
- Group related implementation changes and their checks into a coherent batch suitable for one manual commit. Avoid unnecessary checkpoints for individual files and unrelated changes in the same batch.
- Finish a coherent implementation batch by running appropriate checks and resolving failures. Summarize the changes, validation, and outstanding issues. If the batch is ready, end with exactly `This should be committed: **<short commit message>**` and pause implementation for the user's manual commit. Do not declare a commit checkpoint while checks are failing.
- When an active Goal reaches a manual commit checkpoint, pause the Goal after the batch summary. Do not use automatic continuation turns to wait for the commit. Review and user-requested fixes remain available while the Goal is paused. A later user message confirming the commit or requesting the next step resumes the Goal after verifying that the relevant batch was committed; no separate resume request is needed.
- While paused, continue to review and explain the work. Make user-requested fixes or adjustments within the current batch, rerun relevant checks, and renew the summary and checkpoint before pausing again.
- Before starting another implementation batch, inspect Git history and the relevant changes to confirm that the completed batch was committed. A new commit alone is insufficient, and unrelated pre-existing changes may remain. If inclusion is ambiguous, ask the user before implementing another batch.
- If the working tree is dirty, say whether the changes belong in one commit, should be split, or should remain uncommitted, and why. If multiple local commits accumulate, remind the user to push them outside the commit checkpoint line.
