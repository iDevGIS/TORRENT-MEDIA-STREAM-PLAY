import QtQuick

// A list model for data the backend sends again every second. A view over a plain JS array rebuilds every
// delegate on each update: thumbnails reload and blink, open menus close, a list jumps back to the top and a
// click can land on a row that is gone. This model only holds one key per row and changes only when the keys
// do; delegates read their data from the array by index:
//     model: kept            (kept.sync(array, "id") whenever the array changes)
//     required property int index
//     readonly property var modelData: theArray[index] || ({})
ListModel {
    function sync(arr, key) {
        const keys = (arr || []).map((x) => String(x[key]))
        let same = keys.length === count
        for (let i = 0; same && i < keys.length; i++) same = get(i).k === keys[i]
        if (same) return
        clear()
        for (const k of keys) append({ k: k })
    }
}
