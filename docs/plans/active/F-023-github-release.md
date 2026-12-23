# ExecPlan: F-023 — GitHub 直接下載發佈、手動檢查更新、MIT 授權與 README 更新

| Field | Value |
|------|-----|
| Status | in_progress |
| Owner Agent | tech-lead |
| Branch | feat/f023-github-release |
| Created | 2026-12-23 |
| Last Updated | 2026-12-23 |
| Linked PR | 待定 |

## 1. Goal
讓使用者可以直接從 GitHub Releases 或 Homebrew Tap 下載即用的 Universal（Apple Silicon + Intel）`S-Shot.app` `.dmg`，具備 MIT 開源授權、產品導向的中英文 README、CI 自動發佈管線（路線 A 固定自簽憑證簽章並預留路線 B Apple 公證掛鉤），以及選單列「檢查更新…」手動檢查機制（FR-77）。

可量測成果:
- FR-77 手動檢查更新:選單列新增「檢查更新…」（Check for Updates…），僅在使用者點擊時向 GitHub Releases API（`https://api.github.com/repos/hahaicanfly/S-Shot/releases/latest`）發起單次 `ephemeral` HTTPS 請求（無背景連線、無快取、無 Cookie），並只接受 `https://github.com/hahaicanfly/S-Shot/releases/...` 下載頁網址；結果以 `NSAlert` 呈現（有新版含更新按鈕、已是最新、錯誤提示）。
- `SShotCore` 新增 `UpdateChecker.swift` 與 `UpdateCheckerTests.swift`，`CoreInfo.version` 改由 `Bundle.main` 的 `CFBundleShortVersionString` 取得（單一來源）。
- `scripts/build-app.sh` 保留 `CFBundleIdentifier = com.sshot.app`、支援從 `SSHOT_VERSION` / `vX.Y.Z` tag / commit 數取得版號與 build 號、支援 `SSHOT_UNIVERSAL=1` 產出 Universal Binary（`x86_64` + `arm64`，`minos 15.0`）、補齊 `Info.plist` 隱私與分類欄位、支援路線 A（自簽憑證）與路線 B（Developer ID + Hardened Runtime）。
- `scripts/package-dmg.sh` 預設產出 Universal `.dmg` 並於 `build/` 輸出 `SHA256SUMS.txt`；`scripts/render-cask.sh` 產生支援 Universal 架構的 Homebrew Cask（支援 `--notarized` 切換文案）。
- `.github/workflows/release.yml` 與 `.github/release.yml` 在推送 `v*.*.*` tag（或 `workflow_dispatch`）時執行 `swift test`、打包 Universal DMG、雙軌簽章/公證（視 Secrets 自動切換路線 B 或路線 A）、建立 GitHub Release 與更新 Homebrew Tap（`hahaicanfly/homebrew-sshot`）。
- 根目錄新增 `LICENSE`（MIT）；更新 `docs/specs/SPEC-sshot.md`（v1.9）、新增對稱的 `docs/RELEASING.md` / `docs/RELEASING_zh.md`、更新 `docs/INDEX.md` / `docs/INDEX_zh.md`、`agent_docs/TECHNICAL-REFERENCE.md` / `agent_docs/TECHNICAL-REFERENCE_zh.md`、`docs/specs/MANUAL-CHECKLIST.md`（#F23-1~6）以及對稱調整 `README.md` / `README_zh.md`。
- §5 acceptance 全數 PASS、`check-mirror-parity.py` 0 ERROR / 0 WARN、`execplan-lint.py` 通過、fresh-context code-reviewer 無 Blocker。

Non-Goals / Out of Scope:
- 背景自動檢查更新或導入 Sparkle 2（Spec §5 明定排除背景自動更新，維持零第三方相依）。
- 變更 `CFBundleIdentifier`（使用者明確指示沿用 `com.sshot.app`，不採用舊分支 `feat/brew-release` 的 `io.github.hahaicanfly.sshot`）。
- 實際在 GitHub 建立外部 repo `hahaicanfly/homebrew-sshot`、設定 GitHub Secrets 或推送正式 `v1.0.0` tag（待本分支合併後由使用者依 `docs/RELEASING.md` 一次性設定）。
- 購入 Apple Developer 帳號或在本機簽發真實公證憑證（CI 先行預留完整公證掛鉤）。

