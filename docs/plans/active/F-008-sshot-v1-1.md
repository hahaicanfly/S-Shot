# ExecPlan: F-008 — S-Shot v1.1:體驗修正、標註強化與擷取擴充(18 項)

| Field | Value |
|------|-----|
| Status | review |
| Owner Agent | tech-lead |
| Branch | feat/sshot-mvp(使用者 2026-10-06 選「單一計畫,分批但不開 PR」;無 remote,INV-GIT-005 禁疊分支) |
| Created | 2026-10-06 |
| Last Updated | 2026-10-06 |
| Linked PR | 待開(F-006/F-007/F-008 同一 PR;origin 為 Harness 範本 repo,PR 目的地待使用者決定) |

## 1. Goal
完成產品優化清單第 1–18 項,並以「邏輯下沉 SShotCore、App 層只當轉接器」為核心原則邊開發邊重構(清單第 23 項)。可量測成果:§5 acceptance 全 PASS;核心覆蓋率 ≥ 80%;覆蓋層選取、視窗命中、快捷鍵註冊/暫停、延時倒數、輸出重試、最近截圖等邏輯皆有單元測試;MANUAL-CHECKLIST 中可改由單元測試覆蓋的項目標註為「自動」,剩餘手動項目只驗證系統整合本身。

Non-Goals / Out of Scope:
- 螢幕錄影 / GIF(⌥⇧5 僅保留給未來 Phase,本計畫不實作錄影)
- 雲端分享、捲動截圖
- 自動更新(清單第 21 項,涉及 NFR-3 不連網原則,未獲決定)
- 正式簽章 / 公證 / .dmg / App 圖示(清單第 19、20 項)
- 獨立的「截圖即 OCR」模式(使用者選定只在標註視窗內提供)

Clarify-first: 4 個關鍵分歧點以 AskUserQuestion 詢問並確認 2026-10-06(視窗快捷鍵、OCR 形式、遮蔽效果、交付方式)
Scope Baseline: target user=S-Shot 使用者 / success metric=§5 acceptance 全 PASS + 每批 fresh-context code-reviewer 無 Blocker/Warning + 核心覆蓋率 ≥ 80% / trigger condition=使用者 2026-10-06 指示 / confirmation source=使用者 2026-10-06「新預設快捷鍵 ⌥⇧3/4/5 對照 3: 全螢幕截圖 4: 滑鼠圈選截圖範圍 5: 留給 螢幕錄影使用 (Phase N)。下一輪把 1-18 都做完, 並且在實作時直接已 23項…納入開發核心原則; 一邊開發一邊重構」;AskUserQuestion 回覆:視窗截圖不設預設快捷鍵、OCR 為標註視窗內按鈕、馬賽克與模糊都要、單一計畫分批不開 PR

## 2. Context
`agent_docs/TECHNICAL-REFERENCE.md`(SShotCore / SShotApp 分層)。前置:F-006、F-007(皆 review)。審查紀錄:`docs/reviews/F-006-code-review.md`、`docs/reviews/F-007-code-review.md`。
受影響:SShotCore 全部模組(新增 Selection、Hotkeys、Output、Recents、Timer、OCR、Effects 等)、SShotApp 全部、`docs/specs/SPEC-sshot.md`、`docs/specs/MANUAL-CHECKLIST.md`。

## 3. Constraints
- INV-GIT-001/002/005:只在 feat/sshot-mvp 作業,不 commit master、不 push、不開疊加分支。
- TDD:新邏輯先寫失敗測試;重構前先補特性化測試鎖住現有行為。
- 核心原則(清單 23):凡能不依賴 AppKit/ScreenCaptureKit/Carbon 表達的邏輯一律放 SShotCore,App 層以協定 + Fake 注入;每個新 App 層型別須說明為何不能下沉。
- 維持 Swift 6 language mode 零錯誤零警告。
- NFR-3 不連網:OCR 使用 Vision 本機辨識;不新增第三方依賴。
- 每批結束:`swift build && swift test`、acceptance-run、fresh-context code-reviewer;有 Warning 以上先修再進下一批。

## 4. Step-by-step Plan

### 批次 0 — 規格
1. [x] Spec 更新:新預設快捷鍵、⌥⇧5 保留、移除已納入的 Non-Goals、新增 FR(對應清單 1–18)

