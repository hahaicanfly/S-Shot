# ExecPlan: F-021 — 捲動截圖第 1 階段(手動往下捲、捲軸排除、固定標頭、高度上限)

| Field | Value |
|------|-----|
| Status | draft |
| Owner Agent | tech-lead |
| Branch | feat/f021-scroll-capture(從 feat/wave1-integration be508c0 切出,疊在未合併的整合分支上,見 §3) |
| Created | 2026-11-04 |
| Last Updated | 2026-11-04 |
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
  - 選區:`RecordingFlow.selectRegionAndRecord` 以 `OverlayController.run(mode: .region, displays:)` 搭配空的 `frozen`,得到即時畫面選區,再以 `RecordingRegion.target(for:in:)` 夾到單一螢幕。捲動截圖沿用同一套。
  - 外框與面板:`RecordingIndicator`(`SShotRecord`,public,`ignoresMouseEvents = true`)可直接沿用為選區外框;`RecordingControlsLayout.frame`(`SShotRecordCore`,public)可沿用來放面板;`RecordingControlBar` 的文字與按鈕是錄影專用,面板另做,版面寫法照 e1aee40 的修正(stack view 以 constraints 釘住四邊)。
  - 快捷鍵:`Settings.hotkeys` 是 `[CaptureMode: Hotkey]`,`HotkeyRegistry` 以 `CaptureMode.allCases` 的順序當 Carbon id;錄影快捷鍵另以 `HotkeyManager.applyRecording` 的獨立 id 註冊(`suspend` / `resume` 也一併處理)。DEC-1 建議照錄影的方式另加。
  - 互斥:`AppDelegate.startCapture` 以 `capturing` 與 `recording.isSelecting` 擋住重入;`toggleRecording` 在截圖覆蓋層顯示時不開始。
  - 輸出:截圖結果是 `CapturedImage(image:scale:)`(`Coordinator.swift`),之後走 `outputDirectly` / `addCard` / 音效 / 剪貼簿。捲動截圖完成後組成 `CapturedImage` 交給同一條路。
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
  3. 標註視窗開啟 1600 × 30,000 像素影像:開啟時間、記憶體、縮放與平移是否順暢(決定 DEC-6)。
  4. 覆蓋層收起、`RecordingIndicator` 外框顯示時,觸控板與滑鼠滾輪能否正常捲動選區內的 Safari 與 Finder 視窗;面板按鈕按下時,底下 App 是否保持在前景。

## 3. Constraints
- INV-GIT-001/002:commit 前 `git branch --show-current`,不得在 master 上 commit。
- INV-GIT-005 偏離(已知):`verify-branch-base.py` 判定本分支疊在 `feat/feature-backlog` / `feat/wave1-integration` 上而 FAIL。理由:Spec v1.6 與 BACKLOG 只存在於尚未合併的整合分支,從 master 切出會讓 Spec 版本與 FR 編號衝突。處理:整合分支合進 master 後,以 `git rebase --onto origin/master feat/wave1-integration feat/f021-scroll-capture` 重新接到 master 並重跑檢查,通過後才開 PR。
- 模組:比對、拼接、狀態機、快捷鍵衝突等純邏輯放 `SShotCore`(可用 CoreGraphics,不得 import AppKit / ScreenCaptureKit);`SShotCore` 不得 import 錄影模組;`SShotRecordCore` 不得 import AppKit / AVFoundation / ScreenCaptureKit(F-013 規則不變)。串流、面板、流程放 `SShotApp`;沿用 `SShotRecord` 的 `RecordingIndicator` 只讀不改。
- TDD:比對、拼接、狀態機、設定解碼與衝突都先寫會失敗的測試;不為了通過而改既有期望值。
- UI 字串:en 與 zh-Hant `.strings` 的 key 一致、格式參數一致(`LocalizationTests`);Swift 原始碼不得有中文字串常值;英文在面板與設定列中不被截斷(F-014 W1~W3)。
- 權限:只用既有的螢幕錄製權限;不新增輔助使用、輸入監控或任何新的 TCC 權限;不送出合成事件。
- NFR-3:不上網。NFR-2:不影響截圖快捷鍵到選取介面出現的時間(捲動截圖不在截圖路徑上加任何工作)。
- 記憶體:拼接中只保留「長圖本體 + 上一張參考影格」,不保存所有影格;到達上限即停止。
- 不新增套件相依;最低系統 macOS 15 不變;`CLAUDE.md`(Red tier)不修改。
- 受影響模組:`SShotCore`(新增檔案、`Settings.swift` 加欄位)、`SShotApp`(新增流程、串流、面板;`AppDelegate`、`HotkeyManager`、`SettingsWindow` 小幅修改;語系檔)、文件。

