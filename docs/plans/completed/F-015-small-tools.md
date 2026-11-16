# ExecPlan: F-015 — 小工具包:釘選到螢幕、聚光燈、純色遮蔽、反相、QR Code、OCR 逾時備援、截圖音效

| Field | Value |
|------|-----|
| Status | done |
| Owner Agent | tech-lead |
| Branch | feat/f015-small-tools(從 master daa664e 切出,verify-branch-base PASS) |
| Created | 2026-11-03 |
| Last Updated | 2026-11-16 |
| Linked PR | 待定 |

## 1. Goal
把研究 macshot(GPLv3,只參考做法、不複製程式碼)後核准的「標註線第一批」七個小功能做進 S-Shot:釘選圖片到螢幕、聚光燈工具、純色遮蔽、整張反相、OCR 按鈕內的 QR Code 偵測、OCR 逾時與備援、截圖音效。

可量測成果(FR 編號為本批專用範圍 FR-54 ~ FR-60):
- FR-54 釘選到螢幕:預覽卡片與標註視窗各有「釘選」入口;釘選後出現永遠在最上層的浮動視窗,可縮放(捏合、滾輪、⌘+ / ⌘-),右鍵選單有複製、儲存、關閉;釘選視窗屬於 App,關閉標註視窗或卡片後仍然存在。
- FR-55 聚光燈工具:拖曳矩形,框內保持原亮度、框外變暗;同一張圖所有聚光燈矩形合成「一層」遮罩(重疊處仍是亮的、不會越疊越暗),匯出的圖片與畫面預覽一致。
- FR-56 遮蔽新增「純色」效果(不透明實心填滿);選取既有遮蔽改效果時畫面立即重繪、可撤銷。
- FR-57 反相:標註視窗按鈕對整張擷取影像做 CIColorInvert,連按兩次還原;可撤銷 / 重做,且與標註共用同一條時間軸;輸出(完成、卡片儲存、剪貼簿同步)使用反相後的影像。
- FR-58 QR Code:既有 OCR(擷取文字)按鈕同時偵測 QR Code;找到時可複製內容或開啟;內容是網址時,開啟必須經使用者明確確認(NFR-3:App 本身不連網,只交給系統預設瀏覽器)。
- FR-59 OCR 逾時與備援:辨識以約 10 秒為逾時,先用 accurate,逾時或失敗改用 fast;中英混排時系統語言排在英文之前。
- FR-60 截圖音效:設定新增開關(預設值見 DEC-3);截圖成功時以背景佇列上的 `AVAudioPlayer`(預熱過)播放,不使用 `NSSound`;複製、釘選、儲存等後續動作不重播。
- 所有新增介面文字中英文語系檔 key 完全一致(`LocalizationTests` 綠);既有測試不改期望值且全綠;§5 acceptance 全 PASS;MANUAL-CHECKLIST 新增項目經使用者實機確認;fresh-context code-reviewer 無 Blocker。

Non-Goals / Out of Scope:
- 影像特效的其他項目(模糊、亮度、對比、灰階等):屬 F-019。本批只做反相,但「整張影像操作」的歷史結構要讓 F-019 能直接加 case,不預先建任何額外抽象(見 §7 DEC-5)。
- 選取調整(F-017)與錄影(F-020)相關變更;不改 `Selection.swift`、`Overlay.swift`、`SShotRecord*`。
- 釘選視窗上的標註、釘選視窗跨重新啟動保存、釘選錄影或 GIF。
- 一般條碼(只做 QR Code)、掃描後自動動作(只提供複製與經確認的開啟)。
- 截圖以外的音效(錄影開始 / 結束、儲存完成等)。

Clarify-first: 7 項功能與驗收重點都在使用者核准的 BACKLOG 內(目標使用者、成功標準、邊界、觸發條件皆具備)→ all 4 fields present in original request;尚待產品決定的項目列為 DEC-1 ~ DEC-6,核准本計畫時一併回答。
Scope Baseline v1: target user=S-Shot 使用者(截圖後需要標註、辨識、釘選參考圖的人)/ success metric=見 §1 可量測成果 / trigger condition=預覽卡片、標註視窗工具列與 OCR 按鈕、設定「截圖」分頁、截圖成功當下 / confirmation source=使用者核准 macshot 研究後的功能 backlog,F-015 為其中「小工具包」批次(2026-11-03 指派)。

## 2. Context
- 架構:純邏輯放 `SShotCore`(有單元測試),AppKit UI 放 `SShotApp`;細節見 `agent_docs/TECHNICAL-REFERENCE.md`。本批不新增 package 依賴(Vision、CoreImage、AVFoundation 皆為系統框架;`SShotCore` 已 import Vision / CoreImage)。
- 模組隔離(F-013/F-014 §5 isolation)維持:`SShotCore` 不 import `SShotRecord*`;AVFoundation 只能出現在 `SShotApp`(音效播放器),`SShotCore` 只放「何時播放」的純判斷。
- 現況與接點(2026-11-03 讀碼確認):
  - 標註模型 `Annotation.swift`:`AnnotationTool`(含 `.redact`、`.eraser`)、`RedactEffect { mosaic, blur }`、`AnnotationPayload`、`AnnotationDocument`(快照式 undo / redo,**只存 `[Annotation]`**)、`AnnotationRenderer.render/draw`(逐筆畫入 `CGContext`,座標為影像像素、左上原點)、`Redaction.apply`。
  - `AnnotationEditing.swift:151`:`.redactEffect(e)` 編輯作用在選取中的遮蔽;`Annotator.swift`:`AnnotatorKeymap`(P A R E H T M N X 已用)、`DrawingSession`、`GestureOutcome.recognizeText`。
  - `ToolbarItems.swift`:`AnnotatorToolbar.toolGroups`、`redactEffects`、各項 zh/en 成對文字(DEC-7 of F-014:工具列不進語系檔,但語言判斷與其他介面一致)。
  - `AnnotationWindow.swift`:`AnnotationCanvas.base` 是 `let`;`ocrAction` / `recognizeText`(約 757~795 行)呼叫 `recognizer.recognize`;完成回呼 `(annotations) -> Bool`,AppDelegate 以 `session.complete(annotations:)` 輸出(`makeOutputSession(image:)` 在視窗開啟時就以原圖建立)。
  - `TextRecognition.swift`:`TextRecognizer` 協定、`VisionTextRecognizer`(固定 `accurate`、語言 `["zh-Hant","en-US"]`、無逾時)、`OCRText`。
  - `CardStack.swift`:`CardView` hover 時顯示 Edit / Save / ✕;`AppDelegate.addCard`、`startCapture`(`coordinator.capture` 成功後才 `addCard` / `outputDirectly`)。
  - `Settings.swift`:`Settings` 新欄位走「舊資料缺欄位取預設值」的 optional decode(F-014 模式)。
  - 目前 `Sources` 內沒有任何音效播放、沒有 `URLSession`(NFR-3 成立)。
