## Code Review Report: F-008 batch 3 (capture & output), 1626162..HEAD (9 commits)

**Decision**: Conditional Pass (0 Blocker, 2 Warning; 修正或明確接受 Warning 後可標示 review/PR-ready)

---

### Blockers (must fix) 0 items

無。

### Warnings (strongly recommended) 2 items
1. **Sources/SShotApp/SCKEngine.swift:38-41, 58** FrozenFrames 在「select 成功但 capture 從未被呼叫」時不會清除。
   - 證據:`frozen.store` 於 line 38;只有 line 40(取消)與 line 58(capture 的 `.region` 分支)呼叫 `take()`。若選區後 `Countdown.run` 的 sleep 拋出(Task 取消)或 coordinator 在 select 與 capture 之間拋錯,整組全顯示器全像素影像(5K 約數十 MB)會常駐到下一次區域截圖。下一次 `store` 會覆蓋,故不會誤用舊畫面(已確認無 stale-frame 誤用),屬記憶體殘留。
   - 建議:在 `Coordinator.capture` 的 select 成功後路徑加 `defer`/catch 通知 engine 丟棄(例如 `CaptureEngine.discard(_ target:)`),或 `FrozenFrames` 存入時間戳並在 `capture` 時超過數十秒即視為過期。
2. **Sources/SShotApp/Overlay.swift:47-51** 只有「滑鼠位於某螢幕 frame 內」的視窗會成為 key window;`NSMouseInRect(mouse, frame, false)` 排除上/右邊界,若游標恰在邊界(或所有 frame 都未命中)則沒有任何覆蓋視窗成為 key,Esc 失效(仍可右鍵取消)。
   - 建議:迴圈後若無 key window,對 `windows.first` 執行 `makeKeyAndOrderFront` 與 `makeFirstResponder`。

