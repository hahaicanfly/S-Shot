# 本機自簽憑證簽章 Security Review(commit dfe43c2)

- 範圍:`scripts/create-signing-cert.sh`(新)、`scripts/build-app.sh` 簽章段、`.gitignore`
- 審查者:fresh-context security-reviewer(sonnet),2026-10-07;靜態分析(無 Bash,未實機執行)
- 結論:**PASS(條件)**,Blocker 0、Warning 1、Info 3

## 準則
1. PASS:私鑰僅在 `mktemp -d`(0700、repo 外),`trap … EXIT` 涵蓋成功/失敗/中斷。
2. PASS:無密碼(不經 PKCS#12);私鑰不出現在 argv 或輸出。
3. PASS:只匯入一把私鑰 + 一張憑證到 login keychain;不改信任設定、不需 sudo;`-T /usr/bin/codesign` 為標準且足夠窄。
4. 大致 PASS:冪等;undo 指令可刪憑證與配對私鑰(見 Info-2/3)。
5. **W1**:`find-certificate -c` 與 `codesign --sign <name>` 皆為子字串比對,名稱相近的其他身分可能被選用。
6. PASS:`.gitignore` 排除 *.p12/*.key/*.pem;工作目錄無此類檔案。

## Info
- Info-1 暫存私鑰明文數秒,可加 `umask 077`。
- Info-2 若私鑰匯入成功而憑證匯入失敗,重跑會留下孤立私鑰(`delete-identity` 刪不到)。
- Info-3 `delete-identity -c` 同為子字串比對,建議改用 `-Z <SHA1>`。

## 修正(2026-10-07)
- W1:`build-app.sh` 改用 `security find-identity -p codesigning` 以完整名稱(含引號)比對、取 SHA-1 簽章;多於一個時報錯退出;找不到才退回 ad-hoc。驗證:「S-Shot Local」→ 0 筆、「S-Shot Local Signing」→ 1 筆;重新打包 designated requirement 不變、`codesign --verify` 通過。
- Info-1:加 `umask 077`。Info-3:undo 說明改為 `-Z <SHA1>`。並在註解說明本機任何呼叫 codesign 的行程都可使用此私鑰,不可用於發布。
- Info-2:未處理(發生條件為匯入中途失敗,本機已成功建立;記錄供日後參考)。
- 實機驗證(2026-10-07):授權一次後,將 CFBundleVersion 改為 2 重新簽章(CDHash fc0264f2… → 2521c42c…,designated requirement 不變),重開 App 直接截圖,未再要求授權。使用者確認:「沒有跳授權，可以直接截圖」。
