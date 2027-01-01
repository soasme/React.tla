----------------------------- MODULE Listeners ------------------------------
(***************************************************************************)
(* ListenWith and UnlistenWith attach and remove multiple listeners for    *)
(* the same event on one instance (#127). An attached listener may fire    *)
(* any number of times with the closure ctx that added it, including from  *)
(* a Timer, and Listeners(name) / ListenersOf(p) inspect what is attached. *)
(***************************************************************************)
EXTENDS React

CONSTANT Leak

App == Element("App", NoProps)
World == [open |-> TRUE, detached1 |-> FALSE, keyHits |-> <<0, 0>>,
          resizeHits |-> 0, fires |-> 0,
          badCtx |-> FALSE, afterDetach1 |-> FALSE, late |-> FALSE]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(IF state.open THEN <<Element("Sensor", [tag |-> "v1"])>> ELSE <<>>,
                  <<>>,
                  IF state.open THEN {"close"} ELSE {})
      [] OTHER ->
           Output(<<>>, <<PassiveEffect("sub", <<>>)>>,
                  IF state.attached /\ ~state.detached1 THEN {"detach1"} ELSE {})

Hooks(type, props) ==
    CASE type = "App" -> [open |-> TRUE]
      [] OTHER -> [attached |-> FALSE, detached1 |-> FALSE]

Act(type, action, ctx, w) ==
    CASE type = "App" /\ action = <<"event", "close">> ->
           Result([w EXCEPT !.open = FALSE], <<Set(ctx.self, "open", FALSE)>>, <<>>)
      [] type = "Sensor" /\ action = <<"setup", "sub">> ->
           Result(w, <<Set(ctx.self, "attached", TRUE),
                       ListenWith(ctx.self, "keydown", 1),
                       ListenWith(ctx.self, "keydown", 2)>>,
                  <<Timer("attachResize", 1, 1)>>)
      [] type = "Sensor" /\ action = <<"task", "attachResize", 1>> ->
           Result(w, <<ListenWith(ctx.self, "resize", 1)>>, <<>>)
      [] type = "Sensor" /\ action = <<"event", "detach1">> ->
           Result([w EXCEPT !.detached1 = TRUE],
                  <<Set(ctx.self, "detached1", TRUE),
                    UnlistenWith(ctx.self, "keydown", 1)>>, <<>>)
      [] type = "Sensor" /\ action = <<"cleanup", "sub">> ->
           Cancel(Result(w,
                         <<UnlistenWith(ctx.self, "keydown", 1),
                           UnlistenWith(ctx.self, "resize", 1)>>
                         \o (IF Leak THEN <<>> ELSE <<UnlistenWith(ctx.self, "keydown", 2)>>),
                         <<>>),
                  {Timer("attachResize", 1, 1)})
      [] action[1] = "event" /\ action[2] = "keydown" ->
           LET id == action[3]
           IN Nothing([w EXCEPT !.keyHits[id] = @ + 1,
                                !.fires = @ + 1,
                                !.badCtx = @ \/ ctx.props.tag # "v1",
                                !.afterDetach1 = @ \/ (id = 1 /\ w.detached1),
                                !.late = @ \/ ~w.open])
      [] action = <<"event", "resize", 1>> ->
           Nothing([w EXCEPT !.resizeHits = @ + 1,
                             !.fires = @ + 1,
                             !.late = @ \/ ~w.open])
      [] OTHER -> Nothing(w)

Browser(w) ==
    IF w.fires < 2
    THEN {Discrete(Result(w, <<DispatchEvent("keydown")>>, <<>>)),
          Result(w, <<DispatchEvent("resize")>>, <<>>)}
    ELSE {}

Done == Quiescent /\ ~world.open /\ tasks = <<>> /\ UNCHANGED vars
Run == Init /\ [][Next \/ Done]_vars

ClosurePreserved == ~world.badCtx
OnlyRemovedStops == ~world.afterDetach1
NoLeakAfterUnmount ==
    (Quiescent /\ ~world.open) =>
        /\ Listeners("keydown") = <<>>
        /\ Listeners("resize") = <<>>
        /\ ~world.late
ListenersMatch ==
    \A p \in Instances("Sensor") :
        Len(ListenersOf(p)) = Len(Listeners("keydown")) + Len(Listeners("resize"))

\* Expected safety failures:
\* - ListenersRepeat.cfg: a single attached listener fires more than once.
\* - ListenersLeak.cfg (Leak = TRUE): an unremoved listener stays attached and fires.
NeverTwice == world.keyHits[2] < 2
=============================================================================
