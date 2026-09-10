#!/usr/bin/env python3
"""Stop / SubagentStop sentinel: harvest [VERIFY_FAILED:*] markers.

Phase D mode: SENTINEL — always pass, never block.

When the session (or a subagent) ends:
1. Pick the transcript for the event: on Stop that is `transcript_path`
   (the main conversation); on SubagentStop it is `agent_transcript_path`
   (the subagent's own transcript — `transcript_path` still points to the
   PARENT session on SubagentStop, so reading it would judge the main
   conversation's text instead of the subagent's).
2. Grep it for [VERIFY_FAILED:*], [HUMAN_ATTENTION_REQUIRED:*], and
   surrounding context; on SubagentStop additionally check that the
   subagent's final text ends with a handoff marker.
3. Append harvested entries to docs/learnings/ERRORS.md
   `## Pending Review` section, dedup by content hash.
4. Record volatile PR_RETRO reminders in state/retro-reminders.jsonl
   (one entry per session, refreshed in place — deliberately NOT in
   ERRORS.md, so tracked files stay clean across sessions; F-004).
5. Always log to state/hook-events.jsonl.

Why dedup?
- A single failure may surface multiple times across SubagentStop and
  Stop; we want one entry per unique reason+context.
"""
from __future__ import annotations

import fcntl
import hashlib
import json
import re
import sys
import time
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from _lib import (  # noqa: E402
    ERRORS_MD,
    HOOK_EVENTS,
    STATE_DIR,
    append_jsonl,
    ensure_state_dirs,
    log_event,
    now_iso,
    read_stdin_json,
)

HOOK_NAME = "stop-retro-logger"

# Tombstone ledger: every hash ever appended to Pending Review is recorded
# here so that a human deleting the ERRORS.md entry during weekly review
# does not cause the same finding to be re-harvested (it's still present
# in the transcript on the next Stop event).
RETRO_HASHES_LEDGER = STATE_DIR / "retro-hashes.jsonl"
# PR_RETRO reminders (volatile, per-session, refreshed in place) — kept out
# of ERRORS.md so tracked files stay clean across sessions (F-004).
# COUPLING: consumed by scripts/retro-status.py; schema in state/SCHEMA.md.
RETRO_REMINDERS = STATE_DIR / "retro-reminders.jsonl"
VERIFICATIONS_LEDGER = STATE_DIR / "verifications.jsonl"
# COUPLING: state/SCHEMA.md §4 (tool-calls.jsonl written by post-edit-lint.py,
# `session` + `tool` fields) and §4c (verifications.jsonl written above on
# SubagentStop, `session` field) — the unverified-completion sentinel joins
# both by session id. Change either schema and revisit
# detect_unverified_completion().
TOOL_CALLS_LEDGER = STATE_DIR / "tool-calls.jsonl"
RULE_EVENTS_LEDGER = STATE_DIR / "rule-events.jsonl"
METRICS_MONTHLY = STATE_DIR / "metrics-monthly.jsonl"
LAST_ROTATE_FILE = STATE_DIR / ".last-rotate"
HOOK_EVENTS_ROTATE_DAYS = 30
RETRO_HASHES_ROTATE_DAYS = 90
RULE_EVENTS_ROTATE_DAYS = 90

# Telemetry markers (handoff-protocol.md "Inline Auxiliary Markers"):
# emitted by rules at the moment they fire, harvested here so "did
# clarify-first ever fire / how often do we escalate" becomes answerable
# from state/rule-events.jsonl instead of anecdote.
TELEMETRY_RE = re.compile(
    r"\[(RULE_FIRED|RULE_SKIPPED|ESCALATION):\s*([^\]]+)\]"
)

# Fresh-context acceptance agents must end their report with a line
# `VERDICT: PASS|FAIL <evidence-path>` (delegation-templates.md §6). The
# sentinel harvests it into state/verifications.jsonl so acceptance
# outcomes survive the subagent's ephemeral context.
VERDICT_RE = re.compile(r"^\s*VERDICT:\s*(PASS|FAIL)\b\s*(\S+)?", re.MULTILINE)

# UNCONFIRMED is the inline auxiliary marker from handoff-protocol.md
# ("Inline Auxiliary Markers"): unsourced claims are tagged where they
# occur and harvested here so they surface in weekly review instead of
# silently propagating downstream.
MARKER_RE = re.compile(
    r"\[(VERIFY_FAILED|HUMAN_ATTENTION_REQUIRED|UNCONFIRMED):\s*([^\]]+)\]"
)

# Broader marker covering all 3 handoff-protocol.md kinds. Used ONLY by
# detect_missing_marker() to check the last line of a subagent's final
# assistant text block. Deliberately kept separate from MARKER_RE (which
# stays presence-harvest-only for VERIFY_FAILED / HUMAN_ATTENTION_REQUIRED)
# so existing harvest behavior is unchanged. Captures (kind, reason) so
# the semantic layer can validate them.
FULL_MARKER_RE = re.compile(
    r"^\[(HANDOFF|VERIFY_FAILED|HUMAN_ATTENTION_REQUIRED):\s*([^\]]+)\]\s*$"
)

