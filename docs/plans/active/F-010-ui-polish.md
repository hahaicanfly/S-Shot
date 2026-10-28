# ExecPlan: F-010 — UI/UX 全面優化(標註視窗、Overlay、HUD、設定、選單列、視覺統一)

| Field | Value |
|------|-----|
| Status | in_progress |
| Owner Agent | tech-lead |
| Branch | feat/ui-polish(從本機 master e05c59d 切出;見 DEC-1) |
| Created | 2026-10-28 |
| Last Updated | 2026-10-28 |
| Linked PR | 待開 |

## 1. Goal
依 2026-10-28 的 UI 審視提案(A–G 共 7 項)優化 S-Shot 的介面與操作體驗,分 3 批交付;每批都經「線框 → 評議 → 實作」三階段,使用者 OK 才進下一階段。

可量測成果:每批 §5 acceptance 全 PASS;新增的純邏輯(狀態列文字、Overlay 提示/把手命中、色碼轉換、選單項目模型)有單元測試且放在 SShotCore;MANUAL-CHECKLIST 為每批新增項目並由使用者實機確認。

Non-Goals / Out of Scope:
- 新增截圖或標註功能(僅調整既有功能的呈現與操作)
- 螢幕錄影(⌥⇧5 仍保留)
- 多語系切換機制(沿用現有繁中字串與 `ToolbarLanguage`)
- 變更 Settings 儲存格式或既有欄位語意(只可新增欄位,且有預設值)
- 標註邏輯、DrawingSession 手勢規則與剪貼簿行為(F-009 與 preview-clipboard 已定案)

Clarify-first: all 4 fields present in original request(使用者 2026-10-28:「開分支開發, 全部都做, 分階段執行」,範圍為同日提案 A–G;AskUserQuestion 確認每批走三階段、分支先本機合併剪貼簿功能)
Scope Baseline: target user=S-Shot 使用者 / success metric=3 批 acceptance 全 PASS + 使用者實機確認新增 MANUAL 項 + fresh-context code-reviewer 無 Blocker/Warning / trigger condition=使用者 2026-10-28 指示 / confirmation source=使用者原話「請你檢視目前的 UI 介面, 提出優化的提案(包含UIUX, 主體視覺, 操作體驗)」與「開分支開發, 全部都做, 分階段執行」。

## 2. Context
- 對應現況:`Sources/SShotApp/AnnotationWindow.swift`(工具列 12 個控制項單列、舊式 NSColorWell)、`Overlay.swift`(30% 暗化、無把手與提示)、`HUD.swift`(純文字)、`SettingsWindow.swift`(單頁 Form)、`AppDelegate.swift`(選單無圖示/快捷鍵提示)。
- 工具列項目、順序、tooltip 來自 SShotCore 的 `AnnotatorToolbar`(FR-31);選取狀態機在 `SelectionStateMachine`;兩者沿用,新邏輯同樣放 SShotCore。
- 規格:`docs/specs/SPEC-sshot.md`;手動清單:`docs/specs/MANUAL-CHECKLIST.md`。
- 前置:剪貼簿即時同步功能(commit e05c59d)已於本機合併進 master;標註視窗的「已複製」狀態列依賴它。

### 範圍(提案編號對應 2026-10-28 提案)
| 批次 | 項目 |
|---|---|
| 1 | B 預覽視窗狀態與畫布質感;D HUD 回饋;F 選單列整理 |
| 2 | A 標註工具列重整(分組、情境選項列、完成鈕帶文字);G 主體視覺統一(主色、圓角、間距) |
| 3 | C Overlay 強化(可調整把手、提示條、色碼);E 設定頁分頁 |

## 3. Constraints
- INV-GIT-001/002:每次 commit 前 `git branch --show-current`,不得在 master 上 commit。
- INV-GIT-005:新分支應從 master 切出;本分支疊在已本機合併的 e05c59d 上,`verify-branch-base.py` 會因 `feat/preview-clipboard` 仍存在而 FAIL(見 DEC-1),push 前須處理。
- INV-ARC-002:完成後才能把本計畫移到 `completed/`,不得有未勾步驟。
- 可測邏輯放 SShotCore 並先寫失敗測試(TDD);AppKit/SwiftUI 層只做轉接與繪製。
- 不得使用未驗證的 AppKit API 簽章;不確定時先查文件。
- 不改變既有快捷鍵與手勢語意;`swift build` 無警告、`swift test` 全綠。
- 已知限制:macOS 14 沒有公開的對角調整游標,把手沿用既有 crosshair 慣例。
- 影響評估:UI 層檔案多為 SShotApp;新增的 SShotCore 型別僅新增、不改既有公開簽章。

## 4. Step-by-step Plan
### 批次 0:準備
1. [x] 確認分支 `feat/ui-polish`、baseline `swift build && swift test` 177/177
2. [x] 使用者核准本 ExecPlan(§1–§5)→ Status: in_progress,`state/feature-list.json` 新增 F-010

