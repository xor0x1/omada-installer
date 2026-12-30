#!/bin/bash
#title           :install-omada-controller.sh
#description     :Installer for TP-Link Omada Software Controller (.deb only, author-style parsing)
#supported       :Ubuntu 20.04 (focal), 22.04 (jammy), 24.04 (noble), 24.10 (oracular*), 25.04 (plucky*), Debian 12 (bookworm)
#author          :xor0x1
#updated         :2026-06-16

set -Eeuo pipefail
IFS=$'\n\t'

log()  { printf "\033[1;32m[+]\033[0m %s\n" "$*"; }
info() { printf "\033[0;36m[~]\033[0m %s\n" "$*"; }
warn() { printf "\033[1;33m[!]\033[0m %s\n" "$*"; }
die()  { printf "\033[1;31m[✗]\033[0m %s\n" "$*" >&2; exit 1; }
trap 'warn "Произошла ошибка. Проверьте сообщения выше."' ERR

# Чтобы никакие алиасы/функции curl не мешали
unalias curl 2>/dev/null || true
unset -f curl 2>/dev/null || true
CURL() { command curl "$@"; }
UA="${UA:-Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/125 Safari/537.36}"

usage() {
  cat <<'USAGE'
Установщик Omada Controller (.deb только).

Опции:
  --omada-url URL         Прямая ссылка на .deb Omada (если указана — парсинг не используется)
  --omada-sha256 SHA      SHA256 для целевого .deb (опционально)
  --ufw-allow-cidr CIDR   Разрешить доступ к 8043 только из CIDR (например 192.168.0.0/16)
  --help                  Показать помощь
USAGE
}

OMADA_URL=""; OMADA_SHA=""; UFW_CIDR=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --omada-url)        OMADA_URL="${2:-}"; shift 2 ;;
    --omada-sha256)     OMADA_SHA="${2:-}"; shift 2 ;;
    --ufw-allow-cidr)   UFW_CIDR="${2:-}"; shift 2 ;;
    -h|--help)          usage; exit 0 ;;
    *)                  die "Неизвестный аргумент: $1 (см. --help)";;
  esac
done

echo -e "\n=== TP-Link Omada Controller — установка/обновление ===\n"

# ---- проверки окружения ----
[[ "$(id -u)" -eq 0 ]] || die "Нужны права root. Запустите: sudo bash $0 [опции]"
[[ -r /etc/os-release ]] || die "Не могу прочитать /etc/os-release"
. /etc/os-release
case "${VERSION_CODENAME:-}" in
  focal|jammy|noble|oracular|plucky) OS_CODENAME="$VERSION_CODENAME" ;;
  bookworm) OS_CODENAME="$VERSION_CODENAME" ;;
  *) die "Поддерживаются Ubuntu 20.04/22.04/24.04/24.10/25.04 и Debian 12 (bookworm)";;
esac
ARCH="$(dpkg --print-architecture)"  # amd64|arm64
info "Обнаружена ${PRETTY_NAME:-$ID $VERSION_ID} ($OS_CODENAME), arch=$ARCH"

export DEBIAN_FRONTEND=noninteractive

# ---- хелперы версий ----
# Извлечь версию из имени .deb (например ..._v6.1.0.19_linux_x64... -> 6.1.0.19)
ver_from_url() {
  printf '%s' "$1" | grep -oP '_v\K[0-9]+(\.[0-9]+)*' | head -n1
}
# Установленная версия Omada (только числовая часть)
get_installed_omada_version() {
  { dpkg-query -W -f='${Version}' omadac 2>/dev/null \
      || dpkg -l 2>/dev/null | awk 'tolower($2) ~ /omada/ {print $3; exit}'; } \
    | grep -oP '^[0-9]+(\.[0-9]+)*' | head -n1 || true
}

# ---- Проверка существующей установки ----
OMADA_INSTALLED=0
if [[ -d "/opt/tplink/EAPController" ]] || dpkg -l | grep -qi 'omada'; then
  OMADA_INSTALLED=1
  info "Обнаружена существующая установка Omada — режим обновления"
