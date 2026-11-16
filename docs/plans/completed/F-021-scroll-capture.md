# ExecPlan: F-021 — 捲動截圖第 1 階段(手動往下捲、捲軸排除、固定標頭、高度上限)

| Field | Value |
|------|-----|
| Status | done |
| Owner Agent | tech-lead |
| Branch | feat/f021-scroll-capture(從 feat/wave1-integration be508c0 切出,疊在未合併的整合分支上,見 §3) |
| Created | 2026-11-04 |
| Last Updated | 2026-11-16 |
| Linked PR | 待定 |

## 1. Goal
使用者選一個區域,自己用滑鼠滾輪或觸控板往下捲,S-Shot 持續擷取並把新出現的內容接成一張長圖;完成後這張長圖和一般截圖一樣進入預覽卡片、剪貼簿與標註流程。

可量測成果:
- FR-69 觸發:選單「捲動截圖」與設定「快捷鍵」分頁的「捲動截圖」列(預設不設);與截圖、錄影快捷鍵互相重複時雙向提示;與截圖、錄影、選取覆蓋層互斥。
- FR-70 選取與捲動:即時畫面選區(規則同 FR-41 的區域錄影);確認後選區外有外框、附近有控制面板(高度、狀態、完成、取消);外框與面板以外的滑鼠與滾輪照常傳給底下的 App;再按快捷鍵完成、Esc 取消(DEC-2);S-Shot 的視窗與游標不入鏡。
- FR-71 拼接:`SShotCore` 純函式算出相鄰兩張的垂直位移,只接新出現的列;排除右側捲軸條;頂端固定標頭只出現一次;沒動或往上捲不加入;對不上時提示並暫停接圖。以合成影像測試:由一張長的合成頁面裁出的連續畫面(含固定標頭、變動捲軸條、雜訊)拼回後與原頁面**逐像素相同**。
- FR-72 上限與結束:高度上限 30,000 像素(DEC-6 依探測可能調降),到達時自動完成並提示;取消不輸出;沒捲動時輸出等同區域截圖;擷取失敗時提示並結束。
- FR-73 輸出:沿用 FR-25 / FR-36 / FR-38 / FR-60 與標註視窗;輸出為選區所在螢幕的實際像素。
- 效能:一對 1600 × 2000 像素畫面的比對,debug 組建 < 150 ms(`ScrollFrameMatcherTests` 的效能測試,上限寫死,用來擋下 O(高² × 寬) 這類量級錯誤);release 組建目標 < 30 ms,由步驟 3 以 scratch 執行檔實測並記入 §6(`swift test -c release` 無法使用:既有測試依賴只在 DEBUG 編譯的掛鉤,例如 `RecordingEditorWindow.simulateTrim`)。
- 既有測試不改期望值且全綠;§5 acceptance 全 PASS;MANUAL-CHECKLIST 新增 #F21-* 經使用者實機確認;fresh-context code-reviewer 無 Blocker。

Non-Goals / Out of Scope(Spec v1.7 §5 保留給第 2、3 階段):
- 自動捲動(需要「輔助使用」權限)、往回捲超出重疊範圍後重新對齊、底部固定橫幅與固定側邊欄處理、影片與動畫區域整塊處理、跨螢幕捲動截圖、橫向捲動。
- 捲動中的縮圖預覽面板(DEC-8)。
- 新增任何套件相依;修改錄影功能的行為。

Clarify-first: 對象、成果、非目標、觸發四欄由 2026-11-04 的研究報告與使用者回覆提供;開放的產品問題列為 DEC-1~9 待核准時裁決。
Scope Baseline v1: target user=要擷取超過一個畫面長度內容(網頁、文件、聊天紀錄)的 S-Shot 使用者 / success metric=見 §1 可量測成果 / trigger condition=選單「捲動截圖」或捲動截圖快捷鍵 / confirmation source=使用者 2026-11-04 原話「研究如何長截圖」與「要做,先改 Spec 寫第 1 階段 ExecPlan」,以及研究報告中提出的第 1 階段範圍(只支援手動、只往下捲;逐列比對加上排除捲軸;固定標頭只出現一次;設高度上限;完成後進到原本的標註流程)。
Scope Baseline v1 附帶的 Spec 變更(已先行提交 f3e49ff,依使用者「先改 Spec」):Spec v1.7,新增 §3.8 FR-69~73,FR-4 / FR-5 修訂,§5「捲動截圖」改為只排除第 2、3 階段的項目,§6 補測試策略。DEC 裁決若與 Spec 草稿不同(DEC-2、DEC-6、DEC-9),核准後在步驟 1 一併修 Spec。

## 2. Context
- 技術文件:`agent_docs/TECHNICAL-REFERENCE.md`;Spec v1.7 §3.6(錄影選區規則)、§3.8、§5。
- 現況(2026-11-04 讀碼確認):
  - 擷取:`SCKEngine.swift` 以 `SCScreenshotManager.captureImage` 截圖(`showsCursor = false`);沒有持續擷取畫面的程式。錄影的 `ScreenRecorder.swift`(`SShotRecord`)用 `SCStream`、`sourceRect`、`kCVPixelFormatType_32BGRA`,並排除自家 App 的視窗;它寫進 `SCRecordingOutput`,拿不到單張影格,不能直接沿用,但濾鏡與排除視窗的做法可以照搬。
  - 選區:`RecordingFlow.selectRegionAndRecord` 以 `OverlayController.run(mode: .region, displays:)` 搭配空的 `frozen`,得到即時畫面選區,再以 `RecordingRegion.target(for:in:)` 夾到單一螢幕。捲動截圖沿用覆蓋層與「選哪個螢幕」的規則,但**不能**沿用 `RecordingRegion.target`:它為了 H.264 把像素寬高往下取偶數、原點也不對齊像素格線(`RecordingRegion.swift:32-38`),而區域截圖是往外對齊像素格(`GeometryAndNaming.swift`、`Selection.swift` 的 pixelRect)。捲動截圖要新增一個選螢幕規則相同、但像素對齊方式與區域截圖相同的函式(步驟 5)。
  - 外框與面板:`RecordingIndicator`(`SShotRecord`,public,`ignoresMouseEvents = true`)可直接沿用為選區外框;`RecordingControlsLayout.frame`(`SShotRecordCore`,public)可沿用來放面板;`RecordingControlBar` 的文字與按鈕是錄影專用,面板另做,版面寫法照 e1aee40 的修正(stack view 以 constraints 釘住四邊)。
  - 快捷鍵:`Settings.hotkeys` 是 `[CaptureMode: Hotkey]`,`HotkeyRegistry` 以 `CaptureMode.allCases` 的順序當 Carbon id;錄影快捷鍵另以 `HotkeyManager.applyRecording` 的獨立 id 註冊(`suspend` / `resume` 也一併處理)。DEC-1 建議照錄影的方式另加。
  - 互斥:`AppDelegate.startCapture`(延遲截圖也經過這裡)以 `capturing` 與 `recording.isSelecting` 擋住重入;`toggleRecording` 與 `recordFullScreenFromMenu` 在截圖覆蓋層顯示時不開始。
  - 設定接線:`AppDelegate` 在設定變更時只重新套用錄影快捷鍵(`AppDelegate.swift:214-223`);`SettingsModel.commit()` 只複製列出的欄位(`SettingsWindow.swift:105-119`);截圖列與錄影列的重複提示只看 `HotkeyConflicts` / `RecordingHotkeyConflicts`(`SettingsWindow.swift:279-302`)。新快捷鍵三處都要接。
  - 快捷鍵測試:`HotkeyManager` 在 `SShotApp`,這個 target 沒有測試;`SShotCore` 的 `HotkeyRegistry` 透過 `HotkeyBackend` 介面(`HotkeyRegistry.swift:4-8`)可以接假的 backend 測試。
  - 輸出:截圖結果是 `CapturedImage(image:scale:)`(`Coordinator.swift`);音效、跳過標註、`addCard` 寫在 `startCapture` 內(`AppDelegate.swift:241-243`),`addCard` 會在主執行緒同步做 PNG 編碼並複製到剪貼簿(`AppDelegate.swift:267-272`)。捲動截圖要先把這段抽成不改行為的 `deliver(_:)`,再讓兩邊共用。
  - 不入鏡範圍:截圖只排除預覽卡片(`SCKEngine.swift:110-112`),捲動截圖排除所有 S-Shot 視窗(外框、面板、釘選圖片、卡片、HUD),所以選區內有釘選圖片時兩者輸出不同。
  - `SShotCore` 已 import CoreGraphics(16 個檔案),比對與拼接放這裡不違反模組規則。
