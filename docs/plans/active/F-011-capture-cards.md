# ExecPlan: F-011 — 連續截圖與預覽卡片堆疊

| Field | Value |
|------|-----|
| Status | review |
| Owner Agent | tech-lead |
| Branch | feat/capture-cards(核准後從 master 8b83b5e 切出) |
| Created | 2026-10-28 |
| Last Updated | 2026-10-28 |
| Linked PR | 無(DEC-9:本機合併) |

## 1. Goal
把「截圖 → 立刻進入唯一的標註視窗」改成「截圖 → 側邊預覽卡片」,讓使用者可以連續截圖,事後再對每一張個別「編輯 / 存檔 / 捨棄」。

可量測成果:
- 連續截 5 張(含標註視窗開著時再截)都不被擋下,每張各有一張卡片。
- 每張卡片可個別 Edit(進入該張的標註視窗)、Save(直接存檔)、X(捨棄),彼此互不影響;多張時卡片堆疊,滑鼠移入展開。
- §5 acceptance 全 PASS;新增的純邏輯(待處理截圖佇列、卡片堆疊版面、結束確認)有單元測試且放在 SShotCore;MANUAL-CHECKLIST 新增項目由使用者實機確認;fresh-context code-reviewer 無 Blocker。

Non-Goals / Out of Scope:
- 待處理截圖跨 App 重啟保存(只存在記憶體;結束時以確認對話框處理)
- 卡片自動逾時消失或自動存檔(DEC-2:一直留著直到操作)
- 把卡片拖曳到其他 App、雲端分享、卡片上的 Copy 按鈕(DEC-1 採「截圖即複製」)
- 標註工具、選取 Overlay、設定頁欄位的變更(只可新增欄位且有預設值;本計畫預計不新增)
- 錄影 / GIF

Clarify-first: 原始需求缺 success metric 與 non-goals(missing=2),已於主對話以 AskUserQuestion 確認 4 個行為分岔(剪貼簿、卡片存留、編輯完成、結束 App),見 §7 DEC-1~4。
Scope Baseline: target user=S-Shot 使用者 / success metric=見 §1 可量測成果 / trigger condition=每次截圖完成(快捷鍵、選單、延時)/ confirmation source=使用者 2026-10-28 原話「可以連續截圖;截圖完後不直接進入編輯模式,而是在畫面側邊出現小圖預覽…連續截圖多張時,預覽小圖會像卡片堆疊,滑鼠移動到該區域時展開多張小預覽圖,讓用戶個別操作要存檔/編輯/捨棄」。

## 2. Context
- 現況瓶頸:`AppDelegate.startCapture` 有 `guard !capturing, annotator == nil`,標註視窗開著時無法再截;`annotator` 是單一屬性。截圖後直接 `showAnnotator`。
- 剪貼簿:`PreviewClipboard`(SShotCore `Coordinator.swift`)開窗即複製、編輯同步、關窗 `release()` 清除。DEC-1 後改為「截圖即複製最新一張、不因捨棄/存檔而清除」。
- 輸出:`OutputSession` 依 `Settings.outputAction` 複製/存檔並支援失敗重試;`RecentCapturesStore` 記錄已存檔案;`HUD` 顯示結果。
- 標註視窗:`AnnotationWindowController`(F-010 已加狀態列、情境選項列),本身可多實例,但 AppDelegate 只持有一個。
- 「跳過標註」設定(FR-25):目前截圖後直接輸出、不開視窗。
- 規格:`docs/specs/SPEC-sshot.md` v1.2;手動清單:`docs/specs/MANUAL-CHECKLIST.md`;UI 流程:`.claude/uiux/WORKFLOW.md`。

## 3. Constraints
- INV-GIT-001/002:每次 commit 前 `git branch --show-current`,不得在 master 上 commit。
- 可測邏輯放 SShotCore 並先寫失敗測試(TDD);AppKit 層只做轉接與繪製。卡片 UI 走 WORKFLOW 三階段(線框 → 評議 → 實作),每階段使用者 OK 才進下一階段。
- 不改變既有快捷鍵、選取手勢、標註操作語意;`swift build` 無警告、`swift test` 全綠(基準 213)。
- 同一時間只能有一個選取 Overlay(`capturing` 旗標保留);標註視窗可同時開多個(每張卡片至多一個)。
- 記憶體:每張待處理截圖保留原始 CGImage(5K 全螢幕約 60MB);本計畫不設上限,於 MANUAL 項目觀察,若需上限另議(Q2)。
- 影響評估:SShotCore 新增型別;`PreviewClipboard` 的清除行為改變(現有測試需依 DEC-1 調整);SShotApp 的 AppDelegate 擷取/輸出流程重寫、新增卡片面板。

## 4. Step-by-step Plan
### 準備
1. [x] 使用者核准本 ExecPlan → 從 master 切出 `feat/capture-cards`;baseline `swift build && swift test` 213/213;`state/feature-list.json` 新增 F-011

