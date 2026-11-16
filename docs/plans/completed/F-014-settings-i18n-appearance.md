# ExecPlan: F-014 — 設定視窗固定大小、中英文切換、深淺色切換、可關閉系統快捷鍵衝突提示

| Field | Value |
|------|-----|
| Status | done |
| Owner Agent | tech-lead |
| Branch | feat/settings-i18n-appearance(從 master 430c9b3 切出,verify-branch-base PASS) |
| Created | 2026-10-29 |
| Last Updated | 2026-11-16 |
| Linked PR | 待定 |

## 1. Goal
設定視窗改成固定大小、標題正確;新增整個 App 的中/英文切換、深淺色外觀切換,以及關閉「可能與 macOS 系統截圖快捷鍵衝突」提示的開關。

可量測成果:
- 設定視窗標題為「設定」(英文為「Settings」),切換分頁時視窗大小不變,大小足以容納中、英文兩種語言下最高、最寬的分頁。
- 「一般」分頁新增「外觀:跟隨系統 / 淺色 / 深色」,選了立即套用到整個 App(設定、小卡、標註編輯器、錄影編輯視窗、HUD)。
- 「一般」分頁新增「語言:跟隨系統 / 繁體中文 / English」,選了之後顯示「重新啟動 S-Shot 後生效」與「立即重新啟動」按鈕;重新啟動後整個 App 的介面文字(選單、小卡、編輯器、錄影控制列、HUD、錯誤訊息、設定)都換成該語言。
- 「快捷鍵」分頁新增勾選框「顯示 macOS 系統快捷鍵衝突提示」(預設勾選);取消後截圖與錄影快捷鍵列都不再顯示這類提示。S-Shot 自己的快捷鍵彼此重複的提示照常顯示。
- 原始碼的 Swift 字串常值不再含中文(全部移到語系檔);中、英文語系檔的 key 完全一致,格式參數一致。
- 既有測試不改期望值且全綠;§5 acceptance 全 PASS;MANUAL-CHECKLIST 新增項目經使用者實機確認;fresh-context code-reviewer 無 Blocker。

Non-Goals / Out of Scope:
- 中、英文以外的語言(簡體中文系統會顯示英文,DEC-3)
- 切換語言後不重新啟動就即時更新(使用者選「重新啟動後生效」)
- 每個快捷鍵各自關閉提示(使用者選「一個總開關」)
- 系統提供的文字(macOS 權限對話框、系統錯誤的 localizedDescription)
- 改變截圖、錄影的任何行為

Clarify-first: 2026-10-29 使用者以截圖指出設定視窗大小不固定、標題為 Untitled,並要求三項功能;以 AskUserQuestion 回答:語系套用到「整個 App」、「重新啟動後生效」、衝突提示用「一個總開關」。
Scope Baseline v1: target user=S-Shot 使用者(含不使用中文的使用者)/ success metric=見 §1 可量測成果 / trigger condition=設定視窗「一般」「快捷鍵」分頁 / confirmation source=使用者 2026-10-29 原話「目前的設定視窗大小不固定, 標題也寫 Untitled, 請調整固定大小, 並加入下列功能 - 語系切換(中/英文) - Dark/Light Mode 切換 - 讓用戶可以關閉"與MAC快捷鍵衝突"的提示」,以及上述三項 AskUserQuestion 選擇。
Scope Baseline v2 (2026-10-29): F-013 未完成的文件步驟(SPEC v1.5、TECHNICAL-REFERENCE、README,F-013 計畫結案)併入本計畫步驟 8 / delta 4-field:target user 不變(另含閱讀文件的開發者)/ success metric=SPEC 含錄影 FR 與最低版本 macOS 15、技術文件含錄影模組與語系架構、README 與現況一致、F-013 計畫步驟 16 打勾 / non-goals=不改程式行為;`CLAUDE.md`(Red tier)只提出修改建議 / trigger=步驟 6 審查通過後 / confirmation source=使用者原話「錄影文件一起做」。

## 2. Context
- 現況:`SettingsTabsController.fitWindow()`(`SettingsWindow.swift:270`)在每次切換分頁時依該分頁的 fittingSize 改變視窗大小;標題 Untitled 是 `NSTabViewController` 把子 view controller 的(空)標題傳給視窗(`canPropagateSelectedChildViewControllerTitle`,SDK 的 NSTabViewController 標頭第 51 行已確認)。
- 介面中文字串分布(含少數非介面用途,實作時逐一判斷):SShotApp 約 124、SShotCore 約 55、SShotRecord 約 19、SShotRecordCore 約 15。
  - §5 `no-cjk-literals` 檢查在目前程式碼上找到 178 處中文字串常值(檢查本身可正確失敗)。