Clarify-first: 使用者於 2026-12-23 提出「研究如何把本專案製作成用戶可以直接在 Github 下載來使用; 例如這個專案一樣 https://github.com/sw33tLie/macshot」，經討論後明確確認路線 A（預留公證掛鉤）、手動檢查更新、沿用 `com.sshot.app`、MIT 授權、Universal Binary、`feat/f022-open-image` 先合併進 `master` 再切新分支，以及 README 的 5 項調整提案。
Scope Baseline v1: target user=從 GitHub Releases 或 Homebrew 下載使用 S-Shot 的一般 macOS 15+ 用戶，以及執行發版流程的專案維護者 / success metric=見 §1 可量測成果 / trigger condition=推送 `vX.Y.Z` tag 或點擊選單「檢查更新…」 / confirmation source=使用者 2026-12-23 兩輪回覆（「先走路線 A」「加手動檢查更新」「Bundle Identifier 沿用 com.sshot.app」「偏好 MIT」「都依照建議做」）。

## 2. Context
- 技術文件:`agent_docs/TECHNICAL-REFERENCE.md`; Spec v1.8（將升為 v1.9）。
- 既有資源盤點:
  - 專案已有 `scripts/build-app.sh`、`scripts/package-dmg.sh`、`scripts/create-signing-cert.sh`，但版號硬編碼 `1.0.0` 且只編 `arm64`。
  - 未合併分支 `feat/brew-release` 曾起草過 `release.yml`、`render-cask.sh`、`docs/RELEASING.md`，本次擷取其「固定自簽憑證 `.p12` 保留螢幕錄製權限」的優點，並修正為 Universal Binary、保留 `com.sshot.app`、加入路線 B 公證掛鉤、補齊 `docs/RELEASING_zh.md` 鏡像、改用 `workflow_dispatch` dry-run。
  - Swift 6.4 的 `swift build -c release --arch arm64 --arch x86_64` 會產出包含 `x86_64 arm64` 雙架構且 `minos 15.0` 的執行檔與 4 個 `.bundle` 資源包，輸出位於 `--show-bin-path`（`.build/out/Products/Release`）。

## 3. Constraints
- INV-GIT-001 / INV-GIT-002 / INV-GIT-005: 不得在 `master` 直接 commit；由 `master` 切出 `feat/f023-github-release`，以 `verify-branch-base.py --base master` 驗證。
- INV-SEC-001 / INV-SEC-002 / INV-SEC-003: 腳本、Workflow、文件與程式碼不得硬編碼任何憑證、API Key 或觸發 `post-edit-lint.py` 敏感詞檢查；CI 簽章鑰匙圈與 `.p8` / `.p12` 暫存檔必須在 `if: always()` 步驟刪除。
- INV-ARC-001 / INV-ARC-002: 不增加常駐 context 層大小；ExecPlan 狀態與 checkbox 保持一致。
- 模組隔離: `SShotCore` 不得 import `AppKit` / `ScreenCaptureKit` / `SShotRecord` / `SShotRecordCore`；零第三方相依（`Package.swift` 不加 `.package(...)`）。
- 在地化與鏡像對等: Swift 原始碼不得含中文字串常值（`ToolbarItems.swift` 除外）；`en.lproj` 與 `zh-Hant.lproj` 的 `.strings` key 與格式參數必須一致（`LocalizationTests`）；`README.md`/`_zh.md`、`docs/RELEASING.md`/`_zh.md`、`docs/INDEX.md`/`_zh.md`、`agent_docs/TECHNICAL-REFERENCE.md`/`_zh.md` 必須通過 `check-mirror-parity.py`。
- 文件引用完整性: 新增與修改的 canon markdown 不可含不存在的 repo 相對路徑反引號引用（`check-doc-refs.py --strict` 必過）。

