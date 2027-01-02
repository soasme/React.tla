--------------------------- MODULE ClassLiveThis ---------------------------
(***************************************************************************)
(* A class component reads this.props, this.state and this.context at call *)
(* time in a Task (while mounted and after unmount) and in a stable ref    *)
(* callback (at detach on unmount) (#111, #80).                            *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)

World == [latestP |-> 1, latestS |-> 0, latestC |-> 1,
          taskStale |-> FALSE, refStale |-> FALSE,
          sawTaskMounted |-> FALSE, sawTaskUnmounted |-> FALSE,
          sawRefDetach |-> FALSE]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(<<Provider("ctx", state.c,
                      IF state.open
                      THEN <<Element("C", [v |-> state.v])>>
                      ELSE <<>>)>>,
                  <<>>,
                  IF state.open
                  THEN (IF state.v = 1 THEN {"bump"} ELSE {"close"})
                  ELSE {})
      [] type = "C" ->
           Output(<<Host(RefCallback("node", <<>>), <<>>)>>,
                  <<>>,
                  IF state.s = 0 THEN {"bumpS"} ELSE {})
      [] OTHER -> Output(<<>>, <<>>, {})

Hooks(type, props) ==
    CASE type = "App" -> [open |-> TRUE, v |-> 1, c |-> 1]
      [] type = "C" -> WithContext(ClassState([s |-> 0],
                                              {"componentDidMount", "componentDidUpdate",
                                               "componentWillUnmount"}),
                                   "ctx", 0)
      [] OTHER -> [none |-> 0]

MatchesLatest(ctx, w) ==
    /\ ctx.props.v = w.latestP
    /\ ctx.state.s = w.latestS
    /\ ctx.context = w.latestC

RecordLatest(ctx, w) ==
    [w EXCEPT !.latestP = ctx.props.v,
              !.latestS = ctx.state.s,
              !.latestC = ctx.context]

Act(type, action, ctx, w) ==
    CASE type = "App" /\ action = <<"event", "bump">> ->
           Result(w, <<Set(ctx.self, "v", 2), Set(ctx.self, "c", 2)>>, <<>>)
      [] type = "App" /\ action = <<"event", "close">> ->
           Result(w, <<Set(ctx.self, "open", FALSE)>>, <<>>)
      [] type = "C" /\ action = <<"componentDidMount">> ->
           LET w1 == RecordLatest(ctx, w)
           IN IF ReadRef(ctx, "started", FALSE) THEN Nothing(w1)
              ELSE Result(w1, <<SetRef(ctx.self, "started", TRUE)>>,
                          <<Task("checkMounted", 0), Task("checkLate", 0)>>)
      [] type = "C" /\ action[1] = "componentDidUpdate" ->
           Nothing(RecordLatest(ctx, w))
      [] type = "C" /\ action = <<"event", "bumpS">> ->
           Result(w, <<Set(ctx.self, "s", 3)>>, <<>>)
      [] type = "C" /\ action = <<"task", "checkMounted", 0>> ->
           Nothing([w EXCEPT !.sawTaskMounted = TRUE,
                             !.taskStale = @ \/ ~MatchesLatest(ctx, w)])
      [] type = "C" /\ action = <<"task", "checkLate", 0>> ->
           Nothing([w EXCEPT !.sawTaskUnmounted = TRUE,
                             !.taskStale = @ \/ ~MatchesLatest(ctx, w)])
      [] type = "C" /\ action = <<"cleanup", "node">> ->
           \* Under StrictMode, React 19 replays ref callbacks on mount;
           \* record detach once the component has updated or unmounted.
           Nothing([w EXCEPT !.sawRefDetach = TRUE,
                             !.refStale = @ \/ ~MatchesLatest(ctx, w)])
      [] OTHER -> Nothing(w)

TaskReadsLiveThis == ~world.taskStale
RefReadsLiveThis == ~world.refStale
=============================================================================