### 批次 1 — 體驗修正 + 重構地基(清單 1–4、23)
2. [x] [23] `HotkeyRegistry`(Core):模式↔ID 對應、差異註冊、失敗回報、suspend/resume,透過 `HotkeyBackend` 協定;Carbon 僅剩轉接器
3. [x] [1] 預設快捷鍵:全螢幕 ⌥⇧3、區域 ⌥⇧4、視窗無預設(設定頁可清除/指定);⌥⇧5 指定時提示「保留給螢幕錄影」;Settings 支援未指定快捷鍵
4. [x] [2] 授權後免重開:`PermissionWatcher`(Core,可注入時鐘與探測函式)輪詢;仍無效時提供「重新啟動 S-Shot」一鍵重開
5. [x] [3] `OutputSession`(Core):記住本次已完成的步驟,重試只補做失敗的步驟,不再產生 (2) 檔
6. [x] [4] 完成後 HUD 提示「已儲存・在 Finder 中顯示」(App 內浮動提示,不需通知權限)
7. [x] 批次 1 審查

### 批次 2 — 標註強化(清單 5、8、9、13、14、17、18)
8. [x] [23] 標註模型擴充為可攜帶工具專屬資料(文字內容、編號、效果種類),維持撤銷/重做通用
9. [x] [18] 橢圓、螢光筆(半透明寬筆)、編號標記(自動遞增)
10. [x] [13] 文字標註:點擊放置、輸入、字級 S/M/L、沿用目前顏色;Core 以 CoreText 渲染
11. [x] [14] 遮蔽工具:拖曳矩形,馬賽克/模糊切換;Core 以 CoreImage 對底圖區域處理
12. [x] [8] 工具快捷鍵(P/A/R/E/H/T/M/N,1/2/3 切線寬);對應表放 Core
13. [x] [9] 常用色票 + 記住上次的工具、顏色、線寬(存入 Settings)
14. [x] [5] 標註視窗縮放/平移(捏合、⌘+ / ⌘- / ⌘0),座標換算放 Core
15. [x] [17] OCR:標註視窗「擷取文字」按鈕,辨識整張或框選區域(繁中 + 英文),文字複製到剪貼簿並 HUD 提示;`TextRecognizer` 協定 + Vision 實作
16. [x] 批次 2 審查

### 批次 3 — 擷取與輸出(清單 6、7、10、11、12、15、16)
17. [x] [23] `SelectionStateMachine`(Core):拖曳/Esc/最小尺寸/視窗命中測試,覆蓋層只轉送事件與繪製
18. [x] [7] 跨螢幕區域選取:每個螢幕一個覆蓋層,全域座標選取;Core 計算各螢幕裁切與合成位置(混合縮放以最高 scale 輸出)
19. [x] [6] 選取時顯示尺寸(像素)與游標放大鏡;區域模式改為「先凍結畫面再選取」(見 DEC-1)
20. [x] [10] 完成後動作設定:複製+存檔 / 只複製 / 只存檔;可選跳過標註直接輸出
21. [x] [11] 選單列「最近截圖」(5 筆,點擊在 Finder 顯示,檔案已刪除時自動移除);`RecentCaptures` 放 Core
22. [x] [12] 視窗截圖陰影選項(預設不含)
23. [x] [16] 延時截圖 3 / 5 / 10 秒(選單觸發;區域模式先選範圍再倒數);`CountdownTimer` 放 Core,選單列圖示顯示倒數
24. [x] [15] 開機自動啟動(SMAppService,設定頁開關)
25. [x] 批次 3 審查、MANUAL-CHECKLIST 重整(標註哪些已改為自動測試)、文件同步

## 5. Verification Strategy
```acceptance
build: swift build
test: swift test
negative: swift build --product NoSuchProductXYZ expect-fail
```
- Coverage: `swift test --enable-code-coverage`,SShotCore ≥ 80%。
- Manual: MANUAL-CHECKLIST 新增項目(各批次結束時補列),重點為系統整合:快捷鍵實際觸發、授權流程、跨螢幕覆蓋層、HUD、OCR 實際辨識、開機啟動、陰影。

