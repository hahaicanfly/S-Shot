# ExecPlan: F-005 — Harness 模板持續演進(六項優先序)

| Field | Value |
|------|-----|
| Status | review |
| Owner Agent | dev (main conversation) |
| Branch | feat/f-005-harness-evolution |
| Created | 2026-09-10 |
| Last Updated | 2026-09-10 |
| Linked PR | branch pushed to `origin/feat/f-005-harness-evolution`; PR not yet opened (`gh` unauthenticated) — see §8 Q4 |

## 1. Goal

按上一輪 harness 盤點的優先序,把六項「演進模板本身」的改動一次做完,可量測成果:
(1) F-004 帳本分叉消除 —— `docs/plans/active/` 無殘留、`execplan-lint` 對 F-004 無 E7;
(2) `check-doc-refs.py --all --strict` 從 9 ERROR 歸零;
(3) `harness-gates.yml` 新增 `doc-refs` 與 `context-budget` 兩個硬 gate 且 CI 全綠;
(4) `stop-retro-logger.py` 新增「完成聲明×驗證」交叉檢查 sentinel,雙情境 smoke test PASS;
(5) `harness-maintenance.md` §5 有分層退場觸發線、`retro-status.py` 可機械讀出該觸發線的計數;
(6) 新 `scripts/skillopt-scan.py`(`--self-test` PASS)產出規則命中率/委派品質/tier drift 週報,
    並接進 `pr-retro` Case C 與 CLAUDE.md Quick Commands;
(7) `skillopt-loop.md` 接線到 skillopt-scan.py、`LETTER-TO-FUTURE-SESSIONS.md` §III 完成項清除;
(8) `docs/harness-eval-2026-09-10.md` 新基線產出,記錄 vs 2026-07-21(90/100)的差異。

Non-Goals / Out of Scope:
- 不動 `.claude/settings.json`(不新增任何 hook wiring)。
- 不動 `pre-tool-use-guard.py` 既有 block 語意(INV-GIT-002/003/004 與 secret 攔截一律不變)。
- 不刪任何 agent / skill / rule 檔;`skillopt-loop.md` 只改檔頭指標段、其餘設計內容保留。
- 不改 `pre-compact-snapshot.py`(session-handoffs 自檢邏輯放進唯讀的 skillopt-scan.py)。
- 不活化模板佔位符(PROJECT_NAME 等雙大括號槽位維持未填 —— 這是模板的本分)。
- harness-eval 新報告若點出 F-005 未涵蓋的新 gap,只登記在 §8,不擴大本次範圍。
- `docs/harness-eval-2026-09-10.md` 的 `_zh` 鏡像列為 follow-up(帶日期評估報告非 canon)。

Clarify-first: 使用者原始請求「按照優先序將六個全做」缺 success metric 與逐項邊界(2/4 missing)
→ 於本 session Plan Mode 探索 + AskUserQuestion 裁定兩項範圍決策(skillopt-loop 保留並接線、
harness-eval 本次一起跑)後,以 §1 可量測成果 (1)–(8) 定案;2026-09-10 使用者核准 Plan Mode 計畫。

Scope Baseline: target user=本模板專案的 harness 維護流程(所有未來 fork 與 session)/
success metric=§5 acceptance block 全項 PASS + fresh-context read-back VERDICT PASS + CI 全綠 /
trigger condition=使用者 2026-09-10 核准 Plan Mode 計畫 /
confirmation source=使用者 2026-09-10 原話「繼續演進模板(harness engineering 本身), 按照優先序
將六個全做」+ AskUserQuestion 選擇「保留並接線(建議)」「本次一起跑(建議)」。

## 2. Context

- `agent_docs/TECHNICAL-REFERENCE.md` 仍未活化,依 CLAUDE.md Activation Status 略過章節錨點。
- 上位來源:`docs/harness/LETTER-TO-FUTURE-SESSIONS.md` §II(衰變模式:Rule accretion /
  Dead-reference buildup / Rubber-stamp acceptance)+ §III(待辦 item 1/2);
  `docs/harness-eval-2026-07-21.md` gap #2/#11/#12/#20/#24;上一輪對話實測發現。
