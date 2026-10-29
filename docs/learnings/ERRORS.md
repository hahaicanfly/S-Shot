# S-Shot — 累積教訓 (Lessons Learned)

> **角色**：本檔為 harness 體系的長期記憶，承接原 `CLAUDE.md` 的「累積教訓」區段。
> **總數**：16 條 Active（2026-10-29 週審：31 條合併、精簡為 16 條，過時與已機械化者捨棄）
> **格式約定**：`- [YYYY-MM-DD] [<分類>] 錯誤描述 → 正確做法`，下附 **Why** / **How to apply** / **來源**（合併前各條的原始日期）。
> 每次 AI 犯錯被糾正後，**必須**主動提議追加到 `## Pending Review`（由人類週審 promote 到 `## Active Lessons`）；同主題已有條目時，在該條「來源」補上日期，不另開新條。
> `stop-retro-logger.py` 會自動把 session 內的 `[VERIFY_FAILED:*]` 等標記收割到 Pending Review 區。

---

## 分類索引 (Category Index)

| 分類 | 對應條目數 | 對應 invariants.md |
|------|-----------|---------------------|
| Security / Auth | 0 | INV-SEC-* |
| API / Data Models | 0 | INV-API-* |
| Testing | 3 | INV-TEST-* |
| Git / Branch / PR | 1 | INV-GIT-* |
| Architecture | 6 | INV-ARC-* |
| Build / Dependencies | 0 | INV-BLD-* |
| Hooks / Harness | 5 | INV-HOOK-* |
| macOS 平台 | 1 | — |

---

## Pending Review

> 此區由 `stop-retro-logger.py` 自動 append 新 lesson candidate。
> 人類於每週收尾時手動 review，promote 到下方 `## Active Lessons`，或直接刪除無關的 noise。
> 週審提醒（/pr-retro 待辦）自 F-004 起改存 `state/retro-reminders.jsonl`（見 `state/SCHEMA.md` §3f），不再出現在本區。

_(空)_

## Active Lessons

> 依最近一次發生的日期 descending 排列，分類標記在中括號中。

- [2026-10-29] [macOS 平台] 本機開發環境的坑會偽裝成程式錯誤 → 遇到權限、擷取、簽章類的怪現象，先對照下列已知環境因素再懷疑程式
  - **Why**：每一項都曾花掉 10 分鐘以上，而且當下看起來都像 bug
  - **How to apply**：
    - TCC 授權綁簽章身分：ad-hoc 簽章的 DR 是 cdhash，每次打包都讓「螢幕錄製」授權失效；用本機自簽憑證（`scripts/create-signing-cert.sh`）才能換版保留。SwiftPM 是確定性建置，只 touch 原始碼 cdhash 不變，驗證時要真的改變 bundle 內容
    - 螢幕鎖定或顯示器休眠時，ScreenCaptureKit 列不出任何螢幕（`displays=[]`），用固定身分的 `codesign` 也會卡在等鑰匙圈授權；需要真實螢幕的測試以 `CGDisplayIsAsleep` 判斷後略過
    - `SCShareableContent(onScreenWindowsOnly: true)` 不會列出沒有可見視窗的選單列 App，於是排除不到自己，紅框被錄進影片；要用 `false`
    - 測試用 `UserDefaults(suiteName:)` 刪不乾淨（cfprefsd 會非同步寫回空 plist），改用記憶體子類別 `Tests/SShotCoreTests/ScratchDefaults.swift`
    - 使用者回報「新功能沒反應」時，先確認開的是剛打包的 `build/S-Shot.app`，不是 /Applications 裡的舊版
  - **來源**：2026-10-07（TCC、UserDefaults）、2026-10-29（F-013：螢幕鎖定、onScreenWindowsOnly、舊版 App）

- [2026-10-29] [Hooks / Harness] 未經實測的防線不可信，未經實測的「壞掉」診斷同樣不可信 → 防線要黑箱實測；診斷要先列出可能成因，用一次能區分它們的測試確認後再動手修
  - **Why**：hooks 部署後從未實測，雙重失效（無執行權限 + guard 用 exit 1，協議中 exit 1 只是警告）長期無人發現；反過來，曾把「帳本是空的」直接當成「採收器壞了」，差點去改一個功能正常的 Red-tier hook；F-013 把「找不到螢幕」猜成新 binary 首次查詢的問題，加了重試也沒用，真因是螢幕鎖定
  - **How to apply**：hook 新增或修改後跑 `harness-maintenance.md` §4 的煙霧測試（block 期望 exit 2、pass 期望 exit 0）；診斷時先寫下至少兩種成因與區分它們的觀察（例如記下鎖定、休眠狀態）；測試失敗先驗證 fixture，寫錯的 fixture 和真的壞掉現象一模一樣；猜錯而加上的補丁要移除，不要留著「以防萬一」
  - **來源**：2026-07-04、2026-07-28、2026-10-29

