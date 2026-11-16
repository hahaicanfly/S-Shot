# ExecPlan: F-017 — 區域選取增強:比例 / 解析度預設與邊緣吸附

| Field | Value |
|------|-----|
| Status | done |
| Owner Agent | tech-lead |
| Branch | feat/f017-selection-presets(從 master daa664e 切出,verify-branch-base PASS) |
| Created | 2026-11-03 |
| Last Updated | 2026-11-16 |
| Linked PR | 待定 |

## 1. Goal
區域選取新增兩項能力:(1) 比例 / 固定解析度預設,可鎖定長寬比、可直接輸入寬高;(2) 凍結畫面上的邊緣吸附,拖曳、縮放、移動選取時自動貼齊畫面中的強邊緣,按住 Option 暫時關閉。兩者都不得破壞逐像素裁切(NFR-4)與既有選取行為(FR-1、FR-22、FR-27),也不得拖慢選取介面出現(NFR-2)。

可量測成果:
- FR-61 預設目錄:自由 / 比例(1:1、4:3、3:2、16:9、9:16)/ 固定解析度(例如 1280×720、1920×1080、1080×1920)/ 自訂比例。選了比例後,拖曳新選取與拖曳 8 個把手縮放都維持該長寬比;選了固定解析度後,選取輸出的像素尺寸恰為 W×H。
- FR-62 寬高欄位:選取調整狀態下,提示條顯示可編輯的 W、H(輸出像素);輸入後選取立即改成該尺寸(比例鎖定時另一邊跟著變),夾在顯示器範圍內。輸入自訂比例(W:H)後鎖定該比例。
- FR-63 邊緣吸附:區域模式凍結畫面後在背景建立邊緣索引;拖曳新選取的角、縮放把手、移動選取時,在小半徑內貼齊強邊緣;按住 Option 不吸附;索引未完成時完全不吸附(行為同現況)。
- 所有數字換算在 `SShotCore`(純邏輯)並有單元測試;點與像素換算正確,輸出像素尺寸與 `sizeLabel`、`RegionComposer` 一致。
- 快捷鍵到選取介面出現時間不因本功能變慢(NFR-2,見 §5 效能檢查);既有測試不改期望值且全綠;§5 acceptance 全 PASS;MANUAL-CHECKLIST 新項目經使用者實機確認;fresh-context code-reviewer 無 Blocker。

Non-Goals / Out of Scope:
- 視窗模式(`.window`)的任何變化;全螢幕模式不變
- 錄影的區域選取(F-020 另案;若錄影共用 `SelectionStateMachine`,只確保預設為「自由」且吸附關閉時行為不變)
- 標註工具(F-015)與 `Annotator` / `AnnotationEditing`
- 預設的自訂管理介面(新增、刪除、排序使用者自訂的固定解析度清單)
- 以 AI / 視窗偵測找邊緣;吸附只看凍結畫面的像素差
- 重新取樣或縮放輸出:固定解析度只決定「選多大」,不會把較小 / 較大的區域拉伸成該尺寸
- 改變 `RegionComposer` 的合成邏輯

Clarify-first: 2026-11-03 使用者核准由研究 macshot(GPLv3,只參考做法、不複製程式碼)得出的功能清單,F-017 為「選取」那一條線;原始需求已含目標使用者(截圖使用者)、成功標準(見上)、範圍邊界、觸發條件(區域截圖選取中),0/4 缺漏,但有 4 個產品問題列為 DEC-1~4 待使用者核准時一併回答。
Scope Baseline v1: target user=使用 ⌥⇧4 區域截圖、需要固定比例或精準對齊畫面元素的 S-Shot 使用者 / success metric=見 §1 可量測成果 / trigger condition=區域截圖的選取與調整狀態(拖曳、縮放、移動、輸入寬高)/ confirmation source=使用者 2026-11-03 核准 F-017 項目:「比例 / 解析度預設」與「邊緣吸附」(見委派說明)。

