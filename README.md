# multisession-dev-plugin

A PowerShell driver that runs an implementation plan in chained headless Claude Code sessions,
one dependency level per session, with a local dashboard to follow the run.

It expects plans with a Dependency Map (a `Task | Depends On | Level` table), like the ones
`rogue-workflow:writing-plans` writes.

## Status

Version 0.3.3. In progress: it is in the [catalog](https://github.com/therogueroadmap/marketplace),
and I am still testing it against real plans.
I publish it to work on it in the open.

## Install

From the [The Rogue Roadmap catalog](https://github.com/therogueroadmap/marketplace):

```text
/plugin marketplace add therogueroadmap/marketplace
/plugin install multisession-dev-plugin@therogueroadmap
```

## Requirements

- Windows with PowerShell 7 (`pwsh`).
- Claude Code CLI on `PATH`.
- The `rogue-workflow` plugin, its declared dependency: every session runs `rogue-workflow:subagent-driven-development`.
- Python 3 for the dashboard server.
- Pester 3.4.0 (the tests use the `Should Be` syntax, which fails on Pester 5) and pytest to run the tests.

## Usage

The `run-plan` skill prints the driver command for a plan; `rogue-workflow:writing-plans` offers it when a plan suits unattended execution. You can also run the driver yourself:

```powershell
pwsh scripts/plan-session-driver.ps1 -ProjectPath <project root> -PlanFile <plan>.md
```

A bare `-PlanFile` name is resolved inside `docs/superpowers/plans` of the project; absolute paths and relative paths with a folder also work. Without it, the driver picks the plan when that folder has exactly one `.md` file.
The dashboard listens on port 8787 by default (`-Port`).

### Limits

- One repository per run (plan mode only; external step mode has no such limit). A plan that spans several repositories cannot run with the driver: run it interactively, or split it into one plan per repository.
- A clean working tree. List `docs/superpowers/specs/` and `docs/superpowers/plans/` in `.gitignore`: that covers the plan, its spec, the checkpoint and the driver's own files, as long as the plan lives under `docs/superpowers/plans/`.
- By default the driver creates a work branch named after the plan, from `develop`, `main` or `master`. With `-UseCurrentBranch` it runs on the active branch instead.
- When it finishes, the plan is closed in full: final review, its fix wave, the scoped re-review, the rulings and the full suite, with the result in `docs/superpowers/plans/.final-review-<plan>.md`. The close session ends with `COMPLETE`; it never merges, pushes or opens a pull request. If the close is cut short, the record stays as `.final-review-<plan>.draft.md` and the next close session resumes from it. The dashboard can then show "Lista para integrar, falta PR": merging and opening the pull request are up to you.

## External step mode

For when another tool decides what to launch next (for example the Full Auto Developper engine), instead of a plan with a Dependency Map. The driver launches, watches, retries, notifies and shows the state; the external command decides the work.

```powershell
pwsh scripts/plan-session-driver.ps1 -ProjectPath <project root> -StepCommand '<command>' -StepWorkDir <folder>
```

- `-StepCommand`: turns the mode on. It cannot be combined with `-PlanFile`: the driver aborts with "-StepCommand y -PlanFile son excluyentes".
- `-StepWorkDir`: required with `-StepCommand`. It holds `.driver-status.json`, `.driver-logs/` and the other driver files; it is created if missing.
- `-ProfilePath`: an external permissions profile, for both modes. It replaces `plan.settings.json` and goes through the same validation (no `bypassPermissions`, no `dangerously`).
- MCP by name: with `-ProfilePath`, `-AllowMcp <names>` is accepted without `-UnsafeSkipPermissions` when the profile allows those tools (`mcp__<name>__*`). Without `-ProfilePath`, the previous rule holds.

### Step contract

The driver runs the command before and after each session. The last non-empty line of stdout must be one JSON object with one of these actions. The output must be UTF-8: the driver reads it as UTF-8 and sets `PYTHONIOENCODING=utf-8` and `PYTHONUTF8=1` in the step's environment, so a Python step writes UTF-8 even when its output is redirected. A step in another runtime must emit UTF-8 on its own; otherwise non-ASCII characters (labels, paths) arrive corrupted.

```json
{"action": "launch", "prompt": "/fad-next-ticket --ticket MTRX-318 --auto --resume --unattended <H>",
 "effort": "medium", "fingerprint": "<hash>",
 "progress": {"label": "MTRX-318 · level-envio_admin-1", "done": 4, "total": 7},
 "add_dirs": ["<repo path>"], "watch_paths": ["<state file>"]}
{"action": "done", "reason": "completed", "summary": "PR https://... · Jira EN REVISION"}
{"action": "await", "reason": "cp3", "resume_command": "/fad-next-ticket --ticket MTRX-308 --resume"}
{"action": "failed", "reason": "<engine reason>", "resume_command": "..."}
```

- `launch`: runs a session with `prompt` and `effort`; the model is the one from `-Model`. `progress` (`label`, `done`, `total`) feeds the dashboard in place of the Dependency Map. `add_dirs` are passed as `--add-dir`, because the repos can live outside `-ProjectPath`. `watch_paths` are files whose modification time counts as activity for the idle watchdog, so a parent session waiting quietly on a background task is not taken for hung.
- `fingerprint`: hash of the state that counts as progress. If the step returns the same fingerprint after a session, it counts as no progress and `-NoProgressRetries` applies.
- `done`: the run finished (`DONE`).
- `await`: the run waits for a person. The final state is `AWAITING_HUMAN`, distinct from `STOPPED` and `FAILED`; the notice includes `resume_command` and says a decision is pending, not that it failed. It has no deadline.
- `failed`: the run stops as failed (a `resume_command` is kept and shown in the notice). Non-JSON output, a line with `error`, or exit code other than 0 also count as `failed`. A step that does not answer in 60 s is killed and counts as `failed`.

In this mode the driver does not require a repository and does not manage branches: that is up to the external tool (`-WorkDir`, `-UseCurrentBranch` and `-BranchName` are ignored, with a warning). There is no plan to derive the session budget from, so with `-MaxIterations 0` the budget falls back to 200 sessions (`fallback_paso`; plan mode keeps its own derived budget, with a fallback of 30). A runaway run is still bounded by `-NoProgressRetries` and `-MaxCostUsd`; pass `-MaxIterations` to set a different limit. The dashboard shows a git summary for each repo in `add_dirs`.

Optional step response fields (they can come in any response of the step), used only in step mode:

- `title`: the step's title, shown by the dashboard.
- `branch`: the work branch. It is published as `workBranch` when it is non-empty and differs from the current one; a step without `branch` does not clear it.
- `cost_usd`: the step's accumulated cost, used by the dashboard as a fallback (subtitle "costo de tramos (FAD)").
- `git_bases`: object mapping each repo to its base branch for the git summary. Its keys must be the exact strings of `add_dirs`. A base that does not exist gives `error` for that repo; it does not fall back to `develop`.

The status file carries these data in a `step` block: `{ "title": ..., "costUsd": ... }`, only in step mode and only if the step returns any of them. With `fallback_paso` the dashboard shows sessions as `<used> · sin tope por plan (máx. <budget>)`.

During a session the driver refreshes the step's progress every 60 s; that query has a 15 s cap, and a failure or timeout is ignored with a warning. When the response carries `progress`, the refresh also publishes the `step` block (title and cost). After the driver ends, the dashboard server stays alive until `-DashboardIdleMinutes` (120 by default) without use, on purpose, so the final state can be read.

## Tests

```powershell
Import-Module Pester -RequiredVersion 3.4.0 -Force; Invoke-Pester -Path tests
# Quick run (about 2 min), without the end-to-end driver tests tagged Slow:
Import-Module Pester -RequiredVersion 3.4.0 -Force; Invoke-Pester -Path tests -ExcludeTag Slow
python -m pytest tests/python
```

## License

MIT