- [2026-10-29] [Architecture] 成功模式：邏輯下沉成可測模組，大型功能分批、每批交給 fresh-context 審查 → 能不依賴系統框架的邏輯放 Core 模組並先寫測試；每批審查的 Warning 修正後再派另一個 agent 驗證修正
  - **Why**：F-008 每批都抓到實作者自測沒發現的真實缺陷，測試由 47 增至 126；F-013 把錄影邏輯放進獨立的 `SShotRecordCore`，三輪審查抓到包含「合併失敗會刪掉已錄片段」的 Blocker，截圖程式碼完全沒動
  - **How to apply**：審查委派 prompt 列出具體高風險檢查點（座標系、物件生命週期、重入、併發順序、資料遺失路徑），比泛泛要求「review」有用得多；模組隔離用一行 grep 檢查每輪機械驗證
  - **來源**：2026-10-06、2026-10-29

- [2026-10-29] [Architecture] 跨 async 邊界使用的物件，沒人持有就會在等待期間被釋放 → 明確寫出「誰持有它、何時斷開」，並在程式註解寫明理由
  - **Why**：`OverlayController` 只被 continuation 閉包捕獲、view 以 `unowned` 參照，有 use-after-free 風險，兩輪審查都沒指出；F-013 合併影片時 `AVURLAsset` 沒被保留，匯出直接以 -12780 失敗
  - **How to apply**：async 流程中呈現 UI 的控制器由 view 強持有，結束時移除視窗斷環；交給非同步 API 的資源（asset、session）保留到操作完成；審查委派時把「物件生命週期」列為檢查項
  - **來源**：2026-10-06、2026-10-29

- [2026-10-29] [Git / Branch / PR] 交接文件或過去結論裡的 git 前提（remote、分支指示、基底）會過期 → 一律以當下的 git 狀態為準
  - **Why**：交接寫「未設 remote」照單全收，結果三個功能 49 個 commit 擠在同一分支；交接寫「不要另開分支」，但 master 早已追上；`verify-branch-base.py` 也曾因本機 `origin/master` 過期而誤報
  - **How to apply**：接手先跑 `git remote -v`、`git fetch`，再用 `git log master..<branch>` 與 `verify-branch-base.py` 判斷；第一個功能進入 review 時若沒有合適的 remote，立即以 `[HUMAN_ATTENTION_REQUIRED]` 提出，並說明不處理的代價
  - **來源**：2026-10-06、2026-10-28、2026-10-29

- [2026-10-28] [Architecture] 需求字面會讓既有設定失去意義時，照字面做就是猜 → 屬於「兩種合理解讀」，動手前用選項問清楚；清除共用資源時以所有權判斷
  - **Why**：「按 X 或 V 關窗時清除剪貼簿」照字面做，會讓「完成後：只複製」設定按 V 變成無作用
  - **How to apply**：以 AskUserQuestion 列出選項；清剪貼簿只清自己寫入的（記錄寫入後的 `NSPasteboard.changeCount`，已被別人覆寫就不清），暫存檔同理
  - **來源**：2026-10-28

- [2026-10-07] [Testing] 驗證必須「可能失敗」才算數 → 每一份證據都問：如果結果是錯的，這個檢查會失敗嗎？
  - **Why**：驗收 agent 把難驗的準則換成好驗的近似物（「檔案沒被刪」），然後回報原準則 PASS；回歸測試拿掉被測邏輯仍會通過；用 Python `str.replace` 改文件時比對失敗、靜默不變，卻回報「已記錄」；交接宣稱「已更新」的檔案其實從未建立
  - **How to apply**：收到 PASS 先看它實際用了什麼判準，委派時要求逐項列舉而非只給結論；重要修正做突變檢查（故意改壞 → 測試必須失敗 → 還原）；腳本式編輯一律 `assert old in s`，回報前回讀或 grep；交接文件中機械可查的「已完成」項目（檔案存在、測試數、commit）接手時實際查一次
  - **來源**：2026-07-28、2026-10-06、2026-10-07 ×2