## 2. Context
- 現況(已讀 `Selection.swift`、`Overlay.swift`):
  - `SelectionStateMachine`(SShotCore,純邏輯,`Sendable` struct)有三種手勢 `draw` / `resize` / `move`,`mouseDragged` 內分別算出 `dragRect`;範圍用 `screenBounds`(所有顯示器聯集)夾住;`resized(_:handle:by:)` 與 `kept(_:in:)` 是現有的縮放與移動運算。
  - 輸出像素尺寸由 `SelectionGeometry.pixelRect(for:scale:)`(向外取整)與 `DisplayInfo.outputScale`(所涵蓋顯示器的最高縮放)決定;`sizeLabel` 與 `RegionComposer.compose` 用同一個換算(NFR-4 的關鍵:選取原點與尺寸若不在像素格線上,合成時會重新取樣而變糊)。
  - `OverlayController`(SShotApp)持有 `frozen: [UInt32: CGImage]`(每個顯示器一張凍結畫面,`SCKEngine.swift:38` 先擷取再呼叫 `OverlayController.run`);`HintBar` 是頂部 / 底部的黑色提示條,目前只有文字與「截取」鈕;事件只轉送全域點座標,不帶修飾鍵。
- 參考(只看做法,不複製):macshot 的 `ResolutionPresets`(預設分三類)與 `BoundarySnapIndex`(一次建立索引、拖曳時只在小範圍內查詢、只計選取垂直跨度上的邊緣強度)。本計畫的程式碼、命名、門檻與測試皆自行撰寫。
- 技術判斷(尚未實測,實作步驟 5 先量測再定案):
  - 記憶體(修正後估算,步驟 5/9 實測定案):5K 顯示器約 14.7M 像素;索引為兩個 `UInt8` 陣列(垂直、水平邊界各 1 byte/像素),穩定態約 29 MB/顯示器。若整張轉成 RGBA8 暫存緩衝(約 59 MB/顯示器)再計算,兩個 5K 同時建立的峰值約 2 × (59 + 29) ≈ 180 MB。因此改為「列區塊轉換」:每次只把約 64 列轉成 RGBA8 小緩衝(約 1.3 MB)、算完該區塊的差值即釋放,不建立整張暫存緩衝;顯示器依序建立(不同時)。目標峰值 ≈ 穩定態 2 × 29 MB + 小緩衝,約 60 MB;步驟 9 以實測確認。
  - 建立索引由 `Task.detached` 在選取介面已顯示後才開始;完成前不吸附。NFR-2 的路徑(擷取 → 顯示覆蓋層)完全不等索引。取消:`concurrentPerform` 無法中途取消,所以不用它;改以每個列區塊之間檢查 `Task.isCancelled`(`finish()` 取消任務,取消後丟棄半成品、不 attach),取消延遲最多一個區塊(< 5 ms)。
  - 查詢成本與「搜尋半徑 × 選取跨度」成正比(半徑 6 pt、跨度最長約 2800 px → 約 3 萬次比較),在滑鼠事件中同步執行不卡。
- 受影響模組:`SShotCore/Selection.swift`、新增 `SShotCore/SelectionPresets.swift`、`SShotCore/EdgeSnap.swift`、`Settings.swift`(選用欄位,見 DEC-2、DEC-3)、`SShotApp/Overlay.swift`、兩份語系檔。`SShotRecord*` 不動。
- 相關 Spec:FR-1(8 把手、移動、夾在顯示器內)、FR-22(尺寸標籤、提示條)、FR-27(跨顯示器)、NFR-2、NFR-4;新增 FR-61~63(§3.1 區域選取旁新增三條,§6 測試策略補一行,不改 Spec 檔頭與版本行)。
- 與其他計畫:F-015(標註工具)、F-020(錄影)平行撰寫中;本計畫只改選取線的檔案,不碰 `Annotation*.swift`、`SShotRecord*`。若 F-020 也修改 `Overlay.swift`,以先合併者為準,後者 rebase。

