# S-Shot — Technical Reference

> AI agent 技術百科。架構大改後同步更新。

## 1. Project Overview
**Core mission**: macOS 選單列截圖 App —— 區域/全螢幕/視窗截圖、基本標註、完成後複製到剪貼簿並存檔。
**Spec**: `docs/specs/SPEC-sshot.md`(FR-/NFR- 編號為測試追溯依據)。
**Current version**: 0.1.0 (開發中,ExecPlan F-006)

## 2. Tech Stack
| Layer | Technology | Notes |
|------|------|------|
| Language | Swift 6.4 | Xcode 27 |
| UI | AppKit + SwiftUI | 選單列 App (LSUIElement) |
| Capture | ScreenCaptureKit | macOS 14+ |
| Build | Swift Package Manager | .app 由 `scripts/build-app.sh` 組裝 |
| Test | XCTest (`swift test`) | 僅測 SShotCore |
| Backend / DB / Deploy | 無 | 不連網 (NFR-3) |

## 3. Architecture
- `Sources/SShotCore`:純邏輯,不依賴 UI/系統服務,可單元測試(幾何、檔名、設定、標註模型、影像編碼、存檔、CaptureCoordinator)。
- `Sources/SShotApp`:系統整合薄層(ScreenCaptureKit 引擎、覆蓋層、全域快捷鍵、選單列、標註/設定視窗),透過 Core 內的協定注入。
- 系統能力以協定抽象(CaptureEngine / Clipboard / FileSystem),測試用 Fake。

## 4. Testing Strategy
TDD:先紅後綠。`swift test` 必須全綠;系統整合以 `docs/specs/MANUAL-CHECKLIST.md` 手動驗證。

## 5. Known Limitations
⌘⇧3/4/5 與系統截圖快捷鍵衝突,需在系統設定關閉或於 S-Shot 設定改鍵。
