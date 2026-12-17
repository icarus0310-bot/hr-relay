# HR Relay — 免費 iOS 心率轉發程式

把 Apple Watch / AirPods Pro 3 經 Apple Health 的即時心率，由 iPhone 以標準 BLE Heart Rate Service（0x180D / 0x2A37）廣播，讓 Garmin Edge 碼表當一般心率感測器配對。不用心率帶、不用付費 App、不用 Mac、不用付費開發者帳號。

## 原理

1. Apple Watch 或 AirPods Pro 3 在運動時把心率寫入 Apple Health。
2. 本程式用 HealthKit（HKAnchoredObjectQuery + HKObserverQuery 背景傳遞）讀取最新心率。
3. iPhone 以 BLE 周邊裝置身分廣播標準心率服務，Garmin Edge 搜尋感測器時會看到「HR Relay」。

## 步驟一：推到 GitHub，雲端編譯

1. 在 GitHub 建立一個**公開** repo（公開 repo 的 GitHub Actions macOS runner 免費；私有 repo 會消耗付費分鐘數）。
2. 把本資料夾全部內容推上去（包含 `.github/workflows/build.yml` 和 `project.yml`）。
3. 到 repo 的 **Actions** 分頁，等「Build unsigned IPA」跑完（推上去會自動觸發，也可以手動按 Run workflow）。
4. 點進該次執行，在下方 **Artifacts** 下載 `HRRelay-unsigned-ipa`，解壓得到 `HRRelay-unsigned.ipa`。

## 步驟二：用自己的 Apple ID 安裝（免費，7 天刷新）

二選一：

**A. AltStore（PC）**
1. PC 安裝 iTunes（非 Microsoft Store 版）與 iCloud（非 Microsoft Store 版），再安裝 AltServer。
2. iPhone 用傳輸線接 PC，透過 AltServer 把 AltStore 裝到手機（輸入你自己的 Apple ID 與密碼——只在 AltServer 本機輸入，不要給任何人）。
3. 手機開啟 AltStore → My Apps → 左上「+」→ 選 `HRRelay-unsigned.ipa` 安裝。
4. 之後手機與 PC 在同一個 Wi-Fi 時，AltStore 會自動刷新簽名續 7 天。

**B. SideStore（手機上自己刷）**
1. 依 SideStore 官網說明用 PC 初次安裝 SideStore（同樣用你自己的 Apple ID）。
2. 在 SideStore 內選 `HRRelay-unsigned.ipa` 安裝。
3. 之後在手機上開啟 SideStore 點 Refresh 即可續 7 天，不用接電腦。

> 免費 Apple ID 簽名 7 天到期：程式打不開時重新刷新簽名即可，程式和資料都保留，不用刪掉重裝。同時最多裝 3 個這類自簽程式。

首次開啟時，到 iPhone「設定 → 一般 → VPN 與裝置管理」信任你的 Apple ID 開發者憑證，並在程式詢問時允許讀取健康資料與藍牙。

## 步驟三：Garmin Edge 配對

1. 先在 Apple Watch（或戴上 AirPods Pro 3）開始一項運動記錄，心率才會持續寫入 Apple Health。
2. 開啟 HR Relay，按「開始廣播」，確認畫面顯示目前心率與「廣播中」。
3. **先完全關閉 Garmin Connect**（從多工畫面滑掉）——它會搶藍牙，導致碼表配不到。
4. Garmin Edge：設定 → 感測器 → 新增感測器 → 心率 → 搜尋，選「HR Relay」配對。
5. 之後每次騎車：開始運動記錄 → 開 HR Relay 廣播 → 碼表會自動連上。騎完按「停止廣播」。

注意：iPhone 要帶在身上（藍牙範圍內）；程式切到背景仍可廣播（bluetooth-peripheral 背景模式），但不要從多工畫面把程式滑掉。

## ⚠️ 未確認風險（重要）

**免費簽名下 HealthKit entitlement 是否保留，尚未實機驗證。** 本程式需要 `com.apple.developer.healthkit` 權限才能讀心率；AltStore/SideStore 用免費 Apple ID 重新簽名時，有機會把這個 entitlement 剝除（各方回報不一致）。第一次安裝後請實測：開啟程式、允許健康授權、開始運動記錄，看畫面心率是否跳動。

若被剝除（授權畫面不出現、或永遠讀不到心率），備案：
1. **改走 Apple Watch 直讀**：寫一個 watchOS 小程式直接讀手錶心率再經 iPhone 廣播——但免費簽名裝 watch App 更麻煩，不優先。
2. **付費開發者帳號**：US$99/年，entitlement 完整保留，還能用 TestFlight（90 天不用刷新）。
3. **退回付費 App**：AirHRM / Heart Relay 等現成方案（7 天試用後收費）。

另外兩個已知限制：
- 心率更新頻率受 Apple Health 寫入速度影響，通常數秒一筆，不如心率帶即時，但騎車看區間足夠。
- AirPods Pro 3 需 iOS 26 以上才有心率感測；Apple Watch 則無此限制。

## 檔案結構

```
hr-relay/
├── project.yml                  # XcodeGen 專案定義
├── .github/workflows/build.yml  # GitHub Actions：無簽名編譯 + 打包 IPA
├── HRRelay/
│   ├── HRRelayApp.swift
│   ├── ContentView.swift        # 單頁 UI：開始/停止、心率、藍牙狀態
│   ├── HeartRateManager.swift   # HealthKit 讀心率
│   ├── BLEHeartRatePeripheral.swift  # BLE 0x180D/0x2A37 廣播
│   ├── Info.plist               # 健康/藍牙權限說明、背景模式
│   └── HRRelay.entitlements     # HealthKit + 背景傳遞權限
└── README.md
```