## 4. Step-by-step Plan
1. [ ] 使用者核准本 ExecPlan(含 DEC-1~9 裁決);DEC 裁決與 Spec 草稿不同時修 Spec;`state/feature-list.json` 新增 F-021;確認 baseline `swift build && swift test` 全綠並記錄測試數量
2. [ ] 技術探測 §2 的 1~4(scratch 小專案或暫時的手動測試,不進 repo),結果與據此決定的 DEC-2、DEC-6 寫入 §7;探測 2 若色彩不一致且無法以設定對齊,停下來回報 → commit `docs(plan): record F-021 probes`
3. [ ] TDD `SShotCore` 比對:`ScrollFrame`(把 CGImage 畫進固定格式的灰階 CGContext,取樣固定欄數,保留原始影像供拼接)、`ScrollFrameMatcher.match(previous:current:) -> ScrollMatch?`(右側捲軸條偵測,寬度上限約 24 pt 的像素數;頂端固定標頭列數;位移搜尋先以列雜湊找候選、再以取樣差值驗證;回傳位移、標頭列數、捲軸寬度、信心;空白畫面、重疊太少、多個位移一樣好時回 nil)。合成資料:由程式產生的「長頁面」(有文字狀條紋、區塊與漸層,無重複週期),裁出連續畫面,可疊加固定標頭、變動捲軸條、±2 的雜訊。測試涵蓋:位移 0 / 1 / 接近畫面高度減重疊下限、往上捲(負位移)、固定標頭、捲軸條、雜訊、空白頁、重複圖樣(應回 nil 而非亂猜)、RGBA 與 BGRA 兩種輸入、`bytesPerRow` 有補齊的輸入;效能測試(1600 × 2000 一對,debug < 150 ms;另以 scratch 執行檔量 release 數字記入 §6)→ `Sources/SShotCore/ScrollFrameMatcher.swift`、`Tests/SShotCoreTests/ScrollFrameMatcherTests.swift`、`Tests/SShotCoreTests/ScrollTestPages.swift`(合成資料)→ commit
4. [ ] TDD `SShotCore` 拼接:`ScrollStitcher`(第一張整張放入;之後每張以 matcher 對上一次接上的參考畫面,位移 > 0 才把底部新列接上並更新參考;位移 ≤ 0 不加入;對不上回報 `.lost` 且不改參考;達到高度上限時截到上限並回報 `.reachedLimit`;`makeImage()` 產生與輸入相同色彩空間的 CGImage,只有一張時與第一張逐像素相同)。測試:多張合成畫面拼回後與原頁面對應範圍逐像素相同(含固定標頭只出現在最上方一次)、對不上後再對上能繼續、往上捲再往下捲不重複、上限截斷、色彩空間保留 → `Sources/SShotCore/ScrollStitcher.swift`、`Tests/SShotCoreTests/ScrollStitcherTests.swift` → commit
5. [ ] TDD `SShotCore` 設定、衝突與狀態機:`Settings` 新增 `scrollCaptureHotkey: Hotkey?`(DEC-1,`decodeIfPresent`,舊資料解碼為 nil,預設不設;「恢復預設」回到 nil);`ScrollHotkeyConflicts`(與三個截圖快捷鍵、錄影快捷鍵互相重複的提示,與系統截圖快捷鍵衝突的提示受 FR-53 開關控制);`ScrollCaptureSession` 狀態機(idle → selecting → capturing → finishing → idle;selecting / capturing 時拒絕截圖、錄影與另一次捲動截圖;取消、完成、失敗、上限都回到 idle,不卡住)→ `Sources/SShotCore/Settings.swift`、新增 `Sources/SShotCore/ScrollCapture.swift`、`Tests/SShotCoreTests/ScrollCaptureTests.swift`、`SettingsTests`(只新增案例)→ commit
6. [ ] App 流程(FR-69、FR-70、FR-72、FR-73):`ScrollFrameSource`(`SCStream`,`sourceRect`、最多 20 fps、BGRA、`showsCursor = false`、色彩設定依探測 2、排除 S-Shot 視窗;外框與面板在串流開始前先顯示;影格在序列佇列上處理,處理中再來的影格只保留最新一張);`ScrollCaptureFlow`(即時選區 → `RecordingRegion.target` 夾到單一螢幕 → 外框 + 面板 → 拼接 → 完成組成 `CapturedImage` 交給 `AppDelegate` 既有的截圖輸出路徑;取消、失敗、上限、權限被收回的處理);`ScrollCapturePanel`(非啟用的浮動面板,高度、狀態、完成、取消;按鈕第一下就有作用;版面以 constraints 釘住);Esc 依 DEC-2;`HotkeyManager` 加捲動截圖快捷鍵與暫時的 Esc(獨立 id,`suspend` / `resume` 一併處理);`AppDelegate` 選單項目(在三種截圖之後,右側顯示快捷鍵)與互斥檢查;en / zh-Hant 語系 key → `Sources/SShotApp/ScrollFrameSource.swift`、`ScrollCaptureFlow.swift`、`ScrollCapturePanel.swift`、`HotkeyManager.swift`、`AppDelegate.swift`、兩份 `Sources/SShotApp/Resources/*/Localizable.strings` → build/test 綠 → commit
7. [ ] 設定 UI(FR-69):「快捷鍵」分頁新增「捲動截圖」列與衝突提示;「恢復預設快捷鍵」一併清除;`SettingsTabsController.fixSize` 的最壞情況頁面納入新列(中英文都不截斷)→ `Sources/SShotApp/SettingsWindow.swift`、語系檔 → commit
8. [ ] 文件:`agent_docs/TECHNICAL-REFERENCE.md` 與 `_zh.md`(捲動截圖模組、比對方式、上限、互斥)、`docs/specs/MANUAL-CHECKLIST.md` 新增 #F21-1 起、`README.md` / `README_zh.md` 的功能清單 → commit
9. [ ] build / test / 打包 `scripts/build-app.sh`;`python3 scripts/acceptance-run.py docs/plans/active/F-021-scroll-capture.md` 全 PASS;fresh-context code-reviewer 審查(比對正確性與邊界、記憶體上限、串流與面板的生命週期、Esc 註冊一定會解除、英文截斷);修正後複驗
10. [ ] 使用者實機確認 MANUAL-CHECKLIST #F21-*;依 §3 rebase 到 master 並重跑 `verify-branch-base.py`;合併方式由使用者決定;結案時搬到 `completed/`

