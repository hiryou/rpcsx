#!/usr/bin/env bash

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PACKAGE="net.rpcsx"
FILES_DIR="/data/data/${PACKAGE}/files"
PREFS_PATH="/data/data/${PACKAGE}/shared_prefs/app_prefs.xml"
START_TAG="v20251011-8cfb4e8"
RELEASES_URL="https://api.github.com/repos/RPCSX/rpcsx-build/releases?per_page=30&page=1"
ARCH_LIST="${ARCH_LIST:-armv8-a armv8.1-a}"
MAX_TESTS="${MAX_TESTS:-0}"
WAIT_BEFORE_A_SECONDS=65
TEST_WINDOW_SECONDS=125
BUTTON_A_KEYCODE=96
BUTTON_A_INTERVAL_SECONDS=3
APP_START_WAIT_SECONDS=4
BOOT_TAP_SETTLE_SECONDS=4
FAT_PRINCESS_TEMPLATE="${REPO_ROOT}/_artifacts/fat_princess_tile_template.png"
RESULTS_ROOT="${REPO_ROOT}/_artifacts/release-sweep-$(date -u +%Y%m%dT%H%M%SZ)"
DOWNLOADS_ROOT="${REPO_ROOT}/_artifacts/release-downloads"
RELEASES_JSON="${RESULTS_ROOT}/releases-page1.json"
SUMMARY_TSV="${RESULTS_ROOT}/summary.tsv"
SUMMARY_TXT="${RESULTS_ROOT}/summary.txt"

mkdir -p "${RESULTS_ROOT}" "${DOWNLOADS_ROOT}"

log() {
  printf '[%s] %s\n' "$(date -u +%H:%M:%S)" "$*"
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "missing required command: $1" >&2
    exit 1
  }
}

adb_shell_root() {
  printf '%s\n' "$1" | adb shell su 0 sh
}

screen_capture() {
  local output="$1"
  adb exec-out screencap -p >"${output}"
}

get_release_tags() {
  jq -r --arg start_tag "${START_TAG}" '
    map(.tag_name) as $tags
    | ($tags | index($start_tag)) as $start
    | if $start == null then error("start tag not found") else $tags[$start:][] end
  ' "${RELEASES_JSON}"
}

get_asset_url() {
  local tag="$1"
  local arch="$2"
  jq -r --arg tag "${tag}" --arg name "librpcsx-android-arm64-v8a-${arch}.so" '
    .[] | select(.tag_name == $tag) | .assets[] | select(.name == $name) | .browser_download_url
  ' "${RELEASES_JSON}"
}

ensure_release_json() {
  curl -fsSL "${RELEASES_URL}" >"${RELEASES_JSON}"
}

ensure_device_root() {
  adb root >/dev/null
  adb wait-for-device
  adb_shell_root 'id' >/dev/null
}

backup_stock_libs() {
  local stock
  for stock in \
    "${FILES_DIR}/v20251011-e27926d-armv8-a.so" \
    "${FILES_DIR}/v20251011-e27926d-armv8.1-a.so"
  do
    adb_shell_root "
      if [ -f '${stock}' ] && [ ! -f '${stock}.release-sweep.bak' ]; then
        mv '${stock}' '${stock}.release-sweep.bak'
      fi
    "
  done
}

ensure_remote_lib() {
  local tag="$1"
  local arch="$2"
  local url="$3"
  local remote_lib="${FILES_DIR}/${tag}-${arch}.so"

  if adb_shell_root "[ -f '${remote_lib}' ]"; then
    printf '%s\n' "${remote_lib}"
    return 0
  fi

  local local_tmp="${DOWNLOADS_ROOT}/${tag}-${arch}.so"
  if [ ! -f "${local_tmp}" ]; then
    log "downloading ${tag} ${arch}"
    curl -fL --retry 3 --retry-delay 2 -o "${local_tmp}.part" "${url}"
    mv "${local_tmp}.part" "${local_tmp}"
  fi

  adb push "${local_tmp}" "${remote_lib}" >/dev/null
  printf '%s\n' "${remote_lib}"
}

set_rpcsx_library() {
  local remote_lib="$1"
  local arch="$2"

  adb_shell_root "sed -i 's#<string name=\"rpcsx_library\">[^<]*</string>#<string name=\"rpcsx_library\">${remote_lib}</string>#' '${PREFS_PATH}'"
  adb_shell_root "sed -i 's#<string name=\"rpcsx_installed_arch\">[^<]*</string>#<string name=\"rpcsx_installed_arch\">${arch}</string>#' '${PREFS_PATH}'"
}

launch_rpcsx() {
  adb shell am force-stop "${PACKAGE}" >/dev/null 2>&1 || true
  adb shell monkey -p "${PACKAGE}" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
  sleep "${APP_START_WAIT_SECONDS}"
}

get_pid() {
  adb shell pidof "${PACKAGE}" 2>/dev/null | tr -d '\r' | awk '{print $1}'
}

get_mapped_lib() {
  local pid
  pid="$(get_pid)"
  if [ -z "${pid}" ]; then
    return 1
  fi

  adb_shell_root "cat /proc/${pid}/maps" | rg -m1 '/data/data/net\.rpcsx/files/.*\.so' || true
}

clear_logcat() {
  adb logcat -c >/dev/null 2>&1 || true
}

start_logcat() {
  local logfile="$1"
  adb logcat -v time >"${logfile}" 2>&1 &
  printf '%s\n' "$!"
}

stop_logcat() {
  local pid="$1"
  kill "${pid}" >/dev/null 2>&1 || true
  wait "${pid}" 2>/dev/null || true
}