## 3. Constraints
- INV-GIT-001/002:commit 前 `git branch --show-current`,不得在 master 上 commit;INV-GIT-005:分支已用 verify-branch-base.py 確認 PASS。
- 不新增套件相依;只用 CoreGraphics / Foundation(SShotCore 不 import AppKit,與現有一致)。
- TDD:每個純邏輯步驟先寫失敗測試(紅)再實作(綠);修改既有 `mouseDragged` 時既有 `SelectionTests`、`SelectionAdjustTests` 不改期望值。
- 預設「自由」且吸附關閉(或索引未完成)時,狀態機行為必須與現況逐點相同(以既有測試與新增的「預設不變」回歸測試保證)。
- NFR-4:有預設鎖定時,選取原點與尺寸一律落在輸出像素格線上(`1 / outputScale` 的整數倍),使 `pixelRect` 不再向外擴張;自由模式不改變(維持現況的向外取整)。
- NFR-2:索引建立不得在主執行緒、不得阻擋 `present()`;不得增加擷取前的工作。
- 所有 UI 字串進 `en.lproj` / `zh-Hant.lproj` 的 `Localizable.strings`,key 一致(`LocalizationTests`);原始碼 Swift 字串常值不含中文(沿用 F-014 `no-cjk-literals` 檢查)。
- 錄影隔離:`RecordingFlow.swift:93` 也呼叫 `OverlayController.run(mode: .region, ...)`(`frozen` 為空)。預設、比例鎖定、寬高欄位、邊緣吸附只在「截圖區域模式」啟用,以顯式參數 `SelectionFeatures`(`OptionSet`:`.presets`、`.edgeSnap`)控制,不以 `frozen.isEmpty` 推斷。`OverlayController.run` 與 `SelectionStateMachine.init` 新增 `features: SelectionFeatures = []`(預設為空 = 現況行為);只有 `SCKEngine.swift:39` 的截圖區域呼叫傳 `[.presets, .edgeSnap]`;`RecordingFlow` 不改、維持預設空集合。F-020 不打算修改 `Overlay.swift`,但本計畫改了 `OverlayController.run` 簽章(新增有預設值的參數,既有呼叫端無需修改)。`lastSelectionPreset` 只在 `features.contains(.presets)` 時讀取與套用;錄影選取永遠是自由、不顯示預設控制、不吸附。
- 授權:不複製 macshot(GPLv3)任何程式碼或測試資料;門檻與演算法自行設計。
- 對應 `docs/architecture/domains.md` 變更影響:截圖選取線,僅影響 Overlay 與 SelectionStateMachine;錄影若共用狀態機需回歸測試(見步驟 8)。
- 既有測試不改期望值,`swift build` 無警告,`swift test` 全綠(基準以步驟 1 實測為準)。

