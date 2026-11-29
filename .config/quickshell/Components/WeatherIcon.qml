import QtQuick

// Authentic Android / Google Weather v4 multi-tone SVG icon from assets/weather/.
// Pass `name` (e.g. "clear_night", "partly_cloudy", "sunny") and `size` in logical pixels.
Image {
    id: root

    property string name: "cloudy"
    property real size: 48

    width: size
    height: size

    source: Qt.resolvedUrl("../assets/weather/" + (name !== "" ? name : "cloudy") + ".svg")
    sourceSize: Qt.size(Math.max(24, Math.round(size * 2)), Math.max(24, Math.round(size * 2)))
    fillMode: Image.PreserveAspectFit
    smooth: true
    mipmap: true
    asynchronous: false
}
