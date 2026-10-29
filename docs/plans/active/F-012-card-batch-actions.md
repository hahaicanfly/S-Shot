# ExecPlan: F-012 — 預覽卡片批次操作與卡片資訊(F-011 方向 3)

| Field | Value |
|------|-----|
| Status | review |
| Owner Agent | tech-lead |
| Branch | feat/card-batch-actions(核准後從 master 579e1c9 切出) |
| Created | 2026-10-28 |
| Last Updated | 2026-10-29 |
| Linked PR | 無(DEC-6:本機合併) |

## 1. Goal
在 F-011 的預覽卡片上補上 F-011 Phase 2「方向 3」:展開的卡片列表頂端提供「全部儲存」「全部捨棄」,展開時每張卡片顯示截圖時間與尺寸,讓連續截很多張時能一次收尾。

可量測成果:
- 展開列表(≥2 張)頂端有「全部儲存 (N)」「全部捨棄」;N 為不在編輯中的張數。
- 全部儲存:一次存下所有非編輯中的卡片並移除,HUD 顯示張數並可在 Finder 中一次選取;任一失敗即停止,已存的移除、其餘保留並提示。
- 全部捨棄:第一次按下變成「確定捨棄 N 張?」,3 秒內再按一次才執行;逾時或收合即恢復。
- 展開時每張卡片底部顯示「HH:mm:ss · W × H」(輸出像素)。
- §5 acceptance 全 PASS;新增純邏輯有單元測試且在 SShotCore;MANUAL-CHECKLIST 新增項目經使用者實機確認;fresh-context code-reviewer 無 Blocker。

Non-Goals / Out of Scope:
- 收合狀態或單張卡片的批次操作(只有展開列表才有)
- 捨棄後的復原功能(採就地二次確認,DEC-1)
- 處理編輯中的卡片(批次一律略過,DEC-2)
- 結束 App 時的「全部儲存後結束」(F-011 已有,行為不變)
- 卡片排序、篩選、多選

Clarify-first: 方向 3 的範圍已於 F-011 Phase 2 定義;剩餘 3 個行為分岔已於主對話以 AskUserQuestion 確認(DEC-1~3)。
Scope Baseline: target user=S-Shot 使用者(連續截圖者)/ success metric=見 §1 可量測成果 / trigger condition=卡片堆疊展開(滑鼠停留、≥2 張)/ confirmation source=使用者 2026-10-28 原話「測試有成功,但希望繼續做方向3 的功能」。

## 2. Context
- F-011(已合併 master):`CaptureQueue`、`CardStackLayout`(SShotCore `CaptureCards.swift`)、`CardStackController` / `CardView`(SShotApp `CardStack.swift`)、`AppDelegate` 的 `saveCard` / `discardCard` / `saveAll`(結束時用)。
- F-011 Phase 2 方向 3 原文:「展開列表最上方加一條『全部儲存』『全部捨棄』,每張卡片也顯示截圖時間和尺寸;『全部捨棄』需要再加一層確認」。
- 單張 Save 一律存檔(F-011 DEC-5),批次沿用同一個 `CaptureCoordinator.save`。

### Phase 1 線框(展開狀態;核准本計畫即視為線框 OK)
```
┌───────────────────────────────┐
│ [全部儲存 (3)]   [全部捨棄]     │ ← 標題列:固定在列表頂端,列表捲動時不動
├───────────────────────────────┤
│ ┌───────────────────────────┐ │
│ │       (較舊卡片縮圖)        │ │
│ │ 14:31:05 · 1440 × 900     │ │ ← 卡片資訊列(只在展開時)
│ └───────────────────────────┘ │
│ ┌───────────────────────────┐ │
│ │  ✎ 編輯中                  │ │ ← 編輯中:不計入 N,批次略過
│ │ 14:31:40 · 2880 × 1800    │ │
│ └───────────────────────────┘ │
│ ┌───────────────────────────┐ │
│ │       (最新卡片縮圖)        │ │ ← 最新仍在原位(最下方)
│ │ 14:32:12 · 800 × 600      │ │
│ └───────────────────────────┘ │
└───────────────────────────────┘
全部捨棄按一下 → [確定捨棄 2 張?](警示色,3 秒內再按才執行)
全部卡片都在編輯中 → 兩個按鈕停用
```

## 3. Constraints
- INV-GIT-001/002:commit 前 `git branch --show-current`,不得在 master 上 commit。
- TDD:可測邏輯(批次目標、按鈕文字、確認逾時、結果訊息、卡片資訊文字、含標題列的版面)放 SShotCore 並先寫失敗測試。
- 不改變 F-011 既有行為(單張 Edit/Save/✕、收合堆疊、結束確認);`swift build` 無警告、`swift test` 全綠(基準 234)。
- 面板維持不搶焦點;二次確認不用對話框(DEC-1)。

