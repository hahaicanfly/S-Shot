# ExecPlan: F-007 — S-Shot 審查建議收斂（F-006 Suggestions）

| Field | Value |
|------|-----|
| Status | review |
| Owner Agent | tech-lead |
| Branch | feat/sshot-mvp（F-006 未 merge，依 INV-GIT-005 不疊新分支，與 F-006 同一 PR） |
| Created | 2026-10-05 |
| Last Updated | 2026-10-05 |
| Linked PR | 待開(F-006/F-007/F-008 同一 PR;origin 為 Harness 範本 repo,PR 目的地待使用者決定) |

## 1. Goal
收斂 `docs/reviews/F-006-code-review.md` 的 Suggestions：標註拖曳不再整張重繪、標註視窗可 Esc 取消、視窗截圖使用視窗所在螢幕的 scale 且尺寸不截斷、錄製快捷鍵時可錄回已註冊的組合、補齊 5 項核心測試缺口。成果：`swift test` 全綠且新增測試涵蓋上述核心行為。
Non-Goals / Out of Scope: 覆蓋層跨螢幕選區（Suggestion 3，僅在 Spec 與手動清單登記為已知限制）；Spec Non-Goals 中的任何新功能；發佈簽章/公證。
Clarify-first: skipped: 項目清單即 code review 報告的 Suggestions，使用者已在對話中選定「從A開始做到 B」
Scope Baseline: target user=S-Shot 使用者 / success metric=§5 acceptance 全 PASS + fresh-context code-reviewer 無 Blocker/Warning / trigger condition=使用者 2026-10-05 指示 / confirmation source=使用者 2026-10-05「從A開始做到 B」（B = 審查 Suggestions 收斂，跨螢幕選區依建議延後）

## 2. Context
`agent_docs/TECHNICAL-REFERENCE.md`（SShotCore / SShotApp 分層）。受影響：`Sources/SShotCore/{Annotation,Coordinator,GeometryAndNaming}.swift`、`Sources/SShotApp/{SCKEngine,AppDelegate,AnnotationWindow,SettingsWindow,HotkeyManager}.swift`、`Tests/SShotCoreTests/*`、`docs/specs/{SPEC-sshot,MANUAL-CHECKLIST}.md`。

## 3. Constraints
- INV-GIT-001/002/005：不 commit master；不疊在未 merge 分支上。
- TDD：核心行為先寫失敗測試；純補測試（characterization）可直接綠燈，commit 訊息註明。
- 維持 Swift 6 language mode 零錯誤。

## 4. Step-by-step Plan
1. [x] 補測試缺口：幾何負座標/空交集、檔名 (3)+ 與跨副檔名、設定損毀回退、存檔寫入失敗
2. [x] CaptureEngine 隨影像回傳 scale；視窗截圖用視窗所在螢幕 scale，像素尺寸無條件進位
3. [x] 標註預覽增量重繪：已提交標註快取成影像，拖曳中只疊畫當前筆劃
4. [x] 標註視窗 Esc = 取消
5. [x] 錄製快捷鍵期間暫停全域註冊
6. [x] Spec / 手動清單登記跨螢幕選區為已知限制，新增本計畫的手動驗證項
7. [x] fresh-context code-reviewer 審查

## 5. Verification Strategy
```acceptance
build: swift build
test: swift test
negative: swift build --product NoSuchProductXYZ expect-fail
```
- Manual: MANUAL-CHECKLIST #17–#21（Esc 取消、5K 拖曳流暢度、混合 scale 多螢幕視窗截圖、錄回同一快捷鍵、存檔失敗保留視窗）。

## 6. Progress Log
- [2026-10-05 17:45] tech-lead 建立 F-007
- [2026-10-05 18:20] tech-lead 步驟 1-6 完成:47 tests 綠燈、Swift 6 零警告;Spec 登記跨螢幕限制,手動清單新增 #17-#21;待 fresh-context 審查
- [2026-10-05 18:45] code-reviewer Pass(0 Blocker/0 Warning/4 Suggestion,docs/reviews/F-007-code-review.md);採納 S2:設定視窗關閉時恢復全域快捷鍵;待人工 MANUAL-CHECKLIST #17-#21 與開 PR

## 7. Decision Log
- DEC-2: CaptureEngine 回傳 CapturedImage(影像 + scale),取代 App 層從滑鼠位置推測 scale。
- DEC-1: 不開新分支，因 F-006 未 merge 且 INV-GIT-005 禁止疊分支；F-006/F-007 合併為同一 PR。

## 8. Open Questions
none

## 9. Handoff Manifest
- Next agent: human(手動清單 #17-#21 → 設定 remote → PR,與 F-006 同一 PR)
- Required reading before resuming: 本檔, docs/reviews/F-006-code-review.md
- Current state marker: [HANDOFF: human-pr-review]