- 受影響模組:
  - F-004 ExecPlan(本次由 active/ 移入 `docs/plans/completed/F-004-retro-triple-fix.md`)、`state/feature-list.json`(新)
  - `docs/plans/completed/F-002-guided-start-mvp.md`、`docs/plans/completed/F-003-tiered-harness.md`、
    `docs/research/2026-07-25-non-technical-accessibility.md`(死引用改寫)
  - `.github/workflows/harness-gates.yml`(+2 job)
  - `.claude/hooks/stop-retro-logger.py`(+ Stop 專屬 sentinel)
  - `.claude/protocols/harness-maintenance.md`(+`_zh`,§5 表新增一列)
  - `scripts/retro-status.py`(+ rule-events/drift 計數)
  - `scripts/skillopt-scan.py`(新)
  - `.claude/skills/pr-retro/SKILL.md`(+`_zh`,Case C 接線)
  - `CLAUDE.md`(+`_zh`,Quick Commands +1 行)
  - `.claude/protocols/skillopt-loop.md`(+`_zh`,檔頭指標段)
  - `docs/harness/LETTER-TO-FUTURE-SESSIONS.md`(+`_zh`,§III 清理)
  - `state/SCHEMA.md`(+`_zh`,hook-events reason 列舉補一項)
  - `docs/harness-eval-2026-09-10.md`(新)、`docs/reviews/2026-09-10-f005.md`(新,read-back 報告)
- 相關前例:F-001(harness 可驗證性批次,建立 acceptance-run + state/acceptance 證據鏈)、
  F-003(分層 harness,建立 tiers/ 與 context-budget)、F-004(retro triple fix,建立
  verify-branch-base + retro-reminders 遷移)。本計畫沿用 F-001 的 acceptance 機制。

## 3. Constraints

- `INV-GIT-002`(禁 commit master)、`INV-GIT-005`(新分支從 master 切出 —— 本分支已驗證:
  fork point `6d4dab7` == origin/master tip,fresh cut)。
- `INV-SEC-003`:新腳本不讀寫 secret 路徑;全程 Python 3 標準庫。
- `INV-ARC-001`(常駐層預算):CLAUDE.md +1 行後 `context-budget.py --tier {strong,mid,light}`
  仍須 PASS;CLAUDE.md 總行數 ≤100。
- `INV-ARC-002`(完成聲明與勾選一致):本檔 done 前 §4 全勾且移至 completed/。
- `harness-maintenance.md` §1 檔案分級:見計畫「檔案分級與驗證義務」表 —— Red-tier 檔案改動前
  確認 git 乾淨還原點或 `cp .bak`,改後 fresh-context read-back;hook 改動加雙情境 smoke test。
- `harness-maintenance.md` §4:hook 若依賴文件字面字串,加 `# COUPLING:` 註解,過
  `check-hook-doc-coupling.py`。
- 鏡像同步義務:所有 `_zh` 鏡像改動與英文原文同 commit,過 `check-mirror-parity.py`(0 ERROR)。
- Fail-safe:`stop-retro-logger.py` 新增路徑一律 exit 0,寫 state/ 失敗不得阻斷 Stop 事件。
- `docs/architecture/domains.md` 變更影響評估:harness 內部改動,無產品模組邊界跨越。

## 4. Step-by-step Plan

### Phase A — P1:收尾與清理
1. [x] A1a. F-004 ExecPlan 由 active/ `git mv` 至 `docs/plans/completed/F-004-retro-triple-fix.md`;Status=done;§4 step 18 勾選
   + 註明「隨 session-wrapup 落地 master(b5d626a 等),無專屬 PR」;§6 補收尾行。
2. [x] A1b. 建立 `state/feature-list.json`(SCHEMA §1,gitignored),登 F-004(done)+ F-005(in_progress)。
3. [x] A1c. `execplan-lint.py docs/plans/completed/F-004-*.md` 無 E7(exit 0);`active/` 僅剩 F-005。
4. [x] A2. 9 個 `check-doc-refs` ERROR 全數以純敘述改寫修掉(harness-eval SKILL 對/completed F-002/F-003/research);
   另 `check-doc-refs.py` 新增「active ExecPlan 的 does-not-exist 降為 WARN」例外(DEC-7);`--all --strict` → 0 ERROR。
