import QtQuick
import Quickshell.Io

// Asks once whether something is so (a `test` command) and says yes or no.
//   FolderCheck { id: check; onAnswer: ok => ... }  check.exec(["test", "-d", path])
Process {
    signal answer(bool ok)
    onExited: code => answer(code === 0)
}
