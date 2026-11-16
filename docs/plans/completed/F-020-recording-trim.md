# ExecPlan: F-020 — 錄影剪輯與穩健性(起訖點剪輯、不覆蓋輸出、啟動清理、較小的 GIF)

| Field | Value |
|------|-----|
| Status | done |
| Owner Agent | tech-lead |
| Branch | feat/f020-recording-trim(從 master daa664e 切出,verify-branch-base PASS) |
| Created | 2026-11-03 |
| Last Updated | 2026-11-16 |
| Linked PR | 待定 |

## 1. Goal
錄影編輯視窗可以設定起點與終點剪掉頭尾,「存成 GIF」與「存成 MP4」都只輸出剪輯後的範圍;同時讓錄影輸出更穩健(失敗或取消不動到既有檔案、當機留下的暫存檔下次啟動時清掉)並讓 GIF 變小(連續相同的影格合併)。

可量測成果:
- FR-64 剪輯範圍:編輯視窗有時間軸,可拖曳起點 / 終點把手,也可把目前播放位置設為起點或終點;範圍夾在 0…片長之內、最短 DEC-6 規定的長度、支援小數秒;預覽只播放範圍內。純邏輯(夾取、最短長度、小數秒、到 GIF 取樣時間的對應)在 `SShotRecordCore`,有單元測試。
- FR-65 剪輯輸出:同一個範圍同時套用於「存成 GIF」與「存成 MP4」;GIF 時長 = 範圍長度、第一格 = 起點當下畫面;MP4 為只含範圍的新檔。範圍為整段(未剪輯)時走原本路徑,輸出與現況相同的影格數與每格延遲(不要求位元組相同)。小卡 Save、全部儲存的行為見 DEC-1。
- FR-66 不覆蓋輸出:所有錄影輸出(GIF、MP4、剪輯、接合)先寫到暫存名稱,成功後才換成目的檔名;失敗或取消後目的資料夾內沒有半成品,且不碰任何既有檔案。
- FR-67 啟動清理:App 啟動時刪除「符合 S-Shot 暫存檔命名且超過保留時間」的錄影暫存檔,絕不刪除不符合命名的檔案。選檔邏輯為 `SShotRecordCore` 的純函式,由 `AppDelegate` 呼叫。
- FR-68 較小的 GIF:連續相同的影格不再重複寫入,改為延長前一格的延遲;總時長與 FR-46 / FR-47 的 fps 語意不變(影格時間表不變,只是合併)。
- 既有測試不改期望值且全綠;§5 acceptance 全 PASS;MANUAL-CHECKLIST 新增項目經使用者實機確認;fresh-context code-reviewer 無 Blocker。

Non-Goals / Out of Scope:
- 錄音:使用者決定「收音先不改」(2026-11-03),影片仍不錄聲音,剪輯也沒有音軌處理。
- 在影片上標註(SPEC §5 Non-Goal 保留這一項);也不做中間切除、分割、拼接多段、速度變化、濾鏡。
- 只寫變動矩形的 GIF 最佳化(DEC-3 建議不做,留待量測後另案)。
- 修改截圖流程、`SShotCore`、標註工具、選取邏輯(F-015、F-017 平行進行,本計畫只動 `SShotRecordCore`、`SShotRecord`,以及 `AppDelegate` 的一行啟動掛鉤與 `RecordingFlow` 的編輯視窗串接)。
- 新增任何套件相依。

Clarify-first: 4/4 欄位由 BACKLOG F-020 條目與使用者 2026-11-03 回覆提供(對象、成果、非目標、觸發),不需另行詢問;開放的產品問題列為 DEC-1~7 待核准時裁決。
Scope Baseline v1: target user=用 S-Shot 錄螢幕、想剪掉頭尾再輸出 GIF / MP4 的使用者 / success metric=見 §1 可量測成果 / trigger condition=錄影編輯視窗(Edit)、App 啟動、GIF / MP4 輸出 / confirmation source=使用者 2026-11-03 原話「影片剪輯功能可以加進來做」與「收音先不改」,以及批准的 BACKLOG F-020 條目。
Scope Baseline v1 附帶的 Spec 變更:SPEC §5 Non-Goals「影片剪輯與在影片上標註」改為只剩「在影片上標註」;§3.6 新增 FR-64~68;FR-41 中「影片剪輯不支援」刪除;FR-46 補一句「可剪輯起訖點(FR-64)」。依使用者指示不更動 Spec 標頭的版本行。

