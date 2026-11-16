# ExecPlan: F-013 — 螢幕錄影與轉 GIF(獨立模組)

| Field | Value |
|------|-----|
| Status | done |
| Owner Agent | tech-lead |
| Branch | feat/screen-recording(從 master 3c98143 切出) |
| Created | 2026-10-29 |
| Last Updated | 2026-11-16 |
| Linked PR | 待定 |

## 1. Goal
新增螢幕錄影:錄完的影片和截圖一樣變成側邊預覽小卡,從小卡進入編輯模式後可以轉成 GIF 存檔(fps 可選 10 / 20 / 50)。錄影與 GIF 是獨立模組,既有截圖功能的行為不變。

可量測成果:
- ⌥⇧5 開始錄影:先選區域(即時畫面、不凍結),選定後開始(選取中按 Esc 取消,DEC-14);再按 ⌥⇧5 或選單「停止錄影」結束。選單另有「錄製全螢幕」。
- 錄影中有可見指示(區域紅框、選單列圖示變成停止狀態),且 S-Shot 自己的視窗(紅框、卡片、HUD)不會被錄進去。
- 停止後產生 MP4(H.264),以小卡加到側邊堆疊,小卡顯示第一格縮圖與「▶ 00:12」時長;Save 存成 MP4、✕ 捨棄、Edit 進入錄影編輯視窗。
- 錄影編輯視窗:可播放預覽;fps 分段按鈕 10 / 20 / 50(預設 10,選 50 不顯示提示);「存成 GIF」在背景轉檔、顯示進度、可取消;另有「存成 MP4」;存檔後小卡保留,直到按 Save 或 ✕(DEC-9)。
- 模組隔離:錄影邏輯在新 target,`SShotCore` 不 import 任何錄影模組;既有 250 項測試不改期望值且全綠。
- (v3)錄影中在錄影區域下方(放不下改上方;全螢幕時在螢幕底部)顯示可拖曳的控制列「● 00:12 | 暫停 | 結束」;暫停後顯示「已暫停 00:12 | 繼續 | 結束」;暫停期間不入片,時長不計;控制列與紅框都不會被錄進去。
- (v2)設定視窗:「快捷鍵」分頁新增「螢幕錄影」列(預設 ⌥⇧5,可改、可清除,與截圖快捷鍵互相提示重複);新增「錄影」分頁——錄影:顯示滑鼠游標、點擊時標示、影格率 30/60、錄影時顯示紅框;GIF:預設 fps(10/20/50)、輸出尺寸 1x/2x、循環播放。變更立即生效並保存。
- §5 acceptance 全 PASS;新增純邏輯有單元測試;MANUAL-CHECKLIST 新增項目與截圖回歸抽測經使用者實機確認;fresh-context code-reviewer 無 Blocker。

Non-Goals / Out of Scope:
- 錄音(系統聲音、麥克風)——MVP 不錄聲音(DEC-8)
- 視窗錄影、跨螢幕區域錄影(區域限制在單一螢幕,DEC-6)
- 影片剪輯/裁切時間軸、在影片上標註
- 回溯錄製(`SCClipBufferingOutput`,macOS 27)、點擊標示、GIF 進階色彩量化(gifski 等第三方)
- 修改截圖流程(凍結選取、標註視窗、OCR)

