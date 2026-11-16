# ExecPlan: F-022 — 用 S-Shot 開啟圖片檔並進入標註編輯

| Field | Value |
|------|-----|
| Status | in_progress |
| Owner Agent | tech-lead |
| Branch | feat/f022-open-image(從 master f279998 切出) |
| Created | 2026-11-16 |
| Last Updated | 2026-11-16 |
| Linked PR | 待定 |

## 1. Goal
使用者可以把已經存在的圖片檔(不是剛截的圖)交給 S-Shot,直接進入和截圖相同的標註視窗,標註完按「完成」依照截圖的「完成後動作」輸出。

可量測成果:
- FR-74 入口:選單列「開啟圖片…」(⌘O,檔案選擇視窗可多選);Finder「打開檔案的應用程式 > S-Shot」與把圖片拖到 Finder 裡的 S-Shot App 圖示上(S-Shot 執行時沒有 Dock 圖示;使用者自行加到 Dock 的圖示也可以)。S-Shot 不搶任何圖片類型的預設開啟程式(DEC-7)。App 沒在執行時從 Finder 開啟也能直接進入編輯。
- FR-75 讀取:ImageIO 能解碼的點陣圖都能開(PNG、JPEG、HEIC、TIFF、GIF、BMP、WebP 等;多影格只取第一格);套用 EXIF 方向;非 8 位元 RGB(灰階、CMYK、16 位元、浮點)轉成 sRGB 8 位元;縮放比依 DPI 判定(DEC-3,±1 DPI 容差);讀取在背景執行,不卡住選單列;太大或讀不到時以 HUD 提示,不開視窗、不當掉(DEC-5)。
- FR-76 編輯與輸出:每個檔案成為一張預覽卡片並立刻開啟它的標註視窗(DEC-1);標註、OCR、釘選、反相等全部照截圖;「完成」依 FR-25 的完成後動作存成新檔(命名與資料夾照 FR-12 / FR-13)或複製;原始檔案在任何操作下都不被寫入、改名或刪除。開啟時不改動剪貼簿,只有「完成」時依完成後動作複製(DEC-2)。標註視窗標題顯示檔名(DEC-4)。
- 純邏輯以 `ImageImportTests` 覆蓋:DPI → 縮放、EXIF 方向、色彩轉換、大小上限、壞檔與非圖片檔、多影格第一格、讀取後原檔雜湊與修改時間不變、卡片記得來源檔名、含檔名的視窗標題(測試在暫存目錄自行產生各種檔案)。
- 既有測試不改期望值且全綠;§5 acceptance 全 PASS;MANUAL-CHECKLIST #F22-* 經使用者實機確認;fresh-context code-reviewer 無 Blocker。

Non-Goals / Out of Scope:
- 覆蓋原始檔、「另存新檔」對話框(使用者選「跟截圖一樣」)。
- 拖到選單列圖示開啟、開啟圖片的全域快捷鍵(使用者未選)。
- PDF、SVG 等向量 / 文件格式;影片檔;多影格 / 多頁的其他影格。
- 同一檔案重複開啟的去重;「最近開啟」清單;從剪貼簿貼上圖片開啟。
- 開啟的圖片套用「跳過標註」(FR-25);開啟時播放截圖音效。
- 新增套件相依、App 沙盒或任何新的 TCC 權限。

Clarify-first: 使用者 2026-11-16 原話「可用S-Shot 開啟圖片檔案 並進入編輯模式」;入口、輸出方式由 AskUserQuestion 確認;其餘產品問題列為 DEC-1~7 待核准時裁決。
Scope Baseline v1: target user=要在既有圖片(舊截圖、別處存下的圖)上加標註的 S-Shot 使用者 / success metric=見 §1 可量測成果 / trigger condition=選單「開啟圖片…」、Finder「打開檔案的應用程式」或拖到 S-Shot 的 Finder / Dock 圖示 / confirmation source=使用者 2026-11-16 原話「可用S-Shot 開啟圖片檔案 並進入編輯模式」,以及回答「選單列『開啟圖片…』、Finder『打開檔案的應用程式』」「跟截圖一樣」。