fi
INSTALLED_VER="$(get_installed_omada_version)"
[[ -n "$INSTALLED_VER" ]] && info "Установленная версия: $INSTALLED_VER"

# ---- deps ----
log "Устанавливаю зависимости"
apt-get update -qq
apt-get install -yq --no-install-recommends \
  ca-certificates gnupg curl jq lsb-release apt-transport-https \
  coreutils grep sed gawk

# ---- MongoDB 8.0 (только для новой установки) ----
if [[ "$OMADA_INSTALLED" -eq 0 ]]; then
  # Проверка AVX нужна только при установке MongoDB
  lscpu | grep -iq 'avx' || die "CPU без AVX. MongoDB 5.0+/8.0 требует AVX."

  MONGO_REPO_CODENAME="$OS_CODENAME"
  MONGO_REPO_DISTRO="ubuntu"
  MONGO_REPO_COMP="multiverse"
  if [[ "$ID" == "debian" ]]; then
    MONGO_REPO_DISTRO="debian"
    MONGO_REPO_COMP="main"
  elif [[ "$OS_CODENAME" == "oracular" || "$OS_CODENAME" == "plucky" ]]; then
    warn "MongoDB 8.0 для Ubuntu $VERSION_ID отсутствует; использую репозиторий noble (24.04) как фоллбэк."
    MONGO_REPO_CODENAME="noble"
  fi

  log "Добавляю репозиторий MongoDB 8.0"
  CURL -fsSL --proto '=https' --tlsv1.2 https://www.mongodb.org/static/pgp/server-8.0.asc \
    | gpg --dearmor -o /usr/share/keyrings/mongodb-server-8.0.gpg
  echo "deb [arch=amd64,arm64 signed-by=/usr/share/keyrings/mongodb-server-8.0.gpg] https://repo.mongodb.org/apt/${MONGO_REPO_DISTRO} ${MONGO_REPO_CODENAME}/mongodb-org/8.0 ${MONGO_REPO_COMP}" \
    > /etc/apt/sources.list.d/mongodb-org-8.0.list
  cat >/etc/apt/preferences.d/mongodb-org-8.0.pref <<'PREF'
Package: mongodb-org*
Pin: version 8.0*
Pin-Priority: 1001
PREF

  apt-get update -qq

  # Удаляем старые пакеты MongoDB из репо дистрибутива (конфликтуют с официальными)
  if dpkg -l | grep -qE 'mongodb-server|mongo-tools'; then
    log "Удаляю старые пакеты MongoDB (конфликт с официальным репо)"
    systemctl stop mongodb 2>/dev/null || true
    systemctl stop mongod 2>/dev/null || true
    dpkg --remove --force-remove-reinstreq mongodb-server-core mongodb-server mongodb-clients mongo-tools mongodb 2>/dev/null || true
    apt-get remove -y --purge 'mongodb*' 'mongo-tools*' 2>/dev/null || true
    apt-get autoremove -y
    dpkg --configure -a
    apt-get install -f -y
  fi

  # Java: Debian 12 в основном репо имеет openjdk-17, Ubuntu — openjdk-21
  if [[ "$ID" == "debian" ]]; then
    JRE_PKG="openjdk-17-jre-headless"
  else
    JRE_PKG="openjdk-21-jre-headless"
  fi
  apt-get install -y -o Dpkg::Options::="--force-overwrite" mongodb-org "$JRE_PKG" jsvc

  # bindIp safety
  if [[ -f /etc/mongod.conf ]]; then
    if grep -qE '^\s*bindIp\s*:' /etc/mongod.conf; then
      sed -E -i 's/^\s*bindIp\s*:\s*.*/  bindIp: 127.0.0.1/' /etc/mongod.conf || true
    else
      awk '1; END{print "net:\n  bindIp: 127.0.0.1"}' /etc/mongod.conf > /etc/mongod.conf.new && mv /etc/mongod.conf.new /etc/mongod.conf
    fi
  fi
  systemctl enable --now mongod
else
  info "MongoDB уже настроен, пропускаю установку"
fi