5. [x] A3. `harness-eval` skill 執行 → `docs/harness-eval-2026-09-10.md`:**92/100 L4**(vs 2026-07-21 90/100)。
   D5 +4(4 份 completed ExecPlan)、D4 +2(INV-ARC-001/002)、D6 −4(state/ jsonl 在乾淨 checkout 不存在,
   環境假象非退化)。新發現:本 session runtime 未觸發 settings.json hooks(hook 本體實測正常)。見 DEC-8 / §8 Q3。

### Phase B — P2:CI 補兩個硬 gate
6. [x] B1. `harness-gates.yml` 新增 `doc-refs` job(diff-scoped:對變動的 canon `*.md` 逐檔
   `check-doc-refs.py --file <f> --strict`;分支上腳本不存在則 `::notice::` 跳過)。
7. [x] B2. `harness-gates.yml` 新增 `context-budget` job(`--tier strong|mid|light` 迴圈,任一 over 即 fail)。
8. [x] B3. 本機 bash 模擬兩 job:doc-refs 掃 8 個變動 canon md → st=0 PASS;context-budget 三 tier
   全 within budget → cb=0 PASS。YAML 無 tab、縮排與既有 6 個 job 一致(pyyaml 不可得,結構逐行核對)。
   注意:strong tier 現況 248/250 行、13994/14000 字元 —— **僅 6 字元餘裕**,Phase E4 改 CLAUDE.md 須同量精簡。

### Phase C — P3:完成聲明×驗證 交叉檢查 sentinel
9. [x] C1. `stop-retro-logger.py`(Red:git 乾淨為還原點)新增 `detect_unverified_completion(parsed,
   session_id)` + `_session_had_edits` / `_session_has_verdict`;僅 `hook_event_name=="Stop"`;
   五條件全成立才記:`log_event(result="warn", reason="unverified-completion-claim")` + Pending Review
   `kind="VERIFICATION_GAP"`,hash=`sha1("verification-gap|"+session_id)[:10]`(每 session 一筆)。
10. [x] C2. `TOOL_CALLS_LEDGER` 常數加 `# COUPLING: state/SCHEMA.md §4 / §4c`;`check-hook-doc-coupling.py` 0 ERROR。
11. [x] C3. `state/SCHEMA.md`(+`_zh`)§3 加 recognized-`reason` 註記(含新值);`.claude/rules/judgment-rubrics.md`
    §2 + `agent_docs/zh/rules/judgment-rubrics.md` §2 各補一句「已部分機械化」指標;`check-mirror-parity` 0 ERROR。
12. [x] C4. Smoke test(scratchpad,重導所有 ledger 到 tmp,不碰真實 state/ 與 ERRORS.md):
    HIT(1 筆 VERIFICATION_GAP, exit 0, 重跑不重覆)/ NO-HIT(有 verdict → 0 筆)/ NO-HIT(無 edits → 0 筆)/
    REGRESSION(SubagentStop missing-marker 仍抓、Stop 哨兵不誤觸、VERDICT: PASS 仍收割)→ **ALL PASS**。

### Phase D — P4:分層收斂/退場準則
13. [x] D1. `harness-maintenance.md`(Red)+ `harness-maintenance_zh.md` §5 Trim Triggers 表新增
    `.claude/tiers/` pack 一列(觸發線:近 90 天零 `RULE_FIRED`,或 `session-tiers.json` 連續 ≥3 次
    同模型 drift → 提請人審併層/調 budget 模式,走 §6 三閘)。`check-mirror-parity` 0 ERROR。
14. [x] D2. `retro-status.py` 新增 `rule_fired_90d`(依規則名彙總)+ `tier_drift`(total/verified/drifted)
    到 status dict 與文字輸出;`--json` 可讀;py_compile + 實跑 exit 0。

### Phase E — P5:skillopt-scan.py
15. [x] E1. 新建 `scripts/skillopt-scan.py`(+x):讀 `state/` 下 rule-events / delegations / hook-events +
    `session-tiers.json` + 掃 `.claude/rules|agents/*.md`;輸出五區塊(零命中規則 / 未調用 agent
    [informational] / 弱委派率 / tier drift / pre-compact 健康);`--json`、`--days N`、`--self-test`;exit 0。