press_controller_a() {
  adb_shell_root '
sendevent /dev/input/event5 4 4 589825
sendevent /dev/input/event5 1 304 1
sendevent /dev/input/event5 0 0 0
sendevent /dev/input/event5 4 4 589825
sendevent /dev/input/event5 1 304 0
sendevent /dev/input/event5 0 0 0
'
}

locate_fat_princess_tap() {
  local screenshot="$1"
  python3 "${REPO_ROOT}/tools/find_fat_princess_slot.py" "${screenshot}" "${FAT_PRINCESS_TEMPLATE}"
}

boot_fat_princess() {
  local run_dir="$1"
  local slot_index tap_x tap_y score

  screen_capture "${run_dir}/library.png"
  read -r slot_index tap_x tap_y score < <(locate_fat_princess_tap "${run_dir}/library.png")
  printf 'slot=%s\ntap_x=%s\ntap_y=%s\nscore=%s\n' "${slot_index}" "${tap_x}" "${tap_y}" "${score}" >"${run_dir}/launch-target.txt"

  adb shell input tap "${tap_x}" "${tap_y}"
  sleep "${BOOT_TAP_SETTLE_SECONDS}"
}

run_game_trial() {
  local run_dir="$1"
  local logcat_pid="$2"
  local status="no-crash-detected"
  local signature=""
  local elapsed=0
  local next_a_at="${WAIT_BEFORE_A_SECONDS}"

  while [ "${elapsed}" -lt "${TEST_WINDOW_SECONDS}" ]; do
    if [ "${elapsed}" -ge "${next_a_at}" ]; then
      press_controller_a >/dev/null 2>&1 || true
      next_a_at=$((next_a_at + BUTTON_A_INTERVAL_SECONDS))
    fi

    if rg -q 'Segfault reading location|Fatal signal 11|exited due to signal 11|SIGSEGV' "${run_dir}/logcat.txt"; then
      status="crash"
      signature="$(rg -m1 'Segfault reading location|Fatal signal 11|exited due to signal 11|SIGSEGV' "${run_dir}/logcat.txt" || true)"
      break
    fi

    sleep 1
    elapsed=$((elapsed + 1))
  done

  stop_logcat "${logcat_pid}"
  screen_capture "${run_dir}/final.png"

  if [ -z "${signature}" ]; then
    signature="$(rg -m1 'Segfault reading location|Fatal signal 11|exited due to signal 11|SIGSEGV' "${run_dir}/logcat.txt" || true)"
  fi

  printf '%s\n' "${status}" >"${run_dir}/status.txt"
  printf '%s\n' "${signature}" >"${run_dir}/signature.txt"
}

write_summary_header() {
  printf 'tag\tarch\tasset_url\tremote_lib\tmapped_lib\tstatus\tsignature\trun_dir\n' >"${SUMMARY_TSV}"
}

main() {
  require_cmd adb
  require_cmd curl
  require_cmd jq
  require_cmd rg
  require_cmd python3

  if [ ! -f "${FAT_PRINCESS_TEMPLATE}" ]; then
    echo "missing Fat Princess template: ${FAT_PRINCESS_TEMPLATE}" >&2
    exit 1
  fi

  ensure_release_json
  ensure_device_root
  backup_stock_libs
  write_summary_header

  local tag arch url remote_lib run_name run_dir mapped_lib logcat_pid outcome status signature test_count=0
  local release_tags arch_values old_ifs
  old_ifs="${IFS}"
  IFS=$'\n' release_tags=($(get_release_tags))
  IFS=' ' read -r -a arch_values <<< "${ARCH_LIST}"
  IFS="${old_ifs}"

  for tag in "${release_tags[@]}"; do
    for arch in "${arch_values[@]}"; do
      if [ "${MAX_TESTS}" -gt 0 ] && [ "${test_count}" -ge "${MAX_TESTS}" ]; then
        break 2
      fi

      url="$(get_asset_url "${tag}" "${arch}")"
      if [ -z "${url}" ] || [ "${url}" = "null" ]; then
        log "skipping ${tag} ${arch}: asset url missing"
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
          "${tag}" "${arch}" "" "" "" "missing-asset" "" "" >>"${SUMMARY_TSV}"
        continue
      fi

      remote_lib="$(ensure_remote_lib "${tag}" "${arch}" "${url}")"
      set_rpcsx_library "${remote_lib}" "${arch}"
      launch_rpcsx

      run_name="${tag}-${arch}"
      run_dir="${RESULTS_ROOT}/${run_name}"
      mkdir -p "${run_dir}"
      printf '%s\n' "${url}" >"${run_dir}/asset-url.txt"
      printf '%s\n' "${remote_lib}" >"${run_dir}/remote-lib.txt"

      mapped_lib="$(get_mapped_lib || true)"
      printf '%s\n' "${mapped_lib}" >"${run_dir}/mapped-lib.txt"

      clear_logcat
      logcat_pid="$(start_logcat "${run_dir}/logcat.txt")"
      boot_fat_princess "${run_dir}"
      run_game_trial "${run_dir}" "${logcat_pid}"
      status="$(cat "${run_dir}/status.txt")"
      signature="$(cat "${run_dir}/signature.txt")"

      printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "${tag}" "${arch}" "${url}" "${remote_lib}" "${mapped_lib}" "${status}" "${signature}" "${run_dir}" \
        >>"${SUMMARY_TSV}"

      log "tested ${tag} ${arch}: ${status}"
      test_count=$((test_count + 1))
    done
  done

  {
    echo "results_root=${RESULTS_ROOT}"
    echo "summary_tsv=${SUMMARY_TSV}"
    echo
    column -t -s $'\t' "${SUMMARY_TSV}" || cat "${SUMMARY_TSV}"
  } >"${SUMMARY_TXT}"

  cat "${SUMMARY_TXT}"
}

main "$@"