- 既有的局部雙語:標註工具列(`ToolbarItems.swift`)已有 zh/en 成對文字,由 `ToolbarLanguage.current` 依 `Locale.preferredLanguages` 的第一個語言是否為 zh 開頭決定。簡體中文系統會因此顯示中文工具列,與 DEC-3 其他介面顯示英文不一致。
- 技術探測(2026-10-29,scratchpad 小專案實測,不是推測):
  - SwiftPM target 加 `resources: [.process("Resources")]` 與 `en.lproj` / `zh-Hant.lproj` 的 `Localizable.strings`,程式用 `String(localized:bundle: .module)` 取字,可正常編譯;資源包為 `<Package>_<Target>.bundle`。
  - 打包成 .app 時,資源包要放在 `Contents/Resources/`(`Bundle.module` 會找 `Bundle.main.resourceURL`),且 Info.plist 要有 `CFBundleLocalizations`(en、zh-Hant)才會依語言選字;沒有時一律回到英文。
  - `CFBundleDevelopmentRegion=en` 時:系統語言 zh-TW / zh-HK → 繁中;ja、zh-Hans、en-GB → 英文。
  - 在 App 自己的 defaults 寫 `AppleLanguages`(例如 `["en"]`)可讓該 App 改用指定語言,刪除這個 key 即恢復跟隨系統;下次啟動生效。
  - `swift test` 的測試程序依系統語言取字(本機為 zh-Hant-TW),所以既有中文期望值不變。

### Phase 1 線框(核准本計畫即視為線框 OK)
```
┌──────────────────── 設定 ────────────────────┐   固定大小,切換分頁不跳動
│        [一般]  [截圖]  [錄影]  [快捷鍵]         │
│ 完成後  [ 複製並儲存 | 只複製 | 只儲存 ]         │
│         □ 截圖後跳過標註,直接輸出               │
│         □ 開機時自動啟動                        │
│ 外觀    [ 跟隨系統 | 淺色 | 深色 ]   ← 立即套用  │
│ 語言    [ 跟隨系統       ▾ ]                    │
│         重新啟動 S-Shot 後生效 [立即重新啟動]    │  ← 只在選擇與目前語言不同時出現
└──────────────────────────────────────────────┘

快捷鍵分頁底部:
│ ☑ 顯示 macOS 系統快捷鍵衝突提示     [恢復預設快捷鍵] │
```

## 3. Constraints
- INV-GIT-001/002:commit 前 `git branch --show-current`,不得在 master 上 commit;INV-GIT-005:分支已用 verify-branch-base.py 確認 PASS。
- 模組隔離維持 F-013 的規則(§5 isolation 檢查);各 target 的語系檔放在自己的 `Resources/`,不跨模組取字。
- TDD:新增的純邏輯(語言/外觀選項對應、設定解碼、提示開關)先寫失敗測試。
- 既有測試不改期望值,`swift build` 無警告,`swift test` 全綠(基準 250 + 68 + 14)。
- 語系檔 key 用語意名稱(例如 `settings.tab.general`),中、英文兩份都完整;格式參數(`%lld`、`%@`)兩邊一致。
- 「立即重新啟動」走一般的結束流程:有未存小卡時照常詢問,使用者取消結束就不重新啟動。