- 參考(只看做法,不複製程式碼,macshot 為 GPLv3):macshot 約 2,600 行捲動截圖程式。值得借鏡的教訓:
  1. 早期用 Vision 整張對齊,遇到固定導覽列、半透明模糊會判成「沒動」,後來改成只比對會捲動的欄位與列(DEC-3)。
  2. 逐列讀像素必須用影像自己的 `bytesPerRow`,不能用寬 × 4;位元組順序依 `bitmapInfo`。本計畫以「先畫進格式已知的 CGContext」避開這一類錯誤。
  3. 滑鼠滾輪一次跳很多,擷取間隔太長會超出重疊範圍而對不上;捲動時要持續擷取。
  4. 右側捲軸條會跟著變,必須排除,否則會把位移拉偏。
  5. 控制面板不能搶走被擷取視窗的焦點;選取覆蓋層要在捲動前完全收起,否則滾輪被攔下。
  6. macOS 15 起 `CGWindowListCreateImage` 不能用(macshot 最低支援 12.3 才能用),S-Shot 只能用 ScreenCaptureKit。
- 技術探測待做(步驟 2,實測不憑推測,結果寫入 §7):
  1. Carbon `RegisterEventHotKey` 能否註冊無修飾鍵的 Esc,註冊期間其他 App 是否收不到 Esc,解除後是否恢復(決定 DEC-2)。
  2. `SCStream`(`sourceRect`、20 fps、BGRA、排除自家視窗)的首張影格延遲與實際間隔;影格色彩是否與同區域的 `SCScreenshotManager` 截圖逐像素一致(FR-73 的「不重新取樣」與色彩一致;不一致時找出要對齊的 `SCStreamConfiguration` 色彩設定)。
  3. 用最寬的實際選區量大圖:3456 × 30,000(Retina 內建螢幕全寬)與 5120 × 30,000(5K)像素,BGRA 約 415~614 MB,`makeImage` 時可能再複製一份。量測:拼接器記憶體峰值、`makeImage` 時間、`addCard` 在主執行緒的 PNG 編碼與剪貼簿時間、存檔時間、標註視窗開啟時間與縮放 / 平移是否順暢(決定 DEC-6)。
  4. 覆蓋層收起、`RecordingIndicator` 外框顯示時,觸控板與滑鼠滾輪能否正常捲動選區內的 Safari 與 Finder 視窗;面板按鈕按下時,底下 App 是否保持在前景。

## 3. Constraints
- INV-GIT-001/002:commit 前 `git branch --show-current`,不得在 master 上 commit。
- INV-GIT-005 偏離(已知):`verify-branch-base.py` 判定本分支疊在 `feat/feature-backlog` / `feat/wave1-integration` 上而 FAIL。理由:Spec v1.6 與 BACKLOG 只存在於尚未合併的整合分支,從 master 切出會讓 Spec 版本與 FR 編號衝突。處理:整合分支合進 master 後,以 `git rebase --onto origin/master feat/wave1-integration feat/f021-scroll-capture` 重新接到 master 並重跑檢查,通過後才開 PR。
- 模組:比對、拼接、狀態機、快捷鍵衝突等純邏輯放 `SShotCore`(可用 CoreGraphics,不得 import AppKit / ScreenCaptureKit);`SShotCore` 不得 import 錄影模組;`SShotRecordCore` 不得 import AppKit / AVFoundation / ScreenCaptureKit(F-013 規則不變)。串流、面板、流程放 `SShotApp`;沿用 `SShotRecord` 的 `RecordingIndicator` 只讀不改。
- TDD:比對、拼接、狀態機、設定解碼與衝突都先寫會失敗的測試;不為了通過而改既有期望值。
- UI 字串:en 與 zh-Hant `.strings` 的 key 一致、格式參數一致(`LocalizationTests`);Swift 原始碼不得有中文字串常值;英文在面板與設定列中不被截斷(F-014 W1~W3)。
- 權限:只用既有的螢幕錄製權限;不新增輔助使用、輸入監控或任何新的 TCC 權限;不送出合成事件。
- NFR-3:不上網。NFR-2:不影響截圖快捷鍵到選取介面出現的時間(捲動截圖不在截圖路徑上加任何工作)。
- 記憶體:拼接中只保留「長圖本體 + 上一張參考影格」,不保存所有影格;長圖緩衝依上限一次配置(或以固定大小的區塊成長),不逐次重新配置整張;到達上限即停止。
- 不新增套件相依;最低系統 macOS 15 不變;`CLAUDE.md`(Red tier)不修改。
- 受影響模組:`SShotCore`(新增檔案、`Settings.swift` 加欄位)、`SShotApp`(新增流程、串流、面板;`AppDelegate`、`HotkeyManager`、`SettingsWindow` 小幅修改;語系檔)、文件。