16. [x] E2. `--self-test`(合成 fixture + `HARNESS_STATE_DIR` 重導)12 項斷言全 PASS;真實 `state/` 實跑 exit 0。
17. [x] E3. `pr-retro/SKILL.md` + `SKILL_zh.md` Case C 加「先跑 skillopt-scan.py」一句;doc-refs 0 ERROR。
18. [x] E4. `CLAUDE.md`(+`_zh`)Quick Commands +1 行 skillopt-scan + Document Map 工具列補 skillopt-scan;
    精簡兩處註解換空間;strong 13987/14000 within budget、CLAUDE.md 95 行、mirror-parity 0 ERROR。

### Phase F — P6:清 LETTER §III
19. [x] F1. `skillopt-loop.md` + `_zh` 檔頭「未接線草稿」段改為「部分接線」,指向 `scripts/skillopt-scan.py`
    為 log→decide 的第一個具體階梯;其餘設計內容不動。
20. [x] F2. `LETTER-TO-FUTURE-SESSIONS.md` + `_zh` §III 移除 item 1(skillopt-loop 已裁定保留並接線)、
    item 2(session-handoffs 首驗已由 skillopt-scan block 5 機械化);Menu-Android 項留存並加註「外部 repo,
    非本模板範圍」。順帶修 §I.2 過時交叉引用(「fix is item 1 in checklist」→ 該 dedup bug 早已修)。
    mirror-parity / doc-refs / hook-coupling 皆 0 ERROR。

### Phase G — 收尾
21. [x] G1. 全量 `§5 acceptance` **11/11 PASS**;`state/acceptance/F-005-harness-evolution.jsonl` 已輸出。
22. [x] G2. fresh-context read-back(general-purpose/sonnet,非實作者)逐項核 evidence →
    **`VERDICT: PASS docs/reviews/2026-09-10-f005.md`**,零 blocking finding;24 非阻斷 WARN 皆 exit 0。
23. [x] G3. `execplan-lint` F-005/F-004 皆 OK;`check-mirror-parity` 0 ERROR;`state/feature-list.json`
    F-005→done(驗收面);順修 F-004 §5 fence 內殘留 `active/` 路徑與 review 檔兩處 `active/` 引用。
24. [ ] G4. 分支已 push 到 `origin/feat/f-005-harness-evolution`(2026-09-10,憑證補上後成功)。
    **待辦**:`gh` 未登入,PR 尚未開。交使用者從
    `https://github.com/hahaicanfly/BaseAIProject/pull/new/feat/f-005-harness-evolution` 開 PR
    (body 草稿見對話 / scratchpad),回填 Linked PR、Status→done、`git mv` 至 `completed/`、feature-list F-005→done。見 §8 Q4。

## 5. Verification Strategy

```acceptance
lint-plan: python3 scripts/execplan-lint.py docs/plans/active/F-005-harness-evolution.md
lint-f004: python3 scripts/execplan-lint.py docs/plans/completed/F-004-retro-triple-fix.md
doc-refs: python3 scripts/check-doc-refs.py --all --strict
budget-strong: python3 scripts/context-budget.py --tier strong
budget-mid: python3 scripts/context-budget.py --tier mid
budget-light: python3 scripts/context-budget.py --tier light
mirror: python3 scripts/check-mirror-parity.py
hook-coupling: python3 scripts/check-hook-doc-coupling.py
retro-status: python3 scripts/retro-status.py
skillopt-self: python3 scripts/skillopt-scan.py --self-test
active-plans-only-f005: sh -c 'ls docs/plans/active/*.md | grep -v F-005 | grep .' expect-fail
```
- Manual(輸出貼 §6):Phase C stop-retro-logger 三情境 smoke;Phase B 兩 CI job 本機模擬;
  `skillopt-scan.py` 對真實 `state/` 實跑一次;`CLAUDE.md` 行數 `grep -c '' CLAUDE.md` ≤100。
