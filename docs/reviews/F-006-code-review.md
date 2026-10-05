## Code Review Report: F-006 S-Shot macOS 截圖 App MVP (feat/sshot-mvp)

**Decision**: Conditional Pass(0 Blocker;4 Warning 需於合併前修正或明確登記為 open item)

審查範圍:Sources/、Tests/、Package.swift、scripts/build-app.sh(不含 harness 文件)。分支 feat/sshot-mvp(非 master)。
限制:系統整合層(SShotApp)未經手動執行,以下 SShotApp 問題皆來自靜態閱讀;標註 [UNCONFIRMED] 者需手動清單驗證。

---

### Blockers (must fix) 0 items
- [SCOPE] 檢查:diff 未實作 Non-Goals(錄影/GIF、文字與馬賽克、OCR、雲端、延時/捲動、開機自啟)任何一項。無命中。
- 機密:grep API_KEY/token/password/secret 於 Sources、build-app.sh 無命中;無網路程式碼 (NFR-3);無 debug print/NSLog。

### Warnings (strongly recommended) 4 items
1. **Sources/SShotApp/AnnotationWindow.swift:141-146 + AppDelegate.swift:68-72** 「完成」存檔失敗時使用者的標註遺失
   - 原因:finish(done:) 先呼叫 onDone 再無條件 window.close();coordinator.complete 丟錯後只跳 alert,視窗已關,截圖與標註無法重試(剪貼簿雖已複製,但檔案未存)。
   - 修正:onDone 改回傳 Bool/Result,成功才 close;失敗時保留視窗並顯示錯誤。
2. **Sources/SShotApp/HotkeyManager.swift:36-38** RegisterEventHotKey 的回傳狀態被靜默吞掉
   - 原因:重複組合(設定允許,見 Settings.swift duplicates 只提示不阻擋)或被佔用時註冊失敗,使用者無任何回饋,違反 judgment-rubrics §5.4(no silent swallow)。
   - 修正:register 回傳失敗的 [CaptureMode],AppDelegate/設定頁顯示「快捷鍵註冊失敗」。
3. **Sources/SShotApp/SCKEngine.swift:76 與 Package.swift:15** (a) SystemClipboard 以 `try?` 吞編碼錯誤,Done 時剪貼簿可能靜默無內容;(b) SShotApp 被降為 `.swiftLanguageMode(.v5)`,與 CLAUDE.md 宣稱的 Swift 6 不符
   - 驗證:我在 scratchpad 複本改為 v6 後 `swift build --product SShotApp` 失敗(HotkeyManager.swift:16 `static let shared` non-Sendable;SCKEngine.swift:12-22 跨 actor 傳遞 NSScreen/OverlayController 亦屬同類風險,被首個錯誤遮蔽未能完整列出)。
   - 修正:(a) Clipboard.copy 改為 throws 或回傳 Bool,Coordinator 回報失敗;改寫 NSImage/TIFF+PNG 兩種型別以提高相容性。(b) 將 HotkeyManager 標 @MainActor、SCKEngine 內只跨 actor 傳遞 CGDirectDisplayID/CGFloat 而非 NSScreen;或在 TECHNICAL-REFERENCE 與 ExecPlan Decision Log 記錄「App 層暫用 Swift 5 mode」並開 follow-up。
4. **Sources/SShotCore/Annotation.swift:86 + SShotApp/AnnotationWindow.swift:66** Retina 線寬/尺寸語意不一致 (FR-8, FR-14)
   - 原因:Spec 稱線寬為 2/4/8 **pt**,但 renderer 以影像**像素**繪製;2x 螢幕上 4pt 實際只有 2pt 視覺粗細,箭頭頭長 (max(12, w*4)) 同理。
   - 修正:render 增加 `scale` 參數(預設 1),Done 與預覽皆傳入截圖時的 backingScaleFactor 乘以 lineWidth;補測試 (scale=2 時線寬像素加倍)。若決定以像素為單位,則更正 Spec FR-8 用語。

### Suggestions (optional) 7 items
1. **AppDelegate.swift:67** showAnnotator 用「完成時」滑鼠所在螢幕的 scale,應使用擷取當下 scale(由 engine 隨影像回傳)。滑鼠在擷取後移到不同 scale 的螢幕會導致預覽大小錯誤。
2. **SCKEngine.swift:38-39** 視窗尺寸 `Int(w.frame.width * scale)` 截斷小數,且 scale 取自滑鼠所在螢幕而非視窗所在螢幕;建議 `.rounded(.up)` 並用視窗所在顯示器 scale。
3. **Overlay.swift:14-22 / SCKEngine.swift:12** 覆蓋層只涵蓋滑鼠所在螢幕,多螢幕下無法跨螢幕選區;符合 FR-2 字面但請在手動清單註明為已知限制。
4. **AnnotationWindow.swift:45** draw() 每次拖曳都重新合成整張全解析度影像(4K/5K 可能卡頓);建議預覽僅繪製底圖後再即時疊加現有標註的 CGContext 繪製。
5. **AnnotationWindow.swift** 標註視窗沒有 Esc 取消;建議 cancelOperation(_:) 對應「取消」(語意仍是不產生任何輸出,目前關閉鈕行為正確)。
6. **SettingsWindow.swift:40** 錄製快捷鍵時,若該組合已被 Carbon 全域註冊,local monitor 收不到事件(無法改回同一組合);建議錄製期間暫時 unregister。
7. **Tests/** 缺口:SelectionGeometry 負座標/空交集裁切、FileNamer 的 (3) 以上與跨副檔名、SettingsStore 損毀資料回退預設、AnnotationRenderer 的 scale 行為;ScreenshotSaver 寫檔失敗路徑未測。

### Praise
- 系統能力以協定抽象 + Fake,CaptureCoordinator 的「取消不產生輸出」「完成 = 剪貼簿 + 存檔」均有測試 (testCancelProducesNothing / testCompleteCopiesAndSaves)。
- 座標處理正確:OverlayView isFlipped 與 CGDisplayBounds 全域左上原點一致,區域裁切用 pixelRect(外擴取整)+clipped 於實際像素尺寸;註冊 hotkey 前先 Unregister 舊 ref 無洩漏,EventHandler 僅安裝一次。
- 檔名衝突邏輯 (2)(3) 迴圈正確、同秒不覆寫有測試;擷取前 orderOut 覆蓋層並延遲 150ms,避免遮罩入鏡。
- 權限流程:preflight → throw permissionDenied → CGRequestScreenCaptureAccess + 引導視窗,且 ad-hoc 簽署說明清楚。
- 無機密、無網路、無遺留 debug 輸出;commit 為 type(scope) 且原子。

### Documentation Sync
- ExecPlan Progress Log 尚未記錄 code review;Warning 3(b) 的 Swift 5 mode 決策應補入 Decision Log。TECHNICAL-REFERENCE 未逐段核對 (SUGGESTION)。

### Verification Results
| Check | Result | Output |
|---|---|---|
| swift build | PASS | `Build complete! (0.16秒)` |
| swift test | PASS | `Executed 32 tests, with 0 failures (0 unexpected)` |
| acceptance-run | PASS | `Summary: 3 total, 3 pass, 0 fail, 0 skip`(build/test/negative 皆 PASS) |
| Swift 6 mode 試編 SShotApp(複本,未動原檔) | FAIL | `HotkeyManager.swift:16:16 error: static property 'shared' is not concurrency-safe` |
| Lint | N/A | 專案無 lint 設定 |
| 手動清單 (MANUAL-CHECKLIST) | 未執行 | 需人工 |

[HANDOFF: tech-lead]
