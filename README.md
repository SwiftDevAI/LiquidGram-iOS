# ✨ LiquidGram iOS

**LiquidGram** — кастомный мод (Theos Tweak `.dylib` / `.deb` + автоматический инжектор `.ipa`) для **Telegram на iOS**, объединяющий оптическое преломление **Liquid Glass** с динамическими тональными палитрами **Material You (Monet)** и защитой переписки (**Anti-Delete** + **История изменений сообщений**).

---

## 🚀 Возможности (v0.1.0)

### 1. Гибридный интерфейс: Liquid Glass × Material You
- **Чередующаяся архитектура поверхностей (`LGLiquidGlassView`)**:
  - Навигационные панели, плавающий док вкладок, шторки и входящие пузыри используют **Liquid Glass** (многослойное преломление `SystemUltraThinMaterial`, каустический диагональный блик и иридисцентная грань 1.15pt).
  - Исходящие пузыри, карточки настроек, тогглы и акцентные капсулы используют выразительные тональные контейнеры **Material You (`LGMaterialYouPalette`)**.
- **Авто-Monet из обоев чата**: автоматическое извлечение доминантного хроматического цвета прямо из текущих обоев чата (`WallpaperBackgroundNode`), либо выбор из пресетов (*Сапфир, Аметист, Мята, Роза, Янтарь*).
- **Живая настройка в приложении (`LiquidGram Studio`)**:
  - Открывается **долгим нажатием (0.55 сек) на нижний TabBar** или **двойным тапом 3 пальцами** в любом месте приложения.
  - Переключение баланса `Гибрид 50/50` / `Liquid Glass` / `Material You`, слайдеры размытия, силы блика грани, насыщенности палитры и радиуса скругления сообщений.

### 2. Сохранение удалённых сообщений (PTS-Safe Anti-Delete)
- Перехватывает распакованные бинарные MTProto TL-пакеты в `+[MTInternalMessageParser unwrapMessage:]` и `-[TelegramCore.Serialization parseMessage:]` — работает **как в реальном времени**, так и **после выхода из офлайна / авиарежима** (`updates.getDifference` / `updates.getChannelDifference`).
- При получении `updateDeleteMessages#a20db0e5` или `updateDeleteChannelMessages#c32d5b12`:
  1. Сохраняет ID удалённых сообщений и время удаления в локальную SQLite WAL базу (`LiquidVault.sqlite3`).
  2. Переписывает вектор `messages:Vector<int>` в пустой (`count = 0`), **сохраняя `pts` и `pts_count` нетронутыми** — благодаря этому синхронизация Telegram не уходит в цикл `getDifference`, а сообщения, фото, голосовые, кружки и файлы остаются нативно в базе Telegram!
  3. Прямо на пузыре в чате появляется интерактивная капсула **`🗑 Удалено`**.

### 3. История изменений сообщений (AyuGram-style Anti-Edit)
- Каждая редакция сообщения автоматически сохраняется в `LGMessageVault` (SQLite WAL + `O(1)` кэш в памяти для 120 Гц ProMotion скролла).
- На изменённых сообщениях отображается бейдж **`✎ N`** (или **`🗑 Удалено · ✎ N`**).
- По нажатию на бейдж открывается шторка **`LGEditHistorySheet`** со всеми версиями текста, подсветкой добавленных/удалённых слов (word-level diff), точным временем каждой правки и копированием в один тап.

### 4. Без зависимости от `CydiaSubstrate.framework`
- Все хуки реализованы на чистом Objective-C Runtime (`LGRuntimeHooks.m`, `LiquidGram_USE_SUBSTRATE = 0`).
- `LiquidGram.dylib` работает **на обычных iPhone без джейлбрейка** (через AltStore, SideStore, Feather, ESign, Sideloadly, LiveContainer), в **TrollStore**, а также на **Rootless / Rootful джейлбрейках** (Dopamine, palera1n).

---

## 📦 Сборка через GitHub Actions

