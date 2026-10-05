## Code Review Report: F-007 review follow-ups (60deca7..HEAD, feat/sshot-mvp)

**Decision**: Pass(0 Blocker / 0 Warning / 4 Suggestion)

範圍:`git diff 60deca7..HEAD -- Sources Tests Package.swift`(12 檔,11 commits)。SShotApp 層仍僅靜態審查,UI 行為需人工清單。

### Blockers (must fix) 0 items
- 機密/網路/debug 輸出:diff 無命中。Non-Goals 無越界。

### Warnings 0 items

### 逐項狀態
| 項目 | 狀態 | 證據 |
|---|---|---|
| W1 完成失敗保留視窗 | Fixed | AnnotationWindow.swift:21,159-166 onDone 回 Bool,失敗 `finished=false; return`;AppDelegate.swift:79-90 catch 回 false 並提示 |
| W2 快捷鍵註冊失敗回報 | Fixed | HotkeyManager.swift:26-47 回傳 failed;AppDelegate.swift:36-44 彈出提示 |
| W3a 剪貼簿錯誤 | Fixed | SCKEngine.swift:84-92 throws + setData 檢查;Coordinator.swift:83-92;測試 testClipboardFailureIsReportedAndFileStillSaved |
| W3b Swift 6 | Fixed | Package.swift:14 `.v6`;乾淨建置 0 errors / 0 warnings |
| W4 線寬依 scale | Fixed | Annotation.swift:72-111 (線寬與箭頭頭長 *scale);testLineWidthScalesWithBackingScale, testArrowHeadScalesWithScale, testCompleteScalesLineWidth |
| S1 scale 隨影像 | Fixed | Coordinator.swift:14-17 CapturedImage;SCKEngine.swift:19-39;AppDelegate.swift:68,79 |
| S2 視窗尺寸/scale | Fixed | SCKEngine.swift:36-42 以 display(for:) 選螢幕、pixelSize rounded(.up);GeometryAndNaming.swift:37-48 + 測試 |
| S4 增量重繪 | Fixed | AnnotationWindow.swift:7-26,55-64 快取 committed,draw 僅疊加 live stroke |
| S5 Esc 取消 | Fixed | AnnotationWindow.swift:136-137 keyCode 53 -> finish(done:false) |
| S6 錄製時暫停熱鍵 | Fixed | HotkeyManager.swift:51-59;SettingsWindow.swift:41,60,35 |
| S7 測試缺口 | Fixed | 新增 15 測試(負座標裁切、(3)+/跨副檔名、損毀設定、寫檔失敗、scale);47 tests 全綠。SCKEngine/UI 層未測(見 Suggestion 3) |

### 回歸檢查(皆未發現缺陷)
- finish() 重入:失敗時 finished 還原;Esc/取消 -> close -> windowWillClose 設 finished=true、移除 monitor、onClose;Done 成功路徑同。無重複輸出路徑。
- Hotkey 順序:recorder 先 `hotkey=`(commit->onChange->register(new),current 更新),後 stop()->resume() 重註冊 current(=新值),結果一致;Esc 取消則還原舊值。多列同時錄製時 suspend/resume 冪等。
- CanvasView 快取:init 以 base 建 committed;undo/redo/add 皆經 document.didSet 刷新;尺寸取 bounds.size 與 frame 一致。
- 座標:imagePoint 把 view 點轉為影像像素(:32-35);draw 以 bounds/base 縮放(flipped view 頂左原點與 renderer 一致);live 線寬 lineWidth*scale*(bounds/base),fit=1 時等於 lineWidth pt。draw() 內 save/restore 成對(Annotation.swift:88-90 defer)。
- Coordinator.complete:先剪貼簿(錯誤暫存)再存檔,存檔失敗優先拋出,剪貼簿錯誤於存檔後拋出;有測試。
- CapturedImage @unchecked Sendable:僅含不可變 CGImage 與 CGFloat,理由成立。`isolation: isolated (any Actor)? = #isolation` 用法正確,使非 Sendable coordinator 不跨 actor,Swift 6 編譯通過。
- SCWindow.frame 與 CGDisplayBounds 同為全域 Quartz 左上原點座標,比對正確(SCKEngine.swift:35)。

### Suggestions (optional) 4 items
1. **Coordinator.swift:83-92 + AppDelegate.swift:84** 剪貼簿失敗但檔案已存時仍回 false 讓視窗保留,提示「可重試」;重試會再存一份 `(2)` 檔。建議錯誤區分「已存檔、僅剪貼簿失敗」(關窗+提示)與「存檔失敗」(保留視窗),或在 Decision Log 登記為接受行為。
2. **SettingsWindow.swift:35** 錄製中直接關閉設定視窗時,`onDisappear` 是否觸發 [UNCONFIRMED:NSHostingView 於 window close 的 onDisappear 行為];若不觸發,熱鍵會維持暫停且 monitor 殘留。建議於 SettingsWindowController 的 NSWindowDelegate.windowWillClose 呼叫 HotkeyManager.shared.resume(),並加入人工清單「錄製中關窗後熱鍵仍可用」。
3. **SCKEngine / CanvasView / HotkeyManager** 無自動化測試(僅人工);W1/W2/S5/S6 迴歸依賴 MANUAL-CHECKLIST,請確認已列項並實跑。
4. **AppDelegate.swift:21 / SCKEngine.swift:82** 多餘空行(格式)。

### Documentation Sync
- F-006 Decision Log 已記錄 Swift 6 決策(plan:53);F-007 §1/§3/§5 與實作一致。SPEC 已於 47c9222 更新。

### Commit hygiene
11 commits 皆 type(scope) 格式、單一主題;4f31e5b 同時動 core+app+tests 屬同一功能原子。未逐 commit 重建(禁止 checkout),僅驗證 HEAD。

### Verification Results
| Check | Result | Output |
|---|---|---|
| swift build | PASS | `Build complete! (0.38秒)` |
| swift build 乾淨(scratchpad --scratch-path) | PASS | `grep -ci "warning:"` = `0`,0 errors |
| swift test | PASS | `Executed 47 tests, with 0 failures (0 unexpected)` |
| acceptance-run F-007 | PASS | `Summary: 3 total, 3 pass, 0 fail, 0 skip` |
| Lint | N/A | 專案無 lint 設定 |
| 手動清單 | 未執行 | 需人工 |

[HANDOFF: tech-lead]