- Fresh-context read-back:code-reviewer/sonnet 逐項對 §4,回 `VERDICT: PASS|FAIL docs/reviews/2026-09-10-f005.md`。
- CI:PR 上 harness-gates 全綠(含新增 `doc-refs` / `context-budget`)。

## 6. Progress Log
- [2026-09-10] dev 分支 `feat/f-005-harness-evolution` 自 master(6d4dab7)切出,`verify-branch-base.py` PASS(fresh cut);F-005 ExecPlan 建立。
- [2026-09-10] dev Phase A(A1+A2)完成:F-004 歸檔至 completed/(Status→done、step 18 勾選、§6 補收尾行);`state/feature-list.json` 建立(F-004 done / F-005 in_progress);9 個既有 check-doc-refs ERROR 全數純敘述改寫;`check-doc-refs.py` 加 active-ExecPlan 例外(DEC-7,已 backup + py_compile + 全庫實跑 0 ERROR);`check-mirror-parity` 0 ERROR;`execplan-lint` F-004/F-005 皆 OK。
- [2026-09-10] dev Phase A(A3)完成:harness-eval 重跑 = **92/100 L4**(2026-07-21 為 90);`docs/harness-eval-2026-09-10.md` 產出。順帶黑箱測 guard hook:直呼 exit 2(block .env)/ exit 0(pass ls)正常,但本 session Claude Code runtime 未觸發 settings.json 掛載的 hooks(僅手動 smoke 有寫 state/)。列 §8 Q3。
- [2026-09-10] dev Phase B 完成:`harness-gates.yml` +2 job(`doc-refs` diff-scoped strict / `context-budget` 三 tier)。本機 bash 模擬皆 PASS;結構與既有 job 逐行核對一致。發現 strong tier 僅 6 字元預算餘裕,Phase E4 須留意。
- [2026-09-10] dev Phase C 完成:`stop-retro-logger.py` 新增 unverified-completion sentinel(Stop 專屬,五條件,per-session 一筆,全路徑 exit 0)+ COUPLING 註解;SCHEMA/_zh + judgment-rubrics(en/zh)同步。scratchpad smoke test 4 情境全 PASS(重導 ledger 到 tmp,零污染真實 state/ 與 ERRORS.md);py_compile / check-hook-doc-coupling / check-mirror-parity / execplan-lint 皆綠。
- [2026-09-10] dev Phase D 完成:`harness-maintenance.md`(+_zh)§5 加 `.claude/tiers/` pack 退場觸發列;`retro-status.py` 加 `rule_fired_90d` + `tier_drift` 輸出(實跑 exit 0,--json 正常)。mirror-parity 0 ERROR。
- [2026-09-10] dev Phase E 完成:新建 `scripts/skillopt-scan.py`(五區塊週報,--json/--days/--self-test,exit 0),self-test 12 斷言全 PASS;接進 pr-retro Case C(en/zh)與 CLAUDE.md Quick Commands + Document Map(en/zh)。CLAUDE.md 精簡註解騰空間後 strong tier 13987/14000 within budget、95 行;mirror-parity + doc-refs 皆 0 ERROR。
- [2026-09-10] dev Phase F 完成:`skillopt-loop.md`(+_zh)檔頭改「部分接線」指向 skillopt-scan.py;`LETTER §III`(+_zh)清掉 item 1/2(已解決)、Menu-Android 項加註外部 repo;順修 §I.2 過時交叉引用。六 Phase 全數落地,進 Phase G 收尾。
- [2026-09-10] dev Phase G:G1 acceptance-run 11/11 PASS(`state/acceptance/F-005-harness-evolution.jsonl`);G2 fresh-context read-back(general-purpose/sonnet,非實作者)→ `VERDICT: PASS`、零 blocking(`docs/reviews/2026-09-10-f005.md`);G3 `state/feature-list.json` F-005→done、順修三處移動後殘留的 `active/` 路徑引用。
- [2026-09-10] dev Phase G 卡關(誠實記錄):曾一度把 Status 設 done 並移至 completed/(`db7170e`),但 G4 實際做不到 —— 本環境 `git push` 為 `Permission denied (publickey)`、`gh` 未登入。已回退:檔案移回 `active/`,Status=`review`,G4 標 BLOCKED。Phases A–F 全部實質完成且各自 commit、G1/G2 驗收皆 PASS;僅剩 push + 開 PR 的 logistics 待使用者處理。

