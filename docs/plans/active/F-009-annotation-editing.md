# ExecPlan: F-009 — 標註可編輯:選取、移動、縮放、刪除、改樣式、重新編輯文字

| Field | Value |
|------|-----|
| Status | review |
| Owner Agent | tech-lead |
| Branch | feat/sshot-mvp(使用者 2026-10-06 指示先不開 remote;INV-GIT-005 禁疊分支,沿用同一分支) |
| Created | 2026-10-06 |
| Last Updated | 2026-10-07 |
| Linked PR | 待開(與 F-006/F-007/F-008 同一 PR;remote 待使用者決定) |

## 1. Goal
標註視窗中已畫好的標註可以再次調整,不必復原重畫:
- 所有標註都能拖曳移動:橢圓、長方形、文字、編號、模糊、馬賽克、箭頭、畫筆、螢光筆。
- 長方形、橢圓、模糊/馬賽克可以從四個角落拖曳改變尺寸;箭頭可以拖曳兩端點。
- 選取後可按 Delete 刪除、改顏色/線寬(文字改字級、遮蔽改效果),雙擊文字可重新編輯內容。
- 以上操作都能用 ⌘Z / ⇧⌘Z 復原/重做,一次拖曳 = 一步。

可量測成果:§5 acceptance 全 PASS;命中測試、控制點、移動/縮放、刪除、樣式套用、快照式復原皆有單元測試;SShotCore 覆蓋率 ≥ 80%;MANUAL-CHECKLIST 新增項目由使用者實機確認。

Non-Goals / Out of Scope:
- 多選、框選多個標註、群組、對齊輔助線
- 圖層順序調整(移到最上/最下)
- 旋轉;畫筆/螢光筆/文字/編號的縮放(只能移動)
- 複製/貼上標註
- 選取標註時的鍵盤方向鍵微調

