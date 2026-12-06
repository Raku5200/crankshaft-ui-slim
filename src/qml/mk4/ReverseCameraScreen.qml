import QtQuick
import QtMultimedia
import "."

// Reversing camera with the parking sensors drawn on the picture. Each rear
// PDC zone is a see-through panel with a bright outline (BMW style), standing
// at the measured distance across the car's width, green / orange / red as it
// gets closer; smaller and higher in the picture when further away.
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

    // BMW-style obstacle panels: four see-through panels with a bright
    // outline, side by side across the car's width, standing at the
    // obstacle. Further away they are smaller and higher in the picture
    // (perspective); the outer two lean outwards like the corner sensors.
    readonly property var rearKeys: ["rearLeft", "rearCenterLeft", "rearCenterRight", "rearRight"]
    property real nearY: 0.90       // panels' bottom edge at 0 cm, fraction of screen height
    property real farY: 0.47        // ... at rangeCm
    property real nearLane: 0.88    // car width at 0 cm, fraction of screen width
    property real farLane: 0.36     // ... at rangeCm
    property real panelAspect: 0.78 // panel height / inner panel width
    property real panelGap: 0.035   // gap between panels, fraction of the lane width
    // Outer sensors are aimed outwards (E39: about 20 degrees).
    property real outerAngleDeg: 20

    signal closeRequested()

    color: "#000000"

    function cm(key) {
        const v = parking ? parking[key] : undefined
        return v === undefined || v === null ? -1 : Number(v)
    }
    function inRange(v) { return v >= 0 && v < 255 && v <= rangeCm }
    function zoneColor(v) { return v < 40 ? "#E8322B" : (v < 90 ? "#F39A1E" : "#7CC243") }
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

    onParkingChanged: overlay.requestPaint()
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
            // Screen order left to right. Mirrored, screen left is the car's left.
            const keys = root.mirrored ? root.rearKeys : root.rearKeys.slice().reverse()
            const tanA = Math.tan(root.outerAngleDeg * Math.PI / 180)
            // Furthest first, so nearer panels are drawn in front.
            const order = [0, 1, 2, 3].sort((p, q) => root.cm(keys[q]) - root.cm(keys[p]))
            for (const i of order) {
                const d = root.cm(keys[i])
                if (!root.inRange(d)) continue
                // Perspective: 1 at the bumper, 0 at rangeCm (1/distance-like curve).
                const t = Math.max(0, Math.min(1, d / root.rangeCm))
                const p = (1 - t) / (1 + 1.6 * t)
                const bottom = H * (root.farY + (root.nearY - root.farY) * p)
                const lane = W * (root.farLane + (root.nearLane - root.farLane) * p)
                const gap = lane * root.panelGap
                const panelW = (lane - 3 * gap) / 4
                const x0 = W / 2 - lane / 2 + i * (panelW + gap)
                const x1 = x0 + panelW
                const h = panelW * root.panelAspect
                // Outer panels: top edge leans outwards.
                const lean = i === 0 ? -h * tanA : (i === 3 ? h * tanA : 0)
                const tl = { x: x0 + (i === 0 ? lean : 0), y: bottom - h }
                const tr = { x: x1 + (i === 3 ? lean : 0), y: bottom - h }
                const c = Qt.color(root.zoneColor(d))
                ctx.beginPath()
                ctx.moveTo(x0, bottom)
                ctx.lineTo(x1, bottom)
                ctx.lineTo(tr.x, tr.y)
                ctx.lineTo(tl.x, tl.y)
                ctx.closePath()
                ctx.fillStyle = Qt.rgba(c.r, c.g, c.b, 0.55)
                ctx.fill()
                ctx.lineWidth = 1.5 + 1.5 * p
                ctx.lineJoin = "round"
                ctx.strokeStyle = Qt.rgba(Math.min(1, c.r * 1.1 + 0.08), Math.min(1, c.g * 1.1 + 0.08), Math.min(1, c.b * 1.1 + 0.08), 0.95)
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

    // Car from above, front up, with all eight sectors (same look as the
    // full parking sensor screen).
    Rectangle {
        anchors { right: parent.right; top: parent.top; margins: 16 }
        width: 156; height: 226; radius: 10
        color: Qt.rgba(0.055, 0.063, 0.075, 0.85)
        PdcMiniView {
            anchors { fill: parent; margins: 6 }
            parking: root.parking
            rangeCm: root.rangeCm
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