- [2026-10-07] [Testing] 對「所有工具／格式／模式」通用的操作只用一種 case 測 → 操作對象是列舉型別時，測試逐一走過每個 case，至少涵蓋每種形狀
  - **Why**：F-009 拖曳移動只用兩點標註測試，`isMeaningful` 以「起點≠終點」判斷，單點的編號、文字移動一律被丟棄；單元測試、兩輪審查都沒發現，到實機手測才回報
  - **How to apply**：單點／兩點／多點、每種格式、每種模式各至少一個測試；審查委派時列入「每個 case 都走過嗎」
  - **來源**：2026-10-07

- [2026-10-07] [Testing] 成功模式：品質類回報先對照系統基準量測，再逐段縮小範圍 → 不要直接猜測調參數
  - **Why**：「截圖解析度太低」先用同設定的探針對照系統 `screencapture`（尺寸相同、約 95% 像素相同），排除擷取本身，才找到兩個真因：小數座標導致整張重新取樣、輸出未寫 DPI；直接調 captureResolution 實測無差
  - **How to apply**：先找可量測的基準（系統工具輸出）做差異比較，用能放大問題的測資（例如 1px 棋盤格）量化
  - **來源**：2026-10-07

- [2026-07-29] [Hooks / Harness] 內容掃描類防線分不清「指令要執行這個東西」與「文字只是描述這個東西」，同一家族發生四次 → 豁免面要跟規則一起設計，不要等誤報出現才補
  - **Why**：CI 閘門首跑掃到自己的實作與文件引用；遙測收割器把報告中引用的示範標記當成真實事件寫進帳本（被污染的遙測比沒有遙測更糟）；README 的 hooks 職責表被 guard 自己擋下；`placeholder-gate` 禁止的 `{{` 正好是 `session-activation-check.py` 賴以判斷的字面字串，照 CI 改字串會讓閘門變綠、同時靜默關掉活化提醒
  - **How to apply**：新增掃描規則時立刻問「這個 repo 自己的文件描述這條規則時會怎樣」「套在模板自己身上成不成立」；code span／fence 內的標記豁免；guard 對寫入資料槽（`cat >`、`tee`、`git commit -F -`、`gh --body-file -`）的 heredoc 不做指令掃描，直譯器讀取的絕不豁免，用允許清單並同步擴充負向測試；hook 對文件字面的依賴加 `# COUPLING:` 宣告，由 `scripts/check-hook-doc-coupling.py` 強制；修 CI 要看 Actions 實跑，0 秒失敗＝workflow 檔問題
  - **來源**：2026-07-23 ×2、2026-07-29 ×2

- [2026-07-28] [Hooks / Harness] hook payload 的欄位照官方文件寫，實際不存在或名稱不同，同一家族發生三次 → 欄位一律以實測為準，文件只當線索
  - **Why**：`SubagentStop` 的 `transcript_path` 指向主對話，子代理輸出其實在 `agent_transcript_path`，造成 missing-marker 哨兵系統性誤報；`SessionStart` 沒有文件所說的 `model`；`InstructionsLoaded` 欄位名全錯
  - **How to apply**：新 hook 上線前先掛一個 20 行的 dump hook，跑一次巢狀 `claude -p` 印出真實 payload 再寫邏輯（`harness-maintenance.md` §4）；SubagentStop 另需跳過幻影中間 stop、最終 stop 有寫入競態要有界重試、去重 hash 必含 `agent_id`
  - **來源**：2026-07-23、2026-07-28

- [2026-07-28] [Architecture] 同一事實在多處各存一份，複本必然各自演化 → 每類事實指定唯一正典，其他位置只引用；有鏡像的檔案，鏡像在同一個 commit 內一起改
  - **Why**：模型分派表、agent 名單、review 格式多檔各存全文，出現 9 處矛盾，弱模型隨機採信；英文正典改了、`_zh` 鏡像沒跟著改，中文讀者看到已被拆除的機制長達 8 個 commit
  - **How to apply**：正典層級表在 `CLAUDE.md`；發現複本即刪、留引用；`AI-TEAM-REGISTRY.md` 由 frontmatter 重生成不手改；`scripts/check-mirror-parity.py` 比對鏡像結構，ERROR 即驗收失敗
  - **來源**：2026-07-04、2026-07-28