Clarify-first: [RULE_FIRED: clarify-first|missing=2, asked] 以 AskUserQuestion 確認 2026-10-06(選取方式、適用範圍、附加操作)
Scope Baseline: target user=S-Shot 使用者 / success metric=§5 acceptance 全 PASS + fresh-context code-reviewer 無 Blocker/Warning + 核心覆蓋率 ≥ 80% + 使用者實機確認 MANUAL-CHECKLIST 新增項 / trigger condition=使用者 2026-10-06 指示 / confirmation source=使用者 2026-10-06 原話:「截圖後在預覽中是時, 標注在截圖上的元件都不能拖拉移動 包含 橢圓, 長方形, 文字, 編號, 模糊 我希望在預覽時 這些效果元件都是可以異動位置, 然後形狀框以及模糊區域元件, 滑鼠可以從角落位置改變尺寸」;AskUserQuestion 回覆:任何工具都能直接拖(不新增選取工具)、箭頭可移動+拖兩端點、畫筆/螢光筆可移動、馬賽克同模糊、Delete 刪除、雙擊文字重新編輯、可改選取標註的顏色/粗細
Scope Baseline v2 (2026-10-06): 新增橡皮擦工具——拖曳經過的標註整個刪除(元件級,非像素級擦除),一次拖曳一步可復原,快捷鍵 X。使用者原話:「希望加上橡皮擦 可以把擦到的元件消除」。delta 4 欄:target user=同 v1;success metric=拖過的標註全部消失、未碰到的不變、⌘Z 一次全部復原(單元測試 + MANUAL #51–#52);non-goals=未變動(元件級為依原話「擦到的元件消除」的解讀,於回報時請使用者確認);trigger=工具列「橡皮擦」或按 X。

## 2. Context
`agent_docs/TECHNICAL-REFERENCE.md`(SShotCore / SShotApp 分層)。前置:F-008(review)。
現況:`AnnotationDocument`(`Sources/SShotCore/Annotation.swift`)只有 add/undo/redo,復原是「彈出最後一個標註」,無法表達移動、刪除、修改;`DrawingSession`(`Sources/SShotCore/Annotator.swift`)每次按下都開始畫新標註;`CanvasView`(`Sources/SShotApp/AnnotationWindow.swift`)只轉送事件。
受影響:`Annotation.swift`、`Annotator.swift`、新增 `Sources/SShotCore/AnnotationEditing.swift`、`AnnotationWindow.swift`、對應測試、`docs/specs/SPEC-sshot.md`(新增 FR-29)、`docs/specs/MANUAL-CHECKLIST.md`。

## 3. Constraints
- INV-GIT-001/002/005:只在 feat/sshot-mvp 作業,不 commit master、不 push、不開疊加分支。
- TDD:新邏輯先寫失敗測試;改寫 `AnnotationDocument` 前先確認現有 undo/redo 測試全綠,改寫後維持全綠。
- 核心原則:命中測試、控制點、移動/縮放幾何、選取狀態、復原歷史全部放 SShotCore;`CanvasView` 只做座標換算、轉送事件、繪製選取框與游標。
- 維持 Swift 6 language mode 零錯誤零警告;不新增第三方依賴。
- 每批結束:`swift build && swift test`、acceptance-run、fresh-context code-reviewer;有 Warning 以上先修再進下一批。

## 4. Step-by-step Plan

### 批次 1 — Core:編輯模型(純邏輯,全部 TDD)
1. [x] Spec 新增 FR-29「標註編輯」,寫入 §1 的行為與 §7 的 DEC
2. [x] `AnnotationDocument` 改為快照式歷史:新增 `replace(at:with:)`、`remove(at:)`,保留 `add/undo/redo/canUndo/canRedo/nextNumber` 介面與行為(DEC-1)
3. [x] 命中測試 `AnnotationHitTest`:依工具判定(DEC-2),由上往下找最上層的標註;容差依 scale 換算
4. [x] 控制點 `AnnotationHandles`:長方形/橢圓/遮蔽回傳四角,箭頭回傳兩端點,其他無;控制點命中優先於標註本體
5. [x] 變形 `AnnotationTransform`:整體位移、拖角縮放(以對角為錨點,允許翻轉後正規化)、拖箭頭端點;縮放後過小(與新畫標註同一 isMeaningful 規則)時放棄該次變更、維持原狀
6. [x] 文字外框量測:`TextDrawing` 提供與繪製一致的多行文字外框(命中測試與選取框共用)
7. [x] `DrawingSession` 加入編輯手勢:按下時先問命中(控制點 > 已選標註 > 最上層標註 > 空白),命中則進入移動/縮放,否則照原本畫新標註;放開時回傳 `.replace(index, Annotation)`,一次拖曳只產生一筆歷史;單擊命中只選取不改動
8. [x] 選取狀態:`selectedIndex`;Esc/點空白取消選取;文件於手勢外變動(復原/重做)時 `documentDidChange()` 清除選取與進行中的拖曳;`.delete` 指令移除選取標註
9. [x] 改樣式:選取中改顏色/線寬/字級/遮蔽效果時,回傳替換後的標註(同時保留為下一筆的預設值,沿用 F-008 記住偏好的行為)
10. [x] 批次 1 審查

### 批次 2 — App 轉接與互動
11. [x] `CanvasView`:拖曳中的標註從已提交圖層排除、以即時預覽繪製(DEC-4);繪製選取框與控制點
12. [x] 游標:懸停於標註顯示移動游標,懸停於控制點顯示縮放游標(判斷呼叫 Core 命中測試)
13. [x] 鍵盤:Delete/Backspace 刪除選取;Esc 先取消選取,無選取時才是原本的關閉行為;`AnnotatorKeymap` 加 `.delete`
14. [x] 工具列:選取中改顏色/線寬/字級/遮蔽效果套用到選取標註
15. [x] 雙擊文字:開啟預填內容的輸入框,確認後替換原標註(一步復原),清空內容等同刪除
16. [x] MANUAL-CHECKLIST 新增 #42 起的實機項目(各工具移動、角落縮放、箭頭端點、Delete、雙擊文字、改樣式、復原/重做、模糊移動後重新取樣)
17. [x] 批次 2 審查、重新打包 `build/S-Shot.app`、文件同步

### 批次 3 — 實機回饋修正與橡皮擦(Scope v2)
18. [x] 修正:編號、文字拖曳後退回原位(MANUAL #42)——`isMeaningful` 以「起點≠終點」判斷,單點標註永遠不成立;加回歸測試
19. [x] 橡皮擦(FR-30):`AnnotationTool.eraser`、`DrawingSession` 沿拖曳路徑取樣收集命中的標註、`GestureOutcome.removeAll`、`AnnotationDocument.remove(at: [Int])` 一步復原、懸停 `.erase`、快捷鍵 X
20. [x] App:工具列「橡皮擦」、拖曳中被擦到的標註即時消失、游標 `disappearingItem`;MANUAL #51–#52
21. [x] 批次 3 審查、重新打包

## 5. Verification Strategy
```acceptance
build: swift build
test: swift test
negative: swift build --product NoSuchProductXYZ expect-fail
```
- Coverage: `swift test --enable-code-coverage`,SShotCore ≥ 80%。
- Manual: MANUAL-CHECKLIST #42 起(批次 2 補列);重新打包後需重新授權螢幕錄製(ad-hoc 簽章,見 §8 Q1)。

## 6. Progress Log
- 2026-10-06:計畫起草;使用者同日核准(「同意規劃，繼續 ExecPlan」),進入批次 1。前置修正(不屬本計畫範圍,記錄供追溯):編號數字在第 2 個起偏移,根因為 `TextDrawing.drawCentered` 量測時未重設 context 的 text position,已加回歸測試並修正(swift test 127/127)。
- 2026-10-06:批次 1 步驟 1–9 完成(commit a159435)。新增 `Sources/SShotCore/AnnotationEditing.swift`(AnnotationGeometry:命中、控制點、位移、縮放、改樣式);`AnnotationDocument` 改快照式歷史;`DrawingSession` 加編輯手勢/選取/刪除/改樣式/文字重編;`TextDrawing.blockFrame`;App 層僅補 `.replace/.remove` 接線。與原計畫的偏差(已改寫 §4 步驟 5、8):縮放過小改為放棄變更而非夾住;選取在文件變動時一律清除。
- 2026-10-06:批次 1 審查(`docs/reviews/F-009-batch1-code-review.md`)FAIL,2 個 Warning:W1 復原/重做後選取索引可能指向別的標註;W2 扁橢圓長軸方向命中範圍過大;I4 本進度紀錄未寫入 commit(寫入腳本比對失敗未察覺)。修正:新增 `DrawingSession.documentDidChange()`、橢圓改沿射線估距,各補回歸測試;補寫本紀錄。swift build 0 警告;swift test 154/154。 驗證:fresh-context 複驗 PASS(步驟 10 完成)。
- 2026-10-06:批次 2 步驟 11–16 完成。`CanvasView`:拖曳中標註以 `hiddenIndex` 排除於已提交圖層、即時預覽;選取虛線框與控制點(螢幕尺寸固定,不隨縮放);追蹤區域 + 懸停游標(macOS 14 無公開斜向縮放游標,控制點用十字游標);`undo()/redo()` 先 `documentDidChange()`;`.remove` 一律清除選取。視窗:Delete/Backspace 刪除(`AnnotatorKeymap.delete`)、Esc 先取消選取、色票/線寬/字級/效果經 `StyleChange` 套用至選取、工具列依選取標註顯示適用選項、雙擊文字重編(編輯中隱藏原標註)。MANUAL-CHECKLIST #42–#50。`build/S-Shot.app` 已重新打包(cdhash 改變,需重新授權螢幕錄製)。swift build 0 警告;swift test 155/155。
- 2026-10-06:批次 2 審查(`docs/reviews/F-009-batch2-code-review.md`)PASS 但有 3 個 Warning:W1 雙擊文字後原文字與輸入框重疊;W2 重編文字時按工具列撤銷可能覆寫別的標註;W3 選取後換工具/進入 OCR 仍沿用舊選取。修正:`clickHandedOff`、輸入框開著時工具列復原/重做不動文件、`DrawingSession.selectTool` + OCR 開始時取消選取。swift test 156/156。 fresh-context 複驗 PASS;採納其 Low 建議(mouseDown 開頭重設 `clickHandedOff`)。收尾:clean build 0 警告;swift test 156/156;acceptance 3/3;`build/S-Shot.app` 重新打包。程式碼完成,待使用者實機跑 MANUAL-CHECKLIST #42–#50。
- 2026-10-06:[SCOPE-CHANGE: v1→v2] 使用者實機回報 MANUAL #42–#50:畫筆、形狀框、箭頭、模糊、螢光筆可移動;編號、文字拖曳後退回原位。並要求新增橡皮擦。批次 3:根因為 `DrawingSession.isMeaningful` 對單點標註回 false(批次 1 測試只用遮蔽測拖曳,未涵蓋單點標註);修正並加 `testNumberAndTextCanBeMoved`(修正前紅燈已確認)。橡皮擦 FR-30 完成;既有測試 `testModifiedLettersAreNotTools` 原以 "x" 作為未對應按鍵範例,改用 "q"(X 現為橡皮擦,測試意圖不變)。swift build 0 警告;swift test 161/161。
- 2026-10-06:批次 3 審查(`docs/reviews/F-009-batch3-code-review.md`)FAIL:W1 快速拖曳測試無鑑別力。補 `testFastEraserJumpStillSweepsWhatLiesBetween`(突變檢查確認可抓到取樣失效)、偏好來回測試、橡皮擦下不觸發文字重編。swift test 163/163。 fresh-context 複驗 PASS(突變檢查重現失敗後還原)。`build/S-Shot.app` 重新打包;待使用者實機跑 MANUAL #42(編號/文字移動)、#51–#52(橡皮擦)。
- 2026-10-06:使用者實機確認 MANUAL #42(編號/文字可移動)、#51–#52(橡皮擦)通過;並確認橡皮擦為元件級刪除(「整個元件刪除沒問題」)。#43–#50 先前回報中移動類已通過,其餘項目待使用者逐項勾選。
- 2026-10-07(main, /last-word):F-009 程式碼完成,使用者已確認 #42、#51、#52;#43–#50 尚待逐項勾選(使用者先前口頭回報畫筆/形狀框/箭頭/模糊/螢光筆可移動,未逐項確認)。同分支、非本計畫範圍的後續工作(供追溯):截圖畫質修正 NFR-4(2a0c298、b8a6890,review `docs/reviews/capture-quality-code-review.md`,MANUAL #53 通過);測試改用記憶體 UserDefaults(f76d041);本機自簽憑證簽章(dfe43c2、80fe97e,review `docs/reviews/signing-security-review.md`,實機確認授權跨版保留);工具列圖示化 FR-31(2286f60、d29ffe3,review `docs/reviews/icon-toolbar-code-review.md`,MANUAL #54–#55 通過)。

## 7. Decision Log
- DEC-1:復原改為快照式(每步存整份標註陣列)。理由:移動、縮放、刪除、改樣式、改文字都能用同一機制表達,不需為每種操作寫反向操作;標註數量少,記憶體成本可忽略。
- DEC-2:命中規則——長方形/橢圓只在描邊附近(容差)命中,內部不命中,讓使用者能在大框內畫新標註;遮蔽、編號、文字以整個區域命中;箭頭、畫筆、螢光筆以線段距離(容差)命中。
- DEC-3:任何工具下都能直接拖曳既有標註(使用者選定,不新增選取工具);新畫好的標註不自動選取,避免控制點干擾連續作畫。
- DEC-4:遮蔽在拖曳過程中以虛線框預覽(即時畫面無法回讀像素),放開後才重新取樣套用效果。

## 8. Open Questions
- Q1: ~~重新打包後螢幕錄製授權會失效(ad-hoc 簽章以 cdhash 為身分)~~ 已解決 2026-10-07:使用者選自簽憑證;`scripts/create-signing-cert.sh` + `build-app.sh` 改用「S-Shot Local Signing」,兩次打包 designated requirement 相同。
- Q2: 編號被刪除後,下一個編號延續最大值 +1(現行行為),不自動重排。如需重排請使用者另提。

## 9. Handoff Manifest
- Next agent: human(勾選 MANUAL #43–#50 及 #1–#41 剩餘項目 → 決定 remote → 與 F-006/F-007/F-008 一併開 PR)
- Required reading before resuming: 本檔, docs/plans/active/F-008-sshot-v1-1.md §3/§7, Sources/SShotCore/Annotation.swift, Sources/SShotCore/Annotator.swift
- Current state marker: [HANDOFF: human-manual-verification]
