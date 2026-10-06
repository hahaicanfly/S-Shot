# F-009 批次 3 Code Review

- 範圍:`git diff 71a8179..a196a99`(feat(annotation): add eraser tool and fix moving numbers and text)
- 審查者:fresh-context code-reviewer(sonnet),2026-10-06
- 結論:**FAIL**(僅測試缺口;產品程式碼無 Blocker)。

## 準則
1. PASS。swift build 0 warning;swift test 161/161。
2. PASS。根因:`DrawingSession.isMeaningful` 對單點標註走 `first != last` 永遠 false,`end()` 丟棄移動;修正 `case .number, .text: return true`;回歸測試 `testNumberAndTextCanBeMoved`。修改既有測試 `cmd("x")`→`cmd("q")` 判定為正當(意圖不變)。
3. 部分:快速拖曳不漏項的測試無鑑別力(W1)。
4. PASS。`.eraser` 對渲染、命中、frame、isMeaningful、偏好持久化、工具列順序皆無破壞。
5. PASS。拖曳中隱藏、空掃、`.removeAll` 後狀態、有選取時使用、拖曳中復原皆正確。

## Findings
- **W1** `testEraserRemovesEverythingAlongItsPathInOneStep`:終點 (230,230) 本身落在遮蔽框內,拿掉 `sweepEraser` 取樣迴圈測試仍會過。
- S1 補 `AnnotationPreferences(tool: .eraser)` 編解碼來回測試。
- S2 橡皮擦工具下雙擊不應觸發文字重編(實際無害)。

## 修正(2026-10-06)
- W1:新增 `testFastEraserJumpStillSweepsWhatLiesBetween`(起終點皆在目標外)。突變檢查:把取樣迴圈改為只取終點後此測試失敗,還原後通過。
- S1:`testEraserAsLastToolSurvivesARoundTrip`。S2:雙擊文字重編加 `session.tool != .eraser`。
- 結果:swift build 0 警告;swift test 163/163。fresh-context 複驗 PASS(2026-10-06,含突變檢查,無新發現)。