Clarify-first: 使用者 2026-10-29 已回答最低版本、結果呈現方式、GIF fps 選項、模組化要求,以及 §8 Q1~Q3(聲音、存檔後小卡去留、50 fps 提示)。
Scope Baseline v1: target user=S-Shot 使用者(需要錄操作畫面、分享 GIF)/ success metric=見 §1 可量測成果 / trigger condition=⌥⇧5 或選單「錄製區域」「錄製全螢幕」/ confirmation source=使用者 2026-10-29 原話「提升到 MacOS 15;螢幕錄影後一樣變成預覽小卡到側邊, 編輯模式再加入轉GIF存檔功能;GIF fps 做成可選按鈕, 有10,20,50 三種選擇;錄影以及GIF的功能應該和單純截圖是不同功能模組, 程式碼需考慮模組化避免影響既有截圖功能內容」。
Scope Baseline v2 (2026-10-29): 錄影快捷鍵改為可在設定自訂(移出 Non-Goals),並新增「錄影」設定分頁(錄影 4 項 + GIF 3 項)/ delta 4-field:target user 不變 / success metric=§1 (v2) 條目 + MANUAL-CHECKLIST 新增項 / non-goals=錄音、影片剪輯等仍不做;錄影設定不併入截圖 `Settings` / trigger=設定視窗 / confirmation source=使用者原話「螢幕錄影沒有快捷鍵, 在設定功能中也要加入相關的功能設定入口(螢幕錄影設定、GIF 設定)」,並以 AskUserQuestion 勾選全部 7 項。
Scope Baseline v3 (2026-10-29): 錄影中顯示不入鏡的控制列(時間、暫停/繼續、結束),支援暫停/繼續(移出 Non-Goals);選單加「暫停錄影/繼續錄影」/ delta 4-field:target user 不變 / success metric=§1 (v3) 條目 + MANUAL-CHECKLIST 新增項 / non-goals=取消按鈕、剪輯仍不做 / trigger=錄影開始時自動出現 / confirmation source=使用者原話「錄影進行的時候希望畫面有 暫停/結束 錄影的按鈕可以直接操做, 但按鈕不該被錄進去」,AskUserQuestion 選「錄影區域下方」「時間 + 暫停/繼續 + 結束」「核准，開始做」。

## 2. Context
- 研究結論(2026-10-29,本機 MacOSX 27.0 SDK 標頭確認):`SCRecordingOutput`(`outputURL` / `outputFileType` / `videoCodecType`,`SCStream.addRecordingOutput(_:)`)需 macOS 15;`sourceRect` 12.3;`SCContentFilter(display:excludingApplications:exceptingWindows:)` 12.3;GIF 用 ImageIO `CGImageDestination` + `kCGImagePropertyGIFLoopCount` / `kCGImagePropertyGIFUnclampedDelayTime`,無第三方相依。
- 既有可重用:`OverlayController.run(mode: .region, displays:, frozen: [:])` 在 `frozen` 為空時顯示即時畫面(`Overlay.swift:23`),錄影選區直接呼叫、不改 Overlay。
- 既有耦合點:`CaptureQueue` / `PendingCapture` 以 `CGImage` 為內容(`CaptureCards.swift:7`);`CardStackController` 以 `Int` id 呼叫 Edit/Save/✕(`CardStack.swift`);⌥⇧5 目前在 `HotkeyConflicts.isReserved`(`Settings.swift:117`)標為保留。
- GIF 延遲單位 1/100 秒:10 / 20 / 50 fps 分別為 10 / 5 / 2 cs,都能整除,不需分攤誤差。

### 模組結構
```
Sources/
  SShotCore/        既有截圖邏輯(不 import 錄影模組)
  SShotRecordCore/  新:純邏輯,不 import AppKit/AVFoundation
                    錄影狀態機、選區夾到單一螢幕與偶數像素、GIF 影格時間、檔名、小卡資訊文字
  SShotRecord/      新:系統轉接(依賴 SShotRecordCore)
                    SCKRecorder(SCStream + SCRecordingOutput)、GIFExporter(AVAssetImageGenerator + ImageIO)、
                    RecordingIndicator(紅框視窗)、RecordingEditorWindow
  SShotApp/         只做接線:快捷鍵、選單、選區、把錄影小卡併入卡片堆疊
Tests/
  SShotRecordCoreTests/  新
```
既有檔案的改動限於:`Package.swift`、`scripts/build-app.sh`(LSMinimumSystemVersion 15.0)、`CardStack.swift`(小卡種類與 id 命名空間)、`AppDelegate.swift`(接線、結束確認納入錄影)、`Settings.swift` / `SettingsWindow.swift`(⌥⇧5 由「保留」改為「已用於螢幕錄影」)。

