# 工具列圖示化 Code Review(commit 2286f60,FR-31)

- 審查者:fresh-context code-reviewer(sonnet),2026-10-07;GUI 未實機驅動
- 結論:**PASS**,Blocker 0,Warning 1

## 準則
1. PASS:build 0 warning;swift test 174/174。
2. PASS:segment/popup 索引對應與按鈕 selector 與改版前相同;空標題 popup 項目不會被去重(實測 items: 3)。
3. PASS:工具鍵取自 `AnnotatorKeymap.key(for:)`,線寬鍵取自索引,皆有測試;⌘Z/⇧⌘Z/Esc/Enter 與 `handleKey` 一致(硬編碼,無連動測試)。
4. PASS:symbol 缺失時 segment、popup、按鈕皆退回文字;線寬圖為自繪不會缺。
5. PASS:工具列無中文可見標籤。
6. PASS(附 Warning):按鈕與 popup 項目有無障礙標籤。

## Findings
- **W** `popup()`:popup 控制項本身無無障礙名稱,圖示模式下 VoiceOver 可能讀到空值。
- Info:undo/redo/cancel/done 快捷鍵字串硬編碼;OCR 框選模式下 Enter 為辨識整張;色票與取色器無提示(舊有)。
- 建議:遮蔽工具與「馬賽克」同用 `checkerboard.rectangle`,同時出現難分辨。

## 修正(2026-10-07)
- W:新增 `AnnotatorToolbar.lineWidthGroup / textSizeGroup / redactEffectGroup`,popup 設 `setAccessibilityLabel`(群組名稱),`syncToolbar` 同步 `setAccessibilityValue`(選中項名稱)。
- 建議:馬賽克改用 `square.grid.3x3.fill`(本機確認存在)。測試 `testPopupsHaveNamesAndRedactIconsAreDistinct`。
- 結果:build 0 警告;swift test 175/175。
- 驗證:fresh-context 複驗 PASS(2026-10-07,無新 Blocker/Warning)。
- 使用者實機確認(2026-10-07):MANUAL #54、#55 通過,「圖示都 OK」。
