--------------------------- MODULE SetStateCallback ----------------------------
(***************************************************************************)
(* Class component this.setState(next, callback) (#66):                    *)
(* - Parent and Child batch updates with callbacks: Child runs cdu then cb *)
(*   before Parent runs cdu then cb1 then cb2 (same-field Sets are NOT     *)
(*   coalesced when carrying callbacks).                                   *)
(* - Skip has shouldComponentUpdate = FALSE: cdu is skipped, yet cb runs.  *)
(* - cb2 chains another setState with callback cb3 for the next commit.    *)
(* - Doomed is unmounted in the same batch: its callback never runs.       *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
World == [fired |-> FALSE, trace |-> <<>>]

Log(w, entry) == [w EXCEPT !.trace = Append(@, entry)]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(<<Element("Parent", NoProps)>>, <<>>,
                  IF ~state.fired THEN {"go"} ELSE {})
      [] type = "Parent" ->
           Output(<<Element("Child", NoProps), Element("Skip", NoProps)>>
                  \o (IF state.unmount THEN <<>> ELSE <<Element("Doomed", NoProps)>>),
                  <<>>, {})
      [] OTHER -> Output(<<>>, <<>>, {})

Hooks(type, props) ==
    CASE type = "App" -> [fired |-> FALSE]
      [] type = "Parent" ->
           ClassState([p |-> 0, unmount |-> FALSE],
                      {"componentDidMount", "componentDidUpdate", "componentWillUnmount"})
      [] type = "Child" ->
           ClassState([c |-> 0],
                      {"componentDidMount", "componentDidUpdate", "componentWillUnmount"})
      [] type = "Skip" ->
           ClassState([n |-> 0],
                      {"componentDidMount", "shouldComponentUpdate",
                       "componentDidUpdate", "componentWillUnmount"})
      [] type = "Doomed" ->
           ClassState([d |-> 0],
                      {"componentDidMount", "componentWillUnmount"})

Updaters(fn, value, arg) ==
    IF fn = "shouldComponentUpdate" THEN FALSE ELSE value

Act(type, action, ctx, w) ==
    CASE type = "App" /\ action = <<"event", "go">> ->
           Result([w EXCEPT !.fired = TRUE],
                  <<Set(ctx.self, "fired", TRUE), DispatchEvent("batch")>>, <<>>)
      [] action = <<"componentDidMount">> ->
           Result(w, <<Listen(ctx.self, "batch")>>, <<>>)
      [] action = <<"componentWillUnmount">> ->
           Result(w, <<Unlisten(ctx.self, "batch")>>, <<>>)
      [] type = "Parent" /\ action = <<"event", "batch">> ->
           Result(w, <<WithCallback(Set(ctx.self, "p", 1), "P:cb1"),
                       WithCallback(Set(ctx.self, "p", 2), "P:cb2"),
                       Set(ctx.self, "unmount", TRUE)>>, <<>>)
      [] type = "Child" /\ action = <<"event", "batch">> ->
           Result(w, <<WithCallback(Set(ctx.self, "c", 1), "C:cb")>>, <<>>)
      [] type = "Skip" /\ action = <<"event", "batch">> ->
           Result(w, <<WithCallback(Set(ctx.self, "n", 1), "S:cb")>>, <<>>)
      [] type = "Doomed" /\ action = <<"event", "batch">> ->
           Result(w, <<WithCallback(Set(ctx.self, "d", 1), "D:cb")>>, <<>>)
      [] type = "Parent" /\ action[1] = "componentDidUpdate" ->
           Nothing(Log(w, <<"P:cdu", ctx.state.p>>))
      [] type = "Child" /\ action[1] = "componentDidUpdate" ->
           Nothing(Log(w, <<"C:cdu", ctx.state.c>>))
      [] type = "Skip" /\ action[1] = "componentDidUpdate" ->
           Nothing(Log(w, <<"S:cdu", ctx.state.n>>))
      [] action[1] = "setStateCallback" ->
           CASE action[2] = "P:cb2" ->
                  Result(Log(w, <<"P:cb2", ctx.state.p>>),
                         <<WithCallback(Set(ctx.self, "p", 3), "P:cb3")>>, <<>>)
             [] action[2] = "P:cb1" -> Nothing(Log(w, <<"P:cb1", ctx.state.p>>))
             [] action[2] = "P:cb3" -> Nothing(Log(w, <<"P:cb3", ctx.state.p>>))
             [] action[2] = "C:cb"  -> Nothing(Log(w, <<"C:cb", ctx.state.c>>))
             [] action[2] = "S:cb"  -> Nothing(Log(w, <<"S:cb", ctx.state.n>>))
             [] action[2] = "D:cb"  -> Nothing(Log(w, <<"D:cb", ctx.state.d>>))
             [] OTHER -> Nothing(w)
      [] OTHER -> Nothing(w)

Expected ==
    << <<"C:cdu", 1>>, <<"C:cb", 1>>,
       <<"S:cb", 1>>,
       <<"P:cdu", 2>>, <<"P:cb1", 2>>, <<"P:cb2", 2>>,
       <<"C:cdu", 1>>,
       <<"P:cdu", 3>>, <<"P:cb3", 3>> >>

NeverUnmountedCb ==
    \A i \in DOMAIN world.trace : world.trace[i][1] # "D:cb"

ExpectedTrace ==
    (Quiescent /\ world.fired) => world.trace = Expected
=============================================================================
