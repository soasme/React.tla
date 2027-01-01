-------------------------- MODULE FormikCallback ---------------------------
(***************************************************************************)
(* Modeled on formik 2.4.9 (#101): useFormik keeps its state in            *)
(* stateRef.current (world.st), reads it during render with UseWorld, and  *)
(* stores its handlers in a ref in a layout effect (useEventCallback).     *)
(*                                                                         *)
(* "fill" makes two setFieldValue calls (a = 1, then b = 1) in one handler.*)
(* - Fixed = FALSE: the second call reads the committed render snapshot    *)
(*   from ref "latest" (where a is still 0) and validates [a |-> 0, b |-> 1]*)
(*   so ValidatedMatchesWritten fails.                                     *)
(* - Fixed = TRUE: it reads live stateRef.current ([a |-> 1, b |-> 1]).    *)
(***************************************************************************)
EXTENDS React

CONSTANT Fixed

InitVals == [a |-> 0, b |-> 0]

App == Element("Form", NoProps)

World == [st |-> InitVals, errors |-> [a |-> FALSE, b |-> FALSE], filled |-> FALSE]

View(type, props, state, w) ==
    Output(<<>>, <<EveryRender(LayoutEffect("sync", <<>>))>>, {"fill"})

Hooks(type, props) ==
    WithHooks([iter |-> 0], <<UseWorld("seen")>>)

Updaters(fn, w, props) == w.st

Act(type, action, ctx, w) ==
    CASE action = <<"setup", "sync">> ->
           Result(w, <<SetRef(ctx.self, "latest", ctx.state.seen)>>, <<>>)
      [] action = <<"event", "fill">> ->
           IF w.filled THEN Nothing(w)
           ELSE LET w1 == [w EXCEPT !.st = [a |-> 1, b |-> 1], !.filled = TRUE]
                    vals == IF Fixed THEN w1.st
                            ELSE [ReadRef(ctx, "latest", InitVals) EXCEPT !.b = 1]
                IN Result(w1, <<Set(ctx.self, "iter", ctx.state.iter + 1)>>,
                          <<Task("validate", vals)>>)
      [] action[1] = "task" /\ action[2] = "validate" ->
           LET vals == action[3]
           IN Nothing([w EXCEPT !.errors = [a |-> vals.a = 0, b |-> vals.b = 0]])
      [] OTHER -> Nothing(w)

LatestTracksCommit ==
    \A p \in Instances("Form") : RefOf(p, "latest", InitVals) = StateOf(p).seen

ValidatedMatchesWritten ==
    (Quiescent /\ tasks = <<>> /\ world.filled) =>
        (world.errors = [a |-> FALSE, b |-> FALSE])
=============================================================================
