---
name: run-plan
description: Use when an implementation plan with a dependency map should run unattended across chained headless sessions, or when writing-plans offers multi-session execution. Prints the driver command. It does not run anything.
---

# Run a plan across sessions

Print the command for the user to run in their own terminal, then stop. Do not run it yourself.

The driver lives two levels above this skill's base directory, in `scripts/plan-session-driver.ps1`. Resolve that absolute path from the base directory shown when this skill loaded.

```powershell
pwsh "<resolved path to plan-session-driver.ps1>" `
  -ProjectPath "<root of the repository where the plan runs>" `
  -PlanFile "<plan-file-name>.md"
```

- `-PlanFile` is the bare file name. The driver looks for it in `docs\superpowers\plans`.
- The driver needs a clean working tree, whether it creates a work branch (the default) or runs on the active one with `-UseCurrentBranch`. Do not commit the plan or its spec: list `docs/superpowers/specs/` and `docs/superpowers/plans/` in `.gitignore`, which also covers the checkpoint and the driver's own files.
- The driver handles one repository. A plan that spans several repositories cannot run with it.
- Keep the other parameters at their defaults unless the user asks.

## Follow-up prompt (interactive sessions only)

If a person is conversing in this session, add after the command, in the user's language:

1. **Estimated duration**, as a data point: (levels in the plan's Dependency Map + 1 for the close) × ~15 min. Skip it if the map cannot be read.
2. **Recommendation**: when the driver finishes, paste the prompt below into a **new** Claude Code session in the project, not this one. This session's context (brainstorm, plan) is stale by then and expensive to reload.
3. **The prompt**, in one copyable block translated to the user's language, with the real project path, plan file name and work branch (by default the plan file name without `.md` and without its `YYYY-MM-DD-` prefix; the active branch with `-UseCurrentBranch`):

```text
The plan-session-driver finished running <plan-file-name>.md in <project path> (branch <work branch>).
1. Read docs/superpowers/plans/.driver-status.json (globalStatus, reason) and .final-review-<plan-file-name>.md if it exists.
2. If globalStatus is DONE: verify build and tests on the branch, then continue with superpowers:finishing-a-development-branch.
3. If it is FAILED, STOPPED or BLOCKED: diagnose from docs/superpowers/plans/.driver-logs/ (latest session logs) and propose how to resume; the same driver command resumes from the checkpoint.
4. Then look for the project's status or handoff file (ESTADO*, HANDOFF*) and propose the next step it points to (for example, the next plan).
```

If the skill was invoked by another agent, a subagent, `claude -p`, a driver child session or any orchestrator with no person present, print only the command. When in doubt, treat the session as non-interactive.