В репозитории настроен пайплайн [`.github/workflows/build.yml`](.github/workflows/build.yml) на macOS:

1. **Автоматически при каждом `push`**:
   - Прогоняет модульные C и Python тесты (`tests/test_mtproto_interceptor.c`, `tests/test_macho_injector.py`).
   - Собирает через **Theos**:
     - `LiquidGram.dylib` — готовая библиотека для инжекта в Feather / ESign / Sideloadly.
     - `LiquidGram-Rootless-arm64.deb` — пакет для Rootless (Dopamine / ElleKit).
     - `LiquidGram-Rootful-arm.deb` — пакет для классических Rootful окружений.
     - `LiquidGram-Sandbox-Preview.ipa` — готовый тестовый `.ipa` с инжектированным `LiquidGram.dylib` для мгновенной проверки UI и студии настроек.
2. **Авто-сборка пропатченного `Telegram.ipa`**:
   - **Способ А (вручную через Actions)**: откройте вкладку **Actions → Build LiquidGram iOS → Run workflow** и вставьте прямую ссылку на расшифрованный `Telegram.ipa` в поле `ipa_url` (также можно задать кастомное имя и Bundle ID для установки вторым приложением рядом с оригиналом).
   - **Способ Б (постоянный для всех сборок)**: создайте в репозитории релиз с тегом `base-ipa` и прикрепите к нему расшифрованный `Telegram.ipa` (либо добавьте переменную репозитория `TELEGRAM_IPA_URL`). Тогда каждый коммит будет автоматически выпускать:
     - `LiquidGram-Telegram-Sideload.ipa` (очищены Watch/Extensions для бесплатных Apple ID в AltStore / SideStore / ESign / Feather)
     - `LiquidGram-Telegram-TrollStore.ipa` (полный пакет со всеми расширениями)

---

## 🗂 Структура проекта

```text
LiquidGram-iOS/
├── Makefile                              # Конфигурация Theos (arm64/arm64e, без CydiaSubstrate)
├── control                               # Метаданные пакета .deb
├── LiquidGram.plist                      # Фильтр Bundle ID Telegram
├── Sources/
│   ├── Core/
│   │   ├── LGConfig.{h,m}                # Настройки мода и реактивные уведомления темы
│   │   ├── LGMessageVault.{h,m}          # SQLite3 WAL хранилище удалённых ID и ревизий текста
│   │   ├── LGTLCore.{h,c}                # Бинарный C99 парсер и PTS-safe нейтрализатор удалений MTProto
│   │   └── LGMTProtoInterceptor.{h,m}    # Мост перехвата TL пакетов и правок BoxedMessage
│   ├── Theme/
│   │   ├── LGMaterialYouPalette.{h,m}    # Генератор тональной палитры Material You + Monet из обоев
│   │   └── LGLiquidGlassView.{h,m}       # Компонент Liquid Glass преломления и гибридных карточек
│   ├── UI/
│   │   ├── LGBubbleStatusBadgeView.{h,m} # Инлайн-бейдж «🗑 Удалено · ✎ N» внутри пузыря сообщения
│   │   ├── LGEditHistorySheet.{h,m}      # Шторка истории изменений с подсветкой диффа слов
│   │   └── LGSettingsViewController.{h,m}# Экран настроек LiquidGram Studio с живым превью
│   └── Hooks/
│       └── LGRuntimeHooks.m              # Runtime-хуки MTProto, AsyncDisplayKit и жестов
├── scripts/
│   ├── inject_macho.py                   # Чистый Python-инжектор LC_LOAD_DYLIB для 64-bit / FAT Mach-O
│   └── patch_ipa.py                      # Скрипт автоматической сборки пропатченного .ipa
└── tests/
    ├── test_mtproto_interceptor.c        # C-тесты бинарной нейтрализации удалений и сохранения PTS
    └── test_macho_injector.py            # Тесты Mach-O инжектора и упаковки .ipa
```
