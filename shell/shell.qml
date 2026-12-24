//@ pragma UseQApplication
// SomeShell: the island shell. Started by hypr/scripts/shell.sh (qs -c someshell).
// UseQApplication: tray menus are platform menus.
import QtQuick
import Quickshell
import "top"
import "wallpaper"
import "capture"
import "edit"
import "overview"
import "lock"
import "settings"
import "osk"
import "gameoverlay"
import qs.core
import qs.services

ShellRoot {
    // Services that must run from the start: the notification server, the
    // night light schedule, the battery alerts and the lock (it locks again
    // after a crash while locked), the Android slot check for the power page, and
    // keep awake (Always, or a session's, holds its idle block from the start),
    // the displays (the touch screen and pen follow the built-in panel) and
    // touch (devices and the last input kind) with its gestures
    Component.onCompleted: {
        KeepAwake.on;
        Notifications.dnd;
        NightLight.on;
        Battery.available;
        Locker.locked;
        DualBoot.available;
        Auth.registered;
        Displays.saved;
        Touch.hasTouch;
    }
    // Quick Share's helper: from the start only to receive, else
    // when something first asks for it (Control, its page, a drop)
    readonly property bool share: Config.loaded && Config.share.receive && Share.available
    // Asked for only with a touch screen (`&&`): without one the gestures and
    // windows by finger are never made
    readonly property bool gestures: Touch.hasTouch && Gestures.wanted

    Variants {
        model: Quickshell.screens
        WallpaperWindow {}
    }

    Variants {
        model: Quickshell.screens
        TopBar {}
    }

    // The separate dock (Notch and Plain styles), only while it is on
    LazyLoader {
        active: Desktop.dock.enabled && Desktop.style !== "dock"
        Variants {
            model: Quickshell.screens
            Dock {}
        }
    }

    // Touch screen edges, only while a touch screen exists, on its monitor
    // (every monitor when it maps to none in particular)
    LazyLoader {
        active: Touch.hasTouch
        Variants {
            model: Quickshell.screens.filter(s => !Touch.monitor || s.name === Touch.monitor)
            TouchEdges {}
        }
    }

    // Windows by finger: the bar over a floating one, and where it would snap
    LazyLoader {
        active: Touch.hasTouch && WindowGrab.held !== null
        WindowHandle {}
    }
    LazyLoader {
        active: Touch.hasTouch && WindowGrab.snap !== ""
        SnapPreview {}
    }

    // Edit mode, only while editing
    LazyLoader {
        active: Ui.editing
        Variants {
            model: Quickshell.screens
            EditWindow {}
        }
    }

    // The overview, only while open, on one monitor
    LazyLoader {
        active: Ui.overview
        Overview {}
    }

    // The game overlay: only on a monitor where a panel has something to
    // show, or the edit view is open (any layer there ends direct scanout)
    Variants {
        model: Quickshell.screens.filter(s => GameOverlay.shownOn(s.name).length > 0
            || (GameOverlay.editing && s.name === GameOverlay.monitor))
        GameOverlayWindow {}
    }

    // The capture picker, only while picking
    LazyLoader {
        active: Capture.picking
        Variants {
            model: Quickshell.screens
            Picker {}
        }
    }

    // The line around a region being recorded
    LazyLoader {
        active: Recorder.recording && Recorder.box !== null
        RecordFrame {}
    }

    // The lock screen, only while locked (or previewed)
    LazyLoader {
        active: Locker.shown
        Lock {}
    }

    // The on-screen keyboard, only while shown (never while locked: the lock
    // page draws its own keys)
    LazyLoader {
        active: Ui.osk && !Locker.locked
        OskWindow {}
    }

    // The settings window, only while open
    LazyLoader {
        active: Ui.settings
        SettingsWindow {}
    }

    Shortcuts {}
    Ipc {}
}
