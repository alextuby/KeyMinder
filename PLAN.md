# KeyMinder: явное согласие на автозапуск + окно настроек

## Context

Аудит репо выявил одну реальную претензию к поведению приложения: при **первом
же запуске** `maybeInstallLaunchAgent()` (`KeyMinder/AppDelegate.swift:92,145`)
молча пишет `~/Library/LaunchAgents/com.alextuby.KeyMinder.plist` и прописывает
приложение в автозапуск — без диалога, без упоминания в UI, без способа
отключить из приложения. Само по себе это не вредоносно, но это установка
постоянного автозапуска без согласия, и запись в `~/Library/LaunchAgents` не
видна в System Settings → Login Items, то есть штатными средствами macOS её не
выключить.

Цель форка:

1. Убрать тихую установку. Автозапуск включается только после явного действия
   пользователя и делается штатным `SMAppService` — запись видна в
   System Settings → General → Login Items и отключается оттуда.
2. Дать окно настроек с двумя чекбоксами: автозапуск и иконка в меню-баре.
3. Подчистить legacy plist у тех, кому его успела поставить старая версия (в
   том числе на этой машине — файл лежит там с 17 авг, 10:28).

Ожидаемый результат: приложение ничего не прописывает в автозапуск, пока
пользователь этого не включил, и всё, что прописало, видно и обратимо как из
приложения, так и из System Settings.

## Решения

- **Автозапуск:** `SMAppService.mainApp` (`register()` / `unregister()`, оба
  `throws`, macOS 13.0+) вместо самописного plist. Требует поднять deployment
  target приложения 12.4 → 13.0.
- **Согласие:** отдельного диалога нет. На первом запуске один раз открывается
  окно настроек, согласие — это клик по чекбоксу «Запускать при входе».
- **Escape hatch при скрытой иконке:** повторное открытие `KeyMinder.app`
  показывает окно настроек (`applicationShouldHandleReopen`). Без глобальных
  хоткеев — они потребовали бы Input Monitoring поверх Accessibility.
- **Форк:** `git@github.com:PesTospertnyj/KeyMinder.git` (уже создан).
- Новый код — по `CLAUDE.md`: переиспользуем существующие
  `setupStatusBar()`, `setupMenu()`, `ViewController`, `UserDefaults`;
  комментарии только там, где нужно объяснить **почему**.

## Шаги

### 1. Remote и ветка

```
git remote rename origin upstream
git remote add origin git@github.com:PesTospertnyj/KeyMinder.git
git checkout -b settings-and-launch-agent
```

Пуш — только по отдельной просьбе.

### 2. `project.pbxproj`: deployment target

`MACOSX_DEPLOYMENT_TARGET = 12.4` → `13.0` в обеих конфигурациях таргета
приложения (строки 426 и 460 — Debug и Release). Остальные конфигурации уже на
15.5, не трогаем.

### 3. `AppDelegate.swift`: убрать тихую установку и мёртвый код

Удалить целиком:

- вызов `maybeInstallLaunchAgent()` (строка 92);
- `maybeInstallLaunchAgent()` (145–156);
- `installLaunchAgent(label:)` (158–181) вместе с `PropertyListSerialization` и
  ручной записью файла;
- закомментированный блок `SMLoginItemSetEnabled` (86–91) — мёртвый код на
  API, который `SMAppService` и заменяет.

`import ServiceManagement` остаётся — теперь он нужен по делу.

### 4. `AppDelegate.swift`: `LoginItem` — тонкая обёртка над SMAppService

`enum LoginItem` в том же файле (отдельный файл не нужен, ~20 строк):

- `static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }`
  (`.requiresApproval` считаем выключенным — честнее, чем врать чекбоксом);
- `static func setEnabled(_:) throws` → `register()` / `unregister()`;
- `static func removeLegacyAgent()` — удалить
  `~/Library/LaunchAgents/com.alextuby.KeyMinder.plist`, если он есть. Это
  снятие привилегии, а не выдача, поэтому без подтверждения. Уже загруженный
  job живёт до логаута — нормально, при следующем логине его некому загрузить.

### 5. `AppDelegate.swift`: показ/скрытие иконки и окно настроек

- Ключ `UserDefaults` `ShowMenuBarIcon`, дефолт `true` через
  `UserDefaults.standard.register(defaults:)` — иначе первый запуск прочитает
  `false` из отсутствующего ключа и приложение окажется без единого входа.
- `setupStatusBar()` вызывается только когда пref включён.
- `setMenuBarIconVisible(_:)`: скрыть → `NSStatusBar.system.removeStatusItem`
  + `statusItem = nil`; показать → `setupStatusBar()`.
- В `setupMenu()` добавить «Settings…» (`keyEquivalent: ","`) перед «Quit» —
  сейчас окно настроек ниоткуда не открыть.
