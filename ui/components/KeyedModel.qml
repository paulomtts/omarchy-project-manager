import QtQml
import QtQml.Models

// A Repeater model that follows a list of ids by insert, move and remove only.
// A Repeater over a plain array destroys and remakes every item whenever the
// array is replaced, which is what each reload does; over `list` an id that
// stays keeps its item. The delegate takes the role as `required property
// string key` and looks its entry up by it.
QtObject {
  id: keyed

  property var keys: []   // unique strings, in display order
  readonly property ListModel list: ListModel {}

  onKeysChanged: keyed.sync()

  function indexFrom(key, start) {
    for (var i = start; i < keyed.list.count; i++) if (keyed.list.get(i).key === key) return i
    return -1
  }

  function sync() {
    var keys = keyed.keys || []
    var wanted = Object.create(null)
    var i
    for (i = 0; i < keys.length; i++) wanted[keys[i]] = true
    for (i = keyed.list.count - 1; i >= 0; i--) if (!wanted[keyed.list.get(i).key]) keyed.list.remove(i)
    for (i = 0; i < keys.length; i++) {
      var at = keyed.indexFrom(keys[i], i)
      if (at < 0) keyed.list.insert(i, { key: keys[i] })
      else if (at > i) keyed.list.move(at, i, 1)
    }
  }
}
