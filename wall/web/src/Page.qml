import QtQuick
import QtWebEngine

// One web wallpaper on one monitor. `host` (Host in host.cpp) says what to
// load and when to stand still.
Item {
    id: root
    required property var host
    required property string monitor
    required property var pageProfile
    required property url page
    required property string api

    property bool paused: false
    // Render scale: a smaller view, zoomed so the page keeps its layout,
    // drawn larger
    property real renderScale: 1
    // Loaded and told its properties
    property bool started: false

    Rectangle {
        anchors.fill: parent
        color: "black"
    }

    // The last frame, standing while the page is frozen (a frozen page
    // draws nothing and must be hidden). Under the page and visible as soon
    // as a picture is wanted: Qt never fills one that is not drawn.
    ShaderEffectSource {
        id: still
        anchors.fill: parent
        sourceItem: view
        live: false
        visible: false
        onScheduledUpdateCompleted: if (root.paused) {
            view.visible = false;
            view.lifecycleState = WebEngineView.LifecycleState.Frozen;
        }
        function take() {
            visible = true;
            scheduleUpdate();
        }
    }

    WebEngineView {
        id: view
        width: Math.ceil(root.width * root.renderScale)
        height: Math.ceil(root.height * root.renderScale)
        scale: root.width / Math.max(1, width)
        transformOrigin: Item.TopLeft
        zoomFactor: Math.max(0.25, root.renderScale)
        profile: root.pageProfile
        backgroundColor: "black"
        audioMuted: true

        settings.localContentCanAccessFileUrls: true
        settings.localContentCanAccessRemoteUrls: true
        settings.playbackRequiresUserGesture: false
        settings.showScrollBars: false
        settings.javascriptCanOpenWindows: false
        settings.javascriptCanAccessClipboard: false
        settings.fullScreenSupportEnabled: false
        settings.screenCaptureEnabled: false
        settings.pluginsEnabled: false
        settings.pdfViewerEnabled: false
        settings.errorPageEnabled: false
        settings.focusOnNavigationEnabled: false
        settings.webRTCPublicInterfacesOnly: true

        userScripts.collection: [{
            name: "someshell",
            sourceCode: root.api,
            injectionPoint: WebEngineScript.DocumentCreation,
            worldId: WebEngineScript.MainWorld,
            runsOnSubFrames: false
        }]
        // The scripts must be there before the first load
        Component.onCompleted: url = root.page

        onLoadingChanged: info => {
            if (info.status === WebEngineView.LoadSucceededStatus) {
                root.started = true;
                root.host.pageLoaded(root.monitor);
            } else if (info.status === WebEngineView.LoadFailedStatus) {
                root.host.pageFailed(root.monitor, info.errorString);
            }
        }
        onJavaScriptConsoleMessage: (level, message, line, source) => root.host.pageSaid(root.monitor, level, message, line, source)
        onRenderProcessTerminated: (status, code) => { if (status !== WebEngineView.NormalTerminationStatus) root.host.pageCrashed(status, code); }

        // Code from strangers: nothing but drawing
        onNavigationRequested: request => { if (request.isMainFrame && !root.host.mayGo(request.url)) request.reject(); }
        onNewWindowRequested: request => {}
        onPermissionRequested: permission => permission.deny()
        onFullScreenRequested: request => request.reject()
        onJavaScriptDialogRequested: request => { request.accepted = true; request.dialogReject(); }
        onFileDialogRequested: request => { request.accepted = true; request.dialogReject(); }
        onColorDialogRequested: request => { request.accepted = true; request.dialogReject(); }
        onContextMenuRequested: request => { request.accepted = true; }
        onAuthenticationDialogRequested: request => { request.accepted = true; request.dialogReject(); }
        onCertificateError: error => error.rejectCertificate()
        onDesktopMediaRequested: request => request.cancel()
        onFileSystemAccessRequested: request => request.reject()
        onRegisterProtocolHandlerRequested: request => request.reject()
        onWebAuthUxRequested: request => request.cancel()
        onSelectClientCertificate: selection => selection.selectNone()
    }

    // After setPaused(true) has reached the page
    Timer {
        id: freeze
        interval: 120
        onTriggered: if (root.paused) still.take()
    }
    onPausedChanged: {
        if (paused) {
            // Not loaded yet: it goes on to its first picture (onStartedChanged)
            if (!started)
                return;
            run("window.__someshell?.paused(true)");
            freeze.restart();
            return;
        }
        freeze.stop();
        first.stop();
        view.lifecycleState = WebEngineView.LifecycleState.Active;
        view.visible = true;
        still.visible = false;
        run("window.__someshell?.paused(false)");
    }
    // Loaded while it should stand still: a moment for its first picture
    onStartedChanged: if (started && paused) {
        run("window.__someshell?.paused(true)");
        first.restart();
    }
    Timer {
        id: first
        interval: 1500
        onTriggered: if (root.paused) still.take()
    }

    function run(js) {
        if (started)
            view.runJavaScript(js, WebEngineScript.MainWorld);
    }
}