- 參考(只看做法):macshot 的釘選、聚光燈、反相、QR 與音效作法在 `/tmp/macshot-research/src`;GPLv3,不複製程式碼,以下設計皆以 S-Shot 現有架構為準。
- 兩個設計上的陷阱(先寫成測試):
  1. 聚光燈「even-odd 剪裁」在矩形**重疊**時,重疊處會被當成洞再填一次而變暗,與「聯集」不符;實作改用「先整張填暗、再以 `.clear` 混合模式在 transparency layer 內清掉每個矩形」(或等價的不相交分解),以像素取樣測試重疊區。
  2. 反相要「在標註之前」套用到底圖,標註(紅色箭頭、文字)不能被反相;遮蔽(馬賽克 / 模糊 / 純色)讀的是「到目前為止畫好的內容」,所以順序是:反相後的底圖 → 標註。
- 並行批次:F-017(選取)與 F-020(錄影)同時在別的分支草擬。可能衝突的共用檔只有 `Settings.swift`、`AppDelegate.swift`、`CardStack.swift`、兩份 `Localizable.strings`、`SPEC-sshot.md`、`MANUAL-CHECKLIST.md`;本批語系 key 一律加固定前綴(`pin.`、`qr.`、`spotlight.`、`invert.`、`sound.`、`ocr.`),Spec / 檢查表只在末端追加,方便合併。

### Phase 1 線框(核准本計畫即視為線框 OK)
```
預覽卡片(hover)                     標註視窗工具列
┌───────────────┐                   [畫筆 螢光筆][箭頭 矩形 橢圓][編號 文字][遮蔽 聚光燈 橡皮擦]
│ [Edit] [Save] │                   [撤銷 重做][反相 ◐][擷取文字 ▤]  …  [釘選 📌][取消][完成]
│ [📌]       ✕  │ ← DEC-1
└───────────────┘                   遮蔽選項列:[馬賽克|模糊|純色]

釘選視窗(無邊框、浮動、可拖曳)         QR 結果(NSAlert 樣式)
┌──────────────┐ 右鍵:複製 / 儲存 / 關閉    偵測到 QR Code
│   (圖片)      │ 捏合、滾輪、⌘+ ⌘-          https://example.com/…
└──────────────┘                          [複製] [開啟連結…] [關閉]
                                          └ 開啟連結…→ 再確認:「要在預設瀏覽器開啟此網址嗎?」[開啟][取消]
設定「截圖」分頁:☐ 截圖時播放音效(預設見 DEC-3)
```

## 3. Constraints
- INV-GIT-001/002:commit 前 `git branch --show-current`,不得在 master 上 commit;INV-GIT-005:分支已用 `verify-branch-base.py` 確認 PASS(fresh cut,0 ahead / 0 behind)。
- TDD:每個 FR 的純邏輯先寫失敗測試,測試以 FR 編號命名(例如 `testFR55_spotlightOverlapStaysBright`);UI 部分以 MANUAL-CHECKLIST 補。不新增 package 依賴。
- 既有測試不改期望值;`swift build` 無警告;`swift test` 全綠(基準以步驟 1 的實測為準)。
- NFR-3:S-Shot 自己不發任何網路請求。開啟網址只能呼叫 `NSWorkspace.shared.open`,且必須在使用者按下確認後;僅 `http` / `https` 可開啟,其他 scheme(`file:`、自訂 scheme、`javascript:`)只允許複製。
- 所有介面字串進 en 與 zh-Hant 兩份 Localizable.strings(位於各 target 的 Resources 下),key 兩邊一致、格式參數一致;Swift 原始碼不得出現中文字串常值(沿用 F-014 `no-cjk-literals`,工具列 `ToolbarItems.swift` 的 zh/en 成對文字例外)。
- 不引入投機抽象:`ImageOperation` 只有 `invert` 一個 case(F-019 再加);沒有通用的「效果管線」、外掛或註冊機制。
- `.claude/rules/security.md`:不硬編碼機密、不記錄 QR 內容到 log(QR 內容可能含 token)。
- Spec 只以「新增 FR + 測試策略行」修改對應 §3 小節;**不改 Spec 標頭與版本行**(合併時由 lead 統一)。

