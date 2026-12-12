// QML-side translations for Remember Window Positions.
//
// KWin only loads gettext catalogs for the settings dialog (contents/locale),
// not for declarative scripts, so the strings in main.qml and MainMenu.qml are
// translated from this dictionary instead of i18n().
//
// To add a language, add a table keyed by its ISO 639-1 code and translate the
// keys (the keys are the English source strings).

.pragma library

var _translations = {
    "ru": {
        // Main window
        "Remember Window Positions - Per Application/Window Configuration": "Запоминать позиции окон — настройка приложения/окна",
        "Instructions": "Инструкции",
        "<font color='#ffaa00'><b>IMPORTANT</b></font> It is highly recommended to create a good default configuration in the \"<b>System Settings > Window Management > KWin Scripts > Remember Window Positions</b>\" configuration dialog intead of relying on application/window specifiy overrides.":
            "<font color='#ffaa00'><b>ВАЖНО</b></font> Настоятельно рекомендуется настроить хорошие значения по умолчанию в диалоге «<b>Системные настройки > Управление окнами > Сценарии KWin > Запоминать позиции окон</b>», а не полагаться на переопределения для отдельных приложений и окон.",
        "<font color='#ffaa00'>WARNING</font> Using individual window overrides might increase restoration times for other windows for that application.":
            "<font color='#ffaa00'>ВНИМАНИЕ</font> Использование переопределений для отдельных окон может увеличить время восстановления остальных окон этого приложения.",
        "You can view examples of how to configure different overrides <a href='https://github.com/rxappdev/RememberWindowPositions?tab=readme-ov-file#use'>here</a>. These are just a few examples of what you can achieve, so feel free to experiment.":
            "Примеры настройки различных переопределений можно посмотреть <a href='https://github.com/rxappdev/RememberWindowPositions?tab=readme-ov-file#use'>здесь</a>. Это лишь несколько примеров возможного; смело экспериментируйте.",
        "Click the \"Select Application/Window\" button then click on an open window (or open a new window) to edit its properties.":
            "Нажмите кнопку «Выбрать приложение/окно», затем щёлкните по открытому окну (или откройте новое окно), чтобы изменить его свойства.",
        "Select Application/Window": "Выбрать приложение/окно",
        "Edit Saved Applications and Windows": "Изменить сохранённые приложения и окна",
        "Select Application": "Выбрать приложение",
        "Remove All Windows For Selected App From Savefile (Cannot Be Undone)": "Удалить все окна выбранного приложения из файла сохранения (необратимо)",
        "Delete Application Override Settings": "Удалить переопределения приложения",
        "Select Window": "Выбрать окно",
        "Remove Selected Window From Savefile (Cannot Be Undone)": "Удалить выбранное окно из файла сохранения (необратимо)",
        "Delete Window Override Settings": "Удалить переопределения окна",
        "Current Application": "Текущее приложение",
        "Blacklisted": "В чёрном списке",
        "Whitelisted": "В белом списке",
        "Perfect Restore": "Идеальное восстановление",
        "Current Window": "Текущее окно",
        "Windows with same caption might get mixed up during restoration.": "Окна с одинаковым заголовком могут перепутаться при восстановлении.",
        "Override Settings": "Переопределение настроек",
        "You can change the defaults in System Settings > Window Management > KWin Scripts > Remember Window Positions. Any overriden application or window will ignore blacklist, whitelist and multi-window only settings.":
            "Значения по умолчанию можно изменить в «Системные настройки > Управление окнами > Сценарии KWin > Запоминать позиции окон». Переопределённое приложение или окно игнорирует чёрный и белый списки, а также режим «только многооконные приложения».",

        // Override options
        "Default": "По умолчанию",
        "Remember On": "Запоминать",
        "Close Last Window": "При закрытии последнего окна",
        "Close Any Window": "При закрытии любого окна",
        "Close This Window": "При закрытии этого окна",
        "Never": "Никогда",
        "Properties": "Свойства",
        "Size": "Размер",
        "Position": "Положение",
        "Desktop": "Рабочий стол",
        "Activity": "Комната",
        "Minimized": "Свёрнуто",
        "Keep Above": "Поверх других окон",
        "Keep Below": "Позади других окон",
        "No Titlebar & Frame": "Без заголовка и рамки",
        "Application": "Приложение",
        "Window": "Окно",
        "Select New Application/Window": "Выбрать новое приложение/окно",
        "Save Override Settings": "Сохранить переопределения",
        "Cancel": "Отмена",

        // On-screen displays
        "Blocking restoration of ALL windows!": "Восстановление ВСЕХ окон заблокировано!",
        "Blocking restoration of NEXT window!": "Восстановление СЛЕДУЮЩЕГО окна заблокировано!",
        "Restoring ALL saved windows!": "Восстановление ВСЕХ сохранённых окон!",

        // Global shortcuts
        "Remember Window Positions: Show Config": "Запоминать позиции окон: показать настройки",
        "Remember Window Positions: Block Restoration Toggle": "Запоминать позиции окон: переключить блокировку восстановления"
    }
};

function language() {
    var code = Qt.uiLanguage;
    if (!code)
        code = Qt.locale().name;
    if (!code)
        return "en";
    return code.split(/[-_]/)[0].toLowerCase();
}

function tr(text) {
    var table = _translations[language()];
    if (!table)
        return text;

    var translated = table[text];
    if (translated === undefined)
        return text;

    for (var i = 1; i < arguments.length; i++)
        translated = translated.replace("%" + i, arguments[i]);

    return translated;
}
