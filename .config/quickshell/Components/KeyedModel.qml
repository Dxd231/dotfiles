import QtQuick

// A ListModel that follows a JS array by key, so a Repeater over it keeps its delegates when the array is replaced.
// A Repeater over a plain array (or a count) destroys and rebuilds every delegate on any change, which freezes a
// screen full of cards for 50-200 ms; this one only inserts, removes and moves the rows whose keys changed.
// Delegates read their data with `<model>.byKey[key]` (by key, never by index, so a lookup can't hit a stale row).
// Items without a key, or with a key seen before in the array, are keyed by position.
ListModel {
    id: km

    property var values: []
    property string keyRole: "key"
    // key → the value from the latest `values`
    property var byKey: ({})

    onValuesChanged: sync()
    Component.onCompleted: sync()

    function _keys() {
        const seen = {};
        return (values || []).map((v, i) => {
            const k = v && v[keyRole] !== undefined && v[keyRole] !== null && v[keyRole] !== "" ? String(v[keyRole]) : "";
            if (k === "" || seen[k])
                return "#" + i;
            seen[k] = true;
            return k;
        });
    }

    function sync() {
        const want = _keys();
        // first, so a delegate inserted below finds its value
        const map = {};
        (values || []).forEach((v, i) => map[want[i]] = v);
        byKey = map;
        const wanted = {};
        for (const k of want)
            wanted[k] = true;
        for (let i = count - 1; i >= 0; i--)
            if (!wanted[get(i).key])
                remove(i);
        for (let i = 0; i < want.length; i++) {
            if (i < count && get(i).key === want[i])
                continue;
            let j = -1;
            for (let m = i + 1; m < count; m++)
                if (get(m).key === want[i]) {
                    j = m;
                    break;
                }
            if (j >= 0)
                move(j, i, 1);
            else
                insert(i, { key: want[i] });
        }
    }
}
