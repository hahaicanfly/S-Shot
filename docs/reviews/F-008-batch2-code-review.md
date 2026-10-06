## Code Review Report: F-008 batch 2(標註強化,903d402..HEAD,9 commits)

**Decision**: Conditional Pass(0 Blocker / 3 Warning;三項 Warning 修正並補測試後方可進入 batch 3)

---

### Blockers (must fix) 0 items

### Warnings (strongly recommended) 3 items
1. **Sources/SShotCore/Annotation.swift:224-235 `pixelate`** 馬賽克在遮蔽區的下緣/右緣(寬或高不是 block 倍數時)產生半透明像素,輸出圖出現「洞」。
   - 證據(scratch 程式,以 swiftc 編譯 Core 原始檔實測,100x100 紅/藍底圖,遮蔽 (20,30)-(80,70),高 40 非 12 的倍數):`mosaic (50,68) = [0, 0, 85, 85]`(premultiplied,alpha=85/255);blur 同位置 alpha=255。成因:`small.draw(...)` 以 `y: h - H/block`、寬 `W/block` 的非整數像素矩形置入,最後一列/行只被覆蓋約 1/3,該像素 alpha<1;`apply` 再以 `.copy` 混合模式寫回,把 alpha 一併覆寫(Annotation.swift:219)。PNG 該列透明、JPG 該列顏色變暗且錯誤(未 unpremultiply)。
   - 現有測試 `testMosaicMakesUniformBlocks`(AnnotationToolsTests.swift:96)使用 48x48(=4*12)區域,剛好避開此情況。
   - 建議:讓部分 block 只平均已覆蓋像素。例如改用 `CIFilter.pixellate`(`clampedToExtent` 後 `cropped(to:)`),或將縮圖先以 `.copy` 填滿邊緣色(或把 crop 以 clamp 方式外擴到 block 整數倍再縮小再裁回)。補測試:區域寬/高為非 12 倍數(如 50x40),斷言區內所有像素 alpha==255。
2. **Sources/SShotApp/AnnotationWindow.swift:352-356 `ocrAction`** OCR 按鈕連按兩次會連續 `NSCursor.crosshair.push()` 兩次,但結束路徑(拖曳完成 :365、Enter/Esc :358-362、關窗 :396)皆只 `pop()` 一次,游標堆疊失衡,十字游標殘留(NSCursor 堆疊為 app 全域)。
   - 建議:`guard !canvas.session.isSelectingText else { return }`(或 push 前先判斷),使 push/pop 嚴格成對;補手動檢查項。
3. **Sources/SShotApp/AnnotationWindow.swift:358-362 + Sources/SShotCore/Annotator.swift:117-139** OCR 框選拖曳途中按 Esc/Enter:`stopSelectingText()` 只清 `isSelectingText`,`DrawingSession.selection` 與 `anchor` 未清;後續 `mouseUp` 的 `end()` 因 `isSelectingText==false` 且 `current==nil` 直接回 `.none`,於是藍色框選矩形永久殘留在畫布(`draw` 以 `session.selection != nil` 繪製),直到下次 OCR。
   - 建議(符合 DEC-5,邏輯下沉 Core):新增 `DrawingSession.cancelSelection()`(`isSelectingText=false; selection=nil; anchor=nil`),`stopSelectingText()` 呼叫之;補 DrawingSessionTests(begin→cancelSelection→end 後 `selection==nil` 且回 `.none`)。