## 4. Step-by-step Plan
1. [x] 使用者核准本 ExecPlan(含線框與 DEC-1 ~ DEC-6 的回答)→ 跑 `swift build && swift test` 記錄基準測試數;feature-list 新增 F-015
2. [x] FR-59 OCR 逾時與備援(`SShotCore`,先寫測試):
   - `OCRLanguages.order(preferred:supported:)`:把系統語言(`Locale.preferredLanguages`,正規化成 Vision 識別碼,如 `zh-TW`→`zh-Hant`)排在 `en-US` 之前,去重,只留 Vision 支援者,永遠保底含 `zh-Hant` 與 `en-US`;
   - `FallbackTextRecognizer`(包兩個 `TextRecognizer`:主要、備援;`timeout` 預設 10 秒、可注入):主要逾時或丟錯 → 改跑備援(同樣套用逾時);兩者都失敗才丟 `OCRError.timedOut` / 原錯誤;主要成功但回空陣列視為成功(不重試);
   - `VisionTextRecognizer` 改成帶 `level`(accurate / fast)與語言參數,逾時時呼叫 `VNRequest.cancel()`;`AnnotationWindow` 組合「accurate → fast」。
   - 檔案:`Sources/SShotCore/TextRecognition.swift`、`Tests/SShotCoreTests/TextRecognitionTests.swift`(追加)、新增 `Tests/SShotCoreTests/OCRFallbackTests.swift`、兩份 `Localizable.strings`(`ocr.timedOut`)、`Sources/SShotApp/AnnotationWindow.swift`(組合點)
   - 測試:`testFR59_languagesPutSystemBeforeEnglish`、`testFR59_unsupportedLanguageDropped`、`testFR59_primaryTimeoutUsesFallback`、`testFR59_primaryErrorUsesFallback`、`testFR59_bothFailThrows`、`testFR59_emptyResultIsNotRetried`(用 fake recognizer 與短逾時)→ commit
3. [x] FR-58 QR Code 偵測核心(`SShotCore`,先寫測試):
   - `BarcodeScanner` 協定 + `VisionBarcodeScanner`(`VNDetectBarcodesRequest`,`symbologies = [.qr]`,背景佇列執行,在本機);
   - `QRPayload.classify(_:)`:回傳 `.link(URL)`(僅 `http` / `https`、有 host、去除前後空白與控制字元)或 `.text(String)`;
   - `QRResultPresenter`(純文字模型):多個 QR 的排序(閱讀順序,沿用 `OCRText.readingOrder`)、顯示文字過長截斷(完整內容仍可複製)。
   - 檔案:新增 `Sources/SShotCore/BarcodeScanning.swift`、`Tests/SShotCoreTests/BarcodeScanningTests.swift`(用 `CIQRCodeGenerator` 產生合成 QR 圖測試偵測;無法偵測時回空陣列)
   - 測試:`testFR58_detectsGeneratedQR`、`testFR58_noQRReturnsEmpty`、`testFR58_httpsIsLink`、`testFR58_fileSchemeIsTextOnly`、`testFR58_javascriptSchemeIsTextOnly`、`testFR58_trimsWhitespaceAndControlChars`、`testFR58_multipleOrderedByReading`、`testFR58_longPayloadTruncatedForDisplay` → commit
4. [x] FR-58 QR UI(`SShotApp`):`recognizeText(in:)` 同時跑文字辨識與 QR 偵測(同一個區域,`async let`);沒有 QR → 行為與今天完全相同(文字複製到剪貼簿 + HUD);有 QR → 顯示 QR 結果視窗(DEC-4);「開啟連結…」先出確認對話框顯示完整網址,預設按鈕為「取消」,確認後才 `NSWorkspace.shared.open`;非 `http(s)` 內容沒有開啟鈕。
   - 檔案:`Sources/SShotApp/AnnotationWindow.swift`(`recognizeText`)、新增 `Sources/SShotApp/QRResultPanel.swift`、兩份 `Localizable.strings`(`qr.*`)
   - 測試:單元測試已在步驟 3;手動 #F15-1 ~ #F15-3 → commit
5. [x] FR-56 純色遮蔽(`SShotCore`,先寫測試):`RedactEffect` 新增 `.solid`(`Codable` raw string,舊資料不受影響);`Redaction.apply` 對 `.solid` 以不透明黑色填滿矩形;`AnnotationEdit.redactEffect(.solid)` 作用於選取的遮蔽並產生可撤銷的一步;工具列 `redactEffects` 加第三項(圖示 `rectangle.fill`);`AnnotationWindow` 確認改效果後 `committed` 圖層重繪。
   - 檔案:`Sources/SShotCore/Annotation.swift`、`Sources/SShotCore/AnnotationEditing.swift`(僅在必要時)、`Sources/SShotCore/ToolbarItems.swift`、`Sources/SShotApp/AnnotationWindow.swift`、兩份 `Localizable.strings`(若有 tooltip key)
   - 測試:`testFR56_solidFillsRectOpaque`(像素取樣:框內為純黑、框外不變)、`testFR56_solidIgnoresStyleColor`(DEC 備註:固定黑色)、`testFR56_changingSelectedRedactEffectProducesNewAnnotation`、`testFR56_changeEffectIsUndoable`、`testFR56_oldMosaicBlurDecodeUnchanged`、`testFR56_toolbarListsThreeEffects` → commit