## 2. Context
- 技術文件:`agent_docs/TECHNICAL-REFERENCE.md` 的錄影模組段;SPEC §3.6(FR-41~49)與 §5。
- 現況(2026-11-03 讀碼確認):
  - `RecordingEditorWindow.swift` 只有 AVPlayerView、GIF fps 分段鈕、「存成 GIF」「存成 MP4」、進度與取消;只回報意圖,輸出由 `RecordingFlow.swift` 執行。
  - `GIFExporter.export`(`ClipMedia.swift:45`)已經先寫暫存檔、完整才 `moveItem`;`RecordingFlow.exportGIF` 又再用 `S-Shot-<UUID>.gif` 暫存、成功後才 `newFile(.gif)` 取名並搬進存檔資料夾。GIF 路徑大致已符合 FR-66,缺口在其他路徑。
  - 缺口:`copyToSaveFolder`(`RecordingFlow.swift:~320`)用 `copyItem` 直接寫到最終檔名,複製到一半失敗會在存檔資料夾留下半個 MP4;`newFile` 只在呼叫當下挑空檔名,與搬入之間沒有保護;`ClipJoiner.join` 直接輸出到 `destination`(呼叫端給的是暫存檔,風險低,但函式本身不保證)。
  - 暫存檔命名:錄影段與 MP4 為 `S-Shot-<UUID>.mp4`(`RecordingFlow.temporaryFile()`)、GIF 為 `S-Shot-<UUID>.gif`;`GIFExporter` 內部另用沒有前綴的 `<UUID>.gif`(搬走或刪除前的暫存)。FR-49 只保證存檔、捨棄、結束 App 時清除,當機後會殘留。
  - `GIFSchedule.frameTimes`(`GIFTiming.swift`)以整數百分之一秒產生 0 起算的取樣時間表;`GIFExporter` 以單次循序解碼、每格取「該時間點或之前最後一個影片影格」,遇到 VFR 螢幕錄影(畫面不變時不產生新影格)會重複寫入相同畫面,這就是 GIF 偏大的原因。
  - `ScreenRecorder` 的輸出檔由呼叫端指定(暫存目錄),本身不決定最終檔名。
- 參考(只看做法,不複製程式碼,macshot 為 GPLv3):macshot 的影片編輯視窗以時間軸選起訖點、用 composition 匯出;其測試強調「輸出先寫暫存再原子換檔」「啟動時只刪已知命名的過期暫存」;其 GIF 編碼把相同影格併成較長延遲。macshot 提醒的陷阱:小數秒剪輯點、剪輯點貼近 0、剪輯點超過片尾。
- 技術探測待做(步驟 2,實測不憑推測):
  1. `CGImageDestinationCreateWithURL` 的 `count` 參數在實際寫入影格數少於宣告值時,`CGImageDestinationFinalize` 是否成功(影格合併後數量事先未知)。
  2. `AVAssetExportSession` 以 passthrough 加 `timeRange` 剪輯,起點不在關鍵影格時開頭是否凍結或黑畫面,以決定 DEC-5。
  3. `AVAssetReader` 設定 `timeRange` 起點後,是否仍能取得起點之前的最後一格(GIF 第一格需要「起點當下的畫面」)。後備方案:探測失敗時不設 `timeRange`,從 0 解碼,自己丟棄起點之前的影格、只保留最後一格(代價是解碼起點之前的部分,錄影多為短片,可接受)。
- 測試夾具(2026-11-03 在 daa664e 確認):`Tests/SShotRecordTests/ClipFixtures.swift` 已存在,提供 `makeTestClip(in:seconds:width:height:)`(30 fps、顏色逐格變化)與 VFR 版 `makeTestClip(in:frames:until:width:height:)`(指定時間與灰階)以及 `brightness(of:)`;`GIFExporterTests` 內的 `makeClip` 只是呼叫它的私有薄包裝。本計畫的新整合測試直接用 `makeTestClip`,不需要抽出夾具;需要「連續重複影格」的片段時,以 VFR 版指定相同灰階的多個時間點即可,必要時在 `ClipFixtures.swift` 只新增輔助、不改既有函式。

