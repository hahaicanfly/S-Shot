# S-Shot 功能 Backlog

> 2026-11-03 建立。功能來源是參考專案 macshot(v4.4.0,commit ec1b4e9,GPLv3),逐項對照 Spec v1.5 後由使用者取捨。
> **只參考做法,不得複製 macshot 程式碼**(GPLv3)。
> 每一批開工時,依 `docs/plans/PLANS.md` 另開 ExecPlan;動到 Spec 的批次,在 ExecPlan 裡一併修訂 Spec。
> 「注意」欄記的是 macshot CHANGELOG 中修過的 bug,實作和測試時要涵蓋。

## 使用者決定(2026-11-03)

原話:「取色器不用做」「設定匯入匯出不做」「B級 都可做」「收音先不改」「影片剪輯功能可以加進來做」「不做『截圖就 OCR』」「不做截圖歷史,可以回頭改標註」「不做按鍵顯示 / 攝影機畫面」「其他都照你的建議處理」。

## 批次

規模:S 約一天內;M 數天;L 一週以上。

### F-015 小工具包(不改 Spec)

| 項目 | 做法 | 規模 | 注意 | 主要影響檔案 |
|---|---|---|---|---|
| 釘選到螢幕(圖片) | 置頂的浮動 NSPanel,可以縮放,右鍵選單提供複製、存檔、關閉 | S | 釘選視窗要由 app 本身持有,關掉標註視窗時才不會跟著消失 | 新增 SShotApp/PinWindow.swift;CardStack.swift、AnnotationWindow.swift 加入口 |
| 聚光燈工具 | 框內保持亮、框外變暗。所有框合成一層一起變暗(用 even-odd 裁切),效果不疊加 | S | 輸出影像也要畫出這個效果 | Annotation.swift、AnnotationEditing.swift、Annotator.swift、ToolbarItems.swift |
| 純色遮蔽 | 遮蔽效果多一種「純色」 | S | 切換遮蔽模式後要重新產生遮蔽效果 | Annotation.swift、Annotator.swift、AnnotationWindow.swift 的情境選項列 |
| 反轉顏色 | 用 `CIColorInvert` 處理整張圖,套用兩次就還原 | S | 要作用在擷取到的圖,不是螢幕背景;需要底圖的復原紀錄 | SShotCore 新增影像操作;AnnotationWindow.swift |
| QR code 辨識 | 在現有的 OCR 按鈕裡加 `VNDetectBarcodesRequest`,結果可以開啟或複製 | S | 開網址前要經過使用者確認(NFR-3:app 本身不上網) | TextRecognition.swift、AnnotationWindow.swift |
| OCR 逾時與退回 | 設 10 秒逾時,先用精準模式,失敗再用快速模式 | S | macOS 27 上 OCR 曾經卡死;中英混排的行要讓系統語言排在英文前面 | TextRecognition.swift |
| 截圖音效(可關) | 用 `AVAudioPlayer` 在背景執行緒播放,啟動時先預熱 | S | 用 `NSSound` 遇到慢的音訊裝置時會讓 app 卡住數秒;複製或釘選時不重播 | SCKEngine.swift、Settings.swift |

### F-016 隱私遮蔽(不改 Spec)

| 項目 | 做法 | 規模 | 注意 | 主要影響檔案 |
|---|---|---|---|---|
| 自動遮蔽個資 | OCR 文字框配合正規表達式,涵蓋 email、電話、信用卡、身分證號、IP、API key、token。另寫一個純邏輯的規劃器,把被 OCR 拆成好幾塊的卡號合併。整批遮蔽可以一次復原 | M | 卡號規則太寬時,「1024 768」這種一般數字也會被遮;要處理 Amex 的 4-6-5 格式和 OCR 雜訊字元 | SShotCore 新增 PIIRedaction.swift(附單元測試);Annotator.swift;AnnotationWindow.swift |
| 只遮文字 | 在框選範圍內,只遮 OCR 偵測到的文字框 | S | 「模糊」加「只遮文字」的組合曾經錯誤地變成馬賽克 | 同上 |
| 人臉 / 人物遮蔽 | `VNDetectFaceRectanglesRequest` / `VNDetectHumanRectanglesRequest` | S | — | 同上 |
| 聰明抹除 | 取遮蔽框四邊的顏色,內插出漸層來填滿。對純色或漸層背景有效,對紋理背景無效 | M | 要用原始截圖取色,不是用已經合成標註的圖 | Annotation.swift、Annotator.swift(純像素函式,可以寫單元測試) |