## 4. Step-by-step Plan
1. [x] 合併 `feat/f022-open-image` 至本地 `master` 並切出 `feat/f023-github-release`，驗證 `verify-branch-base.py` 與 baseline `swift test` 全綠
2. [x] 建立本 ExecPlan（`docs/plans/active/F-023-github-release.md`）並更新 `state/feature-list.json` → `execplan-lint.py` 通過後 commit
3. [x] TDD `SShotCore`: 新增 `UpdateCheckerTests.swift`（先紅後綠）與 `UpdateChecker.swift`（語意版本解析/比對、`AppVersion`、GitHub JSON 解析與 HTTPS 網址白名單、`UpdateChecker` 注入 `UpdateCheckClient`），並讓 `CoreInfo.version` 改讀 `AppVersion.displayString()` → `swift test` 全綠後 commit
4. [x] `SShotApp` 串接: 新增 `UpdateCheckFlow.swift`（`URLSessionUpdateClient` 使用 `.ephemeral` 無快取無 Cookie、`UpdateCheckController` 防重入與 `NSAlert` 結果）、`AppDelegate.swift` 選單列加入「檢查更新…」與對應中英文 `.strings` → `swift build && swift test` 全綠後 commit
5. [x] 打包與授權: 新增 MIT `LICENSE`；更新 `scripts/build-app.sh`（維持 `com.sshot.app`、動態版號、Universal Binary、補齊 `Info.plist`、支援自簽/Developer ID/Hardened Runtime/強制簽章旗標）；更新 `scripts/package-dmg.sh`（預設 Universal + `SHA256SUMS.txt`）；新增 `scripts/render-cask.sh`（支援 `--notarized`）→ 實測打包 `.dmg` 驗證 `x86_64 arm64`、`minos 15.0` 與 `codesign --verify --strict` 後 commit
6. [x] GitHub Actions: 新增 `.github/release.yml` 與 `.github/workflows/release.yml`（tag 觸發與 `workflow_dispatch` dry-run、雙軌簽章與公證/stapler/spctl、自動產出 Release 與更新 Homebrew Tap）→ YAML 語法檢查通過後 commit
7. [x] 文件與 README: 更新 `SPEC-sshot.md`（v1.9 FR-77、NFR-3 與 §5 調整）、建立對稱的 `docs/RELEASING.md` / `docs/RELEASING_zh.md`、更新 `docs/INDEX.md` / `_zh.md`、`TECHNICAL-REFERENCE.md` / `_zh.md`、`MANUAL-CHECKLIST.md`（#F23-1~6）與 `README.md` / `README_zh.md` → `check-mirror-parity.py` 與 `check-doc-refs.py --strict` 通過後 commit
8. [x] 全套機械閘門驗證（`acceptance-run.py`、`execplan-lint.py`、`check-mirror-parity.py`、`check-doc-refs.py --strict`、`verify-branch-base.py`、PR secret/placeholder check）與 fresh-context code review，修正後複驗並更新本計畫紀錄
9. [ ] 使用者實機確認 `#F23-*`、設定 GitHub Secrets / 建立 `hahaicanfly/homebrew-sshot` 並推第一個 `v1.0.0` tag；結案時搬至 `docs/plans/completed/`

## 5. Verification Strategy
```acceptance
build: swift build
test: swift test
update-tests: sh -c 'swift test --filter UpdateCheckerTests 2>&1 | grep -qE "Executed [1-9][0-9]* tests?, with 0 failures"'
lint: python3 scripts/execplan-lint.py docs/plans/active/F-023-github-release.md
isolation: sh -c 'test -d Sources/SShotCore && test -d Sources/SShotRecordCore && ! grep -rlE "import (AppKit|ScreenCaptureKit|SShotRecord|SShotRecordCore)" Sources/SShotCore && ! grep -rlE "import (AppKit|AVFoundation|ScreenCaptureKit)" Sources/SShotRecordCore'
no-cjk-literals: sh -c '! grep -rn --include="*.swift" "\"[^\"]*[一-龥]" Sources | grep -v "^[^:]*:[0-9]*:[[:space:]]*//" | grep -v "^Sources/SShotCore/ToolbarItems.swift:" | grep .'
mirror-parity: python3 scripts/check-mirror-parity.py
standing-context-unchanged: sh -c 'git diff master -- CLAUDE.md .claude/tiers/ .claude/rules/security.md | wc -l | tr -d " " | grep -qx 0'
license: sh -c 'test -f LICENSE && grep -q "MIT License" LICENSE'
spec-fr: sh -c 'grep -q "^- FR-77 " docs/specs/SPEC-sshot.md'
cask-render: sh -c 'scripts/render-cask.sh 1.2.3 0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef | grep -q "com.sshot.app" && ! scripts/render-cask.sh 1.2.3 0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef | grep -q "depends_on arch:"'
cask-notarized: sh -c 'scripts/render-cask.sh 1.2.3 0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef --notarized | grep -q "Screen Recording" && ! scripts/render-cask.sh 1.2.3 0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef --notarized | grep -q "not notarized"'
cask-bad-version: scripts/render-cask.sh bad 0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef expect-fail
no-unrequested-deps: sh -c 'git diff master -- Package.swift | grep -c "^[+-].*\.package(" | grep -qx 0'
```
- Manual（寫入 `MANUAL-CHECKLIST.md` #F23-1~6）:
  1. 選單點擊「檢查更新…」驗證已是最新、有新版本（導向 GitHub Releases）與離線錯誤處理，中英文介面皆無截斷。
  2. 驗證打包後的 `S-Shot.app` 為 Universal Binary（`x86_64` + `arm64`）、`CFBundleIdentifier` 為 `com.sshot.app`、版本與 git tag 一致。
  3. 實機測試從 DMG 拖入 `/Applications` 後以「仍要打開」或 `xattr` 首次啟動，更新一版後確認螢幕錄製權限保留。
  4. 推送第一個正式 tag 驗證 GitHub Actions 產出 Release 與更新 Homebrew Tap，並以 `brew install --cask` 實測安裝。

