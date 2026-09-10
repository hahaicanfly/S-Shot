#!/usr/bin/env python3
"""skillopt-scan.py — read the harness telemetry ledgers together and surface
demotion / quality candidates, so the L4 "evidence-collecting" loop has a
machine-driven first step instead of a human eyeballing jsonl.

Consumes (all optional; absent -> that block is empty, never an error):
  state/rule-events.jsonl     RULE_FIRED / ESCALATION telemetry
  state/delegations.jsonl     per-delegation trio-completeness signals
  state/session-tiers.json    declared-vs-actual tier per session
  state/hook-events.jsonl     pre-compact-snapshot write events
  .claude/rules/*.md          the full rule roster
  .claude/agents/*.md         the full agent roster

Reports five blocks:
  1. zero-hit rules      -- .claude/rules/* with 0 RULE_FIRED over the window
                           -> harness-maintenance.md SS5/SS6 demotion candidates
  2. unused agents       -- agents never delegated to over the window
                           (INFORMATIONAL: F-003 -- "low call counts are normal",
                            never a deletion trigger on its own)
  3. weak delegations    -- share of delegations missing goal / AC / report-format
  4. tier drift          -- sessions whose declared tier != verified actual tier
  5. pre-compact health  -- snapshot write events vs files in session-handoffs/

Exit status: always 0 (a report, not a gate). `--json` for machine output,
`--self-test` to validate the counting against a synthetic fixture set,
`--days N` to change the 90-day default window.

State dir override: $HARNESS_STATE_DIR (used by --self-test).
"""
from __future__ import annotations

import argparse
import glob
import json
import os
import sys
import tempfile
from datetime import datetime, timedelta, timezone

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def _state_dir() -> str:
    return os.environ.get("HARNESS_STATE_DIR", os.path.join(REPO_ROOT, "state"))


def _iter_jsonl(path: str):
    if not os.path.isfile(path):
        return
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            for line in fh:
                line = line.strip()
                if not line.startswith("{"):
                    continue
                try:
                    yield json.loads(line)
                except ValueError:
                    continue
    except OSError:
        return


def _within(ts: str, cutoff: datetime) -> bool:
    try:
        return datetime.strptime(ts, "%Y-%m-%dT%H:%M:%S%z") >= cutoff
    except Exception:
        return False


def _rule_roster() -> list[str]:
    return sorted(
        os.path.splitext(os.path.basename(p))[0]
        for p in glob.glob(os.path.join(REPO_ROOT, ".claude", "rules", "*.md"))
    )


def _agent_roster() -> list[str]:
    return sorted(
        os.path.splitext(os.path.basename(p))[0]
        for p in glob.glob(os.path.join(REPO_ROOT, ".claude", "agents", "*.md"))
    )


def scan(days: int = 90) -> dict:
    state = _state_dir()
    cutoff = datetime.now(timezone.utc) - timedelta(days=days)

    # 1. rule hit counts
    rule_hits: dict[str, int] = {}
    escalations = 0
    for obj in _iter_jsonl(os.path.join(state, "rule-events.jsonl")):
        if not _within(obj.get("ts", ""), cutoff):
            continue
        kind = obj.get("kind")
        if kind == "ESCALATION":
            escalations += 1
        if kind != "RULE_FIRED":
            continue
        name = str(obj.get("detail", "")).split("|", 1)[0].strip() or "?"
        rule_hits[name] = rule_hits.get(name, 0) + 1
    rules = _rule_roster()
    zero_hit_rules = [r for r in rules if rule_hits.get(r, 0) == 0]

    # 2. + 3. delegations
    deleg_total = 0
    deleg_weak = 0
    seen_agents: set[str] = set()
    for obj in _iter_jsonl(os.path.join(state, "delegations.jsonl")):
        if not _within(obj.get("ts", ""), cutoff):
            continue
        deleg_total += 1
        st = obj.get("subagent_type")
        if st:
            seen_agents.add(st)
        if not (obj.get("has_goal") and obj.get("has_ac") and obj.get("has_report_format")):
            deleg_weak += 1
    agents = _agent_roster()
    unused_agents = [a for a in agents if a not in seen_agents]
    weak_rate = round(deleg_weak / deleg_total, 3) if deleg_total else 0.0

    # 4. tier drift
    drift: list[dict] = []
    st_path = os.path.join(state, "session-tiers.json")
    if os.path.isfile(st_path):
        try:
            recs = json.load(open(st_path, "r", encoding="utf-8"))
            for sid, rec in (recs.items() if isinstance(recs, dict) else []):
                if rec.get("verified") and rec.get("actual_tier") \
                        and rec.get("actual_tier") != rec.get("tier"):
                    drift.append({
                        "session": sid,
                        "declared": rec.get("tier"),
                        "actual": rec.get("actual_tier"),
                        "model": rec.get("real_model"),
                    })
        except Exception:
            pass

    # 5. pre-compact health
    snapshot_events = sum(
        1 for obj in _iter_jsonl(os.path.join(state, "hook-events.jsonl"))
        if obj.get("hook") == "pre-compact-snapshot"
        and str(obj.get("result", "")) in ("pass", "sentinel", "warn")
    )
    handoff_dir = os.path.join(state, "session-handoffs")
    handoff_files = (
        len([f for f in os.listdir(handoff_dir)
             if f.endswith(".json")])
        if os.path.isdir(handoff_dir) else 0
    )
    precompact_gap = snapshot_events - handoff_files

    return {
        "window_days": days,
        "rule_fired": rule_hits,
        "zero_hit_rules": zero_hit_rules,
        "escalations": escalations,
        "delegations_total": deleg_total,
        "delegations_weak": deleg_weak,
        "weak_delegation_rate": weak_rate,
        "unused_agents": unused_agents,
        "tier_drift": drift,
        "precompact": {
            "snapshot_events": snapshot_events,
            "handoff_files": handoff_files,
            "gap": precompact_gap,
        },
    }


