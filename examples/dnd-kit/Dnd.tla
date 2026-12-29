---- MODULE Dnd ----
(***************************************************************************)
(* @dnd-kit/core 6.3.1, commit e9215e82 (tag @dnd-kit/core@6.3.1), and      *)
(* @dnd-kit/sortable 10.0.0 where it calls into core. The part modelled:    *)
(*                                                                         *)
(*   <DndContext onDragEnd onDragCancel cancelDrop sensors={[Pointer,      *)
(*      Keyboard]}>       src/components/DndContext/DndContext.tsx         *)
(*                                                                         *)
(* the sensor instances it creates (instantiateSensor, onStart, and the     *)
(* handler of createHandler(DragEnd | DragCancel), with its optional await  *)
(* of cancelDrop), AbstractPointerSensor (the delay constraint, the        *)
(* listeners and their detach, the 50 ms removal of the document            *)
(* listeners, handleKeydown), KeyboardSensor (the setTimeout that adds the  *)
(* keydown listener, handleEnd and handleCancel), and the `queue` of        *)
(* useDroppableMeasuring (measureDroppableContainers, the effect that       *)
(* empties the queue, `measuringScheduled`). The unmount of DndContext.    *)
(*                                                                         *)
(* The component: state `active` (the reducer's draggable.active, with     *)
(* `dragging` equal to it) and `queue` (-1 for null, else the length of the *)
(* array). Refs: activeRef (here world.aref, the one a sensor handler reads *)
(* when it runs) and sensorContext.current.active (the ref ctxActive, set   *)
(* by the layout effect, so it follows a commit, as in the source).        *)
(*                                                                         *)
(* The world is the browser. Each DOM event a sensor listens to (pointerup, *)
(* keydown Escape or Enter, window resize) is a task of the DndContext     *)
(* that created the sensor: it ends at any time, and finds the listener     *)
(* attached or not. So are the timers (delay, the keyboard sensor's        *)
(* setTimeout, the 50 ms detach, the await of cancelDrop).                 *)
(*                                                                         *)
(* Left out: coordinates, distance constraint and tolerance, onMove,       *)
(* onDragOver and collisions, rect measurement, `frequency` timers,         *)
(* auto-scroll, the draggable and droppable registries (a draggable that   *)
(* unmounts while pending), touch and mouse sensors, the drag overlay,     *)
(* accessibility announcements, RestoreFocus. The SortableContext's items   *)
(* change is the event "items", which calls measureDroppableContainers(items)*)
(* as its layout effect does while dragging.                               *)
(*                                                                         *)
(* Fixed = TRUE applies the fix of each bug, in the lines marked FIX.      *)
(***************************************************************************)
EXTENDS React, Naturals, Sequences

CONSTANTS Fixed,        \* TRUE: apply the FIX lines
          Delay,        \* the pointer sensor has activationConstraint {delay}
          Cancelable,   \* the DndContext has a cancelDrop that returns a promise
          MaxSensors,   \* sensor instances (drags, started or not) in a run
          MaxToggles    \* unmounts of the DndContext

App == Element("App", NoProps)

\* open: the DndContext is mounted. sensors: the sensor instances in order, the
\*   sid being the index. aref: activeRef.current (0 is null; else a sid).
\* Per sensor: kind, live (its element and window listeners are attached),
\*   key (the document keydown listener is attached), activated, ended
\*   (handleEnd or handleCancel has run), fired (onDragEnd and onDragCancel
\*   calls that came from it).
\* Counters: ends and cancels (calls of the props), late (those after the
\*   unmount), zombie (handleEnd or handleCancel run on an ended sensor).
World == [open |-> TRUE, toggles |-> 0, aref |-> 0, sensors |-> <<>>, items |-> 0,
          ends |-> 0, cancels |-> 0, late |-> 0, zombie |-> 0]

View(type, props, state, w) ==
    IF type = "App"
    THEN Output(<<IF state.open THEN Element("Dnd", NoProps) ELSE Hole>>, <<>>,
                IF w.toggles < MaxToggles THEN {"toggle"} ELSE {})
    ELSE Output(<<>>,
                <<\* useIsomorphicLayoutEffect(() => { sensorContext.current = {active, ..} }, [active, ..])
                  LayoutEffect("ctx", <<state.active>>),
                  \* useDroppableMeasuring: the effect with [dragging, disabled]
                  PassiveEffect("measure", <<state.active>>),
                  \* the effect with [JSON.stringify(queue)]
                  \* FIX: with no deps, so that every render with a queue empties it
                  IF Fixed THEN EveryRender(PassiveEffect("queue", <<>>))
                  ELSE PassiveEffect("queue", <<state.queue>>),
                  \* FIX: a teardown of the sensor instance when DndContext unmounts
                  PassiveEffect("teardown", <<>>)>>,
                \* the listeners of the draggable (onPointerDown, onKeyDown) and the
                \* sortable's items; handlers check the world, as bindActivatorToSensorInstantiator does.
                {"pointerdown", "keydown"} \union
                (IF state.active /\ w.items < 1 THEN {"items"} ELSE {}))

Hooks(type, props) ==
    IF type = "App" THEN [open |-> TRUE] ELSE [active |-> FALSE, queue |-> -1]

\* setQueue(value => value === null ? ids : value.concat(ids.filter(not in value)))
\* where ids is a list of `arg` new ids.
Updaters(fn, value, arg) ==
    IF fn = "measure" THEN (IF value = -1 THEN arg ELSE value + arg)
    ELSE IF fn = "clear" THEN -1 ELSE value

----------------------------------------------------------------------------
Sensor(w, s) == w.sensors[s]

\* new Sensor(..): activeRef.current = id; the constructor attaches its listeners.
NewSensor(w, kind) ==
    [w EXCEPT !.aref = Len(w.sensors) + 1,
              !.sensors = Append(@, [kind |-> kind, live |-> TRUE,
                                     key |-> (kind = "pointer"),
                                     activated |-> FALSE, ended |-> FALSE, fired |-> 0, aborts |-> 0])]

\* onStart(initialCoordinates): reads activeRef.current, not the sensor's id.
OnStart(ctx, w, s) ==
    IF w.aref = 0 THEN Nothing([w EXCEPT !.sensors[s].activated = TRUE])
    ELSE Result([w EXCEPT !.sensors[s].activated = TRUE],
                <<Set(ctx.self, "active", TRUE)>>, <<>>)

\* The tasks of the browser's events for a sensor.
Events(s, kind) ==
    IF kind = "pointer"
    THEN <<Task("up", s), Task("esc", s), Task("resize", s)>> \o
         (IF Delay THEN <<Task("delay", s)>> ELSE <<>>)
    ELSE <<Task("kbAttach", s), Task("enter", s), Task("esc", s), Task("resize", s)>>

\* The handler returned by createHandler(type): runs on the sensor's onEnd or
\* onCancel. `event` is built from sensorContext.current.active.
Finish(ctx, w, s, type, event) ==
    LET w1 == [w EXCEPT !.aref = 0]     \* activeRef.current = null
        \* FIX: no callback once the DndContext is unmounted (a mounted ref).
        w2 == IF event /\ (w.open \/ ~Fixed)
              THEN [w1 EXCEPT !.sensors[s].fired = @ + 1,
                              !.ends = @ + (IF type = "end" THEN 1 ELSE 0),
                              !.cancels = @ + (IF type = "cancel" THEN 1 ELSE 0),
                              !.late = @ + (IF w.open THEN 0 ELSE 1)]
              ELSE w1
    IN Result(w2, <<Set(ctx.self, "active", FALSE)>>, <<>>)

Handler(ctx, w, s, type) ==
    LET event == ReadRef(ctx, "ctxActive", FALSE)
    IN IF type = "end" /\ event /\ Cancelable
       THEN Result(w, <<>>, <<Task("cancelDrop", s)>>)   \* await cancelDrop(event)
       ELSE Finish(ctx, w, s, type, event)

\* handleEnd / handleCancel: this.detach(); onAbort; onEnd() / onCancel().
Terminate(ctx, w, s, type) ==
    LET kind == Sensor(w, s).kind
        zombie == Sensor(w, s).ended
        \* detach(): removeAll of the element and window listeners; a pointer
        \* sensor keeps the document listeners 50 ms and clears its delay timer.
        \* if (!this.activated) onAbort(this.props.active)  (onDragAbort)
        w1 == [w EXCEPT !.sensors[s].live = FALSE, !.sensors[s].ended = TRUE,
                        !.sensors[s].aborts = @ + (IF Sensor(w, s).activated THEN 0 ELSE 1),
                        !.sensors[s].key = (kind = "pointer" /\ @),
                        !.zombie = @ + (IF zombie THEN 1 ELSE 0)]
        r == Handler(ctx, w1, s, type)
        withTimer == IF kind = "pointer"
                     THEN Result(r.world, r.updates, r.tasks \o <<Task("docDetach", s)>>)
                     ELSE r
    IN IF Fixed /\ zombie THEN Nothing(w)     \* FIX: a sensor that has ended ignores events
       ELSE IF kind = "pointer" THEN Cancel(withTimer, {Task("delay", s)}) ELSE r

Act(type, action, ctx, w) ==
    LET self == ctx.self
    IN CASE action = <<"event", "toggle">> ->
              Result([w EXCEPT !.toggles = @ + 1, !.open = ~ctx.state.open],
                     <<Set(self, "open", ~ctx.state.open)>>, <<>>)

         \* Effects of the DndContext.
         [] action = <<"setup", "ctx">> ->
              Result(w, <<SetRef(self, "ctxActive", ctx.state.active)>>, <<>>)
         [] action = <<"cleanup", "ctx">> -> Nothing(w)
         [] action = <<"setup", "measure">> ->
              IF ctx.state.active
              THEN Result(w, <<Update(self, "queue", "measure", 0)>>, <<>>)  \* measureDroppableContainers()
              ELSE Nothing(w)
         [] action = <<"cleanup", "measure">> -> Nothing(w)
         [] action = <<"setup", "queue">> ->
              \* if (queue && queue.length > 0) setQueue(null)
              IF ctx.state.queue >= (IF Fixed THEN 0 ELSE 1)   \* FIX: queue != null
              THEN Result(w, <<Update(self, "queue", "clear", 0)>>, <<>>)   \* setQueue(null)
              ELSE Nothing(w)
         [] action = <<"cleanup", "queue">> -> Nothing(w)
         [] action = <<"setup", "teardown">> -> Nothing(w)
         [] action = <<"cleanup", "teardown">> ->
              \* FIX: the unmount detaches the sensor instance that is still active.
              \* (Not for StrictMode's own cleanup at mount, when no sensor can exist yet: the
              \* model lets a handler run before the mount's effects, React does not.)
              IF Fixed /\ ~w.open /\ w.aref # 0
              THEN Nothing([w EXCEPT !.sensors[w.aref].live = FALSE,
                                     !.sensors[w.aref].key = FALSE,
                                     !.sensors[w.aref].ended = TRUE, !.aref = 0])
              ELSE Nothing(w)

         \* The draggable's onPointerDown: the activator returned true.
         [] action = <<"event", "pointerdown">> ->
              IF w.aref # 0 \/ Len(w.sensors) >= MaxSensors THEN Nothing(w)
              ELSE LET w1 == NewSensor(w, "pointer")
                       s == Len(w1.sensors)
                       r == IF Delay THEN Nothing(w1) ELSE OnStart(ctx, w1, s)   \* attach(): handleStart() when no constraint
                   IN Result(r.world, r.updates, Events(s, "pointer"))
         \* The draggable's onKeyDown with Space or Enter on the activator.
         [] action = <<"event", "keydown">> ->
              IF w.aref # 0 \/ Len(w.sensors) >= MaxSensors THEN Nothing(w)
              ELSE LET w1 == NewSensor(w, "keyboard")
                       s == Len(w1.sensors)
                       r == OnStart(ctx, w1, s)                               \* attach(): this.handleStart()
                   IN Result(r.world, r.updates, Events(s, "keyboard"))
         \* SortableContext: measureDroppableContainers(items), two ids changed.
         [] action = <<"event", "items">> ->
              Result([w EXCEPT !.items = @ + 1], <<Update(self, "queue", "measure", 2)>>, <<>>)

         \* Browser events and timers.
         [] action[1] = "task" ->
              LET name == action[2]
                  arg == action[3]
                  s == arg
                  sn == Sensor(w, s)
              IN CASE name = "up" -> IF sn.live THEN Terminate(ctx, w, s, "end") ELSE Nothing(w)
                   [] name = "resize" -> IF sn.live THEN Terminate(ctx, w, s, "cancel") ELSE Nothing(w)
                   \* document keydown: the pointer sensor's handleKeydown (Escape), the keyboard sensor's handleKeyDown
                   [] name = "esc" -> IF sn.key THEN Terminate(ctx, w, s, "cancel") ELSE Nothing(w)
                   [] name = "enter" -> IF sn.key THEN Terminate(ctx, w, s, "end") ELSE Nothing(w)
                   \* setTimeout(this.handleStart, delay)
                   [] name = "delay" -> IF sn.live /\ ~sn.activated THEN OnStart(ctx, w, s) ELSE Nothing(w)
                   \* setTimeout(() => this.listeners.add(Keydown, ...))
                   [] name = "kbAttach" ->
                        IF Fixed /\ ~sn.live THEN Nothing(w)     \* FIX: not after detach
                        ELSE Nothing([w EXCEPT !.sensors[s].key = TRUE])
                   \* setTimeout(this.documentListeners.removeAll, 50)
                   [] name = "docDetach" -> Nothing([w EXCEPT !.sensors[s].key = FALSE])
                   \* the rest of the handler, after await cancelDrop(event)
                   [] name = "cancelDrop" -> Finish(ctx, w, s, "end", TRUE)   \* the type and the event as they were before the await
                   [] OTHER -> Nothing(w)
         [] OTHER -> Nothing(w)

----------------------------------------------------------------------------
\* What must hold.

\* A: no onDragEnd or onDragCancel call after the DndContext has unmounted.
NoCallbackAfterUnmount == world.late = 0

\* B: once unmounted, no sensor of it is still running. (A pointer sensor that
\* has ended keeps its document listeners 50 ms by design, so only a sensor
\* that has not ended counts.)
NoListenerAfterUnmount ==
    (Quiescent /\ ~world.open) => \A s \in DOMAIN world.sensors : world.sensors[s].ended

\* C: a sensor that has ended or cancelled never runs its end or cancel again.
EndedSensorIsDeaf == world.zombie = 0

\* C2: a keyboard sensor that has ended keeps no keydown listener.
KeyboardListenerReleased ==
    \A s \in DOMAIN world.sensors :
        (world.sensors[s].kind = "keyboard" /\ world.sensors[s].ended) => ~world.sensors[s].key

\* C3: onDragAbort is called once for a drag that never activated.
AbortOnce == \A s \in DOMAIN world.sensors : world.sensors[s].aborts <= 1

\* D: one drag, one outcome: onDragEnd or onDragCancel, not both.
OneOutcomePerDrag == \A s \in DOMAIN world.sensors : world.sensors[s].fired <= 1

\* E: when no drag is going on, nothing is scheduled to measure
\* (`measuringScheduled`, which is queue != null).
NoMeasuringAtRest ==
    Quiescent => \A p \in Instances("Dnd") : ~StateOf(p).active => StateOf(p).queue = -1

Small == Bounded(2, 9)

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     tasks |-> [n \in DOMAIN tasks |-> <<tasks[n].name, tasks[n].arg>>],
     world |-> world]
====