### 批次 1:B + D + F
3. [x] Phase 1 線框:標註視窗(標題資訊、底部狀態列、剪貼簿標示)、HUD(圖示/縮圖)、選單列 → 使用者 OK
4. [x] Phase 2 評議:已提出 3 方案(見 §7 DEC-3)→ 使用者選方案 1(DEC-4)
5. [x] TDD:SShotCore 新增狀態文字(尺寸/縮放/剪貼簿狀態)與選單項目模型的測試與實作
6. [x] 實作標註視窗標題資訊與狀態列、畫布邊框陰影、縮放切換(適合視窗/100%)
7. [x] 實作 HUD 成功/失敗圖示、已儲存縮圖與檔名(點擊於 Finder 顯示)、淡入淡出
8. [x] 實作選單列 SF Symbol 與快捷鍵顯示;延時截圖選單簡化
9. [x] build/test/打包;MANUAL-CHECKLIST 新增批次 1 項目 → 使用者實機確認 → commit

### 批次 2:A + G
10. [x] Phase 1 線框:工具列分組、情境選項列、完成鈕 → 使用者 OK
11. [x] Phase 2 評議 → 使用者選方向 1 原生精緻(DEC-6)
12. [x] TDD:情境選項列所需的「工具 → 顯示哪些選項」邏輯移入 SShotCore(取代 `updateOptionVisibility` 內的判斷)
13. [x] 實作工具列分組與分隔、情境選項列、色票選中外環與「+」自訂色、完成鈕文字與 tooltip 快捷鍵
14. [x] 實作主體視覺:主色常數(取自 App icon)、圓角/間距常數、深色模式檢查
15. [x] build/test/打包;MANUAL-CHECKLIST 新增批次 2 項目 → 使用者實機確認 → commit

### 批次 3:C + E
16. [ ] Phase 1 線框:Overlay 把手與提示條、放大鏡色碼;設定頁分頁 → 使用者 OK
17. [ ] Phase 2 評議 → 使用者擇一
18. [ ] TDD:`SelectionStateMachine` 增加「確認前可調整」狀態與把手命中;色碼取樣轉換
19. [ ] 實作 Overlay(暗化 45%、內描邊、8 把手、Enter 確認、提示條、座標/HEX)
20. [ ] 實作設定頁 TabView(一般/截圖/快捷鍵/標註)與衝突警告整行顯示
21. [ ] build/test/打包;MANUAL-CHECKLIST 新增批次 3 項目 → 使用者實機確認 → commit

### 收尾
22. [ ] fresh-context code-reviewer 審查全部 diff,處理 Blocker/Warning
23. [ ] 更新 SPEC、TECHNICAL-REFERENCE;使用者決定是否開 PR(push 前須同意)

## 5. Verification Strategy
```acceptance
build: swift build
test: swift test
branch: python3 scripts/execplan-lint.py docs/plans/active/F-010-ui-polish.md
```
- Manual:每批依 MANUAL-CHECKLIST 新增項目實機確認(含淺色/深色模式、多螢幕、Retina);Overlay 的把手調整與 Esc/Enter 行為逐項過。

## 6. Progress Log
- [2026-10-28 14:41] tech-lead 提交剪貼簿功能 e05c59d,本機 ff 合併進 master,切出 feat/ui-polish,撰寫本 ExecPlan(待核准)
- [2026-10-28 14:51] tech-lead 批次 1 Phase 1 線框經使用者 OK;Phase 2 方案已提出待擇一;規格寫入 §7 並產生 SESSION-HANDOFF.md
- [2026-10-28 14:47] tech-lead 使用者核准;Status→in_progress,feature-list 新增 F-010,進入批次 1 Phase 1 線框
- [2026-10-28] tech-lead 新 session 接手;使用者選定批次 1 方案 1(DEC-4),進入 TDD 實作
- [2026-10-28] tech-lead 批次 1 步驟 5–8 完成:SShotCore 新增 `StatusPresentation.swift`(AnnotatorStatus / ClipboardStatus / HUDContent / Hotkey.displayString・menuKeyEquivalent / CaptureMenu)、`PreviewClipboard.status`/`refreshStatus()`、`Clipboard.ownsContents`、`Zoom.percentText`;測試 191/191(+14);release 建置無警告;MANUAL-CHECKLIST 新增 #56–#64,待使用者實機確認
- [2026-10-28] tech-lead 使用者回報 #56–#64 實機全數 OK;批次 1 commit,進入批次 2 Phase 1 線框
- [2026-10-28] tech-lead 批次 2 Phase 1 線框經使用者 OK(含工具重排分組、OCR 提示移入情境列);Phase 2 評議提出
- [2026-10-28] tech-lead 使用者選批次 2 方向 1(DEC-6),進入 Phase 3 TDD
- [2026-10-28] tech-lead 批次 2 步驟 12–14 完成:Core 新增 `AnnotatorToolbar.toolGroups`/`customColor`、`OptionBar`(情境標籤/選項/提示,含 OCR 兩種模式)、`AnnotationStyle.presetIndex`;App 新增 `Theme.swift`、`SwatchButton`,工具列 4 組分段控制、情境選項列、撤銷/重做 disabled、取色器隨窗關閉;測試 198/198(+7);release 建置無警告;MANUAL-CHECKLIST 新增 #65–#72 待實機確認
- [2026-10-28] tech-lead 使用者回報 #65–#72 實機全數 OK;批次 2 commit,進入批次 3 Phase 1 線框