def render(rep: dict) -> str:
    L = []
    L.append(f"# skillopt-scan — last {rep['window_days']} days\n")

    L.append("## 1. Zero-hit rules (demotion candidates — harness-maintenance.md §5/§6)")
    if rep["zero_hit_rules"]:
        for r in rep["zero_hit_rules"]:
            L.append(f"  - {r}  (0 RULE_FIRED)")
    else:
        L.append("  (none — every rule fired at least once)")
    L.append("")

    L.append("## 2. Unused agents (INFORMATIONAL — low call counts are normal, F-003)")
    L.append("  " + (", ".join(rep["unused_agents"]) if rep["unused_agents"] else "(none)"))
    L.append("")

    L.append("## 3. Weak delegations (missing goal / AC / report-format)")
    L.append(
        f"  {rep['delegations_weak']}/{rep['delegations_total']} "
        f"({rep['weak_delegation_rate']:.1%}) — target 0%"
        if rep["delegations_total"] else "  (no delegations recorded in window)"
    )
    L.append("")

    L.append("## 4. Tier drift (declared != verified actual)")
    if rep["tier_drift"]:
        for d in rep["tier_drift"]:
            L.append(f"  - {d['session']}: declared {d['declared']} / actual {d['actual']} ({d['model']})")
    else:
        L.append("  (none)")
    L.append("")

    pc = rep["precompact"]
    L.append("## 5. Pre-compact snapshot health")
    L.append(f"  snapshot events: {pc['snapshot_events']} | session-handoffs/ files: {pc['handoff_files']}")
    if pc["gap"] > 0:
        L.append(f"  ⚠ {pc['gap']} snapshot event(s) with no matching handoff file — possible silent failure")
    L.append("")

    L.append(f"escalations in window: {rep['escalations']}")
    return "\n".join(L)


# --- self-test ----------------------------------------------------------------

def _self_test() -> int:
    now = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S%z")
    with tempfile.TemporaryDirectory() as d:
        with open(os.path.join(d, "rule-events.jsonl"), "w") as fh:
            fh.write(json.dumps({"ts": now, "kind": "RULE_FIRED", "detail": "clarify-first|missing=2, asked"}) + "\n")
            fh.write(json.dumps({"ts": now, "kind": "ESCALATION", "detail": "sonnet->opus|x"}) + "\n")
        with open(os.path.join(d, "delegations.jsonl"), "w") as fh:
            fh.write(json.dumps({"ts": now, "subagent_type": "Explore", "has_goal": True, "has_ac": True, "has_report_format": True}) + "\n")
            fh.write(json.dumps({"ts": now, "subagent_type": "pm", "has_goal": True, "has_ac": False, "has_report_format": True}) + "\n")
        with open(os.path.join(d, "session-tiers.json"), "w") as fh:
            json.dump({"s1": {"tier": "strong", "verified": True, "actual_tier": "light", "real_model": "haiku"},
                       "s2": {"tier": "mid", "verified": True, "actual_tier": "mid"}}, fh)
        with open(os.path.join(d, "hook-events.jsonl"), "w") as fh:
            fh.write(json.dumps({"ts": now, "hook": "pre-compact-snapshot", "result": "sentinel"}) + "\n")
            fh.write(json.dumps({"ts": now, "hook": "pre-compact-snapshot", "result": "sentinel"}) + "\n")
        os.makedirs(os.path.join(d, "session-handoffs"))
        open(os.path.join(d, "session-handoffs", "a.json"), "w").close()

        os.environ["HARNESS_STATE_DIR"] = d
        rep = scan(days=90)
        ok = True

        def chk(label, cond):
            nonlocal ok
            print(("  PASS " if cond else "  FAIL ") + label)
            ok = ok and cond

        chk("clarify-first counted (1 RULE_FIRED)", rep["rule_fired"].get("clarify-first") == 1)
        chk("escalations == 1", rep["escalations"] == 1)
        chk("zero_hit_rules excludes clarify-first", "clarify-first" not in rep["zero_hit_rules"])
        chk("zero_hit_rules includes security (real roster, never fired)", "security" in rep["zero_hit_rules"])
        chk("delegations_total == 2", rep["delegations_total"] == 2)
        chk("delegations_weak == 1 (pm missing AC)", rep["delegations_weak"] == 1)
        chk("weak rate 0.5", rep["weak_delegation_rate"] == 0.5)
        chk("Explore + pm seen -> not in unused_agents",
            "pm" not in rep["unused_agents"])
        chk("architect unused (real roster, no delegation)", "architect" in rep["unused_agents"])
        chk("tier drift finds s1 only", [x["session"] for x in rep["tier_drift"]] == ["s1"])
        chk("precompact gap == 1 (2 events, 1 file)", rep["precompact"]["gap"] == 1)
        chk("render() produces all 5 sections",
            all(f"## {n}." in render(rep) for n in (1, 2, 3, 4, 5)))

        print("\nRESULT:", "ALL PASS" if ok else "SOME FAILED")
        return 0 if ok else 1


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--json", action="store_true", help="machine-readable output")
    ap.add_argument("--days", type=int, default=90, help="lookback window (default 90)")
    ap.add_argument("--self-test", action="store_true", help="run the internal fixture test")
    args = ap.parse_args(argv)

    if args.self_test:
        return _self_test()

    rep = scan(days=args.days)
    print(json.dumps(rep, ensure_ascii=False) if args.json else render(rep))
    return 0


if __name__ == "__main__":
    sys.exit(main())