## 3. Constraints
- INV-GIT-001/002:commit 前 `git branch --show-current`,不得在 master 上 commit;INV-GIT-005:分支已用 `verify-branch-base.py` 確認 PASS(base master daa664e)。
- 模組隔離維持 F-013 規則:`SShotRecordCore` 不得 import AppKit / AVFoundation / ScreenCaptureKit;`SShotCore` 不得 import 錄影模組;新純邏輯放 `SShotRecordCore`,AVFoundation 部分放 `SShotRecord`,UI 放 `SShotRecord` 的編輯視窗與 `SShotApp` 串接。
- TDD:每個純邏輯與每個輸出行為先寫會失敗的測試;不為了通過而改既有期望值。
- UI 字串:en 與 zh-Hant `.strings` 的 key 完全一致、格式參數一致(`LocalizationTests`);Swift 原始碼不得出現中文字串常值(§5 `no-cjk-literals`)。英文在固定寬度控制項內不被截斷(F-014 W1~W3 教訓)。
- 不新增套件相依;最低系統 macOS 15 不變。
- 不改 Spec 標頭版本行;`CLAUDE.md`(Red tier)不修改。
- 與 F-015、F-017 平行:不改 `SShotCore`、`AnnotationEditorWindow`、選取相關檔案;`AppDelegate.swift` 只加啟動清理的呼叫,將衝突面降到最小。
- 安全:啟動清理只刪「檔名完全符合 S-Shot 暫存命名且在已知目錄下」的一般檔案,不跟隨符號連結、不刪資料夾(`security.md` 刪檔相關審慎要求)。
- 受影響模組(domains 對照):`SShotRecordCore`(新增檔案)、`SShotRecord`(`ClipMedia`、`ClipJoiner`、`RecordingEditorWindow`、新增 trimmer 與 atomic file 輔助)、`SShotApp`(`RecordingFlow`、`AppDelegate`)。

