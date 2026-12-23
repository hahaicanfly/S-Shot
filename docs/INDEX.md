# {{PROJECT_NAME}} — Docs Index

> This directory holds all design documents, architecture decisions, plans, and learning records.
> Every agent must check this INDEX before reading a document, to avoid reading the wrong version.

---

## Architecture Documents

| File | Purpose |
|------|------|
| [`architecture/invariants.md`](architecture/invariants.md) | Mechanically verifiable hard rules (INV-*), referenced directly by hooks |
| [`architecture/domains.md`](architecture/domains.md) | Domain boundaries and change-impact assessment table |

---

## Release & Distribution

| File | Purpose |
|------|------|
| [`RELEASING.md`](RELEASING.md) | GitHub Actions release pipeline, Route A/B signing, and Homebrew Tap setup |
| [`../README.md`](../README.md) | User-facing product overview, download, Homebrew install, and build instructions |

---

## Plan System

| File / Directory | Purpose |
|------------|------|
| [`plans/PLANS.md`](plans/PLANS.md) | ExecPlan spec and template |
| [`plans/BACKLOG.md`](plans/BACKLOG.md) | S-Shot feature backlog (F-015~F-021, from the macshot study) and rejected items |
| [`plans/active/`](plans/active/) | In-progress ExecPlan instances (version-controlled) |
| [`plans/completed/`](plans/completed/) | Completed ExecPlans (archived, version-controlled) |

---

## Architecture Decision Records (ADR)

| File | Status | Summary |
|------|------|------|
| [`decisions/ADR-template.md`](decisions/ADR-template.md) | Template | ADR authoring template |
| [`decisions/PDR-template.md`](decisions/PDR-template.md) | Template | Product Decision Record authoring template (product/feature decisions, not architecture — see file header for when PDR is mandatory) |

> When adding an ADR: `decisions/ADR-NNNN-<short-slug>.md`, and add a row to this table.
> When adding a PDR: `decisions/PDR-NNNN-<short-slug>.md`, and add a row to this table.

---

## Strategy & Market Research Reports

| File / Directory | Purpose |
|------------|------|
| [`research/README.md`](research/README.md) | Filing point + naming rule (`docs/research/<YYYY-MM-DD>-<slug>.md`) for pm / market-researcher / competitive-analyst / data-analyst output; every report requires a 假設-證據表 and a Sources section, reviewed via review-protocol.md's Document Reviewer Checklist |

---

## Accumulated Lessons

| File | Purpose |
|------|------|
| [`learnings/ERRORS.md`](learnings/ERRORS.md) | AI mistake log (Pending Review → Active Lessons) |

---

## Plain-Language Layer (for non-developers)

| File | Purpose |
|------|------|
| [`PLAIN/START-HERE.md`](PLAIN/START-HERE.md) | No-jargon entry point: what to type first, what happens next, what it will never do without asking |
| [`PLAIN/claude-md-crib-sheet.md`](PLAIN/claude-md-crib-sheet.md) | One page on how "just do it" vs "write a plan first" is decided |

> Derived layer, not canon. These are read-only translations of the rule files — where they disagree with a source file, the source file governs.

---

## Harness Institution Documents (established 2026-07-04)

| File | Purpose |
|------|------|
| [`harness/DIAGNOSIS.md`](harness/DIAGNOSIS.md) | Leak diagnosis: top-3 token leaks / focus loss / error-prone spots + fixes + capability limits |
| [`harness/LETTER-TO-FUTURE-SESSIONS.md`](harness/LETTER-TO-FUTURE-SESSIONS.md) | Letter to future sessions + outstanding handoff checklist |
| `../.claude/tiers/README.md` | **The operative standing rules**: how the tier pack matched to the running model is chosen and injected (F-003) |
| `../.claude/rules/model-dispatch.md` | Model dispatch rules — full-text reference behind the tier packs, not auto-loaded |
| `../.claude/rules/judgment-rubrics.md` | Judgment externalization matrix — full-text reference behind the tier packs, not auto-loaded |
| `../.claude/templates/delegation-templates.md` | 6 delegation prompt templates |
| `../.claude/protocols/harness-maintenance.md` | Harness file maintenance protocol (permission tiers / lesson format / pruning triggers) |

> Since F-003, only `.claude/rules/security.md` is auto-loaded. The other rule files stayed in place but declare `always: false`; what actually reaches a session is the generated pack in `.claude/tiers/`. Read a rule file when a borderline case needs the reasoning behind a criterion.

---

## Knowledge Map (who writes, who reads, when it flows)

| Layer | Location | Written by | Read by | Flow rule |
|----|------|------|------|----------|
| Lessons | `docs/learnings/ERRORS.md` | Auto-appended by hooks + manually by models; human weekly review promotes | All agents | Mechanizable ones get promoted to invariants |
| Hard rules | `docs/architecture/invariants.md` | Humans (red tier) | Hooks and all agents | Promoted from ERRORS |
| Architecture decisions | `docs/decisions/ADR-*.md` | Human-approved | Planning agents | Does not flow back |
| Session snapshots | `state/session-handoffs/` | Auto by pre-compact-snapshot.py | Continuing sessions | Read-only, does not flow back |
| Native memory | `~/.claude/projects/<proj>/memory/` | Auto by Claude Code | Next session's Claude | **Only cross-session metrics and personal preferences allowed; lessons always go through ERRORS.md — once promoted, delete the full text from memory and keep only the pointer** |

---

## Where This File Is Referenced

- `CLAUDE.md`: Document Map ("full document index")
- `docs/plans/PLANS.md` §5

---

## Chinese Mirror Convention

Human-readable Chinese versions of files in auto-discovered directories (agents/rules/commands) live under `agent_docs/zh/`. All other files use a same-directory `*_zh.md` suffix (e.g. `CLAUDE_zh.md`).