# Sync source: handoff-protocol.md §1 "Target must be one of" table —
# change that table and this set together (noted on both sides).
VALID_HANDOFF_TARGETS = frozenset({
    "architect", "plan-reviewer", "tech-lead", "dev", "code-reviewer",
    "qa-engineer", "security-reviewer", "uiux-agent", "human-approval",
    "human-pr-review", "done", "main", "pending",
})

# Markdown wrapping agents sometimes add around the marker line
# (e.g. **[HANDOFF: main]**). Semantically compliant — strip before match.
_MD_WRAP_CHARS = "*_`~ \t"

PENDING_SECTION_HEADER = "## Pending Review"
PENDING_SECTION_FALLBACK = "_(空)_"


_ALNUM_RE = re.compile(r"[A-Za-z0-9]")


def _is_placeholder(reason: str) -> bool:
    """Skip markers that are doc placeholders, not real emits.

    Three filters (any one matches → drop):
    1. Angle-bracket placeholder like `<reason>` / `<INV-id>` from docs.
    2. Glob/wildcard mentions like `*` (used in our docs as
       `[VERIFY_FAILED:*]` to mean "any reason") — these contain no
       alphanumeric content.
    3. Empty / pure-punctuation reasons that result from malformed
       captures (regex matched but caught nothing meaningful).

    Real emits always carry an INV-id or a short prose explanation,
    i.e. ≥3 alphanumeric characters.
    """
    r = reason.strip()
    if not r:
        return True
    if "<" in r and ">" in r:
        return True
    alnum = _ALNUM_RE.findall(r)
    return len(alnum) < 3



# Quotation exemption (lesson: rule-events.jsonl's first-ever entry was a
# FALSE RULE_FIRED — an acceptance agent QUOTING clarify-first's example
# marker in a code span got harvested as a real hit, same family as the
# CI gates scanning their own doc references). Canon convention writes
# marker examples inside backticks, so code spans/fences are quotations,
# never emits. Unmatched fences are left as-is (conservative: may
# over-harvest, never under-harvest).
_FENCE_RE = re.compile(r"```.*?```", re.DOTALL)
_CODE_SPAN_RE = re.compile(r"`+[^`\n]+`+")


def _strip_quoted_code(text: str) -> str:
    """Remove fenced blocks and inline code spans before marker scans."""
    return _CODE_SPAN_RE.sub(" ", _FENCE_RE.sub(" ", text))


def _is_template_detail(detail: str) -> bool:
    """Second exemption layer for telemetry details of the `name|detail`
    shape: doc examples keep a template tail (`clarify-first|...`), while
    real emits carry a concrete tail (`clarify-first|missing=3, asked`)
    with ≥3 alphanumerics after the last pipe. Pipe-less details pass
    through (lenient — quotation context is the primary filter)."""
    if "|" not in detail:
        return False
    tail = detail.rsplit("|", 1)[1]
    return len(_ALNUM_RE.findall(tail)) < 3


def _scan_text_for_markers(text: str) -> list[tuple[str, str]]:
    """Return list of (kind, reason) from a single text blob.

    Filters out doc placeholders.
    """
    out = []
    for m in MARKER_RE.finditer(text):
        kind = m.group(1)
        reason = m.group(2).strip()
        if _is_placeholder(reason):
            continue
        out.append((kind, reason))
    return out


def _parse_transcript(transcript_path: str) -> dict | None:
    """Read and parse a transcript ONCE; every downstream consumer
    (marker harvest, missing-marker check, git-commit detection) works
    off this shared result instead of re-reading/re-parsing the file
    (_lib.py's <100ms contract; the old code parsed the file 3 times).

    Returns None if the file is missing/unreadable/empty, else a dict:
    - jsonl: bool — whether the file looks like a Claude Code JSONL log
    - lines: raw lines (plain-text fallback harvesting)
    - text_blocks: assistant text-block strings, in transcript order
    - has_tool_use: any assistant tool_use block exists
    - final_block: last assistant content block (non-empty text or
      tool_use) — used to decide whether a final text report exists
    - bash_commands: `command` inputs of assistant Bash tool_use blocks
    """
    p = Path(transcript_path)
    if not p.is_file():
        return None
    try:
        text = p.read_text(encoding="utf-8", errors="ignore")
    except Exception:
        return None
    lines = text.splitlines()
    if not lines:
        return None

    # Detect JSONL: at least 3 of the first 5 non-empty lines parse as JSON.
    sample = [ln.strip() for ln in lines[:5] if ln.strip()]
    json_count = 0
    for ln in sample:
        if ln.startswith("{"):
            try:
                json.loads(ln)
                json_count += 1
            except Exception:
                pass
    is_jsonl = json_count >= max(2, len(sample) - 1)

    parsed: dict = {
        "jsonl": is_jsonl,
        "lines": lines,
        "text_blocks": [],
        "has_tool_use": False,
        "final_block": None,
        "bash_commands": [],
    }
    if not is_jsonl:
        return parsed

    for line in lines:
        line = line.strip()
        if not line.startswith("{"):
            continue
        try:
            obj = json.loads(line)
        except Exception:
            continue
        msg = obj.get("message") or {}
        if msg.get("role") != "assistant":
            continue  # only assistant emits, not user prompts that show syntax
        content = msg.get("content") or []
        if not isinstance(content, list):
            continue
        for blk in content:
            if not isinstance(blk, dict):
                continue
            btype = blk.get("type")
            if btype == "tool_use":
                parsed["has_tool_use"] = True
                parsed["final_block"] = blk
                if blk.get("name") == "Bash":
                    cmd = (blk.get("input") or {}).get("command")
                    if isinstance(cmd, str):
                        parsed["bash_commands"].append(cmd)
            elif btype == "text":
                t = blk.get("text", "")
                if t.strip():
                    parsed["text_blocks"].append(t)
                    parsed["final_block"] = blk
    return parsed


