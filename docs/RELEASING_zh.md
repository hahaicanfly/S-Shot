# S-Shot 發佈指南

> [English](RELEASING.md) | 繁體中文

推送 `vX.Y.Z` tag 後，GitHub Actions 上的 `.github/workflows/release.yml`（`macos-26`）會執行單元測試、透過 `scripts/package-dmg.sh` 建置 Universal（`arm64` + `x86_64`）`.dmg`、建立 GitHub Release 並附上 `SHA256SUMS.txt`，最後透過 `scripts/render-cask.sh` 更新 Homebrew Tap `hahaicanfly/homebrew-sshot`。

## 發佈流程總覽

1. 驗證 `vX.Y.Z` tag 格式或 `workflow_dispatch` 輸入參數（`version` 與 `dry_run`）。
2. 執行全套 `swift test`。
3. 依已設定的 GitHub Secrets 自動選擇簽章模式：
   - **路線 B（`notarized`）**：Developer ID Application 憑證 + Hardened Runtime + `notarytool` + `stapler` + `spctl`。
   - **路線 A（`self-signed`）**：固定自簽憑證「S-Shot Local Signing」（免費，且跨版本更新可保留螢幕錄製權限）。
   - **試跑模式（`ad-hoc`）**：僅允許在手動觸發 `workflow_dispatch` 且 `dry_run: true` 時退回使用。
4. 建置 Universal `S-Shot.app`（`com.sshot.app`）、驗證雙架構與 `codesign --verify --strict`、打包 `.dmg` 並產生 `SHA256SUMS.txt`（路線 B 會在 staple 之後重新計算 SHA-256）。
5. 建立 GitHub Release，並將更新後的 `sshot.rb` 推至 `hahaicanfly/homebrew-sshot`。

## 簽章模式比較

| 模式 | 觸發所需 Secrets | 使用者首次開啟體驗 | 更新後螢幕錄製權限 |
|---|---|---|---|
| **路線 A（`self-signed`）** | `SSHOT_SIGNING_P12`、`SSHOT_SIGNING_P12_PASSWORD` | 首次須至系統設定「仍要打開」或執行 `xattr` | 保留（固定憑證 + `com.sshot.app`） |
| **路線 B（`notarized`）** | `APPLE_DEVELOPER_CERT_P12` 與其餘 5 個 Apple Secrets | 直接開啟，無任何 Gatekeeper 警示 | 保留（Developer ID + `com.sshot.app`） |

## 一次性設定（路線 A —— 免費方案）

### 1. 匯出固定自簽憑證

在 CI 中沿用同一張「S-Shot Local Signing」憑證，能讓每次公開發佈的 designated requirement 維持不變，使用者升級新版時不必重新授權螢幕錄製權限。

1. 若本機尚未建立憑證，先執行 `scripts/create-signing-cert.sh`。
2. 打開「鑰匙圈存取」>「登入」>「我的憑證」，對「S-Shot Local Signing」按右鍵 >「輸出」，存成倉庫目錄外的 `.p12` 檔案並設定匯出密碼（勿使用 `security export -t identities` 以免匯出多餘身分）。
3. 上傳至 GitHub Secrets 並立即刪除本機 `.p12`：

```bash
base64 -i ~/Desktop/sshot-signing.p12 | gh secret set SSHOT_SIGNING_P12 -R hahaicanfly/S-Shot
gh secret set SSHOT_SIGNING_P12_PASSWORD -R hahaicanfly/S-Shot
rm ~/Desktop/sshot-signing.p12
```

**安全性提醒**：macOS 會以 `com.sshot.app` 搭配此憑證識別螢幕錄製授權。取得私鑰者可簽出沿用該權限的程式，請只將 `.p12` 保存在 GitHub Secrets 與本機登入鑰匙圈。

### 2. 建立 Homebrew Tap 倉庫

1. 在 GitHub 建立**公開**倉庫 `hahaicanfly/homebrew-sshot`（建議勾選初始化 README 以建立預設分支）。
2. 建立 fine-grained Personal Access Token，僅授權 `hahaicanfly/homebrew-sshot` 並開啟 **Contents: Read and write**。
3. 將權杖存為 `HOMEBREW_TAP_TOKEN`：

```bash
gh secret set HOMEBREW_TAP_TOKEN -R hahaicanfly/S-Shot
```

若未設定 `HOMEBREW_TAP_TOKEN`，workflow 會略過推送步驟並把產生的 `sshot.rb` 內容印在 job summary，供手動提交。

## 升級為 Apple 公證（路線 B）

未來若加入 Apple Developer Program，無須修改 workflow 程式碼，只要補上以下 6 個 GitHub Secrets 即可自動切換：

| Secret 名稱 | 內容說明 |
|---|---|
| `APPLE_DEVELOPER_CERT_P12` | `Developer ID Application` 憑證匯出之 `.p12` 的 Base64 字串 |
| `APPLE_DEVELOPER_CERT_PASSWORD` | 該 `.p12` 檔案的匯出密碼 |
| `APPLE_DEVELOPER_IDENTITY` | 憑證完整名稱（例如 `Developer ID Application: Your Name (TEAMID)`） |
| `APPLE_API_KEY_BASE64` | App Store Connect API `.p8` 金鑰的 Base64 字串 |
| `APPLE_API_KEY_ID` | App Store Connect API Key ID |
| `APPLE_API_ISSUER` | App Store Connect Issuer ID |

Workflow 偵測到這 6 個 Secrets 後會自動啟用 `--options runtime --timestamp`、公證並 staple `.dmg`、以 `spctl` 驗證，並對 `scripts/render-cask.sh` 傳入 `--notarized`。從路線 A 切換到路線 B 時因簽章身分變更，使用者僅會在該次升級需重新授權一次螢幕錄製權限。

## 正式發佈版本

```bash
git checkout master && git pull
git tag v1.0.0
git push origin v1.0.0
```

- 版號依序讀取 `SSHOT_VERSION` 或最新 `vX.Y.Z` tag（皆無時為 `0.0.0`）。
- Build 號讀取 `SSHOT_BUILD`（CI 為 `github.run_number`），本機預設為 Git commit 數。
- 正式推 tag 前可先在 GitHub Actions 手動執行 **Release** workflow（`workflow_dispatch` 且 `dry_run: true`）試跑編譯與打包。
- 使用 Homebrew 安裝前請確認 `hahaicanfly/S-Shot` 為**公開**倉庫，否則 `brew` 無法下載 GitHub Releases 的 `.dmg`。
