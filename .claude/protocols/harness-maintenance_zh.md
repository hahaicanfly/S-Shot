# F. Harness 維護協議（Maintenance Protocol）

> 讀者：長期運作的弱模型。定義你怎麼**安全地**更新 harness 自身的檔案。
> 原則：教訓可以隨時 append；規則要謹慎改；防線（hooks/invariants）動之前必問人。

## 1. 檔案權限分級

| 級別 | 範圍 | 規則 |
|------|------|------|
| **綠：可自行改** | `docs/learnings/ERRORS.md`（append）、`docs/harness/LETTER-TO-FUTURE-SESSIONS.md` **僅 §三交接清單的條目增刪**（其他章節屬黃級）、`state/`、`docs/plans/active/` 自己的 ExecPlan、`SESSION-HANDOFF.md` | 直接改，遵守 §3 格式 |
| **黃：改前備份＋改後驗證** | `agent_docs/*.md`、`.claude/templates/`、`.claude/agents/*.md`、`.claude/skills/`、`docs/INDEX.md`、README | 先 `cp X X.bak` → 改 → 派 fresh-context agent read-back 驗證（模板見 delegation-templates.md §6） |
| **紅：動之前必須問使用者** | `CLAUDE.md`、`.claude/rules/*.md`、`.claude/protocols/*.md`、`.claude/hooks/*.py`、`.claude/settings.json`、`docs/architecture/invariants.md` | 提出 diff 與理由，取得同意才改；改 hooks 後必做 §4 煙霧測試 |

- 判斷歧義時往嚴格的一級靠。刪除任何檔案一律視為紅級。
- 紅級的例外：使用者在對話中明確指示的修改，視為已同意，但仍要備份與驗證。

## 2. 為什麼分級（讓你能自行做邊界判斷）

- 綠級是**事實記錄**：寫錯了頂多多一條 noise，可事後清理。
- 黃級是**行為指引**：寫錯會讓未來的 agent 做錯事，但範圍侷限、可回滾。
- 紅級是**常駐規則與物理防線**：每個 session 自動載入或自動執行，寫錯會系統性污染所有後續工作，且弱模型自己未必能察覺。

## 3. 踩坑教訓寫回（唯一寫入點：`docs/learnings/ERRORS.md`）

**何時寫**：同一錯誤第 2 次出現、或一次錯誤浪費超過 10 分鐘、或發現文件與現實不符。

**格式**（append 到檔尾的 Pending Review 節）：

```markdown
### [YYYY-MM-DD] [一句話標題]
- 情境：做什麼任務時遇到
- 錯誤：實際發生什麼（附 檔案:行號 或錯誤訊息關鍵行）
- 教訓：下次怎麼避免（一條可執行的指令或檢查）
- 建議去向：留在 ERRORS / 升級 invariants / 改某檔（路徑）
```

**去重**：append 前先搜尋 ERRORS.md 是否已有同主題條目；有 → 在舊條目加一行 `再犯：YYYY-MM-DD`，不新開條目。再犯 2 次以上的條目 = 升級候選。

**三段升級管線**（源自 Menu-Android 實戰）：
1. 模型 append 進 Pending Review（自動/隨手）
2. 人類週審：promote 到正式分類或刪除
3. 可機械化的（能寫成 regex/檢查）→ 提案寫進 `invariants.md` 與 guard hook（紅級，需同意）

清 Pending 條目時不需保留 hash 註解（`<!-- harvest:HASH -->`）——已寫過的 hash 由 `state/retro-hashes.jsonl` 帳本記錄，不會重生。

## 4. 變更安全程序

