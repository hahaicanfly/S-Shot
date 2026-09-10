## Harness Maturity Report — /Users/archerwei/AI Projects/BaseAIProject
**Date**: 2026-09-10
**Total score**: 92 / 100 → Level 4 [Self-Monitoring]
**Baseline**: 2026-07-21 scored 90 / 100 (also L4). Net **+2**; see "Delta vs 2026-07-21" below.

Rubric: `.claude/skills/harness-eval/rubric.md` v1.0. Scan run against the working tree of
branch `feat/f-005-harness-evolution` at commit `510d2e7` (F-005 Phase A landed; Phases B–G
still in flight — this report is the pre-B baseline for that work).

### Score Card

| Dimension | Score | Max | Comment |
|---|---|---|---|
| D1 — Constitutional Layer | 14 | 15 | `CLAUDE.md` 94 lines / 6,204 chars, genuinely minimal with a real canon hierarchy + tiered `tier pack` budget strategy + secret no-read guardrail; 7 rule files. Loses 1 pt on "role definition" — same call as 2026-07-21: present but split across an unfilled `{{PROJECT_NAME}}`/`{{PROJECT_TAGLINE}}` slot and behavioural (not identity) framing. |
| D2 — Agent Coverage | 10 | 10 | 14 agent files, all 5 core roles (pm/architect/tech-lead/security-reviewer/qa-engineer) present by filename + frontmatter. Full. |
| D3 — Hook System | 20 | 20 | 9 hooks + 2 shared libs, all 4 rubric hooks present and wired in `settings.json` (plus SessionStart / SubagentStart / UserPromptSubmit / PreCompact). `QUICK_CHECKS` carries real INV-SEC-001/002 regex. `pre-tool-use-guard.py` is real exit-2 enforce (field-tested, 17 historical `enforced_block` events). Strongest dimension, unchanged. |
| D4 — Invariants | 12 | 15 | GIT (5 rules) + SEC (real grep patterns) score full. Project-specific: `INV-ARC-001` (standing-context budget) + `INV-ARC-002` (ExecPlan completion vs checkboxes) now exist and are mechanically gated → **2/5** (rubric: ≥3=5, 1-2=2). INV-TEST/API/BLD still `> Fill in project X invariants.` placeholders. **+2 vs 2026-07-21** (was 0/5 on this line — the two ARC rules were promoted by F-003 on 2026-07-29). |
| D5 — ExecPlan System | 10 | 10 | **+4 vs 2026-07-21.** `docs/plans/completed/` now holds **4 real ExecPlans** (F-001 verifiability batch, F-002 guided-start, F-003 tiered harness, F-004 retro triple-fix), each with acceptance evidence and Progress/Decision logs; F-005 active. 2026-07-21 scored 6/10 because `active/` and `completed/` held only `.gitkeep` — "never activated". That gap is fully closed: the apparatus has run end-to-end four times. |
| D6 — Memory & Retro Loop | 11 | 15 | **−4 vs 2026-07-21**, almost certainly an environment artifact, not a capability regression. `ERRORS.md` has 24 dated Active Lessons (full 5/5), `SCHEMA.md` + `state/.gitignore` present (4/4). But `state/hook-events.jsonl` and `state/session-handoffs/*` are **absent in this checkout** → "has real runtime data" scores 0/4. `state/*` is gitignored by design, so it does not survive a clone / move between machines; the 2026-07-21 run measured a working machine with 1,518 live event lines. See Gap #2 — the loop is code-verified and wired, but its "has actually run" evidence is unprovable on a fresh checkout. |
| D7 — Skills & Commands | 10 | 10 | 18 skill dirs, key skills (code-review, multi-agent-review, harness-eval) substantive, `/last-word` present. Full, unchanged. |
| D8 — SkillOpt Loop Readiness | 5 | 5 | `hook-events.jsonl` format + `_lib.append_jsonl` writer, `ERRORS.md` Pending Review + Active Lessons dual structure, `pr-retro` "Case C" explicit skill-edit trigger. Full — evidence-collecting + human-gated, exactly L4. |
| **Total** | **92** | **100** | |

### Delta vs 2026-07-21 (90 → 92)

| Dim | 07-21 | 09-10 | Δ | Cause |
|---|---|---|---|---|
| D4 | 10 | 12 | +2 | `INV-ARC-001` / `INV-ARC-002` promoted & mechanically gated (F-003, 2026-07-29) |
| D5 | 6 | 10 | +4 | 4 completed ExecPlans now exist (F-001…F-004); apparatus exercised end-to-end |
| D6 | 15 | 11 | −4 | `state/` runtime jsonl absent in this checkout — gitignored state does not travel; not a real regression |
| others | — | — | 0 | unchanged |

Scored the way 2026-07-21 measured D6 (runtime data present on the working machine), this repo
would be **96 → L5 threshold**. The repo is one D6 environment fix + project-specific invariants
away from SkillOpt-Ready.

### Gap List (priority-ordered)

**[HIGH]**
1. **Still an unforked template.** `CLAUDE.md:1` = `{{PROJECT_NAME}}`; `invariants.md` INV-TEST/API/BLD
   are `> Fill in project X invariants.` placeholders; Quick Commands build/lint/test slots unfilled;
   `post-edit-lint.py` `QUICK_CHECKS` carries only the two generic SEC patterns. By the harness's own
   "Feedback is the biggest lever" claim, the highest-leverage dimension is not yet activated. Caps
   D1 (−1) and D4 (−3 on project-specific breadth).
