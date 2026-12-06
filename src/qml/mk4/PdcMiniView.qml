import QtQuick
import "."

// Small version of the parking sensor screen (ParkingScreen.qml) for the
// corner of the reversing camera: the car from above with the eight PDC
// sectors filling green -> yellow -> red from the outside in, turned so
// the front points up and the car's left is on the left.
Item {
    id: root

    /// _ibus.parking: frontLeft..rearRight (cm; 255 = nothing).
    property var parking: ({})
    property int rangeCm: 150

    function cm(key) {
        const v = parking ? parking[key] : undefined
        return v === undefined || v === null ? -1 : Number(v)
    }
    function inRange(v) { return v >= 0 && v < 255 }

    onParkingChanged: sensors.requestPaint()

    // Drawn front-left like ParkingScreen, then turned a quarter clockwise.
    Item {
        id: stage
        width: root.height
        height: root.width
        anchors.centerIn: parent
        rotation: 90

        readonly property real cx: width / 2
        readonly property real cy: height / 2
        readonly property real carLength: Math.min(width * 0.52, height * 2.2)
        readonly property real carWidth: carLength * 0.43
        readonly property real innerR: carLength / 2 + 6
        readonly property real outerR: Math.min(width / 2 - 3, innerR + (height / 2) * 0.95)
        readonly property real halfSpanDeg: Math.min(32, Math.asin(Math.min(1, (height / 2 - 3) / outerR)) * 180 / Math.PI)

        Canvas {
            id: sensors
            anchors.fill: parent
            antialiasing: true
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()

            function sector(ctx, a0, a1, r0, r1) {
                const cx = stage.cx, cy = stage.cy
                ctx.beginPath()
                ctx.arc(cx, cy, r1, a0, a1, false)
                ctx.arc(cx, cy, r0, a1, a0, true)
                ctx.closePath()
            }

            // Sectors top to bottom. With the front to the left the car's
            // right side is at the top, so the front reads FR..FL and the
            // rear RR..RL.
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                const r0 = stage.innerR, r1 = stage.outerR
                const span = stage.halfSpanDeg * Math.PI / 180
                const step = 2 * span / 4
                const ends = [
                    { centre: Math.PI, keys: ["frontRight", "frontCenterRight", "frontCenterLeft", "frontLeft"], flip: true },
                    { centre: 0, keys: ["rearRight", "rearCenterRight", "rearCenterLeft", "rearLeft"], flip: false }
                ]
                const gradient = ctx.createRadialGradient(stage.cx, stage.cy, r0, stage.cx, stage.cy, r1)
                gradient.addColorStop(0.0, "#e3241b")
                gradient.addColorStop(0.18, "#ef5a17")
                gradient.addColorStop(0.36, "#f6e600")
                gradient.addColorStop(0.58, "#f6e600")
                gradient.addColorStop(0.78, "#11c81a")
                gradient.addColorStop(1.0, "#11c81a")

                for (const end of ends) {
                    for (let i = 0; i < 4; ++i) {
                        // Canvas angles grow clockwise. Sector i counts from
                        // the top: on the left end the top is at PI + span.
                        const a0 = end.flip ? end.centre + span - (i + 1) * step : end.centre - span + i * step
                        const a1 = a0 + step
                        const key = end.keys[i]
                        const v = root.cm(key)

                        ctx.fillStyle = "#1f2126"
                        sector(ctx, a0, a1, r0, r1)
                        ctx.fill()

                        if (root.inRange(v) && v <= root.rangeCm) {
                            const r = r0 + (r1 - r0) * Math.max(0, v) / root.rangeCm
                            ctx.fillStyle = gradient
                            sector(ctx, a0, a1, r, r1)
                            ctx.fill()
                        }

                        ctx.lineWidth = 1.5
                        ctx.strokeStyle = "#000000"
                        sector(ctx, a0, a1, r0, r1)
                        ctx.stroke()
                    }
                }
            }
        }

        // Car seen from above, front to the left (drawn, not an image).
        Canvas {
            id: car
            width: stage.carLength
            height: stage.carWidth
            anchors.centerIn: parent
            antialiasing: true
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                const w = width, h = height
                ctx.lineWidth = 1.2
                ctx.strokeStyle = "#cfd4de"
                ctx.lineJoin = "round"

                // body
                ctx.beginPath()
                ctx.moveTo(w * 0.06, h * 0.16)
                ctx.quadraticCurveTo(w * 0.07, h * 0.04, w * 0.20, h * 0.03)
                ctx.lineTo(w * 0.86, h * 0.04)
                ctx.quadraticCurveTo(w * 0.985, h * 0.06, w * 0.99, h * 0.22)
                ctx.lineTo(w * 0.99, h * 0.78)
                ctx.quadraticCurveTo(w * 0.985, h * 0.94, w * 0.86, h * 0.96)
                ctx.lineTo(w * 0.20, h * 0.97)
                ctx.quadraticCurveTo(w * 0.07, h * 0.96, w * 0.06, h * 0.84)
                ctx.quadraticCurveTo(w * 0.0, h * 0.5, w * 0.06, h * 0.16)
                ctx.closePath()
                ctx.fillStyle = "#101318"
                ctx.fill()
                ctx.stroke()

                // windscreen, roof and rear window
                ctx.lineWidth = 1
                ctx.beginPath()
                ctx.moveTo(w * 0.33, h * 0.14)
                ctx.quadraticCurveTo(w * 0.27, h * 0.5, w * 0.33, h * 0.86)
                ctx.lineTo(w * 0.43, h * 0.80)
                ctx.quadraticCurveTo(w * 0.40, h * 0.5, w * 0.43, h * 0.20)
                ctx.closePath()
                ctx.stroke()

                ctx.beginPath()
                ctx.moveTo(w * 0.43, h * 0.20)
                ctx.lineTo(w * 0.71, h * 0.21)
                ctx.moveTo(w * 0.43, h * 0.80)
                ctx.lineTo(w * 0.71, h * 0.79)
                ctx.stroke()

                ctx.beginPath()
                ctx.moveTo(w * 0.71, h * 0.21)
                ctx.quadraticCurveTo(w * 0.75, h * 0.5, w * 0.71, h * 0.79)
                ctx.lineTo(w * 0.79, h * 0.84)
                ctx.quadraticCurveTo(w * 0.83, h * 0.5, w * 0.79, h * 0.16)
                ctx.closePath()
                ctx.stroke()

                // bonnet lines and mirrors
                ctx.beginPath()
                ctx.moveTo(w * 0.10, h * 0.28)
                ctx.quadraticCurveTo(w * 0.22, h * 0.24, w * 0.33, h * 0.26)
                ctx.moveTo(w * 0.10, h * 0.72)
                ctx.quadraticCurveTo(w * 0.22, h * 0.76, w * 0.33, h * 0.74)
                ctx.stroke()

                ctx.fillStyle = "#cfd4de"
                ctx.fillRect(w * 0.345, -h * 0.03, w * 0.03, h * 0.07)
                ctx.fillRect(w * 0.345, h * 0.96, w * 0.03, h * 0.07)
            }
        }
    }
}