6. [x] FR-55 聚光燈核心(`SShotCore`,先寫測試):`AnnotationTool` 新增 `.spotlight`(拖曳矩形,沿用 `.redact` 的矩形手勢、有效性檢查、移動 / 縮放把手、橡皮擦命中);`AnnotationRenderer.draw` 遇到聚光燈時,所有聚光燈矩形合成**一層**暗化遮罩,畫在第一個聚光燈在清單中的位置(其後的標註畫在遮罩之上、之前的被暗化),暗化不透明度 0.55 黑;以 transparency layer + `.clear` 清出聯集(§2 陷阱 1);顏色與線寬對聚光燈不適用(同 `.redact` 規則)。**必須同步處理的 `.redact` 特例位置**(實作前逐一 grep 確認):`AnnotationEditing.swift` 62(命中)、83(矩形類把手 / 邊界)、103(角把手)、145、147(顏色 / 線寬編輯對 redact 無效);`Annotator.swift` 168(手勢建立)、331(有效性檢查);`ToolbarItems.swift` 131(工具對應的選項列 / 停用狀態)。
   - 檔案:`Sources/SShotCore/Annotation.swift`、`Sources/SShotCore/AnnotationEditing.swift`、`Sources/SShotCore/Annotator.swift`、新增 `Tests/SShotCoreTests/SpotlightTests.swift`
   - 測試:`testFR55_insideRectKeepsOriginalPixels`、`testFR55_outsideRectIsDimmed`、`testFR55_overlappingRectsStayBright`(重疊區不變暗)、`testFR55_twoSpotlightsDimOnlyOnce`(兩個分離矩形外的像素亮度 = 單一聚光燈的亮度,不是更暗)、`testFR55_exportMatchesCanvasRender`(`AnnotationRenderer.render` 輸出尺寸與取樣)、`testFR55_dragMakesSpotlightAnnotation`、`testFR55_tinyDragIgnored`、`testFR55_hitTestInsideSelectsSpotlight`、`testFR55_undoRemovesSpotlight`、`testFR55_spotlightThenRedactOrdering`(先聚光燈再遮蔽:遮蔽讀到已暗化的內容;先遮蔽再聚光燈:遮蔽區被暗化;兩種順序輸出不同且各自穩定)→ commit
7. [x] FR-55 聚光燈 UI:`AnnotatorToolbar.toolGroups` 第四組改為 `[.redact, .spotlight, .eraser]`(DEC-2),圖示 `rays` 或 `light.max`(實作時以 `NSImage(systemSymbolName:)` 確認存在,不存在退回文字);快捷鍵 `S`(`AnnotatorKeymap` 新增,並更新「快捷鍵不得重複」測試);選項列顯示沿用遮蔽的「不適用顏色 / 線寬」狀態。
   - 檔案:`Sources/SShotCore/ToolbarItems.swift`、`Sources/SShotCore/Annotator.swift`(keymap)、`Sources/SShotApp/AnnotationWindow.swift`、`Tests/SShotCoreTests/ToolbarItemsTests.swift`、`Tests/SShotCoreTests/AnnotatorTests.swift`(追加)、兩份 `Localizable.strings`(若有)
   - 測試:`testFR55_toolbarContainsSpotlightWithShortcutS`、`testFR55_shortcutsStillUnique`;手動 #F15-4 ~ #F15-5 → commit
8. [x] FR-57 反相核心(`SShotCore`,先寫測試):
   - `ImageOperation`(`Equatable`、`Sendable`,目前只有 `case invert`)與 `ImageOperation.apply(_:to:)` / `ImageOperations.apply(_ ops: [ImageOperation], to image: CGImage) -> CGImage`(`CIColorInvert`,沿用 `Redaction` 共用的 `CIContext`,保留 alpha 與像素尺寸);
   - `AnnotationDocument` 的快照從 `[Annotation]` 改為 `struct Snapshot { annotations; imageOperations }`,新增 `mutating func apply(_ op: ImageOperation)` 與 `imageOperations`,undo / redo 一律還原整個快照 → 標註與底圖操作在同一條時間軸;既有 API(`add`、`replace`、`remove`、`undo`、`redo`、`annotations`、`nextNumber`)簽名與行為不變;
   - `AnnotationRenderer.render(base:annotations:imageOperations:scale:)`:先套用操作再畫標註(`imageOperations` 預設空陣列,既有呼叫端不用改)。
   - 檔案:`Sources/SShotCore/Annotation.swift`、新增 `Sources/SShotCore/ImageOperations.swift`、新增 `Tests/SShotCoreTests/ImageOperationsTests.swift`;既有 `AnnotationToolsTests` 不改
   - 測試:`testFR57_invertFlipsRGBKeepsAlpha`、`testFR57_invertTwiceRestoresPixels`(逐像素相等)、`testFR57_invertKeepsSize`、`testFR57_invertWithAlphaBelowOne`(alpha < 1 的像素:RGB 反相、alpha 不變、twice 還原,注意預乘)、`testFR57_undoRevertsInvert`、`testFR57_redoReappliesInvert`、`testFR57_undoOrderInterleavesAnnotationsAndInvert`(加標註 → 反相 → 加標註,三次 undo 順序正確)、`testFR57_newEditClearsRedo`、`testFR57_annotationsNotInverted`(紅色箭頭在反相後仍是紅色)、`testFR57_redactionSeesInvertedBase`、`testFR57_existingDocumentAPIUnchanged`(既有行為回歸)→ commit
