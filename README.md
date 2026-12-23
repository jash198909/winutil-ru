# WinUtil RU — русская локализация WinUtil

**Неофициальная русская сборка (форк) [Chris Titus Tech's WinUtil](https://github.com/ChrisTitusTech/winutil).**
Проект не связан с Chris Titus Tech и не публикуется от его имени. Вся заслуга за оригинальную программу принадлежит Chris Titus Tech и участникам проекта WinUtil.

Оригинальный репозиторий: <https://github.com/ChrisTitusTech/winutil>
Исходная лицензия: MIT, Copyright (c) 2022 CT Tech Group LLC (файл [LICENSE](LICENSE) сохранён без изменений).

---

## Возможности

- Полная русская локализация интерфейса: вкладки, подписи, подсказки, описания приложений, твиков, компонентов Windows и пакетов AppX, диалоги, статусы выполнения и очередь задач.
- **Переключатель языка (Русский / English)** в меню настроек (значок шестерёнки). По умолчанию используется русский. Выбор сохраняется в реестре и применяется после перезапуска WinUtil; при запуске из файла программа предлагает перезапуститься автоматически.
- **Увеличенный диапазон масштаба шрифта**: от 75% до 250% с шагом 5%. Масштаб меняется ползунком в меню рядом с шестерёнкой, сочетаниями `Ctrl +` / `Ctrl -` или `Ctrl + колесо мыши`. Выбранный масштаб сохраняется между запусками, поэтому на 2K-мониторах интерфейс не приходится настраивать заново при каждом старте.
- Функциональность оригинального WinUtil сохранена: установка и удаление программ (WinGet / Chocolatey), твики, компоненты Windows и AppX, исправления, обновления, работа с ISO Windows 11, пресеты и экспорт/импорт конфигураций, headless-режим (`-Preset`, `-Config`).

Служебные журналы и часть консольного вывода остаются на английском языке для однозначной диагностики.

## Дополнительные приложения из GitHub Releases

В список установки добавлены приложения, которых нет в WinGet/Chocolatey — WinUtil RU скачивает и устанавливает их напрямую из GitHub Releases:

- **Argus** ([Ray-lea/Argus](https://github.com/Ray-lea/Argus)) — быстрый современный диспетчер задач для Windows. Скачивается x64-инсталлятор последнего релиза, проверяется по `SHA256SUMS.txt` и запускается в тихом режиме; удаление выполняется через штатный деинсталлятор.
- **K2 FPS System Monitor** ([jash198909/K2-FPS-System-Monitor](https://github.com/jash198909/K2-FPS-System-Monitor)) — лёгкий оверлей для мониторинга FPS, GPU, CPU и RAM. Portable-архив распаковывается в `C:\Program Files\K2 FPS System Monitor`, создаётся ярлык в меню «Пуск»; удаление через WinUtil убирает папку и ярлык.

Оба приложения появляются в категории «Утилиты» (в английском интерфейсе — `Utilities`) и поддерживают установку, удаление и определение уже установленных приложений кнопкой «Показать установленные».

---

## Запуск

Требуется Windows 10/11 и Windows PowerShell 5.1+ (или PowerShell 7+). WinUtil выполняет системные изменения, поэтому запускать его нужно **от имени администратора**.

### Готовый файл из релиза

Самый простой способ на другом ПК — скачать собранный `winutil.ps1` из последнего релиза:

**<https://github.com/jash198909/winutil-ru/releases/latest/download/winutil.ps1>**

Откройте PowerShell **от имени администратора** и выполните:

```powershell
cd $env:USERPROFILE\Downloads
powershell -NoProfile -ExecutionPolicy Bypass -File .\winutil.ps1
```

Либо скачайте и запустите одной командой в PowerShell (при необходимости WinUtil сам запросит права администратора):

```powershell
$p = "$env:TEMP\winutil.ps1"; Invoke-WebRequest "https://github.com/jash198909/winutil-ru/releases/latest/download/winutil.ps1" -OutFile $p -UseBasicParsing; powershell -NoProfile -ExecutionPolicy Bypass -File $p
```

> Не используйте `irm ... | iex` в Windows PowerShell 5.1: GitHub отдаёт файл релиза как `application/octet-stream`, и `Invoke-RestMethod` декодирует кириллицу как однобайтовую, из-за чего русский текст превращается в «кракозябры». Загрузка через `-OutFile` сохраняет UTF-8 с BOM без искажений.

Если файл скачан из интернета и Windows его блокирует, перед запуском выполните `Unblock-File .\winutil.ps1`.

### Сборка из исходников

Собранный скрипт `winutil.ps1` не хранится в git-репозитории (он генерируется из исходников). Соберите его самостоятельно:

```powershell
# перейдите в папку с репозиторием, например:
# Set-Location C:\Users\<имя>\winutil-ru
powershell -NoProfile -ExecutionPolicy Bypass -File .\Compile.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\winutil.ps1
```

Либо, если политика выполнения разрешает локальные скрипты:

```powershell
.\Compile.ps1
.\winutil.ps1
```

`winutil.ps1` — самодостаточный файл: его можно скопировать на флешку или другой ПК и запускать в PowerShell от имени администратора. При запуске из файла WinUtil сам запросит повышение прав через UAC.

### Параметры командной строки

```powershell
.\winutil.ps1 -Preset Standard
.\winutil.ps1 -Config .\my-config.json
.\winutil.ps1 -Offline
```

Параметры работают так же, как в оригинальном WinUtil.

---

## Язык и масштаб шрифта

Настройки хранятся в реестре текущего пользователя:

`HKCU:\Software\WinUtil\Preferences`

| Параметр | Значение |
|---|---|
| `Language` | `ru` (по умолчанию) или `en` |
| `FontScaleFactor` | масштаб шрифта от `0.75` до `2.5` (например `1.5` = 150%) |

Сбросить настройки к значениям по умолчанию можно, удалив эти параметры или весь ключ `HKCU:\Software\WinUtil\Preferences`.

Язык переключается в меню настроек: **Русский** / **English**. Изменение языка вступает в силу после перезапуска WinUtil; если есть активные или поставленные в очередь операции, сначала нужно дождаться их завершения.

---

## Разработка

Исходники оригинала остаются в `config/*.json` и `xaml/inputXML.xaml` и используются как английская база. Русская локализация лежит в `localization/ru/`:

- `applications.json`, `appnavigation.json`, `appx.json`, `feature.json`, `tweaks.json` — переведённые конфигурации (ключи, ссылки и скрипты не изменены);
- `inputXML.xaml` — переведённый интерфейс;
- `strings.json` — словарь динамических строк: ключом является английский текст, значением — русский перевод с поддержкой шаблонов `{0}`, `{1}`, ....

`Compile.ps1` читает все файлы как UTF-8, встраивает английскую и русскую версии в единый `winutil.ps1` (UTF-8 с BOM, чтобы Windows PowerShell 5.1 корректно читал кириллицу) и не требует правок сгенерированного файла. Не редактируйте `winutil.ps1` вручную — меняйте исходники и пересобирайте его.

Тесты:

```powershell
Invoke-Pester -Path .\pester
```

Для запуска тестов нужен Pester 5+ (в Windows 10/11 встроен только Pester 3.4, поэтому может потребоваться установка актуальной версии Pester).

---

## Благодарности и лицензия

- [Chris Titus Tech](https://github.com/ChrisTitusTech) — автор оригинального WinUtil.
- [MyDrift-user](https://github.com/MyDrift-user), [Marterich](https://github.com/Marterich), [DeveloperDurp](https://github.com/DeveloperDurp) и другие участники — интерфейс и движок WinUtil.

Проект распространяется по лицензии MIT. Файл [LICENSE](LICENSE) сохранён из оригинального репозитория без изменений.
