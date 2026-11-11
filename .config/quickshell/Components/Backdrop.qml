import QtQuick
import qs

// The lock and login screens' base: one flat surface tone under the blurred wallpaper (M3 colour is tonal surfaces,
// not gradients), shown while the wallpaper loads or when there is none.
// Pure QtQuick, so the SDDM theme uses this same file.
Rectangle {
    color: Colors.surface
    Behavior on color { ColorFade {} }
}