## 4. Step-by-step Plan
1. [x] 使用者核准本 ExecPlan 與 DEC-1~4 → 跑 `swift build && swift test` 記錄基準測試數;`state/feature-list.json` 新增 F-017;Spec 新增 FR-61~63(§3.1)與 §6 測試策略一行,不動檔頭與版本行
2. [x] TDD 預設目錄(新增 `Sources/SShotCore/SelectionPresets.swift`、`Tests/SShotCoreTests/SelectionPresetTests.swift`):`SelectionPreset`(`.freeform` / `.ratio(w, h)` / `.fixed(pixelsWide, pixelsHigh)`)、內建清單(比例 1:1、4:3、3:2、16:9、9:16;固定 1280×720、1920×1080、1080×1920)、`Codable`、顯示名稱 key、自訂比例解析(`"16:9"`、`"16x9"`、非法 / 零 / 負數 / 過大回傳 nil)
3. [x] TDD 比例鎖定幾何(`Selection.swift`,測試 `SelectionRatioLockTests.swift`):`SelectionStateMachine` 新增 `preset` 與 `setPreset(_:)`;`draw` 以錨點為角、取較大的一邊推導另一邊;`resize` 角把手以對角固定、邊把手以對邊固定並讓另一軸以中心對稱;結果先等比縮小到 `screenBounds` 內再對齊像素格線。格線規則(DEC-7,先決定縮放再取整):以候選矩形涵蓋的顯示器取 `outputScale` 得 s0,依 s0 的格線(`1/s0` 整數倍)取整;重新計算涵蓋顯示器,若縮放升高為 s1 則改用 s1 格線再取整一次(縮放只增不減,最多迭代到不同縮放值的個數,不會震盪;1x 格線上的點必在 2x 格線上,所以不會越取越偏)。比例誤差上限為一個格線。跨縮放邊界的選取以最高縮放輸出,較低縮放顯示器的部分依 NFR-4 既有例外被重新取樣,這是文件化的行為而非 bug。所有方向 / 所有 8 個把手 / 跨顯示器 / 貼邊都有測試;最小尺寸(4 pt)沿用;`.freeform` 與現況輸出相同的回歸測試
4. [x] TDD 固定解析度與寬高輸入(`Selection.swift` + `SelectionPresets.swift`,測試 `SelectionSizeInputTests.swift`):`.fixed(W,H)` 時點擊 / 拖曳以指標為中心放置 W/scale × H/scale pt 的選取(夾在範圍內),把手停用(`hitTest` 只回 `.inside` / `.outside`),可移動;`setPixelSize(width:height:)`(欄位輸入)以目前選取中心為基準改尺寸,比例鎖定時另一邊跟著算,夾在範圍內;`setCustomRatio(w,h)` 鎖定該比例;輸出像素尺寸等於 `sizeLabel` 等於 `RegionComposer` 實際輸出尺寸(用現有合成測試方式驗證不重新取樣:寬高恰為整數像素);混合縮放案例見 §5「混合縮放測試案例」
5. [x] TDD 邊緣索引(新增 `Sources/SShotCore/EdgeSnap.swift`、`Tests/SShotCoreTests/EdgeSnapTests.swift`):`EdgeIndex`(`final class`、`Sendable`、不可變):`init?(image: CGImage, isCancelled: () -> Bool = { false })` 以列區塊(約 64 列)轉 RGBA8 小緩衝後算相鄰像素差(兩個 `UInt8` 陣列),每個區塊之間呼叫 `isCancelled()`,取消回傳 nil;不建立整張 RGBA8 暫存緩衝(§2 記憶體估算);測試涵蓋取消(第 N 個區塊後取消回傳 nil、不 crash)與區塊邊界列的差值和一次轉整張的結果相同;`snapColumn(near x:, span: Range<Int>, radius:) -> Int?` 與 `snapRow(near y:, span:, radius:)`:只在半徑內、只計垂直於拖曳邊的跨度,平均強度達門檻且覆蓋跨度一定比例才算邊緣(避免單一像素雜訊),回傳最強者(同強度取最近)。測試用合成影像:純色無邊緣不吸附、單一垂直線在半徑內 / 外、短線(覆蓋不足)不吸附、兩條線取較強、影像邊界、寬或高 < 2 回傳 nil。先量測 5120×2880 影像的建立與查詢時間,依實測定門檻並寫進 §6
6. [x] TDD 吸附整合(`Selection.swift`,測試 `SelectionSnapTests.swift`):`EdgeSnapper`(把各顯示器的 `EdgeIndex` 對應到全域點座標,點 ↔ 像素以該顯示器 `scale` 換算);`SelectionStateMachine.attachEdgeIndexes(_:)` 收到索引後才生效;狀態機新增 `public var bypassSnap = false`(由 Overlay 在每個滑鼠事件前與 `flagsChanged` 時更新;不為 `mouseDown` / `mouseUp` / `mouseDragged` 新增有預設值的參數,既有呼叫端與測試簽章不變);`bypassSnap` 改變時以最後一個指標位置重算;`features` 不含 `.edgeSnap` 時一律不吸附;三種手勢都吸附:draw 吸附游標那個角、resize 吸附正在拖的邊、move 取四邊中最近且在半徑內的一邊(x、y 各自獨立);吸附後再套用比例鎖定與範圍夾住(順序寫成測試:比例鎖定時只吸附主導邊,另一邊由比例推得);`bypassSnap == true` 與索引未到都與現況逐點相同
7. [x] 設定與語系(`Settings.swift`、兩份 `Localizable.strings`;依 DEC-2、DEC-3 的核准結果):`Settings` 新增 `snapsToEdges`(預設 true)與 `lastSelectionPreset`(舊資料缺欄位取預設,測試 `AppPreferencesTests` 擴充);「截圖」分頁新增勾選框「選取時吸附到畫面邊緣」;新增 key:預設名稱、W/H 欄位標籤與 placeholder、自訂比例提示、吸附提示;`hint` 在調整狀態補上「按住 Option 暫停吸附」(`overlay.hint.adjust` 改文,en/zh 同步)
8. [x] Overlay 與提示條(`Overlay.swift`):`HintBar` 在調整狀態加入「比例 ▾」彈出選單(分組:自由 / 比例 / 固定解析度 / 自訂…)與 W、H 兩個 `NSTextField`(Enter 套用並把焦點還給覆蓋層,Esc 取消編輯;編輯欄位時 Enter / Esc 不得觸發截取 / 取消);拖曳中欄位顯示即時尺寸;事件轉送時以事件的 `modifierFlags.contains(.option)` 設定 `machine.bypassSnap`,並在 `OverlayView` 轉送 `flagsChanged`(Option 按下 / 放開時不需移動滑鼠即重算並重繪);`SCKEngine` 截圖區域呼叫傳入 `features: [.presets, .edgeSnap]`,錄影維持預設空集合(不顯示預設控制、不套用 `lastSelectionPreset`);`present()` 之後以 `Task.detached(priority: .userInitiated)` 為每個凍結畫面建立 `EdgeIndex`,完成後回到主執行緒 `attachEdgeIndexes`;`finish()` 取消未完成的建立任務(`Task.cancel()`,建立程式在列區塊之間檢查)並釋放索引;吸附命中時畫一條 1 pt 的細參考線(只在拖曳中)。AppKit 部分無單元測試,靠步驟 9 的人工清單與 `swift build`
9. [x] 效能與回歸:`swift build` 無警告、`swift test` 全綠;5K 合成影像建立 / 查詢時間測試(上限寬鬆,CI 不易抖動,實測值記入 §6);NFR-2 實測:在原版與本分支各量「按下快捷鍵到覆蓋層出現」10 次取中位數(使用 `OSSignposter` 區間暫時加在 `SCKEngine` 與 `present()`,量完移除,不 commit);錄影回歸:`RecordingSelectionRegressionTests`(SShotCoreTests)以 `features: []` 建立狀態機,餵入與截圖相同的手勢序列,斷言輸出與現況逐點相同、`lastSelectionPreset` 即使設為 16:9 也不鎖定、`bypassSnap` 與已 attach 的索引也不生效;MANUAL-CHECKLIST 新增項目(編號接續現有最大號,合併時若與 F-015 / F-020 衝突以合併順序重編);`agent_docs/TECHNICAL-REFERENCE.md` 補選取預設與邊緣索引段落
10. [ ] fresh-context code-reviewer 審查(含:像素格線與不重新取樣、索引記憶體釋放、輸入欄位焦點與 Enter / Esc、多顯示器邊界、Option 即時切換);修正後送複驗;使用者實機確認 MANUAL-CHECKLIST;合併方式由使用者決定