9. [x] FR-57 反相 UI 與輸出路徑(`SShotApp`):工具列新增「反相」按鈕(位置見 DEC-6,預設撤銷 / 重做之後、OCR 之前;圖示 `circle.lefthalf.filled`);`AnnotationCanvas` 以「原始 `base` + `document.imageOperations`」計算顯示用底圖(快取,操作變動時才重算);OCR 與聚光燈 / 遮蔽預覽都使用顯示用底圖;完成回呼改為回傳「標註 + 影像操作」(例如 `EditResult`),AppDelegate 在 `session.complete` 前以 `ImageOperations.apply` 取得實際輸出影像(`makeOutputSession` 改為在完成時用該影像建立,或新增接受影像的完成路徑——實作時先讀 `Coordinator.makeOutputSession` / `PreviewClipboard` 確認最小改動);`syncPreview`(剪貼簿同步)與編輯中卡片的「儲存」(`saveAll`、`commitAnnotations`)同步使用反相後影像;取消視窗時反相一併丟棄(與標註一致)。**去重與捷徑修正**:`OutputSession.complete` 與 `PreviewClipboard.update` 目前以「標註是否相同」判斷是否重複輸出 / 重複寫剪貼簿,必須改為比較 `(annotations, imageOperations)`;`Coordinator.save`(約 152 行)的 `annotations.isEmpty ? captured.image : …` 捷徑改為「標註與影像操作都為空才直接用原圖」,否則只反相未加標註時會存出未反相的原圖。
   - 先 `grep -n "commitAnnotations\|onAnnotationsChange\|makeOutputSession\|makePreviewClipboard" Sources/SShotApp/*.swift` 列出全部呼叫點,逐一改。
   - 檔案:`Sources/SShotApp/AnnotationWindow.swift`、`Sources/SShotApp/AppDelegate.swift`、`Sources/SShotCore/Coordinator.swift`(必改)、`Sources/SShotCore/ToolbarItems.swift`、兩份 `Localizable.strings`
   - 測試:`CoordinatorTests` 追加 `testFR57_outputUsesInvertedImage`(以 fake 檔案系統驗證輸出像素)、`testFR57_invertOnlyChangeStillOutputs`(只反相、無標註,完成與儲存仍輸出反相後影像,不被去重或 `isEmpty` 捷徑吞掉)、`testFR57_previewClipboardUpdatesOnInvertOnly`(只反相時剪貼簿預覽更新)、`testFR57_invertTwiceOutputsOriginalAndDedups`;手動 #F15-6 ~ #F15-8 → commit
10. [x] FR-54 釘選核心(`SShotCore`,先寫測試):`PinGeometry`:初始尺寸(影像點數大小,放不下所在螢幕可視範圍時等比縮到 ≤ 80%)、縮放範圍(10% ~ 800%,夾限)、以游標 / 視窗中心為錨點縮放後的新 frame(錨點在螢幕上位置不動)、縮放步進(⌘+ / ⌘- 為 ×1.25 / ÷1.25)。
    - 檔案:新增 `Sources/SShotCore/PinGeometry.swift`、`Tests/SShotCoreTests/PinGeometryTests.swift`
    - 測試:`testFR54_initialSizeFitsScreen`、`testFR54_smallImageKeepsNativePointSize`、`testFR54_zoomClampedToRange`、`testFR54_zoomKeepsAnchorFixed`、`testFR54_stepZoomFactors` → commit
11. [x] FR-54 釘選視窗與入口(`SShotApp`):新增 `PinWindowController`/`PinPanel`(無邊框 `NSPanel`,`level = .floating`,`collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]`,`hidesOnDeactivate = false`,非 activating,背景拖曳移動,輕微陰影與細邊框;捏合、滾輪(⌘ 或 ⌥ 修飾,DEC 備註於實作回報)、⌘+ / ⌘- / ⌘0 縮放;右鍵選單「複製」「儲存」「關閉」,Esc 與雙擊關閉);`AppDelegate` 持有 `[PinWindowController]`(不隨標註視窗或卡片關閉而釋放;視窗關閉時移除),複製 / 儲存透過 `coordinator.copy` / `coordinator.save` 的閉包提供並沿用 HUD 回饋;不影響「結束 App」的未處理卡片詢問。入口:`CardView` 新增釘選鈕(hover 顯示,編輯中的卡片停用,釘選的是擷取原圖,卡片保留),`AnnotationWindow` 工具列新增釘選鈕(釘選「目前標註與反相後的成品圖」,視窗不關閉)。入口位置見 DEC-1。
    - 檔案:新增 `Sources/SShotApp/PinWindow.swift`、`Sources/SShotApp/CardStack.swift`、`Sources/SShotApp/AnnotationWindow.swift`、`Sources/SShotApp/AppDelegate.swift`、`Sources/SShotCore/CaptureCards.swift`(僅在卡片動作需要新 callback 型別時)、兩份 `Localizable.strings`(`pin.*`)
    - 測試:單元測試在步驟 10;手動 #F15-9 ~ #F15-12(含:標註視窗關閉後釘選仍在、多螢幕、全螢幕 App 上方)→ commit
12. [x] FR-60 截圖音效:
    - `SShotCore`(先寫測試):`Settings.playsCaptureSound`(optional decode,舊資料取 DEC-3 的預設值)、`CaptureSoundPolicy.shouldPlay(for event: CaptureEvent, enabled: Bool)`,`CaptureEvent` 只列 `captured`、`copied`、`pinned`、`saved`,**只有 `captured` 回傳 true**;
    - `SShotApp`:新增 `CaptureSound`(專用序列佇列;啟動時與開關打開時預熱:建立並 `prepareToPlay()` 的 `AVAudioPlayer`;播放時在該佇列 `currentTime = 0; play()`;資源缺失或初始化失敗時靜默略過並記一行不含機密的 log);在 `AppDelegate.startCapture` 於 `coordinator.capture` 回傳非 nil 後只加**一行** `captureSound.playIfEnabled()`(F-017 / F-020 也可能改 AppDelegate,把衝突面降到最小;判斷與播放邏輯全在 `CaptureSound.swift`)(`outputDirectly` 與 `addCard` 兩條路徑共用該位置,所以複製、釘選、儲存、卡片動作都不會重播);設定「截圖」分頁加勾選框;音檔來源見 DEC-5。不使用 `NSSound`。
    - 檔案:`Sources/SShotCore/Settings.swift`、新增 `Sources/SShotCore/CaptureSoundPolicy.swift`、`Sources/SShotApp/SCKEngine.swift`(不動擷取邏輯;只在需要時掛 hook,首選在 `AppDelegate.startCapture`)、新增 `Sources/SShotApp/CaptureSound.swift`、`Sources/SShotApp/SettingsWindow.swift`、`Sources/SShotApp/AppDelegate.swift`、`Sources/SShotApp/Resources/`(音檔,依 DEC-5)、`scripts/gen-capture-sound.py`(若採自製音檔)、兩份 `Localizable.strings`(`sound.*`)
    - 測試:`testFR60_onlyCapturePlays`、`testFR60_disabledNeverPlays`、`testFR60_settingsOldDataDefaults`、`testFR60_settingsRoundTrip`;`AppPreferencesTests` 追加設定回歸;手動 #F15-13 ~ #F15-14 → commit
