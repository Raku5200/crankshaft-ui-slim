import QtQuick
import QtMultimedia
import "."

// Reversing camera with the parking sensors drawn on the picture. Each rear
// PDC zone is a see-through block standing on the ground at the measured
// distance: a solid line where the obstacle is, fading out towards the top,
// green / yellow / red as it gets closer. Perspective comes from a simple
// ground model (horizon and bumper line, lane width at the bumper) that
// matches a camera at the number plate looking down about 30 degrees.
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

    // Ground model, as fractions of the screen.
    property real horizonY: 0.31     // where the ground lines meet
    property real bumperY: 0.92      // ground just behind the bumper (0 cm)
    property real laneLeft: 0.15     // car width at the bumper line
    property real laneRight: 0.85
    property real blockHeight: 0.48  // block height at the bumper, fraction of screen height

    // Rear PDC sensors, car's left to right: position across the bumper (cm
    // from the centre, right positive) and aim (degrees outwards from straight
    // back, right positive). E39: the outer sensors sit at the corners aimed
    // 30 degrees out, so what they see is off to the side and nearer than it
    // would be straight behind.
    readonly property var rearKeys: ["rearLeft", "rearCenterLeft", "rearCenterRight", "rearRight"]
    property var sensorXCm: [-72, -24, 24, 72]
    property var sensorAngleDeg: [-30, 0, 0, 30]
    property real zoneWidthCm: 50
    property real carHalfWidthCm: 90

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
            const vy = H * root.horizonY, yb = H * root.bumperY, vx = W / 2
            // Ground point (x cm to the car's right, z cm behind the bumper)
            // to screen. Perspective: depth by yOf, sideways along lines that
            // meet at the horizon; the car's width spans the lane at the bumper.
            const k = 55
            const groundTop = vy + (yb - vy) * 0.17
            const yOf = z => groundTop + (yb - groundTop) * k / (k + Math.max(0, z))
            const perCm = W * (root.laneRight - root.laneLeft) / (2 * root.carHalfWidthCm)
            const flip = root.mirrored ? 1 : -1   // mirrored: car's left on screen left
            const project = (x, z) => {
                const y = yOf(z)
                const xb = vx + flip * x * perCm
                return { x: vx + (xb - vx) * (y - vy) / (yb - vy), y: y, s: (y - vy) / (yb - vy) }
            }
            for (let i = 0; i < 4; ++i) {
                const d = root.cm(root.rearKeys[i])
                if (!root.inRange(d)) continue
                // The obstacle lies along the sensor's axis; the zone is drawn
                // as a strip across that axis, zoneWidthCm wide.
                const a = root.sensorAngleDeg[i] * Math.PI / 180
                const cx = root.sensorXCm[i] + d * Math.sin(a)
                const cz = d * Math.cos(a)
                const hw = root.zoneWidthCm / 2
                const p1 = project(cx - hw * Math.cos(a), cz + hw * Math.sin(a))
                const p2 = project(cx + hw * Math.cos(a), cz - hw * Math.sin(a))
                const h1 = H * root.blockHeight * p1.s
                const h2 = H * root.blockHeight * p2.s
                const mid = project(cx, cz)
                const hm = H * root.blockHeight * mid.s
                const c = Qt.color(root.zoneColor(d))
                const g = ctx.createLinearGradient(0, mid.y, 0, mid.y - hm)
                g.addColorStop(0.0, Qt.rgba(c.r, c.g, c.b, 0.80))
                g.addColorStop(0.35, Qt.rgba(c.r, c.g, c.b, 0.38))
                g.addColorStop(1.0, Qt.rgba(c.r, c.g, c.b, 0.0))
                ctx.fillStyle = g
                ctx.beginPath()
                ctx.moveTo(p1.x, p1.y)
                ctx.lineTo(p2.x, p2.y)
                ctx.lineTo(p2.x, p2.y - h2)
                ctx.lineTo(p1.x, p1.y - h1)
                ctx.closePath()
                ctx.fill()
                // Solid line on the ground where the obstacle is.
                ctx.strokeStyle = c
                ctx.lineWidth = Math.max(3, 6 * mid.s)
                ctx.lineCap = "round"
                ctx.beginPath()
                ctx.moveTo(p1.x, p1.y)
                ctx.lineTo(p2.x, p2.y)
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
