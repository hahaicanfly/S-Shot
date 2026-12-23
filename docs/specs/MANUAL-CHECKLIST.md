# S-Shot 手動驗證清單(系統整合,無法自動測試)

> F-008 起依「邏輯下沉 SShotCore」原則,選取、快捷鍵、權限輪詢、輸出重試、標註手勢、按鍵對應、縮放、OCR 文字整理等
> 邏輯已由單元測試覆蓋(見「邏輯已由單元測試覆蓋」欄)。這些項目的手動驗證只需確認**系統整合**本身(事件有送到、畫面有畫出、
> 系統 API 行為符合預期),不必重複驗證邏輯分支。「—」表示該項只能手動驗證。

準備:`scripts/build-app.sh` → `open build/S-Shot.app`。v1.1 預設快捷鍵為 ⌥⇧3(全螢幕)/ ⌥⇧4(區域),不與系統衝突;若曾儲存過舊設定,請先在設定頁按「恢復預設快捷鍵」。

| # | 規格 | 步驟 | 預期 | 邏輯已由單元測試覆蓋 | 結果 |
|---|------|------|------|------|------|
| 1 | FR-4 | 啟動 App | 選單列出現相機圖示,Dock 無圖示 | — | [ ] |
| 2 | FR-6 | 首次截圖 | 跳出權限引導;允許後重開 App 可截圖 | — | [ ] |
| 3 | FR-1 | 選單 > 區域截圖,拖曳 | 十字游標,選取框即時顯示;放開後進入調整狀態(F-010),按 Enter 後右下角出現預覽卡片(F-011),按 Edit 開啟標註視窗 | — | [ ] |
| 4 | FR-1 | 區域截圖按 Esc / 拖曳小於 4px | 取消,無視窗、無檔案 | SelectionStateMachineTests | [ ] |
| 5 | FR-2 | 全螢幕截圖(多螢幕時游標所在螢幕) | 預覽卡片 Edit 後,標註視窗顯示整個螢幕 | — | [ ] |
| 6 | FR-3 | 視窗截圖,移動滑鼠 | 藍色高亮游標下視窗,點擊後擷取該視窗 | SelectionStateMachineTests (hover) | [ ] |
| 7 | FR-7/8 | 畫筆、箭頭、矩形、換顏色與線寬 | 繪製符合選擇 | — | [ ] |
| 8 | FR-9 | ⌘Z / ⌘⇧Z 與按鈕 | 撤銷/重做正確 | AnnotationDocumentTests, AnnotatorKeymapTests | [ ] |
| 9 | FR-10 | 從卡片 Edit,畫標註後按「完成」 | 剪貼簿可貼上標註後圖片;檔案出現在存檔資料夾;該卡片消失(F-011) | CaptureCoordinatorTests | [ ] |
| 10 | FR-10 | 從卡片 Edit 後按「取消」或關閉視窗 | 無新檔案;卡片仍在(F-011 DEC-3);剪貼簿保留截圖(F-011 DEC-1,不再清除) | CaptureCoordinatorTests.testCancelProducesNothing | [ ] |
| 11 | FR-12/13 | 檢查 ~/Pictures/S-Shot | 資料夾自動建立,檔名 `S-Shot yyyy-MM-dd HH.mm.ss.png` | FileNamerTests, ScreenshotSaverTests | [ ] |
| 12 | FR-14 | Retina 螢幕全螢幕截圖 | 檔案像素等於螢幕實際像素 | RenderingTests, RegionComposerTests | [ ] |
| 13 | FR-11 | 設定切 JPG 後截圖 | 輸出 .jpg | ScreenshotSaverTests.testJpgSetting | [ ] |
| 14 | FR-5 | 設定改快捷鍵;設為 ⌘⇧3 | 新快捷鍵生效;⌘⇧3/4/5 顯示衝突警告;重複顯示重複警告 | SettingsTests, HotkeyRegistryTests | [ ] |
| 15 | FR-15 | 結束並重開 App | 設定保留 | SettingsTests.testRoundTrip | [ ] |
| 16 | NFR-2 | 快捷鍵到選取介面 | 體感 < 300ms | — | [ ] |
| 17 | FR-10 | 標註視窗按 Esc | 視窗關閉,無新檔案,卡片仍在,剪貼簿保留截圖(F-011) | AnnotatorKeymapTests (Esc) | [ ] |
| 18 | NFR-2 | 4K/5K 螢幕全螢幕截圖後快速拖曳畫筆 | 筆劃跟手,無明顯延遲 | — | [ ] |
| 19 | FR-3/14 | 混合縮放多螢幕(Retina + 外接 1x):在另一螢幕上做視窗截圖 | 輸出像素 = 視窗大小 × 該螢幕縮放;標註線寬視覺一致 | SelectionGeometryTests, RegionComposerTests | [ ] |
| 20 | FR-5 | 設定頁錄製快捷鍵,按下目前已使用的同一組合 | 可錄回;錄製結束後全域快捷鍵仍可用 | HotkeyRegistryTests (suspend/resume) | [ ] |
| 21 | FR-10 | 存檔資料夾設為唯讀後按「完成」 | 出現錯誤提示,標註視窗保留 | CaptureCoordinatorTests (write failure) | [ ] |
| 22 | FR-5 | 刪除設定(`defaults delete com.sshot.app`)後啟動,按 ⌥⇧3 / ⌥⇧4 | 分別觸發全螢幕、區域截圖;設定頁視窗截圖顯示「未設定」 | SettingsTests.testDefaults | [ ] |
| 23 | FR-5 | 設定頁指定 ⌥⇧5;按「清除」;按「恢復預設快捷鍵」 | 顯示「保留給未來的螢幕錄影」;清除後顯示未設定;恢復為 ⌥⇧3/4 | SettingsTests (reserved) | [ ] |
| 24 | FR-6 | 於系統設定移除 S-Shot 螢幕錄製權限後截圖 → 開啟系統設定並授權 | 出現「權限已生效」提示可直接截圖;若未出現,「重新啟動 S-Shot」可自動重開 | PermissionWatcherTests | [ ] |
| 25 | FR-10 | 按「完成」 | 出現「已複製並儲存」提示,按「在 Finder 中顯示」選取該檔 | CaptureCoordinatorTests.testOutputResultMessage | [ ] |
| 26 | FR-10 | 存檔資料夾設唯讀 → 按完成(失敗)→ 恢復寫入權限 → 再按完成 | 只產生一個檔案,無 (2) | CaptureCoordinatorTests (retry) | [ ] |
| 27 | FR-16 | 用橢圓、螢光筆畫圖;連點三次編號工具,撤銷一次再點 | 橢圓空心;螢光筆半透明可看見底下文字;編號依序 1、2、3,撤銷後下一個為 3 | AnnotationToolsTests | [ ] |
| 28 | FR-17 | 文字工具點擊畫面輸入中英文,Enter 完成;另一處輸入後按 Esc | 文字以目前顏色與字級出現在點擊位置;Esc 不留下文字也不關閉視窗 | DrawingSessionTests, AnnotationToolsTests | [ ] |
| 29 | FR-18 | 遮蔽工具切換馬賽克/模糊各框一塊含文字的區域,按完成 | 預覽與輸出檔中該區文字皆無法辨讀 | AnnotationToolsTests (redact) | [ ] |
| 30 | FR-19 | 依序按 P A R E H T M N 與 1 2 3 | 工具列跟著切換工具與線寬;文字輸入中按這些鍵只會輸入文字 | AnnotatorKeymapTests | [ ] |
| 31 | FR-8 | 選色票與線寬,關閉標註視窗再截一張 | 新視窗沿用上次的工具、顏色、線寬 | AnnotationPreferencesTests | [ ] |
| 32 | FR-20 | 觸控板捏合、⌘+ / ⌘- / ⌘0 | 畫面縮放與平移;縮放後繪圖位置仍準確 | ZoomTests | [ ] |
| 33 | FR-21 | 擷取含中英文的畫面 → 「擷取文字」→ 框選一段;再按一次 → 直接 Enter | 剪貼簿為該段/整張文字,出現「已複製 N 行」提示 | TextRecognitionTests | [ ] |
| 34 | FR-1/22 | 區域截圖,移動滑鼠並拖曳 | 背景畫面凍結;游標旁有放大鏡;選框下方顯示「寬 × 高」(輸出像素) | SelectionStateMachineTests | [ ] |
| 35 | FR-27 | 多螢幕(最好一台 Retina + 一台 1x):從一個螢幕拖曳到另一個 | 輸出包含兩邊內容、位置正確,解析度以較高縮放輸出;螢幕間空白處為黑色 | RegionComposerTests | [ ] |
| 36 | FR-26 | 選單 > 延時截圖 > 區域 3 秒:選範圍後打開一個下拉選單 | 選單列圖示依序顯示 3、2、1 後恢復相機圖示;輸出是倒數結束時的畫面(含下拉選單) | CaptureCoordinatorTests (delay) | [ ] |
| 37 | FR-25 | 設定切「只複製」「只儲存」各截一張;再開「跳過標註」截一張 | 只複製:無新檔;只儲存:剪貼簿不變;跳過標註:不建卡片、不開標註視窗,直接輸出並出現提示(F-011 DEC-5) | CaptureCoordinatorTests (action) | [ ] |
| 38 | FR-23 | 連續存 3 張 → 選單「最近截圖」→ 點一項;刪除其中一個檔案再開選單 | 最新在上;點擊於 Finder 選取;已刪除的項目消失 | RecentCapturesTests | [ ] |
| 39 | FR-24 | 設定開「視窗截圖包含陰影」,PNG 格式做視窗截圖 | 輸出含視窗陰影與透明背景,視窗本體未被縮小 [UNCONFIRMED: SCContentFilter.contentRect 是否含陰影範圍] | — | [ ] |
| 40 | FR-28 | 設定開「開機時自動啟動」,登出再登入 | 「系統設定 > 一般 > 登入項目」出現 S-Shot 並自動啟動;若無法註冊,設定頁顯示原因 | — | [ ] |
| 41 | NFR-2 | 多螢幕下按 ⌥⇧4 | 凍結畫面與覆蓋層在 300ms 內出現(凍結需先擷取所有螢幕) | — | [ ] |
| 42 | FR-29 | 畫長方形、橢圓、文字、編號、模糊、馬賽克、箭頭、畫筆、螢光筆各一個,用任一工具逐一拖曳 | 每個都跟著滑鼠移動,放開後停在新位置;拖曳中原位置不留殘影 | DrawingSessionEditingTests | [x] |
| 43 | FR-29 | 點一下長方形/橢圓/模糊,拖四個角;點一下箭頭,拖兩端 | 出現藍色虛線框與白色方形控制點;角落縮放時對角固定,可拖過對角翻轉;箭頭端點各自移動 | AnnotationGeometryTests | [ ] |
| 44 | FR-29 | 在大長方形/橢圓「內部」空白處拖曳 | 畫出新標註,而不是移動外框;只有點在邊框附近才會拖動外框 | AnnotationGeometryTests (outline) | [ ] |
| 45 | FR-29 | 拖曳模糊/馬賽克到含文字的另一處 | 拖曳中顯示虛線框;放開後新位置被遮蔽,原位置恢復清晰 | — | [ ] |
| 46 | FR-29 | 選取標註後按 Delete;選取後按 Esc;未選取時按 Esc | 刪除選取的標註;Esc 先取消選取,沒有選取時才關閉視窗 | AnnotatorKeymapTests (delete) | [ ] |
| 47 | FR-29 | 選取標註後點色票、改線寬;選取文字改字級;選取模糊改成馬賽克 | 只改選取的那個,下一個新標註也沿用新設定;工具列顯示選取標註適用的選項 | DrawingSessionEditingTests (restyle) | [ ] |
| 48 | FR-29 | 雙擊文字標註,修改後 Enter;再雙擊清空內容後 Enter | 原文字被替換;清空等同刪除;編輯中原文字不重疊顯示 | DrawingSessionEditingTests (text) | [ ] |
| 49 | FR-29 | 移動、縮放、刪除、改色各做一次後連按 ⌘Z,再 ⇧⌘Z | 每個操作各退一步(一次拖曳一步),重做依序恢復;復原後選取框消失 | AnnotationHistoryTests | [ ] |
| 50 | FR-29 | 游標移到標註上、移到選取標註的控制點上 | 標註上顯示手形游標;控制點上顯示十字游標 | — | [ ] |
| 51 | FR-30 | 畫幾個不同標註,選橡皮擦(或按 X)從其中兩個上拖過 | 拖過的標註即時消失,其餘不變;游標在標註上顯示消失游標;底圖不受影響 | EraserTests | [x] |
| 52 | FR-30 | 承上按 ⌘Z,再 ⇧⌘Z | 一次 ⌘Z 兩個標註同時恢復;重做再同時消失 | EraserTests (one step) | [x] |
| 53 | NFR-4 | 在 Retina 螢幕用觸控板框選一段小字截圖;同一區域用系統 ⌘⇧4 也截一張,兩張都用「預覽程式」打開 | S-Shot 的字跟系統截圖一樣銳利;兩張以相同大小開啟(「顯示檢閱器」中為 144 dpi) | RegionComposerTests (pixel-exact)、testEncodingRecordsDpiFromScale | [x] |
| 54 | FR-31 | 中文系統下截圖,滑鼠逐一停在工具列每個圖示上,再逐一點擊 | 工具列無中文字;提示為中文且含快捷鍵(如「橢圓 (E)」);每個圖示功能與改版前相同;線寬/字級/遮蔽效果下拉只顯示圖示;完成鍵為強調色 | ToolbarItemsTests | [x] |
| 55 | FR-31 | 系統設定 > 一般 > 語言與地區,把 English 拖到第一位,重開 S-Shot 後截圖 | 工具列提示改為英文(如「Ellipse (E)」);改回中文後恢復 | ToolbarItemsTests (language) | [x] |
| 56 | F-010 B | 區域截圖 1440×900 左右的範圍,看標註視窗 | 標題為「S-Shot 標註 — 寬 × 高」(輸出像素);畫布四周有細框與柔和陰影;底部狀態列左側顯示「已複製到剪貼簿」 | StatusPresentationTests (title) | [x] |
| 57 | F-010 B | 承上畫一個矩形;再全部 ⌘Z | 約 0.25 秒內狀態列變「已更新(含標註)」;全部撤銷後回到「已複製到剪貼簿」;文字靜態不閃爍 | StatusPresentationTests (preview status) | [x] |
| 58 | F-010 B | 標註視窗開著時,到別的 App 複製一段文字(或用「擷取文字」);回來再畫一筆 | 1 秒內狀態列變橘色「剪貼簿已被其他內容取代」;再畫一筆後恢復「已更新(含標註)」 | StatusPresentationTests (replaced) | [x] |
| 59 | F-010 B | 狀態列按「100%」「適合視窗」;再用 ⌘+ / ⌘- / 觸控板縮放 | 縮放切換正確;右側百分比隨時更新(如 67%、100%、150%);淺色/深色模式皆清楚 | StatusPresentationTests (percent) | [x] |
| 60 | F-010 D | 「複製並儲存」模式按完成;「只複製」模式按完成(或跳過標註) | 存檔時 HUD 有綠色勾、40pt 縮圖、訊息與檔名、「在 Finder 中顯示」鈕;只複製時只有綠勾與訊息、無縮圖;HUD 淡入淡出、不搶焦點 | StatusPresentationTests (HUD) | [x] |
| 61 | F-010 D | 觸發一次失敗(如 OCR 對空白畫面)與一般提示 | 失敗為紅色圖示,一般提示為灰色資訊圖示 | StatusPresentationTests (kind) | [x] |
| 62 | F-010 F | 點選單列圖示 | 每項前有 SF Symbol;區域/全螢幕右側顯示目前快捷鍵(預設 ⌥⇧4、⌥⇧3),視窗截圖無快捷鍵時不顯示 | StatusPresentationTests (menu, hotkey) | [x] |
| 63 | F-010 F | 到設定改區域截圖快捷鍵,不重開 App 再打開選單 | 選單右側快捷鍵同步更新 | — | [x] |
| 64 | F-010 F | 選單 > 延時截圖(3 秒):點上方「5 秒」,再選「區域截圖」;重開 App 後再看 | 點秒數時選單不關閉,父項目標題變「延時截圖(5 秒)」;倒數 5 秒;重開 App 回到 3 秒 | StatusPresentationTests (delay) | [x] |
| 65 | F-010 A | 開標註視窗看工具列;用滑鼠逐一點每個工具,再用快捷鍵 P/H/A/R/E/N/T/B/X 切換 | 工具分 4 組:畫筆・螢光筆/箭頭・矩形・橢圓/編號・文字/遮蔽・橡皮擦;任何時刻只有一個工具呈選中;快捷鍵與改版前相同 | ToolbarItemsTests (groups, shortcuts) | [x] |
| 66 | F-010 A | 依序選畫筆、文字、遮蔽、橡皮擦,看工具列下方的選項列 | 左側顯示工具名;畫筆:色票+「+」+線寬;文字:色票+「+」+字級;遮蔽:只有遮蔽效果;橡皮擦:只有提示「拖過標註即可擦除」;列高不跳動 | OptionBarTests | [x] |
| 67 | F-010 A | 用文字工具時點選一個矩形 | 選項列左側變「已選取:矩形」,顯示色票與線寬;改色只套到該矩形 | OptionBarTests (selection) | [x] |
| 68 | F-010 A | 點各色票;按「+」在系統取色器挑一個自訂色畫一筆;取色器開著時關閉標註視窗 | 選中的色票有強調色外環(白、黑色票在淺/深色模式都看得見);自訂色時沒有色票被圈選;關窗後取色器一併關閉 | OptionBarTests (swatch) | [x] |
| 69 | F-010 A | 剛開視窗看撤銷/重做;畫一筆後再 ⌘Z | 一開始兩個都不可按;畫後撤銷可按;撤銷後重做可按 | — | [x] |
| 70 | F-010 A | 按「擷取文字」→ 框選一段 | 框選時選項列顯示「拖曳框選範圍・Enter 辨識整張・Esc 取消」(不再出現 HUD 提示);辨識中顯示「辨識中…」;完成後恢復工具選項並跳出結果 HUD | OptionBarTests (OCR modes) | [x] |
| 71 | F-010 A | 看右上「取消」「完成」,滑鼠停留 | 兩鈕皆為圖示+文字;「完成」為強調色、文字清楚可讀(淺/深色模式);提示含「(Esc)」「(Enter)」 | ToolbarItemsTests (tooltips) | [x] |
| 72 | F-010 G | 選取一個標註、用 OCR 框選 | 選取虛線框與框選範圍為品牌藍(較深的 App icon 藍),在白底與深色截圖上都看得見;HUD 圓角與間距一致 | — | [x] |
| 73 | F-010 C | 區域截圖,先不拖曳看畫面;拖曳後放開 | 暗化比改版前深;上方中央有提示條「拖曳選取範圍・Esc 取消」;放開後選取框外白內藍描邊、8 個白底藍框把手,提示條變「拖曳把手調整・Enter 截取・Esc 取消」並出現「✓ 截取」 | SelectionAdjustTests (hints) | [x] |
| 74 | F-010 C | 調整中:拖右下角、拖左邊、拖過對邊;游標移到四邊、四角、框內 | 角落雙向縮放、邊只單向;拖過對邊會翻轉;尺寸標籤即時更新;四邊為左右/上下調整游標,四角為十字,框內為手形 | SelectionAdjustTests (resize, hit) | [x] |
| 75 | F-010 C | 調整中:在框內拖曳到螢幕邊緣外;把框縮到極小後放開 | 移動時框停在螢幕邊緣不超出;縮太小放開後恢復原框 | SelectionAdjustTests (move, revert) | [x] |
| 76 | F-010 C | 調整中分別用 Enter、框內雙擊、點「✓ 截取」;再試 Esc 與右鍵 | 前三者都開啟標註視窗且內容為選取範圍;Esc/右鍵取消,無視窗無檔案 | SelectionAdjustTests (confirm) | [x] |
| 77 | F-010 C | 調整中在框外重新拖曳一個新範圍;再在框外單點一下 | 拖曳產生新選取並可再調整;單點不取消,保留原選取 | SelectionAdjustTests (redraw, stray click) | [x] |
| 78 | F-010 C | 把選取框拉到螢幕最上方 | 提示條自動移到螢幕下方(不壓到 Dock),不遮住選取框 | — | [x] |
| 79 | F-010 C | 移動游標到純白、純黑、彩色區域 | 放大鏡下方顯示座標與色塊 + HEX(如 #FFFFFF、#000000);靠近螢幕底部時資訊框移到放大鏡上方 | PixelColorTests | [x] |
| 80 | F-010 C | 多螢幕:從主螢幕拖到副螢幕後放開,在副螢幕調整把手再按 Enter | 提示條跟著游標所在螢幕;兩螢幕上的框與把手位置連續;Enter 有效,輸出跨螢幕內容 | SelectionAdjustTests (clamp) | [x] |
| 81 | F-010 C | 視窗截圖模式 | 提示條為「點選要截取的視窗・Esc 取消」,無把手、無截取鈕;點擊視窗直接截取 | SelectionAdjustTests (hints) | [x] |
| 82 | F-010 E | 開設定,依序點「一般」「截圖」「快捷鍵」 | 工具列有齒輪/相機/鍵盤三個分頁;視窗高度隨內容動畫調整、寬度固定;各設定與改版前相同且修改後立即生效 | — | [x] |
| 83 | F-010 E | 在「快捷鍵」把區域截圖設成 ⌘⇧4;再把全螢幕設成同一組;切到「一般」改完成後動作再切回 | 衝突警告以獨立一行(含警示圖示)完整顯示;跨分頁修改不會互相覆蓋;「恢復預設快捷鍵」有效 | SettingsAnnotationRenderingTests (HotkeyConflicts) | [x] |
| 84 | F-011 | 區域截一張 | 截圖所在螢幕右下角(避開 Dock)出現單張預覽卡片,縮圖完整不裁切;剪貼簿立即可貼上該截圖;不開標註視窗、不搶目前 App 的焦點 | CaptureCardOutputTests (copy), CardStackLayoutTests | [x] |
| 85 | F-011 | 滑鼠移到卡片上 | 縮圖變暗,中央出現 Edit(強調色)與 Save,左上角出現 ✕;移開後恢復;滑鼠提示文字正確 | — | [x] |
| 86 | F-011 | 連續截 4 張(含一次延時截圖) | 每次都能截;卡片疊成一疊,最新在最前、最多露出 3 層並顯示張數「4」;剪貼簿為最後一張;截圖畫面中不會出現卡片本身 | CaptureQueueTests, CardStackLayoutTests (collapsed) | [x] |
| 87 | F-011 | 滑鼠移入堆疊停一下,再移出 | 約 0.15 秒後向上展開成一列,最新那張留在原位;移出約 0.5 秒後收回;只擦過不會閃動 | CardStackLayoutTests (expanded) | [x] |
| 88 | F-011 | 展開後對中間一張按 Save、另一張按 ✕ | Save:存檔、出現含縮圖的 HUD、加入「最近截圖」、該卡片消失;✕:卡片消失、無檔案;其他卡片不受影響 | CaptureCardOutputTests (save), CaptureQueueTests | [x] |
| 89 | F-011 | 設定「只複製」後對卡片按 Save | 仍會存檔(Save 一律存檔) | CaptureCardOutputTests (ignores action) | [x] |
| 90 | F-011 | 對一張卡片按 Edit;標註視窗開著時再截一張;回來看卡片 | 能在編輯中繼續截圖;被編輯的卡片顯示「✎ 編輯中」,按鈕變「前往視窗」(按下把視窗帶到前面),Save 與 ✕ 停用 | CaptureQueueTests (editing) | [x] |
| 91 | F-011 | 兩張卡片各自 Edit,同時開兩個標註視窗分別完成/取消 | 兩個視窗互不干擾;完成的那張卡片消失並依設定輸出,取消的那張卡片恢復一般狀態 | CaptureQueueTests | [x] |
| 92 | F-011 | 堆疊 10 張以上後展開 | 展開列超過螢幕高度時可捲動,一開始顯示最新幾張 | CardStackLayoutTests (scrolls) | [x] |
| 93 | F-011 | 有 2 張卡片(其中一張編輯中並畫了標註)時,選單「結束 S-Shot」→ 分別試「取消」「全部儲存後結束」;再重開截一張後選「直接結束」 | 出現「還有 2 張截圖尚未處理」;取消:App 不結束;全部儲存:兩張都存檔(編輯中那張含標註)後結束;直接結束:不存檔直接結束 | QuitPromptTests, CaptureCardOutputTests (annotations) | [x] |
| 94 | F-011 | 存檔資料夾設為無寫入權限的位置,按卡片 Save | 出現紅色失敗 HUD,卡片保留;改回後再按 Save 成功 | CaptureCardOutputTests (failure) | [x] |
| 95 | F-011 | 在副螢幕截圖;切換到全螢幕 App 或其他桌面空間 | 卡片移到副螢幕右下角;在全螢幕 App / 其他空間仍看得到卡片;淺色/深色模式皆清楚 | CardStackLayoutTests (origin) | [x] |
| 96 | F-012 | 連續截 3 張,滑鼠移入堆疊展開 | 列表最上方出現固定的標題列「全部儲存 (3)」「全部捨棄」;每張卡片縮圖下方顯示「HH:mm:ss · 寬 × 高」(如 14:32:07 · 1440 × 900,尺寸為實際像素);縮圖不被資訊列遮住;收回堆疊後資訊列與標題列消失 | CardBatchTests (info, layout) | [x] |
| 97 | F-012 | 只有 1 張卡片時滑鼠移上去 | 不展開、沒有標題列與資訊列(與 F-011 相同) | CardBatchTests (collapsed) | [x] |
| 98 | F-012 | 3 張卡片中對 1 張按 Edit(視窗保持開著),回到堆疊展開 | 標題列變「全部儲存 (2)」;按下後另外 2 張存檔並消失,編輯中那張保留;HUD 顯示「已儲存 2 張截圖」,按「在 Finder 中顯示」會同時選取這 2 個檔案;「最近截圖」多了 2 筆 | CardBatchTests (batchIDs, summary) | [x] |
| 99 | F-012 | 展開後按「全部捨棄」一次,等 3 秒以上不動 | 按鈕變紅色「確定捨棄 N 張?」;約 3 秒後恢復「全部捨棄」,卡片都還在 | CardBatchTests (confirm, timeout) | [x] |
| 100 | F-012 | 按「全部捨棄」後 3 秒內再按一次;另一次按一下後把滑鼠移出讓堆疊收回,再展開 | 第二次按下後非編輯中的卡片全部消失、沒有存檔;移出收回再展開時按鈕已恢復「全部捨棄」 | CardBatchTests (confirm, reset) | [x] |
| 101 | F-012 | 所有卡片都按了 Edit(標註視窗都開著),展開堆疊 | 「全部儲存 (0)」「全部捨棄」兩個按鈕都停用 | CardBatchTests (titles) | [x] |
| 102 | F-012 | 存檔資料夾設為無寫入權限,展開後按「全部儲存」;另外堆疊 10 張以上展開並捲動 | 出現紅色 HUD「儲存失敗,N 張未儲存」與原因,卡片全部保留;捲動長列表時標題列固定不動、卡片不會捲到標題列後面;淺色/深色模式文字皆清楚 | CardBatchTests (summary, scrolls) | [x] |

| 103 | F-013 | 按 ⌥⇧5,在即時畫面(非凍結)拖一個區域放開 | 開始錄影:區域外圍出現紅色虛線框;選單列圖示變紅色停止圖示;選單第一項變「停止錄影」、「錄製全螢幕」隱藏 | RecordingSessionTests | [x] |
| 104 | F-013 | 錄影中移動視窗、捲動頁面約 5 秒,再按 ⌥⇧5 | 錄影停止:紅框消失、圖示恢復;側邊出現影片小卡,縮圖為第一格,右下角「▶ 00:05」左右;剪貼簿內容沒有改變(DEC-13) | RecordingCardsTests, ClipMedia | [x] |
| 105 | F-013 | 選單「錄製全螢幕」錄幾秒,用選單「停止錄影」結束 | 錄的是滑鼠所在螢幕整個畫面,沒有紅框;產生影片小卡 | RecordingRegion (fullDisplay) | [x] |
| 106 | F-013 | 錄影中讓已有的截圖小卡、HUD 留在畫面上;停止後按 Edit 播放 | 影片裡看不到紅框、小卡、HUD(S-Shot 自己的視窗都不入鏡,DEC-7);看得到滑鼠游標 | ScreenRecorder (filter) | [x] |
| 107 | F-013 | 有兩個螢幕時,拖一個跨兩個螢幕的區域錄影 | 只錄選區中心所在那個螢幕的部分;紅框只框住實際錄的範圍 | RecordingRegionTests (cross-display) | [x] |
| 108 | F-013 | 按 ⌥⇧5 出現選取畫面後按 Esc;再按一次 ⌥⇧5 出現選取畫面時又按 ⌥⇧5 | Esc 取消,沒有開始錄影;選取中再按 ⌥⇧5 沒有反應(仍在選取,DEC-14) | RecordingSessionTests | [x] |
| 109 | F-013 | 影片小卡按 Edit | 開啟錄影編輯視窗,可播放;下方有「GIF fps 10 / 20 / 50」分段按鈕(預設 10)、「存成 GIF」「存成 MP4」;小卡顯示「✎ 編輯中」,Save 與 ✕ 停用 | RecordingEditorWindow | [x] |
| 110 | F-013 | 在編輯視窗分別選 10、20、50 各按一次「存成 GIF」 | 轉檔時出現進度條與「取消」、按鈕停用;完成後 HUD「已儲存」與檔名,可在 Finder 顯示;三個 GIF 用瀏覽器開啟都會循環播放、速度與原影片一致、尺寸為 1x;小卡仍在(DEC-9) | GIFExporterTests | [x] |
| 111 | F-013 | 錄一段 30 秒以上的影片,選 50 fps 存成 GIF,轉檔中按「取消」;再試一次轉檔中直接關閉編輯視窗 | 取消/關閉後進度條消失,存檔資料夾沒有留下 GIF 半成品;App 沒有卡住 | GIFExporterTests (cancel) | [x] |
| 112 | F-013 | 在編輯視窗按「存成 MP4」,關閉視窗後再按小卡 Save | 兩次都在存檔資料夾產生「S-Shot 日期 時間.mp4」(同秒時加 (2));存檔可用 QuickTime 播放;按 Save 後小卡消失 | RecordingNamingTests | [x] |
| 113 | F-013 | 截 2 張圖、錄 1 段影片,展開堆疊 | 卡片依時間由新到舊混合排列;影片卡資訊列為「HH:mm:ss · 00:05 · 寬 × 高」;「全部儲存 (3)」存下 2 張 PNG/JPG 與 1 個 MP4,HUD「已儲存 2 張截圖、1 段錄影」 | RecordingCardsTests (summary) | [x] |
| 114 | F-013 | 截 1 張圖、錄 1 段影片後選「結束 S-Shot」;另外錄影進行中選「結束 S-Shot」 | 第一種出現「還有 1 張截圖、1 段錄影尚未處理」,「全部儲存後結束」兩者都存檔;錄影中則提示先停止錄影,App 不結束 | RecordingCardsTests (quit) | [x] |
| 115 | F-013 | 設定頁把某個截圖快捷鍵設成 ⌥⇧5 | 該欄顯示「⌥⇧5 已用於螢幕錄影」 | — | [x] |
| 116 | F-013 | 截圖回歸抽測:重做 #90、#93、#96、#98 | 結果與當初相同(錄影功能沒有影響截圖) | 既有 250 項測試 | [x] |
| 117 | F-013 v2 | 打開「設定 > 快捷鍵」 | 多一列「螢幕錄影 ⌥⇧5」;選單「錄製區域」右側也顯示 ⌥⇧5 | RecordingSettingsTests (defaults) | [x] |
| 118 | F-013 v2 | 把螢幕錄影快捷鍵改成另一組(例如 ⌃⌥R),關閉設定後按新的與舊的 ⌥⇧5 | 新的一組開始錄影,⌥⇧5 不再有反應;選單顯示新的組合;重開 App 後仍是新組合 | RecordingSettingsTests (round trip) | [x] |
| 119 | F-013 v2 | 按「清除」移除錄影快捷鍵,重開 App | 選單「錄製區域」右側沒有快捷鍵,仍可從選單錄影;重開後仍是「未設定」(不會變回 ⌥⇧5) | RecordingSettingsTests (cleared) | [x] |
| 120 | F-013 v2 | 把錄影快捷鍵設成與區域截圖相同;另外把某個截圖快捷鍵設成目前的錄影快捷鍵 | 兩列分別出現「與截圖快捷鍵重複」「與螢幕錄影快捷鍵重複」警告;關閉設定時出現紅色 HUD 提示錄影快捷鍵被佔用 | RecordingSettingsTests (conflicts) | [x] |
| 121 | F-013 v2 | 在「螢幕錄影」列按下按鈕後按 ⌥⇧5 | 被記錄成快捷鍵,不會開始錄影 | — | [x] |
| 122 | F-013 v2 | 「恢復預設快捷鍵」 | 三個截圖快捷鍵與螢幕錄影都回到預設(錄影 ⌥⇧5) | — | [x] |
| 123 | F-013 v2 | 「設定 > 錄影」關掉「顯示滑鼠游標」、打開「點擊時標示」、選 30 fps、關掉「錄影時顯示紅框」,錄一段並點擊幾下 | 影片裡沒有游標、點擊處有圓圈;錄影時沒有紅框;改回預設後再錄則恢復原樣 | ScreenRecorder (config) | [x] |
| 124 | F-013 v2 | 「設定 > 錄影」GIF 預設 fps 選 20、輸出尺寸 2x、關掉「循環播放」,在 Retina 螢幕錄一段後開編輯視窗存成 GIF | 編輯視窗預設選 20;GIF 尺寸為 1x 的兩倍(錄影原始像素);瀏覽器開啟只播放一次;在編輯視窗改選 50 只影響這次,設定仍是 20 | RecordingSettingsTests (scale), GIFExporterTests (play once) | [x] |
| 125 | F-013 v3 | 只開著選單列圖示(沒有卡片、沒有其他 S-Shot 視窗)時區域錄影 5 秒,停止後播放 | 影片裡看不到紅色虛線框與控制列(先前會錄進紅框) | ScreenRecorder (filter) | [x] |
| 126 | F-013 v3 | 區域錄影開始後看控制列 | 控制列出現在錄影區域正下方、置中、在紅框外;顯示「● 00:00」並每秒增加;選區貼近螢幕底部時改到上方;可以拖曳移動 | RecordingControlsTests (placement) | [x] |
| 127 | F-013 v3 | 錄製全螢幕 | 控制列在螢幕底部置中(Dock 上方);錄完的影片裡看不到控制列 | RecordingControlsTests (full screen) | [x] |
| 128 | F-013 v3 | 錄 3 秒 → 按「暫停」→ 等 5 秒並移動視窗 → 按「繼續」→ 再錄 3 秒 → 按「結束」 | 暫停時顯示「已暫停 00:03」、時間停住、按鈕變「繼續」;選單出現「繼續錄影」;結束後小卡時長約 00:06,播放時看不到暫停期間的畫面,前後兩段接在一起 | ScreenRecorderTests, ClipJoinerTests, RecordingClock | [x] |
| 129 | F-013 v3 | 錄影中用選單「暫停錄影」/「繼續錄影」;暫停中按錄影快捷鍵 | 選單與控制列狀態一致;暫停中按快捷鍵直接結束並產生小卡 | RecordingSessionTests (pause) | [x] |
| 130 | F-013 v3 | 快速連按「暫停」「繼續」數次後結束 | App 不卡住;產生一張小卡,影片可播放 | — | [x] |
| 131 | FR-50 | 打開設定,依序切換「一般」「截圖」「錄影」「快捷鍵」四個分頁 | 視窗標題為「設定」(不是 Untitled);四個分頁視窗大小與位置都不變、內容沒有被裁切;視窗無法縮放 | — (視覺檢查) | [x] |
| 132 | FR-51 | 「一般 > 外觀」依序選淺色、深色、跟隨系統(同時開著設定、一張預覽卡片、一個標註視窗、一個錄影編輯視窗) | 每次選擇後四個視窗與 HUD 立即換成對應外觀,不需重開;跟隨系統時與 macOS 目前外觀一致;重開 App 後仍是上次選擇 | AppPreferencesTests (appearance) | [x] |
| 133 | FR-52 | 「一般 > 語言」改選 English | 出現「重新啟動 S-Shot 後生效」與「立即重新啟動」鈕;改回目前語言時提示消失;尚未重啟前介面文字不變 | AppPreferencesTests (language mapping) | [x] |
| 134 | FR-52 | 語言選 English 後按「立即重新啟動」,重開後抽查:選單列選單、預覽卡片(含展開標題列與資訊列)、標註視窗與工具列提示、錄影控制列、HUD(成功與錯誤)、設定四個分頁 | 全部為英文;沒有殘留中文;文字不被截斷(特別是錄影控制列、設定各列、卡片按鈕);單複數正確(1 capture / 2 captures) | LocalizationTests, LocalizedCountTests | [x] |
| 135 | FR-52 | 語言改回「跟隨系統」並重新啟動(系統為繁體中文) | 整個 App 恢復中文;若系統為簡體中文或日文則顯示英文 | AppPreferencesTests (language read-back) | [x] |
| 136 | FR-52 | 留下 1 張未存的預覽卡片,在設定按「立即重新啟動」;先選「取消」,再重做一次並選「全部儲存後結束」 | 取消時 App 繼續執行、卡片仍在、語言不變;選儲存後結束時卡片存檔、App 重新開啟並套用新語言 | — | [x] |
| 137 | FR-53 | 「設定 > 快捷鍵」把區域截圖設成 ⌘⇧4、螢幕錄影設成 ⌘⇧5(預設勾選「顯示 macOS 系統快捷鍵衝突提示」) | 兩列都顯示與系統快捷鍵衝突的提示 | AppPreferencesTests (capture warnings) | [x] |
| 138 | FR-53 | 取消勾選「顯示 macOS 系統快捷鍵衝突提示」;再把螢幕錄影設成與區域截圖相同 | 系統衝突提示在截圖與錄影列都消失;「與截圖快捷鍵重複」「與螢幕錄影快捷鍵重複」警告仍在;重開 App 後開關維持取消;按「恢復預設快捷鍵」不會改變開關 | AppPreferencesTests (warning switch, duplicates), RecordingSettingsTests (conflicts) | [x] |
| 139 | F-014 回歸 | 重做 #3、#9、#36、#113、#128 各一次(中文介面) | 截圖、標註存檔、批次儲存、錄影混合卡片、暫停 / 繼續行為與 F-013 驗證時相同,沒有因語系檔搬移而出現錯字、空白或 key 名稱(例如 settings.tab.general) | 既有測試 | [x] |
| #F17-1 | FR-61 | 按 ⌥⇧4,在提示條「比例」選 16:9,拖曳新選取、再依序拖 8 個把手(含邊與角) | 比例始終維持 16:9;靠近螢幕邊緣時框整個縮小而不是變形;尺寸標籤寬高比約 16:9 | SelectionRatioLockTests | [x] |
| #F17-2 | FR-61 | 選「固定解析度 1920 × 1080」,在 Retina 螢幕點一下;再到非 Retina 螢幕點一下;存檔後檢查圖片像素 | 尺寸標籤為「1920 × 1080」;圖片像素恰為 1920×1080 且不模糊;沒有把手,可拖曳移動;Retina 上選取框為 960 × 540 點 | SelectionSizeInputTests, MixedScaleSelectionTests | [x] |
| #F17-3 | FR-61 | (兩個不同縮放的螢幕並排)選 4:3 後從 1x 螢幕拖曳跨到 2x 螢幕;再把固定 1920×1080 放在兩螢幕交界 | 跨界選取以較高縮放輸出,尺寸標籤與存檔像素一致;固定尺寸輸出恰為 1920×1080(2x 側 960 × 540 點);1x 螢幕那一側為重新取樣(NFR-4 例外) | MixedScaleSelectionTests | [x] |
| #F17-4 | FR-62 | 選取後在提示條的寬欄位輸入 800、按 Enter;再選 4:3,輸入寬 800 / 高 300;輸入遠超過螢幕的值 | 尺寸立即改成 800(自由時高不變;4:3 時另一邊跟著變);超出螢幕的值被夾住;非數字會嗶一聲且不變 | SelectionSizeInputTests | [x] |
| #F17-5 | FR-62 | 在寬欄位輸入中按 Enter 與 Esc;點「鎖定目前比例」;選「自訂比例…」輸入 21:9 按 Enter | Enter 只套用尺寸、不截取;Esc 只離開欄位、不取消選取(再按 Esc 才取消);鎖定後拖曳維持目前比例;自訂比例顯示為化簡後的比例(7:3)並維持 | SelectionSizeInputTests (lock), SelectionPresetTests (parse) | [x] |
| #F17-6 | FR-61 | 選 16:9 後取消截圖,重新按 ⌥⇧4;再按「自由」 | 提示條仍顯示 16:9(記住上次);按「自由」後回到自由拖曳;重開 App 後同樣記住 | AppPreferencesTests | [x] |
| #F17-7 | FR-61 | 選 16:9 後,按 ⌥⇧5 開始螢幕錄影的選取 | 錄影選取沒有「比例」選單與寬高欄位、不鎖定比例、不吸附(完全是原本的行為) | RecordingSelectionRegressionTests | [x] |
| #F17-8 | FR-63 | 在有明顯邊框 / 方塊的畫面上按 ⌥⇧4,拖曳選取,角靠近邊框(約 6 pt 內);再調整把手;再整個移動選取 | 角、把手、移動時的邊都貼齊邊框並出現粉紅參考線,放開滑鼠後線消失;只在邊的延伸方向上有邊緣時才吸附 | SelectionSnapTests, EdgeSnapTests | [x] |
| #F17-9 | FR-63 | 拖曳時按住 Option,不動滑鼠再放開 Option | 按住時不吸附、放開立即貼齊(不需移動滑鼠);提示條有「按住 Option 暫停吸附」 | SelectionSnapTests (bypass) | [x] |
| #F17-10 | FR-63 | 按 ⌥⇧4 後立刻(索引尚未完成)拖曳;兩個 5K 顯示器同時開著 | 索引完成前行為與原本相同、不卡頓;完成後開始吸附;Activity Monitor 的記憶體在選取期間約增加 60 MB、結束後歸還 | EdgeSnapTests (cost, cancel) | [x] |
| #F17-11 | FR-63 | 「設定 > 截圖」取消勾選「選取時吸附到畫面邊緣」 | 不再吸附(Option 提示也消失);重開 App 後維持 | AppPreferencesTests | [x] |
| #F17-12 | NFR-2 | 分別在 master 與本分支,各按 10 次 ⌥⇧4 並以螢幕錄影 / 碼錶估計覆蓋層出現時間 | 兩者差距在量測誤差內,都 < 300 ms;(此項無法在無介面環境量測) | — | [x] |
| #F17-13 | F-017 回歸 | 全螢幕、視窗、區域三種模式各截一次;區域選取後取消、雙擊確認、框外重選、框外單點保留原選取 | 與 F-017 之前行為相同 | SelectionAdjustTests | [x] |
| #F17-14 | FR-63 | 拖曳選取時按住 Option 再放開,滑鼠不動 | 放開 Option 的瞬間選取立即貼齊最近的邊緣(已含在 #F17-9;此項單獨確認放開後恢復吸附) | SelectionSnapTests (bypass) | [x] |
| #F17-15 | FR-62 | 在寬欄位輸入「abc」按 Enter;再輸入 900 後按 Esc;選「自訂比例…」後按 Esc | 非數字只嗶一聲(不會嗶兩次);Esc 還原欄位數字、不取消選取;自訂比例輸入框立即消失 | — | [x] |
| #F15-1 | FR-58 | 對含 QR Code 的畫面(例如網頁上的 QR)按「擷取文字」 | 出現 QR 結果視窗,可複製內容;不含 QR 的圖行為與以往相同(文字複製到剪貼簿 + HUD) | BarcodeScanningTests | [x] |
| #F15-2 | FR-58 | QR 內容為網址時按「開啟連結…」;先按取消,再重做並按開啟 | 出現確認對話框、顯示完整網址、預設按鈕為取消;取消不開啟;按開啟才在預設瀏覽器開啟 | BarcodeScanningTests (classify, openableLink) | [x] |
| #F15-3 | FR-58 | QR 內容為 `file:///` 或自訂 scheme(或畫面上有兩個網址 QR) | 只有複製,沒有「開啟連結…」 | BarcodeScanningTests (scheme, ambiguous) | [x] |
| #F15-4 | FR-55 | 聚光燈(S)拖兩個重疊矩形,再存檔 | 框內與重疊處都亮,框外只暗一層(不越疊越暗);存檔的圖與畫面一致 | SpotlightTests (overlap, once) | [x] |
| #F15-5 | FR-55 | 聚光燈選取、移動、縮放、刪除、撤銷;與遮蔽、箭頭混用 | 拖曳中顯示白色虛線框;放開後暗化遮罩出現;選取框與把手正確;層次依加入順序 | SpotlightTests (hit, undo, ordering) | [x] |
| #F15-6 | FR-56 | 畫一個遮蔽,選取它,在選項列改為「純色」再撤銷 | 立即變成實心黑色;撤銷回到原效果 | SolidRedactTests | [x] |
| #F15-7 | FR-57 | 按「反相」兩次;反相後加紅色箭頭並依序撤銷 | 兩次回到原圖;箭頭仍是紅色;撤銷依序還原箭頭、反相 | ImageOperationsTests | [x] |
| #F15-8 | FR-57 | 只反相(不加標註)按「完成」,檢查檔案與剪貼簿;另測反相後按取消 | 檔案與剪貼簿都是反相後的圖;取消則不輸出 | CoordinatorInvertTests | [x] |
| #F15-9 | FR-57 | 反相後讓視窗保持開著,從別處觸發「結束 S-Shot → 全部儲存」;並看剪貼簿預覽狀態 | 存出的是反相後的圖;編輯中卡片的剪貼簿預覽是反相後的圖 | CoordinatorInvertTests (save, preview) | [x] |
| #F15-10 | FR-54 | 在卡片上 hover 按右上角圖釘;關閉該卡片 | 出現浮動視窗;卡片關閉後釘選仍在;切換桌面 / 全螢幕 App 時仍在最上層 | PinGeometryTests | [x] |
| #F15-11 | FR-54 | 在標註視窗按「釘選」(已加標註);關閉標註視窗 | 釘選的是目前成品;標註視窗不因釘選而關閉,關閉後釘選仍在 | PinGeometryTests | [x] |
| #F15-12 | FR-54 | 釘選視窗:捏合、⌥+滾輪、⌘+ ⌘- ⌘0、拖曳、右鍵複製 / 儲存 / 關閉、Esc、雙擊;連續釘選多張;結束 App | 縮放以游標為中心且限制在 10% ~ 800%;複製 / 儲存有 HUD;多張各自獨立;釘選不擋結束 App | PinGeometryTests | [x] |
| #F15-13 | FR-60 | 設定「截圖」分頁打開「截圖時播放音效」後截圖;再複製、釘選、儲存、編輯完成;關閉後截圖 | 只有截圖當下播放一次;之後動作無聲;關閉後無聲 | CaptureSoundTests | [x] |
| #F15-14 | FR-60 | 接上慢速 / 藍牙音訊裝置時開啟音效並截圖 | 介面不卡住(音效在背景佇列播放) | — | [x] |
| #F15-15 | FR-59 | 在很大的圖(例如 5K 全螢幕)上按「擷取文字」 | 約 10 秒內有結果(accurate 逾時則改 fast);兩者都逾時顯示「文字辨識逾時」 | OCRFallbackTests | [x] |
| #F15-16 | FR-59 | 辨識中英混排的一段文字(系統語言為繁體中文) | 中英文都能辨識,順序為系統語言在前 | OCRFallbackTests (language order) | [x] |

| #F20-1 | FR-64 | 錄一段 10 秒影片,開編輯視窗,拖曳時間軸的起點把手到約 2 秒、終點把手到約 7 秒;按空白鍵播放 | 時間軸高亮 2~7 秒,下方顯示「起點 0:02.x · 終點 0:07.x · 長度 …」;播放只在範圍內循環(到終點跳回起點);拖到對方附近時停在最短 0.2 秒 | TrimRangeTests | [x] |
| #F20-2 | FR-64 | 播放暫停在約 4 秒,按「設為起點」「設為終點」;再按「重設」 | 起點 / 終點設在目前播放位置(終點不會早於起點 + 0.2 秒);「重設」回到整段並變灰 | TrimRangeTests | [x] |
| #F20-3 | FR-64 | 時間軸取得焦點後按 ← → ;按住 Shift;按住 Option | ← → 以 0.1 秒移動起點、Shift 為 1 秒、Option 改移動終點;VoiceOver 讀出時間軸與起訖時間 | — (視覺檢查) | [x] |
| #F20-4 | FR-65 | 範圍 2~7 秒時按「存成 GIF」,再按「存成 MP4」 | 兩個檔案長度都約 5 秒;GIF 第一格是 2 秒當下的畫面;MP4 可用 QuickTime 播放,開頭沒有凍結或黑畫面;編輯視窗保留範圍(DEC-2),關閉再開回到整段 | ClipTrimmerTests, GIFExporterTests | [x] |
| #F20-5 | FR-65 | 範圍 2~7 秒時,不用編輯視窗,直接在小卡按 Save 或「全部儲存」 | 存下的是完整原始 MP4(DEC-1);範圍只影響編輯視窗內的兩個存檔鈕 | — | [x] |
| #F20-6 | FR-64 | 起點拖到最左、終點拖到最右(整段),存成 GIF / MP4;再把起點設在 0.01 秒附近、終點設在片尾附近(含小數秒) | 整段時與未剪輯時相同(GIF 影格數與每格延遲相同,MP4 為原檔複本);貼近 0 或片尾的範圍不報錯,長度與設定一致 | TrimRangeTests, ClipTrimmerTests | [x] |
| #F20-7 | FR-66 | 匯出 GIF 途中按「取消」;另外把存檔資料夾暫時設為唯讀後存成 GIF / MP4 | 存檔資料夾沒有新增任何檔案(包含隱藏的 .S-Shot-….partial);唯讀時出現「儲存失敗」HUD;既有檔案內容不變 | AtomicFileWriterTests, GIFExporterTests | [x] |
| #F20-8 | FR-66 | 在存檔資料夾已有同名檔時(例如事先建立同一秒的 S-Shot 檔名)連續存 GIF 兩次 | 新檔自動取新名稱(例如加 (2)),既有檔不被覆蓋 | AtomicFileWriterTests | [x] |
| #F20-9 | FR-67 | 在系統暫存目錄(`$TMPDIR`)放一個修改時間超過 1 小時的 `S-Shot-<UUID>.mp4`、一個剛建立的同命名檔、`S-Shot-notes.mp4`、`S-Shot-<UUID>.mp4.bak`,在存檔資料夾放過期的 `.S-Shot-<UUID>.partial` 與一般 MP4,重啟 App | 只有兩個過期且命名完全符合的檔案被刪;其他檔案(含符號連結與資料夾)原封不動 | RecordingTempCleanerTests, StaleTempSelectorTests | [x] |
| #F20-10 | FR-68 | 錄一段大部分時間畫面不動的影片(約 10 秒),存成 GIF(10 fps),與改版前同一支影片的 GIF 比大小 | 檔案明顯較小(記錄前後大小);用瀏覽器開啟播放速度與總長度與影片一致 | GIFExporterTests, GIFDelayMergerTests | [x] |
| #F20-11 | FR-64 | 英文介面與繁中介面、淺色與深色外觀下開編輯視窗 | 時間軸、按鈕與時間文字不被截斷;高亮與把手在兩種外觀下都清楚可辨 | LocalizationTests | [x] |
| #F20-12 | F-020 回歸 | 重做 #128(暫停 / 繼續後結束),再開編輯視窗存成 GIF 與 MP4 | 與 F-013 驗證時相同;匯出後存檔資料夾只有最終檔案 | 既有測試 | [x] |
| #F21-1 | FR-69 | 打開選單;到「設定 > 快捷鍵」替「捲動截圖」指定 ⌃⇧S;再把它設成與區域截圖相同、再設成與螢幕錄影相同;最後按「恢復預設快捷鍵」 | 選單在三種截圖之後有「捲動截圖」,指定後右側顯示 ⌃⇧S;重複時捲動列與對方那一列都顯示提示(「與截圖快捷鍵重複」/「與捲動截圖快捷鍵重複」等);恢復預設後捲動列為「未設定」 | ScrollCaptureTests (conflicts), AppPreferencesTests | [x] |
| #F21-2 | FR-70, FR-71 | Safari 開一篇長文章,捲動截圖選內文區域,用觸控板慢慢往下捲約 5 個畫面後按「完成」 | 覆蓋層收起後外框與面板以外的地方照常捲動(探測 4);長圖連續、沒有重複或缺列;網站頂端固定的導覽列只在最上方出現一次 | ScrollStitcherTests | [x] |
| #F21-3 | FR-71 | 同上改用滑鼠滾輪快速捲 | 跳太快時面板顯示「對不上,請往回捲一點」,往回捲一點後繼續接上;最終長圖沒有重複或缺列;面板高度數字持續更新(實際影格間隔約 50 ms,探測 2 無法自動量) | ScrollFrameMatcherTests | [x] |
| #F21-4 | FR-71 | Finder 清單視窗與「備忘錄」長筆記各做一次捲動截圖 | 捲軸條沒有被接進長圖(右側沒有斷續的捲軸);Finder 視窗能正常捲動 | ScrollFrameMatcherTests (scrollbar) | [x] |
| #F21-5 | FR-70, FR-72, DEC-2 | 捲到一半按 Esc;另一次按面板的「取消」;之後在 Safari 與 Finder 按 Esc;再按一次捲動截圖快捷鍵 | 沒有卡片、剪貼簿沒變;捲動截圖進行中 Esc 不會傳到前景 App(探測 1 無法自動確認),結束後在其他 App 的 Esc 恢復正常;可以重新開始 | ScrollCaptureTests (every way out releases Esc) | [x] |
| #F21-6 | FR-72, FR-73 | 選完區域直接按「完成」不捲動,再對同一區域做一次區域截圖,比較兩張(選區內不要有釘選圖片) | 兩張尺寸與色彩相同(以預覽程式或 `sips -g all` 比較像素尺寸) | ScrollStitcherTests (single frame), ScrollCaptureTests (region) | [x] |
| #F21-7 | FR-72, DEC-6 | 捲一個很長的頁面直到上限;開啟卡片的標註視窗並縮放、平移 | 到 30,000 px 自動完成並顯示 HUD;標註視窗 2 秒內開啟、縮放 / 平移順暢(否則依 DEC-6 改總像素上限並修 Spec) | ScrollStitcherTests (limit) | [x] |
| #F21-8 | FR-69 | 捲動截圖進行中按區域截圖與錄影快捷鍵;錄影中按捲動截圖快捷鍵;截圖覆蓋層顯示中按捲動截圖快捷鍵 | 都不會開始;捲動截圖選取中再按捲動截圖快捷鍵沒有反應 | ScrollCaptureTests (session) | [x] |
| #F21-9 | FR-73, F-014 | 依序把「完成後動作」設為三種、再開「跳過標註」與截圖音效各做一次;英文介面與淺色 / 深色外觀下看面板與設定列 | 輸出與一般截圖相同(含跳過標註);音效只播一次;面板與「捲動截圖」設定列的英文不被截斷,兩種外觀都清楚 | LocalizationTests | [x] |
| #F21-10 | FR-73 | 在 Retina 內建螢幕與非 Retina 外接螢幕各做一次(有 5K 螢幕時也做一次並留意面板高度更新是否明顯變慢) | 輸出像素為該螢幕實際像素(2x 螢幕上 100 pt 寬 = 200 px);5K 螢幕的影格率可接受(探測 2 只量了內建螢幕) | ScrollCaptureTests (region) | [x] |
| #F21-11 | FR-36, FR-38 | 很長的捲動截圖(長寬比約 1:20 以上)完成後看預覽卡片;複製到剪貼簿與存檔 | 縮圖完整不裁切,卡片高度在 100–160 pt 內;複製與存檔時介面停頓不超過約 1 秒(探測 3:5K 全寬 30,000 px 的 PNG 編碼 0.83 秒) | — | [x] |
| #F21-12 | FR-5, FR-69 | 把捲動截圖快捷鍵設成其他 App 已佔用的組合(或與區域截圖相同) | 顯示「捲動截圖快捷鍵 … 已被其他 App 或 S-Shot 的其他快捷鍵佔用」HUD;其他快捷鍵照常 | ScrollCaptureTests (registration failures) | [x] |
| #F21-13 | FR-70 | 捲動中按面板的「完成」與「取消」 | 按一下就有作用;被捲動的 App 保持在前景、鍵盤焦點不跑到 S-Shot(探測 4) | — | [x] |
| #F21-14 | F-021 回歸, NFR-2 | 三種截圖、區域錄影、F-017 的比例預設與吸附各做一次;比較 ⌥⇧4 覆蓋層出現速度與 master | 行為與 F-021 之前相同;速度無感差異 | 既有測試 | [x] |
| #F22-1 | FR-74, FR-76 | 選單「開啟圖片…」(或展開選單後按 ⌘O):選一張 S-Shot 自己存的 Retina PNG;再把同一張圖用「截圖」流程截一次比較 | 出現預覽卡片與標註視窗,標題是「檔名 — 寬 × 高」;線寬與文字大小與截同一張圖時相同 | ImageImportTests (scale, title) | [ ] |
| #F22-2 | FR-75 | 開檔視窗一次選三張(含一張文字檔改副檔名成 .png) | 兩張開啟(各一張卡片與一個視窗),壞檔以一個 HUD 說明檔名與原因 | ImageImportTests (unreadable) | [ ] |
| #F22-3 | FR-74 | Finder 對 JPEG / HEIC 按右鍵「打開檔案的應用程式」;再雙擊同一個檔案(打包後先開一次 App,仍看不到時執行 `lsregister -f build/S-Shot.app`) | 清單裡有 S-Shot;S-Shot 沒有變成任何類型的預設程式(雙擊仍用「預覽程式」開) | — | [ ] |
| #F22-4 | FR-74 | S-Shot 沒在執行時,從 Finder 用 S-Shot 開一張圖;再把兩張圖拖到 Finder 裡的 S-Shot.app 圖示上(若有把 S-Shot 加到 Dock,也拖到 Dock 圖示試一次) | App 啟動並直接進入編輯(冷啟動的開檔訊息順序以暫存佇列處理);拖到圖示上時兩張都開 | — | [ ] |
| #F22-5 | FR-76 | 標註後依三種「完成後動作」各按一次「完成」;取消一次;從卡片「全部儲存」一次;之後比對原始檔 | 新檔出現在存檔資料夾、命名照 FR-13;原始檔的修改時間與 `shasum` 都不變 | ImageImportTests (file unchanged) | [ ] |
| #F22-6 | FR-76 | 先複製一段文字,開圖後貼上;加標註、按「取消」、再從卡片按 Edit 後貼上;最後按「完成」 | 開啟與標註期間剪貼簿內容不變,狀態列不顯示「已複製」;「完成」後依完成後動作才有圖 | — | [ ] |
| #F22-7 | FR-75 | 手機拍的直式照片(EXIF 方向)、CMYK 或灰階 JPEG、動態 GIF 各開一次 | 直式照片方向正確;CMYK / 灰階能開且顏色正常;GIF 顯示第一格 | ImageImportTests (orientation, gray, GIF) | [ ] |
| #F22-8 | FR-75 | 開啟超過上限的圖(例如 40,000 px 寬);再以 5K × 30,000 的圖開啟並縮放一次 | 超過上限時 HUD 提示太大,沒有視窗、App 不卡住;接近上限的圖能編輯並縮放(記錄是否卡頓,卡頓時依計畫調整上限並修 Spec) | ImageImportTests (tooLarge) | [ ] |
| #F22-9 | FR-74, FR-76 | 英文介面與繁中介面、淺色與深色外觀下看選單項目「Open Image…」、失敗 HUD、視窗標題 | 文字不被截斷,兩種外觀都清楚 | LocalizationTests | [ ] |
| #F22-10 | FR-76 | 開啟的圖片上各做一次擷取文字、釘選、反相;按「取消」後確認卡片還在;有開啟的圖片卡片時結束 App | 功能與截圖相同;卡片保留;結束 App 的未處理詢問把它算進張數 | — | [ ] |
| #F22-11 | FR-76 | 一次開五張圖;再開一張很大的照片 | 五個視窗錯開排列,不全疊在中央;讀取大照片時選單列與其他視窗不卡住 | — | [ ] |
| #F22-12 | F-022 回歸 | 三種截圖各一次並編輯完成;捲動截圖一次;錄影一次;卡片有未處理項目時結束 App | 行為與 F-022 之前相同;結束詢問照常 | 既有測試 | [ ] |
| #F23-1 | FR-77 | 選單點擊「檢查更新…」在有/無發佈、有新版、離線狀態下測試;中英文介面切換確認文字無截斷 | 未點擊前不建立任何網路連線;「已是最新」顯示目前版號;「有新版」可開啟 GitHub Releases 頁;失敗顯示原因與「開啟 GitHub Releases」鈕 | UpdateCheckerTests, LocalizationTests | [ ] |
| #F23-2 | F-023 打包 | 執行 `scripts/package-dmg.sh` 後檢查 `lipo -archs build/S-Shot.app/Contents/MacOS/S-Shot`、`plutil -p build/S-Shot.app/Contents/Info.plist` 與 `build/SHA256SUMS.txt` | 同時包含 `x86_64` 與 `arm64`(minos 15.0);Bundle ID 為 `com.sshot.app`;SHA-256 與 DMG 一致 | — | [ ] |
| #F23-3 | F-023 首次啟動 | 從 DMG 拖入 `/Applications`,在已標記 quarantine 的情況下依系統設定「仍要打開」或 `xattr` 首次啟動並授予螢幕錄製權限;再以同憑證新版覆蓋更新 | 首次允許後可正常開啟與截圖;覆蓋新版後不需重新授予螢幕錄製權限 | — | [ ] |
| #F23-4 | F-023 CI dry-run | 於 GitHub Actions 手動觸發 Release workflow (`dry_run: true`) | `swift test` 通過並產出 Universal DMG,不建立 Release 亦不更動 Tap | — | [ ] |
| #F23-5 | F-023 正式發佈 | 依 `docs/RELEASING.md` 設定 Secrets 與 `hahaicanfly/homebrew-sshot` 後推送 `v1.0.0` tag | 自動建立 GitHub Release(附 DMG 與 `SHA256SUMS.txt`)並更新 `sshot.rb` | — | [ ] |
| #F23-6 | F-023 Homebrew | 執行 `brew tap hahaicanfly/sshot && brew install --cask sshot` 安裝並啟動;執行 `brew uninstall --cask sshot` | 正常安裝至 `/Applications/S-Shot.app` 並顯示自簽首次啟動提示 | — | [ ] |

已知限制:錄影不錄聲音、不支援視窗錄影與跨螢幕錄影、不能在影片上標註;剪輯僅限起訖點;視窗截圖與捲動截圖預設無快捷鍵;捲動截圖只支援手動往下捲、單一螢幕(第 2、3 階段見 Spec §5);開啟圖片只取第一格、不支援 PDF / SVG、每側 30,000 px 與 1.6 億像素上限(Spec FR-75);公開發佈初期採固定自簽憑證(無 Apple 公證),僅支援手動檢查更新與 Homebrew 升級。