## 4. Step-by-step Plan
1. [x] 使用者核准本 ExecPlan(含 DEC-1~9 裁決);DEC 裁決與 Spec 草稿不同時修 Spec;在主 checkout 的 `state/feature-list.json` 新增 F-021(該檔被 gitignore,worktree 內的修改不會保留);確認 baseline `swift build && swift test` 全綠並記錄測試數量
2. [x] 技術探測 §2 的 1~4(scratch 小專案或暫時的手動測試,不進 repo),結果與據此決定的 DEC-2、DEC-6 寫入 §7;探測 2 若色彩不一致且無法以設定對齊,停下來回報 → commit `docs(plan): record F-021 probes`
3. [x] TDD `SShotCore` 比對:`ScrollFrame`(把 CGImage 畫進固定格式的灰階 CGContext,取樣固定欄數,保留原始影像供拼接)、`ScrollFrameMatcher.match(previous:current:) -> ScrollMatch?`(右側捲軸條偵測,寬度上限約 24 pt 的像素數;頂端固定標頭列數;位移搜尋先以列雜湊找候選、再以取樣差值驗證;回傳位移、標頭列數、捲軸寬度、信心;空白畫面、重疊太少、多個位移一樣好時回 nil)。合成資料:由程式產生的「長頁面」(有文字狀條紋、區塊與漸層,無重複週期),裁出連續畫面,可疊加固定標頭、變動捲軸條、±2 的雜訊。測試涵蓋:位移 0 / 1 / 接近畫面高度減重疊下限、往上捲(負位移)、固定標頭、捲軸條、雜訊、空白頁、重複圖樣(應回 nil 而非亂猜)、RGBA 與 BGRA 兩種輸入、`bytesPerRow` 有補齊的輸入;效能測試(1600 × 2000 一對,取 5 次的中位數,debug < 150 ms;另以 scratch 執行檔量 release 數字記入 §6)→ `Sources/SShotCore/ScrollFrameMatcher.swift`、`Tests/SShotCoreTests/ScrollFrameMatcherTests.swift`、`Tests/SShotCoreTests/ScrollTestPages.swift`(合成資料)→ commit
4. [x] TDD `SShotCore` 拼接:`ScrollStitcher`(第一張整張放入;之後每張以 matcher 對上一次接上的參考畫面,位移 > 0 才把底部新列接上並更新參考;位移 ≤ 0 不加入;對不上回報 `.lost` 且不改參考;達到高度上限時截到上限並回報 `.reachedLimit`;`makeImage()` 產生與輸入相同色彩空間的 CGImage,只有一張時與第一張逐像素相同)。測試:多張合成畫面拼回後與原頁面對應範圍逐像素相同(含固定標頭只出現在最上方一次)、對不上後再對上能繼續、往上捲再往下捲不重複、上限截斷、色彩空間保留 → `Sources/SShotCore/ScrollStitcher.swift`、`Tests/SShotCoreTests/ScrollStitcherTests.swift` → commit
5. [x] TDD `SShotCore` 選區、設定、衝突、快捷鍵記帳與狀態機:`ScrollRegion.target(for:in:)`(選螢幕規則與 `RecordingRegion.target` 相同,像素對齊與區域截圖相同、不取偶數;測試對照 `RegionComposer` / pixelRect 的輸出尺寸與原點,含 1x、2x 與小數點座標);DEC-9 的最小尺寸判斷;`Settings` 新增 `scrollCaptureHotkey: Hotkey?`(DEC-1,`decodeIfPresent`,舊資料解碼為 nil,預設不設;「恢復預設」回到 nil);`ScrollHotkeyConflicts`(與三個截圖快捷鍵、錄影快捷鍵互相重複的提示,與系統截圖快捷鍵衝突的提示受 FR-53 開關控制;錄影快捷鍵以參數傳入,`SShotCore` 不認識錄影設定型別;若回傳本地化字串,`SShotCore` 的 en / zh-Hant 語系檔一併加 key);截圖與錄影衝突函式加上「與捲動截圖快捷鍵重複」的反向判斷;`ScrollHotkeyBook`(透過 `HotkeyBackend` 註冊捲動截圖快捷鍵與暫時的 Esc:Esc 只在 capturing 階段註冊、selecting 階段不註冊(覆蓋層自己處理 Esc);完成、取消、失敗、到達上限、權限收回五條結束路徑都解除;suspend / resume 時兩者的記帳正確;註冊失敗回報給呼叫端);`ScrollCaptureSession` 狀態機(idle → selecting → capturing → finishing → idle;selecting / capturing 時拒絕截圖、錄影與另一次捲動截圖;selecting 階段再按捲動截圖快捷鍵不做任何事(比照錄影 DEC-14);取消、完成、失敗、上限都回到 idle,不卡住)→ `Sources/SShotCore/Settings.swift`、新增 `Sources/SShotCore/ScrollCapture.swift`、`Tests/SShotCoreTests/ScrollCaptureTests.swift`、`SettingsTests`(只新增案例)→ commit
6. [x] App 串流與流程(FR-70、FR-72、FR-73):先把 `startCapture` 內的音效、跳過標註、`addCard` 抽成不改行為的 `deliver(_:)`(既有測試與手動回歸不變);`ScrollFrameSource`(`SCStream`,`sourceRect`、最多 20 fps、BGRA、`showsCursor = false`、色彩設定依探測 2、排除 S-Shot 視窗;外框與面板在串流開始前先顯示;影格在序列佇列上處理,處理中再來的影格只保留最新一張);`ScrollCaptureFlow`(即時選區 → `ScrollRegion.target` → DEC-9 最小尺寸 → 外框 + 面板 → 拼接 → 完成時組成 `CapturedImage` 交給 `deliver(_:)`;取消、失敗、上限、權限被收回都經過同一個結束函式並通知 `ScrollHotkeyBook`);`ScrollCapturePanel`(非啟用的浮動面板,高度、狀態、完成、取消;按鈕第一下就有作用;版面以 constraints 釘住);en / zh-Hant 語系 key → `Sources/SShotApp/ScrollFrameSource.swift`、`ScrollCaptureFlow.swift`、`ScrollCapturePanel.swift`、`AppDelegate.swift`(只抽出 `deliver`)、兩份 `Sources/SShotApp/Resources/*/Localizable.strings` → build/test 綠 → commit
7. [x] 快捷鍵與選單(FR-69、FR-70):`HotkeyManager` 以 `ScrollHotkeyBook` 註冊捲動截圖快捷鍵與暫時的 Esc(DEC-2),比照 `applyRecording` / `onRecordingUnavailable`(`HotkeyManager.swift:71-88`):註冊失敗以 HUD 提示(FR-5);`AppDelegate` 在截圖、錄影或捲動截圖快捷鍵任一改變時都重新套用捲動截圖快捷鍵並更新選單右側顯示;選單項目在三種截圖之後;互斥檢查加在 `startCapture`、`toggleRecording`、`recordFullScreenFromMenu` 與捲動截圖入口 → `Sources/SShotApp/HotkeyManager.swift`、`AppDelegate.swift`、語系檔 → build/test 綠 → commit
8. [x] 設定 UI(FR-69):「快捷鍵」分頁新增「捲動截圖」列與衝突提示;截圖列與錄影列也顯示「與捲動截圖快捷鍵重複」(雙向);`SettingsModel.commit()` 複製新欄位(否則不會儲存);「恢復預設快捷鍵」一併清除;`showsEveryWarning` 量尺寸的最壞情況頁面納入新列(中英文都不截斷)→ `Sources/SShotApp/SettingsWindow.swift`、語系檔 → commit
9. [x] 文件:`agent_docs/TECHNICAL-REFERENCE.md` 與 `_zh.md`(捲動截圖模組、比對方式、上限、互斥)、`docs/specs/MANUAL-CHECKLIST.md` 新增 #F21-1 起、`README.md` / `README_zh.md` 的功能清單 → commit
10. [x] build / test / 打包 `scripts/build-app.sh`;`python3 scripts/acceptance-run.py docs/plans/active/F-021-scroll-capture.md` 全 PASS;fresh-context code-reviewer 審查(比對正確性與邊界、記憶體上限、串流與面板的生命週期、Esc 註冊一定會解除、英文截斷);修正後複驗
11. [x] 使用者實機確認 MANUAL-CHECKLIST #F21-*;依 §3 rebase 到 master 並重跑 `verify-branch-base.py`;合併方式由使用者決定;結案時搬到 `completed/`

