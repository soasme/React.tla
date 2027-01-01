-------------------------- MODULE SensorListeners --------------------------
(***************************************************************************)
(* A dnd-kit-style sensor that attaches "pointerup" immediately and        *)
(* "keydown" from a setTimeout, using ListenWith / UnlistenWith (#127):    *)
(*                                                                         *)
(*   start():                                                              *)
(*     window.addEventListener("pointerup", onUp(s));                      *)
(*     timer = setTimeout(attach(s));                                      *)
(*   onUp(s):                                                              *)
(*     detach(s);  // remove both; Fixed also clearTimeout(timer)          *)
(*   unmount:                                                              *)
(*     if (Fixed && active) detach(active);                                *)
(*                                                                         *)
(* Without the Fixed lines, ending a sensor or unmounting while the timer  *)
(* is pending leaves a "keydown" listener that fires on the ended sensor.  *)
(***************************************************************************)
EXTENDS React

CONSTANT Fixed

App == Element("App", NoProps)
World == [open |-> TRUE, active |-> 0, next |-> 1, ended |-> {},
          fires |-> 0, late |-> 0]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(IF state.open THEN <<Element("DragHost", NoProps)>> ELSE <<>>,
                  <<>>,
                  IF state.open THEN {"unmount"} ELSE {})
      [] OTHER ->
           Output(<<>>, <<PassiveEffect("teardown", <<>>)>>, {"start"})

Hooks(type, props) ==
    CASE type = "App" -> [open |-> TRUE]
      [] OTHER -> [none |-> FALSE]

Detach(ctx, w, s) ==
    LET base == Result([w EXCEPT !.ended = @ \cup {s},
                                 !.active = IF @ = s THEN 0 ELSE @],
                       <<UnlistenWith(ctx.self, "pointerup", s),
                         UnlistenWith(ctx.self, "keydown", s)>>,
                       <<>>)
    IN IF Fixed THEN Cancel(base, {Timer("attach", s, 1)}) ELSE base

Act(type, action, ctx, w) ==
    CASE type = "App" /\ action = <<"event", "unmount">> ->
           Result([w EXCEPT !.open = FALSE], <<Set(ctx.self, "open", FALSE)>>, <<>>)
      [] type = "DragHost" /\ action = <<"event", "start">> ->
           IF w.active # 0 \/ w.next > 2 THEN Nothing(w)
           ELSE LET s == w.next
                IN Result([w EXCEPT !.active = s, !.next = s + 1],
                          <<ListenWith(ctx.self, "pointerup", s)>>,
                          <<Timer("attach", s, 1)>>)
      [] type = "DragHost" /\ action[1] = "task" /\ action[2] = "attach" ->
           Result(w, <<ListenWith(ctx.self, "keydown", action[3])>>, <<>>)
      [] type = "DragHost" /\ action[1] = "event" /\ action[2] = "pointerup" ->
           Detach(ctx, w, action[3])
      [] type = "DragHost" /\ action[1] = "event" /\ action[2] = "keydown" ->
           LET s == action[3]
           IN Nothing([w EXCEPT !.fires = @ + 1,
                                !.late = @ + (IF ~w.open \/ s \in w.ended THEN 1 ELSE 0)])
      [] type = "DragHost" /\ action = <<"cleanup", "teardown">> ->
           IF Fixed /\ w.active > 0 THEN Detach(ctx, w, w.active)
           ELSE Nothing(w)
      [] OTHER -> Nothing(w)

Browser(w) ==
    IF w.fires < 2
    THEN {Discrete(Result(w, <<DispatchEvent("keydown")>>, <<>>)),
          Discrete(Result(w, <<DispatchEvent("pointerup")>>, <<>>))}
    ELSE {}

Done == Quiescent /\ ~world.open /\ tasks = <<>> /\ UNCHANGED vars
Run == Init /\ [][Next \/ Done]_vars

NoEndedKeyListener ==
    \A i \in DOMAIN Listeners("keydown") :
        Listeners("keydown")[i].arg \notin world.ended

NoListenerAfterUnmount ==
    (Quiescent /\ ~world.open) =>
        /\ Listeners("keydown") = <<>>
        /\ Listeners("pointerup") = <<>>

NoLateCallback == world.late = 0
=============================================================================
