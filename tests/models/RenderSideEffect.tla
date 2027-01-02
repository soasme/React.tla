-------------------------- MODULE RenderSideEffect --------------------------
(***************************************************************************)
(* Render-phase side effects with WithSideEffect:                           *)
(*  - A useDebounce-style component reads its ref (WithReads), compares it  *)
(*    with its prop/state, writes SetRef(Self, "last", ...), increments     *)
(*    world.deb, cancels any pending timer, and starts a new Timer.         *)
(*  - An aborted transition (where Gate suspends after Writer runs) keeps   *)
(*    Writer's render-phase ref write, world write, and started timer.      *)
(*  - Under StrictMode on mount, React 18 resets the component's own ref    *)
(*    between the two calls (deb = 2 on mount), while React 19 keeps it     *)
(*    (deb = 1 on mount); updates run the guarded write once on both.       *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
World == [deb |-> 0, fired |-> 0, seenLast |-> -1, ready |-> FALSE,
          aborted |-> FALSE, mountDeb |-> -1]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(<<Suspense("", <<>>,
                        <<Element("Writer", [v |-> state.v]),
                          Element("Gate", [v |-> state.v])>>)>>,
                  <<PassiveEffect("mount", <<>>)>>,
                  IF state.v = 0 /\ ~state.pending THEN {"go"} ELSE {})
      [] type = "Writer" ->
           LET out == Output(<<>>, <<LayoutEffect("lay", <<props.v>>)>>, {})
           IN IF state.last = props.v THEN out
              ELSE WithSideEffect(out,
                       CancelNamed(
                           Result([w EXCEPT !.deb = @ + 1],
                                  <<SetRef(Self, "last", props.v)>>,
                                  <<Timer("fire", props.v, 1)>>),
                           {"fire"}))
      [] type = "Gate" ->
           IF props.v = 1 /\ ~w.ready THEN SuspendOn("load", 0) ELSE Output(<<>>, <<>>, {})

Hooks(type, props) ==
    CASE type = "App" -> [v |-> 0, pending |-> FALSE]
      [] type = "Writer" -> WithReads([none |-> 0], [last |-> -1])
      [] OTHER -> [none |-> 0]

Act(type, action, ctx, w) ==
    CASE action = <<"event", "go">> ->
           Result([w EXCEPT !.aborted = TRUE],
                  StartTransition(ctx.self, "pending", <<Set(ctx.self, "v", 1)>>),
                  <<Task("load", 0)>>)
      [] action = <<"task", "load", 0>> ->
           Result([w EXCEPT !.ready = TRUE], <<Resolve("load", 0)>>, <<>>)
      [] action[1] = "task" /\ action[2] = "fire" ->
           Nothing([w EXCEPT !.fired = @ + 1])
      [] action = <<"setup", "lay">> ->
           Nothing([w EXCEPT !.seenLast = ReadRef(ctx, "last", -1)])
      [] action = <<"setup", "mount">> ->
           Nothing([w EXCEPT !.mountDeb = w.deb])
      [] OTHER -> Nothing(w)

MountStrictOk ==
    (StrictMode /\ world.mountDeb # -1) =>
        world.mountDeb = (IF ReactMajor = 19 THEN 1 ELSE 2)

LayoutSeesRenderRef ==
    (Quiescent /\ ~blocked.on) =>
        \A p \in Instances("Writer") :
            /\ world.seenLast = PropsOf(p).v
            /\ RefOf(p, "last", -1) = PropsOf(p).v

AbortedWriteKept ==
    (blocked.on /\ world.aborted) =>
        /\ world.deb = (IF StrictMode /\ ReactMajor = 18 THEN 3 ELSE 2)
        /\ \A p \in Instances("Writer") : RefOf(p, "last", -1) = 1

Short == Bounded(3, 4)
=============================================================================