### Phase 1 線框(核准本計畫即視為線框 OK)
```
錄影中                             側邊小卡(影片)
+ - - - - - - - - - - - +          +------------------+
|  紅框 = 錄影範圍       |          | [第一格縮圖]     |
|  (不會被錄進去)        |          |         ▶ 00:12  |
+ - - - - - - - - - - - +          | Edit  Save   ✕   |
選單列:● 停止錄影 (⌥⇧5)            +------------------+

錄影編輯視窗
+------------------------------------------------+
|                                                |
|              [ 影片播放預覽 ]                  |
|                                                |
+------------------------------------------------+
| GIF fps: [ 10 | 20 | 50 ]   [存成 GIF] [存成 MP4] |
| (轉檔中:進度條 ............ 42%   [取消])      |
+------------------------------------------------+
```

## 3. Constraints
- INV-GIT-001/002:commit 前 `git branch --show-current`,不得在 master 上 commit;INV-GIT-005:分支已用 verify-branch-base.py 確認 PASS。
- 模組隔離:`SShotCore` 不得 import `SShotRecordCore` / `SShotRecord`;`SShotRecordCore` 不得 import AppKit / AVFoundation / ScreenCaptureKit(§5 機械檢查)。
- TDD:SShotRecordCore 的純邏輯先寫失敗測試。
- 不改變截圖既有行為:既有測試不改期望值,`swift build` 無警告、`swift test` 全綠(基準 250)。
- GIF 轉檔與 MP4 寫檔不在主執行緒;轉檔可取消,取消後不留半成品檔案。
- 錄影暫存檔放在 App 暫存目錄,捨棄或存檔後清除;結束 App 時未存的錄影納入既有的結束確認。