## 7. Decision Log
- DEC-1: 使用者選擇「先在本機把 feat/preview-clipboard 合併進 master(不 push)再切分支」。本機 master 因此領先 origin/master 1 個 commit,`feat/preview-clipboard` 分支仍在;push 或開 PR 前須與使用者確認處理方式(刪除該分支、或先為它開 PR)。
- DEC-2: 7 項優化合為一份 ExecPlan 分 3 批,而非 7 份,因為批次間共用視覺常數與工具列結構;每批獨立可驗證、可獨立 commit。

- DEC-3 (2026-10-28): 批次 1 Phase 1 線框已經使用者 OK(未回答 3 個小問題,採預設:顯示「剪貼簿已被取代」、延時秒數不記憶預設 3 秒、「只複製」的 HUD 不放縮圖)。Phase 2 評議已提出 3 方案,推薦方案 1,**使用者尚未擇一**。

- DEC-4 (2026-10-28): 使用者選定批次 1 方案 1(精簡)。方案 2/3 的原始細節未存檔,接手 session 依名稱重建後再請使用者擇一。

### 批次 1 設計規格(Phase 1 線框 + Phase 2 方案 1,已確認)
**標註視窗**:標題 `S-Shot 標註 — W × H`;畫布加外框與陰影;底部新增狀態列——左:剪貼簿狀態(靜態圖示+文字,三態:已複製到剪貼簿 / 已更新(含標註) 不閃爍,僅以靜態文字呈現 / 剪貼簿已被其他內容取代 以警示色);右:`[適合視窗][100%]` 與目前縮放比例。尺寸只放標題列,不在狀態列重複。
**HUD**:成功/失敗/提示各有狀態圖示;存檔時右側 40px 縮圖 + 檔名 + 可選動作鈕(在 Finder 顯示);只複製時不放縮圖;位置沿用螢幕上方置中、不搶焦點;淡入淡出。
**選單列**:每項 SF Symbol + 目前綁定的快捷鍵(讀自設定);延時截圖子選單最上方為秒數選擇(3/5/10,預設 3,不記憶),其下為三個模式。
**SShotCore 新增(TDD,先寫失敗測試)**:狀態列文字與剪貼簿狀態列舉(含「被取代」判斷,依 `SystemClipboard` 的 changeCount 所有權)、選單項目模型(標題/圖示名/快捷鍵字串,沿用 `displayString` 邏輯需評估是否搬進 Core)、延時選項模型。

- DEC-5 (2026-10-28): 批次 2 Phase 1 線框經使用者 OK。
- DEC-6 (2026-10-28): 批次 2 採方向 1「原生精緻」:工具列為 4 個原生分段控制項;主色跟隨系統強調色;App icon 藍(`#9EBCE5`,白字對比 1.95 不合格)只用於 S-Shot 自繪元素(選取框、控制點、批次 3 Overlay 框線),需深淺模式皆可辨;間距 4/8/12/16、色票圓形、HUD/面板圓角 10;補上撤銷/重做 disabled、OCR「辨識中…」、關窗時關閉取色器。解決 Q2。

### 批次 2 線框(Phase 1,已確認)
**① 工具列**:工具分 4 組並以分隔區隔——手繪(畫筆、螢光筆)/形狀(箭頭、矩形、橢圓)/標示(編號、文字)/處理(遮蔽、橡皮擦);快捷鍵不變。撤銷/重做一組、OCR 一組;右側「✕ 取消」「✓ 完成」帶文字,完成為主要按鈕,tooltip 保留快捷鍵。
**② 情境選項列**(工具列下方):左側情境標籤(目前工具名,或「已選取:<種類>」);一般繪圖工具與編號 → 色票 + 「+」自訂色 + 線寬;文字 → 色票 + 「+」+ 字級;遮蔽 → 遮蔽效果(無顏色);橡皮擦 → 提示「拖過標註即可擦除」;OCR 框選中 → 提示「拖曳框選範圍・Enter 辨識整張・Esc 取消」(取代 HUD)。色票選中有外環;「+」開系統取色器,取代 NSColorWell。
**③ 畫布、④ 狀態列**:沿用批次 1。
**SShotCore**:「工具/選取 → 情境標籤、選項集合、提示」邏輯與工具分組移入 Core(先寫測試);`ToolbarItemsTests` 依新順序調整。

## 8. Open Questions
- ~~Q0~~: 已解決 → DEC-4 方案 1。
- Q1: remote 是否可用(`gh pr list` 先前回報 Could not resolve to a Repository)?影響最後是否開 PR。
- ~~Q2~~: 已解決 → DEC-6。

## 9. Handoff Manifest
- Next agent: tech-lead
- Required reading before resuming: `CLAUDE.md`、本檔、`.claude/uiux/WORKFLOW.md`、`docs/specs/SPEC-sshot.md`
- Current state marker: [HUMAN_ATTENTION_REQUIRED: batch3-phase1-wireframe-approval]