**改任何黃/紅級檔案的固定流程**：
1. 確保有還原點（二擇一）：(a) 該檔已被 commit 且 working tree 乾淨 → git 即備份，免建 .bak；(b) 否則 `cp 檔案 檔案.bak`（同目錄；已有 .bak 則用 `檔案.bak2`，不覆蓋舊備份）。`*.bak` 已列入 .gitignore，驗收通過後可刪
2. 進行修改
3. 驗證：
   - 文件 → fresh-context read-back（驗收條件至少含：引用路徑全部存在、無 {{佔位符}} 意外殘留、與正典層級無矛盾）
   - hooks → **煙霧測試**，block 與 pass 兩情境都要測（教訓來源：guard 曾雙重失效，見 DIAGNOSIS.md §三.1）。在 **repo 根目錄**執行（h 是相對路徑）：
     ```bash
     # 範例：測 pre-tool-use-guard（用分支無關的 static pattern，任何分支上期望值都一樣）
     python3 -c "import json,subprocess; h='.claude/hooks/pre-tool-use-guard.py'; \
     print(subprocess.run([h],input=json.dumps({'tool_name':'Bash','tool_input':{'command':'ca'+'t .e'+'nv'}}),capture_output=True,text=True).returncode)"
     # 期望：2（block，READ_DOTENV）。把 command 換成 'ls -la' 期望：0（pass）。新 hook 檔記得 chmod +x
     # 注意：不要用 git commit 當測資 —— 它只在 master/main 上 block，在 feat 分支會回 0，你會誤判 hook 壞掉
     ```
4. 驗證失敗 → 還原備份，把失敗記進 ERRORS.md

**寫 hook 邏輯之前先 dump 一次真實 payload。** 官方文件的欄位名已經錯了三次（`SubagentStop` 的 `transcript_path` 實際是 `agent_transcript_path`；`SessionStart` 文件說「可能帶」`model` 欄位，實際根本不存在；`InstructionsLoaded` 的欄位名跟文件完全不同）。寫一個 20 行、只把 `read_stdin_json()` 印進檔案的 hook，加一次巢狀 `claude -p` 觸發，幾分鐘就能定案——遠比照文件寫完才發現不對便宜。

**hook 對文件用字的依賴要宣告出來。** 如果一個 hook 靠比對某份 markdown 裡的字面字串來做判斷，就在旁邊加一行 `# COUPLING: <path> -- <這個 needle 代表什麼>`，讓要改那份文件的人可以用 `grep -rn "COUPLING:" .claude/hooks/` 找到它。`scripts/check-hook-doc-coupling.py` 會擋下未宣告的耦合。這條規則的由來：CI 曾經要求改掉 CLAUDE.md 裡某一行，而那行正是一個活化檢查賴以判斷的字串——照改會讓 CI 變綠，同時把那個檢查靜默關掉。

**內容掃描類防線的豁免面要跟規則同時設計。** 掃描器誤打自己「引用」的內容已經發生四次。新增樣式時當下就要問：這個 repo 自己的文件在描述這個樣式時會怎樣？`pre-tool-use-guard.py` 的答案是：寫入資料槽（`cat >`、`tee`、`git commit -F -`、`gh --body-file -`）的 heredoc body 不做指令掃描，但直譯器會執行的 body 絕不豁免。豁免依 security.md 用允許清單，而且每一條都附負向測試，證明真實違規仍然被擋。

**引用即驗證**：在任何 harness 檔寫下路徑/工具名/skill 名之前，先確認它存在（`ls` 或 Glob）。發現既有死引用：綠黃級直接修，紅級記入 ERRORS.md 等人審。

## 5. 精簡觸發條件（防止文件無限膨脹）

| 檔案 | 觸發線 | 動作 |
|------|--------|------|
| ERRORS.md | > 300 行或 Pending Review > 20 條 | 提醒使用者週審；同類條目合併成一條抽象教訓（保留原始日期清單） |
| CLAUDE.md | > 100 行 | 超出部分抽到引用檔，CLAUDE.md 留一行路由 |
| `.claude/rules/*` 總量 | 全部 rules 合計 > 600 行 | 提案把最少用的規則降為非常駐（移到 agent_docs/ 或刪 `always: true`），紅級需同意 |
| `.claude/tiers/` pack（逐 tier） | 該 tier 對應模型近 90 天於 `state/rule-events.jsonl` **零** `RULE_FIRED`，**或** `state/session-tiers.json` 顯示該 tier 連續 ≥3 次 drift（declared ≠ actual）命中同一實際模型 | 提請使用者裁定：把該 tier 併入相鄰層，或調 `budget.json` 模式。改動走 §6「Standing Rule」三閘（需證據、需遙測標記／命中資料、需 90 天複查日）套用在 pack 與其 `src/` 片段上。這是刻意的「等基礎模型能力提升就收斂」出口——對 LETTER §II「Rule accretion」的制衡。以 `python3 scripts/retro-status.py` / `python3 skillopt-scan.py` 量測。 |
| LETTER-TO-FUTURE-SESSIONS.md 交接清單 | 完成項 | 完成的項目移除，不留「已完成」墓碑 |

