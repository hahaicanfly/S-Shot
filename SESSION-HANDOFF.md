# SESSION-HANDOFF — S-Shot（2026-10-05）

> 這份是「S-Shot 開發進度」的交接 prompt，給下一個 session / agent 貼上即用。
> 舊的 harness 說明已被覆寫（歷史在 git log）；下次 `/last-word` 會再覆寫本檔。

## 可直接貼給下一個 agent 的 Prompt

```
你接手 S-Shot 專案（路徑：/Users/twinb00589338/AI-Project/S-Shot，分支 feat/sshot-mvp）。
開工前依序閱讀：GEMINI.md → CLAUDE.md → agent_docs/TECHNICAL-REFERENCE.md →
docs/specs/SPEC-sshot.md → docs/plans/active/F-006-sshot-mvp.md（§6 Progress Log、§9 Handoff）。

【初始目標】
把本專案（原為 Harness 範本）改造成 macOS 截圖應用程式，先釐清規格寫成 Spec，再以 TDD 開發。
已與使用者確認的規格：
- 選單列常駐 App（無 Dock 圖示）+ 全域快捷鍵，預設區域 ⌘⇧5 / 全螢幕 ⌘⇧3 / 視窗 ⌘⇧4，可在設定修改
- 三種截圖模式：區域選取、全螢幕（游標所在螢幕）、視窗
- 截圖後開啟標註視窗：畫筆 / 箭頭 / 矩形，顏色與線寬(2/4/8)，撤銷/重做
- 按「完成」：同時複製到剪貼簿並存檔（預設 ~/Pictures/S-Shot）；「取消」：不產生任何輸出
- 格式 PNG（預設）/ JPG；檔名 `S-Shot yyyy-MM-dd HH.mm.ss.<ext>`，同秒加 (2)(3)
- macOS 14+，ScreenCaptureKit；Swift 6 + AppKit/SwiftUI，SwiftPM 建置
- Non-Goals：錄影/GIF、文字與馬賽克標註、OCR、雲端分享、延時/捲動截圖、開機自啟

【當前完成狀況】
已完成（7 個原子 commit，作者 Archer，未設 remote、未 push）：
- Spec、ExecPlan F-006、手動驗證清單、Harness 文件啟用（CLAUDE.md / TECHNICAL-REFERENCE.md）
- SShotCore（純邏輯，TDD 紅→綠）：選取幾何、檔名、設定與快捷鍵衝突偵測、標註模型+撤銷重做、
  標註渲染、PNG/JPG 編碼、ScreenshotSaver、CaptureCoordinator
  → 32 個單元測試全綠，核心覆蓋率 91.4%（目標 ≥80%）
- SShotApp（系統整合薄層）：ScreenCaptureKit 引擎、區域/視窗選取覆蓋層、Carbon 全域快捷鍵、
  選單列、標註視窗、設定視窗（含快捷鍵錄製與衝突提示）、螢幕錄製權限引導
- scripts/build-app.sh 可產出 build/S-Shot.app（ad-hoc 簽章），已確認 App 可啟動
- ExecPlan lint 與 acceptance（build / test / negative）3/3 通過

【尚未完成 / 下一步】
1. 人工執行 docs/specs/MANUAL-CHECKLIST.md 的 16 項（系統整合部分從未被真人操作驗證：
   截圖、覆蓋層、視窗挑選、標註繪製、快捷鍵、權限流程、Retina 像素尺寸、多螢幕）
2. code-reviewer 審查（讀 .claude/protocols/review-protocol.md），修正發現的問題
3. 審查通過後：ExecPlan 狀態改 done、移到 docs/plans/completed/、更新 state/feature-list.json、
   開 PR（目前無 remote，需使用者先設定）
4. 清理 Swift 6 並行警告（SCKEngine 內 NSScreen 跨 actor 傳遞；SShotApp 目前用 Swift 5 語言模式）

【已知風險 / 注意】
- ⌘⇧3/4/5 與 macOS 系統截圖衝突：需在系統設定關閉，或在 S-Shot 設定改鍵
- ad-hoc 簽章每次重新打包，螢幕錄製權限可能需重新授權
- 標註拖曳時整張圖重繪，5K 以上螢幕可能卡頓（可改為只重繪增量）
- git email 為占位值 archer@users.noreply.local，使用者未指定
- 環境：Xcode 27 / Swift 6.4 / macOS 27；指令 swift build && swift test、scripts/build-app.sh
- 規範：在 feat/sshot-mvp 上作業，commit 前先 git branch --show-current；英文 type(scope) 訊息、
  一個功能一個 commit；不要 push、不要碰 master（INV-GIT-*）；回覆使用繁體中文

結束時請以 [HANDOFF:*] / [VERIFY_FAILED:*] / [HUMAN_ATTENTION_REQUIRED:*] 其中一個標記收尾。
```

## 驗證指令速查

```bash
swift build && swift test                       # 32 tests
swift test --enable-code-coverage               # 覆蓋率
python3 scripts/execplan-lint.py docs/plans/active/F-006-sshot-mvp.md
python3 scripts/acceptance-run.py docs/plans/active/F-006-sshot-mvp.md
scripts/build-app.sh && open build/S-Shot.app
```
