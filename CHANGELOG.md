# Changelog

## [Unreleased]

## [0.3.3] — 2026-12-10

### Changed
- External step mode: the git block refreshes during the session and is not cleared by a step without `add_dirs`. Plan mode does not change.

## [0.3.2] — 2026-12-10

### Added
- External step mode: the step may return the optional fields `title`, `branch`, `cost_usd` and `git_bases` (keys equal to the `add_dirs` strings). They are used only in step mode. `Get-GitSummaryMulti` accepts `-BaseByRoot`; a missing base gives `error` for that repo and does not fall back to `develop`.
- Status: `step` block (`title`, `costUsd`) for the dashboard. `workBranch` is published when `branch` is non-empty and differs from the current one; a step without a branch does not clear it.
- Dashboard: step title, branch, sessions and cost as a fallback ("costo de tramos (FAD)"; sessions with `fallback_paso` read "<used> · sin tope por plan (máx. <budget>)").

### Changed
- The dashboard server stays alive until `DashboardIdleMinutes` (120 by default) after the driver ends, on purpose.
- Documented the 15 s cap on the step query during the session (a failure or timeout is ignored).

## [0.3.1] - 2026-12-09

### Changed
- External step mode (`-StepCommand`): the dashboard now refreshes the step's progress (`totalLevels`, `currentLevel`, `reason`) every 60 s during the session, instead of only between launches. A failure of that query is ignored with a warning. Plan mode does not change.

## [0.3.0] - 2026-12-08

### Added
- External step mode (`-StepCommand`, `-StepWorkDir`): an external command decides each launch with the `launch`, `done`, `await` and `failed` actions; the driver needs no repo and manages no branches. Mutually exclusive with `-PlanFile`.
- `-ProfilePath`: external permissions profile for both modes, with the same validation as `plan.settings.json`.
- MCP by name with a profile: `-AllowMcp` is accepted without `-UnsafeSkipPermissions` when `-ProfilePath` allows those tools.
- Final state `AWAITING_HUMAN` and its notice, for a run that waits for a person's decision.
- Dashboard: git summary for each repo in `add_dirs`.

### Changed
- None in plan mode.

## [0.2.2] - 2026-12-06

### Added
- `run-plan` skill: in interactive sessions it now adds, after the driver command, the estimated duration ((Dependency Map levels + 1 close) x ~15 min), a recommendation to run the follow-up in a new Claude Code session, and a copyable follow-up prompt that reads `.driver-status.json` and the final review, finishes the branch on DONE, and diagnoses from `.driver-logs/` on FAILED/STOPPED/BLOCKED. Agents, subagents, `claude -p` and driver child sessions still get only the command.

### Fixed
- Dashboard: at start-up it no longer shows every level as completed. A `.controller-state.json` checkpoint that belongs to another plan is ignored when computing the current level; a checkpoint without `plan` is still accepted.

## [0.2.1] - 2026-12-06

### Fixed
- Dashboard: with an automatic session budget, the "Sesiones" tile shows the expected sessions (one per pending level plus the close) apart from the budget ceiling, for example "7 de 8 previstas · tope 16", so the ceiling no longer reads as the plan's session count. The session tile counts history entries as attempts ("intentos en historial"), since retries add entries.

## [0.2.0] - 2026-12-01

### Added
- `Assert-PlanMapFormat`: the driver now rejects a plan whose Dependency Map has the Level column anywhere but the last position, with the exact reason, before launching any session. Plans without a Dependency Map section are still accepted.

### Changed
- Plans that previously ran with a misplaced Level column now fail fast at start-up.

## [0.1.1] - 2026-11-24

### Added
- Plugin icon (`.claude-plugin/icon.png`).

### Changed
- The driver's `-LevelEffort` default is now `medium` (was `high`), so level sessions cost less. `-CloseEffort` stays at `high`: the close session's final review is the last gate before DONE.

## [0.1.0] - 2026-11-14

### Added
- `.claude-plugin/plugin.json`, with `rogue-workflow` as a dependency.
- `run-plan` skill, which prints the driver command.

### Changed
- The driver runs each level with `rogue-workflow:subagent-driven-development`.
- The close session finishes the plan: final review, fix wave, scoped re-review, rulings and full suite. It gets the base branch, or a candidate to confirm, from the driver, ends with `COMPLETE` and never merges, pushes or opens a pull request; opening the pull request stays with you.
- The close session keeps its record in `.final-review-<plan>.draft.md` and renames it to the `.final-review-<plan>.md` marker when the suite is green; the marker still means the plan is closed.
- The level prompts leave the re-review cap to `rogue-workflow`'s fix loop.
- The dashboard strips the plugin prefix from agent types and shows the combined review, the model of each dispatch, a "Cierre" group and the ready-to-integrate state that still needs a pull request.
- The clean-tree check ignores the close marker and its draft.
- The end-to-end driver tests carry the `Slow` tag, and a test hook sets the decision wait in seconds.
- README: install, the `rogue-workflow` requirement, the `run-plan` skill and the driver's limits.