def _harvest_text_blocks(text_blocks: list[str]) -> list[dict]:
    """Harvest markers from assistant text blocks (JSONL transcripts)."""
    findings: list[dict] = []
    for text in text_blocks:
        for kind, reason in _scan_text_for_markers(text):
            # Use the surrounding 200 chars as context excerpt
            idx = text.find(f"[{kind}:")
            start = max(0, idx - 100)
            end = min(len(text), idx + 200)
            excerpt = text[start:end]
            h = hashlib.sha1(
                f"{kind}|{reason}|{excerpt}".encode("utf-8"),
                usedforsecurity=False,
            ).hexdigest()[:10]
            findings.append(
                {
                    "kind": kind,
                    "reason": reason,
                    "context": excerpt,
                    "hash": h,
                }
            )
    return findings


def _harvest_plain_text(lines: list[str]) -> list[dict]:
    """Fallback for non-JSONL transcripts: plain-text scan with filters."""
    findings: list[dict] = []
    for i, line in enumerate(lines):
        for kind, reason in _scan_text_for_markers(line):
            start = max(0, i - 5)
            context = "\n".join(lines[start : i + 1])
            if len(context) > 500:
                context = context[:500] + "..."
            h = hashlib.sha1(
                f"{kind}|{reason}|{context}".encode("utf-8"),
                usedforsecurity=False,
            ).hexdigest()[:10]
            findings.append(
                {"kind": kind, "reason": reason, "context": context, "hash": h}
            )
    return findings


def harvest_markers(parsed: dict | None) -> list[dict]:
    """Return list of {kind, reason, context_excerpt, hash} from a
    _parse_transcript() result."""
    if parsed is None:
        return []
    if parsed["jsonl"]:
        return _harvest_text_blocks(parsed["text_blocks"])
    return _harvest_plain_text(parsed["lines"])


def detect_missing_marker(parsed: dict | None) -> dict | None:
    """Detect a subagent transcript that shows real work (>=1 assistant
    tool_use block) but whose final assistant text does not end with a
    semantically valid [HANDOFF:*] / [VERIFY_FAILED:*] /
    [HUMAN_ATTENTION_REQUIRED:*] marker on its last non-empty line.

    Semantic layer (handoff-protocol.md rules, previously honor-system):
    - markdown wrapping around the line (**[HANDOFF: main]**) is fine;
    - a placeholder reason (`<target>`, copied from docs) is a violation;
    - HANDOFF target must be in VALID_HANDOFF_TARGETS (protocol §1 table,
      e.g. the §Anti-Patterns `code-review` typo is caught here);
    - VERIFY_FAILED / HUMAN_ATTENTION_REQUIRED reason must be ≤80 chars.

    Returns a finding dict {kind, reason, context} (no "hash" — main()
    attaches it from session_id + agent_id) or None if:
    - the transcript doesn't parse, or
    - no assistant tool_use block exists anywhere (trivial Q&A subagent,
      nothing handoff-worthy happened), or
    - the LAST assistant content block is not a text block (agent loop
      ended on a tool call — Workflow StructuredOutput agents, interrupted
      agents — no final textual report exists to hold to the marker rule;
      prefer a false negative over flooding ERRORS.md), or
    - the final text's last line is a semantically valid marker.
    """
    if parsed is None or not parsed["jsonl"]:
        return None
    if not parsed["has_tool_use"]:
        return None  # trivial Q&A subagent, nothing handoff-worthy happened

    final_block = parsed["final_block"]
    if final_block is None or final_block.get("type") != "text":
        # Loop ended on a tool call (structured output / interruption):
        # no final textual report exists, so the marker rule doesn't apply.
        return None

    last_assistant_text = final_block.get("text", "")
    final_lines = [ln for ln in last_assistant_text.splitlines() if ln.strip()]
    last_line = final_lines[-1].strip() if final_lines else ""
    excerpt = last_assistant_text[-300:]

    def _violation(why: str) -> dict:
        return {"kind": "PROTOCOL_VIOLATION", "reason": why, "context": excerpt}

    m = FULL_MARKER_RE.match(last_line.strip(_MD_WRAP_CHARS))
    if not m:
        return _violation(
            "subagent ended without a HANDOFF/VERIFY_FAILED/"
            "HUMAN_ATTENTION_REQUIRED marker"
        )

    kind, reason = m.group(1), m.group(2).strip()
    if _is_placeholder(reason):
        return _violation(
            f"marker reason is a doc placeholder, not a real value: "
            f"[{kind}: {reason}]"
        )
    if kind == "HANDOFF":
        if reason not in VALID_HANDOFF_TARGETS:
            return _violation(f"invalid handoff target '{reason}'")
    elif len(reason) > 80:
        return _violation(
            f"{kind} reason exceeds 80 chars ({len(reason)}) — "
            "protocol requires a short specific reason"
        )
    return None  # marker present and semantically valid