### Suggestions (optional) 8 items
1. **Annotation.swift:247-251 `blur`** 每個 blur 標註、每次 `document` 變動(refreshCommitted 全量重繪)都新建 `CIContext`(昂貴);標註數多時 undo/新增會卡。可改為 `static let` 共用 context。
2. **Annotation.swift:230 `pixelate`** `interpolationQuality = .medium` 縮小 12 倍並非嚴格的區塊平均,馬賽克色值為近似;且 block 格線以遮蔽區左上角為原點而非整張圖的全域格線(不同遮蔽重疊時格線不對齊)。屬畫質取捨。
3. **Annotation.swift:180 數字標記** 字級 `r*1.1`,三位數(100+)寬度近乎等於圓盤直徑(實測 `n10` 字寬 16px / 圓盤 32px,三位數約 24px+);可依位數縮小字級。已實測單位數與 10 的數字置中(圓盤 x84-115/y84-115,數字 y94-106 中心=100)。
4. **AnnotationWindow.swift:262-266 縮放** 連按 ⌘+ 時以動畫中途的 `scrollView.magnification` 取下一檔,可能停在同一檔;可記錄目標倍率或改用非動畫 setter。純 UI 手感,需手動確認。
5. **AnnotationWindow.swift:246-269 `handleKey`** 規則(OCR 模式 Return/Esc、文字編輯放行、其餘 Return=完成)為純邏輯,可下沉 Core(例如 `AnnotatorKeymap.command(..., context:)` 回傳 `.finish`、`.cancelSelection`、`.recognizeAll` 等指令),以便測試 Return/Esc 優先序(核心原則,DEC-5)。另 NSPopUpButton 取得焦點時按 Return 亦會觸發「完成」,是否符合預期請產品確認。
6. **VisionTextRecognizer(TextRecognition.swift:22-24)** 結果順序依 Vision 回傳,未依 `boundingBox` 由上而下排序;多欄/不規則版面的行序可能顛倒。可排序後再 join(`OCRText.joined` 可吃已排序結果)。
7. **文字標註多行**:渲染支援 `\n`(drawBlock),但 NSTextField 的 Enter 直接提交(AnnotationWindow.swift:342),UI 上無法輸入換行(⌥Return 行為未驗證)。FR-17 未要求多行,但 commit 訊息宣稱 multi-line;請於手動清單確認或補 `insertNewlineIgnoringFieldEditor` 處理。
8. **Commits** a2dea8a 單一 commit 含新工具、色票、縮放、文字輸入、OCR(+297/-64,僅 App 層),不符「一個 commit 一個功能」;f458050 起至 0ca137e 之間(Settings 先新增 annotation、SettingsView 後修正)存在 SettingsView 覆寫 annotation 的短暫中間狀態。另 `agent_docs/TECHNICAL-REFERENCE.md` 無任何標註/OCR 內容,Phase 3 文件同步尚缺。corrupt `annotation` 子物件的解碼回退(Settings.swift:76,`try?`)程式上正確,但無對應測試。

### 逐項檢查結論
1. **FR 符合度**:FR-16(橢圓、螢光筆 multiply+alpha 0.35、編號遞增;undo 後 nextNumber 由 annotations 推導,redo 還原,正確)、FR-17(S/M/L=14/20/32pt,使用目前色,空白/僅換行文字回 nil)、FR-18(馬賽克/模糊可選,見 W1)、FR-19(P/A/R/E/H/T/M/N 與 1/2/3;含 ⌘/⌥/⌃ 組合不誤觸,shift-only 英文字母通過)、FR-20(⌘±/⌘0、allowsMagnification、CenteringClipView)、FR-21(Vision 離線,zh-Hant+en-US,辨識 `canvas.base` 不含標註,整張/框選/Enter 整張)、FR-8(7 色票+ColorWell,記住 tool/color/width/textSize/redactEffect)皆有對應實作。OCR 唯一偏差見 W2/W3。
2. **渲染**:`draw(_:in:)` 逐筆 save/restore,blend mode/alpha/dash 無外洩(實測 highlighter 後的 pen 為純綠 [0,255,0,255])。遮蔽方向實測正確(紅在上、藍在下,馬賽克/模糊後上下關係保留);crop 座標(top-left 的 `makeImage`/`cropping`)與翻轉後 user space 一致,回貼的局部翻轉正確;模糊以 `clampedToExtent` 處理邊緣;非點陣 context(實測 PDF context `makeImage()==nil`)走虛線外框退路。文字 baseline 以 ascent 於 top-left 座標正確、直立(實測 32pt "TT\nTT" 於 y28-90)。scale 以 `a.style.lineWidth*scale`、字級/半徑/block 皆乘 scale,一致。例外:mosaic 見 W1。尚未驗證:真實 NSView(layer-backed)context 上 `makeImage()` 是否回 nil(若不是 nil,預覽時座標將與實際像素倍率不符),已列手動檢查。
3. **Settings**:舊 JSON(無 annotation)與 annotation 子物件損毀皆回退為預設(`try?`+`??`);`sanitized()` 修正非法線寬。SettingsView.commit 只合併 format/saveDirectory/hotkeys 並重新 load,不覆寫 annotation;Settings 目前僅此四欄,無其他被覆寫風險。
4. **DrawingSession**:各工具 begin/move/end 行為符合;number/text 在 begin 即決定;OCR 模式優先於工具;isMeaningful 規則合理(螢光筆單擊會產生不可見標註,butt cap,Suggestion 級)。W3 為其唯一狀態機缺口。
5. **Keymap/handleKey**:修飾鍵、Esc、數字、shift-only 正確;文字欄位編輯中放行、OCR 模式 Return/Esc 優先、其餘 Return=完成,順序正確;色盤面板為獨立視窗(`e.window===window` 過濾)不受影響。
6. **AnnotationWindow**:`endText` 先清 `textField` 再移除視圖,`controlTextDidEndEditing` 重入由 guard 擋下;`finish()` 編輯中先提交文字;視窗關閉時 `windowWillClose` 移除 monitor 並平衡游標;NSButton target/closure 皆 weak,無循環;OCR Task 以 `@MainActor`,不捕獲 self;`VisionTextRecognizer` 每條路徑恰好 resume 一次。游標平衡缺口見 W2。magnification 下 `convert(locationInWindow, from:nil)` 已含倍率,`imagePoint` 轉換正確。
7. **核心原則**:見 Suggestion 5(handleKey 優先序可下沉)。
8. **Swift 6**:touch 全部 Sources 後重編,warning/error grep 0 行。Commit 皆 type(scope);原子性見 Suggestion 8。