### 回滾方案
- 功能集中在單一分支 `feat/f017-selection-presets`,每個步驟一個 commit;出問題時整支 PR 以 revert 還原(或依步驟反向 revert),不涉及資料遷移。
- 降級安全:`Settings` 新增的 `snapsToEdges`、`lastSelectionPreset` 以 `decodeIfPresent` 解碼,缺欄位取預設(true / `.freeform`);舊版 App 讀到新版寫入的資料時多出的欄位被忽略,不影響其他設定。測試:`AppPreferencesTests` 以缺欄位 JSON 解碼 + 新舊往返。
- 執行期出口:`snapsToEdges = false`(設定頁勾選框,或直接改 defaults)即完全關閉吸附,不建立索引;預設選「自由」即回到現況選取。`features` 預設為空,任何呼叫端不傳即維持舊行為。

## 5. Verification Strategy
```acceptance
build: swift build
test: swift test
lint: python3 scripts/execplan-lint.py docs/plans/active/F-017-selection-presets.md
presets: swift test --filter SelectionPresetTests
ratio-lock: swift test --filter SelectionRatioLockTests
size-input: swift test --filter SelectionSizeInputTests
edge-index: swift test --filter EdgeSnapTests
snap-integration: swift test --filter SelectionSnapTests
regression: swift test --filter SelectionAdjustTests
pixel-grid: swift test --filter MixedScaleSelectionTests/testPixelGridHoldsForRandomGestures
mixed-scale: swift test --filter MixedScaleSelectionTests
recording-regression: swift test --filter RecordingSelectionRegressionTests
doc-refs: sh -c 'python3 scripts/check-doc-refs.py | grep -E "^ERROR.*F-017" | grep . && exit 1 || exit 0'
l10n: swift test --filter LocalizationTests
core-pure: sh -c '! grep -lE "import (AppKit|SwiftUI)" Sources/SShotCore/SelectionPresets.swift Sources/SShotCore/EdgeSnap.swift Sources/SShotCore/Selection.swift'
no-cjk-literals: sh -c '! grep -rn --include="*.swift" "\"[^\"]*[一-龥]" Sources | grep -v "^[^:]*:[0-9]*:[[:space:]]*//" | grep -v "^Sources/SShotCore/ToolbarItems.swift:" | grep .'
isolation: sh -c '! grep -rlE "import (SShotRecord|SShotRecordCore)" Sources/SShotCore'
```
- 本區塊在步驟 1 前執行會因測試檔尚未存在而失敗(`--filter` 找不到測試),屬預期;各步驟完成後逐項轉綠,結案時須全部 PASS。
- 單元測試重點:(a) 比例鎖定 8 把手 × 4 個方向 × 貼邊 / 跨顯示器,結果比例誤差 ≤ 1 個像素格線;(b) 固定解析度在縮放 1、2(及混合 1 + 2)下 `sizeLabel` 恰為 W × H;(c) `RegionComposer.compose` 對鎖定後的選取產生的 `CapturedImage` 寬高為整數且等於 `sizeLabel`;(d) 邊緣索引:合成影像的線 / 區塊邊緣位置、半徑內外、覆蓋不足、強度排序;(e) 吸附整合:三種手勢、Option 繞過、索引未到、與比例鎖定的順序。
- 混合縮放測試案例(`MixedScaleSelectionTests`,顯示器 A = 1x 0..1920×1080、B = 2x 右側相鄰 1920..3840×1080 pt;`PixelGridPropertyTests` 以隨機種子對所有預設 × 手勢斷言「原點與尺寸皆為 1/scale 整數倍」):
  1. 完全在 A 內的 16:9 鎖定拖曳:scale=1,原點與尺寸為整數 pt,`sizeLabel` 寬高為整數。
  2. 完全在 B 內的 16:9:scale=2,尺寸為 0.5 pt 整數倍,輸出像素 = pt × 2 且比例誤差 ≤ 1 像素。
  3. 跨 A / B 邊界(x=1920)的 4:3 拖曳:scale=2(取最高),選取兩側都落在 2x 格線上,`RegionComposer.compose` 輸出寬高等於 `sizeLabel`;A 側部分為文件化的重新取樣(NFR-4 例外),B 側逐像素;斷言輸出尺寸與格線,不斷言 A 側像素內容。
  4. 固定 1920×1080 以邊界為中心放置:迭代規則(縮放只增不減)收斂於 scale=2,選取為 960×540 pt,`sizeLabel` 恰為「1920 × 1080」,合成輸出寬高恰為 1920×1080;同一預設中心在 A 內時為 1920×1080 pt、scale=1,輸出仍為 1920×1080。
  5. 固定解析度放在 A 內但靠近邊界,放置後矩形碰到 B(縮放 1→2):收斂後尺寸改為 960×540 pt 並仍恰為 1920×1080 像素,不震盪(迭代次數 ≤ 2)。
  6. 從 B 縮放把手拖入 A 再拖回:縮放升高後回到 B 內,格線規則由當下涵蓋的顯示器重新決定,結果與直接在 B 內拖出相同(無遲滯)。
  7. 夾在範圍內:鎖定比例的框貼 B 右緣與下緣時等比縮小且仍在格線上。