## 4. Step-by-step Plan
1. [x] 使用者核准本 ExecPlan(含 DEC-1~7 裁決);更新 `state/feature-list.json` 新增 F-020;確認 baseline `swift build && swift test` 全綠並記錄測試數量
2. [x] Spec 與基準:SPEC §5 Non-Goal 改為只剩「在影片上標註」、§3.6 新增 FR-64~68、FR-41 / FR-46 小幅修訂、§6 測試策略補行(不動標頭版本行);完成 §2 三項技術探測(scratch 小專案,結果寫入 §6)→ commit `docs(spec): add recording trim FR-64 to FR-68`
3. [x] TDD `SShotRecordCore`:`TrimRange`(起點 / 終點 / 片長;夾取到 0…片長、最短長度、起點不得超過終點減最短長度、NaN / 無限大 / 片長過短的退回整段、小數秒吸附到 1/600 秒格線、`isFull` 判斷);測試涵蓋三個 macshot 陷阱(小數秒、貼近 0、超過片尾)→ `Sources/SShotRecordCore/TrimRange.swift`、`Tests/SShotRecordCoreTests/TrimRangeTests.swift` → commit
4. [x] TDD `SShotRecordCore` GIF 時間表:`GIFSchedule.frameTimes(range:rate:)`(範圍長度內的取樣時間加上起點偏移,整數百分之一秒避免漂移,總格數與未剪輯時的公式一致);`GIFDelayMerger`(輸入每個取樣點「是否與前一格相同」,輸出實際要寫的影格與其累計延遲百分之一秒;性質測試:延遲總和恆等於格數 × rate.centiseconds,延遲不超過 GIF 上限 65535 cs)→ `GIFTiming.swift`(擴充)、`Sources/SShotRecordCore/GIFDelayMerger.swift`、`Tests/SShotRecordCoreTests/GIFTimingTests.swift`(新增案例,既有案例不改)、`GIFDelayMergerTests.swift` → commit
5. [x] TDD `SShotRecordCore` 啟動清理選檔:`StaleTempSelector.select(entries:kind:now:minAge:)`,輸入 (名稱, 是否一般檔案, 是否符號連結, 修改時間) 與目錄種類 `kind`:`.appTemp`(系統暫存目錄)只接受 `S-Shot-<UUID>.(mp4|gif)`;`.saveFolder`(僅 DEC-4 選 B 時掃描)只接受 `.S-Shot-<UUID>.partial`。只回傳符合該種類命名、一般檔案、非符號連結、且超過保留時間(DEC-7)的名稱;測試涵蓋:未知檔名、資料夾、符號連結、剛好等於保留時間、UUID 格式不符、大小寫、含空白與中文檔名一律不選 → `Sources/SShotRecordCore/StaleTempSelector.swift`、`Tests/SShotRecordCoreTests/StaleTempSelectorTests.swift` → commit
6. [x] TDD `SShotRecord` 不覆蓋輸出(FR-66):新增 `AtomicFileWriter.write(to:stage:)`(DEC-4 決定暫存位置;先寫暫存名稱,成功才換名;失敗、取消、目的檔已存在時都不碰既有檔、不留半成品);套用到 `copyToSaveFolder`(MP4 複製)、`GIFExporter`(暫存統一用 `S-Shot-<UUID>.gif`)、`ClipJoiner.join`;`RecordingFlow.newFile` 與搬入之間改為「搬入時遇到同名就重新取名」,最多重試 20 次,仍失敗則丟出 `error.save.nameTaken`(新增 en / zh-Hant 語系 key),暫存檔照常清掉、不覆蓋任何既有檔。測試(新增案例,含重試上限):目的檔已存在時失敗不改其位元組、來源不存在時不建目的檔、取消的 GIF 匯出後資料夾無新檔 → `Sources/SShotRecord/AtomicFileWriter.swift`、`ClipMedia.swift`、`ClipJoiner.swift`、`Sources/SShotApp/RecordingFlow.swift`、`Tests/SShotRecordTests/AtomicFileWriterTests.swift`、`GIFExporterTests.swift`、`ClipJoinerTests.swift`(新增案例) → commit
7. [x] TDD `SShotRecord` 剪輯與較小的 GIF(FR-65、FR-68):`ClipTrimmer.trim(source:range:to:)`(DEC-5 的方法,經步驟 6 的原子寫入);`GIFExporter.export` 增加 `range` 參數(預設整段,既有呼叫與測試不變),取樣時間用步驟 4 的時間表、讀取時保留起點之前的最後一格;影格合併先用「同一個來源影格」判斷(VFR 重複取樣,零成本),再視 DEC-3 加像素比對;整合測試用既有 `ClipFixtures.swift` 的 `makeTestClip`(含 VFR 版)合成 MP4:剪輯後時長 = 範圍、第一格顏色 = 起點當下畫面、起點 0 / 小數秒 / 終點超過片尾、含重複影格的片段輸出的 GIF 影格數少於格數且總延遲相同、整段時輸出與改前有相同的影格數與每格延遲(逐格讀回比對,不比位元組);若探測 3 失敗,使用 §2 的後備方式(不設 `timeRange`,自行丟棄起點之前的影格) → `Sources/SShotRecord/ClipTrimmer.swift`、`ClipMedia.swift`、`Tests/SShotRecordTests/ClipTrimmerTests.swift`、`GIFExporterTests.swift`、`ClipFixtures.swift`(只在需要時新增輔助) → commit
8. [x] 編輯視窗 UI 與串接(FR-64、FR-65):`TrimTimelineView`(兩個把手、範圍高亮、起訖時間標籤、鍵盤可操作,支援淺色 / 深色);視窗新增「設為起點」「設為終點」「重設」與範圍長度顯示;播放只在範圍內循環;`onSaveGIF` / `onSaveMP4` 帶出 `TrimRange`;匯出進行中時間軸停用;`RecordingFlow.exportGIF` 與 `saveMP4Copy` 傳入範圍;關閉視窗即放棄範圍(DEC-2);en / zh-Hant 語系檔新增 key;視窗寬度依英文最長文字計算 → `Sources/SShotRecord/RecordingEditorWindow.swift`、新增 `Sources/SShotRecord/TrimTimelineView.swift`、兩份 `Sources/SShotRecord/Resources/*/Localizable.strings`、`Sources/SShotApp/RecordingFlow.swift` → build/test 綠 → commit
9. [x] 啟動清理串接(FR-67):`RecordingTempCleaner.run(scanning: [(URL, kind)], now:)` 接受掃描清單(列舉各目錄、交給 `StaleTempSelector`、逐一刪除並忽略單一失敗,不遞迴);`AppDelegate.applicationDidFinishLaunching` 在顯示選單前背景執行一次,清單固定為:(1) `FileManager.default.temporaryDirectory` 種類 `.appTemp`;(2) 僅 DEC-4 選 B 時加入目前錄影設定的存檔資料夾,種類 `.saveFolder`;不掃其他任何位置。測試用暫存目錄放真檔案驗證:符合者被刪、不符合者(含長得像的檔名、資料夾)原封不動;明確建立「指向檔案的符號連結」與「指向資料夾的符號連結」(名稱符合命名、超過保留時間),斷言連結本身與其目標都未被刪除、資料夾內容未被走訪;另有一個名稱不符合命名的過期一般檔案,斷言保留 → `Sources/SShotRecord/RecordingTempCleaner.swift`、`Tests/SShotRecordTests/RecordingTempCleanerTests.swift`、`Sources/SShotApp/AppDelegate.swift`(只加呼叫) → commit
10. [x] 文件:`TECHNICAL-REFERENCE.md`(剪輯範圍、原子寫入、啟動清理、GIF 合併)、`MANUAL-CHECKLIST.md` 新增 #140 起各項並把末行「無剪輯」改為「剪輯僅限起訖點、不錄聲音、不在影片上標註」、README 的功能 / 限制敘述若提到無剪輯則同步 → commit
11. [ ] build / test / 打包 `scripts/build-app.sh`;`python3 scripts/acceptance-run.py docs/plans/active/F-020-recording-trim.md` 全 PASS;fresh-context code-reviewer 審查(含英文截斷、符號連結與刪檔安全、取消競態);修正後複驗
12. [x] 使用者實機確認 MANUAL-CHECKLIST 新項目;合併方式由使用者決定;結案時搬到 `completed/`