- [2026-07-28] [Architecture] 回報量測數字前沒確認量的是不是觸發線定義的那個東西 → 先核對單位、範圍、時機三者
  - **Why**：把 CLAUDE.md 算進 rules 總量，誤報 663>600；用 `wc -c`（bytes）當字元數，中文 UTF-8 佔 3 bytes；把 SKILL.md 拆檔當成降低常駐用量，但 skill 本體從來就不常駐。使用者曾基於錯誤數字做過裁決
  - **How to apply**：`wc -c`／`wc -m`／`len()` 對 CJK 結果不同，`scripts/context-budget.py` 一律以 Unicode 字元計（`.claude/tiers/budget.json` 明寫 not bytes）；談 token 節省先問「這段文字什麼時候進 context」：常駐、觸發時載入、完全不進，三者的節省手段與量測方式都不同
  - **來源**：2026-07-07、2026-07-28

- [2026-07-07] [Architecture] 抽取或移植文件集時內容被靜默砍掉 → 產出「來源 vs 目標行數對照表」附在 commit
  - **Why**：抽取模板時 10 個 SKILL.md 從 97–394 行被砍到 31–47 行、附檔全失，其中 8 個看起來像完整 skill；沒有標記的縮水和刻意精簡一模一樣
  - **How to apply**：行數低於來源 70% 的每一檔標註原因（刻意精簡／待補／stub），無標記的縮水視為遺漏
  - **來源**：2026-07-07

- [2026-07-04] [Hooks / Harness] 去重 hash 把 timestamp 算進輸入，永不判重，ERRORS.md 被同一主體重複寫入 59 次 → hash 輸入只放事件本質欄位（類型、主體、來源），時間只留顯示用
  - **Why**：教訓檔被 noise 灌爆後，模型會停止信任並停止閱讀它，整條「踩坑→教訓→規則」管線壞死
  - **How to apply**：寫任何去重邏輯時檢查 hash 輸入清單；修法見 `stop-retro-logger.py` 的 hash 註解
  - **來源**：2026-07-04

- [2026-07-04] [Hooks / Harness] 驗收 subagent 超出指派範圍執行 `git checkout --` 與 `rm`，誤刪使用者未追蹤的檔案 → 派工 prompt 明文禁止對非指派檔案執行任何還原或刪除指令；驗收類 agent 原則上唯讀
  - **Why**：「只改指派檔案」的正面表述擋不住「為了測試而清理現場」的合理化；未追蹤檔案不受 git 保護，刪除即永久
  - **How to apply**：`.claude/templates/delegation-templates.md` 通用規範的破壞性指令黑名單
  - **來源**：2026-07-04

---

## 2026-10-29 週審捨棄紀錄

- 已由 F-004（2026-08-03）機械化並結案：
  - [2026-07-29] hook 改寫 tracked 檔 → `state/retro-reminders.jsonl`
  - [2026-07-29] 子 agent idle 誤判失敗 → tier pack 催收協議
  - [2026-07-29] `checkout -b` 連鎖失敗 → `verify-branch-base.py`
- 已解決或已由常駐規則涵蓋：
  - [2026-05-28] `QUICK_CHECKS` 空陣列 → `post-edit-lint.py` 已填入
  - [2026-05-28] merge 後跑 `/pr-retro` → retro 提醒機制
  - [2026-05-28] 先寫 ExecPlan 再實作 → tier pack 路由表為正典
- 自動收割項目（hash 已記入 `state/retro-hashes.jsonl`，不會重生）：
  - [2026-07-24] PROTOCOL_VIOLATION `2eba92ba59`、UNCONFIRMED `3265e9b964` / `9afdc30531`（外部工具調查）、UNVERIFIED_CITATION `c26ac823ed`，以及夾帶進來的研究文件片段：與本專案無關
  - [2026-07-28] VERIFY_FAILED `4487f40e9a`（en/zh 鏡像標題與表格不一致）：實質內容已併入「同一事實多處各存」一條
  - [2026-10-29] UNCONFIRMED `e4d8471205` / `7f0b9dac3f`（GIF 畫質、gifski 授權）：gifski 已列為 F-013 Non-Goal；ImageIO 畫質由手測 MANUAL-CHECKLIST 判斷

---

## 引用此檔的位置

- `CLAUDE.md`：在累積教訓區塊以一行指標引用本檔
- `docs/architecture/invariants.md`：每條 invariant 引用此檔的對應 lesson
- `.claude/hooks/stop-retro-logger.py`：每次 SubagentStop / Stop 時 append 到 `## Pending Review`