- В `applicationDidFinishLaunching` вместо скрытия окна (строки 43–45)
  сохранить ссылку в новое поле `settingsWindow`. Окно в сториборде уже
  `visibleAtLaunch="NO"` и `releasedWhenClosed="NO"`, скрывать вручную не
  нужно; если при прогоне окно всё же всплывёт — вернуть `setIsVisible(false)`.
- `showSettings()`: `NSApp.activate(ignoringOtherApps: true)` +
  `settingsWindow?.makeKeyAndOrderFront(nil)`.
- `applicationShouldHandleReopen(_:hasVisibleWindows:)` → `showSettings()`,
  `return true`.
- Первый запуск: если ключа `HasShownSettings` нет — поставить его и вызвать
  `showSettings()`, после `removeLegacyAgent()`. Никакого отдельного алерта:
  пользователь сразу видит оба чекбокса и что автозапуск выключен.

### 6. `ViewController.swift`: собственно окно настроек

Переиспользуем пустой `ViewController` — он уже подключён к окну сториборда
(`Main.storyboard`, initial controller `B8D-0N-5wS` → scene `hIz-AP-VOD`,
480×270). UI собираем кодом в `viewDidLoad()`, а не правкой 718 строк XML: без
Xcode такая правка рискованна, а тут это ~40 строк на `NSStackView` с двумя
чекбоксами и подсказкой.

- Чекбокс «Запускать при входе» — состояние из `LoginItem.isEnabled`, по клику
  `setEnabled`. Ошибку показываем `NSAlert` и откатываем чекбокс: молча
  проглоченный `print` здесь оставит пользователя с ложным состоянием.
- Чекбокс «Показывать иконку в меню-баре» → `ShowMenuBarIcon` +
  `setMenuBarIconVisible(_:)`. Подтверждения нет.
- Под чекбоксом — постоянная подсказка `secondaryLabelColor`: «Если иконка
  скрыта, откройте KeyMinder заново из Applications, чтобы вернуть настройки».
- `viewWillAppear`: `view.window?.title = "KeyMinder Settings"` (в сториборде
  «Window») и перечитать состояние чекбоксов — автозапуск мог быть выключен из
  System Settings, пока окно было закрыто.

### 7. Попутно: не убивать приложение без Accessibility

`requestAccessibilityPermissions()` (347–385) из-за закомментированного блока
имеет разъехавшиеся скобки и **завершает приложение** через 0.5 с, если
разрешение не выдано. Это прямо мешает задаче: на первом запуске без
Accessibility пользователь не увидит ни настроек, ни иконки. Убрать
`NSApplication.shared.terminate(nil)` и мёртвый закомментированный блок, оставить
запрос разрешения. Работа без Accessibility уже деградирует корректно —
`startAXFocusMonitoring()` пропускается по `AXIsProcessTrusted()` (78–84).

### 8. `README.md`

- «Features»: строку про LaunchAgent → Login Item по выбору пользователя.
- «Launch at Login» (78–81): теперь `SMAppService`, видно и отключается в
  System Settings → General → Login Items, по умолчанию выключено.
- «Development & Debug» (44): убрать `maybeInstallLaunchAgent()`.
- Добавить про окно настроек («Settings…» в меню) и как вернуть скрытую иконку.

## Verification

**Сборка и тесты** (команды из `CLAUDE.md`):

```
xcodebuild -project KeyMinder.xcodeproj -scheme KeyMinder -configuration Debug build
xcodebuild test -project KeyMinder.xcodeproj -scheme KeyMinder
```

**Автотест** — в `KeyMinderTests/KeyMinderTests.swift` (swift-testing,
`import Testing` / `#expect`) вместо заглушки `example()`: дефолт
`ShowMenuBarIcon` равен `true` при отсутствующем ключе. Ровно та логика, где
ошибка делает приложение недостижимым; остальное в этой задаче — UI, которое
проверяется руками.

**Руками** (по порядку, на чистом состоянии —
`defaults delete com.alextuby.KeyMinder`):

1. Удалить `~/Library/LaunchAgents/com.alextuby.KeyMinder.plist`, запустить:
   окно настроек открылось само, автозапуск выключен, в System Settings →
   General → Login Items записи нет.
2. Включить чекбокс автозапуска → запись появилась в Login Items. Выключить →
   исчезла.
3. Вернуть legacy plist, сбросить `HasShownSettings`, запустить: plist удалён,
   ничего в автозапуск не прописано.
4. Перезапуск: окно настроек само не открывается, открывается из меню
   «Settings…».
5. Выключить автозапуск из System Settings, переоткрыть окно — чекбокс
   обновился.
6. Снять «Показывать иконку» → иконка исчезла. Открыть `KeyMinder.app` заново →
   окно настроек показалось, второй инстанс не запустился. Вернуть иконку.
7. Основная функция не сломана: переключение раскладки по фокусу работает.
8. Без Accessibility приложение не самозавершается: иконка есть, настройки
   открываются.
