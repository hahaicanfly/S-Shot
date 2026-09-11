# BaseAIProject — AI 基礎架構與 Harness 工作流指南

本專案採用 **Harness Engineering** 體系，是一個專為多 AI 協作（Swarm / Pipeline）設計的自動化與半自動化軟體開發基礎架構。

---

## 🎯 核心使命與設計哲學

- **Plan-First（計劃優先）**：在動手修改代碼前，AI 必須寫出結構化的**執行計劃 (ExecPlan)**，在取得人類許可後才可動工。
- **Invariants（機械化約束）**：系統中所有硬性規則（如 git 限制、安全規範）都被定義為可機械化驗證（Grep/Lint）的 Invariants，防止 AI 出錯。
- **Handoff（結構化交接）**：AI 之間的任務傳遞或跨對話 Session 接手，完全依賴統一的 Handoff 標記，實現 context 無縫重建。

---

## 📂 專案核心目錄結構

```
BaseAIProject/
├── CLAUDE.md              # 專案地圖，包含 invariant 摘要與 AI 虛擬團隊配置
├── GEMINI.md              # Antigravity (Gemini) 環境下的專案操作憲法
├── AI_INFRASTRUCTURE_GUIDE.md # 本指南
├── agent_docs/            # AI 專用文檔（技術參考、Swarm 指南）
│   ├── TECHNICAL-REFERENCE.md  # 專案當前技術架構與 API 規範（必讀）
│   └── multi-agent-guide.md    # 多代理協作指南
├── docs/
│   ├── architecture/      # 架構與依賴關係定義
│   │   └── invariants.md  # 機械化可驗證硬規則 (INV-*)
│   └── plans/             # 執行計畫歸檔
│       ├── active/        # 進行中的 ExecPlan
│       └── completed/     # 已完成的 ExecPlan
└── .claude/               # AI 協作引擎設定與腳本
    ├── agents/            # 14 位虛擬團隊成員的 MD 指引
    ├── protocols/         # 開發流程生命週期與交接協議
    ├── rules/             # AI 必須隨時遵守的 5 大規則
    └── skills/            # 15 個多代理開發 Skill 流程
```

---

## 👥 虛擬團隊成員 (Virtual Team)

專案預置了 **14 個 AI 角色**，每個角色有其專屬的系統指引（位於 `.claude/agents/`），常用角色包括：

| 角色 | 負責階段 | 主要職責 |
| :--- | :--- | :--- |
| **`pm`** | 需求分析 | 理解用戶需求，建立 ExecPlan 的 Goal 與 Context |
| **`architect`** | 架構設計 | 補完設計細節、實作步驟、引用 invariants 與驗證策略 |
| **`plan-reviewer`** | 計劃審核 | 審查 ExecPlan 之完整性與邏輯，作為進入實作前的 Gate 1 |
| **`tech-lead` / `dev`** | 實作開發 | 執行開發步驟，每步 commit 並填寫 Progress Log |
| **`code-reviewer`** | 自動化審查 | 跑 lint/test、驗證是否違反 invariants，作為 PR 前的 Gate 2 |
| **`qa-engineer`** | 測試與品質 | 撰寫單測、整測、分析並修復 Bug |

---

## ⚙️ 工作流程：10 階段 ExecPlan 生命週期

任何跨模組、API 變動或新功能開發，都必須遵循下圖所示的 **ExecPlan 生命週期**：

```mermaid
flowchart TD
    A[Phase 1: PROPOSED] -->|PM 規劃 Goal| B[Phase 2: PLANNED]
    B -->|Architect 設計步驟| C[Phase 3: APPROVED]
    C -->|Plan-Reviewer 審查 & 人類核可| D[Phase 4: IN_PROGRESS - Branch]
    D -->|Dev 實作與 Commit| E[Phase 5: IN_PROGRESS - Dev]
    E -->|完成步驟| F[Phase 6: VERIFYING]
    F -->|Code-Reviewer 驗證 Pass| G[Phase 7: REVIEWING - PR]
    G -->|人類 PR 核可| H[Phase 8: DONE - Merge & 歸檔]
    E -->|驗證失敗| I[Phase 9: BLOCKED / VERIFY_FAILED]
    I -->|修正後| E
    B -->|審查駁回| J[Phase 10: REJECTED]
```

1. **PROPOSED (PM)**：建立 `docs/plans/active/F-NNN-<slug>.md` 填入目標。
2. **PLANNED (Architect)**：填入實作步驟與驗證命令，指明要遵守的 invariants。
3. **APPROVED (Plan-Reviewer & 人類)**：機器審完、人類點頭同意。
4. **IN_PROGRESS - Branch**：切出 `feat/<slug>` 分支，在 `state/feature-list.json` 將狀態改為 `in_progress`。
5. **IN_PROGRESS - Dev**：開發者逐步實作並 commit，每步記錄 Progress Log。
6. **VERIFYING (Code-Reviewer)**：在 branch 跑測試與 Invariants 檢驗。
7. **REVIEWING (PR)**：開 PR，等待人類審查。
8. **DONE**：合併 PR，ExecPlan 移動至 `completed/`，狀態更新為 done。

---

## 🛡️ 機械化驗證約束 (Invariants)

當前系統已整合或計畫了多項硬性 Invariants，可透過 hook 或 Code-Reviewer 進行機械化檢查：
- **`INV-GIT-002`**：禁止直接 `git commit` 到 `master`/`main`。
- **`INV-GIT-003`**：禁止對 `master`/`main` 分支進行 `git push --force`。
- **`INV-SEC-001`**：原始碼中禁止硬編碼 API keys / tokens。
- **`INV-SEC-003`**：禁止將 `.env`、`*.pem`、`*secret*` 等敏感檔 git add 暫存。

---

## 🔀 交接協議標記 (Handoff Markers)

所有 AI Subagent 執行任務完畢後，**最後一行輸出必須是交接標記**，不允許任何多餘的廢話。

1. **`[HANDOFF: <next-agent-or-state>]`**：正常移交。例如 `[HANDOFF: code-reviewer]`。
2. **`[VERIFY_FAILED: <reason>]`**：驗證失敗，需要停止並在當前階段修復。
3. **`[HUMAN_ATTENTION_REQUIRED: <reason>]`**：遇到無法自主決定的狀況（如 Secret 外洩、不可解的 Invariant 衝突），需人類即時仲裁。

---

## 🚀 如何在專案中使用

### 1. 執行簡單任務（< 20行改動、明確定點 Bug 修復）
您可以直接下指令讓 AI 讀取檔案後進行修改。

### 2. 開發新功能或進行重構
這是 Harness 體系的精華所在。您可以呼叫對應的 Skill：
- **觸發開發 pipeline**：
  在對話中打入 `/feature-pipeline`（在 Antigravity 中為載入 `harness-workflow` 與執行 `.claude/skills/feature-pipeline/SKILL.md`）。
- **步驟步驟**：
  1. AI 會先自動啟動 **PM** 與 **Architect** 角色，在 `docs/plans/active/` 建立執行計畫 ExecPlan。
  2. 計劃生成後，**請您審核計畫內容**並給予核可。
  3. 核可後，AI 會自動為您開出分支、撰寫代碼、自動跑測試並以 Handoff 機制推進。
  4. 最終生成 PR 後等待您的最終 Merge。
