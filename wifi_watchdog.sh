#!/bin/zsh
set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CONFIG_FILE="$SCRIPT_DIR/config.env"
LAUNCH_AGENT_PLIST="$HOME/Library/LaunchAgents/com.diman.wifiwatchdog.plist"
LOG_DIR="$SCRIPT_DIR/logs"
LOG_FILE="$LOG_DIR/wifi_watchdog.log"

mkdir -p "$LOG_DIR"

DEFAULT_CHECK_INTERVAL_MINUTES=10
DEFAULT_RETRY_COUNT=3
DEFAULT_WAIT_AFTER_TOGGLE_SECONDS=8
DEFAULT_WAIT_FOR_CONNECT_SECONDS=15
DEFAULT_WIFI_DEVICE=""
DEFAULT_WIFI_SSID=""
DEFAULT_TARGET_HOST="1.1.1.1"
DEFAULT_PING_COUNT=2
DEFAULT_PING_TIMEOUT=2

load_config() {
  if [[ -f "$CONFIG_FILE" ]]; then
    source "$CONFIG_FILE"
  fi

  CHECK_INTERVAL_MINUTES="${CHECK_INTERVAL_MINUTES:-$DEFAULT_CHECK_INTERVAL_MINUTES}"
  RETRY_COUNT="${RETRY_COUNT:-$DEFAULT_RETRY_COUNT}"
  WAIT_AFTER_TOGGLE_SECONDS="${WAIT_AFTER_TOGGLE_SECONDS:-$DEFAULT_WAIT_AFTER_TOGGLE_SECONDS}"
  WAIT_FOR_CONNECT_SECONDS="${WAIT_FOR_CONNECT_SECONDS:-$DEFAULT_WAIT_FOR_CONNECT_SECONDS}"
  WIFI_DEVICE="${WIFI_DEVICE:-$DEFAULT_WIFI_DEVICE}"
  WIFI_SSID="${WIFI_SSID:-$DEFAULT_WIFI_SSID}"
  TARGET_HOST="${TARGET_HOST:-$DEFAULT_TARGET_HOST}"
  PING_COUNT="${PING_COUNT:-$DEFAULT_PING_COUNT}"
  PING_TIMEOUT="${PING_TIMEOUT:-$DEFAULT_PING_TIMEOUT}"
}

save_config() {
  cat > "$CONFIG_FILE" <<EOF_CONF
CHECK_INTERVAL_MINUTES="$CHECK_INTERVAL_MINUTES"
RETRY_COUNT="$RETRY_COUNT"
WAIT_AFTER_TOGGLE_SECONDS="$WAIT_AFTER_TOGGLE_SECONDS"
WAIT_FOR_CONNECT_SECONDS="$WAIT_FOR_CONNECT_SECONDS"
WIFI_DEVICE="$WIFI_DEVICE"
WIFI_SSID="$WIFI_SSID"
TARGET_HOST="$TARGET_HOST"
PING_COUNT="$PING_COUNT"
PING_TIMEOUT="$PING_TIMEOUT"
EOF_CONF
}

log_msg() {
  local level="$1"
  shift
  local msg
  msg="$(printf '%s [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$level" "$*")"
  printf '%s\n' "$msg" >> "$LOG_FILE"
  [[ -t 1 ]] && printf '%s\n' "$msg"
}

list_wifi_devices() {
  networksetup -listallhardwareports | awk '
    BEGIN { device=""; port="" }
    /^Hardware Port: / { port=substr($0, 16) }
    /^Device: / {
      device=substr($0, 9)
      if (port ~ /Wi-Fi|AirPort/) {
        printf "%s (%s)\n", device, port
      }
    }
  '
}

auto_detect_wifi_device() {
  local detected
  detected="$(list_wifi_devices | head -n 1 | awk '{print $1}')"
  printf '%s' "$detected"
}

wifi_power_on() {
  networksetup -setairportpower "$WIFI_DEVICE" on >/dev/null 2>&1
}

wifi_power_off() {
  networksetup -setairportpower "$WIFI_DEVICE" off >/dev/null 2>&1
}

connect_wifi() {
  networksetup -setairportnetwork "$WIFI_DEVICE" "$WIFI_SSID" >/dev/null 2>&1
}

current_wifi_ssid() {
  local line
  line="$(networksetup -getairportnetwork "$WIFI_DEVICE" 2>/dev/null)"
  if [[ "$line" == Current\ Wi-Fi\ Network:* ]]; then
    printf '%s' "${line#Current Wi-Fi Network: }"
  else
    printf ''
  fi
}