### F-017 選取強化(不改 Spec,但要遵守 NFR-4)

| 項目 | 做法 | 規模 | 注意 | 主要影響檔案 |
|---|---|---|---|---|
| 比例 / 解析度預設 | 預設清單分成自由、比例、固定解析度三類;選了比例就鎖定比例;寬高可以直接輸入 | M | 之後要加「自訂」比例鎖定;要換算像素和 point,維持逐像素裁切 | Selection.swift(純邏輯加測試)、Overlay.swift |
| 邊緣吸附 | 畫面凍結時,在背景先建好每行、每列的邊緣強度索引;拖曳時只在附近幾個像素內搜尋;按住 Option 可以暫時關閉 | M | 移動選取框時也要套用,不只是調整大小的時候 | SShotCore 新增 EdgeSnap.swift(加測試)、Overlay.swift |

### F-018 標註樣式與卡片(不改 Spec)

| 項目 | 做法 | 規模 | 注意 | 主要影響檔案 |
|---|---|---|---|---|
| 箭頭樣式 | 單向、粗、雙向、開放、尾端 | S | 箭頭很短時,箭頭頭部會過大 | Annotation.swift、Annotator.swift、情境選項列 |
| 形狀填色與圓角 | 只有框線 / 半透明填色 / 實心,加上圓角大小 | S | — | 同上 |
| 文字粗體 / 斜體 | 文字標註加上字型樣式 | S | — | 同上 |
| 卡片拖出成檔案 | 用 `NSDraggingSession` 把卡片拖到其他 app 或 Finder | S | 觸控板雙擊拖曳曾被誤判成雙擊 | CardStack.swift |
| Quick Look 預覽 | 在卡片上按空白鍵或用右鍵選單開啟 | S | — | CardStack.swift |

### F-019 影像處理(不改 Spec)

| 項目 | 做法 | 規模 | 注意 | 主要影響檔案 |
|---|---|---|---|---|
| 美化(基本版) | 輸出時在圖外包一層:純色或線性漸層背景、留白、圓角、陰影。網格漸層和假視窗外框之後再說 | M | 圓角加陰影時邊緣會出現細線;背景圖要快取;SwiftUI 的 ImageRenderer 不可以在 NSImage 的繪圖回呼裡呼叫 | SShotCore 新增 Beautify 渲染器;AnnotationWindow.swift |
| 影像特效 | CIFilter 預設(黑白、懷舊、鮮豔等),以及亮度、對比、飽和度、銳利度 | M | 遇到單一顏色的影像,濾鏡處理不能讓 app 當掉 | SShotCore 新增影像操作;需要底圖的復原紀錄 |
| 去背 | 用 `VNGenerateForegroundInstanceMaskRequest` 產生遮罩,輸出透明背景的 PNG | M | 畫面中沒有明顯主體時要有錯誤處理;JPG 不支援透明,要提示使用者 | 同上 |

### F-020 錄影編輯與可靠度(**要修訂 Spec**)