## 4. Step-by-step Plan
1. [x] 使用者核准本 ExecPlan(含線框與 §7 提議項)→ baseline 250 + 68 + 14;feature-list 新增 F-014
2. [x] 基礎建設:`Package.swift` 設 `defaultLocalization: "en"`,四個 target 加 en 與 zh-Hant 兩份 Localizable.strings(位於各 target 的 Resources 下);`build-app.sh` 複製資源包、Info.plist 加 `CFBundleDevelopmentRegion` / `CFBundleLocalizations`;語系檔一致性測試(key 與格式參數)→ build/test 綠 → commit
3. [x] TDD SShotCore:`AppLanguage`(跟隨系統/繁中/English ↔ `AppleLanguages` 值)、`AppAppearance`(跟隨系統/淺色/深色)、`Settings` 新增 `appearance` 與 `showsSystemShortcutWarnings`(舊資料缺欄位時取預設值)、`HotkeyConflicts` 依開關決定是否回傳系統衝突提示;`RecordingHotkeyConflicts` 同步 → commit
4. [x] 設定視窗:固定大小(取所有分頁最大尺寸)、標題「設定」、不再依分頁改變大小;「一般」加外觀與語言;「快捷鍵」加提示開關;外觀於啟動與變更時套用到 `NSApp.appearance`;「立即重新啟動」→ commit
5. [x] 字串搬移(分批,每批 build/test 綠後 commit):SShotCore → SShotRecordCore → SShotRecord → SShotApp;補齊英文翻譯;標註工具列保留既有 zh/en 成對文字與測試,只把 `ToolbarLanguage.current` 改成跟其他介面同一個語言判斷(DEC-7)
6. [x] build/test/打包;§5 機械檢查(無中文字串常值);MANUAL-CHECKLIST 新增項目;fresh-context code-reviewer 審查(含英文介面的截斷與格式參數)
7. [x] 使用者實機確認(中文、英文、深淺色、提示開關)
8. [x] SPEC v1.5(含 F-013 錄影與本計畫)、TECHNICAL-REFERENCE、README 同步;F-013 計畫步驟 16 打勾並結案;合併方式由使用者決定

## 5. Verification Strategy
```acceptance
build: swift build
test: swift test
lint: python3 scripts/execplan-lint.py docs/plans/active/F-014-settings-i18n-appearance.md
isolation: sh -c 'test -d Sources/SShotRecordCore && ! grep -rlE "import (SShotRecord|SShotRecordCore)" Sources/SShotCore && ! grep -rlE "import (AppKit|AVFoundation|ScreenCaptureKit)" Sources/SShotRecordCore'
no-cjk-literals: sh -c '! grep -rn --include="*.swift" "\"[^\"]*[一-龥]" Sources | grep -v "^[^:]*:[0-9]*:[[:space:]]*//" | grep -v "^Sources/SShotCore/ToolbarItems.swift:" | grep .'
```
- `no-cjk-literals` 不檢查 `ToolbarItems.swift`:標註工具列保留既有 zh/en 成對文字(DEC-7)。
- 語系檔一致性由單元測試檢查(每個 target 的 en / zh-Hant key 集合相同、格式參數相同)。
- Manual:設定視窗切換四個分頁大小不變、標題正確;外觀三種選項即時套用到設定、小卡、標註編輯器、錄影編輯視窗;語言切成 English 並重新啟動後抽查選單、小卡、標註工具列、錄影控制列、錯誤 HUD、設定四個分頁文字不被截斷;切回跟隨系統恢復中文;有未存小卡時按「立即重新啟動」會先詢問;取消提示開關後兩種系統衝突提示都消失、重複提示仍在。
- 回歸抽測:截圖三種模式、標註存檔、錄影與轉 GIF 各一次。