wifi_ip_ready() {
  local ip
  ip="$(ipconfig getifaddr "$WIFI_DEVICE" 2>/dev/null || true)"
  [[ -n "$ip" ]]
}

get_gateway() {
  route -n get default 2>/dev/null | awk '/gateway:/ {print $2}'
}

save_gateway_state() {
  local gw
  gw="$(get_gateway)"
  [[ -n "$gw" ]] && printf '%s' "$gw" > "$LOG_DIR/last_known_gateway.txt"
}

load_gateway_state() {
  cat "$LOG_DIR/last_known_gateway.txt" 2>/dev/null || printf ''
}

ping_ok() {
  ping -c "$PING_COUNT" -W "$((PING_TIMEOUT * 1000))" "$TARGET_HOST" >/dev/null 2>&1
}

wifi_healthy() {
  local current_ssid
  current_ssid="$(current_wifi_ssid)"

  # macOS 15+ restricts SSID access; if we can't read it, skip SSID check
  if [[ -n "$current_ssid" ]]; then
    if [[ -n "$WIFI_SSID" && "$current_ssid" != "$WIFI_SSID" ]]; then
      return 1
    fi
  fi

  wifi_ip_ready || return 1
  ping_ok || return 1
  return 0
}

recover_wifi() {
  local attempt saved_gw
  saved_gw="$(load_gateway_state)"

  for ((attempt=1; attempt<=RETRY_COUNT; attempt++)); do
    log_msg "WARN" "Wi-Fi 異常，開始第 $attempt 次恢復。"
    wifi_power_off
    sleep "$WAIT_AFTER_TOGGLE_SECONDS"
    wifi_power_on
    sleep "$WAIT_AFTER_TOGGLE_SECONDS"

    if [[ -n "$WIFI_SSID" ]]; then
      log_msg "INFO" "嘗試連接 SSID: $WIFI_SSID"
      connect_wifi
    fi

    sleep "$WAIT_FOR_CONNECT_SECONDS"

    if wifi_healthy; then
      local ip gw gw_note
      ip="$(ipconfig getifaddr "$WIFI_DEVICE" 2>/dev/null)"
      gw="$(get_gateway)"
      if [[ -n "$saved_gw" && "$gw" == "$saved_gw" ]]; then
        gw_note="閘道 $gw 一致，確認為同一 AP"
      elif [[ -n "$saved_gw" ]]; then
        gw_note="閘道不同 (原 $saved_gw → 現 $gw)，可能連到不同 AP"
      else
        gw_note="閘道: ${gw:-未知}"
      fi
      log_msg "INFO" "Wi-Fi 已恢復，IP: ${ip:-未知}，$gw_note"
      return 0
    fi

    log_msg "ERROR" "第 $attempt 次恢復失敗"
  done

  log_msg "ERROR" "本輪檢查恢復失敗，等待下一個檢查週期。"
  return 1
}

run_check_once() {
  load_config

  if [[ -z "$WIFI_DEVICE" ]]; then
    WIFI_DEVICE="$(auto_detect_wifi_device)"
  fi

  if [[ -z "$WIFI_DEVICE" ]]; then
    log_msg "ERROR" "找不到 Wi-Fi 裝置，請先設定 WIFI_DEVICE。"
    return 1
  fi

  if wifi_healthy; then
    save_gateway_state
    return 0
  fi

  log_msg "WARN" "偵測到 Wi-Fi 異常，TARGET_HOST=$TARGET_HOST"
  recover_wifi
}

show_config() {
  load_config
  cat <<EOF_SHOW
目前設定：
  CONFIG_FILE: $CONFIG_FILE
  WIFI_DEVICE: ${WIFI_DEVICE:-<未設定>}
  WIFI_SSID: ${WIFI_SSID:-<未設定>}
  CHECK_INTERVAL_MINUTES: $CHECK_INTERVAL_MINUTES
  RETRY_COUNT: $RETRY_COUNT
  WAIT_AFTER_TOGGLE_SECONDS: $WAIT_AFTER_TOGGLE_SECONDS
  WAIT_FOR_CONNECT_SECONDS: $WAIT_FOR_CONNECT_SECONDS
  TARGET_HOST: $TARGET_HOST
  PING_COUNT: $PING_COUNT
  PING_TIMEOUT: $PING_TIMEOUT
  LOG_FILE: $LOG_FILE
  LAUNCH_AGENT_PLIST: $LAUNCH_AGENT_PLIST
EOF_SHOW
}