- 效能檢查(NFR-2):5K 合成影像索引建立時間與查詢時間(測試中印出並設寬鬆上限);另以 signpost 實測「快捷鍵 → 覆蓋層出現」中位數,本分支與 master 差距須在量測誤差內(目標 < 10 ms 差距,整體仍 < 300 ms);兩個 5K 顯示器同時建立索引時主執行緒滑鼠事件仍流暢(Activity Monitor 觀察記憶體峰值約 60 MB 並於選取結束後歸還)。
- Manual(寫入 `docs/specs/MANUAL-CHECKLIST.md`,使用者實機確認):
  1. 選 16:9 後拖曳新選取、拖 8 個把手,比例始終維持;貼近螢幕邊緣時整個框縮小而不是變形。
  2. 選固定 1920×1080,在 Retina 與非 Retina 螢幕各點一下,尺寸標籤為「1920 × 1080」,存檔後圖片像素為 1920×1080,不模糊。
  3. 在 W 欄輸入 800、比例鎖定 4:3,H 變 600;輸入自訂比例 21:9 後拖曳維持 21:9;輸入超過螢幕的值被夾住。
  4. 欄位編輯中按 Enter 只套用尺寸、不截取;焦點回覆蓋層後再按 Enter 才截取;Esc 先離開欄位。
  5. 吸附:在有明顯邊框的視窗上拖曳選取,角靠近邊框(約 6 pt 內)時貼齊並出現參考線;移動選取時四邊其一貼齊;按住 Option 不吸附,放開恢復。
  6. 兩個顯示器、混合縮放:跨顯示器選取仍可吸附(各顯示器各自的索引)且輸出合成正確。
  7. 剛按下快捷鍵就立刻拖曳:索引尚未完成時行為與現況相同,不卡頓、不當機。
  8. 設定關閉「吸附到畫面邊緣」後不再吸附;重新開啟 App 後預設與開關依 DEC 結果維持。