### Suggestions (optional) 6 items
1. **Overlay.swift:180-197** 放大鏡在螢幕邊緣時 `clipped` 使來源 rect 變小,卻仍拉伸到固定 128pt frame,邊緣處影像會失真/位移。可改為 clamp 來源原點使其維持固定尺寸。
2. **Overlay.swift:106** `OverlayView.controller` 為 `unowned`;`finish` 後 controller 於 `run` 返回即釋放,若系統仍把尾端事件(如 window 模式 mouseDown 後的 mouseUp)送給尚存的 view 會成為懸空參照。建議改 `weak`。
3. **SCKEngine.swift:76-78** 含陰影時以 `display scale` 乘 `filter.contentRect`,宜改用 `filter.pointPixelScale`(MANUAL-CHECKLIST #39 已標 UNCONFIRMED,需實機驗證)。
4. **AppDelegate.swift:75-95 / 118-120** 延時選單用 `tag = i*100 + seconds` 編碼並以陣列索引還原模式;此對應邏輯可下沉 SShotCore(例如 `DelayChoice` 型別 + 測試),符合 §3 核心原則。
5. **Tests/CoordinatorTests.swift** 缺:(a) Countdown 被取消(sleep 拋錯時不呼叫 tick(0));(b) OutputSession 在重試之間更換 `outputAction`(例如 copyAndSave 存檔失敗後改 copyOnly/saveOnly)。目前程式碼閱讀判斷行為正確(`copied`/`saveIsCurrent` 旗標與 action 獨立),但無測試保護。
6. **docs/specs/MANUAL-CHECKLIST.md #19** 引用 `GeometryAndNamingTests`,實際為檔名,類別名為 `SelectionGeometryTests`;建議改為類別名。其餘欄位引用的類別與方法皆存在(逐一 grep 驗證)。

### 逐項檢查結論(任務清單 1-10)
1. 座標:`global = local + display.bounds.origin`(Overlay.swift:125-128),view flipped,拖出視窗時 locationInWindow 仍相對起始視窗,正確;RegionComposer 來源以 per-display 像素裁切、目的地翻轉 y(Selection.swift:105-107),混合縮放取最大 scale,空隙為黑;sizeLabel 與 compose 使用同一 `pixelSize`,一致。通過。
2. SelectionStateMachine:mouseUp 無 anchor 回傳 nil、window 模式空白處點擊為 cancelled、`windows.first` 對應 CGWindowList 前到後順序,皆有測試。通過。
3. SCKEngine:取消路徑會 take();fresh 路徑丟棄舊 frames 重新擷取;`images.isEmpty` 回退;scale 以視窗主要所在顯示器決定;已移除 sleep,倒數 tick(0) 後直接擷取(覆蓋層早已在 select 結束時 orderOut)。僅 Warning 1。
4. OverlayController:`finish` 以 `continuation = nil` 保證只 resume 一次;windows 清空;無視窗時直接 `.cancelled`;tracking area 用 `.inVisibleRect`;cursor 重設。僅 Warning 2 與 Suggestion 1-2。
5. Countdown:tick(n…1) 後 tick(0);`isolation` 參數傳遞通過 Swift 6 編譯;AppDelegate 以 `defer` 在所有路徑(取消、錯誤、權限)還原選單圖示。通過。
6. OutputAction/OutputSession:重試語意維持;Settings 新欄位 decode 全部容錯且有測試(AnnotatorTests.testLegacySettingsStillLoad);SettingsView.commit 先 load 最新再只覆寫其編輯的欄位(含新增 3 欄,不含 annotation)。skip-annotation 失敗時開啟標註視窗重試。通過。
7. RecentCaptures:上限 5、去重、prune、選單每次開啟重建、`didOutput` 於兩條輸出路徑皆記錄。通過。
8. 開機自啟:requiresApproval 視為開啟並提示且提供前往系統設定按鈕;register/unregister 錯誤顯示於頁面;操作後重讀 status。通過。
9. 核心原則:App 層殘留可下沉邏輯僅 Suggestion 4。
10. Swift 6:touch 全部原始檔後重建,0 warning、0 error。commit 皆為 type(scope) 格式且單一主題。

### Verification Results
| 檢查 | 指令 | 實際輸出 |
|------|------|----------|
| Build | `swift build` | `Build complete! (1.63秒)`;touch 全部 Sources 後重建 grep warning/error:無輸出 |
| Tests | `swift test --enable-code-coverage` | `Executed 124 tests, with 0 failures (0 unexpected)` |
| Acceptance | `python3 scripts/acceptance-run.py docs/plans/active/F-008-sshot-v1-1.md` | `Summary: 3 total, 3 pass, 0 fail, 0 skip` |
| Doc refs | `python3 scripts/check-doc-refs.py` | `SUMMARY: 0 ERROR, 25 WARN (R1=5 R2=0 R3=19 R4=1) across 196 file(s)` |
| Core coverage | `llvm-cov report ... -ignore-filename-regex='Tests\|SShotApp'` | `TOTAL 436 regions 90.37% / 194 functions 91.75% / 760 lines 96.05%`(Selection.swift 100% lines、RecentCaptures.swift 100%、Coordinator.swift 89.11%) |

### Automated Check Results
- Lint: N/A(專案無 lint 指令;以 0 warning 編譯代替)
- Build: PASS
- Tests: PASS (124 passed, 0 failed)

[HANDOFF: implementer]

## Fix verification

- W1 已修復:`Coordinator.swift` 倒數 catch 路徑呼叫 `engine.discardSelection()` 後再 rethrow;`SCKEngine.swift:50` 實作為 `frozen.take()`;新測試 `testCancelledCountdownDiscardsSelectionAndSkipsCapture` 驗證 log 為 select, discard。其他路徑:delay==0 時 `capture(.region)` 於任何 throw 前先 `frozen.take()`(SCKEngine.swift:60);權限檢查在 select 之前;select 內 `captureDisplays` 丟錯發生在 `store` 之前;overlay 不回應 Task 取消(continuation 必回傳)。無殘留洩漏,僅「delay>0 且 select 後、倒數前」無其他 await 點。
- W2 已修復:`Overlay.swift` present() 以 `key == nil || 滑鼠在該螢幕` 選定鍵盤焦點視窗,迴圈後統一 activate/makeKey;無視窗則 finish(.cancelled)。
- 生命週期:修改前 controller 只被 `run` 的區域變數持有,最後使用在 await 之前,Swift 可提前釋放,unowned 視圖有 use-after-free 風險;修改後 window→view→controller 強參考,finish 以 `contentView = nil` + `windows.removeAll()` 斷環。finish 以 `guard continuation` 保證僅 resume 一次;resume 後 controller 於 run 返回後釋放。mouseUp→finish 中視圖被 contentView=nil 釋放時,AppKit 事件分派仍持有該視圖,且 `controller.up` 之後視圖不再存取 self,安全(此項為推論,未做執行期驗證)。
- 新測試 testActionChangedBetweenRetriesAddsOnlyMissingStep 正確。
- swift build 0 warning;swift test 126 通過 0 失敗;acceptance-run 3/3 PASS。結論:PASS。
