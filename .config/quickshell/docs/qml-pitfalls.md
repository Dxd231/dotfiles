# QML pitfalls

Moved from CLAUDE.md (2026-11-21). Traps that have bitten this shell; read before writing QML.

- Pointer handlers don't block items below: overlay cards need a `MouseArea { anchors.fill: parent }` swallower; `TapHandler` needs `gesturePolicy: TapHandler.WithinBounds`.
- No `on<Name>` property next to `<name>` (reads back black); use `textOn*`. FINAL props (`left`, `right`, `top`, `bottom`) can't be shadowed.
- Never resize a visible layer-shell window per frame: fixed window + mask. Layer-shell popups get keys only after a click (`OnDemand`). Floating cards clamp x/y to their window.
- A focus scale grows from the centre: inside a clip, inset ≥ 5 % on clipped sides.
- A pill with a springing width: pin content left, `clip: true` (`docs/m3e/layout.md`, "Sizing a pill around its content").
- Track PipeWire nodes by type, not bound-only properties.
- `SpringAnimation` caps ~62 fps; use `SpringValue` for new motion.
- A Repeater delegate's `parent` is null while it is built and torn down: `anchors.bottom: parent.bottom` there throws on every row. Position by `y` against a named item instead.
- Unqualified names reach only the delegate/component root and the current object: a property on an unnamed in-between item is a ReferenceError for its children. Put it on an item with an id and qualify it.
- An id inside another component is not a property of it: `notifications.history` is undefined; expose it (`property alias historyModel: history`) and use that.
- A deferred `Qt.callLater(() => ...)` can fire after its item is destroyed ("... is not a function"); a `Timer { interval: 0 }` child dies with the item.
- `import qs` exposes only the root singletons: a plain component file at the shell root is "not a type", even after a restart (it took the whole shell down). Put components in `Components/`; a service can't import `qs.Components` (Components import qs.Services), so write the logic out in the service.
- A Process restarted with `running = false; running = true` (or `exec()`) still delivers the stopped run's partial output and exit, after the new request's details are already set on it. Use `Components/Job.qml` (`run()`, drop handlers while `stale`), or queue requests when every one must run (Desktop.tile).
- A Row (or Column) adds its whole `spacing` the frame a child gets a width and drops it the frame the width is gone: pills that spring in from 0 make their neighbours jump. Use `Components/GapRow.qml`.
- An infinite animation stopped by `running: cond` freezes its property where it was (a spinner at 137°, EQ bars at random heights). Settle it on stop (CalendarSettings `spinOut`, TopBarMedia `eqRest`), and stop the settle when the loop restarts.
- A ListView/GridView `currentIndex` bound to an expression that reads the view's own `count` loops when the count moves while the view takes the index, and the view keeps the stale index. Set it by hand on `countChanged` and the source's change (files FileGrid/FileList `_syncIndex`).
- Two layers that take turns for a cross-fade: don't give the layer that is still fading out a new source (it blanks mid-fade, a dark flash through the incoming one). Wait until it is invisible (TvBackdrop `_waiting`, TvGameArt XImage); and keep the outgoing picture up until the incoming one is Ready (TvAmbient).
- `on<Prop>Changed` handlers fire while the object is being built, for properties the user file sets, before bindings from outside have values (ShapeBadge `calmRest: false` ran `_go` with an empty shapeRest). Gate state writes on a `_built` flag set in Component.onCompleted.
- A worker stopped on idle (`running = false`) still emits its exit after a request asked meanwhile has queued: its exit handler must not wipe that request's callback (tv LineWorker `_stopping`).
- A parent's pointer handlers only see a press after its children took it: a `DragHandler` on a card whose child `MouseArea` swallows clicks never starts (every ExpressiveToast swipe was dead until 2026-11-30). Put the handler on its own item declared above the swallowing `MouseArea` but *below* the buttons: on Qt 6.12.1 an item whose `DragHandler` sees a press keeps it, so an overlay above the buttons killed every toast button (2026-12-04). That item also blocks the `MouseArea` under it, so give it a `TapHandler` for the card's own tap.
