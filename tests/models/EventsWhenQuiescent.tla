------------------------ MODULE EventsWhenQuiescent ------------------------
(***************************************************************************)
(* EventsWhenQuiescent(element) offers handler events, form submits and    *)
(* Env steps only when React is Quiescent, composing with WithClock and    *)
(* WithTasks in any order (#87).                                           *)
(*                                                                         *)
(* Picking sets state.pick; PassiveEffect("sync") sets state.synced; and   *)
(* LayoutEffect("commit") mirrors synced into world.committedSynced.       *)
(* - Quiet = FALSE: a second click or Env step lands during the passive or *)
(*   default-render gap while lastPick # committedSynced.                  *)
(* - Quiet = TRUE: every click and Env step waits until Quiescent, and the *)
(*   WithTasks boot task still runs.                                       *)
(***************************************************************************)
EXTENDS React

CONSTANT Quiet

Inner == WithTasks(<<Task("boot", 0)>>, Element("App", NoProps))
App == WithClock(1, IF Quiet THEN EventsWhenQuiescent(Inner) ELSE Inner)

World == [lastPick |-> 0, committedSynced |-> 0, ext |-> FALSE,
          booted |-> FALSE, interrupted |-> FALSE]

View(type, props, state, w) ==
    Output(<<>>,
           <<LayoutEffect("commit", <<state.synced>>),
             PassiveEffect("sync", <<state.pick>>)>>,
           IF state.clicks < 2 THEN {"pick1", "pick2"} ELSE {})

Hooks(type, props) == [pick |-> 0, synced |-> 0, clicks |-> 0]

Act(type, action, ctx, w) ==
    CASE action = <<"event", "pick1">> ->
           Result([w EXCEPT !.lastPick = 1,
                            !.interrupted = @ \/ (w.lastPick # w.committedSynced)],
                  <<Set(ctx.self, "pick", 1),
                    Set(ctx.self, "clicks", ctx.state.clicks + 1)>>, <<>>)
      [] action = <<"event", "pick2">> ->
           Result([w EXCEPT !.lastPick = 2,
                            !.interrupted = @ \/ (w.lastPick # w.committedSynced)],
                  <<Set(ctx.self, "pick", 2),
                    Set(ctx.self, "clicks", ctx.state.clicks + 1)>>, <<>>)
      [] action = <<"setup", "commit">> ->
           Nothing([w EXCEPT !.committedSynced = ctx.state.synced])
      [] action = <<"setup", "sync">> ->
           IF ctx.state.pick # ctx.state.synced
           THEN Result(w, <<Set(ctx.self, "synced", ctx.state.pick)>>, <<>>)
           ELSE Nothing(w)
      [] type = "$world" /\ action = <<"task", "boot", 0>> ->
           Nothing([w EXCEPT !.booted = TRUE])
      [] OTHER -> Nothing(w)

Changes(w) ==
    IF ~w.ext
    THEN {Result([w EXCEPT !.ext = TRUE,
                           !.interrupted = @ \/ (w.lastPick # w.committedSynced)],
                 <<>>, <<>>)}
    ELSE {}

NeverInterrupted == ~world.interrupted

BootTaskStillRuns ==
    (Quiescent /\ tasks = <<>>) => world.booted
=============================================================================
