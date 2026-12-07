import QtQuick
import Quickshell
import Quickshell.Wayland
import "desktopwidgets"

// The picker's deck, open and parked a few images in.
//
// The pool comes from @wallpaperRoots@ like the real thing, so this renders
// whatever is synced locally; with an empty pool it exercises the "no
// wallpapers" message instead, which is also worth seeing.
//
// `pickerOpen` is set after a beat rather than in Component.onCompleted:
// opening the picker reads currentPath(), and listProc has not come back
// with the pool yet at completion time.
Scope {
    Wallpaper { id: wp }

    Timer {
        interval: 700
        running: true
        onTriggered: {
            wp.pickerOpen = true;
            wp.setDeck(4);
        }
    }
}