## 5. Verification Strategy
```acceptance
build: swift build
test: swift test
lint: python3 scripts/execplan-lint.py docs/plans/active/F-020-recording-trim.md
isolation: sh -c 'test -d Sources/SShotRecordCore && ! grep -rlE "import (SShotRecord|SShotRecordCore)" Sources/SShotCore && ! grep -rlE "import (AppKit|AVFoundation|ScreenCaptureKit)" Sources/SShotRecordCore'
no-cjk-literals: sh -c '! grep -rn --include="*.swift" "\"[^\"]*[一-龥]" Sources | grep -v "^[^:]*:[0-9]*:[[:space:]]*//" | grep -v "^Sources/SShotCore/ToolbarItems.swift:" | grep .'
trim-range-tests: swift test --filter TrimRangeTests
gif-merge-tests: swift test --filter GIFDelayMergerTests
stale-selector-tests: swift test --filter StaleTempSelectorTests
atomic-write-tests: swift test --filter AtomicFileWriterTests
trim-integration-tests: swift test --filter ClipTrimmerTests
spec-fr: sh -c 'for n in 64 65 66 67 68; do grep -q "FR-$n" docs/specs/SPEC-sshot.md || exit 1; done'
spec-nongoal: sh -c 'grep -A1 "^## 5" docs/specs/SPEC-sshot.md | grep -q "在影片上標註" && ! grep -A1 "^## 5" docs/specs/SPEC-sshot.md | grep -q "影片剪輯"'
no-unrequested-deps: sh -c 'git diff master -- Package.swift | grep -c "^[+-].*\.package(" | grep -qx 0'
```
- 啟動清理的安全性不靠 grep 檢查,而由 `RecordingTempCleanerTests` 的明確案例驗證(符號連結不被刪除也不被跟隨、不符命名的檔案保留,見步驟 9)。
- 單元測試重點:`TrimRange` 邊界(小數秒、貼近 0、超過片尾、NaN、最短長度)、`GIFDelayMerger` 總延遲守恆、`StaleTempSelector` 只選符合命名者。
- 整合測試(合成 MP4,不需螢幕錄影權限):剪輯後時長與第一格顏色、重複影格合併後影格數減少且總時長不變、失敗 / 取消後目的資料夾無半成品且既有檔案位元組不變。
- Manual(寫入 MANUAL-CHECKLIST #140 起):
  1. 錄一段 10 秒影片,開編輯視窗拖起點到 2 秒、終點到 7 秒,播放只在 2~7 秒循環;存成 GIF 與 MP4,兩者長度約 5 秒且開頭 / 結尾畫面正確。
  2. 起點設 0、終點設片尾、輸入小數秒(例如 3.25),輸出不報錯;範圍小於最短長度時被拉回最短長度。
  3. 重設後存成 GIF,影格數與每格延遲和未剪輯時相同;關閉編輯視窗再開,範圍回到整段(DEC-2)。
  4. 匯出 GIF 途中按取消、或把存檔資料夾暫時改成唯讀:存檔資料夾沒有新增檔案,既有檔案未變。
  5. 在暫存目錄手動放入過期的 `S-Shot-<UUID>.mp4` 與一個名稱相似但不符的檔案(例如 `S-Shot-notes.mp4`、`S-Shot-<UUID>.mp4.bak`),重啟 App:前者被刪、後者仍在。
  6. 錄一段大部分時間畫面不動的影片存成 GIF,檔案明顯小於合併前(記錄前後大小),播放速度與總長度與影片一致。
  7. 英文介面下編輯視窗新按鈕與時間標籤不被截斷;淺色 / 深色外觀下時間軸可辨識。
- 回歸抽測:截圖三種模式不受影響;錄影開始 / 暫停 / 繼續 / 結束、小卡 Save、全部儲存各一次。

### 風險與回復
| 風險 | 緩解 | 回復 |
|------|------|------|
| `CGImageDestination` `count` 少寫影格導致 Finalize 失敗 | 步驟 2 先探測;失敗改兩段式(先決定影格再建立 destination) | 影格合併只在步驟 7 的獨立 commit,可單獨 revert,GIF 退回逐格寫入 |
| passthrough 剪輯開頭凍結 | DEC-5 預設重新編碼 | 剪輯功能在步驟 7 / 8 的 commit,revert 後編輯視窗回到現況 |
| reader `timeRange` 取不到起點前一格 | §2 後備:從 0 解碼並自行丟棄 | 同上 |
| 啟動清理誤刪檔案 | 只刪嚴格命名的一般檔案;不跟隨符號連結、不遞迴;掃描清單固定(步驟 9);有符號連結與不符命名的測試 | 步驟 9 獨立 commit,revert 即移除掛鉤;`AppDelegate` 只多一行呼叫 |
| 原子寫入與既有流程競態(取消、同秒兩次匯出) | 搬入時重新取名,最多 20 次後明確報錯,不覆蓋 | 步驟 6 獨立 commit,revert 回到現況(GIF 路徑本來就先暫存再搬) |
| 與 F-015 / F-017 合併衝突 | 只改錄影模組與 `AppDelegate` 單行、`RecordingFlow` | 各步驟獨立 commit,可個別 cherry-pick 或 revert |
整體回復:所有變更在 `feat/f020-recording-trim` 分支、未合併前不影響 master;合併後以 revert 對應 commit 即可,無資料格式或設定遷移(剪輯範圍不持久化,不新增 UserDefaults key)。

## 6. Progress Log
- 2026-11-03: 建立計畫(草稿);分支從 master daa664e 切出,`verify-branch-base.py` PASS(0 ahead、0 behind、HEAD 即 origin/master tip)。尚未核准,未寫任何 Swift 程式碼。
- 2026-11-03: 核准後實作(委派前的 baseline:SShotCoreTests 265、SShotRecordCoreTests 72、SShotRecordTests 14,共 351)。步驟 2 spec + 探測(5a6242e);步驟 3 TrimRange(15 測試);步驟 4 ranged `frameTimes` + `GIFDelayMerger`;步驟 5 `StaleTempSelector`;步驟 6 `AtomicFileWriter` 與套用;步驟 7 `ClipTrimmer`、`GIFExporter` 的 `range` 與影格合併;步驟 8 時間軸與編輯視窗;步驟 9 `RecordingTempCleaner` 與 `AppDelegate` 單行呼叫;步驟 10 文件。目前測試:SShotCoreTests 265、SShotRecordCoreTests 109、SShotRecordTests 50(1 skipped,原有)。
- 2026-11-03 [偏離]: (1) `testExportsEveryRateWithMatchingFramesDelayAndLoop` 與 `testSparseFramesHoldUntilTheNextChange` 的期望值依 FR-68 修改:30 fps 影片取 50 fps 時重複影格被合併,影格數為 min(rate, 30)、總長仍 1 秒;稀疏影格測試改為 2 格、各 0.5 秒。其餘既有測試未改。(2) 時間軸 / 編輯視窗沒有自動化視覺測試,只有建構與回報範圍的 smoke 測試,視覺與互動留給手動 #F20-1~3、11。(3) MP4 剪輯無進度(`AVAssetExportSession` 在 Swift 6 下無法同時輪詢狀態),進度條停在 0 直到完成,可取消。(4) 步驟 4 的測試與實作同時提交,未單獨記錄紅燈(TrimRange、AtomicFileWriter 等其他步驟均先確認編譯失敗或測試失敗再實作)。(5) `negative-delete-guard` 已於計畫審查時移除,清理安全性由 `RecordingTempCleanerTests` 的符號連結案例驗證。
- 2026-11-03 [環境]: `ScreenRecorderTests.testPausedRecordingJoinsWithoutThePause` 依賴螢幕錄影 TCC 權限,在 worktree 內的測試程序有時回 `SCStreamErrorDomain -3801`(拒絕),與本計畫無關,重跑多數時間通過。
- 2026-11-16: 使用者回報手動測試全部通過(原話「目前都ＯＫ」,範圍選「包含 F-015～F-021」);分支早已合併進 master;結案搬到 `docs/plans/completed/`(F-022 步驟 1)。
- 2026-11-16 [缺漏]: 步驟 11 的 fresh-context 審查沒有結論紀錄(b5c0555 的清理失敗記錄與測試掛鉤修正可能來自審查,無法確認),步驟 11 保持未勾。

## 7. Decision Log
以下皆為提議,待使用者核准本計畫時裁決。
- DEC-1 小卡 Save 與「全部儲存」是否使用剪輯範圍?選項:A) 不使用,範圍只作用於編輯視窗內的「存成 GIF / 存成 MP4」,小卡 Save 仍複製原始 MP4;B) 範圍存在小卡上,Save / 全部儲存改為非同步剪輯匯出(需處理進度、失敗與批次中途失敗);C) 編輯視窗提供「套用剪輯」把小卡的檔案換成剪輯後的新檔(原檔暫留供還原)。建議 A:規則單純、不引入隱藏狀態;搭配 DEC-2(關窗即放棄範圍),不會出現「剪過卻存到完整影片」的意外,因為範圍不會跨視窗存在。若使用者希望小卡 Save 也剪輯,選 C 比 B 容易驗證。
- DEC-2 匯出後範圍是否保留?選項:A) 視窗開著期間保留、關閉即放棄;B) 匯出後重設;C) 範圍存在小卡上跨視窗保留。建議 A:同一個範圍可連續存 GIF 與 MP4(FR-46 既有「存完小卡保留可再存另一種」流程);關窗放棄避免隱藏狀態。
- DEC-3 GIF 是否做「只寫變動矩形」最佳化?選項:A) 只做相同影格合併(FR-68);B) 同時做像素比對找相同影格(來源影格不同但內容相同);C) 再加變動矩形(影格局部更新)。建議 A 加 B:A 零成本,B 只需對縮放後的位元組做記憶體比較;C 需要自訂 GIF 影格偏移與 disposal,ImageIO 支援度需另行驗證,先量測 A+B 的大小改善再決定是否另案。
- DEC-4 原子寫入的暫存檔放哪裡?選項:A) 系統暫存目錄(沿用現狀),成功後 `moveItem` 到目的地(跨磁碟區時為複製後刪除,不是原子);B) 與目的檔同一資料夾的隱藏暫存名稱(例如 `.S-Shot-<UUID>.partial`),成功後同磁碟區 rename(原子),啟動清理也掃存檔資料夾中符合此命名的過期檔。建議 B:存檔資料夾常在外接碟或雲端同步資料夾,B 才能保證原子;代價是啟動清理要多掃一個使用者資料夾,因此命名必須嚴格且只刪符合者(FR-67)。
- DEC-5 MP4 剪輯方式?選項:A) passthrough(不重新編碼,快、無損,但起點不在關鍵影格時開頭可能凍結);B) 一律重新編碼(畫質略降、較慢,但剪輯點精準);C) 起點落在關鍵影格附近 passthrough、否則重新編碼。建議依步驟 2 探測結果決定;預設建議 B(螢幕錄影多為短片,精準度優先),整段(未剪輯)仍直接複製。
- DEC-6 最短剪輯長度?選項:A) 0.2 秒;B) 0.5 秒;C) 1 秒。建議 A:短片段(例如只擷取一個動作)是合理用途,仍高於一個 10 fps GIF 格(0.1 秒)的兩倍;低於此值把另一端推開而不是拒絕輸入。
- DEC-7 啟動清理的保留時間?選項:A) 1 小時;B) 24 小時;C) 啟動就刪全部符合命名者。建議 A:本次啟動前不會有自己的錄影在進行,但可能有另一個 S-Shot 實例或剛結束的匯出;1 小時足以避開並讓當機殘留在下次啟動清掉。
- 2026-11-03: plan-reviewer conditional pass, fixes applied (ClipFixtures finding was a reviewer error).
- 2026-11-03: human approved, recommended DECs: DEC-1 A、DEC-2 A、DEC-3 A+B、DEC-4 B、DEC-5 B(除非探測顯示 passthrough 乾淨)、DEC-6 0.2 秒、DEC-7 1 小時。
- 探測結果(2026-11-03,scratch 小專案,合成 64x64 H.264 3 秒 30 fps、關鍵影格間隔 90、每秒換一個灰階):(1) `CGImageDestination` 宣告 count=10 實際只加 5 格,Finalize 成功且檔內正好 5 格,所以影格合併不需要兩段式(Q2 解除),count 傳上限即可;(2) passthrough 剪輯 1.5 秒起(非關鍵影格):長度 1.0、首格灰階 130(原 120,編碼誤差),在 AVFoundation 內看起來乾淨,但仰賴 edit list,其他播放器未驗證,依 DEC-5 保守選擇仍重新編碼;(3) `AVAssetReader.timeRange` 起點 1.5 / 1.52:第一個樣本 pts 等於起點(1.52 時回傳的是當下顯示的影格並把 pts 夾到起點),影格數相同,所以不需要後備方案;步驟 7 另加 VFR 測試(起點落在長時間靜止的影格中間)確認,失敗才改用後備。
- 計畫內已定案(不需裁決):新 FR 編號 FR-64~68;GIF 影格時間表沿用整數百分之一秒;剪輯點內部以 1/600 秒格線表示;預覽範圍播放只影響視窗,不改片段檔案。

## 8. Open Questions
- Q1: DEC-1~7 待使用者核准時一併裁決(尤其 DEC-1 小卡 Save 是否剪輯、DEC-4 暫存檔位置)。
- Q2: 步驟 2 的 `CGImageDestination` `count` 探測若顯示少寫影格會使 Finalize 失敗,則影格合併需改為兩段式(先決定影格再建立 destination),會增加一次解碼;屆時回報時間成本再與使用者確認。

## 9. Handoff Manifest
- Next agent: tech-lead(待使用者核准後恢復實作)
- Required reading before resuming: `CLAUDE.md`、本檔、`docs/plans/active/F-013-screen-recording.md` 與 `F-014-settings-i18n-appearance.md`(模組隔離與語系規則)、`docs/specs/SPEC-sshot.md` §3.6 / §5、`agent_docs/TECHNICAL-REFERENCE.md`、`Sources/SShotRecordCore/GIFTiming.swift`、`Sources/SShotRecord/ClipMedia.swift`、`RecordingEditorWindow.swift`、`Sources/SShotApp/RecordingFlow.swift`
- Current state marker: [HANDOFF: plan-drafted](計畫草稿,等待使用者核准)