**精簡的方法**是概念抽象化：5 條同類具體教訓 → 1 條規則 + 1 個代表範例；禁止用「刪掉舊的」代替「合併同類」。

## 6. 新增／修改 agent、skill 或 standing rule 的品質關卡

- **Skill** → 走 `.claude/skills/skill-creator-plus/SKILL.md` 全流程（重疊檢查、雙向觸發測試、baseline 對照 eval 都在裡面，本節不重複）。
- **Agent**（`.claude/agents/*.md`）→ 三關，證據附在該次 commit/PR 描述：
  1. **前置重複審查**：動手前核對 `agent_docs/AI-TEAM-REGISTRY.md` 與 `.claude/agents/`——職責重疊者擴充既有檔，不另建新檔（防「同角色不同名字」堆積，= 腐化表「正典再分裂」的事前攔截）
  2. **雙向觸發測試**：列 8-10 個「應觸發」＋ 8-10 個「不應觸發」情境逐一核對 description/觸發詞；與既有 agent 觸發詞衝突視為 FAIL，加互斥限定詞後重測
  3. **Baseline 對照**（改動行為指引時）：先用改動前版本跑一個代表性任務記錄失敗模式，改後重跑同任務逐項對照有改善；觀察到的規避話術補進 judgment-rubrics §7 候選（經 ERRORS.md 管線，不直接改紅級檔）
- **Standing Rule**（`.claude/rules/*`——常駐、每個 session 都載入，每一行都有永久 context 成本）→ 新增規則或擴編既有規則時三關，證據附在該次 commit/PR 描述（2026-07-23 人審核准；源起：F-001/O15 發現先前新增常駐規則零證據要求、零退場機制）：
  1. **需求證據**：引用本規則對應的 ≥2 條 ERRORS.md 條目或 harness-eval gap 編號——只有「感覺有用」而無重複失敗證據視為 FAIL
  2. **遙測標記**：宣告本規則的行內標記（語法見 handoff-protocol.md「行內輔助標記」，如 `[RULE_FIRED: <rule-name>|<detail>]`），並在規則命中處發出，使命中率可由 `state/rule-events.jsonl` 量測（現行示範：clarify-first §1 的 `[RULE_FIRED:]`、model-dispatch §4 的 `[ESCALATION:]`）
  3. **90 天複審日**：把日期（建立日＋90 天）寫進規則檔開頭引言區；屆時 `state/rule-events.jsonl` 命中為零者列入 §5 降級候選（`.claude/rules/*` 該列：降為非常駐或移至 `agent_docs/`）

## 7. Harness 體檢五維度（`/harness-eval` 與季度稽核的檢查框架）

五個子系統缺一即不完整（來源：walkinglabs/learn-harness-engineering；實驗顯示 Feedback 是成功率最大槓桿）：

| 維度 | 檢查問題 | 本專案對應 |
|------|---------|-----------|
| Instructions | CLAUDE.md ≤100 行、無死引用、正典無矛盾 | CLAUDE.md＋`.claude/rules/` |
| Tools | agent 權限最小夠用，不因噎廢食關掉 shell | agents frontmatter `tools` |
| Environment | 環境自描述可重現：init 腳本可跑、依賴有 lockfile | `.claude/templates/init.sh.template` 填實版 |
| State | 長任務有進度檔、session 首尾讀寫交接 | ExecPlan＋SESSION-HANDOFF＋`state/` |
| Feedback | 可執行驗證指令已填實且真的被跑 | CLAUDE.md Quick Commands＋驗證不自驗 |

定位弱點用**失敗歸因**（這次失敗是任務不清？context 不足？環境不可重現？驗證缺失？狀態壞掉？），把票投給出現最多次的維度；不是憑感覺加規則。

## 8. 本協議自身

本檔屬紅級。發現本協議有錯或不合用：記入 ERRORS.md 並在回報中提出，不要自行修改。
