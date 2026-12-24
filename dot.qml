import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

ShellRoot {
    id: root

    // Things to play with
    readonly property real frequency: 2 // Hz, how fast it reacts
    readonly property real damping: 0.5 // 0 = swings forever, below 1 = overshoots, 1 or more = no wobble
    readonly property real response: 1 // 0 = eases in, above 1 = overshoots, negative = winds up first
    readonly property real size: 28 // pixels

    // Position and velocity, in Hyprland's global layout coordinates
    property point dot: Qt.point(0, 0)
    property point velocity: Qt.point(0, 0)
    property var cursor: null // the latest answer from Hyprland
    property var lastCursor: null

    // Each request needs a fresh connection: connect -> write -> read -> close
    Socket {
        id: ipc
        path: Hyprland.requestSocketPath
        onConnectedChanged: if (connected) { write("cursorpos"); flush() }
        parser: SplitParser {
            splitMarker: ""
            onRead: data => {
                const [x, y] = data.split(",").map(Number)
                ipc.connected = false
                root.cursor = Qt.point(x, y)
            }
        }
    }

    // Exactly one step per drawn frame. A separate timer, or stepping whenever an
    // answer arrives, now and then squeezes two steps into one frame: a visible jump.
    FrameAnimation {
        running: true
        onTriggered: {
            if (root.cursor !== null) root.follow(root.cursor, frameTime)
            if (!ipc.connected) ipc.connected = true // ask for the next position
        }
    }

    // The dot obeys  y + k1 y' + k2 y'' = x + k3 x'  (x = cursor, y = dot).
    // Pole-zero matching picks k1, k2, k3 for a time step T so that every pole and
    // zero s of the real equation lands on exp(s T). This keeps it stable for any T.
    function matched(T) {
        const w = 2 * Math.PI * frequency
        const d = w * Math.sqrt(Math.abs(damping * damping - 1))

        // Poles: their sum and product after mapping to exp(s T)
        const decay = Math.exp(-damping * w * T)
        const sum = 2 * decay * (damping <= 1 ? Math.cos(d * T) : Math.cosh(d * T))
        const product = decay * decay
        const k2 = T * T / (1 + product - sum)
        const k1 = k2 * (1 - product) / T

        // Zero: at s = -1 / k3
        let k3 = response * damping / w
        if (k3 !== 0) k3 = T / (Math.exp(T / k3) - 1)

        return { k1, k2, k3 }
    }

    // One time step for one axis
    function step(y, v, x, lastX, T, k) {
        y += T * v
        v += T * (x + k.k3 * (x - lastX) / T - y - k.k1 * v) / k.k2
        return [y, v]
    }

    function follow(cursor, T) {
        if (lastCursor === null) {
            dot = cursor
        } else if (T > 0) {
            const k = matched(T)
            const [x, vx] = step(dot.x, velocity.x, cursor.x, lastCursor.x, T, k)
            const [y, vy] = step(dot.y, velocity.y, cursor.y, lastCursor.y, T, k)
            dot = Qt.point(x, y)
            velocity = Qt.point(vx, vy)
        } else {
            return
        }
        lastCursor = cursor
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            visible: Hyprland.focusedMonitor?.name === modelData.name

            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "cursor-dot"
            mask: Region {} // empty input region: clicks pass through

            Rectangle {
                x: root.dot.x - modelData.x - width / 2
                y: root.dot.y - modelData.y - height / 2
                width: root.size
                height: width
                radius: width / 2
                color: "#b07aa2f7"
                border { color: "#7aa2f7"; width: 3 }
            }
        }
    }
}