# ---- Получение ссылок Omada ----
DL_PAGE="https://support.omadanetworks.com/us/download/software/omada-controller/"
case "$ARCH" in
  amd64) ARCH_PATTERN="linux_x64" ;;
  arm64) ARCH_PATTERN="linux_arm64" ;;
  *) die "Неподдерживаемая архитектура: $ARCH" ;;
esac
PACKAGE_URLS=""

load_package_urls() {
  if [[ -n "$PACKAGE_URLS" ]]; then
    return 0
  fi

  log "Парсинг ссылок Omada"
  local html
  html="$(CURL -fsSL --compressed -A "$UA" "$DL_PAGE" 2>/dev/null || true)"
  PACKAGE_URLS="$(printf '%s' "$html" \
    | grep -oP 'https://static\.tp-link\.com/[^"'"'"' )]*'"${ARCH_PATTERN}"'[^"'"'"' )]*\.deb' \
    | sort -u || true)"
  [[ -n "$PACKAGE_URLS" ]] || die "Не удалось найти .deb ссылки на странице загрузок. Укажите URL вручную: --omada-url <URL>"
}

latest_url_for_release() {
  local release="${1:-}"
  printf '%s\n' "$PACKAGE_URLS" \
    | awk -v release="$release" '{ v=$0; sub(/.*_v/,"",v); sub(/_.*/,"",v); if (release == "" || index(v, release ".") == 1) print v"\t"$0 }' \
    | sort -V \
    | tail -n1 \
    | cut -f2-
}

if [[ -n "$OMADA_URL" ]]; then
  info "Использую заданный URL Omada (.deb)"
  [[ "$OMADA_URL" =~ \.deb($|\?) ]] || die "Ожидался .deb: $OMADA_URL"
  DL_URL="$OMADA_URL"
else
  load_package_urls
  DL_URL="$(latest_url_for_release)"
  [[ -n "$DL_URL" ]] || die "Не удалось выбрать актуальную версию Omada"
fi

TARGET_VER="$(ver_from_url "$DL_URL")"
if [[ "$OMADA_INSTALLED" -eq 1 && -z "$TARGET_VER" ]]; then
  die "Не удалось определить версию пакета. Используйте URL с версией в формате _vX.Y.Z"
fi

if [[ -z "$OMADA_URL" && -n "$INSTALLED_VER" && -n "$TARGET_VER" ]]; then
  if [[ "$TARGET_VER" == "$INSTALLED_VER" ]]; then
    info "Установлена актуальная версия $INSTALLED_VER — переустановка того же пакета."
  elif dpkg --compare-versions "$TARGET_VER" lt "$INSTALLED_VER"; then
    die "Найденная версия $TARGET_VER старше установленной $INSTALLED_VER (даунгрейд). Укажите URL вручную: --omada-url <URL>"
  else
    info "Доступно обновление: $INSTALLED_VER -> $TARGET_VER"
  fi
fi

INTERMEDIATE_URL=""
if [[ "$OMADA_INSTALLED" -eq 1 && "$TARGET_VER" =~ ^6\.4(\.|$) ]]; then
  [[ -n "$INSTALLED_VER" ]] || die "Для обновления до 6.4 нужно определить установленную версию Omada"
  if dpkg --compare-versions "$INSTALLED_VER" lt "6.3"; then
    load_package_urls
    INTERMEDIATE_URL="$(latest_url_for_release "6.3")"
    [[ -n "$INTERMEDIATE_URL" ]] || die "Не удалось найти промежуточную версию Omada 6.3 на странице загрузок"
    INTERMEDIATE_VER="$(ver_from_url "$INTERMEDIATE_URL")"
    info "Для перехода с $INSTALLED_VER на $TARGET_VER сначала будет установлена Omada $INTERMEDIATE_VER"
  fi
fi

