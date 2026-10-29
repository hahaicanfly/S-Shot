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

| 103 | F-013 | 按 ⌥⇧5,在即時畫面(非凍結)拖一個區域放開 | 開始錄影:區域外圍出現紅色虛線框;選單列圖示變紅色停止圖示;選單第一項變「停止錄影」、「錄製全螢幕」隱藏 | RecordingSessionTests | [ ] |
| 104 | F-013 | 錄影中移動視窗、捲動頁面約 5 秒,再按 ⌥⇧5 | 錄影停止:紅框消失、圖示恢復;側邊出現影片小卡,縮圖為第一格,右下角「▶ 00:05」左右;剪貼簿內容沒有改變(DEC-13) | RecordingCardsTests, ClipMedia | [ ] |
| 105 | F-013 | 選單「錄製全螢幕」錄幾秒,用選單「停止錄影」結束 | 錄的是滑鼠所在螢幕整個畫面,沒有紅框;產生影片小卡 | RecordingRegion (fullDisplay) | [ ] |
| 106 | F-013 | 錄影中讓已有的截圖小卡、HUD 留在畫面上;停止後按 Edit 播放 | 影片裡看不到紅框、小卡、HUD(S-Shot 自己的視窗都不入鏡,DEC-7);看得到滑鼠游標 | ScreenRecorder (filter) | [ ] |
| 107 | F-013 | 有兩個螢幕時,拖一個跨兩個螢幕的區域錄影 | 只錄選區中心所在那個螢幕的部分;紅框只框住實際錄的範圍 | RecordingRegionTests (cross-display) | [ ] |
| 108 | F-013 | 按 ⌥⇧5 出現選取畫面後按 Esc;再按一次 ⌥⇧5 出現選取畫面時又按 ⌥⇧5 | Esc 取消,沒有開始錄影;選取中再按 ⌥⇧5 沒有反應(仍在選取,DEC-14) | RecordingSessionTests | [ ] |
| 109 | F-013 | 影片小卡按 Edit | 開啟錄影編輯視窗,可播放;下方有「GIF fps 10 / 20 / 50」分段按鈕(預設 10)、「存成 GIF」「存成 MP4」;小卡顯示「✎ 編輯中」,Save 與 ✕ 停用 | RecordingEditorWindow | [ ] |
| 110 | F-013 | 在編輯視窗分別選 10、20、50 各按一次「存成 GIF」 | 轉檔時出現進度條與「取消」、按鈕停用;完成後 HUD「已儲存」與檔名,可在 Finder 顯示;三個 GIF 用瀏覽器開啟都會循環播放、速度與原影片一致、尺寸為 1x;小卡仍在(DEC-9) | GIFExporterTests | [ ] |
| 111 | F-013 | 錄一段 30 秒以上的影片,選 50 fps 存成 GIF,轉檔中按「取消」;再試一次轉檔中直接關閉編輯視窗 | 取消/關閉後進度條消失,存檔資料夾沒有留下 GIF 半成品;App 沒有卡住 | GIFExporterTests (cancel) | [ ] |
| 112 | F-013 | 在編輯視窗按「存成 MP4」,關閉視窗後再按小卡 Save | 兩次都在存檔資料夾產生「S-Shot 日期 時間.mp4」(同秒時加 (2));存檔可用 QuickTime 播放;按 Save 後小卡消失 | RecordingNamingTests | [ ] |
| 113 | F-013 | 截 2 張圖、錄 1 段影片,展開堆疊 | 卡片依時間由新到舊混合排列;影片卡資訊列為「HH:mm:ss · 00:05 · 寬 × 高」;「全部儲存 (3)」存下 2 張 PNG/JPG 與 1 個 MP4,HUD「已儲存 2 張截圖、1 段錄影」 | RecordingCardsTests (summary) | [ ] |
| 114 | F-013 | 截 1 張圖、錄 1 段影片後選「結束 S-Shot」;另外錄影進行中選「結束 S-Shot」 | 第一種出現「還有 1 張截圖、1 段錄影尚未處理」,「全部儲存後結束」兩者都存檔;錄影中則提示先停止錄影,App 不結束 | RecordingCardsTests (quit) | [ ] |
| 115 | F-013 | 設定頁把某個截圖快捷鍵設成 ⌥⇧5 | 該欄顯示「⌥⇧5 已用於螢幕錄影」 | — | [ ] |
| 116 | F-013 | 截圖回歸抽測:重做 #90、#93、#96、#98 | 結果與當初相同(錄影功能沒有影響截圖) | 既有 250 項測試 | [ ] |

已知限制:錄影不錄聲音、不支援視窗錄影與跨螢幕錄影、無剪輯;錄影快捷鍵固定 ⌥⇧5;視窗截圖預設無快捷鍵。