## 5. Verification Strategy
```acceptance
build: swift build
test: swift test
lint: python3 scripts/execplan-lint.py docs/plans/active/F-021-scroll-capture.md
isolation: sh -c 'test -d Sources/SShotCore && test -d Sources/SShotRecordCore && ! grep -rlE "import (AppKit|ScreenCaptureKit|SShotRecord|SShotRecordCore)" Sources/SShotCore && ! grep -rlE "import (AppKit|AVFoundation|ScreenCaptureKit)" Sources/SShotRecordCore'
no-cjk-literals: sh -c '! grep -rn --include="*.swift" "\"[^\"]*[一-龥]" Sources | grep -v "^[^:]*:[0-9]*:[[:space:]]*//" | grep -v "^Sources/SShotCore/ToolbarItems.swift:" | grep .'
matcher-tests: sh -c 'swift test --filter ScrollFrameMatcherTests 2>&1 | grep -qE "Executed [1-9][0-9]* tests?, with 0 failures"'
stitcher-tests: sh -c 'swift test --filter ScrollStitcherTests 2>&1 | grep -qE "Executed [1-9][0-9]* tests?, with 0 failures"'
session-tests: sh -c 'swift test --filter ScrollCaptureTests 2>&1 | grep -qE "Executed [1-9][0-9]* tests?, with 0 failures"'
spec-fr: sh -c 'for n in 69 70 71 72 73; do grep -q "FR-$n" docs/specs/SPEC-sshot.md || exit 1; done'
spec-nongoal: sh -c 'grep -A1 "^## 5" docs/specs/SPEC-sshot.md | grep -q "自動捲動"'
no-new-permissions: sh -c '! grep -rnE "CGEventPost|\.post\(tap|scrollWheelEvent2Source|tapCreate|CGEventTapCreate|CGRequestListenEventAccess|CGRequestPostEventAccess|IOHIDRequestAccess|AXIsProcessTrusted|AXUIElement|addGlobalMonitorForEvents" Sources | grep .'
no-unrequested-deps: sh -c 'git diff master -- Package.swift | grep -c "^[+-].*\.package(" | grep -qx 0'
```
- 測試過濾檢查要求至少執行 1 個測試且 0 失敗:`swift test --filter` 遇到不存在的類別名稱仍回 exit 0(2026-11-04 實測),不加這層會空轉通過。
- 比對與拼接的正確性以合成影像逐像素比對驗證(步驟 3、4),不靠人眼。
- 互斥與「不卡住」以 `ScrollCaptureTests` 的狀態機案例驗證;Esc 與快捷鍵的註冊 / 解除以 `ScrollHotkeyBook` 接假 backend 的測試驗證五條結束路徑與 suspend / resume,code review 另檢查 App 端每條結束路徑都經過同一個結束函式。
- Manual(寫入 MANUAL-CHECKLIST #F21-1 起):
  1. 選單與快捷鍵:選單出現「捲動截圖」;在設定指定快捷鍵後選單右側顯示;與區域截圖或錄影設成同一組時兩邊都提示;「恢復預設快捷鍵」清除它。
  2. Safari 開一篇長文章,選內文區域,用觸控板慢慢往下捲約 5 個畫面後按「完成」:長圖連續、沒有重複或缺列,網站頂端固定的導覽列只在最上方出現一次。
  3. 同上改用滑鼠滾輪快速捲:若跳太快,面板顯示「對不上,請往回捲一點」,往回捲一點後繼續接上,最終長圖沒有重複或缺列。
  4. Finder 清單視窗或「備忘錄」長筆記各捲一次:捲軸條沒有被接進長圖。
  5. 捲到一半按 Esc 或「取消」:沒有卡片、沒有剪貼簿變化;再按一次快捷鍵可以重新開始;Esc 在其他 App 恢復正常。
  6. 選完區域直接按「完成」不捲動:輸出與同一區域的區域截圖相同(尺寸、色彩);注意選區內不要有釘選圖片(捲動截圖會排除它,區域截圖不會)。
  7. 捲很長的頁面直到上限:自動完成並顯示 HUD;卡片可開啟標註視窗並順暢縮放。
  8. 捲動截圖進行中按區域截圖或錄影快捷鍵:不會開始;錄影中按捲動截圖快捷鍵:不會開始。
  9. 完成後依「完成後動作」輸出(含跳過標註);截圖音效開啟時播放一次;英文介面下面板與設定列不截斷,淺色 / 深色外觀都清楚。
  10. Retina 螢幕與非 Retina 外接螢幕各做一次:輸出像素為該螢幕實際像素。
  11. 很長的捲動截圖(長寬比約 1:20 以上)的預覽卡片縮圖完整不裁切、卡片高度在 100–160pt 內;複製到剪貼簿與存檔時介面不會卡住超過探測 3 記錄的時間。
  12. 捲動截圖快捷鍵設成被其他 App 佔用的組合:顯示註冊失敗的 HUD。
- 回歸抽測:三種截圖、區域錄影、F-017 的比例預設與吸附各一次;NFR-2 截圖選取出現速度與 master 比較無感差異。

### 風險與回復
| 風險 | 緩解 | 回復 |
|------|------|------|
| 真實網頁的比對錯誤率比合成資料高(字型反鋸齒、半透明導覽列) | 比對只用標頭以下、捲軸以左的區域;多個位移一樣好時寧可回 nil 讓使用者往回捲,不亂接;手動清單涵蓋 Safari / Finder / 備忘錄 | 比對演算法在步驟 3 獨立 commit,可單獨改寫;最壞情況退回「不支援的頁面提示」 |
| 滑鼠滾輪一次跳太多導致常常對不上 | 20 fps 持續擷取、只留最新影格;對不上時提示往回捲 | 調整擷取頻率或重疊下限(常數集中在 `ScrollCapture.swift`) |
| Esc 暫時註冊後沒解除,其他 App 收不到 Esc | 記帳放在 `SShotCore` 的 `ScrollHotkeyBook`,以假 backend 測五條結束路徑與 suspend / resume;App 端所有結束路徑經過同一個結束函式;code review 專項檢查 | DEC-2 退回 B(只用按鈕與快捷鍵),移除暫時註冊 |
| 長圖記憶體過高(5K 全寬 30,000 px 約 614 MB,`makeImage` 可能再複製一份)或標註視窗卡頓 | 探測 3 以最寬的實際寬度量;DEC-6 可改成以總像素數設上限;緩衝一次配置 | 上限常數一行修改並修 Spec |
| `addCard` 在主執行緒同步做 PNG 編碼與剪貼簿,大圖讓介面卡住 | 探測 3 量時間;超過 1 秒時在步驟 6 把編碼移到背景(不改截圖路徑的行為)或回報使用者 | 只動 `deliver` 內的編碼位置 |
| 捲動截圖快捷鍵註冊失敗沒提示,或改了其他快捷鍵後沒重新套用 | 步驟 7 比照錄影快捷鍵;手動 #12 | 步驟 7 獨立 commit |
| 串流影格色彩與截圖不同 | 探測 2 先比對並對齊設定 | 改用 `SCScreenshotManager` 逐張擷取(較慢,降低 fps) |
| 與 F-016 / F-018 / F-019 後續平行開發衝突 | 只在 `AppDelegate`、`HotkeyManager`、`SettingsWindow` 小幅新增;其餘為新檔案 | 各步驟獨立 commit |
整體回復:所有變更在 `feat/f021-scroll-capture`,未合併前不影響 master;合併後 revert 對應 commit 即可。唯一的資料格式變更是 `Settings` 多一個選填欄位,舊版讀到新資料會忽略該欄位(`Codable` 未知 key 不報錯),不需遷移。

## 6. Progress Log
- 2026-11-04: 步驟 2~9 完成後驗收:`python3 scripts/acceptance-run.py docs/plans/active/F-021-scroll-capture.md` 12/12 PASS;`swift test` SShotCoreTests 453、SShotRecordCoreTests 109、SShotRecordTests 50 全綠(baseline 401 / 109 / 50,新增 52 個,既有期望值未改);`scripts/build-app.sh` 成功(第一次在螢幕睡眠時 `codesign` 回 errSecInternalComponent,螢幕喚醒後重跑成功,以本機憑證簽章)。步驟 10(fresh-context 審查)與 11(使用者實機)未做。
- 2026-11-04: 步驟 9 完成:`agent_docs/TECHNICAL-REFERENCE.md` 與 `_zh.md` 同步更新(Spec v1.7、三個 SShotCore 檔案與三個 SShotApp 檔案的說明、`Settings` / `HotkeyConflicts` / `HotkeyManager` / `AppDelegate` 的 F-021 變更、捲動截圖流程圖、測試數量、第 1 階段限制與暫時 Esc、DEC-4 B 每張整螢幕截圖的成本);`docs/specs/MANUAL-CHECKLIST.md` 新增 #F21-1~#F21-14(含步驟 2 未能自動探測的項目:Esc 不傳給前景 App(#F21-5)、捲動中影格間隔(#F21-3)、5K 影格率(#F21-10)、標註視窗開啟與縮放(#F21-7)、覆蓋層收起後可捲動與面板不搶前景(#F21-2、#F21-4、#F21-13))與已知限制;`README.md` / `README_zh.md` 功能清單與快捷鍵表。`check-doc-refs.py` 唯一的 ERROR(`docs/learnings/ERRORS.md:45` 的 `build/S-Shot.app`)是既有的,打包後即存在,與本步驟無關。
- 2026-11-04: 步驟 8 完成:「快捷鍵」分頁在三種截圖之後新增「捲動截圖」列(`model.binding(\.scrollCaptureHotkey)`),提示依 `ScrollHotkeyConflicts`(與截圖重複 / 與錄影重複 / 系統衝突,後者受 FR-53 開關控制);截圖列由 `HotkeyConflicts` 的 `.duplicatesScrollCapture`、錄影列在既有判斷之後以 `ScrollHotkeyConflicts.isScrollHotkey` 顯示「與捲動截圖快捷鍵重複」(雙向);`SettingsModel.commit()` 複製 `scrollCaptureHotkey`;「恢復預設快捷鍵」一併清除;`showsEveryWarning` 量尺寸頁的每一列改用所有提示中量起來最寬的一句(新列也在內),中英文都不截斷。en / zh-Hant 新增 3 個 key。`swift build` 綠;測試 453 / 109 / 50 全綠。實際畫面與英文是否截斷待手動 #F21-1、#F21-9。
- 2026-11-04: 步驟 7 完成:`HotkeyManager` 以 `ScrollHotkeyBook`(id 101 / 102)註冊捲動截圖快捷鍵與暫時的 Esc:`applyScroll`、`syncScroll(phase)`、`suspend` / `resume` 一併處理(恢復失敗且屬新消息時 `onScrollUnavailable`),`fire` 依 `action(forID:)` 分派 `.toggle` / `.cancel`。`AppDelegate`:選單「捲動截圖」放在三種截圖之後(SF Symbol `scroll`,右側顯示快捷鍵);啟動時、截圖或捲動快捷鍵變更時(捲動快捷鍵本身變更才提示)、錄影快捷鍵變更時都重新套用捲動截圖快捷鍵;註冊失敗以 HUD 提示(FR-5);`scroll.onPhaseChange` 接到 `syncScroll`,`onCaptured` 接到 `deliver(_:)`(FR-73);互斥:`startCapture` 加 `!scroll.isBusy`,`toggleRecording` 開始時與 `recordFullScreenFromMenu` 都要求捲動截圖不在進行中,捲動截圖入口在截圖覆蓋層、錄影選取中或錄影中時不開始。en / zh-Hant 新增 2 個 key。`swift build` 綠;測試 453 / 109 / 50 全綠。
- 2026-11-04: 步驟 6 完成:`AppDelegate.startCapture` 的音效、跳過標註、`addCard` 抽成 `deliver(_:)`(內容與順序不變)。`ScrollFrameSource`(actor):DEC-4 B,每張影格是整個螢幕的 `SCScreenshotManager` 截圖(`showsCursor = false`、排除整個 S-Shot App,同錄影的濾鏡寫法),再以 `RegionComposer` 依區域截圖同一方式裁切,一張接一張、間隔至少 50 ms,拼接也在 actor 內做;每張之後在主執行緒更新面板;每張前檢查螢幕錄製權限,擷取失敗時權限已收回則回報 `.permissionRevoked`。`ScrollCaptureController`:即時選區 → `ScrollRegion.target` → DEC-9 最小尺寸(HUD 後取消)→ 先顯示 `RecordingIndicator` 外框與面板 → 拼接;完成、快捷鍵再按、上限、取消 / Esc、失敗、權限收回全部經過 `end(_:image:)`,它負責收起外框與面板、停止擷取、session 回 idle 並以 `onPhaseChange` 通知(步驟 7 接到 `ScrollHotkeyBook`);以 generation 擋掉前一次的遲到結果。`ScrollCapturePanel`:borderless 非啟用面板(不會成為 key,底下的 App 保持前景)、按鈕第一下就有作用、stack view 以 constraints 釘住四邊、狀態欄寬度取兩種狀態文字較長者(英文不截斷)。en / zh-Hant 新增 13 個 key。`swift build` 綠;測試 453 / 109 / 50 全綠(本步驟無新的 SShotCore 邏輯)。[偏離] 計畫的 `SCStream` 序列佇列「只留最新影格」改為逐張擷取的迴圈(DEC-4 B,見步驟 2),效果相同:不會積壓。
- 2026-11-04: 步驟 5 完成:新增 `Sources/SShotCore/ScrollCapture.swift`:`ScrollCaptureLimits`(30,000 px、50 ms)、`ScrollRegion.target`(選螢幕規則同錄影;像素為 `pixelRect` 往外對齊、不取偶數;回傳全域點座標 `rect` 與螢幕內像素 `pixelRect`)與 `isLargeEnough`(DEC-9:寬 ≥ 64、高 ≥ 120 像素)、`ScrollHotkeyConflicts`(回傳列舉,字串由 App 對應)、`ScrollCaptureSession`、`ScrollHotkeyBook`(Esc 是否註冊只由 `sync(phase)` 決定:只在 capturing 註冊;suspend 時兩者都放掉)。`Settings.scrollCaptureHotkey`(`decodeIfPresent`,壞資料與舊資料皆為 nil);`HotkeyConflicts.Warning` 新增 `.duplicatesScrollCapture`(排在截圖彼此重複之後、系統衝突之前;捲動快捷鍵未設時既有判斷不變)。20 個 `ScrollCaptureTests` 與 2 個 `AppPreferencesTests` 案例先因找不到型別 / 欄位而編譯失敗,實作後全過;SShotCoreTests 453(431 + 22)、SShotRecordCoreTests 109、SShotRecordTests 50 全綠。[偏離] 計畫寫的 `SettingsTests` 不存在,設定解碼的 2 個案例加在既有的 `AppPreferencesTests`(只新增案例)。[偏離] 新增的列舉值讓 `SettingsWindow` 的 switch 必須處理,所以本步驟先在 `SettingsWindow.warning(_:)` 加一行對應與 `hotkey.warning.duplicateScroll` 的 en / zh-Hant 字串(原屬步驟 8),否則無法編譯。
- 2026-11-04: 步驟 4 完成:`ScrollStitcher`(緩衝為一個依高度上限一次配置的 BGRA context,色彩空間取第一張;只保留長圖與一張參考影格;位移 > 0 才接底部新列並更新參考,≤ 0 回 `.unchanged`,對不上回 `.lost` 不改參考,到上限截斷並回 `.reachedLimit`;`makeImage()` 放掉 context 避免 copy-on-write 再多一份,並裁掉看過最寬的捲軸條)。12 個測試先因找不到型別而編譯失敗,實作後 12/12 通過(SShotCoreTests 431、SShotRecordCoreTests 109、SShotRecordTests 50 全綠):多張拼回與原頁面逐像素相同(含固定標頭只出現一次、往上捲再往下捲不重複、對不上後再對上、捲軸條不入圖、RGBA 輸入)、上限截斷、Display P3 色彩空間保留、只有一張時與第一張逐像素相同。
- 2026-11-04: 步驟 3 完成:`ScrollFrame`(灰階緩衝;取樣欄與列輪廓只在建立時算一次)與 `ScrollFrameMatcher`(固定標頭 = 頂端沒變的列;列輪廓排出候選位移,取樣像素先以 160 個探測列篩選、再以全部有資訊的列驗證;最好與次好(相差 ≥ 2 列)的吻合比例差不到 0.05 時回 nil;捲軸寬度 = 位移後右側上限內不跟著內容走的欄)。先寫的 18 個測試先因找不到型別而編譯失敗,實作後 18/18 通過;SShotCoreTests 419(401 + 18)、SShotRecordCoreTests 109、SShotRecordTests 50 全綠。效能:debug 中位數 72 ms(上限 150);release(scratch 套件複製 `ScrollFrameMatcher.swift`,`swift build -c release`,15 次)建立影格 + 比對中位數 2.0 ms、只比對 1.4 ms(目標 < 30 ms)。另以 scratch 隨機掃描 300 組(640 寬、雜訊 ±2,三分之一有固定標頭、一半有捲軸條,位移 -120~440)正確 291、錯誤 0、nil 8(皆為超出重疊下限的位移)。第一版 debug 261 ms,把取樣與列輪廓移到 `ScrollFrame` 建立時、改用指標迴圈、候選先以探測列篩選後降到 72 ms。
- 2026-11-04: 步驟 2 完成:探測結果與 DEC-2(A)、DEC-4(依條件改 B)、DEC-6(A,30,000 px)寫入 §7。[偏離] 步驟 6 的 `ScrollFrameSource` 改用 `SCScreenshotManager` 逐張擷取(DEC-4 B),不用 `SCStream`:串流影格與截圖約 6% 像素差 1,且所有設定都對不齊;B 與區域截圖逐像素相同。
- 2026-11-04: 步驟 1 完成:核准紀錄寫入 §7,DEC-9 寫入 Spec FR-70,主 checkout 的 feature-list 新增 F-021;baseline 測試 SShotCoreTests 401、SShotRecordCoreTests 109、SShotRecordTests 50,共 560 全綠。
- 2026-11-04: plan-reviewer CONDITIONAL PASS,7 項必改已修入:選區像素對齊改用新的 `ScrollRegion.target`(錄影的函式取偶數,已讀碼確認)、快捷鍵註冊失敗提示與重新套用(步驟 7)、設定 UI 的雙向提示 / `commit()` / 量尺寸頁(步驟 8)、Esc 記帳移到 `SShotCore` 可測、探測 3 改用最寬實際寬度並量剪貼簿與存檔、測試過濾檢查防空轉(已實測 `--filter` 不存在的名稱回 exit 0)、權限檢查擴充到 event tap / 輸入監控 / AX;建議項目採納:Spec §5 補「橫向捲動」、feature-list 在主 checkout 更新、抽出 `deliver(_:)`、互斥入口明列、步驟 6 拆成兩個 commit、效能取中位數、手動 #11 / #12、isolation 加目錄防護。
- 2026-11-04: Spec v1.7 草稿與 BACKLOG F-021 條目先行提交(f3e49ff,依使用者「先改 Spec」)。建立本計畫(草稿)。分支從 feat/wave1-integration be508c0 切出,`verify-branch-base.py` 依預期 FAIL(疊在整合分支上,見 §3)。尚未核准,未寫任何 Swift 程式碼。

- 2026-11-04: 步驟 10 fresh-context code-reviewer:PASS,0 Blocker(612 測試全綠;故意改壞拼接起始列後 ScrollStitcherTests 失敗 18 個,確認測試有效)。採納的建議:(1) 第一張影格擷取前就按「完成」時改為至少擷取一張再結束,否則違反 FR-72「沒捲動時輸出等同區域截圖」(`ScrollFrameSource.run` 迴圈條件);(2) 修正 `HotkeyManager.applyScroll` 對註冊順序的錯誤註解;(3) Esc 被其他 App 佔用時以 HUD 提示改按「取消」(新增 `hud.scroll.escapeUnavailable`);(6) zh-Hant `hud.scrollHotkeyUnavailable` 補句號。(4)(5) 記為已知限制寫入技術參考。未採納:選單標題在進行中改為「完成捲動截圖」(非 Spec 要求,留待使用者實機後決定)。修正後 build / test(453 / 109 / 50)與 acceptance-run 12/12 PASS。
- 2026-11-16: 使用者回報手動測試全部通過(原話「目前都ＯＫ」,範圍選「包含 F-015～F-021」);分支早已合併進 master;結案搬到 `docs/plans/completed/`(F-022 步驟 1)。

## 7. Decision Log
以下為提議時的選項;裁決見本節末的核准紀錄。
- DEC-1 快捷鍵怎麼存?選項:A) `Settings` 新增選填的 `scrollCaptureHotkey`,比照錄影快捷鍵以獨立 id 註冊,不動 `CaptureMode`;B) `CaptureMode` 新增 `.scroll`,沿用 `hotkeys` 字典。建議 A:`CaptureMode.allCases` 被選單、`HotkeyRegistry` 的 Carbon id 順序、`CaptureEngine.select` 等多處使用,加一個 case 會改變既有 id 並牽動截圖路徑;A 只新增、不改既有行為。
- DEC-2 Esc 怎麼取消?面板不會成為焦點,底下的 App 在前景,一般的按鍵事件收不到;全域鍵盤監聽需要輔助使用權限(排除)。選項:A) 捲動截圖期間暫時以 Carbon 註冊無修飾鍵的 Esc,結束時解除(這段期間其他 App 收不到 Esc);B) 不支援 Esc,只用面板的「取消」與快捷鍵「完成」。建議 A,依探測 1 決定;探測失敗則選 B 並修 FR-70。
- DEC-3 位移怎麼算?選項:A) 自寫逐列比對(`SShotCore` 純函式,排除捲軸與標頭,可用合成影像 TDD);B) Vision `VNTranslationalImageRegistrationRequest` 整張對齊。建議 A:macshot 從 B 改成類似 A 的經驗,而且 A 能寫出逐像素的測試;B 是黑盒,固定導覽列會把結果拉向「沒動」。
- DEC-4 畫面怎麼擷取?選項:A) `SCStream` 持續串流選區;B) `SCScreenshotManager` 逐張擷取。建議 A:有開發者回報高頻呼叫 B 會延遲累積;A 的排除視窗做法在錄影已驗證。若探測 2 顯示 A 的色彩無法與截圖一致,改 B。
- DEC-5 擷取頻率?選項:A) 最多 20 fps,處理不及時只留最新一張;B) 10 fps;C) 30 fps。建議 A:macshot 以 50 ms 間隔對付滑鼠滾輪的大跳躍;只留最新避免積壓。
- DEC-6 高度上限?選項:A) 30,000 像素(Spec 草稿);B) 20,000 像素;C) 以總像素數設上限(例如 1 億像素,窄選區可以更長、5K 全寬約 19,500 px);D) 依探測 3 的結果在 A~C 中決定。建議 D,預設 A:探測 3 顯示 5K 全寬下記憶體峰值超過 1.5 GB、標註視窗開啟超過 2 秒或縮放明顯卡頓時改 C 並修 Spec。
- DEC-7 只往下捲時,往上捲怎麼處理?選項:A) 不加入,參考畫面不變;回到原位後繼續接(在重疊範圍內往回捲不受影響,超出則顯示「對不上」);B) 往上捲就結束。建議 A(Spec FR-71 草稿即此)。
- DEC-8 捲動中要不要縮圖預覽?選項:A) 不要,面板只顯示高度與狀態;B) 面板旁加長圖縮圖。建議 A:第 1 階段先求拼接正確;預覽的版面與效能另案。
- DEC-9 選區太小怎麼辦?比對需要足夠的列數與欄數。選項:A) 選區高度小於 120 像素或寬度小於 64 像素時以 HUD 提示並取消;B) 不限制,對不上就提示。建議 A,並在 FR-70 補一句。
- 2026-11-04: plan-reviewer CONDITIONAL PASS,7 項必改已修入(205be16)。
- 2026-11-04: human approved(使用者選「全部照建議核准」與「暫時註冊 Esc」):DEC-1 A、DEC-2 A(探測 1 失敗則 B)、DEC-3 A、DEC-4 A、DEC-5 A、DEC-6 D(預設 30,000 px)、DEC-7 A、DEC-8 A、DEC-9 A。DEC-9 已寫入 Spec FR-70;DEC-2、DEC-6 待探測結果。
- 2026-11-04 步驟 2 探測結果(scratch 程式在 `/private/tmp/.../scratchpad/probes/`,不進 repo;機器:MacBook 內建 Retina 1728 × 1117 pt @2x,macOS 27.0.1):
  - 探測 1(Esc):Carbon `RegisterEventHotKey(53, 0)` 回 `noErr`(無修飾鍵可註冊);同一程序重複註冊回 -9878(`eventHotKeyExistsErr`),解除後可再註冊;連續 50 次註冊 / 解除 0 失敗。「註冊期間其他 App 收不到 Esc、解除後恢復」**未能自動探測**(需要送出合成按鍵,本專案禁止;也需要人看前景 App 的反應)→ 手動 MANUAL-CHECKLIST #F21-5。**DEC-2 定案 A**(暫時註冊 Esc)。
  - 探測 2(色彩):串流 `startCapture` 26~28 ms 回傳、首張影格 26~31 ms;靜止畫面時 SCStream 只在畫面變動時送影格(3 秒 2~3 張),捲動中的實際間隔**未能自動探測**(需要有人捲動)。串流影格與 `SCScreenshotManager` 截圖的色彩空間相同(皆為顯示器的 ICC「Color LCD」),但像素**不完全相同**:1201 × 800 區域約 6.2% 的像素有一個色版差 1(最大差 1,多為截圖比串流大 1,且同一個值在不同位置對應不同結果,不是查表差異)。試過且**都無法對齊**:`captureResolution = .best`、`colorSpaceName` = sRGB / Display P3(差更多)、`captureDynamicRange = .SDR`、`scalesToFit` / `preservesAspectRatio` 關閉、整個螢幕串流後再裁、10 位元 `l10r` 與半浮點 `RGhA` 格式自行四捨五入 / 截斷(差異仍是同樣的 145,621 個色版)。截圖本身:`pixelFormat` 設 BGRA 或 l10r、SDR 都與預設逐像素相同;連續 20 次全螢幕截圖 + 裁切逐像素相同,耗時中位數 25.8 ms(最小 24.1、最大 70.9)。(`SCStreamConfiguration.sourceRect` 用在截圖上會重新取樣,與整張截圖再裁切差到 241,不可用。)
  - **DEC-4 依核准的條件改 B**(DEC-4 原文「若探測 2 顯示 A 的色彩無法與截圖一致,改 B」):以 `SCScreenshotManager` 逐張擷取選區所在的整個螢幕再以 pixelRect 裁切,與區域截圖走同一條路徑,所以「沒捲動時輸出等同區域截圖」逐像素成立;擷取是一張接一張(上一張處理完才擷取下一張),最多 20 fps,天然只留最新一張(DEC-5 不變)。連續擷取補測(螢幕喚醒後):以 20 fps 節奏連續 120 張(6.4 秒)實得 18.8 fps,中位數 25.5 ms、p95 31.3、最大 70.8,前 20 張中位數 26.9、後 20 張 24.9,**沒有延遲累積**;串流 ±1 差異重測仍在(約 4.3% 色版)。5K 螢幕的單張耗時**未能自動探測**(本機只有內建螢幕)→ 手動 #F21-10 觀察。這不是「色彩無法一致」的停止條件:改 B 後色彩與截圖相同。
  - 探測 3(大圖,合成的類網頁內容,release 編譯):3456 × 30,000(103.7 M 像素,BGRA 396 MB):配置 2 ms、`makeImage` 1.6 ms(未複製)、PNG 編碼 574~604 ms(13.5 MB,編碼時 ImageIO 另複製一份,峰值 825 MB)、剪貼簿 `setData` 3 ms(私有 pasteboard,不動使用者的剪貼簿)、存檔 2 ms、縮圖 25 ms,峰值 839 MB。5120 × 30,000(153.6 M 像素,586 MB):`makeImage` 1.8 ms、PNG 825 ms(19.9 MB)、剪貼簿 3 ms、存檔 3 ms、縮圖 36 ms,**峰值 1,239 MB**。5120 × 19,531(1 億像素):PNG 576 ms、峰值 809 MB。標註視窗開啟時間與縮放 / 平移是否順暢**未能自動探測**(需要看 UI)→ 手動 #F21-7、#F21-11。
  - **DEC-6 定案 A(30,000 px)**:5K 全寬峰值 1.24 GB < 門檻 1.5 GB;主執行緒 PNG 編碼最壞 0.83 s < 1 s,`deliver` 的編碼位置不移(§5 風險表的條件未觸發)。若手動 #F21-7 發現標註視窗開啟超過 2 秒或縮放卡頓,再改 C 並修 Spec。拼接器 `makeImage` 後必須立刻放掉自己的 context,否則之後再寫入會觸發 copy-on-write 再多一份。
  - 探測 4(覆蓋層收起後能否捲動、面板是否搶前景)**未能自動探測**(需要人用觸控板捲 Safari / Finder)→ 手動 #F21-2、#F21-4;實作照 `RecordingIndicator`(`ignoresMouseEvents = true`)與非啟用面板,依建議預設進行。
