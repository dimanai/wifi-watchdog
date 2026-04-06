# Wi-Fi Watchdog for macOS

這個 shell script 會定期檢查 Wi-Fi 健康狀態：

- 檢查目前是否連到指定 SSID
- 檢查是否取得 IP
- ping 指定主機確認網路可用
- 異常時自動關閉/重開 Wi-Fi
- 嘗試重新連回指定 SSID
- 每輪最多 retry 3 次（可設定）
- 異常與恢復結果都會寫入 log
- 可安裝成 LaunchAgent 背景服務

## 檔案

- `wifi_watchdog.sh`：主程式
- `config.env`：設定檔（執行 menu 後產生）
- `logs/wifi_watchdog.log`：log 檔

## 使用方式

```bash
cd /Users/claw/.openclaw/workspace/wifi-watchdog
chmod +x wifi_watchdog.sh
./wifi_watchdog.sh
```

進入 menu 後可：

1. 設定 Wi-Fi device / SSID / 週期
2. 立即執行一次檢查
3. 啟動背景服務
4. 查看 log

## 直接指令

```bash
./wifi_watchdog.sh config
./wifi_watchdog.sh run-once
./wifi_watchdog.sh start
./wifi_watchdog.sh stop
./wifi_watchdog.sh status
./wifi_watchdog.sh logs
```

## 注意

- `networksetup -setairportnetwork` 若目標 Wi-Fi 已存過密碼，通常可直接重連。
- 若目標 SSID 需要首次輸入密碼，請先手動在 macOS 連過一次。
- 一般 Wi-Fi 裝置通常是 `en0`，但請以 menu 偵測結果為準。