## 6. Progress Log
- [2026-10-06 09:30] tech-lead 建立 F-008,等待使用者核准
- [2026-10-06 09:40] human 核准(「同意按照計劃執行」);批次 0 完成:Spec v1.1(FR-16~28)
- [2026-10-06 10:40] tech-lead 批次 1 步驟 2-6 完成:HotkeyRegistry/PermissionWatcher/OutputSession 下沉 Core,62 tests 綠燈,手動清單新增 #22-#26;待批次 1 審查
- [2026-10-06 11:00] code-reviewer 批次 1 Pass(0/0/5,docs/reviews/F-008-batch1-code-review.md,Core 覆蓋率 94.59%);採納建議 2/3/5;65 tests 綠燈
- [2026-10-06 13:30] tech-lead 批次 2 步驟 8-15 完成:DrawingSession/AnnotatorKeymap/Zoom/Redaction/OCR 於 Core,98 tests 綠燈;手動清單新增 #27-#33;待批次 2 審查
- [2026-10-06 14:30] code-reviewer 批次 2 Conditional Pass(0/3/8,Core 覆蓋率 95.60%);3 項 Warning 修正並經 fresh-context 驗證 PASS;101 tests 綠燈
- [2026-10-06 16:30] tech-lead 批次 3 步驟 17-24 完成:SelectionStateMachine/RegionComposer/Countdown/OutputAction/RecentCaptures 於 Core,124 tests 綠燈,Core 行覆蓋率 96.05%;MANUAL-CHECKLIST 重整(標示已自動化邏輯)並新增 #34-#41;TECHNICAL-REFERENCE 同步;待批次 3 審查
- [2026-10-06 17:30] code-reviewer 批次 3 Conditional Pass(0/2/6,docs/reviews/F-008-batch3-code-review.md);2 項 Warning 修正並經 fresh-context 驗證 PASS(含覆蓋層物件生命週期分析);126 tests 綠燈,Core 行覆蓋率 96%;狀態改 review,待人工 MANUAL-CHECKLIST 與開 PR
- [2026-10-06 17:45] tech-lead /last-word 收尾:教訓歸檔 ERRORS.md(4 條),SESSION-HANDOFF.md 已更新

## 7. Decision Log
- DEC-1: 區域模式改為「先凍結畫面再選取」:放大鏡需要畫面影像、跨螢幕合成需要所有螢幕影像,且可省去覆蓋層消失前的 150ms 等待;代價是選取期間畫面不再即時更新(下拉選單類畫面反而更容易截到)。
- DEC-2: 完成提示用 App 內 HUD,不用系統通知(免通知權限,ad-hoc 簽章下也穩定)。
- DEC-3: 視窗截圖預設不綁快捷鍵(使用者 2026-10-06 決定);⌥⇧5 保留給未來的螢幕錄影,指定時提示。
- DEC-5: 標註手勢(拖曳→標註、編號、文字放置、OCR 框選)與按鍵對應放 Core(DrawingSession / AnnotatorKeymap),畫布與視窗只轉送事件;OCR 辨識底圖(不含標註)。
- DEC-6: CaptureEngine 拆為 select / capture,延時流程(先選再倒數再擷取新畫面)由 CaptureCoordinator 決定;倒數結束送 tick(0) 讓 UI 在擷取前恢復圖示。
- DEC-7: 開機自啟狀態以 SMAppService 為準,不寫入 Settings(避免兩份真相)。
- DEC-8: Settings 新增欄位一律在自訂 `init(from:)` 以 `decodeIfPresent` 解碼並附舊版 JSON 測試;因 SettingsStore 解碼失敗會整份回退預設,非選填新欄位會靜默清掉使用者全部設定。
- DEC-4: 已儲存在 UserDefaults 的舊快捷鍵設定不強制覆寫(尊重使用者自訂);僅未儲存過的安裝套用新預設。設定頁提供「恢復預設」。

## 8. Open Questions
- Q1: 授權後是否能不重開即生效,依 macOS 版本行為而定 [UNCONFIRMED: macOS 27 上 ScreenCaptureKit 授權後是否需重開 App];以「偵測 + 一鍵重開」兜底。
- Q2: SMAppService 對 ad-hoc 簽章、放在 build/ 的 App 是否可註冊 [UNCONFIRMED](2026-10-07 起改用本機自簽憑證簽章,需以新簽章重驗 MANUAL #40);不可行時設定頁顯示原因,並列入第 19 項正式簽章後再驗。

## 9. Handoff Manifest
- Next agent: human(MANUAL-CHECKLIST #1-#41 → 設定 git remote → F-006/F-007/F-008 合併 PR → merge 後三份計畫歸檔)
- Required reading before resuming: 本檔, docs/specs/SPEC-sshot.md, docs/reviews/F-007-code-review.md
- Current state marker: [HANDOFF: human-pr-review]