- 計畫內已定案(不需裁決):新 FR 編號 FR-69~73;選區規則沿用 FR-41(單一螢幕);輸出為 `CapturedImage` 走既有截圖路徑;外框沿用 `RecordingIndicator`。

## 8. Open Questions
- Q2: 整合分支(feat/wave1-integration)何時合進 master,決定本分支何時能 rebase 並開 PR(§3)。

## 9. Handoff Manifest
- Next agent: tech-lead(待使用者核准後實作)
- Required reading before resuming: `CLAUDE.md`、本檔、`docs/specs/SPEC-sshot.md` §3.6 / §3.8 / §5、`agent_docs/TECHNICAL-REFERENCE.md`、`docs/plans/active/F-013-screen-recording.md`(模組隔離)與 `F-014-settings-i18n-appearance.md`(語系與英文寬度)、`Sources/SShotApp/RecordingFlow.swift`、`Sources/SShotApp/HotkeyManager.swift`、`Sources/SShotRecord/ScreenRecorder.swift`、`Sources/SShotRecord/RecordingIndicator.swift`、`Sources/SShotCore/Settings.swift`、`Sources/SShotCore/Coordinator.swift`
- Current state marker: [HANDOFF: impl-complete](步驟 2~9 完成,待步驟 10 fresh-context code-reviewer 與步驟 11 使用者實機)