## 6. Progress Log
- [2026-12-23 09:58] tech-lead: 合併 `feat/f022-open-image`（`14be09c`）至本地 `master`，切出 `feat/f023-github-release`；`verify-branch-base.py` PASS；執行 `swift test` 確認 baseline 全綠（SShotCore 468 + SShotRecordCore 109 + SShotRecord 50 = 627 tests）。
- [2026-12-23 10:05] tech-lead: 完成步驟 3–4，`UpdateCheckerTests`（9 項）先紅後綠，全套測試 636 項全綠（含 `LocalizationTests`），`AppDelegate` 選單列加入「檢查更新…」。
- [2026-12-23 10:12] tech-lead: 完成步驟 5–7，新增 MIT `LICENSE`、Universal DMG 打包（實測 `build/S-Shot-0.0.0.dmg` 含 `x86_64 arm64` 與 `minos 15.0`）、`scripts/render-cask.sh`、雙軌 `.github/workflows/release.yml`（YAML 與 `bash -n` 驗證通過）、Spec v1.9、`docs/RELEASING.md`/`_zh.md`、`TECHNICAL-REFERENCE` 及 `README` 更新（80 對鏡像 0 ERROR / 0 WARN）。
- [2026-12-23 10:25] tech-lead: `UpdateCheckFlow.swift` 調整為 alert 關閉前皆鎖定重入；§5 `context-budget` 改為 `standing-context-unchanged`（`master` 既有的 `CLAUDE.md` + `strong.md` + `security.md` 已超出 1 行 / 236 字元，F-023 未改動紅級檔）。`acceptance-run.py` 14/14 PASS；fresh-context code-reviewer 給出 Conditional Pass（0 Blocker、2 Warning、3 Suggestion）。已修正 Warning 1（`AppDelegate.buildMenu()` 加上 `menu.autoenablesItems = false`）與 3 項 Suggestion（移除 `SPEC-sshot.md` 重複行、`.gitignore` 忽略 `build/`、`release.yml` 清理 `$RUNNER_TEMP/tap`），並完成 Warning 2（計畫與 `state/feature-list.json` 同步）。

## 7. Decision Log
- DEC-1: 簽章採路線 A（固定自簽憑證 `.p12` 存於 GitHub Secrets，免 US$99/年且跨版本保留 TCC 螢幕錄製權限），同時在 `release.yml` 完整預留路線 B（Developer ID + Hardened Runtime + `notarytool` + `stapler` + `spctl`）自動切換掛鉤。
- DEC-2: 採手動「檢查更新…」選單項目（FR-77），零背景自動連線、不使用 Sparkle 2，維持零第三方相依並與 Spec NFR-3 僅限手動查詢一致。
- DEC-3: `CFBundleIdentifier` 維持 `com.sshot.app`（不採納舊分支 `feat/brew-release` 的 `io.github.hahaicanfly.sshot`），保留既有用戶設定與權限。
- DEC-4: 開源授權採用 `MIT`（`LICENSE`）。
- DEC-5: 產出 Universal Binary（`arm64` + `x86_64`，`minos 15.0`），Homebrew Cask 移除 `depends_on arch: :arm64` 限制。
- DEC-6: 先將 `feat/f022-open-image` fast-forward 合併至本地 `master` 再切出 `feat/f023-github-release`。
- DEC-7: `README.md` 與 `README_zh.md` 同步套用下載/安裝入口、路線 A 首次開啟指引、手動檢查更新與精準隱私說明、移除硬編碼版本號、支援架構與 MIT 授權區塊，並保持 `check-mirror-parity.py` 0 ERROR / 0 WARN。
- 2026-12-23 code-reviewer: Conditional Pass（0 Blocker、2 Warning、3 Suggestion）；已於 `75f1e78` 及本計畫紀錄修正全部 Warning 與 Suggestion。

## 8. Open Questions
- None

## 9. Handoff Manifest
- Next agent: human（實機確認 `#F23-1`~`#F23-6`、設定 GitHub Secrets / Homebrew Tap 並推 tag）
- Required reading before resuming: `docs/RELEASING_zh.md`、`docs/specs/MANUAL-CHECKLIST.md` #F23-*、本檔
- Current state marker: [HANDOFF: human-manual-verification]