### Verification Results
| 項目 | 結果 |
|---|---|
| `swift build`(touch 所有 Sources/*.swift 後重編) | PASS;`grep -E "warning\|error"` 0 行 |
| `swift test --enable-code-coverage` | PASS:`Executed 98 tests, with 0 failures (0 unexpected)` |
| `python3 scripts/acceptance-run.py docs/plans/active/F-008-sshot-v1-1.md` | `Summary: 3 total, 3 pass, 0 fail, 0 skip` |
| SShotCore 覆蓋率(`xcrun llvm-cov report`, Sources/SShotCore) | TOTAL Lines 95.60%(Functions 614 中 27 未執行) |
| 逐檔行覆蓋 | Annotator 100%、HotkeyRegistry 100%、GeometryAndNaming 100%、Settings 98.53%、TextRecognition 94.92%、Annotation 93.78%、PermissionWatcher 91.67%、Coordinator 88.61% |
| scratch 實測(不入庫,scratchpad) | mosaic `(50,68)=[0,0,85,85]`(W1);blur 同位置 alpha 255;PDF context `makeImage()==nil` 為 true;number/text 位置如上 |

### Automated Check Results
- Lint: N/A(專案無 lint 指令)
- Build: PASS
- Tests: PASS (98 passed, 0 failed)
- 未驗證:App 層 GUI 行為(僅讀碼,W2/W3 為讀碼推論,邏輯明確);真實 NSView context 的 makeImage 行為。

## Fix verification (86b87a1..HEAD, 3 commits)

| 項目 | 狀態 | 證據 |
|---|---|---|
| W1 mosaic 半透明 | Fixed | Annotation.swift:224-240 改為整區拉伸到 ⌈w/b⌉×⌈h/b⌉ 再放大;scratch probe(100x100,redact (20,30)-(80,70))mosaic (50,68)=[126,88,128,255]、(79,69) alpha 255,blur 亦 255 |
| W2 按鈕按兩次游標失衡 | Fixed | AnnotationWindow.swift:353 `guard !isSelectingText` |
| W3 離開 OCR 殘留框選 | Fixed | AnnotationWindow.swift:360 `cancelSelection()`;Annotator.swift:141-146 清 isSelectingText/selection/anchor;拖曳中 Esc 後 mouseUp 因 anchor=nil 回 .none |

OCR 出口 push/pop 配對:拖曳結束(end 清旗標,recognizeText(rect) pop 一次)、Enter(stopSelectingText pop 一次,recognizeText(nil) 不 pop)、Esc(pop 一次)、視窗關閉(旗標為真才 pop)、按鈕兩次(第二次被擋)均平衡。
額外變更:static CIContext(執行緒安全,Swift 6 build 無 warning);OCRText.readingOrder 對 Vision 左下原點 midY 降冪、同列 minX 升冪,正確。Suggestion:容差比較非嚴格弱序(跨列傳遞性),極端排版可能順序略偏,不影響崩潰。
驗證:swift build(touch 後)無 warning/error;swift test 101 tests, 0 failures;acceptance-run 3 total, 3 pass, 0 fail。結論 PASS。