## 6. Progress Log
- 2026-10-29: 建立計畫;分支從 master 430c9b3 切出,verify-branch-base PASS;完成 SwiftPM 語系探測(結果見 §2)。
- 2026-10-29: 使用者回覆「核准」(含 DEC-3~7 提議);baseline 250 + 68 + 14 全綠。實測:App 內 `Bundle.module.preferredLocalizations` 與實際取字語言一致(en / zh-Hant;zh-Hans、ja → en),DEC-7 以它判斷工具列語言。
- 2026-10-29: 步驟 2 完成(318eb96):四個 target 的語系檔、`L10n.tr`、打包複製資源包與 Info.plist 語系宣告;LocalizationTests 以突變檢查確認會失敗(多一個 key、格式參數不同)。
- 2026-10-29: 步驟 3 完成(de95b39):`AppLanguage`、`AppAppearance`、`showsSystemShortcutWarnings`、`HotkeyConflicts.warning`;突變檢查(拿掉開關判斷)兩個測試會失敗。測試 259 + 69 + 14。
- 2026-10-29: 步驟 4 完成(7c57297):scratch 探測確認「先以預設 sizingOptions 量 fittingSize、再設 `sizingOptions = []` 與相同 preferredContentSize」可讓分頁切換不改變視窗大小,`canPropagateSelectedChildViewControllerTitle = false` 後標題維持。快捷鍵分頁以「每列都有提示」的版本量高度,避免提示出現時被裁切。設定視窗字串已移到語系檔。視覺檢查留給實機測試(使用者的 S-Shot 正在執行,不以 UI 腳本操作)。
- 2026-10-29: 步驟 5 完成(a17b635、e64e7e0、aafb23f、b014244,委派 sonnet 子 agent):單複數用成對 `.one` / `.other` key 在程式中選擇,英文單複數由 LocalizedCountTests 明確查 en 表驗證;`L10n` 拿掉 `locale: .current`(否則 `%ld` 加千分位,破壞既有標題測試)。主對話複驗:acceptance 5/5 PASS,測試 265 + 72 + 14,Tests 只刪 LocalizationTests 內 3 行。待查:英文在錄影控制列(固定 236 pt)等處可能被截斷。
- 2026-10-29 [SCOPE-CHANGE: v1→v2]: 使用者要求 F-013 文件一起做,併入步驟 8。
- 2026-10-29: 步驟 6:fresh-context code-reviewer(sonnet)0 Blocker、4 Warning:W1 錄影控制列 236 pt 放不下英文暫停狀態、W2「Screen Recording」超出 110 pt 標題欄、W3「Discard 12 cards?」超出批次按鈕、W4「立即重新啟動」固定等 1 秒,結束確認回答較慢時不會重新開啟。b36ea52 修正:控制列依目前語言最長狀態計算寬度、標題欄 130 pt、確認文字改「Discard %ld?」、重啟 helper 等舊 pid 結束才開啟且取消結束時終止 helper(shell 模擬驗證:等待中不觸發、結束後觸發、被終止則不觸發);「一般」分頁也以所有提示列都顯示的版本量高度。修正已送 fresh-context 複驗。
- 2026-10-29: 步驟 8:文件同步 be4539d(SPEC v1.5 FR-41~53、TECHNICAL-REFERENCE 中英、README 中英 S-Shot 段、MANUAL-CHECKLIST #131–139、F-013 步驟 16 打勾;F-013 因手測 #103–130 未紀錄仍為 in_progress)。fresh-context 讀回驗證找到 1 處過時描述(控制列固定 236 pt),8a9d632 修正。打包時 codesign 因螢幕鎖定等待鑰匙圈授權。
- 2026-11-16: 使用者回報手動測試全部通過(原話「目前都ＯＫ」,範圍選「包含 F-015～F-021」);分支早已合併進 master;結案搬到 `docs/plans/completed/`(F-022 步驟 1)。

## 7. Decision Log
- DEC-1 (2026-10-29): 語系套用到整個 App,重新啟動後生效;做法為在 App 的 defaults 寫入 `AppleLanguages`,選「跟隨系統」時刪除該 key(使用者決定範圍與時機;做法依 §2 探測)。
- DEC-2 (2026-10-29): 系統快捷鍵衝突提示用一個總開關,預設開啟;S-Shot 自己的快捷鍵互相重複的提示不受影響(使用者決定)。
- DEC-3 (提議): 開發語言(`CFBundleDevelopmentRegion`)設為英文,所以非中文系統(含簡體中文)顯示英文,繁中系統顯示中文。
- DEC-4 (提議): 外觀設定立即套用到整個 App(`NSApp.appearance`),預設「跟隨系統」;存在截圖 `Settings` 旁的 App 層設定(與語言、提示開關同處),不放進錄影設定。
- DEC-5 (提議): 外觀與語言放在「一般」分頁;提示開關放在「快捷鍵」分頁,與提示本身在同一頁。「恢復預設快捷鍵」不影響提示開關。
- DEC-6 (提議): 設定視窗固定大小 = 開啟時所有分頁的最大 fittingSize;語言只在重新啟動後改變,所以開啟期間大小不需重算。
- DEC-7 (提議): 標註工具列沿用既有的 zh/en 成對文字,不搬進語系檔;語言改成依 App 實際採用的語系判斷(與其他介面一致),依據為 SShotCore 資源包的 `preferredLocalizations`(2026-10-29 實測與取字語言一致)。

## 8. Open Questions
- 無(三個問題已於 2026-10-29 由使用者回答,見 DEC-1、DEC-2)。

## 9. Handoff Manifest
- Next agent: tech-lead
- Required reading before resuming: `CLAUDE.md`、本檔、`docs/plans/active/F-013-screen-recording.md`(設定視窗與快捷鍵的現況)、`agent_docs/TECHNICAL-REFERENCE.md`
- Current state marker: [HANDOFF: tech-lead](實作中)