## 2. Context
- 技術文件:`agent_docs/TECHNICAL-REFERENCE.md`;Spec v1.7 §3.2(FR-4 選單)、§3.3(FR-7 / FR-10)、§3.4、§3.5(FR-25)。
- 現況(2026-11-16 讀碼確認):
  - 標註視窗:`AnnotationWindowController(image:scale:preferences:recognizer:onDone:)`(`AnnotationWindow.swift:296-297`),標題只在 `:309` 設定一次,固定為 `AnnotatorStatus.title(pixelWidth:pixelHeight:)` 的「W × H」;開窗時 `window.center()`(`:315`)。
  - 截圖到卡片:`deliver(_:)` → `addCard(_:)`(`AppDelegate.swift:266-292`):`queue.add(captured)` 後立刻 `coordinator.copy` 到剪貼簿;卡片按 Edit → `editCapture(id)` → `showAnnotator(for:)`(`AppDelegate.swift:385-390, 461-504`)。
  - `showAnnotator` 與剪貼簿的綁定共五處(plan review 確認):`:466` 開窗時 `syncPreview`、`:474` 完成時 `copy: !preview.ownsClipboard`、`:483` `clipboardStatus`、`:485-488` `onAnnotationsChange → syncPreview`、`:490` 關窗時 `preview.release()`。卡片「儲存」(`:396`)、「全部儲存」(`:428`)、結束時的全部儲存(`:532`)都走 `coordinator.save`,不碰剪貼簿。
  - 卡片移除:`queue.remove` 共 6 處(`:397` 儲存、`:407` 捨棄、`:429` 全部儲存、`:455` 全部捨棄、`:476` 完成、`:535` 結束時全部儲存);卡片 id 不重用(`CaptureCards.swift:27-28`)。
  - 輸出:`CaptureCoordinator.makeOutputSession(image:scale:)` → `ScreenshotSaver.save`,只會寫新檔或覆蓋**同一個 session 自己存過的檔**(`Coordinator.swift:92-108`、`:231` 的 `replacing: savedURL`),不會碰到開啟的原始檔。
  - DPI:輸出時記錄 DPI = 72 × scale(`Annotation.swift:422-435`)。PNG 以「每公尺像素數」整數存放,144 DPI 讀回約 143.99、216 讀回約 216.0016(plan review 指出),所以判定要有容差(DEC-3)。
  - 結束 App 的未處理詢問(`QuitPrompt`,`CaptureCards.swift:267-279`)以張數計,開啟的圖片卡片也算在內。
  - 讀圖:目前只有 `HUD.swift:140-144` 用 `CGImageSourceCreateThumbnailAtIndex` 做縮圖;沒有讀取完整圖片檔的程式。
  - 打包:`scripts/build-app.sh` 產生 Info.plist,`LSUIElement = true`,沒有 `CFBundleDocumentTypes`;`AppDelegate` 沒有實作 `application(_:open:)`。
  - 冷啟動開檔:依 AppKit 文件,因開檔而啟動時,開檔訊息會在 `applicationDidFinishLaunching` 之前送達 `[UNCONFIRMED: 本機 macOS 27 的實際順序]`;實作不依賴順序(DEC-6 的暫存佇列),兩種順序都能處理。
- 結案整理(使用者 2026-11-16 說「目前都ＯＫ」;追問範圍時選了「包含 F-015～F-021」,該選項的說明是「其他工作階段做的小工具、選取預設、剪輯、捲動截圖也都測過了,全部一起結案」,是前兩個選項「F-014 和 F-013 錄影」「只有 F-014」的超集):F-013、F-014、F-015、F-017、F-020、F-021 都已合併進 master,手動測試已通過,但計畫狀態仍為 in_progress、MANUAL-CHECKLIST 對應列仍是 `[ ]`。使用者同意把 `CLAUDE.md` 的「macOS 14+」改成「macOS 15+」(Red tier,2026-11-16 回答「要改」)。這些在步驟 1 一起處理,與 F-022 程式碼分開 commit。