## 7. Decision Log
- DEC-1: 六項合併單一 ExecPlan F-005(使用者 2026-09-10 指示「六個全做」)。
- DEC-2: `skillopt-loop.md` 保留並接線,不刪(使用者 AskUserQuestion 裁定「保留並接線(建議)」)。
- DEC-3: harness-eval 納入本次 Phase A 重跑(使用者 AskUserQuestion 裁定「本次一起跑(建議)」)。
- DEC-4: CI `doc-refs` job 採 diff-scoped 而非 `--all --strict`,與既有 secret-scan/placeholder-gate/
  execplan-lint 一致 —— 既有歷史債不阻斷新 PR,新增死引用才擋;全庫既有 9 ERROR 於 A2 先修完歸零。
- DEC-5: session-handoffs 首次驗證(LETTER §III item 2)以 skillopt-scan.py 唯讀自檢實現,
  不改 `pre-compact-snapshot.py`(Red hook,少動為宜)。
- DEC-6: F-004 視為已落地(變更在 master via session-wrapup),本計畫僅補歸檔與帳本一致,
  不回溯開專屬 PR;`origin/feat/f-004-*` 殘留分支由本 PR 描述提醒或週審清理。
- DEC-7: `check-doc-refs.py` 對 citing file 為 `docs/plans/active/*.md` 的 R1/R2「does not exist」
  由 ERROR 降為 WARN —— in-flight ExecPlan 依定義會命名尚未建立的交付物(腳本 / review 報告 /
  帶日期 eval),那是 TODO 目標非死連結;plan 移入 `completed/` 後回復 ERROR 全強度。此舉讓
  Phase B 的 `doc-refs` CI gate 不會對每個 ExecPlan PR 誤報。Yellow-tier 腳本改動,已 backup。
- DEC-8: harness-eval 新分數 92(+2 vs 90)。D6 −4 判定為環境假象(`state/*` gitignore,乾淨
  checkout 無 runtime jsonl)非能力退化 —— 依 2026-07-21 的量法(工作機有 runtime 資料)本 repo
  應為 96 = L5 門檻。報告 Gap #1–#3(fork 活化 / state 可攜性 / runtime 未觸發 hooks)不在 F-005
  範圍,列為後續。

## 8. Open Questions
- Q1(非阻斷,交接週審):`origin/feat/f-004-retro-triple-fix` 與 `origin/chore/session-wrapup`
  殘留遠端分支是否刪除 —— 本計畫不動遠端,列給週審。
- Q2(非阻斷):`docs/harness-eval-2026-09-10.md` 的 `_zh` 鏡像未做,列為 follow-up。
- Q4(交使用者收尾):分支已於 2026-09-10 push 成功至 `origin/feat/f-005-harness-evolution`
  (`bc7db8c..HEAD`,11 commit)。`gh` 未登入故 PR 未開。使用者從
  `https://github.com/hahaicanfly/BaseAIProject/pull/new/feat/f-005-harness-evolution` 開 PR
  (body 草稿見對話),CI 綠後回填本檔 Linked PR、Status→done、`git mv` 至 `completed/`、feature-list F-005→done。
- Q3(交接):harness-eval 2026-09-10 點出三個 F-005 範圍外的 gap —— (1) 模板未 fork 活化
  (PROJECT_NAME 佔位符未填 / INV-TEST/API/BLD 空 / Quick Commands build-test 未填);(2) `state/*` gitignore
  導致「harness 是否真的跑過」在乾淨 checkout 不可證,無 committed 樣本 fixture;(3) 本 session
  Claude Code runtime 未觸發 settings.json hooks(hook 本體正常)。建議另開工作處理,不擴大 F-005。

## 9. Handoff Manifest
- Next agent: dev(main conversation 續行 Phase A)
- Required reading before resuming: 本檔 + `/Users/archerwei/.claude/plans/giggly-bubbling-lantern.md`(Plan Mode 全文)
- Current state marker: [HANDOFF: dev]
