import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Shapes

ShellRoot {
    id: root

    // Things to play with
    readonly property int points: 24
    readonly property real radius: 60 // pixels
    readonly property real pull: 0.08 // how hard the cursor pulls, 0..1
    readonly property real stiffness: 0.15 // how hard it springs back to round, 0..1; less = softer
    readonly property real drag: 0.3 // speed lost every step, 0..1; less = wobblier

    // Cursor position in Hyprland's global layout coordinates
    property point cursor: Qt.point(0, 0)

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

    // A ring of points. Each remembers its previous position, so its speed is
    // simply the distance it moved in the last step (Verlet integration).
    function circle(center) {
        const ring = []
        for (let i = 0; i < points; i++) {
            const angle = 2 * Math.PI * i / points
            const x = center.x + radius * Math.cos(angle)
            const y = center.y + radius * Math.sin(angle)
            ring.push({ x, y, lastX: x, lastY: y })
        }
        return ring
    }

    function area(ring) {
        let sum = 0
        ring.forEach((a, i) => {
            const b = ring[(i + 1) % points]
            sum += a.x * b.y - b.x * a.y
        })
        return sum / 2
    }

    // Shape matching: lay a perfect circle over the body, as close as it fits, and
    // spring every point towards its own place on that circle.
    function simulate(ring, target, screen) {
        const centerX = ring.reduce((sum, p) => sum + p.x, 0) / points
        const centerY = ring.reduce((sum, p) => sum + p.y, 0) / points

        // The circle's rotation that fits the points best
        let sin = 0
        let cos = 0
        ring.forEach((p, i) => {
            const angle = 2 * Math.PI * i / points
            const dx = p.x - centerX
            const dy = p.y - centerY
            cos += dx * Math.cos(angle) + dy * Math.sin(angle)
            sin += dy * Math.cos(angle) - dx * Math.sin(angle)
        })
        const rotation = Math.atan2(sin, cos)

        // Keep the area: a squashed body aims for a bigger circle, so it bulges
        const fullArea = Math.PI * radius * radius
        const size = radius * Math.sqrt(fullArea / Math.max(area(ring), fullArea / 4))

        const toCursorX = target.x - centerX
        const toCursorY = target.y - centerY
        const distance = Math.hypot(toCursorX, toCursorY) || 1

        return ring.map((p, i) => {
            const angle = 2 * Math.PI * i / points + rotation
            const outX = Math.cos(angle)
            const outY = Math.sin(angle)

            // The side facing the cursor is pulled hardest, which stretches the body.
            // Past 2 radii it stretches no further, so a mouse flick does not tear it.
            const facing = (outX * toCursorX + outY * toCursorY) / distance // -1..1
            const force = pull * (1 + facing * Math.min(1, 2 * radius / distance))

            const x = p.x + (p.x - p.lastX) * (1 - drag) + toCursorX * force
                + (centerX + size * outX - p.x) * stiffness
            const y = p.y + (p.y - p.lastY) * (1 - drag) + toCursorY * force
                + (centerY + size * outY - p.y) * stiffness

            // Walls: stay on the screen
            return {
                x: Math.max(0, Math.min(screen.width, x)),
                y: Math.max(0, Math.min(screen.height, y)),
                lastX: p.x, lastY: p.y
            }
        })
    }

    // A smooth closed curve: each point bends the line between two midpoints
    function outline(ring) {
        const middle = (a, b) => `${(a.x + b.x) / 2},${(a.y + b.y) / 2}`
        let path = `M ${middle(ring[ring.length - 1], ring[0])}`
        for (let i = 0; i < ring.length; i++)
            path += ` Q ${ring[i].x},${ring[i].y} ${middle(ring[i], ring[(i + 1) % ring.length])}`
        return path
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            visible: Hyprland.focusedMonitor?.name === modelData.name

            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "cursor-softbody"
            mask: Region {} // empty input region: clicks pass through

            property var ring: root.circle({ x: modelData.width / 2, y: modelData.height / 2 })

            // Exactly one step per drawn frame. A separate timer drifts against the
            // screen and now and then squeezes two steps into one frame: a visible jump.
            FrameAnimation {
                running: win.visible
                onTriggered: {
                    const target = { x: root.cursor.x - win.modelData.x, y: root.cursor.y - win.modelData.y }
                    win.ring = root.simulate(win.ring, target, win.modelData)
                    if (!ipc.connected) ipc.connected = true // ask for the next cursor position
                }
            }

            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer // smooth edges
                ShapePath {
                    fillColor: "#b07aa2f7"
                    strokeColor: "#7aa2f7"
                    strokeWidth: 3
                    PathSvg { path: root.outline(win.ring) }
                }
            }
        }
    }
}
