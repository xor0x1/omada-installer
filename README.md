# Omada Installer

Установщик TP-Link Omada Software Controller для Ubuntu и Debian.

Форк оригинального [omada-installer](https://github.com/monsn0/omada-installer) от [@monsn0](https://github.com/monsn0).

## Описание

Проект автоматизирует установку и обновление контроллера: подготавливает зависимости, получает официальные `.deb`-пакеты Omada, создаёт резервные копии данных и настраивает автоматический запуск сервиса. Если переход на целевую версию требует промежуточного обновления, необходимые версии устанавливаются последовательно.

Репозиторий содержит основной Bash-установщик `install-omada-controller.sh`, Ansible-плейбук `omada-installer-playbook.yaml` и вспомогательные задачи `omada-install-package.yml`.

Изменения распространяются на тех же условиях, что и лицензия исходного проекта. История изменений и исправлений ведётся в [CHANGELOG.md](CHANGELOG.md).

## Поддерживаемые системы

| Система | Кодовое имя | Примечание |
|---------|-------------|------------|
| Ubuntu 20.04 LTS | focal | — |
| Ubuntu 22.04 LTS | jammy | — |
| Ubuntu 24.04 LTS | noble | — |
| Ubuntu 24.10 | oracular | MongoDB берётся из репозитория noble |
| Ubuntu 25.04 | plucky | MongoDB берётся из репозитория noble |
| Debian 12 | bookworm | — |

Для обновления до Omada 6.4 требуются 64-bit OpenJDK 21 и MongoDB 4.4–8.0. Перед обновлением проверьте зависимости по [официальной инструкции](https://support.omadanetworks.com/us/document/137223/).

## Установка и обновление

```bash
curl -sS https://raw.githubusercontent.com/xor0x1/omada-installer/refs/heads/main/install-omada-controller.sh | sudo bash
```

Доступные параметры можно посмотреть в справке:

```bash
sudo bash install-omada-controller.sh --help
```

## Ansible

Для запуска плейбука оба YAML-файла должны находиться в одном каталоге:

```bash
ansible-playbook -i inventory.ini omada-installer-playbook.yaml
```

Дополнительные параметры передаются через `--extra-vars`:

| Переменная | Назначение |
|------------|------------|
| `omada_url` | Прямая ссылка на целевой `.deb`-пакет |
| `omada_sha256` | SHA256 целевого пакета |
| `omada_ufw_allow_cidr` | Сеть, которой разрешён доступ к порту `8043` |

Пример:

```bash
ansible-playbook -i inventory.ini omada-installer-playbook.yaml \
  -e '{"omada_ufw_allow_cidr":"192.168.0.0/16"}'
```

## Управление сервисом

Для управления контроллером используется установленный в `/usr/bin/tpeap` скрипт:

```text
tpeap start
tpeap stop
tpeap status
tpeap version
```
