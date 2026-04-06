# Wi-Fi Watchdog for macOS

定期檢查 Wi-Fi 健康狀態，異常時自動重新連線，並記錄恢復結果。

## 功能

- 確認是否取得 IP
- ping 指定主機確認網路可用
- 異常時自動關閉 / 重開 Wi-Fi 並重新連線
- 若有設定 SSID，恢復時會明確連回指定 AP
- 以**閘道 IP 比對**確認是否連回同一台 AP（因應 macOS 15 無法直接讀取 SSID 的限制）
- 每輪最多 retry 3 次（可設定）
- 異常與恢復結果寫入 log
- 可安裝成 LaunchAgent 背景服務

## 檔案

| 檔案 | 說明 |
|------|------|
| `wifi_watchdog.sh` | 主程式 |
| `config.env` | 設定檔（執行 config 後產生，不進版控）|
| `logs/wifi_watchdog.log` | 事件 log |
| `logs/last_known_gateway.txt` | 上次健康狀態的閘道 IP（自動產生）|

## 快速開始

```bash
chmod +x wifi_watchdog.sh
./wifi_watchdog.sh
```

進入互動 menu：

1. **顯示目前設定** — 確認 device / SSID / 週期等
2. **編輯設定** — 設定 Wi-Fi 裝置名稱、目標 SSID、檢查週期等
3. **立即執行一次檢查** — 手動測試
4. **啟動背景服務** — 安裝 LaunchAgent 自動定期執行
5. **停止背景服務** — 移除 LaunchAgent
6. **查看服務狀態**
7. **查看最近 log**

## 直接指令

```bash
./wifi_watchdog.sh config      # 編輯設定
./wifi_watchdog.sh run-once    # 執行一次檢查
./wifi_watchdog.sh start       # 啟動背景服務
./wifi_watchdog.sh stop        # 停止背景服務
./wifi_watchdog.sh status      # 查看服務狀態
./wifi_watchdog.sh logs        # 查看最近 log
```

## 設定項目

| 設定 | 預設值 | 說明 |
|------|--------|------|
| `WIFI_DEVICE` | 自動偵測 | Wi-Fi 介面名稱（例如 `en1`）|
| `WIFI_SSID` | 空 | 目標 SSID，設定後恢復時會明確連回此 AP |
| `CHECK_INTERVAL_MINUTES` | `10` | 背景服務檢查週期（分鐘）|
| `RETRY_COUNT` | `3` | 每輪最多重試次數 |
| `WAIT_AFTER_TOGGLE_SECONDS` | `8` | Wi-Fi 開關後等待秒數 |
| `WAIT_FOR_CONNECT_SECONDS` | `15` | 連線後等待確認秒數 |
| `TARGET_HOST` | `1.1.1.1` | ping 健康檢查目標 |
| `PING_COUNT` | `2` | 每次 ping 次數 |
| `PING_TIMEOUT` | `2` | ping 等待秒數 |

## 注意事項

- **macOS 15 限制**：`networksetup -getairportnetwork` 在 macOS 15 無法正確回傳 SSID，腳本改以閘道 IP 比對來確認是否連回同一 AP。
- 若目標 SSID 需要輸入密碼，請先手動在 macOS 連過一次，讓密碼存入 Keychain，之後才能自動重連。
- Wi-Fi 裝置名稱請以 menu「顯示目前設定」的偵測結果為準（不一定是 `en0`）。
