pragma Singleton
import QtQuick

// The library's videos for every page: one plain JavaScript array, made once per change (backend.lessonsJson).
// A list property of a Python object can't be used in its place: QML reads the whole list again for every element
// it looks at, so one pass over 1000 videos froze the window for 13 seconds.
QtObject {
    readonly property var all: JSON.parse(backend.lessonsJson)
}
