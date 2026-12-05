import QtQuick
import QtMultimedia
import "."

// Reversing camera with the parking sensors drawn on the picture. Each rear
// PDC zone is a see-through block standing on the ground at the measured
// distance: a solid line where the obstacle is, fading out towards the top,
// green / yellow / red as it gets closer. The picture is split into four
// sections, one per sensor; a very close obstacle fills its whole section.
// Values come from core (IBus PDC module, cm; 255 = nothing in range).
Rectangle {
    id: root

    /// _reverseCamera (C++): videoSink, streaming.
    property var camera
    /// _ibus.parking: frontLeft..rearRight (cm).
    property var parking: ({})
    /// "km" or "mi" from the cluster; miles show inches.
    property string distanceUnit: "km"
    /// Mirror the picture (like a mirror). Off for cameras that mirror themselves.
    property bool mirrored: true
    /// Furthest distance drawn (the PDC module reports about this far).
    property int rangeCm: 150

    // The picture is split into four sections, one per rear sensor, car's
    // left to right (mirrored). A zone's block stands on a ground line that
    // drops from farY (at rangeCm) to the bottom as the obstacle comes
    // closer, and grows until, at fullCm or less, it fills its whole section.
    readonly property var rearKeys: ["rearLeft", "rearCenterLeft", "rearCenterRight", "rearRight"]
    property real farY: 0.42        // ground line at rangeCm, fraction of screen height
    property real farHeight: 0.16   // block height at rangeCm, fraction of screen height
    property int fullCm: 25         // this close or closer: the section is filled
    property real farScale: 0.45    // box width at rangeCm, as a share of its section
    property real farEdgeMargin: 0.05 // outer boxes' gap to the picture edge at rangeCm
    // Outer sensors are aimed outwards (E39: about 20 degrees), so their
    // ground line is tilted: the outer end is nearer, so lower.
    property real outerAngleDeg: 20

    signal closeRequested()

    color: "#000000"

    function cm(key) {
        const v = parking ? parking[key] : undefined
        return v === undefined || v === null ? -1 : Number(v)
    }
    function inRange(v) { return v >= 0 && v < 255 && v <= rangeCm }
    function zoneColor(v) { return v < 40 ? "#E24B4A" : (v < 90 ? "#EF9F27" : "#97C459") }
    function closest(keys) {
        let best = -1
        for (const k of keys) {
            const v = cm(k)
            if (v >= 0 && v < 255 && (best < 0 || v < best)) best = v
        }
        return best
    }
    function shown(v) {
        if (v < 0) return "Clear"
        return distanceUnit === "mi" ? Math.round(v / 2.54) + " in" : (v / 100).toFixed(2) + " m"
    }

    readonly property int rearClosest: closest(["rearLeft", "rearCenterLeft", "rearCenterRight", "rearRight"])

    onParkingChanged: { overlay.requestPaint(); mini.requestPaint() }
    onMirroredChanged: overlay.requestPaint()

    // Nothing behind this screen may be touched while it is up.
    MouseArea { anchors.fill: parent }

    VideoOutput {
        id: video
        anchors.fill: parent
        fillMode: VideoOutput.PreserveAspectCrop
        transform: Scale { origin.x: video.width / 2; xScale: root.mirrored ? -1 : 1 }
        Component.onCompleted: if (root.camera) root.camera.videoSink = video.videoSink
    }

    Text {
        anchors.centerIn: parent
        visible: !root.camera || !root.camera.streaming
        text: "Starting camera…"
        color: Mk4.dim
        font { family: Mk4.font; pixelSize: 18 }
    }

    // PDC blocks over the picture.
    Canvas {
        id: overlay
        anchors.fill: parent
        antialiasing: true
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()

        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            const W = width, H = height
            const gap = 4
            const colW = W / 4
            // Screen sections left to right. Mirrored, screen left is the car's left.
            const keys = root.mirrored ? root.rearKeys : root.rearKeys.slice().reverse()
            const tilt = Math.tan(root.outerAngleDeg * Math.PI / 180) * 0.5
            // Furthest first, so nearer boxes are drawn in front.
            const order = [0, 1, 2, 3].sort((p, q) => root.cm(keys[q]) - root.cm(keys[p]))
            for (const i of order) {
                const d = root.cm(keys[i])
                if (!root.inRange(d)) continue
                // 0 at fullCm or closer, 1 at rangeCm.
                const t = Math.max(0, Math.min(1, (d - root.fullCm) / (root.rangeCm - root.fullCm)))
                const near = 1 - t
                const lineY = H * (root.farY + (1 - root.farY) * Math.pow(near, 1.6))
                const h = H * (root.farHeight + (1 - root.farHeight) * Math.pow(near, 2))
                // Perspective: further away, the box gets smaller. Outer boxes
                // lean outwards, like the corner sensors' view.
                const sc = root.farScale + (1 - root.farScale) * Math.pow(near, 1.2)
                const outer = i === 0 || i === 3
                const out = i === 0 ? -1 : 1                    // outwards on screen
                const tanA = Math.tan(root.outerAngleDeg * Math.PI / 180)
                const fullW = colW - gap
                const boxW = fullW * sc
                // Where the boxes sit: their full sections when close; at
                // rangeCm, evenly spaced with a margin from the picture's
                // edges (same gap between every pair of boxes). In between,
                // they move with the same curve as their size.
                const farW = fullW * root.farScale
                const edge = W * root.farEdgeMargin
                const farGap = (W - 2 * edge - 4 * farW) / 3
                const nearCx = (i + 0.5) * colW
                const farCx = edge + farW / 2 + i * (farW + farGap)
                const k = 1 - Math.pow(near, 1.2)
                const cx = nearCx + (farCx - nearCx) * k
                const xa = cx - boxW / 2, xb = cx + boxW / 2
                const lean = outer ? out * h * tanA * 0.5 : 0  // top edge shift
                // Outer sections: tilt the ground line, outer end lower.
                let ya = lineY, yb = lineY
                const rise = outer ? tilt * boxW * (0.3 + 0.7 * t) : 0
                if (i === 0) { ya = lineY + rise / 2; yb = lineY - rise / 2 }
                if (i === 3) { ya = lineY - rise / 2; yb = lineY + rise / 2 }
                const c = Qt.color(root.zoneColor(d))
                const g = ctx.createLinearGradient(0, lineY, 0, lineY - h)
                g.addColorStop(0.0, Qt.rgba(c.r, c.g, c.b, 0.80))
                g.addColorStop(0.35, Qt.rgba(c.r, c.g, c.b, 0.38))
                g.addColorStop(1.0, Qt.rgba(c.r, c.g, c.b, 0.0))
                ctx.fillStyle = g
                ctx.beginPath()
                ctx.moveTo(xa, ya)
                ctx.lineTo(xb, yb)
                ctx.lineTo(xb + lean, yb - h)
                ctx.lineTo(xa + lean, ya - h)
                ctx.closePath()
                ctx.fill()
                ctx.strokeStyle = c
                ctx.lineWidth = 3 + 5 * near
                ctx.beginPath()
                ctx.moveTo(xa, ya)
                ctx.lineTo(xb, yb)
                ctx.stroke()
            }
        }
    }

    // Closest distance behind.
    Rectangle {
        anchors { left: parent.left; top: parent.top; margins: 16 }
        width: 150; height: 62; radius: 10
        color: Qt.rgba(0.055, 0.063, 0.075, 0.85)
        Text { x: 14; y: 8; text: "Rear"; color: "#A6ADB7"; font { family: Mk4.font; pixelSize: 13 } }
        Text { x: 14; y: 26; text: root.shown(root.rearClosest)
            color: root.rearClosest >= 0 ? root.zoneColor(root.rearClosest) : "#ffffff"
            font { family: Mk4.font; pixelSize: 26; weight: Font.DemiBold } }
    }

    // Car from above, front up: stacked blocks per zone (1 green, 2 yellow, 3 red).
    Rectangle {
        anchors { right: parent.right; top: parent.top; margins: 16 }
        width: 108; height: 150; radius: 10
        color: Qt.rgba(0.055, 0.063, 0.075, 0.85)
        Canvas {
            id: mini
            anchors.fill: parent
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                ctx.fillStyle = "#c9cdd2"
                ctx.fillRect(38, 40, 32, 70)
                ctx.fillStyle = "#6b737a"
                ctx.fillRect(42, 56, 24, 16)
                ctx.fillRect(42, 88, 24, 12)
                const rows = [
                    { keys: ["frontLeft", "frontCenterLeft", "frontCenterRight", "frontRight"], y: 30, dir: -1 },
                    { keys: ["rearLeft", "rearCenterLeft", "rearCenterRight", "rearRight"], y: 116, dir: 1 }
                ]
                for (const row of rows) {
                    for (let i = 0; i < 4; ++i) {
                        const d = root.cm(row.keys[i])
                        const n = !root.inRange(d) ? 0 : (d < 40 ? 3 : (d < 90 ? 2 : 1))
                        ctx.fillStyle = "#3A3F47"
                        if (n === 0) ctx.fillRect(20 + i * 17, row.y, 14, 5)
                        ctx.fillStyle = n ? root.zoneColor(d) : "#3A3F47"
                        for (let j = 0; j < n; ++j) ctx.fillRect(20 + i * 17, row.y + row.dir * j * 7, 14, 5)
                    }
                }
            }
        }
    }

    // Hide until the next time reverse is selected.
    Rectangle {
        anchors { left: parent.left; bottom: parent.bottom; margins: 18 }
        width: 48; height: 48; radius: 24
        color: closeArea.pressed ? Qt.rgba(0.2, 0.22, 0.25, 0.95) : Qt.rgba(0.055, 0.063, 0.075, 0.85)
        Text { anchors.centerIn: parent; text: "✕"; color: "#ffffff"; font { pixelSize: 22; bold: true } }
        MouseArea { id: closeArea; anchors.fill: parent; anchors.margins: -8; onClicked: root.closeRequested() }
    }
}
