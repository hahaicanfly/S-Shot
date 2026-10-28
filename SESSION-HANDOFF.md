# SESSION-HANDOFF — 2026-10-28(第二份,覆寫前一份)

> `/clear` 後讀這份檔案接手;接手完成後可刪除,下次 /last-word 會覆寫。

## 交接 prompt(直接貼上即可接手)

我在做 S-Shot(macOS 選單列截圖 App,Swift 6 + AppKit/SwiftUI + ScreenCaptureKit,SwiftPM)。
路徑 /Users/twinb00589338/AI-Project/S-Shot,分支 `feat/ui-polish`。回覆使用繁體中文。
請先讀 `CLAUDE.md`、`docs/plans/active/F-010-ui-polish.md`(尤其 §4、§7 DEC-3 與「批次 1 設計規格」)、`.claude/uiux/WORKFLOW.md`,然後接手 F-010 批次 1。

### 專案狀態
- 剪貼簿即時同步功能(開窗即複製、編輯同步、V/X/Esc 清除)使用者實機測試 OK,已 commit 為 `e05c59d`,**本機** fast-forward 合併進 master(未 push),本機 master 領先 origin/master 1 個 commit。
- `feat/ui-polish` 從該 master 切出;`verify-branch-base.py` 目前 FAIL,只因 `feat/preview-clipboard` 分支還存在(已合併,可 `git branch -d`);push/開 PR 前要先與使用者確認處理方式。
- F-006–F-009 ExecPlan 仍在 `active/`(`review`);MANUAL-CHECKLIST 49 項未勾;是否歸檔由使用者決定,勿自行搬移。
- remote `git@github.com:hahaicanfly/S-Shot.git`,但 `gh pr list` 曾回報 `Could not resolve to a Repository`,未查證;開 PR 前先問使用者。

### 本 session 做了什麼
1. 審視現有 UI(AnnotationWindow / Overlay / HUD / SettingsWindow / AppDelegate 選單)並提出 A–G 七項優化提案。
2. 使用者要求全做、分階段、開分支;依規則寫 ExecPlan **F-010**,使用者已核准;已登錄 `state/feature-list.json`(in_progress)。
3. 批次 1(B+D+F)Phase 1 線框已經使用者 OK;Phase 2 提出 3 方案,**使用者尚未擇一**。**尚未動任何 UI 程式碼。**

### 待完成(依序)
1. **問使用者批次 1 的方案**:方案 1(精簡,推薦)/方案 2(資訊完整)/方案 3(簡約)。內容見 F-010 §7「批次 1 設計規格」與下方摘要。擇一後把結果記入 §7(DEC-4)與 Progress Log。
2. TDD 實作批次 1(F-010 §4 步驟 5–9):
   - 先在 `Tests/SShotCoreTests/` 寫失敗測試,再實作 SShotCore 新型別:狀態列文字與剪貼簿狀態列舉(含「被取代」判斷)、選單項目模型(標題/圖示名/快捷鍵字串)、延時選項模型。
   - 再做 AppKit 層:標註視窗標題含尺寸 + 畫布外框陰影 + 底部狀態列(剪貼簿狀態 / 適合視窗 / 100% / 縮放比例);HUD 圖示 + 40px 縮圖(僅存檔時)+ 檔名 + 淡入淡出;選單列 SF Symbol + 快捷鍵 + 延時子選單(頂部選秒數,預設 3、不記憶)。
   - `swift build && swift test`(基準 177/177,build 須無警告)→ `scripts/build-app.sh` → 在 `docs/specs/MANUAL-CHECKLIST.md` 新增批次 1 項目 → 交使用者實機確認 → commit(英文 `feat(ui): …`,單一功能一個 commit,含 Co-Authored-By;commit 前 `git branch --show-current`)。
3. 批次 2(A+G)、批次 3(C+E):每批都走 線框 → 評議 → 使用者 OK → 實作,不得跳階段(WORKFLOW.md)。
4. 收尾:fresh-context code-reviewer 審查全 diff;更新 SPEC 與 TECHNICAL-REFERENCE;push/開 PR 要使用者同意。

### 批次 1 設計摘要(方案 1,待使用者確認)
- 標註視窗:標題 `S-Shot 標註 — W × H`;狀態列左:剪貼簿狀態(已複製到剪貼簿 / 已更新(含標註) / 已被其他內容取代,靜態不閃爍,僅「被取代」用警示色);右:`[適合視窗][100%]` + 縮放比例;尺寸不在狀態列重複。
- 使用者未回答的 3 個小問題,採預設:顯示「被取代」狀態;延時秒數不記憶;「只複製」HUD 不放縮圖。
- 「被取代」判斷可用 `SystemClipboard`(`Sources/SShotApp/SCKEngine.swift`)記錄的 `changeCount` 所有權。

### 已知事項
- 更新安裝版:`osascript -e 'quit app id "com.sshot.app"'` → 刪舊 → `ditto build/S-Shot.app /Applications/S-Shot.app` → `open /Applications/S-Shot.app`(自簽憑證,換版不需重新授權螢幕錄製)。
- macOS 14 沒有公開的對角調整游標,把手沿用 crosshair。
- 未追蹤檔 `docs/Gemini_Generated_Image_5mw9mv5mw9mv5mw9.jpeg` 與本次工作無關,勿 commit,處理方式問使用者。
- git email 仍為占位值 `archer@users.noreply.local`。
- `docs/learnings/ERRORS.md` 有前一個 session 的未 commit 修改(2 條 Pending Review),可與下次 docs commit 一併處理。

**目前標記:** [HUMAN_ATTENTION_REQUIRED: batch1-phase2-option-selection]