## 4. Step-by-step Plan
1. [x] 使用者核准本 ExecPlan(含線框與 §8)→ baseline 250/250;feature-list 新增 F-013
2. [x] 結構:`Package.swift` 改 `.macOS(.v15)`、新增 `SShotRecordCore` / `SShotRecord` / `SShotRecordCoreTests`;`build-app.sh` 最低版本 15.0;build/test 綠、截圖行為不變 → commit
3. [x] TDD SShotRecordCore:錄影狀態機(閒置 → 選區 → 錄影中 → 停止中 → 完成/失敗;選區中按 ⌥⇧5 無作用,DEC-14);選區夾到中心點所在螢幕、像素尺寸取偶數;GIF fps(10/20/50)→ 延遲與抽格時間點;MP4/GIF 檔名;小卡時長文字
4. [x] SShotRecord:`SCKRecorder`(MP4/H.264,排除 S-Shot 自身 App,顯示游標)、`RecordingIndicator`、`GIFExporter`(背景、進度、取消、LoopCount 0)
5. [x] 卡片:`CardStack` 支援影片小卡(縮圖、▶ 時長、id 命名空間區分截圖/錄影);Save 存 MP4、✕ 捨棄並刪暫存檔、Edit 開錄影編輯視窗
6. [x] `RecordingEditorWindow`:播放預覽、fps 分段按鈕、存成 GIF / 存成 MP4、進度與取消、完成後 HUD 與 Finder 顯示
7. [x] App 接線:⌥⇧5 切換開始/停止、選單項目、設定頁 ⌥⇧5 提示文字、結束確認納入錄影、暫存清理
8. [x] build/test/打包;MANUAL-CHECKLIST 新增錄影項目 + 截圖核心回歸抽測 → 使用者實機確認 → commit
9. [x] fresh-context code-reviewer 審查,處理 Blocker/Warning
10. [x] (v2)TDD SShotRecordCore:`RecordingSettings`(預設值、缺欄位可解碼、獨立 UserDefaults key `sshot.recording.v1`)、影格率、GIF 尺寸換算、錄影/截圖快捷鍵互相衝突的提示文字;GIFExporter 支援只播放一次(整合測試讀回檔案確認)
11. [x] (v2)接線:ScreenRecorder 套用游標/點擊/影格率;紅框開關;編輯視窗預設 fps 與 GIF 尺寸/循環;HotkeyManager 註冊可自訂(可清除)的錄影快捷鍵並更新選單顯示;設定視窗新增「錄影」分頁與「螢幕錄影」快捷鍵列,「恢復預設快捷鍵」一併還原
12. [x] (v2)build/test/打包;MANUAL-CHECKLIST 新增設定項目 → 使用者實機確認(含 #103–116);fresh-context 審查 v2 差異(審查已 PASS,待實機)
13. [x] (v3)先以獨立探測程式驗證 SCRecordingOutput 在串流中移除/再加入的行為;TDD:暫停狀態、計時(扣除暫停)、控制列位置;片段接合(合成 MP4 整合測試)
14. [x] (v3)接線:ScreenRecorder 分段;控制列(SShotRecord);RecordingController 暫停/繼續/結束與片段接合;選單項目
15. [x] (v3)build/test/打包;MANUAL-CHECKLIST 新增項;fresh-context 審查;使用者實機確認 #103–124 與新項目
16. [x] SPEC v1.5(新增錄影 FR、最低版本改 15)、TECHNICAL-REFERENCE、README 同步;合併方式由使用者決定

## 5. Verification Strategy
```acceptance
build: swift build
test: swift test
lint: python3 scripts/execplan-lint.py docs/plans/active/F-013-screen-recording.md
isolation: sh -c 'test -d Sources/SShotRecordCore && ! grep -rlE "import (SShotRecord|SShotRecordCore)" Sources/SShotCore && ! grep -rlE "import (AppKit|AVFoundation|ScreenCaptureKit)" Sources/SShotRecordCore'
```
- Manual(MANUAL-CHECKLIST #103–116):區域錄影與全螢幕錄影、⌥⇧5 開始/停止、選區中 Esc 取消、紅框與卡片沒被錄進去、跨螢幕選區被夾到單一螢幕、影片小卡 Save/✕/Edit、GIF 10/20/50 fps 各轉一次(播放速度正確、可循環)、轉檔中取消、結束 App 時有未存錄影的確認、淺色/深色模式。
- 截圖回歸抽測:全螢幕/區域/視窗截圖、標註編輯存檔、批次儲存/捨棄。

## 6. Progress Log
- [2026-10-29] 可行性研究(本機 SDK 標頭確認 API 與最低版本);使用者決定最低 macOS 15、錄影結果進側邊小卡、編輯模式轉 GIF、fps 10/20/50、獨立模組
- [2026-10-29] tech-lead 起草(draft,待核准);從 master 3c98143 切出 feat/screen-recording,verify-branch-base PASS
- [2026-10-29] 使用者回答 §8 Q1~Q3(「1. 可以 2. 保留小卡 3. 不用提示」),視為核准 → in_progress;baseline 250/250、build 無警告;feature-list 新增 F-013
- [2026-10-29] 步驟 2+3:Package 改 macOS 15、新增 SShotRecordCore;TDD 33 項(先確認編譯失敗再實作)→ 250 + 33 全綠,build 0 warning,隔離檢查 PASS;commit 9637018
- [2026-10-29] 步驟 4(程式完成,ScreenRecorder 待實機):SShotRecord 新增 ScreenRecorder / ClipMedia / GIFExporter / RecordingIndicator / RecordingEditorWindow;新增 SShotRecordTests 5 項整合測試(合成 MP4 → GIF:10/20/50 fps 影格數、延遲、循環、1x 尺寸、變動影格率、取消不留檔);GIF 取格改法見 DEC-11;連跑 3 次穩定;250 + 33 + 5 全綠;commit 20cc0a1
- [2026-10-29] 使用者回答 2 題(批次/結束確認包含錄影、錄影不自動複製)→ DEC-12、13;接線時發現 Overlay 無法從外部關閉 → DEC-14
- [2026-10-29] 步驟 5~7:SShotRecordCore 新增 RecordingQueue / MixedCards(TDD 11 項,先紅後綠);CardStack 改用 CardID 並加時長標記;HotkeyManager 註冊 ⌥⇧5;新增 SShotApp/RecordingFlow.swift(RecordingController);AppDelegate 接線(選單、快捷鍵、混合排序、批次、結束確認、暫存清理);250 + 44 + 5 全綠,build 0 warning,隔離 PASS;commit dfd7739;build-app.sh 打包完成
- [2026-10-29] 步驟 8:MANUAL-CHECKLIST 新增 #103–116(含截圖回歸抽測 #116),待使用者實機確認;步驟 9 fresh-context code-reviewer 已派出
- [2026-10-29] fresh-context code-reviewer(sonnet):PASS,Blocker 0 / Warning 7 / Suggestion 6。W1 錄影確認無回應時會卡在 starting/stopping → 5 秒逾時;W2 設定頁錄快捷鍵時 ⌥⇧5 仍被攔截 → suspend/resume 一併處理;W3 延時截圖倒數結束蓋掉錄影圖示;W4 舊的 GIF 轉檔結束時清掉新轉檔 → token;W5 同秒兩個 GIF 撞名 → 完成時才決定檔名;W6 全螢幕找不到螢幕時沒有提示;W7 取消與完成競態留下檔案 → 取消一律刪除。全部修正並採納「拆開 guard」建議;250 + 44 + 5 全綠、0 warning;commit 61caec0;已請同一審查者複核修正
- [2026-10-29] 複核:PASS,W1~W7 全部 FIXED;新發現 1 Warning(W1 的 5 秒上限也套用在正常停止,MP4 收尾較久時會刪掉好的錄影)與 2 Suggestion。修正:收尾上限改 30 秒,且停止回報失敗時只要檔案可讀就保留;設定頁歸還快捷鍵時 ⌥⇧5 註冊失敗也提示。未處理:GIF 完成後在主執行緒搬檔(跨磁碟時可能短暫卡頓,列為已知限制)。250 + 44 + 5 全綠、0 warning
- [2026-10-29] 使用者回報「螢幕錄影沒有快捷鍵」:實機正在跑的是 /Applications/S-Shot.app(10:08 建置、F-013 之前的版本),新版只在 build/S-Shot.app,非程式錯誤
- [2026-10-29] [SCOPE-CHANGE: v1→v2] 新增可自訂錄影快捷鍵與「錄影」設定分頁(錄影 4 項 + GIF 3 項);動到 Non-Goals → 回到使用者核准關卡;新增步驟 10~12、DEC-15/16
- [2026-10-29] 使用者在 build/S-Shot.app 確認 ⌥⇧5 正常(先前為舊版所致);核准 v2(「核准，開始做」)
- [2026-10-29] 步驟 10:RecordingSettingsTests 11 項 + GIFExporter「只播放一次」整合測試(先紅後綠)。發現 ImageIO 讀回無循環區塊的 GIF 時回報 LoopCount=1,改以檔案中有無 NETSCAPE2.0 區塊驗證;250 + 55 + 6 全綠;commit 54444df
- [2026-10-29] 步驟 11:ScreenRecorder 套用游標/點擊(BGRA)/影格率;紅框開關;編輯視窗預設 fps;GIF 尺寸與循環;HotkeyManager.applyRecording(可清除);設定新增「錄影」分頁與「螢幕錄影」快捷鍵列(雙向重複提示、恢復預設一併還原);0 warning、隔離 PASS;commit c0d8e81;打包完成
- [2026-10-29] 步驟 12:MANUAL-CHECKLIST 新增 #117–124;fresh-context 審查 v2 差異已派出
- [2026-10-29] v2 審查(sonnet,fresh-context):PASS,Blocker 0 / Warning 2 / Suggestion 3。W1 錄影快捷鍵被佔用時,每次關閉設定都重複跳 HUD;W2 錄快捷鍵期間設定衝突時,勝出的一方與其他路徑不一致 → HotkeyManager 比照 HotkeyRegistry:暫停中只記住、resume 時排在截圖快捷鍵之後註冊,只有真的暫停過才 resume,失敗只在「原本可用或暫停中剛改過」時提示。未處理建議:`HotkeyConflicts.isReserved` 已無呼叫端(保留,避免改動 SShotCore 既有測試)。0 warning,250 + 55 + 6 全綠
- [2026-10-29] 使用者回報紅框被錄進去:實測 `SCShareableContent(onScreenWindowsOnly: true)` 在 S-Shot 只有選單列圖示時不列出 S-Shot(appListed=false),排除清單為空。修正:查全部視窗、找不到 App 時逐一排除 S-Shot 視窗、紅框改在串流開始前顯示;commit 見 git log(fix(record): keep S-Shot's own windows out of recordings)
- [2026-10-29] [SCOPE-CHANGE: v2→v3] 暫停/繼續與不入鏡控制列;動到 Non-Goals → 使用者已核准(「核准，開始做」);新增步驟 13~15
- [2026-10-29] 步驟 13:探測程式確認 `removeRecordingOutput` 會立即完成該段檔案、串流中可再 `addRecordingOutput`(兩段 1.46s / 1.53s)。TDD:暫停狀態、RecordingClock、控制列位置、控制列文字(68 項);ClipJoiner 以合成 MP4 驗證接合長度與前後順序;commit 4000a3b
- [2026-10-29] 步驟 14:ScreenRecorder 改為一個串流多個片段(pause/resume),串流 delegate 與片段事件分開;RecordingControlBar(可拖曳、第一下就能按);RecordingController 以序列化佇列執行暫停/繼續/結束、結束時接合片段;選單「暫停錄影/繼續錄影」。新增真實錄影整合測試(錄 1s、暫停 1s、錄 1s → 接合後約 2s):首次執行時 ScreenRecorder 回報 displayNotFound,之後連續 6 次皆通過(原因後來確認,見下);329 項全綠、0 warning;commit 0064dd7;打包完成
- [2026-10-29] 步驟 15:MANUAL-CHECKLIST 新增 #125–130;fresh-context 審查 v3 已派出
- [2026-10-29] v3 審查(sonnet,fresh-context):FAIL,Blocker 1 / Warning 4。Blocker:繼續後的新片段若不完整(繼續逾時、立刻結束),接合拋錯後連已完成的片段一起刪除。修正:ClipJoiner 跳過讀不出的片段(並保留 asset 參照,否則匯出 -12780);接合仍失敗時每個可讀片段各自保留為小卡;繼續成功後才把片段加入清單,結束時在序列佇列內讀取;移除輸出成功後才清除片段記錄。W2 舊串流的停止通知以 token 過濾;W3 結束後不再啟用控制列;W4 轉換中忽略暫停/繼續。W1(找不到 App 時的備援過濾只排除開始時已存在的視窗)列為已知限制。新增 ClipJoiner 壞片段測試 3 項;250 + 68 + 14 全綠、0 warning;commit 2478fcb;已請同一審查者複核
- [2026-10-29] 複核 2478fcb:PASS(Blocker 與 W2~W4 皆 FIXED);新 Warning:接合成功後先刪片段才讀回,讀回失敗會全失 → 改為小卡建立成功後才刪片段。錄影整合測試再次 displayNotFound:實測當下螢幕鎖定且顯示器休眠(locked=1 asleep=1),ScreenCaptureKit 回傳 0 個螢幕——即先前「原因未確認」的失敗原因;非程式錯誤,測試改為顯示器休眠時略過
- [2026-10-29] 步驟 16:文件已於 F-014 步驟 8 同步(SPEC v1.5 新增 FR-41~49 與最低版本 macOS 15、TECHNICAL-REFERENCE 與 zh 對照、README 與 zh 對照);手動測試(步驟 8、12、15,MANUAL-CHECKLIST #103–130)仍待使用者實機確認,故 Status 維持 in_progress
- 2026-11-16: 使用者回報手動測試全部通過(原話「目前都ＯＫ」,範圍選「包含 F-015～F-021」);分支早已合併進 master;結案搬到 `docs/plans/completed/`(F-022 步驟 1)。

## 7. Decision Log
- DEC-1 (2026-10-29): 最低版本提高到 macOS 15(使用者決定),改用 `SCRecordingOutput` 由系統寫檔,不自己接 `AVAssetWriter`。
- DEC-2 (2026-10-29): 錄影結果與截圖共用側邊小卡堆疊;轉 GIF 放在小卡的編輯模式(使用者決定)。
- DEC-3 (2026-10-29): GIF fps 為分段按鈕 10 / 20 / 50,預設 10(使用者決定選項;預設值為提議)。
- DEC-4 (2026-10-29): 錄影與 GIF 是獨立模組(使用者決定),結構見 §2;截圖程式只在 §2 列出的接線點改動。
- DEC-5 (提議): 一律先錄成 MP4(H.264),GIF 從 MP4 轉出;GIF 以 1x(點)尺寸輸出以控制檔案大小。
- DEC-6 (提議): ⌥⇧5 固定為錄影開始/停止;錄影選區沿用 Overlay 的即時模式;跨螢幕選區夾到選區中心點所在的螢幕。
- DEC-7 (提議): 錄影時排除 S-Shot 自身 App 的所有視窗(紅框、卡片、HUD)。
- DEC-8 (2026-10-29): MVP 不錄聲音(使用者確認 Q1「可以」)。
- DEC-9 (2026-10-29): 在錄影編輯視窗存成 GIF 或 MP4 後,小卡保留、可再存另一種格式,直到按 Save 或 ✕(使用者 Q2「保留小卡」)。
- DEC-10 (2026-10-29): 選 50 fps 不顯示檔案大小或播放相容性提示(使用者 Q3「不用提示」)。
- DEC-11 (2026-10-29): GIF 取格改用 `AVAssetReader` 依序解碼一次,每個 GIF 時間點取「該時間或之前最後一格」。原因:`AVAssetImageGenerator` 逐時間點抽格在 50 fps 時出現 -11821 解碼失敗(整合測試重現);且螢幕錄影是變動影格率,「之前最後一格」才等於當下畫面。
- DEC-12 (2026-10-29): 「全部儲存 / 全部捨棄」與結束確認都包含錄影小卡;全部儲存時錄影存成 MP4;沒有錄影時文字與 F-012 完全相同,有錄影時改為「2 張截圖、1 段錄影」(使用者選「包含錄影」)。
- DEC-13 (2026-10-29): 錄影產生小卡時不自動複製到剪貼簿(使用者選「不自動複製」)。
- DEC-15 (2026-10-29,v2): 錄影設定存在 SShotRecordCore 的 `RecordingSettings`(UserDefaults key `sshot.recording.v1`),不加進截圖的 `SShotCore.Settings`,維持 DEC-4 的模組分離。錄影快捷鍵列放在「快捷鍵」分頁,與截圖快捷鍵並列以便看到重複提示;其餘放新的「錄影」分頁。
- DEC-16 (2026-10-29,v2): 預設值沿用目前行為——游標顯示、點擊標示關、60 fps、紅框顯示、GIF 預設 10 fps、1x、無限循環。GIF「2x」= 錄影的原始像素(Retina 螢幕上為 1x 的兩倍;非 Retina 螢幕上與 1x 相同)。「只播放一次」= 不寫入循環次數。編輯視窗仍可逐次選 fps,不會改到設定的預設值。
- DEC-14 (2026-10-29): 選區畫面出現時按 ⌥⇧5 無作用,以 Esc 取消。原因:`OverlayController` 沒有從外部關閉的介面,為了讓 ⌥⇧5 取消而修改 Overlay 會動到截圖流程(違反 DEC-4)。⌥⇧5 用同一個 Carbon 後端以 id 100 註冊,不進入截圖快捷鍵設定。

## 8. Open Questions
- 無(Q1~Q3 已於 2026-10-29 由使用者回答,見 DEC-8~10)。

## 9. Handoff Manifest
- Next agent: tech-lead
- Required reading before resuming: `CLAUDE.md`、本檔、`docs/plans/active/F-012-card-batch-actions.md`、`agent_docs/TECHNICAL-REFERENCE.md`、`.claude/uiux/WORKFLOW.md`
- Current state marker: [HUMAN_ATTENTION_REQUIRED: manual-test](v3 已實作;待 v3 審查結果與使用者實機測試 #103–130)
