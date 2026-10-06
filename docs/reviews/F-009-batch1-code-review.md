# F-009 批次 1 Code Review

- 範圍:`git diff 396ab11..a159435`(feat(annotation): add core model for editing placed annotations)
- 審查者:fresh-context code-reviewer(sonnet),2026-10-06
- 結論:**FAIL**。準則 1–4 PASS;準則 5 有 2 個 Warning。

## 準則
1. PASS。`swift build` 0 warning/error;`swift test` 152/152。
2. PASS。§4 步驟 2–9 皆有對應測試;唯「復原/重做後清除選取」無測試(見 W1)。
3. PASS。既有 AnnotationDocumentTests 未修改且通過。
4. PASS。SShotCore 無 AppKit/ScreenCaptureKit/Carbon import。
5. 2 個 Warning(下列)。已確認正確:角落縮放的對角映射、`end()` 以 defer 重設編輯狀態、既有手勢行為不變、線段距離、矩形描邊判定。

## Findings
- **W1** `Sources/SShotCore/Annotator.swift`(`selectedIndex`):計畫步驟 8 要求復原/重做使索引失效時清除選取,但無實作也無測試;`contains(i)` 只擋越界,擋不住索引改指向別的標註。情境:加 A、加 B、刪 A → [B];選 B(索引 0)後復原 → [A,B],索引 0 變成 A,Delete/改樣式會作用在 A。
- **W2** `Sources/SShotCore/AnnotationEditing.swift`(橢圓命中):`abs(d-1)*min(rx,ry)` 只在短軸方向正確。rx=500、ry=20、tol=6、p=(midX+600, midY):d=1.2,0.2×20=4 ≤ 6,在長軸端點外 100px 仍命中。
- I1 計畫步驟 5 寫「夾住」,實作為放棄變更;視為偏差,需改寫計畫文字。
- I2 拖曳中按 Esc 不會重設 `edit/editPreview`;批次 2 需確保 mouseUp 一定執行或另行重設。
- I3 `scale` 預設 1,批次 2 的 CanvasView 必須設定,否則 Retina 容差減半。
- I4 commit 內的 Progress Log 沒有批次 1 紀錄與偏差說明。

## Suggestions(非阻擋)
- 補測 `blockFrame` 與 `drawBlock` 實際繪製範圍一致。
- `hits` 偏長,可把橢圓與折線拆成輔助函式。

## 修正(2026-10-06)
- W1:新增 `DrawingSession.documentDidChange()` 清除選取與進行中的拖曳;測試 `testDocumentChangeDropsSelectionAndAnyDragInProgress`。批次 2 於復原/重做時呼叫。
- W2:改為沿中心射線估距 `|d-1|·|p-c|/d`;測試 `testFlatEllipseIsNotHitFarBeyondItsTips`。
- I1:計畫 §4 步驟 5 改寫為「放棄該次變更」。I2:`documentDidChange()` 一併重設拖曳;Esc 處理於批次 2。I3:批次 2 處理。I4:補寫 Progress Log。
- 結果:swift build 0 警告;swift test 154/154。fresh-context 驗證 PASS(2026-10-06,無新 Blocker/Warning)。
