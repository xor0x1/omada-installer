# Omada Installer (safe fork)

> Безопасный установщик TP-Link Omada Software Controller для Ubuntu  
> _Fork оригинального [omada-installer](https://github.com/monsn0/omada-installer) от [@monsn0](https://github.com/monsn0)._

---

## О проекте

Оригинальный [скрипт](https://github.com/monsn0/omada-installer) 

Наш форк сохранил простоту исходного решения, но добавил:
- Поддержку **Ubuntu 25.04 (plucky)** с фоллбэком репозитория MongoDB на noble.
- Поддержку **Ubuntu 24.10 (oracular)** с фоллбэком репозитория MongoDB на noble.
- Безопасные дефолты: `set -Eeuo pipefail`, остановка при ошибках.
- Автоматическую установку зависимостей (`curl`, `gpg`, `jq`, `tar` и др.).
- Парсинг последних стабильных версий Omada на сайтах TP-Link / OmadaNetworks  
  (понимает `.deb` и `.tar.gz` пакеты, ссылки на `static.tp-link.com`).
- Проверку домена скачиваемого файла и (опционально) SHA256-хеша.
- Возможность сразу ограничить доступ к веб-интерфейсу (порт `8043`) через UFW.
- Поддержку как `.deb`, так и архивов `.tar.gz` (автоматический запуск `install.sh`).
- Корректное завершение установки и автозапуск сервиса.
  
> Наши изменения распространяются на тех же условиях, что и лицензия исходного проекта.

---

## Поддерживаемые системы

| Ubuntu release | Codename | Статус |
|----------------|----------|--------|
| 20.04 LTS      | focal    | ✅ |
| 22.04 LTS      | jammy    | ✅ |
| 24.04 LTS      | noble    | ✅ |
| 24.10          | oracular | ⚠️ — MongoDB берётся из noble repo |
| 25.04          | plucky | ⚠️ — MongoDB берётся из noble repo |

---

## Установка

### 1️⃣ Скачайте и дайте права на запуск

```bash
curl -sS https://raw.githubusercontent.com/xor0x1/omada-installer/refs/heads/main/install-omada-controller.sh | sudo bash

```

### Обновление с Omada 5.x до 6.4

Прямой переход на Omada 6.4 поддерживается только с версии 6.3. При обновлении с 5.x, 6.0, 6.1 или 6.2 скрипт автоматически:

1. Находит последнюю доступную версию 6.3 на официальной странице загрузок.
2. Создаёт резервную копию и устанавливает 6.3.
3. Запускает контроллер и до 10 минут ждёт ответа локального API.
4. Создаёт новую резервную копию и устанавливает актуальную версию 6.4.

Резервные копии сохраняются в `/var/backups/omada`. Если установщик 6.4 сообщит о несовместимой прошивке управляемых устройств, обновите их через интерфейс 6.3 и повторите запуск.

Для Omada 6.4 также требуются 64-bit OpenJDK 21 и MongoDB 4.4–8.0. Проверьте их версии по [официальной инструкции](https://support.omadanetworks.com/us/document/137223/) перед обновлением существующего контроллера.

## Usage
To manage the controller service, use the `tpeap` script as root.
The script is located as a symlink in `/usr/bin`

```
usage: tpeap help
       tpeap (start|stop|status|version)

help       - this screen
start      - start the service(s)
stop       - stop  the service(s)
status     - show the status of the service(s)
version    - show the version of the service(s)
```
