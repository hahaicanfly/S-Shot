## Code Review Report: F-008 batch 1 (3349cf6..HEAD, 7 commits)

**Decision**: Pass

### Blockers (must fix) 0 items
### Warnings (strongly recommended) 0 items

### Suggestions (optional) 5 items
1. **Sources/SShotApp/AppDelegate.swift relaunch()** 以 `sleep 1` 等待舊程序結束,屬時間假設;慢機器上新實例可能搶不到熱鍵(Carbon 註冊失敗,但會經 onFailure 回報)。可改為輪詢舊 pid 結束。非機械可驗證缺陷。路徑以 `$0` 傳入,無注入風險;`terminate` 在 `p.run()` 成功後才呼叫,順序正確。
2. **AppDelegate.swift showOutputHUD / modeName** 訊息選擇邏輯(copied/savedURL 決定文案)可下沉為 SShotCore 的純函式(例如 OutputResult.summary)以便測試;屬 DEC 核心原則的小幅偏離,內容極薄。
3. **AppDelegate.swift watchForPermission** 120 次逾時後無任何提示(靜默結束);Task 未於 relaunch/terminate 前取消(terminate 後無害)。可考慮逾時 HUD。
4. **AppDelegate.swift** CGPreflightScreenCaptureAccess 為 true 時 HUD 宣稱「已生效」,但 SCK 在部分 macOS 版本仍需重啟;文案與「重新啟動」按鈕並存,屬產品判斷,需手動驗證(已列 MANUAL-CHECKLIST)。
5. **Coverage** Coordinator.swift 87.5% 行覆蓋,未涵蓋行為 ScreenshotSaver 非 replacing 以外的少量分支;可補 `replacing` 因 folder/format 改變的測試(若尚無)。

### Spec/邏輯檢查結論
1. 預設 ⌥⇧3 全螢幕(keyCode 20)/⌥⇧4 區域(21)/視窗未指派;⌥⇧5(keyCode 23)以 `isReserved` 警告;清除(binding nil)與「恢復預設」存在;Settings 載入不覆寫既有儲存值(testStoredHotkeysAreNotOverwrittenByNewDefaults 通過,DEC-4);註冊失敗於 apply 與 resume 皆經 report() 回報。
2. HotkeyRegistry:id=allCases index+1;suspended 時 apply 僅記錄回傳 [];未 suspended 的 resume 為 no-op;registerDesired 先 releaseAll,被移除的熱鍵會釋放;mode(forID:) 對未指派模式回 nil。錄製流程 suspend→binding set→commit→apply(延後)→stop→resume 順序正確;SettingsWindow willClose 以 MainActor.assumeIsolated(queue: .main)作為備援,resume 具冪等性。
3. OutputSession:剪貼簿失敗→重試只複製、不再寫檔;存檔失敗→重試只存檔、不重複複製;標註改變→兩步驟失效並以 replacing 覆寫同一 URL 後重新複製;replacing 在資料夾或副檔名改變時改建新檔;`complete` 的 `savedURL!` 安全(存檔失敗必 throw,不會到達)。
4. PermissionWatcher:最多 maxAttempts 次探測、maxAttempts-1 次 sleep;sleep 拋出(取消)回 false;有測試。
5. HUD:Task 使用 [weak self],NSButton target 為 HUD.shared(單例,無循環);runAction 先取出 action 再 hide 後呼叫;hide 取消 hideTask;全部 @MainActor。
7. Swift 6 build 0 warning / 0 error(強制重編後 grep 結果為空)。Commit 皆為 type(scope) 格式、單一主題;逐一以讀 diff 抽查,未見跨 commit 的編譯斷點(未 checkout)。

### Verification Results
| 項目 | 結果 |
|---|---|
| `swift build`(touch 全部原始檔後重編) | PASS,warning/error grep 0 行 |
| `swift test --enable-code-coverage` | PASS:`Executed 62 tests, with 0 failures (0 unexpected)` |
| `python3 scripts/acceptance-run.py docs/plans/active/F-008-sshot-v1-1.md` | `Summary: 3 total, 3 pass, 0 fail, 0 skip` |
| SShotCore 覆蓋率(llvm-cov, Sources/SShotCore) | Lines 94.59%(296 行,漏 16);Functions 90.24%;Regions 89.76% |
| 逐檔行覆蓋 | HotkeyRegistry 100%、GeometryAndNaming 100%、Settings 97.87%、Annotation 93.83%、PermissionWatcher 91.67%、Coordinator 87.50% |

### Automated Check Results
- Lint: N/A(專案無 lint 指令)
- Build: PASS
- Tests: PASS (62 passed, 0 failed)
- 未驗證:文件同步(TECHNICAL-REFERENCE 是否更新)、App 層 GUI 行為(僅讀碼,需手動清單)。