### 階段 A:卡片 UI 設計(WORKFLOW Phase 1–2)
2. [x] Phase 1 線框:收合堆疊、滑鼠移入展開、單張懸停(Edit / Save / X)、編輯中卡片的樣子、位置(哪個螢幕、哪一側)、多張超出螢幕高度時 → 使用者 OK
3. [x] Phase 2 評議:問題清單 + 3 方向 → 使用者擇一

### 階段 B:SShotCore(TDD,先寫失敗測試)
4. [x] `CaptureQueue`:待處理截圖(id、影像、scale、時間、是否編輯中)的新增 / 移除 / 查詢 / 由新到舊排序;編輯中的卡片不可重複開窗
5. [x] 卡片堆疊版面模型:收合時顯示的層數與位移、展開時每張卡片位置、超出可視高度時的處理(依階段 A 決定)
6. [x] 剪貼簿:截圖即複製最新一張;編輯中仍即時同步該張;關窗、存檔、捨棄都不清除(調整 `PreviewClipboard` 與其測試)
7. [x] 結束確認模型:未處理張數 → 對話框文字與「全部儲存 / 直接結束 / 取消」的結果

### 階段 C:SShotApp
8. [x] 卡片面板:非啟用、不搶焦點的浮動面板;堆疊/展開動畫;懸停按鈕 Edit / Save / X;HUD 不與卡片重疊
9. [x] AppDelegate 流程:截圖 → 加入佇列 + 複製 + 顯示卡片;移除 `annotator == nil` 限制;Edit 開該張標註視窗(完成 → 依設定輸出並移除卡片;取消 → 回到卡片);Save → 存檔、加入最近截圖、移除卡片;X → 捨棄
10. [x] 「跳過標註」設定:開啟時沿用現行行為(直接輸出、不建卡片),見 DEC-5
11. [x] `applicationShouldTerminate`:有未處理卡片時跳出確認對話框
12. [x] build/test/打包;MANUAL-CHECKLIST 新增項目(含舊項目 #3、#9、#10 等的預期更新)→ 使用者實機確認 → commit

### 收尾
13. [x] fresh-context code-reviewer 審查全部 diff,處理 Blocker/Warning(0 Blocker;4 Warning 全修,見 Progress Log)
14. [x] 更新 SPEC(新 FR + FR-7/10/25 修訂)與 TECHNICAL-REFERENCE(已完成:Spec v1.3);使用者決定本機 fast-forward 合併回 master(DEC-9)

## 5. Verification Strategy
```acceptance
build: swift build
test: swift test
branch: python3 scripts/execplan-lint.py docs/plans/active/F-011-capture-cards.md
```
- Manual:MANUAL-CHECKLIST 新增項目實機確認——連續截圖(含標註視窗開著時、延時截圖)、堆疊展開與個別 Edit/Save/X、編輯完成/取消後的卡片狀態、剪貼簿內容、結束確認三個選項、多螢幕、淺色/深色模式。

## 6. Progress Log
- [2026-10-28] tech-lead 依使用者需求起草本 ExecPlan(draft,待核准);clarify-first 4 題已由使用者回答
- [2026-10-28] tech-lead 使用者核准(含 DEC-5 預設);切出 feat/capture-cards,baseline 213/213,feature-list 新增 F-011;進入階段 A Phase 1 線框
- [2026-10-28] tech-lead Phase 1 線框經使用者確認,位置選 A(DEC-7);Phase 2 評議提出
- [2026-10-28] tech-lead 使用者選方向 1 macOS 原生(DEC-8);進入階段 B TDD
- [2026-10-28] tech-lead 步驟 4–11 完成:Core `CaptureCards.swift`(`CaptureQueue`、`CardStackLayout`、`ImageThumbnail`、`QuitPrompt`)、`CaptureCoordinator.copy/save`、`PreviewClipboard.release` 不再清除、移除 `Clipboard.clear`、`OutputResult` 公開 init;App `CardStack.swift`(`CardStackController`/`CardView`/`CaptureExclusions`)、AppDelegate 佇列流程(多標註視窗、Edit/Save/✕、結束確認)、SCKEngine 擷取排除卡片面板;測試 232/232(+19);release 建置無警告;MANUAL-CHECKLIST 更新 #3/#5/#9/#10/#17/#37、新增 #84–#95 待實機確認
- [2026-10-28] tech-lead 使用者回報實機全數 OK(#84–#95 與更新的舊項);commit,進入收尾(步驟 13–14)
- [2026-10-28] tech-lead fresh-context code-reviewer:0 Blocker / 4 Warning / 5 Suggestion,build+test PASS。已修:W1 標註視窗「完成」時若剪貼簿已被較新截圖/其他編輯器/其他 App 取代則補做複製(原本「只複製」模式會遺失標註),且複製時也顯示 HUD;W2 縮圖失敗改用原圖、不再無限重試,非 RGB 影像改以 sRGB 產生縮圖;W3 每個 `PreviewClipboard` 以 `Clipboard.changeToken` 記錄自己的寫入,判斷「被取代」不再共用全域狀態;W4「全部儲存後結束」先提交輸入中的文字。Suggestion:S1 重新排版不再把捲動位置跳回底部(只在新增卡片/展開收合時)、S2 展開延遲中只剩 1 張時不展開、S3 截圖螢幕被拔除時改用游標所在螢幕、S4 共用取色器只由最後取用它的編輯器釋放、S5 移除未使用的 `editingIDs`,「全部儲存」中途失敗時已存檔卡片的編輯器先關閉以免重複存檔。測試 234/234(+3、−1),release 建置無警告。SPEC 升 v1.3(FR-7/10/25 修訂、FR-36~39)、TECHNICAL-REFERENCE 同步
- [2026-10-28] tech-lead 使用者指示「合併回 master」:本機 fast-forward 合併,未 push、未刪分支

## 7. Decision Log
- DEC-1 (2026-10-28): 剪貼簿——每次截圖即把該張複製到剪貼簿(後截覆蓋先截);捨棄、存檔、關閉標註視窗都不清除。編輯中仍即時同步該張的標註結果。這取代 preview-clipboard 功能「關窗清除」的行為。
- DEC-2 (2026-10-28): 卡片一直留在畫面上,直到使用者存檔、編輯完成或按 X 捨棄;不自動逾時。
- DEC-3 (2026-10-28): 從卡片 Edit 進入標註視窗,按「完成」依「完成後動作」設定輸出,成功後移除該卡片(與現行「完成」語意一致)。標註視窗按「取消」/Esc/關窗:丟棄這次的標註,卡片保留。
- DEC-4 (2026-10-28): 還有未處理卡片時結束 App,跳出確認對話框:「全部儲存後結束」「直接結束」「取消」。
- DEC-6 (2026-10-28): 分支從本機 master 8b83b5e 切出(F-010 已本機合併、未 push)。`verify-branch-base.py` 以 origin/master 比對而 FAIL(本機 master 領先 11、已合併分支未刪);腳本建議的「從 origin/master 重切」會遺失 F-010,不採用。push master 或刪除已合併分支前須與使用者確認。
- DEC-5 (2026-10-28,預設,核准時可推翻): 「跳過標註,直接輸出」開啟時沿用現行行為——截圖後直接依設定輸出,不建立卡片。卡片的 Save 一律存檔(不受「只複製」設定影響,因為是使用者明確按下的存檔)。

- DEC-7 (2026-10-28): 階段 A Phase 1 線框確認;卡片位置採 A——截圖所在螢幕可用範圍(避開 Dock/選單列)右下角,新截圖疊在同一疊。線框:收合露出至多 3 層、>1 張顯示張數;滑鼠移入向上展開(最新留原位、超出高度可捲動、離開 0.5 秒收回);懸停浮出 Edit / Save 與角落 ✕;編輯中顯示「編輯中」、Edit 變「前往視窗」、Save/✕ 停用;擷取時排除卡片面板;無鍵盤操作(不搶焦點)。

- DEC-8 (2026-10-28): 卡片採方向 1「macOS 原生」:寬 200pt、高依比例限制 100–160pt、縮圖完整不裁切(空白處模糊材質)、圓角 `Theme.panelRadius`、系統陰影;✕ 左上角;Edit 強調色、Save 一般原生小按鈕(帶文字);展開/收合約 0.2 秒、收合每層錯開 6pt;加入佇列時即產生縮圖;擷取時排除卡片面板;面板所有空間可見、可蓋全螢幕 App;存檔失敗卡片保留並以 HUD 提示;多張時懸停 0.15 秒展開、離開 0.5 秒收回;按鈕有 VoiceOver 標籤與 tooltip;無卡片時面板隱藏。批次「全部儲存/全部捨棄」(方向 3)不做。

- DEC-9 (2026-10-28): 使用者指示合併回 master;本機 fast-forward,不開 PR、不 push、不刪除已合併分支(使用者未指示)。審查修正(W1、#91、#93 相關)未經使用者實機重測即合併。

## 8. Open Questions
- ~~Q1~~: 已解決 → DEC-7(截圖所在螢幕右下角)。
- Q2: 待處理截圖數量是否需要上限(記憶體考量)?目前不設,實機觀察後再議。
- Q3: 完成後是否要 push / 開 PR(remote 先前 `gh` 無法辨識 repository,未查證)。

## 9. Handoff Manifest
- Next agent: tech-lead
- Required reading before resuming: `CLAUDE.md`、本檔、`.claude/uiux/WORKFLOW.md`、`agent_docs/TECHNICAL-REFERENCE.md`、`docs/specs/SPEC-sshot.md`
- Current state marker: [HUMAN_ATTENTION_REQUIRED: post-merge-recheck](W1、#91、#93 實機重測;push / 刪除已合併分支 / 歸檔待使用者決定)