| 項目 | 做法 | 規模 | 注意 | 主要影響檔案 |
|---|---|---|---|---|
| 影片剪頭尾 | 錄影編輯視窗加時間軸,選擇起點和終點,用 AVFoundation 組合影片後匯出;GIF 和 MP4 都套用同一段範圍 | M | 小數秒的剪切點、剪切點在影片很前面時的邊界處理 | RecordingEditorWindow.swift、ClipJoiner.swift、SShotRecordCore 新增剪輯範圍的純邏輯 |
| 匯出不覆蓋 | 先寫到暫存檔,完成後才移到目的地;失敗或取消時不動到既有檔案 | S | — | ScreenRecorder.swift、ClipJoiner.swift、RecordingEditorWindow.swift |
| 啟動時清理 | 只刪除已知格式、而且已經過期的暫存檔 | S | 不可以刪掉未知的檔案 | App 生命週期(AppDelegate.swift) |
| GIF 縮小體積 | 畫面沒變就延長上一格的停留時間;有變也只寫變動的區塊 | M | GIF 時間計算要重新驗證 | GIFTiming.swift、GIF 匯出路徑 |

Spec 要修訂的地方:§5 的「影片剪輯與在影片上標註」改成只排除「在影片上標註」,並在 §3.6 新增剪頭尾的 FR。

### F-021 捲動截圖(**要修訂 Spec**,2026-11-04 加入)

使用者 2026-11-04 決定「要做,先改 Spec 寫第 1 階段 ExecPlan」,把捲動截圖從「不做」移出。分三階段,這一批只做第 1 階段(Spec v1.7 FR-69~73);第 2、3 階段保留在 Spec §5,做之前另行決定。

| 階段 | 項目 | 做法 | 規模 | 注意 |
|---|---|---|---|---|
| 1 | 手動捲動、只往下 | 即時畫面選區,`SCStream` 擷取選區;SShotCore 純函式逐列比對垂直位移,只接新出現的列 | L | macshot 先用 Vision 整張對齊,後來改寫成只比對會捲動的欄位,因為固定導覽列和模糊效果會讓它判斷成「沒動」 |
| 1 | 排除捲軸、固定標頭只出現一次、高度上限 | 比對時排除右側變動的捲軸條;頂端不動的列視為標頭 | (含在上列) | 逐列讀取要用影像自己的 `bytesPerRow`,不能用寬 × 4 |
| 2 | 往回捲、底部固定橫幅、固定側邊欄 | 追蹤已接上的位置;底部不動的列留到最後才接 | M | macshot CHANGELOG 有二十多筆和這些相關的修正 |
| 3 | 自動捲動 | 送出滾輪事件 | M | 需要「輔助使用」權限 |

## 候選(要修訂 Spec,尚未決定)

- **區域選取時吸附視窗**(M):用 SCShareableContent 取得視窗位置,滑鼠移到上面時高亮。目前 Spec 把視窗截圖定為獨立模式,要修訂。不做吸附到 UI 元件,因為那需要輔助使用權限。

## 不做

| 項目 | 原因 |
|---|---|
| 取色器 | 使用者決定(2026-11-03) |
| 設定匯入 / 匯出 | 使用者決定(2026-11-03) |
| 錄影收音(系統聲音、麥克風) | 使用者決定「先不改」,維持 Spec §5 |
| 「截圖就 OCR」模式 | 使用者決定,維持 Spec §5 |
| 截圖歷史與重新編輯標註 | 使用者決定(2026-11-03) |
| 按鍵顯示 / 攝影機畫面 | 使用者決定(2026-11-03) |
| 捲動截圖:影片與動畫區域整塊處理 | 規模 XL,是 macshot 捲動截圖最複雜的部分;捲動截圖本身已移到 F-021(2026-11-04) |
| Studio 影片編輯器(自動縮放、字幕等) | 規模 XL(5~6 千行) |
| 翻譯 | macshot 預設走 Google 接口,違反 NFR-3;只用 Apple 本機翻譯需要 SwiftUI 橋接和語言包,規模 L、風險高 |
| 上傳(S3、Google Drive、imgbb) | 違反 NFR-3 |
| 40 種語言 | 維持 Spec §5(只做中、英文) |