install_omada_package() {
  local url="$1"
  local expected_sha="$2"
  local file="/tmp/$(basename "${url%%\?*}")"
  local down_sha backup_file

  log "Скачиваю пакет: $url"
  CURL -fL --retry 3 --connect-timeout 10 --max-time 600 \
       --compressed -A "$UA" -o "$file" "$url"
  info "Сохранено: $file"

  if [[ -n "$expected_sha" ]]; then
    log "Проверяю SHA256"
    down_sha="$(sha256sum "$file" | awk '{print $1}')"
    [[ "$down_sha" == "$expected_sha" ]] || die "Несовпадение SHA256 (ожидалось $expected_sha, получено $down_sha)"
  fi

  OMADA_DATA="/opt/tplink/EAPController/data"
  if [[ -d "$OMADA_DATA" ]]; then
    BACKUP_DIR="/var/backups/omada"
    mkdir -p "$BACKUP_DIR"
    backup_file="$(mktemp "$BACKUP_DIR/omada-backup-$(date +%Y%m%d-%H%M%S)-XXXXXX.tar.gz")"
    log "Создаю бэкап перед установкой: $backup_file"

    if systemctl is-active --quiet tpeap 2>/dev/null; then
      systemctl stop tpeap
    fi

    tar -czf "$backup_file" -C /opt/tplink/EAPController data 2>/dev/null || die "Не удалось создать бэкап; установка остановлена"
    info "Бэкап сохранён: $(du -h "$backup_file" | cut -f1)"
    ls -t "$BACKUP_DIR"/omada-backup-*.tar.gz 2>/dev/null | tail -n +6 | xargs -r rm -f
  fi

  log "Устанавливаю Omada (.deb)"
  apt-get install -y "$file"
}

enable_omada_service() {
  local svc
  svc="$(systemctl list-unit-files | awk '/(omada|tpeap).*service/ {print $1; exit}')"
  [[ -n "$svc" ]] || die "Сервис Omada не найден после установки"
  systemctl enable --now "$svc"
}

wait_for_omada() {
  local version="$1"
  local deadline=$((SECONDS + 600))
  info "Жду полного запуска Omada $version (до 10 минут)"
  while (( SECONDS < deadline )); do
    if CURL -kfsS --connect-timeout 5 --max-time 10 https://127.0.0.1:8043/api/info >/dev/null 2>&1; then
      log "Omada $version запущена"
      return 0
    fi
    sleep 10
  done
  die "Omada $version не запустилась за 10 минут; целевая версия не устанавливалась"
}

if [[ -n "$INTERMEDIATE_URL" ]]; then
  log "Этап 1/2: установка промежуточной версии $INTERMEDIATE_VER"
  install_omada_package "$INTERMEDIATE_URL" ""
  enable_omada_service
  INSTALLED_VER="$(get_installed_omada_version)"
  [[ "$INSTALLED_VER" =~ ^6\.3(\.|$) ]] || die "После промежуточного этапа обнаружена версия ${INSTALLED_VER:-неизвестно} вместо 6.3"
  wait_for_omada "$INTERMEDIATE_VER"
  log "Этап 2/2: установка целевой версии $TARGET_VER"
fi

install_omada_package "$DL_URL" "$OMADA_SHA"
enable_omada_service

# ---- UFW ----

if [[ -n "$UFW_CIDR" ]]; then
  if command -v ufw >/dev/null 2>&1; then
    log "UFW: разрешаю 8043 из $UFW_CIDR"
    ufw allow from "$UFW_CIDR" to any port 8043 proto tcp || warn "Не удалось добавить правило UFW"
  else
    warn "UFW не установлен. Чтобы ограничить доступ: apt-get install ufw && ufw allow from $UFW_CIDR to any port 8043 proto tcp"
  fi
fi

IP="$(hostname -I | awk '{print $1}')"
echo
if [[ "$OMADA_INSTALLED" -eq 1 ]]; then
  printf "\033[0;32m[✓]\033[0m Omada обновлена.\n"
else
  printf "\033[0;32m[✓]\033[0m Omada установлена.\n"
fi
printf "\033[0;32m[→]\033[0m Откройте: https://%s:8043  (самоподписанный сертификат)\n" "$IP"
printf "\033[0;32m[ℹ]\033[0m Ограничьте доступ к порту 8043 только из доверенной сети.\n"