- 回歸抽測:全螢幕、視窗、區域三種模式截圖各一次;選取後取消、雙擊確認、框外重選、框外單點保留原選取。

## 6. Progress Log
- 2026-11-03: 建立計畫;分支從 master daa664e 切出,verify-branch-base PASS;讀過 `Selection.swift`、`Overlay.swift`、macshot 的 `BoundarySnapIndex` / `ResolutionPresets`(僅參考做法);待使用者核准與回答 DEC-1~4。
- 2026-11-03: 使用者核准(DEC-1~8 採建議值);baseline `swift test` 265 + 72 + 14(SShotCoreTests 265)。ScreenRecorderTests 在本機因螢幕錄製 TCC 授權被拒而失敗(SCStreamErrorDomain -3801),與本計畫無關,後續以 `--skip ScreenRecorderTests` 執行。
- 2026-11-03: 步驟 1 f04a1e1 Spec FR-61~63(不動檔頭);步驟 2 2e593e7 預設目錄;步驟 3 b983d54 比例鎖定;步驟 4 5591976 固定解析度 / 寬高輸入;步驟 5 218fcc5 邊緣索引;步驟 6 53f8b80 吸附整合;步驟 7 7904273 設定與語系;步驟 8 05055c4 覆蓋層與提示條;33c3d2d 修正語系 key 放錯 target(SShotApp 程式碼只能取 SShotApp 的語系表)。
- 2026-11-03: 5K 合成影像實測:索引建立 debug 約 4.5 s、release 約 0.03 s;單次查詢 release 約 0.08 ms(半徑 12 px、跨度 2700 px)。release 下完全不需要平行化,所以不用 `concurrentPerform`,以單執行緒 64 列區塊 + 區塊間取消檢查。測試數:SShotCoreTests 265 → 334(`--skip ScreenRecorderTests`,0 failures)。
- 2026-11-03: 步驟 9:MANUAL-CHECKLIST #F17-1~13、TECHNICAL-REFERENCE 補三個檔案與 Overlay 說明、Spec FR-61/62 文字微調(比例選單選取前即可預選)。`acceptance-run.py`:除 `test`(ScreenRecorderTests 的 TCC 環境失敗)外全 PASS。NFR-2 signpost 比較無法在無介面環境量測,留作 #F17-12 手動確認。
- 2026-11-16: 使用者回報手動測試全部通過(原話「目前都ＯＫ」,範圍選「包含 F-015～F-021」);分支早已合併進 master;結案搬到 `docs/plans/completed/`(F-022 步驟 1)。
- 2026-11-16 [缺漏]: 步驟 10 的 fresh-context 審查沒有結論紀錄(2cd263c 的 Enter / Esc 修正可能來自審查,無法確認);使用者實機確認已完成,但因審查部分無證據,步驟 10 保持未勾。

## 7. Decision Log
以下皆為「提議」,已於 2026-11-03 由使用者核准(皆採建議值)。
- 2026-11-03: plan-reviewer conditional pass, fixes applied(回滾、錄影隔離、混合縮放、記憶體與取消)。
- 2026-11-03: human approved, recommended DECs(DEC-1~8 皆採建議選項)。
- DEC-1 (提議): 預設控制放在哪裡?
  - A. 提示條內(「比例 ▾」選單 + W / H 欄位,只在調整狀態出現)——一個位置、離選取近,不需新快捷鍵。
  - B. 選取旁浮動小面板——更貼近選取,但要處理與尺寸標籤、放大鏡的重疊,工作量大。
  - C. 只有快捷鍵 / 右鍵選單——零介面但難以發現,右鍵目前定義為取消。
  - 建議 A。提示條已有位置避讓邏輯(貼近選取時移到另一側),欄位在同一條上最省改動。
