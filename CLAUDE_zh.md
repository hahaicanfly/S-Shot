# {{PROJECT_NAME}} — Agent 操作地圖

> {{PROJECT_TAGLINE}}
> 本檔是**路由中心**（≤100 行）：只放採信順序、決策樹與最高頻硬規則，詳情追引用檔。
> 2026-07-04 由 503→125→本版重寫，舊版在 `CLAUDE.md.bak`，重寫依據見 `docs/harness/DIAGNOSIS.md`。

## 啟用狀態（fork 本模板的新專案先讀這節）

- 任何檔案若仍含 `{{佔位符}}` = **未啟用**：跳過它，不要照做、不要編造內容補洞。
- `agent_docs/TECHNICAL-REFERENCE.md` 填實後（無佔位符）→ 恢復「任務前必讀」地位；未填實 → 跳過。

## Quick Commands

```bash
# {{填入專案建構/測試/lint 指令}} ← fork 後第一批必填（可執行驗證指令是成功率最大槓桿）；環境初始化範本：.claude/templates/init.sh.template
git branch --show-current   # 動手前確認不在 master/main
```

## 正典層級（文件互相矛盾時，依此順序採信）

1. 模型與工具分派 → 以 `.claude/agents/*.md` 的 frontmatter 為準
2. Review 流程與輸出格式 → 以 `.claude/protocols/review-protocol.md` 為準
3. Agent / Skill 名單 → 以 `agent_docs/AI-TEAM-REGISTRY.md` 為準（該檔由 frontmatter 生成，重生成方式見其檔頭）
4. Git / 安全硬規則 → 以 `docs/architecture/invariants.md` 為準

遇到矛盾：按上表採信，並把矛盾記入 `docs/learnings/ERRORS.md`，不要停下來糾結。

## 運作規則（tier pack，每個 session 注入）

你依循的判準——路由、派工、升級、何時停手、什麼算做完——以**對應執行模型等級的 tier pack** 形式送達 — `.claude/tiers/` 下的 `strong.md`、`mid.md` 或 `light.md`。以 pack 為準，它才是正典版本。決策樹（含「範疇不清先釐清」「跨模組走 ExecPlan」「單檔 <20 行直接做」等分支）現在住在 pack 裡，不在本檔重複。

`.claude/rules/*.md` 是同一批規則的全文版，附完整範例。其中只有 `security.md` 自動載入（每個 tier 都有），其餘皆為參考檔——邊界情況需要查判準背後的理由時才讀。

Tier 是**宣告的，不是偵測的**（第一次回應前沒有任何 hook 看得到模型）。由本專案 `.claude/settings.json` `env` 區塊的 `HARNESS_TIER` 決定；模板出廠值 `auto` 等於不宣告，此時改從 `~/.claude/settings.json` 猜測，未知一律退回 `light`（全量 SOP）。宣告與實際模型不符時，第二輪起會被偵測並提示更正。**Tier 每個 session 只決定一次**——中途用 `/model` 換模型不會重新注入，要下一個 session 才生效。細節見 `.claude/tiers/README.md`。

- 派工 prompt 模板：`.claude/templates/delegation-templates.md`
- Harness 檔案怎麼安全地改：`.claude/protocols/harness-maintenance.md`
- 不熟悉 ExecPlan / Plan Mode 是什麼？→ `docs/PLAIN/claude-md-crib-sheet.md` 一頁對照卡

## 硬防線

`pre-tool-use-guard.py`（enforce，已實測）以 exit 2 阻斷：master/main 上 commit、force-push master/main、`reset --hard origin/master|main`、讀 `.env` 等密檔、`curl|sh`。全文見 `docs/architecture/invariants.md`。

NEVER：硬編碼 secrets ／ commit 敏感檔（`.env`、`*.keystore`…）／ 猜 API 簽名 ／ 加未要求的功能抽象 ／ 跳過 lint/test 宣稱完成。

## 交接與 Session 管理

- Sub-agent final response 必含 `[HANDOFF:*]` / `[VERIFY_FAILED:*]` / `[HUMAN_ATTENTION_REQUIRED:*]`（規範：`.claude/protocols/handoff-protocol.md`）
- 階段完成且 context 用量 >50% → `/last-word` 產出 `SESSION-HANDOFF.md` → `/clear` → 新 session 讀檔續接
- 踩坑教訓 append 到 `docs/learnings/ERRORS.md`（格式見 harness-maintenance.md）；重複出現且可機械化者，升級寫進 `invariants.md`

## 文件地圖

| 需要什麼 | 去哪裡 |
|---------|--------|
| 文件總索引 | `docs/INDEX.md` |
| 當前架構（填實後必讀） | `agent_docs/TECHNICAL-REFERENCE.md` |
| 團隊名單、模型分派、skills | `agent_docs/AI-TEAM-REGISTRY.md` |
| Tier pack：harness 如何依模型調整重量 | `.claude/tiers/README.md` |
| 中文人類可讀鏡像 | 自動探索目錄（agents/rules/commands）→ `agent_docs/zh/`；其餘一律同目錄 `*_zh.md` |
| 多代理協作模式 | `agent_docs/multi-agent-guide.md` |
| ExecPlan 10 階段生命週期 | `.claude/protocols/execplan-lifecycle.md` |
| Harness 診斷書／給未來 session 的信 | `docs/harness/` |
| UI 三階段流程 | `.claude/uiux/WORKFLOW.md` |
| 機械驗證工具 | `scripts/`（acceptance-run／execplan-lint／check-doc-refs／retro-status／verify-branch-base／skillopt-scan）|
| Runtime state 格式 | `state/SCHEMA.md` |

## Communication Style

繁體中文回應；代碼註解可英文；commit message 英文、`type(scope)` 格式、一功能一 commit、嚴禁直接 commit master（feat/<slug> 開分支 + PR）。精簡、技術準確、無 emoji（除非用戶要求）。

```
✓ 完成：[具體做了什麼]
→ 下一步：[接下來要做什麼]
⚠ 注意：[需要用戶知道的風險或問題]
```

## Tech Stack ／ Project Relations

{{未填 = 未啟用，跳過本節}}

## Antigravity (agy) 橋接

agy agent：先讀 `GEMINI.md`。`.claude/agents/*.md` 與 `.claude/skills/*/SKILL.md` 規則完整適用於 agy；Python hooks 在 agy 環境不自動執行，須手動遵守等效規則（尤其 invariants 的 INV-GIT-*）。