13. [x] 整合收尾:`swift build && swift test`、`scripts/build-app.sh`(確認音檔隨資源包進 `Contents/Resources`)、§5 機械檢查全跑;Spec 新增 FR-54 ~ FR-60 與測試策略行;`MANUAL-CHECKLIST.md` 追加項目;`TECHNICAL-REFERENCE.md` 補釘選視窗、影像操作歷史、QR 流程與音效;README 功能清單追加一行 → commit
14. [ ] fresh-context code-reviewer 審查(重點:反相與 undo 時間軸的回歸、聚光燈重疊、QR 開啟確認不可繞過、音效不在主執行緒阻塞、釘選視窗生命週期與記憶體);Blocker 修完複驗
15. [x] 使用者實機確認(MANUAL-CHECKLIST #F15-1 ~ #F15-14);合併方式由使用者決定,Spec 標頭 / 版本行由 lead 合併時統一

### 風險與回退
快照結構改動(步驟 8、9)的呼叫點清單,實作時逐一確認並各有測試覆蓋:
- `AnnotationDocument`(`Annotation.swift`):快照型別、`undo` / `redo` 內部實作;`annotations` 等對外 API 不變。
- `OutputSession.complete`(`Coordinator.swift` 212-215):去重改比較 `(annotations, imageOperations)`,輸出用反相後影像。
- `PreviewClipboard.update`(`Coordinator.swift` 255-263):同上,只反相也要更新剪貼簿。
- `Coordinator.save`(`Coordinator.swift` 152):`annotations.isEmpty ? captured.image` 捷徑加上 `imageOperations.isEmpty` 條件。
- `onAnnotationsChange`(`AnnotationWindow.swift` 233、800 附近):回報內容加入影像操作。
- `saveAll` / `commitAnnotations`(`AppDelegate.swift` 473 附近)與 `syncPreview`:帶入影像操作。
- 其他風險:聚光燈重疊(步驟 6 的像素測試);QR 開啟確認不可繞過;釘選視窗生命週期;音效不阻塞主執行緒;與 F-017 / F-020 的共用檔衝突(語系 key 前綴、AppDelegate 只加單行 hook)。

回退:每個步驟獨立一個 git commit。步驟 8 / 9(快照結構改動)出問題時,revert 這兩個 commit 即回到 `[Annotation]` 快照;其他步驟互不依賴(步驟 5 與 6 都動 `Annotation.swift`,但為不同 enum,可單獨 revert)。`Settings` 新欄位為 optional decode,回退後舊資料仍可讀。

## 5. Verification Strategy
```acceptance
build: swift build
test: swift test
lint: python3 scripts/execplan-lint.py docs/plans/active/F-015-small-tools.md
isolation: sh -c 'test -d Sources/SShotRecordCore && ! grep -rlE "import (SShotRecord|SShotRecordCore)" Sources/SShotCore && ! grep -rlE "import (AppKit|AVFoundation|ScreenCaptureKit)" Sources/SShotCore Sources/SShotRecordCore'
no-cjk-literals: sh -c '! grep -rn --include="*.swift" "\"[^\"]*[一-龥]" Sources | grep -v "^[^:]*:[0-9]*:[[:space:]]*//" | grep -v "^Sources/SShotCore/ToolbarItems.swift:" | grep .'
no-network: sh -c '! grep -rnE "URLSession|NWConnection|NWPathMonitor|CFNetwork" Sources | grep .'
no-nssound: sh -c 'test -f Sources/SShotApp/CaptureSound.swift && ! grep -n "NSSound" Sources/SShotApp/CaptureSound.swift | grep .'
uses-audioplayer: grep -rq "AVAudioPlayer" Sources/SShotApp
uses-barcode-request: grep -rq "VNDetectBarcodesRequest" Sources/SShotCore
uses-invert-filter: grep -rq "CIColorInvert" Sources/SShotCore
pin-window-exists: test -f Sources/SShotApp/PinWindow.swift
pin-always-on-top: grep -q "\.floating" Sources/SShotApp/PinWindow.swift
spotlight-tool: grep -q "case spotlight\|, spotlight" Sources/SShotCore/Annotation.swift
solid-effect: grep -q "solid" Sources/SShotCore/Annotation.swift
open-url-only-after-confirm: sh -c 'test "$(grep -c "NSWorkspace.shared.open" Sources/SShotApp/QRResultPanel.swift)" -eq 1 && test "$(grep -rl "NSWorkspace.shared.open" Sources | grep -v "QRResultPanel.swift" | grep -v "AppDelegate.swift" | wc -l | tr -d " ")" -eq 0'
spec-has-new-frs: sh -c 'for n in 54 55 56 57 58 59 60; do grep -q "FR-$n" docs/specs/SPEC-sshot.md || exit 1; done'
```
- `open-url-only-after-confirm` 只是粗略守門:`QRResultPanel.swift` 內恰好一處 `NSWorkspace.shared.open`,且除該檔與 `AppDelegate.swift`(第 608 行附近既有的權限設定連結)外,其他檔案不得呼叫;確認對話框不可繞過由 code-reviewer 與手動 #F15-3 驗證。
- `uses-*`、`pin-*` 類 grep 只確認「用了正確的 API」,行為正確性靠上面各步驟的單元測試與手動項目。
- 語系檔 key / 格式參數一致由 `LocalizationTests` 檢查(包含在 `swift test`)。
- Manual(寫入 `MANUAL-CHECKLIST.md`,編號 #F15-n,合併時由 lead 順延為連續編號):
  - #F15-1 對含 QR 的畫面按「擷取文字」:出現 QR 結果視窗,可複製內容;不含 QR 的圖行為與以往相同。
  - #F15-2 QR 內容為網址:按「開啟連結…」先出確認,按取消不開;按開啟才在預設瀏覽器開啟。
  - #F15-3 QR 內容為 `file:///` 或自訂 scheme:只有複製,沒有開啟鈕。
  - #F15-4 聚光燈拖兩個重疊矩形:重疊處與框內都亮,框外只暗一層;存檔後的圖與畫面一致。
  - #F15-5 聚光燈可選取、移動、縮放、刪除、撤銷;與遮蔽、箭頭混用時層次正確。
  - #F15-6 反相按鈕按兩次回到原圖;反相後加紅色箭頭,箭頭仍是紅色;撤銷依序還原(箭頭 → 反相)。
  - #F15-7 反相後按「完成」:檔案與剪貼簿都是反相後的圖;取消則丟棄。
  - #F15-8 反相後直接從卡片列表「全部儲存」(編輯中卡片略過)不受影響;編輯中卡片的剪貼簿預覽是反相後的圖。
  - #F15-9 卡片釘選:出現浮動視窗;關閉卡片後釘選仍在;切換桌面 / 全螢幕 App 仍在最上層。
  - #F15-10 標註視窗釘選:釘選帶標註的成品;關閉標註視窗後釘選仍在;視窗不因釘選而關閉。
  - #F15-11 釘選視窗縮放(捏合、滾輪、⌘+ / ⌘-)、拖曳、右鍵複製 / 儲存 / 關閉都正常;結束 App 不被釘選視窗擋住。
  - #F15-12 連續釘選多張:各自獨立、可個別關閉。
  - #F15-13 設定打開截圖音效:截圖有聲音;複製、釘選、儲存、編輯完成都不再出聲;關閉後無聲。
  - #F15-14 接上慢速 / 藍牙音訊裝置時截圖不卡住 UI(音效在背景佇列)。
  - 另補:遮蔽「純色」效果(選取既有遮蔽改為純色立即重繪、可撤銷)與 OCR 逾時(在極大圖上辨識,約 10 秒內得到結果或備援結果,不會無限等待)。
- 回歸抽測:截圖三種模式、標註存檔、卡片批次儲存、錄影各一次(確認 `AnnotationDocument` 快照結構改動與完成回呼簽名改動無副作用)。

## 6. Progress Log
- 2026-11-03: 建立計畫(草稿,未核准);分支 feat/f015-small-tools 從 master daa664e 切出,verify-branch-base PASS。
- 2026-11-03: 實作步驟 2 ~ 13(每步一個 commit,build/test 綠):FR-59 → FR-58 核心 → FR-58 UI → FR-56 → FR-55(核心與 UI 合併為一個 commit)→ FR-57 核心 → FR-57 UI 與輸出路徑 → FR-54 核心 → FR-54 視窗與入口 → FR-60 → 文件。SShotCore 測試 265 → 331(+66),SShotRecordCore 72、SShotRecord 14 不變。acceptance-run 16/16 PASS。
- 偏差:(1) 步驟 6、7 合併一個 commit;(2) `ToolbarItemsTests.testEveryToolHasOneItemInToolbarOrder` 的期望值依 DEC-2 加入聚光燈(唯一被修改的既有期望值);(3) 反相的 `simplified`:連續兩次反相在 `AnnotationDocument` 內直接消去,使結果與原圖逐像素相同、輸出去重成立;(4) CIColorInvert 本身處理預乘 alpha,額外 un/premultiply 會破壞半透明像素,已移除並以測試固定;(5) 聚光燈拖曳中只畫白色虛線框,暗化層在放開後與其他已提交聚光燈一起畫(避免預覽時疊加);(6) 音效 hook 在 `AppDelegate.startCapture` 一行、啟動與設定變更各一行預熱。
- 待辦:步驟 14 fresh-context 審查、步驟 15 使用者實機確認(MANUAL-CHECKLIST #F15-1 ~ #F15-16;含音效聽感、QR 實測、釘選跨桌面)。
- 2026-11-16: 使用者回報手動測試全部通過(原話「目前都ＯＫ」,範圍選「包含 F-015～F-021」);分支早已合併進 master;結案搬到 `docs/plans/completed/`(F-022 步驟 1)。
- 2026-11-16 [缺漏]: 步驟 14(fresh-context code-reviewer)在本計畫與 commit 訊息中都沒有審查結論紀錄;實作後另有 ef4a732(OCR 取消與逾時)修正,是否為審查結果無法確認,步驟 14 保持未勾。

## 7. Decision Log
以下皆為「提議」,核准本計畫時請逐項確認或改選。
- DEC-1 釘選入口:
  - A. 卡片 hover 按鈕 + 標註視窗工具列按鈕(兩處)——BACKLOG 原定。
  - B. 只放標註視窗。
  - C. 再加選單列「釘選剪貼簿影像」。
  - 建議 A:兩處各自對應「還沒標註想先釘著參考」與「標註完想釘成品」;C 不在本批(需要新的剪貼簿讀取與權限考量)。
- DEC-2 聚光燈在工具列的位置與快捷鍵:
  - A. 加入第四組 `[遮蔽, 聚光燈, 橡皮擦]`,快捷鍵 `S`。
  - B. 獨立成新的第五組。
  - C. 不設快捷鍵。
  - 建議 A:與遮蔽同屬「改變可見內容」;`S` 目前未被使用(P A R E H T M N X、1/2/3)。
- DEC-3 截圖音效預設值:
  - A. 預設關閉。 B. 預設開啟。
  - 建議 A:既有使用者更新後不會突然出聲(開會、公共場所),也避免與 macOS 內建截圖音重疊的觀感;想要的人在設定打開。若使用者偏好與系統截圖一致,改 B 只是改預設值,測試 `testFR60_settingsOldDataDefaults` 相應調整。
- DEC-4 QR 與文字同時存在時的結果呈現:
  - A. 有 QR 就顯示 QR 結果視窗(含「複製 QR 內容」「開啟連結…」),另提供「改複製辨識文字」;沒有 QR 時行為與以往完全相同。
  - B. 文字照舊複製,QR 另用 HUD 提示「偵測到 QR,點此處理」。
  - C. 兩者都自動複製。
  - 建議 A:QR 是使用者按下擷取文字時的明確意圖之一,結果視窗是唯一能放「經確認才開啟」的地方;不自動覆寫剪貼簿(C 會蓋掉使用者要的內容)。
- DEC-5 截圖音效的音檔來源:
  - A. 自製合成短音(`scripts/gen-capture-sound.py` 以 Python `wave` 產生約 0.15 秒的 WAV,隨 `SShotApp` 資源包發佈)——無授權疑慮、不依賴系統路徑。
  - B. 讀取系統內建截圖音(`/System/Library/...` 路徑隨 macOS 版本可能變動,且為 Apple 資產)。
  - C. 使用 macshot 的音檔——GPLv3 資產,**不可**。
  - 建議 A;B 作為「使用者想完全相同於系統音」的後續選項,不在本批。
- DEC-6 反相按鈕位置與「整張影像操作」結構:
  - 位置:A. 撤銷 / 重做之後、OCR 之前(建議,與「作用於整張圖」的性質相近);B. 放進一個「影像」選單(F-019 加更多效果時再做,本批不預建)。
  - 結構選項:S1. `ImageOperation` enum(只有 `invert`)存進 `AnnotationDocument` 快照,與標註共用時間軸(建議;F-019 只需加 case 與 `apply` 分支);S2. 另建獨立的底圖歷史,與標註各自 undo(兩條時間軸,使用者難以預期,不建議);S3. 通用效果管線(投機抽象,不建議)。
- DEC-7 純色遮蔽顏色:
  - A. 固定不透明黑色,顏色選項維持停用(建議:遮蔽目的是看不到內容,與馬賽克 / 模糊一致)。
  - B. 跟隨目前標註顏色(需讓遮蔽啟用顏色選項,並改 `AnnotationEditing` 147 附近規則)。
  - C. 固定黑色,另提供黑 / 白二選一。
- 2026-11-03: plan-reviewer conditional pass, fixes applied(acceptance 開啟網址守門、風險與回退、步驟 9 去重)。
- 2026-11-03: human approved,DEC-1 ~ DEC-8 全部採建議選項(A / A / 關閉 / A / A / S1 / A / 如建議)。
- 2026-11-03: 整合 F-017 後 `no-nssound` 失敗:F-017 在寬高欄位輸入無效時用 `NSSound.beep()` 提示。FR-60 只規定截圖音效不用 `NSSound`(慢速音訊裝置會卡住),原檢查涵蓋整個 Sources 超出 FR-60;使用者核准(「縮小驗收範圍」)改為只檢查 `CaptureSound.swift`。
- DEC-8 釘選「儲存」:沿用目前設定的格式與資料夾與檔名規則(`coordinator.save`),釘選視窗儲存後顯示與卡片相同的 HUD(含「在 Finder 中顯示」);釘選的圖不重新套用標註(釘選的就是當下成品)。

## 8. Open Questions
- Q1:DEC-1 ~ DEC-8 待使用者在核准時確認或改選(其中 DEC-3 預設開 / 關、DEC-5 音檔來源為真正需要產品決定者)。
- Q2:釘選視窗是否需要「透明度」調整(macshot 有)?本計畫不含,若要請加入 Scope Baseline v2。
- Q3:QR 偵測是否要擴及一般條碼(EAN / Code128)?目前只做 QR(FR-58),屬 Non-Goal。

## 9. Handoff Manifest
- Next agent: tech-lead(核准後依 §4 步驟 2 起逐步實作;每個步驟 TDD、build/test 綠後 commit)
- Required reading before resuming: `CLAUDE.md`、本檔、`docs/plans/active/F-014-settings-i18n-appearance.md`(語系檔規則)、`agent_docs/TECHNICAL-REFERENCE.md`、`Sources/SShotCore/Annotation.swift`、`Sources/SShotApp/AnnotationWindow.swift`、`Sources/SShotCore/TextRecognition.swift`
- 注意:`/tmp/macshot-research/src` 僅供讀取做法,GPLv3,不得複製程式碼;Spec 標頭與版本行不改。
- Current state marker: [HANDOFF: tech-lead](計畫草擬完成,等待使用者核准)