prompt_with_default() {
  local prompt="$1"
  local default_value="$2"
  local input
  read "input?$prompt [$default_value]: "
  if [[ -z "$input" ]]; then
    printf '%s' "$default_value"
  else
    printf '%s' "$input"
  fi
}

configure_menu() {
  load_config
  local detected_device
  detected_device="$(auto_detect_wifi_device)"

  echo "可用 Wi-Fi 裝置："
  list_wifi_devices | sed 's/^/  - /'
  echo

  WIFI_DEVICE="$(prompt_with_default 'Wi-Fi device (例如 en0)' "${WIFI_DEVICE:-$detected_device}")"
  WIFI_SSID="$(prompt_with_default '目標 Wi-Fi SSID' "$WIFI_SSID")"
  CHECK_INTERVAL_MINUTES="$(prompt_with_default '檢查週期（分鐘）' "$CHECK_INTERVAL_MINUTES")"
  RETRY_COUNT="$(prompt_with_default '重試次數' "$RETRY_COUNT")"
  WAIT_AFTER_TOGGLE_SECONDS="$(prompt_with_default 'Wi-Fi 開關後等待秒數' "$WAIT_AFTER_TOGGLE_SECONDS")"
  WAIT_FOR_CONNECT_SECONDS="$(prompt_with_default '連線後確認等待秒數' "$WAIT_FOR_CONNECT_SECONDS")"
  TARGET_HOST="$(prompt_with_default '健康檢查目標主機（ping）' "$TARGET_HOST")"
  PING_COUNT="$(prompt_with_default '每次 ping 次數' "$PING_COUNT")"
  PING_TIMEOUT="$(prompt_with_default 'ping timeout 秒數' "$PING_TIMEOUT")"

  save_config
  echo
  echo "設定已儲存到: $CONFIG_FILE"
}

write_launch_agent() {
  load_config
  local interval_seconds=$((CHECK_INTERVAL_MINUTES * 60))

  cat > "$LAUNCH_AGENT_PLIST" <<EOF_PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.diman.wifiwatchdog</string>
  <key>ProgramArguments</key>
  <array>
    <string>$SCRIPT_DIR/wifi_watchdog.sh</string>
    <string>run-once</string>
  </array>
  <key>StartInterval</key>
  <integer>$interval_seconds</integer>
  <key>RunAtLoad</key>
  <true/>
  <key>StandardOutPath</key>
  <string>/dev/null</string>
  <key>StandardErrorPath</key>
  <string>/dev/null</string>
  <key>WorkingDirectory</key>
  <string>$SCRIPT_DIR</string>
</dict>
</plist>
EOF_PLIST

  echo "已寫入 LaunchAgent: $LAUNCH_AGENT_PLIST"
}

start_service() {
  write_launch_agent
  launchctl unload "$LAUNCH_AGENT_PLIST" >/dev/null 2>&1 || true
  launchctl load "$LAUNCH_AGENT_PLIST"
  echo "Wi-Fi watchdog 服務已啟動。"
}

stop_service() {
  launchctl unload "$LAUNCH_AGENT_PLIST" >/dev/null 2>&1 || true
  rm -f "$LAUNCH_AGENT_PLIST"
  echo "Wi-Fi watchdog 服務已停止，plist 已移除。"
}

service_status() {
  if launchctl list | grep -q 'com.diman.wifiwatchdog'; then
    echo "服務狀態：執行中"
  else
    echo "服務狀態：未執行"
  fi
}

show_logs() {
  tail -n 50 "$LOG_FILE" 2>/dev/null || echo "目前沒有 log。"
}

main_menu() {
  while true; do
    echo
    echo "==== Wi-Fi Watchdog Menu ===="
    echo "1) 顯示目前設定"
    echo "2) 編輯設定"
    echo "3) 立即執行一次檢查"
    echo "4) 啟動背景服務"
    echo "5) 停止背景服務"
    echo "6) 查看服務狀態"
    echo "7) 查看最近 log"
    echo "0) 離開"
    read "choice?請選擇: "

    case "$choice" in
      1) show_config ;;
      2) configure_menu ;;
      3) run_check_once ;;
      4) start_service ;;
      5) stop_service ;;
      6) service_status ;;
      7) show_logs ;;
      0) exit 0 ;;
      *) echo "無效選項" ;;
    esac
  done
}

case "${1:-menu}" in
  menu) main_menu ;;
  config) configure_menu ;;
  run-once) run_check_once ;;
  start) start_service ;;
  stop) stop_service ;;
  status) service_status ;;
  logs) show_logs ;;
  *)
    echo "用法: $0 [menu|config|run-once|start|stop|status|logs]"
    exit 1
    ;;
esac
