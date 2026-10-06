# ExecPlan: F-006 — S-Shot macOS 截圖 App MVP

| Field | Value |
|------|-----|
| Status | review |
| Owner Agent | architect |
| Branch | feat/sshot-mvp |
| Created | 2026-10-05 |
| Last Updated | 2026-10-05 |
| Linked PR | 待開(F-006/F-007/F-008 同一 PR;origin 為 Harness 範本 repo,PR 目的地待使用者決定) |

## 1. Goal
交付可運作的 macOS 14+ 選單列截圖 App(區域/全螢幕/視窗 + 畫筆/箭頭/矩形標註 + 剪貼簿與存檔),規格見 `docs/specs/SPEC-sshot.md`,核心邏輯以 TDD 開發。
Non-Goals / Out of Scope: 錄影/GIF、文字與馬賽克標註、OCR、雲端分享、延時/捲動截圖、開機自動啟動。
Clarify-first: 3/4 fields missing → asked & confirmed 2026-10-05
Scope Baseline: target user=Mac 一般使用者 / success metric=`swift test` 全綠且核心覆蓋率≥80%,手動清單通過 / trigger condition=選單列 + 全域快捷鍵 / confirmation source=使用者訪談 2026-10-05(區域+全螢幕+視窗、基本標註、macOS14+ ScreenCaptureKit、完成時複製+存檔)

## 2. Context
全新產品,專案原為 Harness 範本。技術棧填入 `agent_docs/TECHNICAL-REFERENCE.md`(步驟 1)。環境:Swift 6.4,僅 Command Line Tools,以 SwiftPM 建置,App 打包為 .app 用腳本組裝。

## 3. Constraints
- INV-GIT-001/002/005:在 feat/sshot-mvp 上作業,不直接 commit master。
- 不 hardcode 機密;不接網路 (NFR-3)。
- 嚴格 TDD:每個模組先寫失敗測試(紅)→ 實作(綠)→ 重構,commit 反映順序。
- UI/系統層保持薄,邏輯放 SShotCore。

## 4. Step-by-step Plan
1. [x] 填寫 TECHNICAL-REFERENCE、CLAUDE.md Quick Commands/Tech Stack、feature-list.json
2. [x] SwiftPM 骨架(SShotCore、SShotApp、SShotCoreTests)
3. [x] TDD: 幾何(選取矩形正規化/最小尺寸/點轉像素)
4. [x] TDD: 檔名產生與衝突處理
5. [x] TDD: 設定儲存(格式/資料夾/快捷鍵)與衝突偵測
6. [x] TDD: 標註模型與撤銷/重做
7. [x] TDD: 影像編碼與標註合成(PNG/JPG、像素尺寸)
8. [x] TDD: 存檔服務與 CaptureCoordinator(Fake 引擎/剪貼簿/檔案系統)
9. [x] 系統層:ScreenCaptureKit 引擎、選取覆蓋層、視窗選取、全域快捷鍵、選單列、權限引導
10. [x] 標註視窗 UI、設定視窗 UI
11. [x] build-app.sh 打包 .app、手動驗證清單 `docs/specs/MANUAL-CHECKLIST.md`
12. [x] 覆蓋率檢查、文件更新、[HANDOFF: code-reviewer]

## 5. Verification Strategy
```acceptance
build: swift build
test: swift test
negative: swift build --product NoSuchProductXYZ expect-fail
```
- Manual: 見 MANUAL-CHECKLIST.md(授權、三種截圖、標註、完成後剪貼簿與檔案、取消不存檔、快捷鍵修改)。

## 6. Progress Log
- [2026-10-05 14:30] architect 建立 Spec 與 ExecPlan,等待人工核准
- [2026-10-05 15:52] tech-lead 使用者核准(Xcode 27 就緒);完成步驟 1-4,8 tests 綠燈
- [2026-10-05 16:25] tech-lead 步驟 5-12 完成:32 tests 綠燈、核心覆蓋率 91.4%、.app 可啟動;待人工執行 MANUAL-CHECKLIST 與 code review
- [2026-10-05 17:10] code-reviewer 結論 Conditional Pass(0 Blocker/4 Warning,報告 docs/reviews/F-006-code-review.md);4 項 Warning 已修:完成失敗保留視窗、快捷鍵註冊失敗提示、剪貼簿錯誤回報、線寬依 backingScale 換算;SShotApp 升為 Swift 6 mode;36 tests 綠燈;待人工 MANUAL-CHECKLIST
- [2026-10-05 17:40] human 冒煙測試通過(使用者回報「冒煙測試功能都成功了」);16 項完整清單未逐項回報。狀態改 review,Phase 7 開 PR 受阻於無 remote,Phase 8 歸檔待 merge

## 7. Decision Log
- DEC-1: 選 SwiftPM 而非 Xcode 專案,因環境無完整 Xcode。
- DEC-2: 系統能力以協定抽象 + Fake,使流程可自動測試。
- DEC-3: 線寬單位維持 pt(Spec FR-8),renderer 乘以擷取當下 backingScaleFactor;CaptureEngine 改為 Sendable、UI 控制器標 @MainActor,SShotApp 回到 Swift 6 mode(取代先前暫用 Swift 5 mode)。

## 8. Open Questions
none

## 9. Handoff Manifest
- Next agent: human(設定 git remote → 開 PR → merge 後執行 lifecycle Phase 8 歸檔)
- Required reading before resuming: docs/specs/SPEC-sshot.md, 本檔, docs/reviews/F-006-code-review.md
- Follow-up: F-007(審查 Suggestions 收斂)
- Current state marker: [HANDOFF: human-pr-review]
