pragma Singleton
import QtQuick
import Quickshell

// Starts apps (and whatever opens a file or a link) for good, apart from the
// shell. The shell runs without huge memory pages (hypr/scripts/shell.sh) and
// its children inherit that: lib/run.pl gives an app the normal setting back.
// Small tools the shell only asks something need no Run.
//   Run.app(["xdg-open", path])
Singleton {
    readonly property string script: Quickshell.shellPath("lib/run.pl")

    function app(command, folder) {
        const all = [script].concat(command);
        Quickshell.execDetached(folder ? { command: all, workingDirectory: folder } : all);
    }
}