def _ledger_hashes() -> set[str]:
    """Return all hashes ever recorded in the tombstone ledger."""
    if not RETRO_HASHES_LEDGER.is_file():
        return set()
    out: set[str] = set()
    try:
        with RETRO_HASHES_LEDGER.open("r", encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line:
                    continue
                try:
                    obj = json.loads(line)
                except Exception:
                    continue
                h = obj.get("hash")
                if h:
                    out.add(h)
    except Exception:
        pass
    return out


def _ledger_record(hashes: list[str]) -> None:
    """Append hashes to the tombstone ledger. Best-effort; silent on failure."""
    if not hashes:
        return
    iso = now_iso()
    for h in hashes:
        append_jsonl(RETRO_HASHES_LEDGER, {"hash": h, "ts": iso})


def existing_pending_hashes() -> set[str]:
    """Return hashes already written: current ERRORS.md content UNION the
    tombstone ledger. The union means a hash stays "seen" even after a
    human deletes its ERRORS.md entry during weekly review.
    """
    errors_hashes: set[str] = set()
    if ERRORS_MD.is_file():
        try:
            text = ERRORS_MD.read_text(encoding="utf-8")
            errors_hashes = set(re.findall(r"<!--\s*harvest:([0-9a-f]{10})\s*-->", text))
        except Exception:
            pass
    return errors_hashes | _ledger_hashes()


def _fence_safe(text: str) -> str:
    """Neutralize ``` sequences before embedding text inside an ERRORS.md
    code fence — a subagent report ending with a code block would
    otherwise close our fence early and break the markdown structure
    (and is a cheap injection vector into a file agents re-read)."""
    return text.replace("```", "'''")


@contextmanager
def _errors_md_lock():
    """Serialize ERRORS.md read-modify-write across concurrently stopping
    sessions/subagents (the write path is whole-file replace, so two
    unlocked writers lose one writer's findings). Best-effort: on any
    locking failure, proceed unlocked — sentinel never blocks."""
    lf = None
    try:
        ensure_state_dirs()
        lf = (STATE_DIR / ".errors-md.lock").open("a")
        fcntl.flock(lf.fileno(), fcntl.LOCK_EX)
    except Exception:
        lf = None
    try:
        yield
    finally:
        if lf is not None:
            try:
                fcntl.flock(lf.fileno(), fcntl.LOCK_UN)
                lf.close()
            except Exception:
                pass


def append_to_pending(findings: list[dict]) -> int:
    """Append findings to ## Pending Review section. Return count appended."""
    if not findings or not ERRORS_MD.is_file():
        return 0
    with _errors_md_lock():
        return _append_to_pending_locked(findings)


def _append_to_pending_locked(findings: list[dict]) -> int:
    existing = existing_pending_hashes()
    new_findings = [f for f in findings if f["hash"] not in existing]
    if not new_findings:
        return 0

    try:
        text = ERRORS_MD.read_text(encoding="utf-8")
    except Exception:
        return 0

    header_re = re.compile(rf"^{re.escape(PENDING_SECTION_HEADER)}\s*$", re.MULTILINE)
    header_match = header_re.search(text)
    if not header_match:
        return 0  # don't mutate if section missing

    # Build the block to insert
    iso = now_iso()
    parts: list[str] = []
    for f in new_findings:
        parts.append(
            f"<!-- harvest:{f['hash']} -->\n"
            f"- [{iso}] [{f['kind']}] **{_fence_safe(f['reason'])}**\n"
            f"  ```\n  {_fence_safe(f['context'])}\n  ```\n"
        )
    block = "\n".join(parts)

    # Section spans from the header to the next line that begins with "## ".
    section_start = header_match.start()
    next_re = re.compile(r"^## ", re.MULTILINE)
    next_match = next_re.search(text, header_match.end())
    next_section = next_match.start() if next_match else len(text)
    section = text[section_start:next_section]

    if PENDING_SECTION_FALLBACK in section:
        section = section.replace(PENDING_SECTION_FALLBACK, block)
    else:
        section = section.rstrip() + "\n\n" + block + "\n"

    new_text = text[:section_start] + section + text[next_section:]
    try:
        ERRORS_MD.write_text(new_text, encoding="utf-8")
    except Exception:
        return 0
    _ledger_record([f["hash"] for f in new_findings])
    return len(new_findings)


def harvest_telemetry(parsed: dict | None, session_id: str) -> int:
    """Append telemetry-marker events to state/rule-events.jsonl.

    The same transcript is rescanned on every Stop event, so dedup by a
    content hash (kind|detail) recorded inside each line; existing hashes
    are loaded from the ledger before appending. Best-effort.
    """
    if parsed is None or not parsed["jsonl"]:
        return 0
    found: list[tuple[str, str]] = []
    for text in parsed["text_blocks"]:
        for m in TELEMETRY_RE.finditer(_strip_quoted_code(text)):
            kind, detail = m.group(1), m.group(2).strip()
            if _is_placeholder(detail) or _is_template_detail(detail):
                continue
            found.append((kind, detail))
    if not found:
        return 0
    seen: set = set()
    try:
        if RULE_EVENTS_LEDGER.is_file():
            for line in RULE_EVENTS_LEDGER.read_text(encoding="utf-8").splitlines():
                try:
                    seen.add(json.loads(line).get("hash"))
                except Exception:
                    continue
    except Exception:
        pass
    appended = 0
    for kind, detail in found:
        h = hashlib.sha1(
            f"{kind}|{detail}|{session_id}".encode("utf-8"),
            usedforsecurity=False,
        ).hexdigest()[:10]
        if h in seen:
            continue
        seen.add(h)
        append_jsonl(
            RULE_EVENTS_LEDGER,
            {"ts": now_iso(), "session": session_id, "kind": kind,
             "detail": detail[:160], "hash": h},
        )
        appended += 1
    return appended


def _detect_verdict(parsed: dict | None) -> dict | None:
    """Return the LAST `VERDICT: PASS|FAIL <path>` line emitted in the
    subagent's assistant text blocks, or None. Last one wins so a
    corrected re-run inside the same agent supersedes earlier lines."""
    if parsed is None or not parsed["jsonl"]:
        return None
    verdict: dict | None = None
    for text in parsed["text_blocks"]:
        for m in VERDICT_RE.finditer(text):
            verdict = {"verdict": m.group(1), "evidence_path": m.group(2) or ""}
    return verdict


# --- Unverified-completion sentinel (F-005) -------------------------------
#
# judgment-rubrics.md §2 ("actually done" = evidence + fresh-context or real
# run, never the implementer's word) and model-dispatch.md §5 ("verification
# is never self-certified") were prose-only: nothing mechanical noticed a
# main-conversation turn that CLAIMED completion right after editing files
# without any verification trace. This sentinel is that missing signal.
#
# Deliberately narrow — one Pending Review entry per session, max, and only
# when ALL of these hold on a `Stop` (main conversation) event:
#   1. the session actually edited files   (tool-calls.jsonl, session join)
#   2. the session produced no acceptance verdict (verifications.jsonl empty
#      for it) AND the transcript shows no `VERDICT:` / acceptance-run trace
#   3. the FINAL assistant text block claims completion
# Sentinel: every path returns cleanly; a read failure means "no finding".
_COMPLETION_CLAIM_RE = re.compile(
    r"✓\s*(?:Done|完成)"
    r"|\b\d+\s*/\s*\d+\s*(?:tests?|passing|pass|通過)\b"
    r"|\ball\s+tests?\s+(?:pass|passing|green)\b"
    r"|\bacceptance[^\n]{0,40}\bPASS\b",
    re.IGNORECASE,
)
_VERIFICATION_TRACE_RE = re.compile(
    r"\bVERDICT:\s*(?:PASS|FAIL)\b|\bacceptance-run(?:\.py)?\b", re.IGNORECASE
)
_EDIT_TOOLS = {"Write", "Edit", "MultiEdit"}


def _session_had_edits(session_id: str) -> bool:
    """True if tool-calls.jsonl records a Write/Edit/MultiEdit for this
    session. Missing/unreadable ledger -> False (no finding)."""
    if not session_id or not TOOL_CALLS_LEDGER.is_file():
        return False
    try:
        with TOOL_CALLS_LEDGER.open(encoding="utf-8", errors="ignore") as fh:
            for line in fh:
                line = line.strip()
                if not line.startswith("{"):
                    continue
                try:
                    obj = json.loads(line)
                except Exception:
                    continue
                if obj.get("session") == session_id and obj.get("tool") in _EDIT_TOOLS:
                    return True
    except Exception:
        return False
    return False


def _session_has_verdict(session_id: str) -> bool:
    """True if verifications.jsonl already carries any verdict for this
    session (a fresh-context acceptance ran). Missing ledger -> False."""
    if not session_id or not VERIFICATIONS_LEDGER.is_file():
        return False
    try:
        with VERIFICATIONS_LEDGER.open(encoding="utf-8", errors="ignore") as fh:
            for line in fh:
                line = line.strip()
                if not line.startswith("{"):
                    continue
                try:
                    obj = json.loads(line)
                except Exception:
                    continue
                if obj.get("session") == session_id and obj.get("verdict"):
                    return True
    except Exception:
        return False
    return False


def detect_unverified_completion(parsed: dict | None, session_id: str) -> dict | None:
    """Return a VERIFICATION_GAP finding when a main-conversation turn
    claims completion after edits with no verification trace, else None.
    See the module comment above for the full trigger set. Hash keys on the
    session id so at most one such finding lands per session (and stays
    tombstoned after a weekly-review delete)."""
    if parsed is None or not parsed["jsonl"] or not session_id:
        return None
    final_block = parsed.get("final_block")
    if not final_block or final_block.get("type") != "text":
        return None
    final_text = final_block.get("text", "")
    if not _COMPLETION_CLAIM_RE.search(_strip_quoted_code(final_text)):
        return None
    if not _session_had_edits(session_id):
        return None
    if _session_has_verdict(session_id):
        return None
    corpus = "\n".join(parsed.get("lines") or [])
    if _VERIFICATION_TRACE_RE.search(corpus):
        return None
    return {
        "kind": "VERIFICATION_GAP",
        "reason": (
            "main-conversation turn claimed completion after file edits with "
            "no fresh-context verdict and no acceptance-run trace in-session"
        ),
        "context": final_text[-300:],
        "hash": hashlib.sha1(
            f"verification-gap|{session_id}".encode("utf-8"),
            usedforsecurity=False,
        ).hexdigest()[:10],
    }


_URL_RE = re.compile(r"https?://[^\s\)\]\}>\"'`，。；]+")
_CITATION_EXEMPT_HOSTS = ("example.com", "example.org", "example.net",
                          "localhost", "127.0.0.1", "your-domain")


def detect_unfetched_citations(parsed: dict | None) -> dict | None:
    """Flag URLs that a subagent CITES in its final report but that never
    appear anywhere earlier in its transcript (no WebFetch/WebSearch
    input, no tool result, no earlier mention) — i.e. links introduced
    out of thin air. A fetched/observed URL necessarily occurs at least
    once outside the final text block, so "appears only in the final
    report" is the fabrication signal. False negatives are accepted
    (agent mentioned it earlier without fetching); false positives are
    not (research agents cite what search results showed them).
    """
    if parsed is None or not parsed["jsonl"]:
        return None
    final_block = parsed["final_block"]
    if final_block is None or final_block.get("type") != "text":
        return None
    final_text = final_block.get("text", "")
    cited = set()
    for u in _URL_RE.findall(final_text):
        u = u.rstrip(".,;:!?)('\"`")
        if any(h in u for h in _CITATION_EXEMPT_HOSTS):
            continue
        cited.add(u)
    if not cited:
        return None
    corpus = "\n".join(parsed["lines"])
    unverified = []
    for u in cited:
        # Count occurrences across the whole transcript; the final report
        # itself lives in the transcript, so a URL seen nowhere else has
        # exactly the same count as in the final text.
        if corpus.count(u) <= final_text.count(u):
            unverified.append(u)
    if not unverified:
        return None
    listing = "\n".join(sorted(unverified))[:300]
    return {
        "kind": "UNVERIFIED_CITATION",
        "reason": (
            f"{len(unverified)} cited URL(s) never fetched/observed in-session"
        ),
        "context": listing,
    }


_GIT_COMMIT_CMD_RE = re.compile(r"\bgit\s+commit\b")


def _detect_git_commits(parsed: dict | None) -> list[str]:
    """Return snippets of actual `git commit` Bash tool invocations.

    Inspects only Bash tool_use `command` inputs from the parsed
    transcript — NOT raw transcript text. The old raw-text regex counted
    every prose/diff mention of "git commit" (delegation prompts, review
    findings), which minted PR_RETRO reminders for sessions with zero
    real commits (observed live: a 0-commit session credited with 7).
    Used by the PR_RETRO_HOOK to suggest running /pr-retro.
    """
    if parsed is None:
        return []
    commits: list[str] = []
    for cmd in parsed["bash_commands"]:
        m = _GIT_COMMIT_CMD_RE.search(cmd)
        if m:
            commits.append(cmd[m.start() : m.start() + 80].replace("\n", " "))
    return commits


def _append_retro_suggestion(session_id: str, commit_count: int) -> None:
    """Record a /pr-retro reminder in state/retro-reminders.jsonl —
    one entry per session, refreshed in place as the commit count grows.

    F-004 migration: this used to write into ERRORS.md Pending Review,
    which made every session end with a dirty tracked file (the reminder
    carries a fresh timestamp on each Stop event). Volatile machine state
    now lives under state/ (gitignored); ERRORS.md keeps only durable,
    human-reviewed content. PR_RETRO entries no longer touch the
    retro-hashes.jsonl tombstone ledger either — that ledger only serves
    ERRORS.md dedup, and session-id keying makes reminders self-deduping.

    # PR_RETRO_HOOK — extend this function to trigger full pr-retro analysis.
    Currently only writes a lightweight reminder. To enable full automation:
    1. Call /pr-retro skill logic here (or invoke as sub-process).
    2. Pass git diff output as input to the retro analysis.
    3. Write Case B/C/D candidates directly to Pending Review.
    """
    # Reuse the ERRORS.md lock purely as a cross-process mutex for the
    # read-modify-write below (concurrently stopping sessions).
    with _errors_md_lock():
        _append_retro_suggestion_locked(session_id, commit_count)


def _append_retro_suggestion_locked(session_id: str, commit_count: int) -> None:
    ensure_state_dirs()
    entries: list[dict] = []
    if RETRO_REMINDERS.is_file():
        try:
            for line in RETRO_REMINDERS.read_text(encoding="utf-8").splitlines():
                line = line.strip()
                if not line:
                    continue
                try:
                    entries.append(json.loads(line))
                except Exception:
                    continue
        except Exception:
            return

    iso = now_iso()
    key = session_id or "unknown"
    for e in entries:
        if e.get("session") == key:
            # One session = one entry; a grown count refreshes it in place.
            if e.get("commit_count") == commit_count:
                return  # nothing changed — skip the rewrite
            e["commit_count"] = commit_count
            e["ts"] = iso
            break
    else:
        entries.append(
            {"ts": iso, "session": key, "commit_count": commit_count}
        )

    try:
        RETRO_REMINDERS.write_text(
            "".join(json.dumps(e, ensure_ascii=False) + "\n" for e in entries),
            encoding="utf-8",
        )
    except Exception:
        return


def _rollup_dropped(dropped: list[dict]) -> None:
    """Aggregate rotation-dropped hook-event lines into
    state/metrics-monthly.jsonl before they are destroyed — otherwise
    every trend question ("did the FAIL rate drop after rule X?") loses
    its denominator after 30 days. One line per (month, hook, result,
    reason) group; tiny and kept forever."""
    if not dropped:
        return
    try:
        groups: dict = {}
        for obj in dropped:
            ts = obj.get("ts") or ""
            key = (ts[:7], obj.get("hook", ""), obj.get("result", ""),
                   obj.get("reason", ""))
            groups[key] = groups.get(key, 0) + 1
        for (month, hook, result, reason), count in sorted(groups.items()):
            append_jsonl(
                METRICS_MONTHLY,
                {"month": month, "hook": hook, "result": result,
                 "reason": reason, "count": count, "rolled_at": now_iso()},
            )
    except Exception:
        pass


def _rotate_jsonl(path: Path, days: int, rollup: bool = False) -> None:
    """Drop lines whose `ts` is older than `days`. Best-effort; silent on
    any failure (malformed lines are kept rather than dropped, to avoid
    accidental data loss from a parsing edge case). With rollup=True the
    dropped lines are aggregated into metrics-monthly.jsonl first.
    """
    if not path.is_file():
        return
    try:
        cutoff = datetime.now(timezone.utc) - timedelta(days=days)
        kept: list[str] = []
        dropped: list[dict] = []
        with path.open("r", encoding="utf-8") as f:
            for line in f:
                stripped = line.strip()
                if not stripped:
                    continue
                try:
                    obj = json.loads(stripped)
                    ts = obj.get("ts")
                    dt = datetime.strptime(ts, "%Y-%m-%dT%H:%M:%S%z")
                    if dt < cutoff:
                        dropped.append(obj)
                        continue
                except Exception:
                    pass  # keep unparseable lines rather than risk data loss
                kept.append(stripped)
        if rollup:
            _rollup_dropped(dropped)
        path.write_text(("\n".join(kept) + "\n") if kept else "", encoding="utf-8")
    except Exception:
        pass


def rotate_state_if_due() -> None:
    """At most once per day, rotate hook-events.jsonl (30d) and
    retro-hashes.jsonl (90d). Gated by state/.last-rotate mtime.
    Sentinel hook: never raises.
    """
    try:
        if not HOOK_EVENTS.is_file():
            return
        now = datetime.now(timezone.utc)
        if LAST_ROTATE_FILE.is_file():
            last = datetime.fromtimestamp(LAST_ROTATE_FILE.stat().st_mtime, tz=timezone.utc)
            if (now - last).total_seconds() < 86400:
                return
        _rotate_jsonl(HOOK_EVENTS, HOOK_EVENTS_ROTATE_DAYS, rollup=True)
        _rotate_jsonl(RETRO_HASHES_LEDGER, RETRO_HASHES_ROTATE_DAYS)
        _rotate_jsonl(RULE_EVENTS_LEDGER, RULE_EVENTS_ROTATE_DAYS)
        ensure_state_dirs()
        LAST_ROTATE_FILE.write_text(now_iso(), encoding="utf-8")
    except Exception:
        pass


def main() -> int:
    rotate_state_if_due()

    payload = read_stdin_json()
    transcript_path = payload.get("transcript_path", "")
    session_id = payload.get("session_id") or payload.get("sessionId") or ""
    hook_event_name = payload.get("hook_event_name", "")
    agent_id = payload.get("agent_id", "")

    # On SubagentStop, `transcript_path` points to the PARENT session's
    # transcript; the subagent's own output lives in the separate
    # `agent_transcript_path` file. (Field verified against a live
    # SubagentStop payload dump on 2026-07-22 — the official hooks doc does
    # not describe it, so do not "simplify" this back to transcript_path.)
    # If the field is ever absent (older CLI), skip the whole event rather
    # than fall back: reading the wrong transcript produces false
    # PROTOCOL_VIOLATION entries, which is worse than missing one event.
    if hook_event_name == "SubagentStop":
        target_transcript = payload.get("agent_transcript_path", "")
        # Flush race: heavyweight subagents' transcripts are sometimes not
        # on disk yet at the moment SubagentStop fires (observed live: an
        # agent whose file existed seconds later was skipped). Bounded
        # retry before giving up; phantom intermediate stops (whose path
        # never materializes) still fall through to the skip below.
        if target_transcript and not Path(target_transcript).is_file():
            for _ in range(3):
                time.sleep(0.4)
                if Path(target_transcript).is_file():
                    break
        if not target_transcript or not Path(target_transcript).is_file():
            # Two distinct reasons so production logs can tell "payload has
            # no such field" (CLI too old / synthetic test input) apart from
            # "field present but file gone" (flush race?) — if either shows
            # up for real agents, the check is silently skipping and needs
            # attention.
            log_event(
                HOOK_NAME,
                "sentinel",
                reason=(
                    "no-agent-transcript-field"
                    if not target_transcript
                    else "no-agent-transcript-file"
                ),
                session=session_id,
                agent=agent_id,
            )
            return 0
    else:
        target_transcript = transcript_path

    if not target_transcript:
        log_event(HOOK_NAME, "sentinel", reason="no-transcript-path", session=session_id)
        return 0

    parsed = _parse_transcript(target_transcript)
    findings = harvest_markers(parsed)

    # handoff-protocol.md's own Audience line scopes the marker requirement
    # to sub-agents ("All sub-agents must use this protocol's markers at the
    # end of their output") — the main conversation is not expected to end
    # every ordinary turn with one. The Stop event fires after every
    # interactive turn (not just true session end), so checking it here
    # would flag nearly all normal conversation as a violation. Only
    # SubagentStop — which fires once per subagent, when that subagent's
    # own agentic loop finishes — is in scope, and the check runs against
    # the subagent's own transcript (target_transcript above).
    missing_marker = (
        detect_missing_marker(parsed)
        if hook_event_name == "SubagentStop"
        else None
    )
    if missing_marker:
        # Hash includes agent_id: SubagentStop fires once PER SUBAGENT, so
        # each violating subagent is its own finding — keying on session
        # alone would tombstone every violation after the first one.
        missing_marker["hash"] = hashlib.sha1(
            f"missing-marker|{session_id}|{agent_id}".encode("utf-8"),
            usedforsecurity=False,
        ).hexdigest()[:10]
        findings.append(missing_marker)
        log_event(
            HOOK_NAME,
            "sentinel",
            reason="missing-marker-detected",
            session=session_id,
            detail=missing_marker["reason"],
        )

    telemetry_count = harvest_telemetry(parsed, session_id)
    if telemetry_count:
        log_event(
            HOOK_NAME,
            "sentinel",
            reason="telemetry-harvested",
            session=session_id,
            count=telemetry_count,
        )

    # Citation check (SubagentStop only): URLs cited in the final report
    # that never appear earlier in the transcript were never fetched.
    if hook_event_name == "SubagentStop":
        citation = detect_unfetched_citations(parsed)
        if citation:
            citation["hash"] = hashlib.sha1(
                f"unverified-citation|{session_id}|{agent_id}".encode("utf-8"),
                usedforsecurity=False,
            ).hexdigest()[:10]
            findings.append(citation)
            log_event(
                HOOK_NAME,
                "sentinel",
                reason="unverified-citation",
                session=session_id,
                agent=agent_id,
                detail=citation["reason"],
            )

    # Verdict harvest (SubagentStop only): persist fresh-context
    # acceptance outcomes; a FAIL additionally lands in Pending Review.
    verdict = _detect_verdict(parsed) if hook_event_name == "SubagentStop" else None
    if verdict:
        append_jsonl(
            VERIFICATIONS_LEDGER,
            {
                "ts": now_iso(),
                "session": session_id,
                "agent": agent_id,
                "verdict": verdict["verdict"],
                "evidence_path": verdict["evidence_path"],
            },
        )
        log_event(
            HOOK_NAME,
            "sentinel",
            reason="verdict-recorded",
            session=session_id,
            agent=agent_id,
            verdict=verdict["verdict"],
        )
        if verdict["verdict"] == "FAIL":
            findings.append(
                {
                    "kind": "ACCEPTANCE_FAIL",
                    "reason": (
                        "fresh-context verification returned FAIL "
                        f"({verdict['evidence_path'] or 'no evidence path'})"
                    ),
                    "context": (
                        parsed["text_blocks"][-1][-300:]
                        if parsed and parsed["text_blocks"]
                        else ""
                    ),
                    "hash": hashlib.sha1(
                        f"acceptance-fail|{session_id}|{agent_id}".encode("utf-8"),
                        usedforsecurity=False,
                    ).hexdigest()[:10],
                }
            )

    # Unverified-completion sentinel (Stop / main conversation only):
    # a turn that claims completion after edits with no verification trace.
    if hook_event_name == "Stop":
        unverified = detect_unverified_completion(parsed, session_id)
        if unverified:
            findings.append(unverified)
            log_event(
                HOOK_NAME,
                "warn",
                reason="unverified-completion-claim",
                session=session_id,
            )

    appended = append_to_pending(findings)

    # PR_RETRO_HOOK: detect git commits this session → suggest /pr-retro
    commits = _detect_git_commits(parsed)
    if commits:
        _append_retro_suggestion(session_id, len(commits))
        log_event(
            HOOK_NAME,
            "sentinel",
            reason="pr-retro-suggested",
            session=session_id,
            commit_count=len(commits),
        )

    log_event(
        HOOK_NAME,
        "sentinel",
        reason="harvest-done",
        session=session_id,
        found=len(findings),
        appended=appended,
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