## 5. Verification Strategy
```acceptance
build: swift build
test: swift test
lint: python3 scripts/execplan-lint.py docs/plans/active/F-021-scroll-capture.md
isolation: sh -c '! grep -rlE "import (AppKit|ScreenCaptureKit|SShotRecord|SShotRecordCore)" Sources/SShotCore && ! grep -rlE "import (AppKit|AVFoundation|ScreenCaptureKit)" Sources/SShotRecordCore'
no-cjk-literals: sh -c '! grep -rn --include="*.swift" "\"[^\"]*[一-龥]" Sources | grep -v "^[^:]*:[0-9]*:[[:space:]]*//" | grep -v "^Sources/SShotCore/ToolbarItems.swift:" | grep .'
matcher-tests: swift test --filter ScrollFrameMatcherTests
stitcher-tests: swift test --filter ScrollStitcherTests
session-tests: swift test --filter ScrollCaptureTests
spec-fr: sh -c 'for n in 69 70 71 72 73; do grep -q "FR-$n" docs/specs/SPEC-sshot.md || exit 1; done'
spec-nongoal: sh -c 'grep -A1 "^## 5" docs/specs/SPEC-sshot.md | grep -q "自動捲動"'
no-new-permissions: sh -c '! grep -rnE "CGEventPost|\.post\(tap|scrollWheelEvent2Source|AXIsProcessTrusted|CGRequestPostEventAccess|addGlobalMonitorForEvents\(matching: *\.keyDown" Sources | grep .'
no-unrequested-deps: sh -c 'git diff master -- Package.swift | grep -c "^[+-].*\.package(" | grep -qx 0'
```
- 比對與拼接的正確性以合成影像逐像素比對驗證(步驟 3、4),不靠人眼。
- 互斥與「不卡住」以 `ScrollCaptureTests` 的狀態機案例驗證;Esc 註冊的解除在 code review 中逐一檢查每條結束路徑。
- Manual(寫入 MANUAL-CHECKLIST #F21-1 起):
  1. 選單與快捷鍵:選單出現「捲動截圖」;在設定指定快捷鍵後選單右側顯示;與區域截圖或錄影設成同一組時兩邊都提示;「恢復預設快捷鍵」清除它。
  2. Safari 開一篇長文章,選內文區域,用觸控板慢慢往下捲約 5 個畫面後按「完成」:長圖連續、沒有重複或缺列,網站頂端固定的導覽列只在最上方出現一次。
  3. 同上改用滑鼠滾輪快速捲:若跳太快,面板顯示「對不上,請往回捲一點」,往回捲一點後繼續接上,最終長圖沒有重複或缺列。
  4. Finder 清單視窗或「備忘錄」長筆記各捲一次:捲軸條沒有被接進長圖。
  5. 捲到一半按 Esc 或「取消」:沒有卡片、沒有剪貼簿變化;再按一次快捷鍵可以重新開始;Esc 在其他 App 恢復正常。
  6. 選完區域直接按「完成」不捲動:輸出與同一區域的區域截圖相同(尺寸、色彩)。
  7. 捲很長的頁面直到上限:自動完成並顯示 HUD;卡片可開啟標註視窗並順暢縮放。
  8. 捲動截圖進行中按區域截圖或錄影快捷鍵:不會開始;錄影中按捲動截圖快捷鍵:不會開始。
  9. 完成後依「完成後動作」輸出(含跳過標註);截圖音效開啟時播放一次;英文介面下面板與設定列不截斷,淺色 / 深色外觀都清楚。
  10. Retina 螢幕與非 Retina 外接螢幕各做一次:輸出像素為該螢幕實際像素。
- 回歸抽測:三種截圖、區域錄影、F-017 的比例預設與吸附各一次;NFR-2 截圖選取出現速度與 master 比較無感差異。

### 風險與回復
| 風險 | 緩解 | 回復 |
|------|------|------|
| 真實網頁的比對錯誤率比合成資料高(字型反鋸齒、半透明導覽列) | 比對只用標頭以下、捲軸以左的區域;多個位移一樣好時寧可回 nil 讓使用者往回捲,不亂接;手動清單涵蓋 Safari / Finder / 備忘錄 | 比對演算法在步驟 3 獨立 commit,可單獨改寫;最壞情況退回「不支援的頁面提示」 |
| 滑鼠滾輪一次跳太多導致常常對不上 | 20 fps 持續擷取、只留最新影格;對不上時提示往回捲 | 調整擷取頻率或重疊下限(常數集中在 `ScrollCapture.swift`) |
| Esc 暫時註冊後沒解除,其他 App 收不到 Esc | 註冊與解除集中在 `HotkeyManager`,所有結束路徑經過同一個 `finish`;code review 專項檢查 | DEC-2 退回 B(只用按鈕與快捷鍵),移除暫時註冊 |
| 30,000 像素長圖讓標註視窗卡頓或記憶體過高 | 探測 3 先量;不行就調低上限(DEC-6)並修 Spec | 上限常數一行修改 |
| 串流影格色彩與截圖不同 | 探測 2 先比對並對齊設定 | 改用 `SCScreenshotManager` 逐張擷取(較慢,降低 fps) |
| 與 F-016 / F-018 / F-019 後續平行開發衝突 | 只在 `AppDelegate`、`HotkeyManager`、`SettingsWindow` 小幅新增;其餘為新檔案 | 各步驟獨立 commit |
整體回復:所有變更在 `feat/f021-scroll-capture`,未合併前不影響 master;合併後 revert 對應 commit 即可。唯一的資料格式變更是 `Settings` 多一個選填欄位,舊版讀到新資料會忽略該欄位(`Codable` 未知 key 不報錯),不需遷移。

## 6. Progress Log
- 2026-11-04: Spec v1.7 草稿與 BACKLOG F-021 條目先行提交(f3e49ff,依使用者「先改 Spec」)。建立本計畫(草稿)。分支從 feat/wave1-integration be508c0 切出,`verify-branch-base.py` 依預期 FAIL(疊在整合分支上,見 §3)。尚未核准,未寫任何 Swift 程式碼。

## 7. Decision Log
以下皆為提議,待使用者核准本計畫時裁決。
- DEC-1 快捷鍵怎麼存?選項:A) `Settings` 新增選填的 `scrollCaptureHotkey`,比照錄影快捷鍵以獨立 id 註冊,不動 `CaptureMode`;B) `CaptureMode` 新增 `.scroll`,沿用 `hotkeys` 字典。建議 A:`CaptureMode.allCases` 被選單、`HotkeyRegistry` 的 Carbon id 順序、`CaptureEngine.select` 等多處使用,加一個 case 會改變既有 id 並牽動截圖路徑;A 只新增、不改既有行為。
- DEC-2 Esc 怎麼取消?面板不會成為焦點,底下的 App 在前景,一般的按鍵事件收不到;全域鍵盤監聽需要輔助使用權限(排除)。選項:A) 捲動截圖期間暫時以 Carbon 註冊無修飾鍵的 Esc,結束時解除(這段期間其他 App 收不到 Esc);B) 不支援 Esc,只用面板的「取消」與快捷鍵「完成」。建議 A,依探測 1 決定;探測失敗則選 B 並修 FR-70。
- DEC-3 位移怎麼算?選項:A) 自寫逐列比對(`SShotCore` 純函式,排除捲軸與標頭,可用合成影像 TDD);B) Vision `VNTranslationalImageRegistrationRequest` 整張對齊。建議 A:macshot 從 B 改成類似 A 的經驗,而且 A 能寫出逐像素的測試;B 是黑盒,固定導覽列會把結果拉向「沒動」。
- DEC-4 畫面怎麼擷取?選項:A) `SCStream` 持續串流選區;B) `SCScreenshotManager` 逐張擷取。建議 A:有開發者回報高頻呼叫 B 會延遲累積;A 的排除視窗做法在錄影已驗證。若探測 2 顯示 A 的色彩無法與截圖一致,改 B。
- DEC-5 擷取頻率?選項:A) 最多 20 fps,處理不及時只留最新一張;B) 10 fps;C) 30 fps。建議 A:macshot 以 50 ms 間隔對付滑鼠滾輪的大跳躍;只留最新避免積壓。
- DEC-6 高度上限?選項:A) 30,000 像素(Spec 草稿);B) 20,000 像素;C) 依探測 3 的結果決定。建議 C,預設 A:探測 3 顯示標註視窗在 30,000 像素下開啟超過 2 秒或縮放明顯卡頓時改 B 並修 Spec。
- DEC-7 只往下捲時,往上捲怎麼處理?選項:A) 不加入,參考畫面不變;回到原位後繼續接(在重疊範圍內往回捲不受影響,超出則顯示「對不上」);B) 往上捲就結束。建議 A(Spec FR-71 草稿即此)。
- DEC-8 捲動中要不要縮圖預覽?選項:A) 不要,面板只顯示高度與狀態;B) 面板旁加長圖縮圖。建議 A:第 1 階段先求拼接正確;預覽的版面與效能另案。
- DEC-9 選區太小怎麼辦?比對需要足夠的列數與欄數。選項:A) 選區高度小於 120 像素或寬度小於 64 像素時以 HUD 提示並取消;B) 不限制,對不上就提示。建議 A,並在 FR-70 補一句。
- 計畫內已定案(不需裁決):新 FR 編號 FR-69~73;選區規則沿用 FR-41(單一螢幕);輸出為 `CapturedImage` 走既有截圖路徑;外框沿用 `RecordingIndicator`。

## 8. Open Questions
- Q1: DEC-1~9 待使用者核准時一併裁決。
- Q2: 整合分支(feat/wave1-integration)何時合進 master,決定本分支何時能 rebase 並開 PR(§3)。

## 9. Handoff Manifest
- Next agent: tech-lead(待使用者核准後實作)
- Required reading before resuming: `CLAUDE.md`、本檔、`docs/specs/SPEC-sshot.md` §3.6 / §3.8 / §5、`agent_docs/TECHNICAL-REFERENCE.md`、`docs/plans/active/F-013-screen-recording.md`(模組隔離)與 `F-014-settings-i18n-appearance.md`(語系與英文寬度)、`Sources/SShotApp/RecordingFlow.swift`、`Sources/SShotApp/HotkeyManager.swift`、`Sources/SShotRecord/ScreenRecorder.swift`、`Sources/SShotRecord/RecordingIndicator.swift`、`Sources/SShotCore/Settings.swift`、`Sources/SShotCore/Coordinator.swift`
- Current state marker: [HANDOFF: plan-drafted](計畫草稿,等待使用者核准)
