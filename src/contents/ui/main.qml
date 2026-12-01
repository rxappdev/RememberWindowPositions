import QtQuick
import QtCore
import org.kde.kwin

Item {
    // API and guides
    // https://develop.kde.org/docs/plasma/kwin/
    // https://develop.kde.org/docs/plasma/kwin/api/
    // https://develop.kde.org/docs/plasma/widget/configuration/
    // https://develop.kde.org/docs/features/configuration/kconfig_xt/
    // https://doc.qt.io/qt-6/qml-qtcore-settings.html
    // https://doc.qt.io/qt-6/qtquick-qmlmodule.html

    id: root

    property var debugLogs: false
    property var config: ({})
    property var windowOrder: []
    property var mainMenuWindow: undefined
    property bool identifyWindow: false
    property var sessionRestoreSaves: []

    property var defaultConfig: ({})

    property int restoreMode: 0
    property int liveBackupBlockers: 0

    // Signature of the current display configuration (the set of connected
    // outputs with their resolution and arrangement, e.g. laptop-only vs docked)
    property string displayConfigKey: ""
    property string appliedConfigKey: ""
    property int maxStoredPlacements: 32
    property bool shuttingDown: false

    function log(string) {
        if (!debugLogs) return;
        console.warn('RememberWindowPositions: ' + string);
    }

    function logE(string) {
        if (!debugLogs) return;
        console.error('RememberWindowPositions: ' + string);
    }

    function logDev(string) {
        console.error('RememberWindowPositions: ' + string);
    }

    function logAppInfo(name, override) {
        let isFirstWindow = !config.windows[name] || (config.windows[name] && config.windows[name].windowCount == 0);
        if (isFirstWindow || config.printAllWindows) {
            console.warn('RememberWindowPositions - application name to add to settings: ' + name);
            var info = '';

            if (config.windows[name] && config.windows[name].saved.length > 0) {
                let len = config.windows[name].saved.length;
                info += ' - ' + len + ' saved window' + (len > 1 ? 's' : '');
            }
            if (isWhitelisted(name)) {
                info += ' - on whitelist';
            }
            if (isBlacklisted(name)) {
                info += ' - on blacklist';
            }
            if (isOnPerfectList(name)) {
                info += ' - on perfect list';
            }
            if (override) {
                info += ' - has override';
            }
            if (info.length > 0) {
                console.warn('RememberWindowPositions - current status' + info);
            }
        }
    }

    function logAppInfoOnClose(name, count) {
        console.warn('RememberWindowPositions - application name to add to settings: ' + name);
        console.warn('RememberWindowPositions - application closed - saved ' + count + ' window' + (count != 1 ? 's' : ''));
    }

    function logMode() {
        if (!debugLogs) return;
        let mode = "UNKNOWN";
        if (config.appsAll) mode = 'All apps';
        else if (config.appsMultiWindowOnly) mode = 'Multi-window apps only';
        else if (config.appsNotBlacklisted) mode = 'All except blacklisted apps';
        else if (config.appsWhitelistedOnly) mode = 'Only whitelisted apps';
        log('Restoring: ' + mode + ' - minimumCaptionMatch: ' + config.minimumCaptionMatch + ' restoreWindowsWithoutCaption: ' + config.restoreWindowsWithoutCaption + ' restoreSize: ' + config.restoreSize + ' restoreMinimized: ' + config.restoreMinimized);
        log('Multi-monitor: ' + config.multiMonitorType + ' - perDisplayConfigRestore: ' + config.perDisplayConfigRestore + ' perScreenRestore: ' + config.perScreenRestore + ' rememberOnlyScreenName: ' + config.rememberOnlyScreenName);
    }

    function stringListToArray(list) {
        let array = [];
        let items = list.split(/\r?\n/);
        for (let i = 0; i < items.length; i++) {
            let item = items[i].trim();
            if (item && item.length > 0) {
                array.push(item);
            }
        }
        return array;
    }

    function computeDisplayConfigKey() {
        let screens = Workspace.screens;
        let parts = [];
        for (let i = 0; i < screens.length; i++) {
            let screen = screens[i];
            let geometry = screen.geometry;
            parts.push(screen.name + '|' + (screen.serialNumber || '') + '|' + geometry.width + 'x' + geometry.height + '@' + geometry.x + ',' + geometry.y);
        }
        parts.sort();
        return parts.join(';');
    }

    function updateDisplayConfigKey() {
        let key = computeDisplayConfigKey();
        if (key != displayConfigKey) {
            log('Display configuration: ' + key);
            displayConfigKey = key;
        }
    }

    function getPlacementForSave(saveData) {
        if (!saveData || !saveData.placements) return undefined;
        let placement = saveData.placements[displayConfigKey];
        if (placement) return placement;
        return findPlacementByOutput(saveData.placements);
    }

    function findPlacementByOutput(placements) {
        if (!placements) return undefined;
        let screens = Workspace.screens;
        let best = undefined;
        for (let key in placements) {
            let candidate = placements[key];
            if (!candidate || !candidate.width || !candidate.height) continue;
            for (let i = 0; i < screens.length; i++) {
                let screen = screens[i];
                let matches = candidate.serialNumber ? candidate.serialNumber == screen.serialNumber : candidate.name == screen.name;
                if (matches && (!best || (candidate.lastUsed || 0) > (best.lastUsed || 0))) {
                    best = candidate;
                }
            }
        }
        return best;
    }

    function getSavedSize(saveData) {
        let placement = config.perDisplayConfigRestore ? getPlacementForSave(saveData) : undefined;
        if (placement && placement.width != undefined && placement.height != undefined) {
            return [placement.width, placement.height];
        }
        return [saveData.width, saveData.height];
    }

    function getSavedSizeMatch(saveData, client) {
        let size = getSavedSize(saveData);
        let matchingDimentions = 0;
        if (size[0] == client.width) matchingDimentions++;
        if (size[1] == client.height) matchingDimentions++;
        return matchingDimentions;
    }

    function limitPlacements(placements) {
        let keys = Object.keys(placements);
        while (keys.length > maxStoredPlacements) {
            let oldestKey = keys[0];
            for (let i = 1; i < keys.length; i++) {
                if ((placements[keys[i]].lastUsed || 0) < (placements[oldestKey].lastUsed || 0)) {
                    oldestKey = keys[i];
                }
            }
            delete placements[oldestKey];
            keys = Object.keys(placements);
        }
    }

    function getScreensBoundingRect() {
        let screens = Workspace.screens;
        if (screens.length == 0) return null;
        let left = screens[0].geometry.x;
        let top = screens[0].geometry.y;
        let right = left + screens[0].geometry.width;
        let bottom = top + screens[0].geometry.height;
        for (let i = 1; i < screens.length; i++) {
            let geometry = screens[i].geometry;
            left = Math.min(left, geometry.x);
            top = Math.min(top, geometry.y);
            right = Math.max(right, geometry.x + geometry.width);
            bottom = Math.max(bottom, geometry.y + geometry.height);
        }
        return Qt.rect(left, top, right - left, bottom - top);
    }

    function isClientWithinScreens(client) {
        let bounds = getScreensBoundingRect();
        if (!bounds) return true;
        let frame = client.frameGeometry;
        return frame.x >= bounds.x && frame.y >= bounds.y && frame.x + frame.width <= bounds.x + bounds.width && frame.y + frame.height <= bounds.y + bounds.height;
    }

    function getTargetScreenForClient(client) {
        let screens = Workspace.screens;
        let frame = client.frameGeometry;
        let best = null;
        let bestArea = 0;
        for (let i = 0; i < screens.length; i++) {
            let geometry = screens[i].geometry;
            let width = Math.min(frame.x + frame.width, geometry.x + geometry.width) - Math.max(frame.x, geometry.x);
            let height = Math.min(frame.y + frame.height, geometry.y + geometry.height) - Math.max(frame.y, geometry.y);
            let area = width > 0 && height > 0 ? width * height : 0;
            if (area > bestArea) {
                bestArea = area;
                best = screens[i];
            }
        }
        if (best) return best;
        if (Workspace.activeScreen) return Workspace.activeScreen;
        return screens.length > 0 ? screens[0] : null;
    }

    function clampClientToScreen(client, screen) {
        let geometry = screen.geometry;
        let frame = client.frameGeometry;
        let width = Math.min(frame.width, geometry.width);
        let height = Math.min(frame.height, geometry.height);
        let x = Math.max(geometry.x, Math.min(frame.x, geometry.x + geometry.width - width));
        let y = Math.max(geometry.y, Math.min(frame.y, geometry.y + geometry.height - height));
        if (frame.x != x || frame.y != y || frame.width != width || frame.height != height) {
            client.frameGeometry = Qt.rect(x, y, width, height);
        }
    }

    function getPlacementFromClient(client) {
        if (!config.perDisplayConfigRestore) return undefined;
        if (client.rwp_save && client.rwp_save.placements) {
            let placement = client.rwp_save.placements[displayConfigKey];
            if (placement) return placement;
            placement = findPlacementByOutput(client.rwp_save.placements);
            if (placement) return placement;
        }
        let liveWindow = findLiveBackupWindow(parseLiveBackups(), client.resourceClass, client.caption.toString());
        if (liveWindow && liveWindow.P) {
            let placements = convertPlacementsFromSettings(liveWindow.P);
            return placements[displayConfigKey] || findPlacementByOutput(placements);
        }
        return undefined;
    }

    // KWin owns the frame of a maximized window and keeps the previous
    // screen's geometry after a display configuration change; assigning
    // frameGeometry to such a client is ignored. Re-applying the maximize
    // state is what makes KWin recompute it, and toggling the state forces a
    // recompute when the stored restored frame is stale.
    function getMaximizeAreaForOutput(output) {
        if (!output) return null;
        return Workspace.clientArea(KWin.MaximizeArea, output, Workspace.currentDesktop);
    }

    function applyMaximizeState(client, maximizeMode, recordApplied) {
        if (maximizeMode === undefined || maximizeMode === null) return false;
        let horizontal = (maximizeMode & 2) != 0;
        let vertical = (maximizeMode & 1) != 0;
        let changed = false;
        if (client.maximizeMode != maximizeMode) {
            log('Applying maximize mode ' + maximizeMode + ' for ' + client.resourceClass);
            client.setMaximize(horizontal, vertical);
            changed = true;
        } else if (maximizeMode == 3) {
            let area = getMaximizeAreaForOutput(client.output);
            let frame = client.frameGeometry;
            if (area && (Math.abs(frame.x - area.x) > 1 || Math.abs(frame.y - area.y) > 1 || Math.abs(frame.width - area.width) > 1 || Math.abs(frame.height - area.height) > 1)) {
                log('Maximized frame is stale for ' + client.resourceClass + ', forcing KWin to recompute it');
                client.setMaximize(false, false);
                client.setMaximize(true, true);
                changed = true;
            }
        }
        if (recordApplied) {
            // Remember what we asked for so a later maximize-state change can
            // be recognized as the user's intent instead of being undone.
            client.rwp_appliedMaximize = maximizeMode;
            client.rwp_maximizeAppliedAt = Date.now();
        }
        return changed;
    }

    function stopPlacementEnforcement(client, reason) {
        log('Stopping placement enforcement for ' + client.resourceClass + ': ' + reason);
        client.rwp_userInteracted = true;
        delete client.rwp_enforceUntil;
        delete client.rwp_placement;
        delete client.rwp_appliedMaximize;
    }

    function applyPlacementsForCurrentConfig() {
        if (!config.perDisplayConfigRestore) return;
        updateDisplayConfigKey();
        let clients = Workspace.stackingOrder;
        for (let i = 0; i < clients.length; i++) {
            let client = clients[i];
            if (!isValidWindow(client)) continue;
            if (client.rwp_restoreBlocked) continue;
            let windowConfig = getCurrentConfig(client);
            if (windowConfig.blocked || windowConfig.rememberNever) continue;

            // A new display configuration is a fresh restore, including for
            // windows that were moved manually under the previous one.
            delete client.rwp_userInteracted;

            let applied = false;
            let placement = getPlacementFromClient(client);
            let targetMaximizeMode = placement && placement.maximizeMode !== undefined ? placement.maximizeMode : undefined;
            if (targetMaximizeMode !== undefined) {
                applyMaximizeState(client, targetMaximizeMode, true);
            }
            if (placement && placement.width && placement.height && (targetMaximizeMode === undefined || targetMaximizeMode == 0)) {
                let output = getOutputFromSave(placement.serialNumber, placement.name);
                if (output) {
                    let global = output.mapToGlobal(Qt.point(placement.x, placement.y));
                    client.frameGeometry = Qt.rect(global.x, global.y, placement.width, placement.height);
                    applied = true;
                    log('Applied placement for ' + client.resourceClass + ' in configuration: ' + displayConfigKey);
                }
            } else if (targetMaximizeMode !== undefined && targetMaximizeMode != 0) {
                applied = true;
                log('Applied maximize mode for ' + client.resourceClass + ' in configuration: ' + displayConfigKey);
            }
            if (!applied) {
                log('No placement for ' + client.resourceClass + ' in configuration: ' + displayConfigKey);
            }
            if (applied && !client.tile && ((targetMaximizeMode !== undefined && targetMaximizeMode != 0) || isClientWithinScreens(client))) {
                client.rwp_placement = placement;
                client.rwp_enforceUntil = Date.now() + 30000;
            }
            if ((targetMaximizeMode === undefined || targetMaximizeMode == 0) && !isClientWithinScreens(client)) {
                let screen = getTargetScreenForClient(client);
                if (screen) {
                    log('Clamping ' + client.resourceClass + ' to active screen');
                    clampClientToScreen(client, screen);
                }
            }
        }
        appliedConfigKey = displayConfigKey;
    }

    function enforceRestoredPlacements() {
        if (!config.perDisplayConfigRestore) return;
        let now = Date.now();
        let clients = Workspace.stackingOrder;
        for (let i = 0; i < clients.length; i++) {
            let client = clients[i];
            if (!client.rwp_enforceUntil) continue;
            if (client.rwp_userInteracted) {
                stopPlacementEnforcement(client, 'user moved or resized the window');
                continue;
            }
            if (client.rwp_enforceUntil < now || !isValidWindow(client) || client.tile) {
                delete client.rwp_enforceUntil;
                delete client.rwp_placement;
                delete client.rwp_appliedMaximize;
                continue;
            }
            let placement = client.rwp_placement;
            if (!placement) continue;

            let targetMaximizeMode = placement.maximizeMode;
            if (targetMaximizeMode !== undefined) {
                // Do not fight a maximize state the user changed after the
                // restore. Applications that jump on their own never touch
                // the maximize mode, so those windows are still corrected.
                if (client.rwp_appliedMaximize !== undefined && client.maximizeMode != client.rwp_appliedMaximize && now - (client.rwp_maximizeAppliedAt || 0) > 3000) {
                    stopPlacementEnforcement(client, 'maximize state changed externally');
                    continue;
                }
                if (targetMaximizeMode != 0) {
                    // The maximize state owns the frame; keep it applied
                    // instead of writing frameGeometry.
                    applyMaximizeState(client, targetMaximizeMode, false);
                    continue;
                }
                applyMaximizeState(client, 0, false);
            }

            let output = getOutputFromSave(placement.serialNumber, placement.name);
            if (!output) continue;
            let global = output.mapToGlobal(Qt.point(placement.x, placement.y));
            let frame = client.frameGeometry;
            if (Math.abs(frame.x - global.x) > 1 || Math.abs(frame.y - global.y) > 1 || Math.abs(frame.width - placement.width) > 1 || Math.abs(frame.height - placement.height) > 1) {
                client.frameGeometry = Qt.rect(global.x, global.y, placement.width, placement.height);
                log('Enforced placement for ' + client.resourceClass);
            }
        }
    }

    function convertPlacementsFromSettings(savedPlacements) {
        let placements = {};
        for (let key in savedPlacements) {
            let saved = savedPlacements[key];
            placements[key] = {
                x            : saved.x,
                y            : saved.y,
                width        : saved.w,
                height       : saved.h,
                serialNumber : saved.s,
                name         : saved.n,
                lastUsed     : saved.u || 0,
                maximizeMode : saved.mx,
                tile         : saved.t ? {
                    quick  : saved.t.q == 1,
                    x      : saved.t.x,
                    y      : saved.t.y,
                    width  : saved.t.w,
                    height : saved.t.h,
                    left   : saved.t.l,
                    right  : saved.t.r,
                    top    : saved.t.t,
                    bottom : saved.t.b
                } : undefined
            };
        }
        return placements;
    }

    function convertPlacementsToSettings(placements) {
        let converted = {};
        for (let key in placements) {
            let placement = placements[key];
            converted[key] = {
                x : placement.x,
                y : placement.y,
                w : placement.width,
                h : placement.height,
                s : placement.serialNumber,
                n : placement.name,
                u : placement.lastUsed,
                mx: placement.maximizeMode,
                t : placement.tile ? {
                    q : placement.tile.quick ? 1 : 0,
                    x : placement.tile.x,
                    y : placement.tile.y,
                    w : placement.tile.width,
                    h : placement.tile.height,
                    l : placement.tile.left,
                    r : placement.tile.right,
                    t : placement.tile.top,
                    b : placement.tile.bottom
                } : undefined
            };
        }
        return converted;
    }

    function parseLiveBackups() {
        try {
            return JSON.parse(settings.rememberwindowpositions_liveBackups || "{}");
        } catch (e) {
            logE('Failed to parse live backups');
            return {};
        }
    }

    function findLiveBackupWindow(liveBackups, name, caption) {
        let app = liveBackups[name];
        return app && app.s ? app.s.find((s) => s.c == caption) : undefined;
    }

    function stringListToNormalAndWildcard(list) {
        let output = {
            normal: [],
            wildcard: []
        };
        let items = list.split(/\r?\n/);
        for (let i = 0; i < items.length; i++) {
            let item = items[i].trim();
            if (item && item.length > 0) {
                if (item.indexOf('*') >= 0) {
                    output.wildcard.push(tokenizeWildcards(item));
                } else {
                    output.normal.push(item);
                }
            }
        }
        return output;
    }

    function tokenizeWildcards(name) {
        let nextIsNew = true;
        let token = '';
        let tokens = [];
        for (let i = 0; i < name.length; i++) {
            let character = name[i];
            if (character == '*') {
                if (nextIsNew) {
                    tokens.push('*');
                } else {
                    tokens.push(token);
                    tokens.push('*');
                }
                token = '';
                nextIsNew = true;
            } else {
                if (nextIsNew) {
                    token = character;
                } else {
                    token += character;
                }
                nextIsNew = false;
            }
        }
        if (token.length > 0) {
            tokens.push(token);
        }

        return tokens;
    }

    function loadConfig() {
        log('Loading configuration');
        const browserList = "brave-browser\norg.mozilla.firefox\nfirefox\nvivaldi-stable\nlibrewolf\nchromium-browser\nChromium-browser\ngoogle-chrome\nmicrosoft-edge\nMullvad Browser\nOpera\nio.github.ungoogled_software.ungoogled_chromium\napp.zen_browser.zen\nwaterfox-default";
        config = {
            // user settings
            restoreType: KWin.readConfig("restoreType", 2),
            restoreSize: KWin.readConfig("restoreSize", true),
            restoreVirtualDesktop: KWin.readConfig("restoreVirtualDesktop", true),
            moveVirtualDesktop: KWin.readConfig("moveVirtualDesktop", false),
            restoreActivities: KWin.readConfig("restoreActivities", true),
            moveActivity: KWin.readConfig("moveActivity", false),
            restoreMinimized: KWin.readConfig("restoreMinimized", true),
            restoreKeepAbove: KWin.readConfig("restoreKeepAbove", true),
            restoreKeepBelow: KWin.readConfig("restoreKeepBelow", true),
            restoreNoBorder: KWin.readConfig("restoreNoBorder", true),
            restoreWindowsWithoutCaption: KWin.readConfig("restoreWindowsWithoutCaption", true),
            restoreTile: KWin.readConfig("restoreTile", true),
            restoreResizedQuickTile: KWin.readConfig("restoreResizedQuickTile", false),
            restoreMouseTiler: KWin.readConfig("restoreMouseTiler", true),
            restoreTransient: KWin.readConfig("restoreTransient", false),
            restoreModal: KWin.readConfig("restoreModal", false),
            ignoreNumbers: KWin.readConfig("ignoreNumbers", true),
            minimumCaptionMatch: KWin.readConfig("minimumCaptionMatch", 0),
            multiMonitorType: KWin.readConfig("multiMonitorType", 0),
            printType: KWin.readConfig("printType", 0),
            instantRestore: KWin.readConfig("instantRestore", true),
            multiWindowRestoreAttemptsDefault: KWin.readConfig("multiWindowRestoreAttempts", 5),
            usePerfectMultiWindowRestore: KWin.readConfig("usePerfectMultiWindowRestore", true),
            perfectMultiWindowRestoreAttemptsDefault: KWin.readConfig("perfectMultiWindowRestoreAttempts", 12),
            perfectMultiWindowRestoreList: stringListToNormalAndWildcard(KWin.readConfig("perfectMultiWindowRestoreList", browserList)),
            loginBoost: KWin.readConfig("loginBoost", true),
            loginBoostMultiplier: KWin.readConfig("loginBoostMultiplier", 2),
            sessionStartBlock: KWin.readConfig("sessionStartBlock", false),
            sessionStartBlockTime: KWin.readConfig("sessionStartBlockTime", 25),
            sessionRestore: KWin.readConfig("sessionRestore", false),
            sessionRestoreSize: KWin.readConfig("sessionRestoreSize", true),
            sessionRestoreVirtualDesktop: KWin.readConfig("sessionRestoreVirtualDesktop", true),
            sessionRestoreActivities: KWin.readConfig("sessionRestoreActivities", true),
            sessionRestoreMinimized: KWin.readConfig("sessionRestoreMinimized", true),
            sessionRestoreKeepAbove: KWin.readConfig("sessionRestoreKeepAbove", true),
            sessionRestoreKeepBelow: KWin.readConfig("sessionRestoreKeepBelow", true),
            sessionRestoreNoBorder: KWin.readConfig("sessionRestoreNoBorder", true),
            sessionRestoreTime: KWin.readConfig("sessionRestoreTime", 25),
            blacklist: stringListToNormalAndWildcard(KWin.readConfig("blacklist", "org.kde.spectacle\norg.kde.polkit-kde-authentication-agent-1\nsteam*\norg.kde.plasmashell\nkwin\nksmserver\nsystemsettings\nkcm_kwinrules\norg.kde.kmenuedit\norg.kde.ark\norg.kde.plasma.emojier\norg.freedesktop.impl.portal.desktop.kde")),
            whitelist: stringListToNormalAndWildcard(KWin.readConfig("whitelist", browserList)),
            printApplicationNameToLog: KWin.readConfig("printApplicationNameToLog", true),
            printMonitorInfoToLog: KWin.readConfig("printMonitorInfoToLog", false),
            onlySaveOnShutdown: KWin.readConfig("onlySaveOnShutdown", false),
            liveBackup: KWin.readConfig("liveBackup", true),
            liveBackupInterval: KWin.readConfig("liveBackupInterval", 30),
            blockLiveBackupOnFullscreen: KWin.readConfig("blockLiveBackupOnFullscreen", true),
            // confidence
            confidence: [
                { caption: 100, matchingDimentions: 2, allowHeightShrinking: false }, // Caption and size match
                { caption: 100, matchingDimentions: 2, allowHeightShrinking: true  }, // Caption, width and shrinked height match
                { caption: 100, matchingDimentions: 1, allowHeightShrinking: false }, // Caption match and width or height match
                { caption: 100, matchingDimentions: 0, allowHeightShrinking: false }, // Caption match
                { caption:  85, matchingDimentions: 2, allowHeightShrinking: false }, // Partial caption match and size match
                { caption:  85, matchingDimentions: 2, allowHeightShrinking: true  }, // Partial caption match and width and shrinked height match
                { caption:  85, matchingDimentions: 1, allowHeightShrinking: false }, // Partial caption match and width or height match
                { caption:  85, matchingDimentions: 0, allowHeightShrinking: false }, // Partial caption match
                { caption:  50, matchingDimentions: 0, allowHeightShrinking: false }, // Half caption match
                { caption:   0, matchingDimentions: 2, allowHeightShrinking: false }, // Size match
                { caption:   0, matchingDimentions: 2, allowHeightShrinking: true  }, // With and partial height match
                { caption:   0, matchingDimentions: 1, allowHeightShrinking: false }, // Width or height match
                { caption:   0, matchingDimentions: 0, allowHeightShrinking: true  }  // Pick anything - this is a fallback and must always be the last option
            ],
            // window list
            windows: {},
            overrides: {}
        }
        // convert user setting to simple booleans
        config.appsAll = config.restoreType == 0;
        config.appsMultiWindowOnly = config.restoreType == 1;
        config.appsNotBlacklisted = config.restoreType == 2;
        config.appsWhitelistedOnly = config.restoreType == 3;
        config.printAllWindows = config.printType == 1;
        config.perScreenRestore = config.multiMonitorType == 0 || config.multiMonitorType == 2;
        config.rememberOnlyScreenName = config.multiMonitorType == 2;
        config.perDisplayConfigRestore = config.multiMonitorType == 3;
        config.multiWindowRestoreAttempts = config.loginBoost ? config.loginBoostMultiplier * config.multiWindowRestoreAttemptsDefault : config.multiWindowRestoreAttemptsDefault;
        config.perfectMultiWindowRestoreAttempts = config.loginBoost ? config.loginBoostMultiplier * config.perfectMultiWindowRestoreAttemptsDefault : config.perfectMultiWindowRestoreAttemptsDefault;
        config.loginOverride = true;
        // log('Whitelist: ' + JSON.stringify(config.whitelist));
        logMode();

        defaultConfig = {
            override: false,
            rememberOnClose: true,
            rememberNever: false,
            rememberAlways: false,
            position: true,
            size: config.restoreSize,
            desktop: config.restoreVirtualDesktop,
            activity: config.restoreActivities,
            minimized: config.restoreMinimized,
            keepAbove: config.restoreKeepAbove,
            keepBelow: config.restoreKeepBelow,
            noBorder: config.restoreNoBorder
        };
    }

    function isValidWindow(client) {
        if (!client) return false;
        if (!client.normalWindow) return false;
        if (!config.restoreModal && client.modal) return false;
        if (!config.restoreTransient && client.transient) return false;
        if (client.popupWindow) return false;
        if (client.skipTaskbar) return false;
        if (!client.resourceClass) return false;
        if (client.resourceClass.trim().length == 0) return false;

        return true;
    }

    function matchCaption(a, b) {
        if (a === b) return 100;
        if (!a || !b) return 0;

        let lengthA = a.length;
        let lengthB = b.length;
        let lengthMin = Math.min(lengthA, lengthB);
        let lengthMax = Math.max(lengthA, lengthB);

        if (lengthMin > 0) {
            let match = 0;
            let matchReverse = 0;

            for (let i = 0; i < lengthMin; i++) {
                if (a[i] === b[i]) match++;
                if (a[lengthA - i - 1] === b[lengthB - i - 1]) matchReverse++;
            }

            let bestMatch = Math.max(match, matchReverse);
            return Math.max(Math.min((bestMatch * 100 / lengthMax), 100), 0);
        }

        return 0;
    }

    function matchCaptionIgnoreNumbers(a, b) {
        if (!a || !b) return 0;
        return matchCaption(a.replace(/\d+/g, ''), b.replace(/\d+/g, ''));
    }

    function getHighestCaptionScore(windowData, client, ignoreMatched, returnIndex = false) {
        var highestScore = 0;
        var highestIndex = -1;
        var matchingDimentions = 0;

        for (let i = 0; i < windowData.saved.length; i++) {
            if (ignoreMatched && windowData.saved[i].alreadyMatched) {
                continue;
            }
            let score = matchCaption(windowData.saved[i].caption, client.caption);
            if (score > highestScore) {
                highestScore = score;
                highestIndex = i;
                matchingDimentions = getSavedSizeMatch(windowData.saved[i], client);
            } else if (score == highestScore && matchingDimentions < 2) {
                var currentMatchingDimentions = getSavedSizeMatch(windowData.saved[i], client);
                if (currentMatchingDimentions > matchingDimentions) {
                    highestIndex = i;
                    matchingDimentions = currentMatchingDimentions;
                }
            }
        }

        if (highestIndex >= 0) {
            log('getHighestCaptionScore highestScore: ' + highestScore + ' caption client: ' + client.caption + ' caption save: ' + windowData.saved[highestIndex].caption);
        }

        return returnIndex ? [highestScore, highestIndex] : highestScore;
    }

    function getHighestCaptionScoreIgnoreNumbers(windowData, client, ignoreMatched, returnIndex = false) {
        var highestScore = 0;
        var highestIndex = -1;
        var matchingDimentions = 0;

        for (let i = 0; i < windowData.saved.length; i++) {
            if (ignoreMatched && windowData.saved[i].alreadyMatched) {
                continue;
            }
            let score = matchCaptionIgnoreNumbers(windowData.saved[i].caption, client.caption);
            if (score > highestScore) {
                highestScore = score;
                highestIndex = i;
                matchingDimentions = getSavedSizeMatch(windowData.saved[i], client);
            } else if (score == highestScore && matchingDimentions < 2) {
                var currentMatchingDimentions = getSavedSizeMatch(windowData.saved[i], client);
                if (currentMatchingDimentions > matchingDimentions) {
                    highestIndex = i;
                    matchingDimentions = currentMatchingDimentions;
                }
            }
        }

        if (highestIndex >= 0) {
            log('getHighestCaptionScoreIgnoreNumbers highestScore: ' + highestScore + ' caption client: ' + client.caption + ' caption save: ' + windowData.saved[highestIndex].caption);
        }

        return returnIndex ? [highestScore, highestIndex] : highestScore;
    }

    function getOutputFromSave(serialNumber, name, applicationName) {
        if (config.printMonitorInfoToLog) {
            console.warn('RememberWindowPositions - window saved screen serialNumber: ' + serialNumber + ' name: ' + name + ' application name: ' + applicationName);
        }
        let screens = Workspace.screens;
        var serialNumberMatchIndex = -1;
        var nameMatchIndex = -1;
        for (var i = 0; i < screens.length; i++) {
            if (config.printMonitorInfoToLog) {
                console.warn('RememberWindowPositions - screen #' + i + ' serialNumber: ' + screens[i].serialNumber + ' name: ' + screens[i].name);
            }
            if (screens[i].serialNumber == serialNumber) {
                serialNumberMatchIndex = i;
            }
            if (screens[i].name == name) {
                if (serialNumberMatchIndex == i) {
                    return screens[i];
                } else {
                    nameMatchIndex = i;
                }
            }
        }

        if (serialNumberMatchIndex != -1) {
            return screens[serialNumberMatchIndex];
        } else if ((config.rememberOnlyScreenName || config.perDisplayConfigRestore) && nameMatchIndex != -1) {
            return screens[nameMatchIndex];
        }

        if (config.printMonitorInfoToLog) {
            console.warn('RememberWindowPositions - failed to find screen - only window size will be restored');
        }

        return null;
    }

    function setAutoTilerRestoredFlag(client) {
        if (!client.mt_autoRestore) {
            client.mt_autoRestore = 512;
        } else if ((client.mt_autoRestore & 512) != 512) {
            client.mt_autoRestore |= 512;
        }
    }

    function restoreWindowPlacement(saveData, client, captionScore, windowConfig, restoreZ = true, moveVirtualDesktop = false, moveActivity = false) {
        if (!client) return;
        if (client.deleted) return;
        if (!saveData) return;
        if (client.rwp_restoreBlocked) return;
        // The user already placed this window by hand - never snap it back.
        if (client.rwp_userInteracted) return;
        if (captionScore < config.minimumCaptionMatch) return;
        if (!config.restoreWindowsWithoutCaption && (!client.caption || client.caption.trim().length == 0)) return;
        updateDisplayConfigKey();
        let positionRestored = false;
        let sizeRestored = false;
        let maximizeRestored = false;
        let virtualDesktopRestored = false;
        let minimizedRestored = false;
        let keepAboveRestored = false;
        let keepBelowRestored = false;
        let noBorderRestored = false;
        let zRestored = false;

        let restoreSession = saveData.sessionRestore ? config.loginOverride : false;
        log('restoreWindowPlacement restoreSession: ' + restoreSession + ' saveData.sessionRestore: ' + saveData.sessionRestore + ' config.loginOverride: ' + config.loginOverride);
        let restoreSize = restoreSession ? config.sessionRestoreSize : windowConfig.size;
        let restoreDesktop = restoreSession ? config.sessionRestoreVirtualDesktop : windowConfig.desktop;
        let restoreActivities = restoreSession ? config.sessionRestoreActivities : windowConfig.activity;
        let restoreMinimized = restoreSession ? config.sessionRestoreMinimized : windowConfig.minimized;
        let restoreKeepAbove = restoreSession ? config.sessionRestoreKeepAbove : windowConfig.keepAbove;
        let restoreKeepBelow = restoreSession ? config.sessionRestoreKeepBelow : windowConfig.keepBelow;
        let restoreNoBorder = restoreSession ? config.sessionRestoreNoBorder : windowConfig.noBorder;

        let mouseTilerAutoTilePreventsRestore = false;

        log('saveData.mouseTilerAuto: ' + saveData.mouseTilerAuto + ' config.restoreMouseTiler: ' + config.restoreMouseTiler + ' client.mt_autoRestore: ' + client.mt_autoRestore);
        if (config.restoreMouseTiler) {
            if (saveData.mouseTilerAuto > 0) {
                if ((saveData.mouseTilerAuto & 512) != 512 && (saveData.mouseTilerAuto & 128) != 128) {
                    // Mouse Auto Tiler was detected last app sessions - prevent restoring minimized
                    restoreMinimized = false;
                    // Prevent second wave restoration
                    saveData.mouseTilerAuto |= 1024;
                }
                if (!client.mt_autoRestore) {
                    client.mt_autoRestore = saveData.mouseTilerAuto | 512;
                } else if ((saveData.mouseTilerAuto & 1024) == 1024) {
                    // Mouse Auto Tiler was detected last app session - do not restore anything again
                    client.mt_autoRestore &= ~1024;
                    mouseTilerAutoTilePreventsRestore = true;
                }
            }
        }

        setAutoTilerRestoredFlag(client);

        if (!mouseTilerAutoTilePreventsRestore) {
            // Restore noBorder
            if (saveData.noBorder && restoreNoBorder) {
                log('Attempting to restore window noBorder');
                client.noBorder = true;
                noBorderRestored = true;
            }

            // Restore frame geometry
            // A placement saved for the current display configuration takes
            // priority, then the legacy single save (relative to its output),
            // then the last global position.
            let perConfigPlacement;
            if (config.perDisplayConfigRestore) {
                perConfigPlacement = getPlacementForSave(saveData);
            }
            let placement = perConfigPlacement;
            if (!placement && (config.perScreenRestore || config.perDisplayConfigRestore) && saveData.position) {
                placement = saveData.position;
            }
            log('Restoring frame geometry from ' + (perConfigPlacement ? 'display configuration placement' : placement ? 'legacy placement' : 'global position'));
            let savedWidth = placement && placement.width != undefined ? placement.width : saveData.width;
            let savedHeight = placement && placement.height != undefined ? placement.height : saveData.height;
            let targetMaximizeMode = perConfigPlacement && perConfigPlacement.maximizeMode !== undefined ? perConfigPlacement.maximizeMode : undefined;
            if (targetMaximizeMode !== undefined) {
                maximizeRestored = applyMaximizeState(client, targetMaximizeMode, true);
            }
            let geometryOwnedByMaximize = targetMaximizeMode !== undefined && targetMaximizeMode != 0;

            if (geometryOwnedByMaximize) {
                // KWin computes the frame of a maximized window itself; a raw
                // frameGeometry write here would only fight the maximize state.
                log('Skipping frame geometry restore - the maximize state owns the frame');
            } else if (placement) {
                log('Restoring frame geometry based on screen position');
                let output = getOutputFromSave(placement.serialNumber, placement.name, client.resourceClass);
                let positionGlobal = output != null ? output.mapToGlobal(Qt.point(placement.x, placement.y)) : client.pos;
                log('- positionGlobal: ' + positionGlobal);
                if (windowConfig.position && restoreSize) {
                    if (client.x != positionGlobal.x || client.y != positionGlobal.y || client.width != savedWidth || client.height != savedHeight) {
                        log('Attempting to restore window size and position');
                        positionRestored = client.x != positionGlobal.x || client.y != positionGlobal.y;
                        sizeRestored = client.width != savedWidth || client.height != savedHeight;
                        client.frameGeometry = Qt.rect(positionGlobal.x, positionGlobal.y, savedWidth, savedHeight);
                    }
                } else if (restoreSize) {
                    if (client.width != savedWidth || client.height != savedHeight) {
                        log('Attempting to restore window size');
                        client.frameGeometry = Qt.rect(client.x, client.y, savedWidth, savedHeight);
                        sizeRestored = true;
                    }
                } else if (windowConfig.position && (client.x != positionGlobal.x || client.y != positionGlobal.y)) {
                    log('Attempting to restore window position');
                    client.frameGeometry = Qt.rect(positionGlobal.x, positionGlobal.y, client.width, client.height);
                    positionRestored = true;
                }
            } else {
                log('Restoring frame geometry based on global position');
                if (windowConfig.position && restoreSize) {
                    if (client.x != saveData.x || client.y != saveData.y || client.width != savedWidth || client.height != savedHeight) {
                        log('Attempting to restore window size and position');
                        positionRestored = client.x != saveData.x || client.y != saveData.y;
                        sizeRestored = client.width != savedWidth || client.height != savedHeight;
                        client.frameGeometry = Qt.rect(saveData.x, saveData.y, savedWidth, savedHeight);
                    }
                } else if (restoreSize) {
                    if (client.width != savedWidth || client.height != savedHeight) {
                        log('Attempting to restore window size');
                        client.frameGeometry = Qt.rect(client.x, client.y, savedWidth, savedHeight);
                        sizeRestored = true;
                    }
                } else if (windowConfig.position && (client.x != saveData.x || client.y != saveData.y)) {
                    log('Attempting to restore window position');
                    client.frameGeometry = Qt.rect(saveData.x, saveData.y, client.width, client.height);
                    positionRestored = true;
                }
            }

            // Restore activities
            if (restoreActivities) {
                if (saveData.activities && client.activities) {
                    log('Attempting to restore window activities');
                    let activities = [];
                    let activitiesLength = saveData.activities.length;
                    if (activitiesLength > 0) {
                        for (let i = 0; i < activitiesLength; i++) {
                            if (Workspace.activities.includes(saveData.activities[i])) {
                                activities.push(saveData.activities[i]);
                            }
                        }
                    }
                    if (JSON.stringify(client.activities) != JSON.stringify(activities)) {
                        client.activities = activities;
                        if (moveActivity && !activities.includes(Workspace.currentActivity)) {
                            Workspace.currentActivity = activities[0];
                        }
                    }
                }
            }

            // Restore virtual desktop
            if (restoreDesktop) {
                let desktopNumber = client.onAllDesktops ? -1 : client.desktops[0].x11DesktopNumber;
                if (saveData.desktopNumber != desktopNumber) {
                    if (saveData.desktopNumber == -1) {
                        log('Attempting to restore window on all virtual desktops');
                        client.onAllDesktops = true;
                        virtualDesktopRestored = true;
                    } else {
                        log('Attempting to restore window virtual desktop');
                        let desktop = Workspace.desktops.find((d) => d.x11DesktopNumber == saveData.desktopNumber);
                        if (desktop) {
                            let desktops = [desktop];
                            if (JSON.stringify(desktops) != JSON.stringify(client.desktops)) {
                                client.desktops = desktops;
                                virtualDesktopRestored = true;
                                if (moveVirtualDesktop) {
                                    Workspace.currentDesktop = desktop;
                                }
                            }
                        } else {
                            logE('Failed to restore window virtual desktop');
                        }
                    }
                }
            }

            // Restore screen
            // - this seems to be handled by restoring frame geometry as it spans all screens - if anything changes will have to implement this

            // Restore z-index
            if (restoreZ) {
                log('Attempting to restore window z-index');
                Workspace.raiseWindow(client);
                client.demandsAttention = false;
                zRestored = true;
            }

            // Restore minimized
            if (saveData.minimized && restoreMinimized) {
                log('Attempting to restore window minimized');
                client.minimized = true;
                minimizedRestored = true;
            }

            // Restore keepAbove
            if (saveData.keepAbove && restoreKeepAbove) {
                log('Attempting to restore window keepAbove');
                client.keepAbove = true;
                keepAboveRestored = true;
            }

            // Restore keepBelow
            if (saveData.keepBelow && restoreKeepBelow) {
                log('Attempting to restore window keepBelow');
                client.keepBelow = true;
                keepBelowRestored = true;
            }

            let tile = !geometryOwnedByMaximize && config.perDisplayConfigRestore ? (placement && placement.tile ? placement.tile : undefined) : saveData.tile;
            if (!geometryOwnedByMaximize && tile && config.restoreTile && (!client.tile || config.restoreResizedQuickTile)) {
                log('Attemptying to restore tile: ' + JSON.stringify(tile));
                if (tile.quick && config.restoreResizedQuickTile || Math.ceil(client.frameGeometry.x) >= Math.floor(tile.x) && Math.ceil(client.frameGeometry.y) >= Math.floor(tile.y) && Math.floor(client.frameGeometry.x + client.frameGeometry.width) <= Math.ceil(tile.x + tile.width) && Math.floor(client.frameGeometry.y + client.frameGeometry.height) <= Math.ceil(tile.y + tile.height)) {
                    if (tile.quick) {
                        let clientArea = Workspace.clientArea(KWin.FullScreenArea, client.output, Workspace.currentDesktop);
                        let tileX = Math.max(tile.x, clientArea.left);
                        let tileY = Math.max(tile.y, clientArea.top);
                        let tileWidth = tile.width - (tileX - tile.x);
                        if (tileX + tileWidth > clientArea.right) {
                            tileWidth = clientArea.right - tileX;
                        }
                        let tileHeight = tile.height - (tileY - tile.y);
                        if (tileY + tileHeight > clientArea.bottom) {
                            tileHeight = clientArea.bottom - tileY;
                        }
                        if (
                            config.restoreResizedQuickTile ||
                            Math.abs(client.frameGeometry.x - tileX) < 0.001 &&
                            Math.abs(client.frameGeometry.y - tileY) < 0.001 &&
                            Math.abs(client.frameGeometry.width - tileWidth) < 0.001 &&
                            Math.abs(client.frameGeometry.height - tileHeight) < 0.001
                            ) {
                            Workspace.activeWindow = client;
                            if (client.tile) {
                                client.tile = null;
                            }
                            if (tile.left) {
                                if (tile.top) {
                                    Workspace.slotWindowQuickTileTopLeft();
                                } else if (tile.bottom) {
                                    Workspace.slotWindowQuickTileBottomLeft();
                                } else {
                                    Workspace.slotWindowQuickTileLeft();
                                }
                            } else if (tile.right) {
                                if (tile.top) {
                                    Workspace.slotWindowQuickTileTopRight();
                                } else if (tile.bottom) {
                                    Workspace.slotWindowQuickTileBottomRight();
                                } else {
                                    Workspace.slotWindowQuickTileRight();
                                }
                            } else if (tile.top) {
                                Workspace.slotWindowQuickTileTop();
                            } else if (tile.bottom) {
                                Workspace.slotWindowQuickTileBottom();
                            }
                        } else {
                            log('Unable to restore quick tile position: ' + JSON.stringify(client.frameGeometry) + ' - ' + JSON.stringify(tile));
                        }
                    } else {
                        let tiling = Workspace.tilingForScreen(client.output);
                        let bestTile = tiling.bestTileForPosition(client.x + client.width / 2, client.y + client.height / 2);
                        if (bestTile) {
                            let absoluteGeometry = bestTile.absoluteGeometry;
                            if (Math.abs(absoluteGeometry.x - tile.x) < 0.001 && Math.abs(absoluteGeometry.y - tile.y) < 0.001 && Math.abs(absoluteGeometry.width - tile.width) < 0.001 && Math.abs(absoluteGeometry.height - tile.height) < 0.001) {
                                client.tile = bestTile;
                            } else {
                                log('Unable to restore shift tile position: ' + JSON.stringify(client.frameGeometry) + ' ' + JSON.stringify(tile));
                            }
                        } else {
                            log('Unable to restore shift tile position no bestTileForPosition: ' + JSON.stringify(client.frameGeometry) + ' ' + JSON.stringify(tile));
                        }
                    }
                    if (client.tile) {
                        log('Restored tile position: ' + JSON.stringify(client.tile.absoluteGeometry));
                    }
                } else {
                    log('Unable to restore tile position: ' + JSON.stringify(client.frameGeometry) + ' ' + JSON.stringify(tile));
                }
            }

            if (config.perDisplayConfigRestore && perConfigPlacement && perConfigPlacement.width && perConfigPlacement.height && (windowConfig.position || restoreSize) && !client.tile && (geometryOwnedByMaximize || isClientWithinScreens(client))) {
                client.rwp_placement = perConfigPlacement;
                client.rwp_enforceUntil = Date.now() + 30000;
            }

            // Do not leave the window outside the current screens. A maximized
            // frame is computed by KWin, so clamping it would only fight it.
            if (!geometryOwnedByMaximize && config.perDisplayConfigRestore && !isClientWithinScreens(client)) {
                log('Clamping window to the active screen');
                let screen = getTargetScreenForClient(client);
                if (screen) {
                    clampClientToScreen(client, screen);
                }
            }
        }

        logE(client.resourceClass + ' restored - z: ' + zRestored + ' positon: ' + positionRestored + ' size: ' + sizeRestored + ' maximize: ' + maximizeRestored + ' desktop: ' + virtualDesktopRestored + ' minimized: ' + minimizedRestored + ' keepAbove: ' + keepAboveRestored + ' keepBelow: ' + keepBelowRestored + ' noBorder: ' + noBorderRestored + ' caption score: ' + captionScore + ' internalId: ' + client.internalId);
        log('- caption   save: ' + saveData.caption);
        log('- caption window: ' + client.caption);
    }

    function convertTileData(client) {
        if (!client.tile) return undefined;
        let converted = {};
        let tiling = Workspace.tilingForScreen(client.output);
        let tile = tiling.bestTileForPosition(client.x + client.width / 2, client.y + client.height / 2);
        let absoluteGeometry = client.tile.absoluteGeometry;
        let relativeGeometry = client.tile.relativeGeometry;

        if (tile && absoluteGeometry === tile.absoluteGeometry) {
            log('convertTileData found matching screen tile: ' + JSON.stringify(tile.absoluteGeometry));
            converted.quick = false;
            converted.x = absoluteGeometry.x;
            converted.y = absoluteGeometry.y;
            converted.width = absoluteGeometry.width;
            converted.height = absoluteGeometry.height;
        } else if (
            (Math.abs(relativeGeometry.x) < 0.001 || Math.abs(relativeGeometry.x - 0.5) < 0.001) &&
            (Math.abs(relativeGeometry.y) < 0.001 || Math.abs(relativeGeometry.y - 0.5) < 0.001) &&
            (Math.abs(relativeGeometry.width - 0.5) < 0.001 || Math.abs(relativeGeometry.width - 1) < 0.001) &&
            (Math.abs(relativeGeometry.height - 0.5) < 0.001 || Math.abs(relativeGeometry.height - 1) < 0.001)
            ) {
            let left = Math.abs(relativeGeometry.x) < 0.001 && (relativeGeometry.x + relativeGeometry.width) < 0.999;
            let right = relativeGeometry.x >= 0.001 && Math.abs(relativeGeometry.x + relativeGeometry.width - 1) < 0.001;
            let top = Math.abs(relativeGeometry.y) < 0.001 && (relativeGeometry.y + relativeGeometry.height) < 0.999;
            let bottom = relativeGeometry.y >= 0.001 && Math.abs(relativeGeometry.y + relativeGeometry.height - 1) < 0.001;
            log('convertTileData found matching edge tile left: ' + left + ' right: ' + right + ' top: ' + top + ' bottom: ' + bottom);
            converted.quick = true;
            converted.x = absoluteGeometry.x;
            converted.y = absoluteGeometry.y;
            converted.width = absoluteGeometry.width;
            converted.height = absoluteGeometry.height;
            converted.left = left;
            converted.right = right;
            converted.top = top;
            converted.bottom = bottom;
        } else if (
            config.restoreResizedQuickTile &&
            (Math.abs(relativeGeometry.x) < 0.001 || Math.abs(relativeGeometry.x + relativeGeometry.width - 1) < 0.001) &&
            (Math.abs(relativeGeometry.y) < 0.001 || Math.abs(relativeGeometry.y + relativeGeometry.height - 1) < 0.001)
            ) {
            let left = Math.abs(relativeGeometry.x) < 0.001 && (relativeGeometry.x + relativeGeometry.width) < 0.999;
            let right = relativeGeometry.x >= 0.001 && Math.abs(relativeGeometry.x + relativeGeometry.width - 1) < 0.001;
            let top = Math.abs(relativeGeometry.y) < 0.001 && (relativeGeometry.y + relativeGeometry.height) < 0.999;
            let bottom = relativeGeometry.y >= 0.001 && Math.abs(relativeGeometry.y + relativeGeometry.height - 1) < 0.001;
            log('convertTileData found matching resized edge tile left: ' + left + ' right: ' + right + ' top: ' + top + ' bottom: ' + bottom);
            converted.quick = true;
            converted.x = absoluteGeometry.x;
            converted.y = absoluteGeometry.y;
            converted.width = absoluteGeometry.width;
            converted.height = absoluteGeometry.height;
            converted.left = left;
            converted.right = right;
            converted.top = top;
            converted.bottom = bottom;
        } else {
            log('convertTileData failed to convert! ' + JSON.stringify(relativeGeometry));
            return undefined;
        }
        log('convertTileData converted: ' + JSON.stringify(converted));
        return converted;
    }

    function printTilesForRoot(rootTile) {
        if (rootTile) {
            let allTiles = [rootTile];
            var i = 0;
            do {
                logE('Tile ' + i + ' children: ' + allTiles[i].tiles.length + ' tile: ' + allTiles[i]);
                if (allTiles[i].tiles.length > 0) {
                    allTiles.push(...allTiles[i].tiles);
                }
                i++;
            } while (i < allTiles.length);

            for (i = 0; i < allTiles.length; i++) {
                logE('Tile ' + i + ' info: ' + allTiles[i] + ' relative: ' + JSON.stringify(allTiles[i].relativeGeometry) + ' ');
            }
        }
    }

    function twoWayMatch(windowData, confidence, minConfidence) {
        let results = [];
        let loadingIndex = 0;

        while (loadingIndex < windowData.loading.length) {
            var highestSaveCaptionScore = -1;
            var highestSaveMatchingDimentions = 0;
            var highestSaveIndex = -1;
            var saveFound = false;
            var loadingFound = false;

            // Find highest matching save for current loading window
            let loading = windowData.loading[loadingIndex];
            if (loading.rwp_save) {
                highestSaveIndex = windowData.saved.indexOf(loading.rwp_save);
                if (highestSaveIndex >= 0) {
                    log('twoWayMatch found instant match - loading caption: ' + windowData.loading[loadingIndex].caption + ' saved caption: ' + windowData.saved[highestSaveIndex].caption);
                    results.push({ loading: windowData.loading.splice(loadingIndex, 1)[0], saved: windowData.saved.splice(highestSaveIndex, 1)[0], captionScore: 100 });
                    delete loading.rwp_save;
                    continue;
                }
            }
            for (let saveIndex = 0; saveIndex < windowData.saved.length; saveIndex++) {
                let saved = windowData.saved[saveIndex];
                if (saved.alreadyMatched) continue; // Already matched
                let savedSize = getSavedSize(saved);
                let matchingDimentions = 0;
                if (savedSize[0] == loading.width) matchingDimentions++;
                if (savedSize[1] == loading.height || confidence.allowHeightShrinking && Math.abs(savedSize[1] - loading.height) < 60) matchingDimentions++;
                if (matchingDimentions < confidence.matchingDimentions) continue;
                let captionScore = config.ignoreNumbers ? matchCaptionIgnoreNumbers(saved.caption, loading.caption) : matchCaption(saved.caption, loading.caption);
                if (captionScore < confidence.caption) continue;
                if (saved.singleWindow && captionScore < 100) continue;

                if (captionScore >= highestSaveCaptionScore) {
                    if (matchingDimentions > highestSaveMatchingDimentions || captionScore > highestSaveCaptionScore) {
                        highestSaveCaptionScore = captionScore;
                        highestSaveMatchingDimentions = matchingDimentions;
                        highestSaveIndex = saveIndex;
                        saveFound = true;
                    }
                }
            }

            if (saveFound) {
                log('twoWayMatch found save - loading caption: ' + windowData.loading[loadingIndex].caption + ' saved caption: ' + windowData.saved[highestSaveIndex].caption);

                // Make sure the save does not have a better matching loading window
                var highestLoadingCaptionScore = highestSaveCaptionScore;
                var highestLoadingMatchingDimentions = highestSaveMatchingDimentions;
                var highestLoadingIndex = loadingIndex;
                let saved = windowData.saved[highestSaveIndex];

                for (let loadingReverseMatchIndex = 0; loadingReverseMatchIndex < windowData.loading.length; loadingReverseMatchIndex++) {
                    let loading = windowData.loading[loadingReverseMatchIndex];
                    if (loading.rwp_save) continue; // Already matched
                    let savedSize = getSavedSize(saved);
                    let matchingDimentions = 0;
                    if (savedSize[0] == loading.width) matchingDimentions++;
                    if (savedSize[1] == loading.height || confidence.allowHeightShrinking && Math.abs(savedSize[1] - loading.height) < 60) matchingDimentions++;
                    if (matchingDimentions < confidence.matchingDimentions) continue;
                    let captionScore = config.ignoreNumbers ? matchCaptionIgnoreNumbers(saved.caption, loading.caption) : matchCaption(saved.caption, loading.caption);
                    if (captionScore < confidence.caption) continue;

                    if (captionScore >= highestLoadingCaptionScore) {
                        if (matchingDimentions > highestLoadingMatchingDimentions || captionScore > highestLoadingCaptionScore) {
                            highestLoadingCaptionScore = captionScore;
                            highestLoadingMatchingDimentions = matchingDimentions;
                            highestLoadingIndex = loadingReverseMatchIndex;
                            loadingFound = true;
                        }
                    }
                }

                log('twoWayMatch found reverse - loading caption: ' + windowData.loading[highestLoadingIndex].caption + ' saved caption: ' + windowData.saved[highestSaveIndex].caption);

                log('Highest caption score: ' + highestLoadingCaptionScore + ' matching dimentions: ' + highestLoadingMatchingDimentions + ' best match for: ' + (loadingFound ? 'saved' : 'loading') + ' saved caption: ' + saved.caption);
                if (highestLoadingCaptionScore >= minConfidence) {
                    results.push({ loading: windowData.loading.splice(highestLoadingIndex, 1)[0], saved: windowData.saved.splice(highestSaveIndex, 1)[0], captionScore: highestLoadingCaptionScore });
                    // Do not increase loadingIndex since we need to match first item again
                } else {
                    loadingIndex++;
                }
            } else {
                // No save for given confidence level found
                loadingIndex++;
            }
        }

        if (results.length > 0) {
            log('Two way match - caption: ' + confidence.caption + ' matching dimentions: ' + confidence.matchingDimentions + ' allow height shrinking: ' + confidence.allowHeightShrinking + ' matches: ' + results.length);
        }

        return results;
    }

    function restoreWindowsBasedOnConfidence(clientName, expectedConfidence, minConfidence, repeats) {
        updateDisplayConfigKey();
        let windowData = config.windows[clientName];
        logE('Timeout restore for client: ' + clientName + ' loading count: ' + windowData.loading.length + ' expectedConfidence: ' + expectedConfidence + ' minConfidence: ' + minConfidence + ' repeats: ' + repeats);

        if (expectedConfidence > 0 && repeats > 0) {
            if (windowData.restoredTotal == windowData.windowCountLastSession - 1 && windowData.loading.length == windowData.windowCountLastSession && windowData.saved.length == windowData.windowCountLastSession) {
                log('Only a single window unmatched - restore it even if not matching...');
            } else {
                if (windowData.lastNonMatchingIndex != undefined && !windowData.loading[windowData.lastNonMatchingIndex].rwp_save && (config.ignoreNumbers ? getHighestCaptionScoreIgnoreNumbers(windowData, windowData.loading[windowData.lastNonMatchingIndex], true) : getHighestCaptionScore(windowData, windowData.loading[windowData.lastNonMatchingIndex], true)) < expectedConfidence) {
                    logE('Still could not find a match for caption: ' + windowData.loading[windowData.lastNonMatchingIndex].caption);
                    restoreTimer.setTimeout(1000, clientName, expectedConfidence, minConfidence, repeats - 1);
                    return;
                }

                for (let i = 0; i < windowData.loading.length; i++) {
                    if (!windowData.loading[i].rwp_save && (config.ignoreNumbers ? getHighestCaptionScoreIgnoreNumbers(windowData, windowData.loading[i], true) : getHighestCaptionScore(windowData, windowData.loading[i], true)) < expectedConfidence) {
                        logE('Could not find a match for caption: ' + windowData.loading[i].caption);
                        windowData.lastNonMatchingIndex = i;
                        restoreTimer.setTimeout(1000, clientName, expectedConfidence, minConfidence, repeats - 1);
                        return;
                    }
                }
            }
        }

        if (windowData.lastNonMatchingIndex != undefined) {
            delete windowData.lastNonMatchingIndex;
        }

        if (windowData.loading.length > 0) {
            let results = [];
            let confidenceIndex = 0;

            while (windowData.loading.length > 0 && confidenceIndex < config.confidence.length) {
                results.push(...twoWayMatch(windowData, config.confidence[confidenceIndex], minConfidence));
                confidenceIndex++;
            }

            results.sort((a, b) => a.saved.stackingOrder - b.saved.stackingOrder);

            let previousActiveWindow = Workspace.activeWindow;
            let validRestoredWindow = null;

            for (let i = 0; i < results.length; i++) {
                restoreWindowPlacement(results[i].saved, results[i].loading, results[i].captionScore, getCurrentConfig(results[i].loading));
                results[i].loading.rwp_save = results[i].saved;
                if (!results[i].loading.minimized) {
                    validRestoredWindow = results[i].loading;
                }
            }

            if (previousActiveWindow && previousActiveWindow.resourceClass == clientName && validRestoredWindow != null && Workspace.activeWindow != validRestoredWindow) {
                if (previousActiveWindow != validRestoredWindow) {
                    log('Set active window - reason WINDOW DIFFERS!');
                    Workspace.activeWindow = validRestoredWindow;
                } else {
                    log('Raise window - reason WINDOW DIFFERS!');
                    Workspace.raiseWindow(Workspace.activeWindow);
                }
            } else if (Workspace.activeWindow && Workspace.activeWindow.resourceClass != clientName) {
                log('Raise window - reason CLASS DIFFERS!');
                Workspace.raiseWindow(previousActiveWindow);
            }

            clearSavesExceptRememberAlways(clientName);
            clearLoadingExceptRememberAlways(clientName);
        }
    }

    function isListed(name, list, listName) {
        if (list.normal.includes(name)) {
            return true;
        } else {
            for (let i = 0; i < list.wildcard.length; i++) {
                let currentIndex = 0;
                let startsWith = true;
                let matching = true;
                for (let t = 0; t < list.wildcard[i].length; t++) {
                    let token = list.wildcard[i][t];
                    if (token == '*') {
                        startsWith = false;
                    } else {
                        if (startsWith) {
                            if (!name.startsWith(token, currentIndex)) {
                                matching = false;
                                break;
                            }
                            currentIndex += token.length;
                        } else {
                            let matchIndex = name.indexOf(token, currentIndex);
                            if (matchIndex == -1) {
                                matching = false;
                                break;
                            }
                            currentIndex = matchIndex + token.length;
                        }
                        startsWith = true;
                    }
                }
                if (matching) {
                    log('Found wildcard match on ' + listName + ' name: ' + name + ' wildcard: ' + list.wildcard[i]);
                    return true;
                }
            }
        }
        return false;
    }

    function isWhitelisted(name) {
        return isListed(name, config.whitelist, "whitelist");
    }

    function isBlacklisted(name) {
        return isListed(name, config.blacklist, "blacklist");
    }

    function isOnPerfectList(name) {
        return isListed(name, config.perfectMultiWindowRestoreList, "perfect list");
    }

    function getCurrentConfig(client) {
        let application = config.overrides[client.resourceClass];
        let currentConfig;
        if (application) {
            let window = application.windows[client.caption];
            if (window) {
                log('getCurrentConfig window match found ' + JSON.stringify(window));
                currentConfig = window;
                currentConfig.blocked = false;
                currentConfig.window = true;
            } else if (application.config.override) {
                log('getCurrentConfig application match found ' + JSON.stringify(application));
                currentConfig = application.config;
                currentConfig.blocked = false;
                currentConfig.window = false;
                if (currentConfig.rememberNever) {
                    currentConfig.listenToCaptionChange = true;
                }
            } else {
                log('getCurrentConfig use default - no window match found');
                currentConfig = defaultConfig;
                currentConfig.blocked = config.appsWhitelistedOnly && !isWhitelisted(client.resourceClass) || config.appsNotBlacklisted && isBlacklisted(client.resourceClass);
                currentConfig.window = false;
                if (currentConfig.blocked) {
                    currentConfig.listenToCaptionChange = true;
                }
            }
        } else {
            log('getCurrentConfig use default - no application or window match found');
            currentConfig = defaultConfig;
            currentConfig.blocked = config.appsWhitelistedOnly && !isWhitelisted(client.resourceClass) || config.appsNotBlacklisted && isBlacklisted(client.resourceClass);
            currentConfig.window = false;
        }

        log('getCurrentConfig currentConfig: ' + JSON.stringify(currentConfig));

        return currentConfig;
    }

    function addWindow(client, restore) {
        if (!isValidWindow(client)) return;

        updateDisplayConfigKey();
        switch (restoreMode) {
            case 1: // Block restoration of next window only
                restoreMode = 0;
                // Intentional fall-through
            case 2: // Block restoration until disabled
                client.rwp_restoreBlocked = true;
                break;
        }

        var liveBackupClosedBlocker = false;

        if (config.liveBackup && config.blockLiveBackupOnFullscreen) {
            if (client.fullScreen) {
                liveBackupClosedBlocker = true;
                liveBackupBlockers++;
                // log('Live backup blocker started - ' + client.resourceClass + ' - blocker count: ' + liveBackupBlockers);
            }
            client.closed.connect(onLiveBackupBlockerClosed);
            client.fullScreenChanged.connect(onLiveBackupFullScreenChanged);
        }

        let currentConfig = getCurrentConfig(client);
        if (config.printApplicationNameToLog) logAppInfo(client.resourceClass, currentConfig.override);
        if (currentConfig.listenToCaptionChange) {
            // Client blocked by whitelist/blacklist but app has non-matching windows that have override - add captionChanged listener to check if we get a matching window
            client.rwp_captionListenerAdded = Date.now();
            client.captionChanged.connect(onCaptionChanged);
            log('Connecting caption change listener ' + JSON.stringify(client.internalId));
        }
        if (currentConfig.blocked) return; // App was blacklisted or not on the whitelist
        if (currentConfig.rememberNever) return; // App or window was set to not remember on close

        log('Adding window for client: ' + client.resourceClass);
        log('- internalId: ' + client.internalId + ' width: ' + client.width + ' height: ' + client.height);
        log('- caption: ' + client.caption);
        log('- screen serialNumber: ' + client.output.serialNumber + ' name: ' + client.output.name);

        client.closed.connect(onClosed);

        // Only an interactive move/resize by the user sets client.move or
        // client.resize; an application moving itself (Telegram-style jumps)
        // does not. Use that to stop snapping the window back once the user
        // has placed it, while still correcting app-driven changes.
        if (!client.rwp_moveResizedListenerAdded) {
            client.rwp_moveResizedListenerAdded = true;
            try {
                client.moveResizedChanged.connect(function() {
                    if (client.move || client.resize) {
                        stopPlacementEnforcement(client, 'user moved or resized the window');
                    }
                });
            } catch (e) {
                logE('Failed to connect moveResizedChanged listener: ' + e);
            }
        }

        function onClosed() {
            client.closed.disconnect(onClosed);
            if (client.rwp_captionListenerAdded) {
                client.captionChanged.disconnect(onCaptionChanged);
                delete client.rwp_captionListenerAdded;
            }
            removeWindow(client);
        }

        function onLiveBackupFullScreenChanged() {
            if (client.fullScreen) {
                liveBackupClosedBlocker = true;
                liveBackupBlockers++;
                // log('Live backup blocker status changed - block - ' + client.resourceClass + ' - blocker count: ' + liveBackupBlockers);
            } else {
                // log('Live backup blocker status changed - unblock - ' + client.resourceClass);
                liveBackupBlockers--;
                liveBackupClosedBlocker = false;
            }
        }

        function onLiveBackupBlockerClosed() {
            if (liveBackupClosedBlocker) {
                // log('Live backup blocker closed - ' + client.resourceClass);
                liveBackupBlockers--;
                liveBackupClosedBlocker = false;
            }
            client.closed.disconnect(onLiveBackupBlockerClosed);
            client.fullScreenChanged.disconnect(onLiveBackupFullScreenChanged);
        }

        function onCaptionChanged() {
            client.captionChanged.disconnect(onCaptionChanged);
            log('Caption changed ' + JSON.stringify(client.internalId));
            if (Date.now() - client.rwp_captionListenerAdded <= 10000) {
                // Try again, see if caption change made a difference (if it is no longer blocked)
                delete client.rwp_captionListenerAdded;
                addWindow(client, true);
            } else {
                delete client.rwp_captionListenerAdded;
                addWindow(client, false);
                setAutoTilerRestoredFlag(client);
            }
        }

        onActivateWindow(client);

        if (!config.windows[client.resourceClass]) {
            config.windows[client.resourceClass] = {
                lastAccessTime: Date.now(),
                windowCount: 0,
                windowCountLastSession: 0,
                instantMatchRestored: 0,
                restoredTotal: 0,
                loading: [],
                closed: [],
                saved: []
            };
        }

        let windowData = config.windows[client.resourceClass];
        windowData.windowCount++;
        client.rwp_valid = true;

        let repeats = config.multiWindowRestoreAttempts;
        if (config.usePerfectMultiWindowRestore && isOnPerfectList(client.resourceClass)) {
            repeats = config.perfectMultiWindowRestoreAttempts;
        }

        function onCaptionChangedCheckOnce() {
            client.captionChanged.disconnect(onCaptionChangedCheckOnce);
            log('Caption changed (check once) ' + JSON.stringify(client.internalId));
            if (restore) {
                let captionChangeTime = repeats * 1000 + 1000 + (windowData.windowCountLastSession * 100);
                if (Date.now() - client.rwp_captionListenerCheckOnce <= captionChangeTime) {
                    if (config.instantRestore) {
                        let captionScoreAndIndex = config.ignoreNumbers ? getHighestCaptionScoreIgnoreNumbers(windowData, client, true, true) : getHighestCaptionScore(windowData, client, true, true);
                        if (captionScoreAndIndex[1] != -1 && captionScoreAndIndex[0] == 100) {
                            // Found a 100% match after caption change, restore everything except z-index
                            logE('Found multi-window perfect match, restoring window - z index will be restored later');
                            let saved = windowData.saved[captionScoreAndIndex[1]];
                            restoreWindowPlacement(saved, client, 100, currentConfig, false);
                            client.rwp_save = saved;
                            saved.alreadyMatched = true;
                            windowData.restoredTotal++;
                            windowData.instantMatchRestored++;

                            if (windowData.windowCountLastSession == windowData.saved.length) {
                                if ((windowData.restoredTotal == windowData.windowCountLastSession && windowData.restoredTotal == windowData.loading.length) ||
                                    (windowData.restoredTotal == windowData.windowCountLastSession - 1 && windowData.restoredTotal == windowData.loading.length - 1)) {
                                    // All windows have been restored (or only 1 has not been in which case we can still restore it)
                                    restoreTimer.setTimeout(1000, client.resourceClass, 0, 0, 0);
                                }
                            }
                        }
                    }
                }
            }
            setAutoTilerRestoredFlag(client);
        }

        if (restore && windowData.saved.length > 0) {
            logE('windowCountLastSession: ' + windowData.windowCountLastSession + ' windowCount: ' + windowData.windowCount);
            if (currentConfig.override && currentConfig.window) {
                log('addWindow single window overriden - restoring');
                let captionScoreAndIndex = config.ignoreNumbers ? getHighestCaptionScoreIgnoreNumbers(windowData, client, true, true) : getHighestCaptionScore(windowData, client, true, true);
                if (captionScoreAndIndex[1] != -1 && captionScoreAndIndex[0] == 100) {
                    let saved = windowData.saved[captionScoreAndIndex[1]];
                    if (windowData.windowCountLastSession == 1 && windowData.saved.length == 1) {
                        restoreWindowPlacement(saved, client, 100, currentConfig, false, config.moveVirtualDesktop, config.moveActivity);
                    } else {
                        restoreWindowPlacement(saved, client, 100, currentConfig, false);
                    }
                    client.rwp_save = saved;
                    saved.alreadyMatched = true;
                    windowData.restoredTotal++;
                    windowData.loading.push(client);
                    // Some windows cannot be moved right when they open, add a backup timer to move it if the above restore failed to move the window (example - Watcher of Realms)
                    restoreTimer.setTimeout(1000, client.resourceClass, 100, 100, 0);
                }
            } else if (windowData.windowCountLastSession == 1 && windowData.saved.length == 1) {
                if (!config.appsMultiWindowOnly || currentConfig.override) {
                    // Single window application - just restore it to last known state
                    let captionScore = config.ignoreNumbers ? getHighestCaptionScoreIgnoreNumbers(windowData, client, true) : getHighestCaptionScore(windowData, client, true);
                    let saved = windowData.saved[0];
                    restoreWindowPlacement(saved, client, captionScore, currentConfig, false, config.moveVirtualDesktop, config.moveActivity);
                    client.rwp_save = saved;
                    saved.alreadyMatched = true;
                    windowData.restoredTotal++;
                    windowData.loading.push(client);
                    // Some windows cannot be moved right when they open, add a backup timer to move it if the above restore failed to move the window (example - Watcher of Realms)
                    restoreTimer.setTimeout(1000, client.resourceClass, 0, 0, 0);
                }
            } else if (windowData.windowCountLastSession == windowData.saved.length && windowData.restoredTotal == windowData.windowCountLastSession - 1 && windowData.restoredTotal == windowData.loading.length) {
                log('Last window not matched - instant restore...');
                // Last window that has not been matched - just restore it to last known state
                let captionScoreAndIndex = config.ignoreNumbers ? getHighestCaptionScoreIgnoreNumbers(windowData, client, true, true) : getHighestCaptionScore(windowData, client, true, true);
                if (captionScoreAndIndex[1] != -1) {
                    let saved = windowData.saved[captionScoreAndIndex[1]];
                    restoreWindowPlacement(saved, client, captionScoreAndIndex[0], currentConfig, false, config.moveVirtualDesktop, config.moveActivity);
                    client.rwp_save = saved;
                    saved.alreadyMatched = true;
                    windowData.restoredTotal++;
                    // Some windows cannot be moved right when they open, add a backup timer to move it if the above restore failed to move the window (example - Watcher of Realms)
                    windowData.loading.push(client);
                }
                restoreTimer.setTimeout(1000, client.resourceClass, 0, 0, 0);
            } else {
                if (config.instantRestore) {
                    let captionScoreAndIndex = config.ignoreNumbers ? getHighestCaptionScoreIgnoreNumbers(windowData, client, true, true) : getHighestCaptionScore(windowData, client, true, true);
                    if (captionScoreAndIndex[1] != -1 && captionScoreAndIndex[0] == 100) {
                        // Instantly found a 100% match, restore everything except z-index
                        logE('Found multi-window perfect match, instant restoring window - z index will be restored later');
                        let saved = windowData.saved[captionScoreAndIndex[1]];
                        restoreWindowPlacement(saved, client, 100, currentConfig, false);
                        client.rwp_save = saved;
                        saved.alreadyMatched = true;
                        windowData.restoredTotal++;
                        windowData.instantMatchRestored++;
                    }
                }

                if (!currentConfig.listenToCaptionChange && !client.rwp_save) {
                    client.rwp_captionListenerCheckOnce = Date.now();
                    client.captionChanged.connect(onCaptionChangedCheckOnce);
                    log('Connecting caption change listener (check once) ' + JSON.stringify(client.internalId));
                }

                windowData.loading.push(client);

                // Backup timer - if captions do not match enough by the timeout, this makes sure windows are restored to best ability
                restoreTimer.setTimeout(repeats * 1000 + 2000 + (windowData.windowCountLastSession * 100), client.resourceClass, 0, config.minimumCaptionMatch, 0, true);

                // All windows from previous session have opened, try to restore based on best caption and size match with minimum caption match of 85
                if (windowData.windowCountLastSession <= windowData.windowCount || currentConfig.rememberAlways) {
                    log('All windows for ' + client.resourceClass + ' loaded - windowCountLastSession: ' + windowData.windowCountLastSession + ' instantMatchRestored: ' + windowData.instantMatchRestored);

                    if (windowData.instantMatchRestored > 0 && windowData.instantMatchRestored == windowData.windowCountLastSession) {
                        // All instant match windows restored - restore z-positions and fallback position restoration
                        restoreTimer.setTimeout(1000, client.resourceClass, 100, 100, 0);
                    } else {
                        restoreTimer.setTimeout(1000, client.resourceClass, 85, config.minimumCaptionMatch, repeats);
                    }
                    windowData.instantMatchRestored = 0;
                }
            }
        } else if (windowData.saved.length == 0) {
            setAutoTilerRestoredFlag(client);
        }
    }

    function removeWindow(client) {
        if (!isValidWindow(client)) {
            if (client.rwp_valid) {
                log('A valid window for client: ' + client.resourceClass + ' became invalid - caption: ' + client.caption);
                let cleanupWindowData = config.windows[client.resourceClass];
                if (cleanupWindowData) {
                    if (cleanupWindowData.windowCount > 0) {
                        cleanupWindowData.windowCount--;

                        if (cleanupWindowData.windowCount == 0) {
                            saveWindowDataWhenLastWindowClosed(client, cleanupWindowData);
                        }
                    }

                    let loadingIndex = cleanupWindowData.loading.findIndex((l) => client.internalId === l.internalId);
                    if (loadingIndex != -1) {
                        cleanupWindowData.loading.splice(loadingIndex, 1);
                    }
                }
            }
            return;
        }

        let windowData = config.windows[client.resourceClass];
        let currentConfig = getCurrentConfig(client);
        updateDisplayConfigKey();

        log('Removing window for client: ' + client.resourceClass);
        log(' - internalId: ' + client.internalId);
        log(' - windowCount: ' + windowData.windowCount);
        log(' - caption: ' + client.caption);
        log(' - remember on window close: ' + currentConfig.rememberAlways);

        if (windowData && windowData.windowCount > 0) {
            windowData.windowCount--;

            // Starting to close windows - save order in case all windows are closed to be able to restore the z order
            if (windowData.closed.length == 0 || (Date.now() - windowData.closed[windowData.closed.length - 1].closeTime > 1000)) {
                windowData.windowOrder = [...windowOrder];
            }

            let currentWindowOrder = windowData.windowOrder.indexOf(client.internalId);
            let convertedPosition = client.output.mapFromGlobal(client.pos);
            let tile = convertTileData(client);
            let placement = {
                x            : convertedPosition.x,
                y            : convertedPosition.y,
                width        : client.width,
                height       : client.height,
                serialNumber : client.output.serialNumber,
                name         : client.output.name,
                tile         : tile,
                maximizeMode : client.maximizeMode,
                lastUsed     : Date.now()
            };
            // Carry over placements remembered for other display configurations,
            // including configurations seen only in live backups.
            let previousSave = client.rwp_save ? client.rwp_save : windowData.saved.find((s) => s.caption == client.caption.toString());
            let placements = previousSave && previousSave.placements ? Object.assign({}, previousSave.placements) : {};
            let previousLiveWindow = findLiveBackupWindow(parseLiveBackups(), client.resourceClass, client.caption.toString());
            if (previousLiveWindow && previousLiveWindow.P) {
                Object.assign(placements, convertPlacementsFromSettings(previousLiveWindow.P));
            }
            let enforcing = client.rwp_enforceUntil && client.rwp_enforceUntil > Date.now();
            if (isClientWithinScreens(client) && !enforcing) {
                placements[displayConfigKey] = placement;
            } else {
                log('Skipping placement during enforcement/off-screen for ' + displayConfigKey);
            }
            limitPlacements(placements);
            log('Saving placement for display configuration: ' + displayConfigKey);

            let currentWindowData = {
                internalId     : client.internalId,
                caption        : client.caption.toString(),
                x              : client.x,
                y              : client.y,
                width          : client.width,
                height         : client.height,
                minimized      : client.minimized,
                keepAbove      : client.keepAbove,
                keepBelow      : client.keepBelow,
                noBorder       : client.noBorder,
                // outputName     : client.output.name,
                stackingOrder  : currentWindowOrder == -1 ? client.stackingOrder : currentWindowOrder,
                desktopNumber  : client.onAllDesktops ? -1 : client.desktops[0].x11DesktopNumber,
                activities     : [...client.activities],
                closeTime      : Date.now(),
                rememberAlways : currentConfig.rememberAlways,
                singleWindow   : currentConfig.window,
                position       : {
                    x: convertedPosition.x,
                    y: convertedPosition.y,
                    serialNumber: client.output.serialNumber,
                    name: client.output.name
                },
                sessionRestore : false,
                alreadyMatched : false,
                tile           : tile,
                mouseTilerAuto : (client.mt_autoRestore ? client.mt_autoRestore : 0),
                placements     : placements
            };

            if (debugLogs && client.tile) {
                printTilesForRoot(client.tile.parent);
            }

            if (currentConfig.rememberAlways) {
                // Always remember window - save it instantly

                let index = windowOrder.indexOf(currentWindowData.internalId);

                if (index != -1) {
                    windowOrder.splice(index, 1);
                    delete currentWindowData.internalId;
                }

                // Delete previous save to avoid duplicates in case it was not yet restored
                if (client.rwp_save) {
                    let saveIndex = windowData.saved.indexOf(client.rwp_save);
                    if (saveIndex >= 0) {
                        log('remove non yet restored saved duplicate window with caption: ' + windowData.saved[saveIndex].caption);
                        windowData.saved.splice(saveIndex, 1);

                        delete client.rwp_save;
                    }
                }

                // Delete previous save to avoid duplicates in case caption changed after restoration
                let saveIndex = windowData.saved.findIndex((s) => currentWindowData.caption === s.caption);
                if (saveIndex >= 0) {
                    log('remove non matched saved duplicate window with caption: ' + windowData.saved[saveIndex].caption);
                    windowData.saved.splice(saveIndex, 1);
                }

                windowData.saved.push(currentWindowData);
                if (config.sessionRestore) {
                    sessionRestoreSaves.push(currentWindowData);
                }

                if (windowData.windowCount > 0) {
                    // Only save if window count is > 0, because at 0, it will be saved below
                    saveWindowsToSettings(false);
                }

                log('Saved single window due to rememberAlways being true');
            } else {
                // Add to closed windows to handle it when last window closes
                windowData.closed.push(currentWindowData);
            }

            if (windowData.windowCount == 0) {
                saveWindowDataWhenLastWindowClosed(client, windowData);
            }
        }
    }

    function saveWindowDataWhenLastWindowClosed(client, windowData) {
        clearSavesExceptRememberAlways(client.resourceClass);
        // clearLoadingExceptRememberAlways(client.resourceClass);
        windowData.loading = [];
        windowData.lastAccessTime = Date.now();
        windowData.windowCountLastSession = 0;
        windowData.restoredTotal = 0;

        var saving = windowData.closed.pop();
        var lastValidClosingTime = Date.now();

        while (saving != undefined) {
            let index = windowOrder.indexOf(saving.internalId);

            if (index != -1) {
                windowOrder.splice(index, 1);
                delete saving.internalId;
            }

            log('Closing - time since last: ' + (lastValidClosingTime - saving.closeTime));
            if (lastValidClosingTime - saving.closeTime <= 1200) {
                // Valid save
                windowData.windowCountLastSession++;
                windowData.saved.push(saving);
                if (config.sessionRestore) {
                    sessionRestoreSaves.push(saving);
                }
                lastValidClosingTime = saving.closeTime;
            }

            saving = windowData.closed.pop();
        }

        delete windowData.windowOrder;

        // Save to settings
        saveWindowsToSettings(false);

        if (config.printApplicationNameToLog) logAppInfoOnClose(client.resourceClass, windowData.saved.length);
    }

    Timer {
        id: sessionStartedTimer

        repeat: false
        running: false
        onTriggered: () => {
            logE('sessionStartedTimer expired - going back to normal operation');
            config.multiWindowRestoreAttempts = config.multiWindowRestoreAttemptsDefault;
            config.perfectMultiWindowRestoreAttempts = config.perfectMultiWindowRestoreAttemptsDefault;
            config.loginOverride = false;
        }

        function setTimeout(delay) {
            log('Setting sessionStartedTimer for ' + delay);
            sessionStartedTimer.interval = delay;
            sessionStartedTimer.start();
        }
    }

    Timer {
        id: liveBackupTimer

        repeat: true
        running: false
        onTriggered: saveLiveBackup()
    }

    Timer {
        id: displayConfigApplyTimer

        repeat: false
        running: false
        interval: 1000
        onTriggered: applyPlacementsForCurrentConfig()
    }

    Timer {
        id: displayConfigWatchTimer

        repeat: true
        running: true
        interval: 2000
        onTriggered: {
            let previousKey = displayConfigKey;
            updateDisplayConfigKey();
            if (displayConfigKey != previousKey && config.perDisplayConfigRestore) {
                displayConfigApplyTimer.restart();
            }
            enforceRestoredPlacements();
        }
    }

    Timer {
        id: disableRestorationTimer

        repeat: false
        running: false
        onTriggered: () => {
            logE('disableRestorationTimer expired - blocking restoration of ALL windows');
            restoreMode = 2;
            onScreenDisplay.show('Blocking restoration of ALL windows!', 'emblem-readonly');
        }
    }

    function clearSessionRestoreSaves() {
        while (sessionRestoreSaves.length > 0) {
            if (sessionRestoreSaves[0].closeTime < Date.now() - config.sessionRestoreTime * 1000) {
                sessionRestoreSaves.shift();
            } else {
                break;
            }
        }
    }

    function updateSessionRestoreSaves() {
        if (config.sessionRestore) {
            for (let i = 0; i < sessionRestoreSaves.length; i++) {
                if (sessionRestoreSaves[i].closeTime >= Date.now() - config.sessionRestoreTime * 1000) {
                    sessionRestoreSaves[i].sessionRestore = true;
                }
            }
        }
    }

    function clearSaves(name, allWindows, caption) {
        let windowData = config.windows[name];
        log('clearingSaves name: ' + name + ' allWindows: ' + allWindows + ' caption: ' + caption);
        if (windowData) {
            if (allWindows) {
                windowData.saved = [];
            } else if (caption) {
                for (let i = windowData.saved.length - 1; i >= 0; i--) {
                    if (windowData.saved[i].caption == caption) {
                        windowData.saved.splice(i, 1);
                    }
                }
            }
            saveWindowsToSettings(false);
        }
    }

    function clearSavesExceptRememberAlways(name) {
        let windowData = config.windows[name];
        for (let i = windowData.saved.length - 1; i >= 0; i--) {
            if (!windowData.saved[i].rememberAlways) {
                windowData.saved.splice(i, 1);
            }
        }
    }

    function clearLoadingExceptRememberAlways(name) {
        let windowData = config.windows[name];
        for (let i = windowData.loading.length - 1; i >= 0; i--) {
            if (!windowData.loading[i].rememberAlways) {
                windowData.loading.splice(i, 1);
            }
        }
    }

    function clearExpiredApps() {
        let changed = false;

        // Remove saves for all apps that have not been accessed for 30 days - manually overriden apps/windows after 60 days
        // TODO: Make this a setting perhaps - 7 - 90 days?
        const expirationDate = Date.now() - (30 * 24 * 60 * 60 * 1000);
        const expirationDateOverriden = Date.now() - (60 * 24 * 60 * 60 * 1000);

        for (let key in config.windows) {
            let clear = false;
            if (config.overrides[key]) {
                if (config.windows[key].lastAccessTime < expirationDateOverriden) {
                    clear = true;
                }
            } else if (config.windows[key].lastAccessTime < expirationDate) {
                clear = true;
            }
            if (clear) {
                log('Clearing expired app: ' + key);
                delete config.windows[key];
                changed = true;
            }
        }

        if (changed) {
            // Save after cleanup
            saveWindowsToSettings(false);
        }
    }

    function cacheWindowOrder() {
        windowOrder = [];
        const clients = Workspace.stackingOrder;
        for (var i = 0; i < clients.length; i++) {
            windowOrder.push(clients[i].internalId);
        }
    }

    function onActivateWindow(client) {
        if (client && identifyWindow) {
            windowIdentified(client);
        }
        if (!isValidWindow(client)) return;
        let index = windowOrder.indexOf(client.internalId);
        if (index != -1) {
            windowOrder.splice(index, 1);
        }
        windowOrder.push(client.internalId);
    }

    Timer {
        id: restoreTimer

        property var timeoutIsRunning: false
        property var timeoutData: []

        function setTimeout(delay, name, expectedConfidence, minConfidence, repeats, update = false) {
            let updated = false;
            logE('Setting timeout for ' + delay + ' isRunning: ' + timeoutIsRunning + ' timer count: ' + timeoutData.length + ' update: ' + update);
            if (update) {
                let matchTimerIndex = timeoutData.findIndex((t) => name === t.name && expectedConfidence === t.expectedConfidence && minConfidence === t.minConfidence && repeats === t.repeats);
                if (matchTimerIndex >= 0) {
                    let newTime = Date.now() + delay;
                    if (timeoutData[matchTimerIndex].time < newTime) {
                        timeoutData[matchTimerIndex].time = newTime;
                    }
                    updated = true;
                }
            }
            if (!updated) {
                timeoutData.push({time: Date.now() + delay, name: name, expectedConfidence: expectedConfidence, minConfidence: minConfidence, repeats: repeats});
            }
            timeoutData.sort((a, b) => a.time - b.time);

            if (!timeoutIsRunning) {
                restoreTimer.interval = 250;
                restoreTimer.repeat = true;
                restoreTimer.triggered.connect(onTimeoutTriggered);
                timeoutIsRunning = true;

                restoreTimer.start();
            }
        }

        function removeTimeoutsFor(name) {
            for (var i = timeoutData.length - 1; i >= 0; i--) {
                if (timeoutData[i].name == name) {
                    timeoutData.splice(i, 1);
                }
            }
            if (timeoutData.length == 0 && timeoutIsRunning) {
                restoreTimer.triggered.disconnect(onTimeoutTriggered);
                timeoutIsRunning = false;
                restoreTimer.stop();
            }
        }

        function onTimeoutTriggered() {
            while (timeoutData.length > 0 && timeoutData[0].time <= Date.now()) {
                let data = timeoutData.shift();
                restoreWindowsBasedOnConfidence(data.name, data.expectedConfidence, data.minConfidence, data.repeats);
            }

            if (timeoutData.length == 0) {
                restoreTimer.triggered.disconnect(onTimeoutTriggered);
                timeoutIsRunning = false;
                restoreTimer.stop();
            }
        }
    }

    function loadWindowsFromSettings() {
        let savedWindows = JSON.parse(settings.rememberwindowpositions_windows);
        let convertedWindows = {};

        logE('Loading application windows from settings');

        for (let key in savedWindows) {
            let window = savedWindows[key];
            convertedWindows[key] = {
                saved                  : [],       // saved
                lastAccessTime         : window.l, // lastAccessTime
                windowCountLastSession : window.w, // windowCountLastSession
                windowCount            : 0,        // windowCount
                instantMatchRestored   : 0,        // instantMatchRestored
                restoredTotal          : 0,        // restoredTotal
                loading                : [],       // loading
                closed                 : []        // closed
            }
            logE('Saved windows for: ' + key + ' windowCountLastSession: ' + window.w + ' lastAccessTime: ' + window.l);

            for (let i = 0; i < window.s.length; i++) {
                let save = window.s[i];
                convertedWindows[key].saved.push({
                    caption          : save.c,        // caption
                    x                : save.x,        // x
                    y                : save.y,        // y
                    width            : save.w,        // width
                    height           : save.h,        // height
                    minimized        : save.m == 1,   // minimized
                    keepAbove        : save.k == 1,   // keepAbove
                    keepBelow        : save.b == 1,   // keepBelow
                    noBorder         : save.f == 1,   // noBorder
                    stackingOrder    : save.s,        // stackingOrder
                    desktopNumber    : save.d,        // desktopNumber
                    activities       : save.a,        // activities
                    rememberAlways   : save.r == 1,   // rememberAlways
                    singleWindow     : save.n == 1,   // singleWindow
                    position         : save.p ? {     // position
                        x            : save.p.x,      // x
                        y            : save.p.y,      // y
                        serialNumber : save.p.s,      // serialNumber
                        name         : save.p.n       // name
                    } : undefined,
                    sessionRestore   : save.z == 1,   // sessionRestore
                    alreadyMatched   : false,         // alreadyMatched
                    tile             : save.t ? {     // tile
                        quick        : save.t.q == 1, // quick
                        x            : save.t.x,      // x
                        y            : save.t.y,      // y
                        width        : save.t.w,      // width
                        height       : save.t.h,      // height
                        left         : save.t.l,      // left
                        right        : save.t.r,      // right
                        top          : save.t.t,      // top
                        bottom       : save.t.b       // bottom
                    } : undefined,
                    mouseTilerAuto   : save.o,        // mouseTilerAuto
                    placements       : save.P ? convertPlacementsFromSettings(save.P) : {}
                    // --- Omitted fields ---
                    // closeTime     :                // closeTime
                    // internalId    : save.i         // internalId
                });
                if (save.p) {
                    log('Window ' + i + ' - x: ' + save.p.x + ' y: ' + save.p.y + ' width: ' + save.w + ' height: ' + save.h + ' minimized: ' + (save.m == 1) + ' stackingNumber: ' + save.s + ' desktopNumber: ' + save.d + ' serialNumber: ' + save.p.s + ' name: ' + save.p.n + ' sessionRestore: ' + (save.z == 1));
                } else {
                    log('Window ' + i + ' - x: ' + save.x + ' y: ' + save.y + ' width: ' + save.w + ' height: ' + save.h + ' minimized: ' + (save.m == 1) + ' stackingNumber: ' + save.s + ' desktopNumber: ' + save.d + ' sessionRestore: ' + (save.z == 1));
                }
                log('- activities: ' + JSON.stringify(save.a));
                log('- caption: ' + save.c + '\n');
            }
        }

        logE('Loaded ' + Object.keys(convertedWindows).length + ' apps from settings');

        let liveBackupExtras = JSON.parse(settings.rememberwindowpositions_liveBackupsExtras);
        let liveBackups = JSON.parse(settings.rememberwindowpositions_liveBackups);
        let liveCount = 0;
        if (config.liveBackup && liveBackupExtras.lastAccessTime) {
            for (let key in liveBackups) {
                let liveBackupIsNewer = (!convertedWindows[key] || liveBackupExtras.lastAccessTime >= convertedWindows[key].lastAccessTime);
                if (!convertedWindows[key] || convertedWindows[key].saved.length === 0 || liveBackupIsNewer) {
                    let live = liveBackups[key];
                    if (convertedWindows[key] && convertedWindows[key].saved.length > 0 && liveBackupIsNewer) {
                        logE('Live backup is newer than saved data for: ' + key + ' - using live backup');
                    } else {
                        logE('Using live backup for: ' + key + ' windowCountLastSession: ' + live.w);
                    }
                    let liveConverted = {
                        saved                  : [],
                        lastAccessTime         : liveBackupExtras.lastAccessTime,
                        windowCountLastSession : live.w,
                        windowCount            : 0,
                        instantMatchRestored   : 0,
                        restoredTotal          : 0,
                        loading                : [],
                        closed                 : []
                    };
                    for (let i = 0; i < live.s.length; i++) {
                        let save = live.s[i];
                        liveConverted.saved.push({
                            caption          : save.c,
                            x                : save.x,
                            y                : save.y,
                            width            : save.w,
                            height           : save.h,
                            minimized        : save.m == 1,
                            keepAbove        : save.k == 1,
                            keepBelow        : save.b == 1,
                            noBorder         : save.f == 1,
                            stackingOrder    : save.s,
                            desktopNumber    : save.d,
                            activities       : save.a,
                            rememberAlways   : save.r == 1,
                            singleWindow     : save.n == 1,
                            position         : save.p ? {
                                x            : save.p.x,
                                y            : save.p.y,
                                serialNumber : save.p.s,
                                name         : save.p.n
                            } : undefined,
                            sessionRestore   : save.z == 1,
                            alreadyMatched   : false,
                            tile             : save.t ? {
                                quick        : save.t.q == 1,
                                x            : save.t.x,
                                y            : save.t.y,
                                width        : save.t.w,
                                height       : save.t.h,
                                left         : save.t.l,
                                right        : save.t.r,
                                top          : save.t.t,
                                bottom       : save.t.b
                            } : undefined,
                            mouseTilerAuto   : save.o,
                            placements       : save.P ? convertPlacementsFromSettings(save.P) : {}
                        });
                    }

                    if (convertedWindows[key]) {
                        for (let i = 0; i < convertedWindows[key].saved.length; i++) {
                            if (convertedWindows[key].saved[i].rememberAlways) {
                                let saveIndex = liveConverted.saved.findIndex((s) => convertedWindows[key].saved[i].caption === s.caption);
                                if (saveIndex == -1) {
                                    // logE('Found saved rememberAlways window that did not exist in live backup - adding back: ' + convertedWindows[key].saved[i].caption);
                                    liveConverted.saved.push(convertedWindows[key].saved[i]);
                                }
                            }
                        }
                    }

                    convertedWindows[key] = liveConverted;
                    liveCount++;
                }
            }
        }
        if (liveCount > 0) {
            logE('Loaded ' + liveCount + ' apps from live backup');
        } else {
            logE('No live backup saves to load... (Enabled: ' + config.liveBackup + ')');
        }

        //log('Load - converted windows: ' + JSON.stringify(convertedWindows));
        config.windows = convertedWindows;
    }

    function saveCurrentLayout() {
        updateDisplayConfigKey();
        const clients = Workspace.stackingOrder;
        for (let i = 0; i < clients.length; i++) {
            let client = clients[i];
            if (!isValidWindow(client)) continue;
            if (client.rwp_restoreBlocked) continue;
            let windowConfig = getCurrentConfig(client);
            if (windowConfig.blocked || windowConfig.rememberNever) continue;

            let name = client.resourceClass;
            if (!config.windows[name]) {
                config.windows[name] = {
                    lastAccessTime: Date.now(),
                    windowCount: 0,
                    windowCountLastSession: 0,
                    instantMatchRestored: 0,
                    restoredTotal: 0,
                    loading: [],
                    closed: [],
                    saved: []
                };
            }
            let windowData = config.windows[name];
            let caption = client.caption.toString();
            let convertedPosition = client.output.mapFromGlobal(client.pos);
            let tile = convertTileData(client);
            let placement = {
                x            : convertedPosition.x,
                y            : convertedPosition.y,
                width        : client.width,
                height       : client.height,
                serialNumber : client.output.serialNumber,
                name         : client.output.name,
                tile         : tile,
                maximizeMode : client.maximizeMode,
                lastUsed     : Date.now()
            };

            let placements = {};
            if (client.rwp_save && client.rwp_save.placements) {
                Object.assign(placements, client.rwp_save.placements);
            }
            let existing = windowData.saved.find((s) => s.caption == caption);
            if (existing && existing.placements) {
                Object.assign(placements, existing.placements);
            }
            let liveWindow = findLiveBackupWindow(parseLiveBackups(), name, caption);
            if (liveWindow && liveWindow.P) {
                Object.assign(placements, convertPlacementsFromSettings(liveWindow.P));
            }
            placements[displayConfigKey] = placement;
            limitPlacements(placements);

            let save = {
                caption        : caption,
                x              : client.x,
                y              : client.y,
                width          : client.width,
                height         : client.height,
                minimized      : client.minimized,
                keepAbove      : client.keepAbove,
                keepBelow      : client.keepBelow,
                noBorder       : client.noBorder,
                stackingOrder  : i,
                desktopNumber  : client.onAllDesktops ? -1 : client.desktops[0].x11DesktopNumber,
                activities     : [...client.activities],
                closeTime      : Date.now(),
                rememberAlways : windowConfig.rememberAlways,
                singleWindow   : windowConfig.window,
                position       : {
                    x            : convertedPosition.x,
                    y            : convertedPosition.y,
                    serialNumber : client.output.serialNumber,
                    name         : client.output.name
                },
                sessionRestore : false,
                alreadyMatched : false,
                tile           : tile,
                mouseTilerAuto : (client.mt_autoRestore ? client.mt_autoRestore : 0),
                placements     : placements
            };

            if (existing) {
                windowData.saved[windowData.saved.indexOf(existing)] = save;
            } else {
                windowData.saved.push(save);
            }
            client.rwp_save = save;
            windowData.lastAccessTime = Date.now();
            if (windowData.windowCount > 0) {
                windowData.windowCountLastSession = windowData.windowCount;
            }
        }
        saveWindowsToSettings(false);
        log('Saved current layout for display configuration: ' + displayConfigKey);
        onScreenDisplay.show('Saved window layout', 'document-save');
    }

    function saveWindowsToSettings(shutdown) {
        if (config.onlySaveOnShutdown && !shutdown) return;
        clearSessionRestoreSaves();
        if (!shuttingDown && config.liveBackup && config.perDisplayConfigRestore) {
            saveLiveBackup();
        }

        // Convert save data to minimize size in storage - omit all data that is not relevant for the save
        let convertedWindows = {};

        for (let key in config.windows) {
            let window = config.windows[key];
            if (window.saved.length > 0) {
                convertedWindows[key] = {
                    s: [],                            // saved
                    l: window.lastAccessTime,         // lastAccessTime
                    w: window.windowCountLastSession  // windowCountLastSession
                    // --- Omitted fields ---
                    // c: window.windowCount          // windowCount
                    // i: window.instantMatchRestored // instantMatchRestored
                    //  : window.restoredTotal        // restoredTotal
                    // o: window.loading              // loading
                    // e: window.closed               // closed
                };
                for (let i = 0; i < window.saved.length; i++) {
                    let save = window.saved[i];
                    convertedWindows[key].s.push({
                        c: save.caption,                   // caption
                        x: save.x,                         // x
                        y: save.y,                         // y
                        w: save.width,                     // width
                        h: save.height,                    // height
                        m: save.minimized ? 1 : 0,         // minimized
                        k: save.keepAbove ? 1 : 0,         // keepAbove
                        b: save.keepBelow ? 1 : 0,         // keepBelow
                        f: save.noBorder ? 1 : 0,          // noBorder
                        s: save.stackingOrder,             // stackingOrder
                        d: save.desktopNumber,             // desktopNumber
                        a: save.activities,                // activities
                        r: save.rememberAlways ? 1 : 0,    // rememberAlways
                        n: save.singleWindow ? 1 : 0,      // singleWindow
                        p: save.position ? {               // position
                            x: save.position.x,            // x
                            y: save.position.y,            // y
                            s: save.position.serialNumber, // serialNumber
                            n: save.position.name          // name
                        } : undefined,
                        z: save.sessionRestore ? 1 : 0,    // sessionRestore
                        t: save.tile ? {                   // tile
                            q: save.tile.quick ? 1 : 0,    // quick
                            x: save.tile.x,                // x
                            y: save.tile.y,                // y
                            w: save.tile.width,            // width
                            h: save.tile.height,           // height
                            l: save.tile.left,             // left
                            r: save.tile.right,            // right
                            t: save.tile.top,              // top
                            b: save.tile.bottom            // bottom
                        } : undefined,
                        o: save.mouseTilerAuto,            // mouseTilerAuto
                        P: save.placements && Object.keys(save.placements).length > 0 ? convertPlacementsToSettings(save.placements) : undefined
                        // --- Omitted fields ---
                        //  : save.closeTime               // closeTime
                        // i: save.internalId              // internalId
                        //  : save.alreadyMatched          // alreadyMatched
                    });
                }
            }
        }

        // Include the currently open windows from the live backup, so their
        // layouts are stored durably and cannot be eroded by a later save.
        if (config.liveBackup && config.perDisplayConfigRestore) {
            let liveBackups = parseLiveBackups();
            let liveTimestamp = 0;
            try {
                liveTimestamp = JSON.parse(settings.rememberwindowpositions_liveBackupsExtras || "{}").lastAccessTime || 0;
            } catch (e) {
                logE('Failed to parse live backup timestamp');
            }
            for (let app in liveBackups) {
                let windowData = config.windows[app];
                if (!windowData || windowData.windowCount <= 0) continue;
                let liveApp = liveBackups[app];
                if (!liveApp.s || liveApp.s.length == 0) continue;
                convertedWindows[app] = {
                    s: liveApp.s,
                    l: Math.max(liveTimestamp, convertedWindows[app] ? convertedWindows[app].l : 0),
                    w: liveApp.w || liveApp.s.length
                };
            }
        }

        // log('Save - converted windows: ' + JSON.stringify(convertedWindows));
        log('Attempting to save windows...');
        settings.rememberwindowpositions_windows = JSON.stringify(convertedWindows);
        log('Windows saved!');
    }

    function saveLiveBackup() {
        if (config.liveBackupInterval <= 0) return;
        if (liveBackupBlockers > 0) {
            log('Unable to live backup - ' + liveBackupBlockers + ' blockers found!');
            return;
        } else {
            log('Performing live backup...');
        }
        if (!shuttingDown) {
            updateDisplayConfigKey();
            if (config.perDisplayConfigRestore && displayConfigKey != appliedConfigKey) {
                applyPlacementsForCurrentConfig();
            }
        }
        let liveData = {};
        let previousLiveBackups = parseLiveBackups();
        const clients = Workspace.stackingOrder;
        for (let i = 0; i < clients.length; i++) {
            let client = clients[i];
            if (!isValidWindow(client)) continue;
            let currentConfig = getCurrentConfig(client);
            if (currentConfig.blocked || currentConfig.rememberNever) continue;

            let name = client.resourceClass;
            if (!liveData[name]) {
                liveData[name] = {
                    s: [],
                    w: 0
                };
            }

            if (!currentConfig.rememberAlways) {
                liveData[name].w++;
            }

            let convertedPosition = client.output.mapFromGlobal(client.pos);
            let tileData = convertTileData(client);
            let placement = {
                x            : convertedPosition.x,
                y            : convertedPosition.y,
                width        : client.width,
                height       : client.height,
                serialNumber : client.output.serialNumber,
                name         : client.output.name,
                tile         : tileData,
                maximizeMode : client.maximizeMode,
                lastUsed     : Date.now()
            };
            let placements = {};
            // Retain configurations seen in earlier live backups, then overlay
            // the window's saved placements, which are the trusted source.
            let previousLiveWindow = findLiveBackupWindow(previousLiveBackups, name, client.caption.toString());
            if (previousLiveWindow && previousLiveWindow.P) {
                Object.assign(placements, convertPlacementsFromSettings(previousLiveWindow.P));
            }
            let previousSave = client.rwp_save ? client.rwp_save : (config.windows[name] && config.windows[name].saved ? config.windows[name].saved.find((s) => s.caption == client.caption.toString()) : undefined);
            if (previousSave && previousSave.placements) {
                Object.assign(placements, previousSave.placements);
            }
            let enforcing = client.rwp_enforceUntil && client.rwp_enforceUntil > Date.now();
            if (!placements[displayConfigKey]) {
                if (shuttingDown || (isClientWithinScreens(client) && !enforcing)) {
                    placements[displayConfigKey] = placement;
                } else {
                    log('Skipping live placement during enforcement/off-screen for ' + displayConfigKey);
                }
            }
            limitPlacements(placements);
            liveData[name].s.push({
                c: client.caption.toString(),
                x: client.x,
                y: client.y,
                w: client.width,
                h: client.height,
                m: client.minimized ? 1 : 0,
                k: client.keepAbove ? 1 : 0,
                b: client.keepBelow ? 1 : 0,
                f: client.noBorder ? 1 : 0,
                s: i,
                d: client.onAllDesktops ? -1 : client.desktops[0].x11DesktopNumber,
                a: [...client.activities],
                r: currentConfig.rememberAlways ? 1 : 0,
                n: currentConfig.window ? 1 : 0,
                p: {
                    x: convertedPosition.x,
                    y: convertedPosition.y,
                    s: client.output.serialNumber,
                    n: client.output.name
                },
                z: 0, // sessionRestore - it's probably ok to skip
                t: tileData ? {
                    q: tileData.quick ? 1 : 0,
                    x: tileData.x,
                    y: tileData.y,
                    w: tileData.width,
                    h: tileData.height,
                    l: tileData.left,
                    r: tileData.right,
                    t: tileData.top,
                    b: tileData.bottom
                } : undefined,
                o: client.mt_autoRestore ? client.mt_autoRestore : 0,
                P: convertPlacementsToSettings(placements)
            });
        }

        let liveDataToSave = JSON.stringify(liveData);
        if (settings.rememberwindowpositions_liveBackups === liveDataToSave) {
            log('Live data NOT changed...');
        } else {
            log('Live data changed - saving...');
            settings.rememberwindowpositions_liveBackupsExtras = JSON.stringify({lastAccessTime: Date.now()});
            settings.rememberwindowpositions_liveBackups = liveDataToSave;
        }
    }

    function addDefaultOverrides() {
        // settings.rememberwindowpositions_currentDefaultOverrideCount = 0;
        const defaultOverrides = [
            { add: true, application: 'gimp', window: 'GIMP Startup' },           // Gimp splash screen
            { add: true, application: 'org.shotcut.Shotcut', window: 'Shotcut' }, // Shotcut splash screen
            { add: true, application: 'brave-browser', window: 'Brave' },         // Brave profile selector
            { add: true, application: 'discord', window: 'Discord Updater' }      // Discord updater splash screen
        ];
        let modified = false;

        log('Updating default overrides. Current count: ' + settings.rememberwindowpositions_currentDefaultOverrideCount);

        for (let i = settings.rememberwindowpositions_currentDefaultOverrideCount; i < defaultOverrides.length; i++) {
            let application = defaultOverrides[i].application;
            let window = defaultOverrides[i].window;
            if (defaultOverrides[i].add) {
                log('Want to add application: ' + application + ' window: ' + window);
                if (!config.overrides[application]) {
                    config.overrides[application] = {
                        config: {
                            override: false,
                            rememberOnClose: defaultConfig.rememberOnClose,
                            rememberNever: defaultConfig.rememberNever,
                            rememberAlways: defaultConfig.rememberAlways,
                            position: defaultConfig.position,
                            size: defaultConfig.size,
                            desktop: defaultConfig.desktop,
                            activity: defaultConfig.activity,
                            minimized: defaultConfig.minimized,
                            keepAbove: defaultConfig.keepAbove,
                            keepBelow: defaultConfig.keepBelow,
                            noBorder: defaultConfig.noBorder
                        },
                        windows: {}
                    };
                }

                if (!config.overrides[application].windows[window]) {
                    log('Adding...');
                    config.overrides[application].windows[window] = {
                        override: true,
                        rememberOnClose: false,
                        rememberNever: true,
                        rememberAlways: false,
                        position: defaultConfig.position,
                        size: defaultConfig.size,
                        desktop: defaultConfig.desktop,
                        activity: defaultConfig.activity,
                        minimized: defaultConfig.minimized,
                        keepAbove: defaultConfig.keepAbove,
                        keepBelow: defaultConfig.keepBelow,
                        noBorder: defaultConfig.noBorder
                    };
                    modified = true;
                }
            } else {
                log('Deleting...');
                if (config.overrides[application]) {
                    if (config.overrides[application].windows[window] && config.overrides[application].windows[window].override && config.overrides[application].windows[window].rememberNever) {
                        delete config.overrides[application].windows[window];
                        modified = true;
                    }
                    if (!config.overrides[application].config.override && Object.keys(config.overrides[application].windows).length == 0) {
                        delete config.overrides[application];
                        modified = true;
                    }
                }
            }
            settings.rememberwindowpositions_currentDefaultOverrideCount++;
        }

        if (modified) {
            log('Overrides modified! Save...');
            saveOverridesToSettings();
        }
    }

    function loadOverridesFromSettings() {
        let savedOverrides = JSON.parse(settings.rememberwindowpositions_configOverrides);
        let convertedOverrides = {};

        log('Loading application overrides from settings');

        for (let applicationKey in savedOverrides) {
            let application = savedOverrides[applicationKey];
            convertedOverrides[applicationKey] = {
                config: {
                    override        : application.o == 1, // override
                    rememberOnClose : application.c == 1, // rememberOnClose
                    rememberNever   : application.n == 1, // rememberNever
                    rememberAlways  : application.r == 1, // rememberAlways
                    position        : application.p == 1, // position
                    size            : application.s == 1, // size
                    desktop         : application.d == 1, // desktop
                    activity        : application.a == 1, // activity
                    minimized       : application.m == 1, // minimized
                    keepAbove       : application.k == 1, // keepAbove
                    keepBelow       : application.b == 1, // keepBelow
                    noBorder        : application.f == 1  // noBorder
                },
                windows             : {}                  // windows
            };
            for (let windowKey in application.w) {
                let window = application.w[windowKey];
                convertedOverrides[applicationKey].windows[windowKey] = {
                    override        : window.o == 1, // override
                    rememberOnClose : window.c == 1, // rememberOnClose
                    rememberNever   : window.n == 1, // rememberNever
                    rememberAlways  : window.r == 1, // rememberAlways
                    position        : window.p == 1, // position
                    size            : window.s == 1, // size
                    desktop         : window.d == 1, // desktop
                    activity        : window.a == 1, // activity
                    minimized       : window.m == 1, // minimized
                    keepAbove       : window.k == 1, // keepAbove
                    keepBelow       : window.b == 1, // keepBelow
                    noBorder        : window.f == 1  // noBorder
                };
            }
        }

        log('Load - converted overrides: ' + JSON.stringify(convertedOverrides));
        config.overrides = convertedOverrides;
    }

    function saveOverridesToSettings(overrides) {
        if (overrides) {
            config.overrides = overrides;
        }

        // Convert save data to minimize size in storage - omit all data that is not relevant for the save
        let convertedOverrides = {};

        for (let applicationKey in config.overrides) {
            let application = config.overrides[applicationKey];
            let appConfig = application.config;
            convertedOverrides[applicationKey] = {
                o: appConfig.override        ? 1 : 0, // override
                c: appConfig.rememberOnClose ? 1 : 0, // rememberOnClose
                n: appConfig.rememberNever   ? 1 : 0, // rememberNever
                r: appConfig.rememberAlways  ? 1 : 0, // rememberAlways
                p: appConfig.position        ? 1 : 0, // position
                s: appConfig.size            ? 1 : 0, // size
                d: appConfig.desktop         ? 1 : 0, // desktop
                a: appConfig.activity        ? 1 : 0, // activity
                m: appConfig.minimized       ? 1 : 0, // minimized
                k: appConfig.keepAbove       ? 1 : 0, // keepAbove
                b: appConfig.keepBelow       ? 1 : 0, // keepBelow
                f: appConfig.noBorder        ? 1 : 0, // noBorder
                w: {}                                 // windows
            };
            for (let windowKey in application.windows) {
                let window = application.windows[windowKey];
                convertedOverrides[applicationKey].w[windowKey] = {
                    o: window.override        ? 1 : 0, // override
                    c: window.rememberOnClose ? 1 : 0, // rememberOnClose
                    n: window.rememberNever   ? 1 : 0, // rememberNever
                    r: window.rememberAlways  ? 1 : 0, // rememberAlways
                    p: window.position        ? 1 : 0, // position
                    s: window.size            ? 1 : 0, // size
                    d: window.desktop         ? 1 : 0, // desktop
                    a: window.activity        ? 1 : 0, // activity
                    m: window.minimized       ? 1 : 0, // minimized
                    k: window.keepAbove       ? 1 : 0, // keepAbove
                    b: window.keepBelow       ? 1 : 0, // keepBelow
                    f: window.noBorder        ? 1 : 0  // noBorder
                };
            }
        }

        // log('Attempting to save overrides: ' + JSON.stringify(convertedOverrides));
        settings.rememberwindowpositions_configOverrides = JSON.stringify(convertedOverrides);
        // log('Overrides saved!');
    }

    Settings {
        // Saved in default settings file ~/.config/kde.org/kwin.conf
        id: settings
        property string rememberwindowpositions_windows: "{}"
        property string rememberwindowpositions_configOverrides: "{}"
        property string rememberwindowpositions_liveBackups: "{}"
        property string rememberwindowpositions_liveBackupsExtras: "{}"
        property int rememberwindowpositions_currentDefaultOverrideCount: 0
        // property bool rememberwindowpositions_autoShowMainMenu: true
    }

    Connections {
        target: Workspace

        function onWindowAdded(client) {
            addWindow(client, true);
        }

        // Using client.closed.connect(onClosed); instead since it's faster and more accurate
        // function onWindowRemoved(client) {
        //     removeWindow(client);
        // }

        function onWindowActivated(client) {
            onActivateWindow(client);
        }

        function onScreensChanged() {
            updateDisplayConfigKey();
            if (config.perDisplayConfigRestore) {
                displayConfigApplyTimer.restart();
            }
        }
    }

    Component.onCompleted: {
        debugLogs = KWin.readConfig("debugLogs", false);
        // Script is loaded - init config
        log('Loaded...');
        cacheWindowOrder();
        loadConfig();
        updateDisplayConfigKey();
        appliedConfigKey = displayConfigKey;
        loadOverridesFromSettings();
        loadWindowsFromSettings();
        addDefaultOverrides();

        sessionStartedTimer.setTimeout(2 * 60 * 1000); // 2 minute session start countdown

        // Add existing windows
        const clients = Workspace.stackingOrder;
        for (var i = 0; i < clients.length; i++) {
            addWindow(clients[i], true);
        }

        // Clear expired apps to reduce used save-file space
        clearExpiredApps();

        if (config.liveBackup) {
            liveBackupTimer.interval = config.liveBackupInterval * 1000;
            liveBackupTimer.start();
        }

        if (config.sessionStartBlock) {
            disableRestorationTimer.interval = config.sessionStartBlockTime * 1000;
            disableRestorationTimer.start();
        }

        // if (settings.rememberwindowpositions_autoShowMainMenu) {
        //     showMainMenu();
        // }
    }

    Component.onDestruction: {
        log('Closing...');
        shuttingDown = true;
        updateSessionRestoreSaves();
        saveLiveBackup();
        saveWindowsToSettings(true);
        saveOverridesToSettings();
    }

    function showMainMenu() {
        if (!mainMenuWindow) {
            mainMenuWindow = mainmenu.createObject(root);
        }
        if (!mainMenuWindow.visible) {
            mainMenuWindow.show();
            mainMenuWindow.initMainMenu();
        }
    }

    function closeMainMenu() {
        if (mainMenuWindow && mainMenuWindow.visible) {
            mainMenuWindow.close();
        }
    }

    function selectWindow() {
        identifyWindow = true;
    }

    function windowIdentified(client) {
        if (client.desktopWindow && client.resourceClass == "plasmashell") {
            log('Desktop window clicked waiting for real window selection...');
        } else {
            identifyWindow = false;
            mainMenuWindow.windowSelected(client);
        }
    }

    Component {
        id: mainmenu

        MainMenu {
            defaultConfig: root.defaultConfig
            overrides: root.config.overrides
            // showFirstTimeHint: settings.rememberwindowpositions_autoShowMainMenu
        }
    }

    ShortcutHandler {
        name: "Remember Window Positions: Show Config"
        text: "Remember Window Positions: Show Config"
        sequence: "Meta+Ctrl+W"
        onActivated: {
            if (mainMenuWindow && mainMenuWindow.visible) {
                closeMainMenu();
            } else {
                showMainMenu();
            }
        }
    }

    ShortcutHandler {
        name: "Remember Window Positions: Block Restore"
        text: "Remember Window Positions: Block Restoration Toggle"
        sequence: "Meta+X"
        onActivated: {
            if (disableRestorationTimer.running) {
                disableRestorationTimer.stop();
            }
            switch (restoreMode) {
                case 0:
                    restoreMode++;
                    onScreenDisplay.show('Blocking restoration of NEXT window!', 'emblem-unreadable');
                    break;
                case 1:
                    restoreMode++;
                    onScreenDisplay.show('Blocking restoration of ALL windows!', 'emblem-readonly');
                    break;
                case 2:
                    restoreMode = 0;
                    onScreenDisplay.show('Restoring ALL saved windows!', 'emblem-default');
                    break;
            }
        }
    }

    ShortcutHandler {
        name: "Remember Window Positions: Save Current Layout"
        text: "Remember Window Positions: Save Current Layout"
        sequence: "Meta+Ctrl+Shift+S"
        onActivated: saveCurrentLayout()
    }

    DBusCall {
        id: onScreenDisplay
        service: "org.kde.plasmashell"
        path: "/org/kde/osdService"
        method: "showText"

        function show(message, icon) {
            this.arguments = [icon, message];
            this.call();
        }
    }
}