2. **`state/` runtime evidence does not survive a clone.** `state/*` is gitignored, so on any fresh
   checkout / new machine the D6 "has actually run" signal reads as 0 — and there is no committed
   sample or fixture to prove the loop has ever executed. A reviewer or a future session on a clean
   clone cannot tell a live harness from a dormant one.
3. **The Claude Code runtime in this session is not triggering the wired hooks.** Verified 2026-09-10:
   `pre-tool-use-guard.py` is *functional* — invoked directly it returns exit 2 on `cat .env` (with
   the `READ_DOTENV` block message) and exit 0 on `ls`, and `state/hook-events.jsonl` +
   `state/session-handoffs/` auto-create on first write. But this session's `git commit` / `Bash`
   calls produced **no** organic `hook-events.jsonl` / `commits.jsonl` lines — the only entries in the
   ledger are from the manual smoke test. So the hooks are sound; the harness runtime here is not
   executing `settings.json` hooks (build / config / permissions — unconfirmed which). Same
   "documented defense that isn't really there" risk-class as LETTER §I.1, but the defect is
   environmental, not in the repo. Needs a check on the primary dev environment.

**[MED]**
4. **D4 project-specific invariants = 2, both harness-level ARC.** No TEST/API/BLD invariant, no
   product-domain rule — expected for an unforked template, but it is what holds D4 at 12/15.
5. **`check-doc-refs.py` R3 section-ref check is lossy.** ~20 WARN across the repo (`model-dispatch.md
   §5/§6`, `judgment-rubrics.md §2/§3/§7`) where the target file exists but the `## `-heading count
   heuristic under-counts. Cosmetic, but it is noise every eval/plan inherits.

**[LOW]**
6. **D6 Active-Lessons file is approaching its trim trigger.** `ERRORS.md` is at ~189 lines against
   the 300-line `harness-maintenance.md` §5 trigger, 24 Active Lessons — healthy now, worth a
   weekly-review pass before it crosses.

### Coverage by in-flight F-005

F-005 (this branch) already addresses several standing gaps from the 2026-07-21 report:
- 07-21 gap #2/#11/#12 (no mechanical gate on unverified completion claims) → F-005 **Phase C**
  (unverified-completion sentinel in `stop-retro-logger.py`).
- 07-21 gap "CI has no doc-refs / budget gate" → F-005 **Phase B** (two new `harness-gates.yml` jobs).
- 07-21 gap #24 (nothing reads the telemetry to propose skill edits) → F-005 **Phase E**
  (new `skillopt-scan.py` under `scripts/`).
- LETTER §II "Rule accretion" → F-005 **Phase D** (tier-pack retirement trigger in
  `harness-maintenance.md` §5).

Gaps #1–#3 above are **not** in F-005 scope (activation + runtime-state portability) and are the
recommended next unit of work.

### Minimum Improvement Path (3 steps)

1. **Commit a `state/` sample fixture + a README note.** Add `state/hook-events.sample.jsonl` (a
   dozen real-shaped lines) and a line in `state/SCHEMA.md` stating live state is gitignored and the
   sample is the portable proof-of-run. Closes Gap #2, makes D6 measurable on any checkout.
   *Effort*: small (~1h). *File*: `state/SCHEMA.md`, new `state/hook-events.sample.jsonl` (un-ignore it).
2. **Black-box the hooks in the working environment.** Run the `harness-maintenance.md` §4 smoke test
   (block → exit 2, pass → exit 0) plus one real `git commit` and confirm `state/commits.jsonl` grows.
   If it does not, fix the `settings.json` hook path / `chmod +x`. Closes Gap #3.
   *Effort*: small (~30 min).
3. **Fork-activation checklist pass** (only when a real product forks this): fill `CLAUDE.md` identity
   + Quick Commands, `invariants.md` INV-TEST/API/BLD, and `post-edit-lint.py` `QUICK_CHECKS` for the
   stack. Unlocks D1 +1, D4 +3, and the Feedback dimension. *Effort*: medium, fork-time only.

### SkillOpt Readiness Index

D8 is a clean 5/5 and the qualitative picture is unchanged from 2026-07-21: **evidence-collecting and
human-gated, not closed-loop**. What is new since the last eval is the telemetry surface has widened —
`rule-events.jsonl` (RULE_FIRED / ESCALATION harvest), `verifications.jsonl` (fresh-context VERDICT
harvest), `delegations.jsonl` (per-delegation trio completeness), `session-tiers.json` (tier drift) —
all written by `stop-retro-logger.py` / `delegation-ledger.py`. F-005 Phase E (`skillopt-scan.py`)
is the first consumer that reads those four ledgers together to *propose* (not apply) skill/rule
demotions. Once that lands and has run against real data, the remaining distance to L5 is: (a) the D6
runtime-evidence portability fix, (b) a before/after trigger-rate validation loop wired into CI rather
than run by hand (`skill-creator-plus/references/eval-loop.md` is prose-guided today), and (c)
fork activation so project-specific invariants exist to optimise against.
