/* Run with macOS osascript -l JavaScript in the dedicated test desktop. */
ObjC.import('AppKit');
const systemEvents = Application('System Events');
const shell = Application.currentApplication();
shell.includeStandardAdditions = true;
const textEdit = systemEvents.processes.byName('TextEdit');
const finder = systemEvents.processes.byName('Finder');
const windows = [];

function quote(s) {
    return "'" + s.replace(/'/g, "'\\''") + "'";
}

function until(description, condition) {
    const deadline = Date.now() + 10000;
    while (Date.now() < deadline) {
        const result = condition();
        if (result) return result;
        delay(0.15);
    }
    throw Error('Timed out: ' + description);
}

function displays() {
    const screens = $.NSScreen.screens;
    if (screens.count !== 2) throw Error('Expected exactly two extended displays.');
    const primaryTop = screens.objectAtIndex(0).frame.origin.y + screens.objectAtIndex(0).frame.size.height;
    const areas = [0, 1].map(i => {
        const rect = screens.objectAtIndex(i).visibleFrame;
        return { x: rect.origin.x, y: primaryTop - rect.origin.y - rect.size.height,
            width: rect.size.width, height: rect.size.height };
    });
    if (areas[0].x === areas[1].x && areas[0].y === areas[1].y) throw Error('Disable display mirroring.');
    if (areas[0].width < 1440 || areas[0].height < 850) throw Error('Use a primary work area of at least 1440 x 850 points.');
    return areas;
}

function bounds(window) {
    return [window.position(), window.size()].flat().join(',');
}

function onDisplay(window, display) {
    const [x, y] = window.position();
    const [width, height] = window.size();
    const cx = x + width / 2;
    const cy = y + height / 2;
    return cx >= display.x && cx < display.x + display.width &&
        cy >= display.y && cy < display.y + display.height;
}

function minimized(window) {
    return window.attributes.byName('AXMinimized').value() === true;
}

function focusTitle(process) {
    if (!process.frontmost() || !process.windows.length) return '';
    return process.windows[0].name();
}

function visibleTitles() {
    return windows.filter(item => !minimized(item.window)).map(item => item.name);
}

function page(count, description, expected) {
    const valid = () => {
        const visible = visibleTitles();
        const focus = focusTitle(textEdit);
        return visible.length === count && visible.includes(focus) && (!expected || focus === expected);
    };
    until(description, valid);
    delay(0.65);
    if (!valid()) throw Error('Window focus or page changed after settling: ' + description);
    console.log('PASS ' + description + ' (' + count + ' visible TextEdit windows)');
}

function select(item) {
    // Restore and raise using the same Accessibility actions exposed to desktop tools.
    textEdit.frontmost = true;
    if (minimized(item.window)) item.window.attributes.byName('AXMinimized').value = false;
    item.window.actions.byName('AXRaise').perform();
    until('selected visible TextEdit window', () => focusTitle(textEdit) === item.name && !minimized(item.window));
}

function shortcut(key, shift) {
    const modifiers = ['control down', 'option down'];
    if (shift) modifiers.push('shift down');
    systemEvents.keyCode(key, { using: modifiers });
}

function run(args) {
    const areas = displays();
    console.log('macOS displays (points) ' + JSON.stringify(areas));
    // Query System Events separately to identify missing Automation or runner Accessibility grants.
    if (!finder.exists()) throw Error('Finder and an unlocked graphical session are required.');
    finder.windows();
    if (args[0] === 'preflight') return;
    const work = args[0];
    if (textEdit.exists() && textEdit.windows().length) throw Error('Close all TextEdit windows in the test account.');
    if (finder.windows().length) throw Error('Close all Finder windows in the test account.');

    let originalFrame;
    let finderWindow;
    try {
        for (let index = 1; index <= 9; index++) {
            const document = work + '/Paging-' + index + '.txt';
            shell.doShellScript('printf "CosmicTile desktop test\\n" > ' + quote(document));
            shell.doShellScript('/usr/bin/open -a TextEdit ' + quote(document));
            const name = 'Paging-' + index + '.txt';
            // Finder's extension visibility can also hide the extension in the title.
            const item = until('TextEdit opened fixture ' + index, () => {
                const nameWithoutExtension = 'Paging-' + index;
                for (const candidate of textEdit.windows()) {
                    const title = candidate.name();
                    if (title === name || title === nameWithoutExtension) return { window: candidate, name: title };
                }
                return false;
            });
            // Re-resolve by title because System Events enumeration indexes change with z-order.
            item.window = textEdit.windows.byName(item.name);
            windows.push(item);
            if (index === 1) {
                select(item);
                item.window.size = [680, 460];
                item.window.position = [areas[0].x + 100, areas[0].y + 100];
                originalFrame = bounds(item.window);
                shortcut(17); // Control + Option + T
                until('first window tiled', () => bounds(item.window) !== originalFrame);
            }
            page(((index - 1) % 4) + 1, 'foreground after opening window ' + index, item.name);
        }

        shortcut(121); // Page Down
        page(4, 'page wraps to first');
        const firstFrames = new Map(windows.filter(item => !minimized(item.window))
            .map(item => [item.name, bounds(item.window)]));
        shortcut(121);
        page(4, 'page advances to second');
        if (visibleTitles().some(name => firstFrames.has(name))) throw Error('Pages share windows.');
        shortcut(121);
        page(1, 'page advances to third', windows[8].name);
        shortcut(116); // Page Up
        page(4, 'previous page');
        shortcut(116);
        page(4, 'return to first page');
        for (const item of windows.filter(item => firstFrames.has(item.name))) {
            if (minimized(item.window) || bounds(item.window) !== firstFrames.get(item.name)) {
                throw Error('First page did not retain its layout.');
            }
        }

        select(windows[8]);
        page(1, 'restoring a parked window activates its page', windows[8].name);
        systemEvents.keystroke('o', { using: 'command down' });
        until('TextEdit Open dialog', () => textEdit.windows().some(window =>
            window.sheets().length || window.subrole() === 'AXDialog'));
        delay(0.65);
        if (visibleTitles().length !== 1) throw Error('The Open dialog changed the visible page.');
        console.log('PASS TextEdit Open dialog stays floating');
        systemEvents.keyCode(53); // Escape
        page(1, 'focus after dismissing the Open dialog', windows[8].name);

        shortcut(46); // Control + Option + M
        until('transfer to inactive display', () => onDisplay(windows[8].window, areas[1]));
        console.log('PASS transfer to display with tiling off');

        const anchor = work + '/CosmicTile-page-anchor';
        shell.doShellScript('/bin/mkdir ' + quote(anchor) + ' && /usr/bin/open -a Finder ' + quote(anchor));
        finderWindow = finder.windows.byName('CosmicTile-page-anchor');
        until('Finder window', () => finderWindow.exists());
        finder.frontmost = true;
        finderWindow.position = [areas[1].x + 80, areas[1].y + 80];
        const beforeTiling = bounds(finderWindow);
        shortcut(17);
        until('Finder tiled on second display', () => bounds(finderWindow) !== beforeTiling);
        select(windows[0]);
        const finderTiled = bounds(finderWindow);
        shortcut(121);
        delay(1.25);
        if (minimized(finderWindow) || bounds(finderWindow) !== finderTiled) {
            throw Error('Paging on the first display changed Finder on the second display.');
        }
        console.log('PASS paging leaves the other display unchanged');

        select(windows[8]);
        shortcut(46);
        until('transfer back with visible foreground', () => onDisplay(windows[8].window, areas[0]) &&
            !minimized(windows[8].window) && focusTitle(textEdit) === windows[8].name);
        page(1, 'transfer back activates the destination page', windows[8].name);
        systemEvents.keystroke('w', { using: 'command down' });
        until('ninth window closed', () => !windows[8].window.exists());
        windows.pop();
        page(4, 'focus returns to a visible tile after closing last window on its page');

        const userMinimized = windows.find(item => item !== windows[0] && !minimized(item.window));
        userMinimized.window.attributes.byName('AXMinimized').value = true;
        until('user-minimized window', () => minimized(userMinimized.window));
        shortcut(17, true);
        until('restore parked windows and placement', () => bounds(windows[0].window) === originalFrame &&
            visibleTitles().length === 7 && minimized(userMinimized.window));
        console.log('PASS disabling tiling restores parked windows and their placement');
    } finally {
        // Close only the test documents, each created unmodified in the temporary directory.
        try {
            systemEvents.keyCode(53);
            for (const item of windows) {
                if (item.window.exists()) item.window.buttons.whose({ subrole: 'AXCloseButton' })[0].click();
            }
            if (finderWindow && finderWindow.exists()) finderWindow.buttons.whose({ subrole: 'AXCloseButton' })[0].click();
        } catch (error) {
            console.log('Fixture cleanup: ' + error.message);
        }
    }
}