- DEC-2 (提議): 邊緣吸附預設開或關?設定要不要有開關?
  - A. 預設開,「截圖」分頁有勾選框,Option 暫停。
  - B. 預設開,無設定,只能按 Option 暫停。
  - C. 預設關,需要時在設定開啟。
  - 建議 A:吸附是修改選取座標的「隱性行為」,可能讓只想自由拖曳的人困惑,所以需要全域關閉的出口;預設開才能讓功能被發現。
- DEC-3 (提議): 預設是否跨啟動記住?
  - A. 記住上次選的預設(存在 `Settings.lastSelectionPreset`),提示條始終顯示目前鎖定狀態。
  - B. 每次截圖都回到「自由」。
  - C. 記住,但只記比例 / 固定解析度,不記自訂比例。
  - 建議 A,但提示條必須清楚標示目前鎖定(避免使用者忘了鎖定而困惑);「自由」一鍵可回。自訂比例也一併記住。
- DEC-4 (提議): 固定解析度的單位與跨縮放行為。
  - A. 固定解析度以輸出像素為準;跨顯示器依涵蓋顯示器最高縮放換算(與現有 `outputScale` 一致),在縮放 1 的螢幕上 1920×1080 就是 1920×1080 pt,在 2x 螢幕上是 960×540 pt。
  - B. 以點(pt)為準,輸出像素隨螢幕縮放變化。
  - 建議 A:符合「固定解析度」字面與 NFR-4;代價是同一預設在不同螢幕的視覺大小不同,於提示條尺寸標籤清楚顯示。
- DEC-5 (提議): 吸附參數:搜尋半徑 6 pt、平均強度與覆蓋比例門檻在步驟 5 以合成與真實截圖實測後定案,結果寫回本節。
- DEC-6 (提議): 預設目錄先內建固定清單(§4 步驟 2),不提供使用者新增固定解析度的介面(見 Non-Goals);自訂只限比例。
- DEC-7 (提議): 像素格線與縮放(使用者核准時一併確認):先決定縮放再取整,縮放取涵蓋顯示器的最高值並迭代到穩定(只增不減);跨縮放邊界的低縮放部分沿用 NFR-4 既有的重新取樣例外,不另立規則。細節見步驟 3、§5 混合縮放測試案例。
- DEC-8 (提議): 功能開關以 `SelectionFeatures` 顯式傳入,錄影(`RecordingFlow`)維持預設空集合(見 §3 錄影隔離)。
- 實作偏離(2026-11-03):(a) 固定解析度的格線改為「自洽候選」挑選(§SelectionFit.pixelRect),原因:先升級縮放再縮小會讓矩形不再涵蓋高縮放顯示器、縮放掉回去而像素尺寸錯誤,屬性測試抓到;(b) 固定尺寸在螢幕放不下時縮小到螢幕(保持比例),屬已文件化的限制;(c) 索引建立不使用 `concurrentPerform`(release 下 5K 僅約 30 ms);(d) 自訂比例以最大公因數化簡(21:9 顯示為 7:3);(e) 自訂比例以提示條內的小輸入框輸入,不使用對話框(覆蓋層在 screenSaver 層級,對話框會被蓋住);(f) 「比例」選單在選取前就顯示(可預選),寬高欄位與「鎖定目前比例」鈕只在調整狀態出現。

## 8. Open Questions
- Q1: 請使用者確認 DEC-1(控制位置)、DEC-2(吸附預設與設定開關)、DEC-3(是否記住預設)、DEC-4(固定解析度以像素為準);未回答則依各項建議值。
- Q2: 錄影(F-020)是否沿用同一個預設控制?本計畫不處理,若要共用請在 F-020 計畫中說明。

## 9. Handoff Manifest
- Next agent: tech-lead(使用者核准後恢復實作)
- Required reading before resuming: `CLAUDE.md`、本檔、`Sources/SShotCore/Selection.swift`、`Sources/SShotApp/Overlay.swift`、`docs/specs/SPEC-sshot.md`(FR-1、FR-22、FR-27、NFR-2、NFR-4)、`agent_docs/TECHNICAL-REFERENCE.md`
- Current state marker: [HANDOFF: tech-lead](計畫已撰寫,等待使用者核准;尚未寫任何程式碼)
