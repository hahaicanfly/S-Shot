# 截圖畫質修正 Code Review(commit 2a0c298)

- 背景:使用者回報截圖檔解析度太低。實測 Retina 主螢幕原始擷取與系統截圖一致(3456×2234,約 95% 像素相同),損失發生在後段:
  1. `RegionComposer.compose`:觸控板框選座標帶小數,來源裁切取整而目的尺寸未取整,整張被重新取樣變糊(1px 棋盤格測試 20,017 個像素變灰)。
  2. `ImageEncoder.encode`:輸出標記 72 dpi,2x 擷取在預覽程式等以兩倍大小開啟。
- 審查者:fresh-context code-reviewer(sonnet),2026-10-06
- 結論:**PASS(條件)**,無 Blocker,1 個 Warning。

## 準則
1. PASS。swift build 0 warning;swift test 166/166。
2. PASS。移除格線對齊後 `testFractionalSelectionIsAPixelExactCrop` 失敗(20017 灰像素、201≠202),還原後工作區乾淨。
3. PASS。2x/1x 跨螢幕小數選取:左段輸出 0..20、右段 20..122,無黑縫、無位移(推算)。
4. PASS。所有寫出路徑(剪貼簿、存檔、重試)都帶擷取 scale。
5. PASS。全螢幕與視窗擷取路徑未受影響。

## Findings
- **W** `Selection.swift` `sizeLabel`:未套用格線對齊,小數選取時顯示 201 但輸出 202(FR-22 要求顯示輸出像素)。
- Info:`max(scale, 1)` 使 scale < 1 時為 72 dpi,可接受。
- 建議:補跨螢幕小數選取的接縫測試。

## 修正(2026-10-06)
- W:`sizeLabel` 改用 `pixelRect(for:scale:)`(與 RegionComposer 同一對齊);測試 `testSizeLabelMatchesSnappedOutputForFractionalDrags`(修正前紅燈 201≠202 已確認)。
- 建議:`testFractionalSelectionAcrossDisplaysHasNoSeamGap`。
- 結果:swift build 0 警告;swift test 168/168。
- 驗證:fresh-context 複驗 PASS(2026-10-06,無新發現)。