## 3. Constraints
- INV-GIT-001/002:commit 前 `git branch --show-current`,不得在 master 上 commit。
- 模組:讀檔、DPI、方向、色彩轉換、大小上限等純邏輯放 `SShotCore`(可用 CoreGraphics / ImageIO / UniformTypeIdentifiers,不得 import AppKit / ScreenCaptureKit / 錄影模組);`SShotRecordCore` 不動。選單、開檔視窗、`application(_:open:)`、流程放 `SShotApp`。
- TDD:`ImageImport` 先寫會失敗的測試;不為了通過而改既有期望值。
- 原始檔唯讀:讀取只用 `CGImageSource`,整個流程沒有任何以開啟的檔案 URL 為目標的寫入、移動或刪除(code review 專項檢查;手動 #F22-5 比對檔案修改時間與雜湊)。
- UI 字串:en 與 zh-Hant `.strings` key 與格式參數一致(`LocalizationTests`);Swift 原始碼不得有中文字串常值;選單、HUD、視窗標題的英文不被截斷。
- 不改截圖、錄影、捲動截圖的行為;不新增 TCC 權限;不上網(NFR-3);NFR-2 不受影響(截圖路徑不加工作)。
- 不新增套件相依;最低系統 macOS 15 不變。
- `CLAUDE.md`(Red tier)只改「Tech Stack」一行的版本號,使用者 2026-11-16 已同意。

## 4. Step-by-step Plan
1. [x] 使用者核准本 ExecPlan(含 DEC-1~7);`state/feature-list.json`(被 gitignore,只改工作目錄、不進 commit)新增 F-022,並把 F-013、F-014、F-015、F-017、F-020、F-021 改為 done、`exec_plan` 改到 `completed/`;以下文件變更都 commit 在 `feat/f022-open-image`:結案整理:六份計畫的使用者實機確認步驟打勾、Status 改 done、Progress Log 記一行「2026-11-16 使用者回報手動測試全部通過」,以 `git mv` 搬到 `docs/plans/completed/`;MANUAL-CHECKLIST 中這六個功能的列(#103~139、#F15-*、#F17-*、#F20-*、#F21-*)改為 `[x]`;`CLAUDE.md` 改 macOS 15+ → commit `docs(plan): close F-013 to F-021 after manual testing`(`CLAUDE.md` 獨立一個 commit `docs(claude): minimum macOS is 15`);確認 baseline `swift build && swift test` 全綠並記錄測試數量
2. [x] TDD `SShotCore` 讀取:`ImageImport.load(_ url: URL) throws -> CapturedImage`,錯誤 `ImageImportError.unreadable` / `.tooLarge(pixelWidth:pixelHeight:)`;內部函式分開測:`scale(dpiWidth:dpiHeight:)`(DEC-3,±1 DPI 容差)、`fits(pixelWidth:pixelHeight:)`(DEC-5,先讀檔頭屬性判斷,超過上限不解碼)、方向(`kCGImageSourceCreateThumbnailWithTransform` + `FromImageAlways` + `MaxPixelSize` = 原圖長邊,解出已轉正的完整影像,不可回傳內嵌縮圖)、`normalized(_:)`(色彩空間為 RGB、每色版 8 位元、bitmapInfo 可直接畫進 RGBA context 時原樣回傳,否則畫進 sRGB 8 位元 premultiplied RGBA;參考 `CaptureCards.swift:259` 註解:RGBA context 不能直接用灰階或 CMYK 色彩空間)。`PendingCapture` 加選填的 `sourceName: String?`、`CaptureQueue.add(_:sourceName:)`(DEC-1、DEC-4;隨卡片移除自然消失,不另建字典);`AnnotatorStatus.title(fileName:pixelWidth:pixelHeight:)`。測試在暫存目錄產生:以 `ImageEncoder.encode(scale: 1 / 2 / 3)` 寫出再讀回的 PNG(144 / 216 讀回的非整數值也要判成 2 / 3)、300 DPI 與無 DPI 的檔(→ 1)、EXIF 方向 6 的 JPEG(轉正後寬高對調、左上角像素正確、像素尺寸等於原圖)、灰階與 16 位元 PNG、兩格 GIF(取第一格)、30,001 × 1 的 PNG(太大)、空檔、文字檔、不存在的路徑;讀取前後原檔的 SHA-256 與修改時間相同;`sourceName` 隨 `remove` 消失、一般截圖為 nil;含檔名的標題 → `Sources/SShotCore/ImageImport.swift`、`CaptureCards.swift`、`StatusPresentation.swift`、`Tests/SShotCoreTests/ImageImportTests.swift`、語系檔 → commit
3. [x] App 流程(FR-74、FR-76):`AppDelegate` 新增 `openImages(_ urls: [URL])`:只收 `isFileURL`;在背景(`Task.detached`)逐一 `ImageImport.load`(`CapturedImage` 是 Sendable),回主執行緒後成功的 `queue.add(_:sourceName:)` 並立刻 `editCapture`(DEC-1);失敗的彙整成一個 HUD(檔名 + 原因);不播音效、不套用跳過標註、不呼叫 `addCard`(它會複製到剪貼簿)。`showAnnotator` 依 `item.sourceName != nil` 判斷(取消後再按 Edit 也一樣):`preview` 改為 Optional,開啟的圖片不建立預覽剪貼簿,五處綁定(§2)都要處理——不 `syncPreview`、`clipboardStatus` 設 nil 且狀態列不顯示「已複製」、`onAnnotationsChange` 不同步剪貼簿、關窗不 `release`、「完成」傳 `copy: true`(DEC-2);視窗標題用 `AnnotatorStatus.title(fileName:...)`(DEC-4,`AnnotationWindowController` 加選填的 `title` 參數,預設維持現狀);一次開多個視窗時以 `cascadeTopLeft` 錯開,不全部疊在正中央;開啟時 `NSApp.activate` → `Sources/SShotApp/AppDelegate.swift`、`AnnotationWindow.swift`、語系檔 → build / test → commit
4. [x] 入口(FR-74):選單「開啟圖片…」(DEC-6 位置,⌘O 只在選單展開時有效,選單列 App 沒有一直存在的主選單,Spec 與手動清單寫清楚;SF Symbol `photo.on.rectangle`)→ 先 `NSApp.activate` 再顯示 `NSOpenPanel`(`allowedContentTypes = [.image]`、可多選、不可選資料夾);`application(_:open:)` 收到的 URL 先放進暫存佇列,`applicationDidFinishLaunching` 結束後才處理(DEC-6),之後收到的立即處理;`scripts/build-app.sh` 的 Info.plist 加 `CFBundleDocumentTypes`(`LSItemContentTypes = [public.image]`、`CFBundleTypeRole = Viewer`、`LSHandlerRank = Alternate`,DEC-7)→ `AppDelegate.swift`、`scripts/build-app.sh`、語系檔 → 打包後以 `plutil -p` 確認 → commit
5. [x] 文件:Spec v1.8 新增 §3.9 FR-74~76、FR-4 選單列出「開啟圖片…」、FR-7 / FR-36 / FR-38 註明開啟的圖片例外(直接開標註視窗、開啟時不複製到剪貼簿)、§6 測試策略加一行;`agent_docs/TECHNICAL-REFERENCE.md` 與 `_zh.md`(讀取流程、DPI 規則、原始檔唯讀、Info.plist 文件類型);`docs/specs/MANUAL-CHECKLIST.md` 新增 #F22-1 起;`README.md` / `README_zh.md` 功能清單 → commit
6. [x] build / test / 打包 `scripts/build-app.sh`;`python3 scripts/acceptance-run.py docs/plans/active/F-022-open-image.md` 全 PASS;fresh-context code-reviewer 審查(原始檔唯讀:AppDelegate 與輸出流程沒有任何以開啟的 URL 為目標的寫入;錯誤處理不吞錯;冷啟動開檔;剪貼簿五處綁定與「取消後再 Edit」;背景讀取回主執行緒;英文截斷);修正後複驗
7. [ ] 使用者實機確認 MANUAL-CHECKLIST #F22-*;合併方式由使用者決定;結案時搬到 `completed/`

## 5. Verification Strategy
```acceptance
build: swift build
test: swift test
lint: python3 scripts/execplan-lint.py docs/plans/active/F-022-open-image.md
isolation: sh -c 'test -d Sources/SShotCore && test -d Sources/SShotRecordCore && ! grep -rlE "import (AppKit|ScreenCaptureKit|SShotRecord|SShotRecordCore)" Sources/SShotCore && ! grep -rlE "import (AppKit|AVFoundation|ScreenCaptureKit)" Sources/SShotRecordCore'
no-cjk-literals: sh -c '! grep -rn --include="*.swift" "\"[^\"]*[一-龥]" Sources | grep -v "^[^:]*:[0-9]*:[[:space:]]*//" | grep -v "^Sources/SShotCore/ToolbarItems.swift:" | grep .'
import-tests: sh -c 'swift test --filter ImageImportTests 2>&1 | grep -qE "Executed [1-9][0-9]* tests?, with 0 failures"'
spec-fr: sh -c 'for n in 74 75 76; do grep -q "^- FR-$n " docs/specs/SPEC-sshot.md || exit 1; done'
doc-types: sh -c 'scripts/build-app.sh >/dev/null 2>&1 && plutil -extract CFBundleDocumentTypes json -o - build/S-Shot.app/Contents/Info.plist | grep -q "public.image" && plutil -extract CFBundleDocumentTypes json -o - build/S-Shot.app/Contents/Info.plist | grep -q "\"Alternate\""'
no-writes-to-source: sh -c '! grep -nE "(removeItem|moveItem|replaceItem|trashItem|write\(to:|createFile|CGImageDestinationCreateWithURL|FileHandle\(forWriting)" Sources/SShotCore/ImageImport.swift | grep .'
claude-md-macos: sh -c 'grep -q "macOS 15+ menu-bar" CLAUDE.md'
no-unrequested-deps: sh -c 'git diff master -- Package.swift | grep -c "^[+-].*\.package(" | grep -qx 0'
```
- 測試過濾檢查要求至少執行 1 個測試且 0 失敗:`swift test --filter` 遇到不存在的類別名稱仍回 exit 0(F-021 實測),不加這層會空轉通過。
- 讀取的正確性(方向、色彩、第一格、DPI)以測試自行產生的檔案逐像素驗證,不靠人眼;原檔不變以 `ImageImportTests` 的雜湊 / 修改時間比對驗證,`no-writes-to-source` 只是 ImageImport 本身的補充檢查,App 端由 code review 與手動 #5 把關。
- `no-cjk-literals` 已於 2026-11-16 做負向測試(含中文字串的暫存檔會讓它 FAIL,C locale 下也一樣),不會空轉。
- Manual(寫入 MANUAL-CHECKLIST #F22-1 起):
  1. 選單「開啟圖片…」:選一張 S-Shot 自己存的 Retina PNG → 出現卡片與標註視窗,標題是檔名;線寬與文字大小與截同一張圖時相同。
  2. 開檔視窗一次選三張(含一張文字檔改副檔名成 .png)→ 兩張開啟,壞檔以一個 HUD 說明。
  3. Finder 對 JPEG / HEIC 按右鍵「打開檔案的應用程式」能看到 S-Shot;S-Shot 沒有變成任何類型的預設程式(雙擊仍用「預覽程式」開)。
  4. S-Shot 沒在執行時,從 Finder 用 S-Shot 開一張圖 → App 啟動並直接進入編輯;把兩張圖拖到 Finder 裡的 S-Shot.app 圖示上 → 兩張都開。
  5. 標註後依三種「完成後動作」各按一次「完成」;取消一次;從卡片「全部儲存」一次 → 新檔出現在存檔資料夾、命名照 FR-13;原始檔的修改時間與 `shasum` 不變。
  6. 開啟時剪貼簿內容不變(先複製一段文字,開圖後貼上仍是那段文字);加標註、按「取消」、再從卡片按 Edit 後仍不變;「完成」後依完成後動作才有圖。
  7. 手機拍的直式照片(EXIF 方向)開啟後方向正確;CMYK 或灰階 JPEG、動態 GIF 都能開(GIF 顯示第一格)。
  8. 超過上限的圖(例如 40,000 px 寬)→ HUD 提示太大,沒有視窗、App 不卡住。
  9. 英文介面與淺色 / 深色外觀:選單項目、HUD、視窗標題不被截斷。
  10. 開啟的圖片上按擷取文字、釘選、反相各一次;按「取消」後卡片還在;有開啟的圖片卡片時結束 App,未處理詢問把它算進張數。
  11. 一次開五張:視窗錯開排列,不全疊在中央;開一張很大的照片時選單列與其他視窗不卡住。
- 回歸抽測:三種截圖各一次並編輯完成;捲動截圖一次;錄影一次;結束 App 時有未處理卡片的詢問照常。

### 風險與回復
| 風險 | 緩解 | 回復 |
|------|------|------|
| 冷啟動時開檔訊息比 `applicationDidFinishLaunching` 早到,卡片元件還沒準備好 | DEC-6 暫存佇列,啟動完成後才處理;手動 #4 | 步驟 4 獨立 commit |
| 非 RGB / 高位元影像讓遮蔽、反相、OCR、編碼出錯 | 載入時統一轉成 sRGB 8 位元(步驟 2,以灰階 / 16 位元測試) | 只動 `normalized(_:)` |
| 很大的照片吃記憶體或讓標註視窗卡頓 | 先讀檔頭判斷 DEC-5 上限,超過不解碼;上限與捲動截圖 F-021 實測過的量級一致 | 上限常數一行修改並修 Spec |
| 以檔名當標題時,很長的檔名把標題撐爆 | 視窗標題由系統截斷;HUD 只顯示檔名(不含路徑) | — |
| Launch Services 沒有重新登錄,Finder 看不到 S-Shot | 手動清單註明:打包後先開一次 App;仍看不到時執行 `lsregister -f build/S-Shot.app` | — |
| 開啟的圖片走截圖的剪貼簿預覽,意外覆蓋使用者剪貼簿 | DEC-2 B 以 `sourceName` 判斷(取消後再 Edit 也成立),§2 列出的五處綁定逐一處理;手動 #6 | 步驟 3 獨立 commit |
| 大圖在主執行緒解碼讓 App 卡住 | 背景讀取(步驟 3),回主執行緒才建卡片 | — |
| 接近 DEC-5 上限的圖(1.6 億像素約 640 MB,加上轉換副本與畫面渲染)編輯時記憶體或卡頓;F-021 只實測過編碼,沒測過編輯 | 已是 8 位元 RGB 的圖不複製;手動 #8 附近再以 5K × 30,000 的圖開啟並縮放一次 | 上限常數一行修改並修 Spec |
| 一次開很多張時視窗全疊在一起 | `cascadeTopLeft` 錯開;手動 #11 | — |
整體回復:所有變更在 `feat/f022-open-image`,未合併前不影響 master;合併後 revert 對應 commit 即可。沒有設定資料格式變更。

## 6. Progress Log
- 2026-11-16: ExecPlan 建立,待 plan review 與使用者核准。
- 2026-11-16: plan-reviewer(sonnet)CONDITIONAL PASS,5 項必改已修入:DEC-3 加 ±1 DPI 容差並改用 `ImageEncoder` 產生測試檔;剪貼簿五處綁定逐一列出;以 `PendingCapture.sourceName` 取代 `openedFiles` 字典;步驟 1 的結案範圍引用使用者所選選項的完整說明、feature-list 不進 commit;acceptance 的 `spec-fr` 錨定行首、`doc-types` 改查打包後的 Info.plist、補原檔雜湊測試與標題測試。建議項(背景讀取、記憶體風險、視窗錯開、activate、`isFileURL`、⌘O 說明)也一併納入。
- 2026-11-16: 步驟 1:F-013、F-014、F-015、F-017、F-020、F-021 結案搬到 `completed/`,MANUAL-CHECKLIST 對應 94 列打勾;F-015 步驟 14、F-017 步驟 10、F-020 步驟 11 的 fresh-context 審查沒有結論紀錄,保持未勾並在各計畫記 [缺漏];`CLAUDE.md` 改 macOS 15+。
- 2026-11-16: 步驟 2:`ImageImport`(scale / fits / normalized / load)、`PendingCapture.sourceName`、`AnnotatorStatus.title(fileName:...)` 完成,`ImageImportTests` 15 項先紅後綠;全套測試通過。
- 2026-11-16: 步驟 3:`AppDelegate.openImages`(背景讀取、`isFileURL` 過濾、失敗彙整成一個 HUD)、`showAnnotator` 的 `preview` 改 Optional 並處理五處剪貼簿綁定、標題含檔名、`cascadeTopLeft` 錯開;build 無警告,468 項測試通過。
- 2026-11-16: 步驟 4:選單「開啟圖片…」(⌘O、`NSOpenPanel` 前先 activate)、`application(_:open:)` 啟動完成前先排入佇列、`build-app.sh` 加 `CFBundleDocumentTypes`(Viewer / Alternate / public.image);打包後 `plutil -p` 已確認;冷啟動與 Finder「打開檔案的應用程式」尚未實機驗證,待 MANUAL-CHECKLIST #F22。
- 2026-11-16: 步驟 5:Spec v1.8(§3.9 FR-74~76、FR-4 / FR-7 / FR-36 / FR-38 例外、§6 測試行)、TECHNICAL-REFERENCE 與 `_zh.md`(同步,parity 0 ERROR)、MANUAL-CHECKLIST #F22-1~12、README / README_zh 各一行。
- 2026-11-16: 步驟 6:主對話重跑 acceptance-run 11/11 PASS;fresh-context code-reviewer(sonnet)PASS,0 Blocker、2 Warning:W1 一次開很多張接近上限的大圖時記憶體壓力(每張最多約 640 MB,轉換時短暫加倍)— 不改程式,列為已知限制,手動 #F22-8 / #F22-11 觀察;W2 迴圈內 `guard let self` 在 App delegate 不會發生,忽略。建議項採納:S-Shot 是 LSUIElement,沒有 Dock 圖示,Spec FR-74、技術文件、手動清單與本檔改為「拖到 Finder 裡的 App 圖示(或自行加到 Dock 的圖示)」。測試 453 → 468。

## 7. Decision Log
以下為提議時的選項;裁決見本節末的核准紀錄。
- DEC-1 開啟的圖片要不要變成預覽卡片?選項:A) 成為一張卡片並立刻開啟它的標註視窗(和截圖後按 Edit 相同);「取消」後卡片保留,可再編輯、存檔或捨棄;結束 App 時列入未處理詢問。B) 只開標註視窗、不建卡片;「取消」就沒了。建議 A:釘選、全部儲存、結束詢問、多視窗管理都直接沿用,程式最少;也符合使用者選的「跟截圖一樣」。
- DEC-2 剪貼簿?選項:A) 和截圖一樣,開啟時就把圖放進剪貼簿,標註時剪貼簿跟著更新(FR-38);B) 開啟時不動剪貼簿,只有「完成」時依完成後動作複製。建議 B:截圖時剪貼簿換成新圖是使用者預期的;開舊檔時突然蓋掉剪貼簿(例如剛複製的文字)不是。
- DEC-3 縮放比(決定線寬與文字的像素大小、輸出 DPI)?選項:A) DPI 在 144 ± 1 → 2、216 ± 1 → 3(PNG 存的是每公尺像素數,讀回不是整數),其他(含沒有 DPI、72、300 的照片)→ 1;B) 一律 1;C) DPI ÷ 72 取任意值。建議 A:S-Shot 與系統的 Retina 截圖重開後線寬與當初截圖一致;300 DPI 的照片若照 C 會得到 4.17 倍的粗線。輸出新檔的 DPI = 72 × 縮放比(FR-14 / NFR-4 的規則),原檔不受影響。
- DEC-4 標註視窗標題?選項:A)「檔名 — W × H」;B) 和截圖一樣只有「W × H」。建議 A:多個視窗時分得出是哪個檔案。
- DEC-5 大小上限?選項:A) 任一邊 ≤ 30,000 px 且總像素 ≤ 1.6 億(F-021 實測 5K × 30,000 = 1.54 億可順暢編碼);B) 不設限。建議 A:先讀檔頭,超過就提示,避免解碼一張 1 億像素以上的照片吃掉數 GB 記憶體。
- DEC-6 選單位置與冷啟動?選項:A) 「開啟圖片…」放在「延時截圖」之後、錄影分隔線之前,顯示 ⌘O;冷啟動收到的檔案先暫存,啟動完成後處理;B) 放在「設定」上方。建議 A:和截圖類入口放在一起。
- DEC-7 Finder 的關聯等級?選項:A) `LSHandlerRank = Alternate`、角色 Viewer:出現在「打開檔案的應用程式」,但不會成為任何圖片類型的預設程式;B) `Default`:可能搶走「預覽程式」的雙擊開啟。建議 A。
- 2026-11-16: human approved(使用者回覆「OK」):DEC-1 A、DEC-2 B、DEC-3 A(±1 DPI)、DEC-4 A、DEC-5 A、DEC-6 A、DEC-7 A。
- 計畫內已定案(不需裁決):新 FR 編號 FR-74~76、Spec v1.8;多選或拖入多個檔案時每個檔案各一張卡片與一個視窗;讀不到的檔案彙整成一個 HUD;開啟不需要螢幕錄製權限。

## 8. Open Questions
- (無)

## 9. Handoff Manifest
- Next agent: tech-lead(待使用者核准後實作)
- Required reading before resuming: `CLAUDE.md`、本檔、`docs/specs/SPEC-sshot.md` §3.2~3.5、`agent_docs/TECHNICAL-REFERENCE.md`、`Sources/SShotApp/AppDelegate.swift`(`deliver`、`addCard`、`editCapture`、`showAnnotator`)、`Sources/SShotApp/AnnotationWindow.swift`、`Sources/SShotCore/Coordinator.swift`、`scripts/build-app.sh`
- Current state marker: [HANDOFF: impl-complete](步驟 1~6 完成,待步驟 7 使用者實機確認)
