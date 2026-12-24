import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

ShellRoot {
    id: root

    // Things to play with
    readonly property int segments: 20
    readonly property real slack: 1 // 1 = just reaches the top corners, more = curlier
    readonly property real maxBend: 360 // degrees between neighbouring bones; keep above 360 / segments
    readonly property int maxIterations: 10
    readonly property real tolerance: 0.5 // pixels
    readonly property real relax: 0 // pull towards a smooth arc on every move, 0..1
    readonly property real margin: 20 // keep joints this far inside the screen

    // Cursor position in Hyprland's global layout coordinates
    property point cursor: Qt.point(0, 0)
    property point latest: Qt.point(0, 0) // newest answer, used from the next frame on

    // Each request needs a fresh connection: connect -> write -> read -> close
    Socket {
        id: ipc
        path: Hyprland.requestSocketPath
        onConnectedChanged: if (connected) { write("cursorpos"); flush() }
        parser: SplitParser {
            splitMarker: ""
            onRead: data => {
                const [x, y] = data.split(",").map(Number)
                root.latest = Qt.point(x, y)
                ipc.connected = false
            }
        }
    }

    // Exactly one step per drawn frame. A separate timer, or stepping whenever an
    // answer arrives, now and then squeezes two steps into one frame: a visible jump.
    FrameAnimation {
        running: true
        onTriggered: {
            root.cursor = root.latest
            if (!ipc.connected) ipc.connected = true // ask for the next position
        }
    }

    // --- FABRIK ---

    // Wrap an angle to -PI..PI
    function wrap(angle) {
        return Math.atan2(Math.sin(angle), Math.cos(angle))
    }

    function angleOf(from, to) {
        return Math.atan2(to.y - from.y, to.x - from.x)
    }

    function step(from, angle, length) {
        return { x: from.x + length * Math.cos(angle), y: from.y + length * Math.sin(angle) }
    }

    function reached(p, target) {
        const tip = p[p.length - 1]
        return Math.hypot(tip.x - target.x, tip.y - target.y) < tolerance
    }

    // Place the next joint as close as possible to the `wanted` angle, inside the
    // screen and within maxBend of `straight` (the previous bone's angle).
    function placeInside(from, wanted, straight, length, screen, margin) {
        const limit = maxBend * Math.PI / 180
        const right = screen.width - margin
        const bottom = screen.height - margin

        // The best angle is the wanted one, a bend limit, or one that touches an edge
        const angles = [wanted, straight - limit, straight + limit]
        for (const x of [margin, right]) {
            const a = Math.acos((x - from.x) / length) // NaN if the edge is out of reach
            angles.push(a, -a)
        }
        for (const y of [margin, bottom]) {
            const a = Math.asin((y - from.y) / length)
            angles.push(a, Math.PI - a)
        }

        const inside = angles.filter(a => {
            const p = step(from, a, length)
            return p.x > margin - 0.01 && p.x < right + 0.01 && p.y > margin - 0.01 && p.y < bottom + 0.01
        })
        const allowed = inside.filter(a => Math.abs(wrap(a - straight)) < limit + 0.001)

        // Facing a wall both rules may be impossible; then the screen wins
        const options = allowed.length ? allowed : inside.length ? inside : [wanted]
        const turn = a => Math.abs(wrap(a - wanted))
        return step(from, options.reduce((a, b) => turn(b) < turn(a) ? b : a), length)
    }

    // Takes the old joints and returns new ones whose tip approaches `target`.
    // Starting from the previous pose is what makes the motion continuous.
    function fabrik(oldJoints, target, length, screen) {
        const p = oldJoints.slice()
        const base = p[0]
        const tip = p.length - 1

        for (let n = 0; n < maxIterations; n++) {
            // Backward: put the tip on the target, drag the rest after it
            p[tip] = target
            for (let i = tip - 1; i >= 0; i--) p[i] = step(p[i + 1], angleOf(p[i + 1], p[i]), length)

            // Forward: put the base back, drag the rest after it. The limits
            // go only here: in both passes the arm locks up more often.
            p[0] = base
            for (let i = 1; i <= tip; i++) {
                const wanted = angleOf(p[i - 1], p[i])
                const straight = i > 1 ? angleOf(p[i - 2], p[i - 1]) : wanted
                // The tip gets no margin, so it can follow the cursor to the very edge
                p[i] = placeInside(p[i - 1], wanted, straight, length, screen, i < tip ? margin : 0)
            }
            if (reached(p, target)) break
        }
        return p
    }

    // An arc with equal bends reaches any target and changes smoothly as the target
    // moves. Returns the pose moved part of the way (pull: 0..1) towards that arc.
    // side: 1 or -1, which way the arc curls.
    function towardsArc(p, target, length, pull, side) {
        const bones = p.length - 1
        const bends = []
        for (let i = 2; i <= bones; i++)
            bends.push(wrap(angleOf(p[i - 1], p[i]) - angleOf(p[i - 2], p[i - 1])))

        // Binary search for the bend whose arc spans exactly base -> target
        const distance = Math.hypot(target.x - p[0].x, target.y - p[0].y)
        let low = 0
        let high = 2 * Math.PI / bones // a closed circle
        for (let n = 0; n < 30; n++) {
            const mid = (low + high) / 2
            const span = length * Math.sin(bones * mid / 2) / Math.sin(mid / 2)
            if (span > distance) low = mid
            else high = mid
        }

        const bend = side * low
        const arcStart = angleOf(p[0], target) - bend * (bones - 1) / 2

        const start = angleOf(p[0], p[1])
        let angle = start + pull * wrap(arcStart - start)
        const q = [p[0], step(p[0], angle, length)]
        for (const old of bends) {
            angle += old + pull * (bend - old)
            q.push(step(q[q.length - 1], angle, length))
        }
        return q
    }

    // The small constant pull keeps the arm from curling into a pose it cannot get
    // out of. If it still falls short, pull harder, also towards the mirrored arc.
    function solve(joints, target, length, screen) {
        const miss = p => Math.hypot(p[p.length - 1].x - target.x, p[p.length - 1].y - target.y)
        let best = null
        for (const [pull, side] of [[relax, 1], [0.25, 1], [0.25, -1], [0.5, 1], [0.5, -1], [1, 1], [1, -1]]) {
            const p = fabrik(towardsArc(joints, target, length, pull, side), target, length, screen)
            if (!best || miss(p) < miss(best)) best = p
            if (reached(best, target)) break
        }
        return best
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
            WlrLayershell.namespace: "ik-arm"
            mask: Region {} // empty input region: clicks pass through

            readonly property real bone:
                Math.hypot(modelData.width / 2, modelData.height) * root.slack / root.segments

            property var joints: startPose()

            // A gentle arc. A perfectly straight arm could never learn to bend.
            function startPose() {
                const p = [{ x: modelData.width / 2, y: modelData.height }]
                for (let i = 0; i < root.segments; i++) {
                    const angle = -Math.PI / 2 + i * 0.2
                    p.push({ x: p[i].x + bone * Math.cos(angle), y: p[i].y + bone * Math.sin(angle) })
                }
                return p
            }

            Connections {
                target: root
                function onCursorChanged() {
                    const target = { x: root.cursor.x - win.modelData.x, y: root.cursor.y - win.modelData.y }
                    win.joints = root.solve(win.joints, target, win.bone, win.modelData)
                }
            }

            // Bones, from joint i to joint i + 1, thinner towards the tip
            Repeater {
                model: root.segments
                Rectangle {
                    required property int index
                    readonly property var from: win.joints[index]
                    readonly property var to: win.joints[index + 1]
                    x: from.x
                    y: from.y - height / 2
                    width: win.bone
                    height: 24 - 16 * index / root.segments
                    radius: height / 2
                    color: "#b07aa2f7"
                    transformOrigin: Item.Left
                    rotation: Math.atan2(to.y - from.y, to.x - from.x) * 180 / Math.PI
                    antialiasing: true
                }
            }

            Repeater {
                model: root.segments + 1
                Rectangle {
                    required property int index
                    x: win.joints[index].x - width / 2
                    y: win.joints[index].y - height / 2
                    width: 36 - 20 * index / root.segments
                    height: width
                    radius: width / 2
                    color: "#1a1b26"
                    border { color: "#7aa2f7"; width: 3 }
                }
            }
        }
    }
}