## 4. Step-by-step Plan
1. [x] 使用者核准本 ExecPlan(含 Phase 1 線框)→ 切出 `feat/card-batch-actions`;baseline 234/234;feature-list 新增 F-012
2. [x] TDD:`PendingCapture.capturedAt`(可注入時鐘)、卡片資訊文字;`CaptureQueue.batchIDs`(非編輯中,新到舊);批次按鈕文字與二次確認狀態(含 3 秒逾時);批次存檔結果訊息;`CardStackLayout.expanded` 加入標題列高度與資訊列
3. [x] App:展開時的標題列(固定不捲動)、全部儲存 / 全部捨棄(二次確認)、卡片資訊列;AppDelegate 批次存檔(遇錯停止、HUD 張數與 Finder 選取)/ 批次捨棄
4. [x] build/test/打包;MANUAL-CHECKLIST 新增項目 → 使用者實機確認 → commit
5. [x] fresh-context code-reviewer 審查,處理 Blocker/Warning
6. [x] 更新 SPEC(新增 FR-40)與 TECHNICAL-REFERENCE;合併方式由使用者決定 → 使用者指示本機 fast-forward 合併回 master(DEC-6)

## 5. Verification Strategy
```acceptance
build: swift build
test: swift test
branch: python3 scripts/execplan-lint.py docs/plans/active/F-012-card-batch-actions.md
```
- Manual:展開後全部儲存(含一張編輯中被略過)、全部捨棄的二次確認與逾時恢復、存檔失敗時部分完成、卡片資訊文字、多張捲動時標題列固定、淺色/深色模式。

## 6. Progress Log
- [2026-10-28] tech-lead 依使用者要求起草(draft,待核准);3 個行為分岔已由使用者回答
- [2026-10-29] 使用者核准(「OK」);從 master 579e1c9 切出 feat/card-batch-actions,baseline 234/234
- [2026-10-29] SShotCore TDD:新增 CardBatchTests 15 項(先紅後綠);F-011 兩個 expanded 版面測試依新版面(資訊列 18pt、標題列 28pt)更新期望值 → 249/249
- [2026-10-29] App:BatchHeaderView、CardView 資訊列、AppDelegate saveAllCards/discardAllCards、addRecent 共用;build 0 warning;打包完成;MANUAL-CHECKLIST #96–102 待實機確認
- [2026-10-29] 使用者實機確認 #96–102 全部通過(「全部測試 OK」);commit 52bb74b
- [2026-10-29] fresh-context code-reviewer(sonnet):PASS,Blocker 0 / Warning 0 / Suggestion 4。採納 S1(`CardStackFrames.listHeight` 改為儲存值,修正浮點誤差造成「放得下卻判定要捲動」;新增回歸測試,已確認在舊程式上失敗)與 S2(確認期間批次張數改變即解除確認)→ 250/250;S3(大量存檔在主執行緒)、S4(暗化遮罩蓋住資訊列、DateFormatter 快取)暫不處理
- [2026-10-29] SPEC v1.4 新增 FR-40;TECHNICAL-REFERENCE 同步;合併方式待使用者決定
- [2026-10-29] 使用者指示「合併回 master」:本機 fast-forward 合併,未 push、未刪分支

## 7. Decision Log
- DEC-1 (2026-10-28): 全部捨棄採就地二次確認——第一次按下變成「確定捨棄 N 張?」(警示色),3 秒內再按才執行;逾時、滑鼠離開收合都恢復原狀。不跳對話框、不提供復原。
- DEC-2 (2026-10-28): 全部儲存 / 全部捨棄都略過編輯中的卡片(與單張 Save/✕ 停用規則一致);全部卡片都在編輯中時兩鈕停用。
- DEC-3 (2026-10-28): 卡片資訊「HH:mm:ss · W × H」(輸出像素)只在展開時每張顯示;收合與單張時不顯示。
- DEC-4 (2026-10-29): 二次確認等待期間若有新截圖加入,確認狀態立即重置,避免捨棄使用者還沒看到的卡片。
- DEC-5 (2026-10-29): 依審查 S2,確認期間批次張數有任何變化(標註視窗開啟或關閉)也解除確認,第二下只會捨棄按第一下時看到的張數。
- DEC-6 (2026-10-29): 使用者指示合併回 master;本機 fast-forward,不開 PR、不 push、不刪除已合併分支(使用者未指示)。審查修正(S1、S2)未經使用者實機重測即合併。

## 8. Open Questions
- 無。

## 9. Handoff Manifest
- Next agent: tech-lead
- Required reading before resuming: `CLAUDE.md`、本檔、`docs/plans/active/F-011-capture-cards.md`、`.claude/uiux/WORKFLOW.md`、`agent_docs/TECHNICAL-REFERENCE.md`
- Current state marker: [HUMAN_ATTENTION_REQUIRED: post-merge-recheck](#99/#100 實機重測;push / 刪除已合併分支 / 歸檔待使用者決定)
