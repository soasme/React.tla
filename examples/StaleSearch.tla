---------------------------- MODULE StaleSearch -----------------------------
(***************************************************************************)
(* A search box that fetches the results of each query:                    *)
(*                                                                         *)
(*   function Search() {                                                   *)
(*     const [query, setQuery] = useState(1);                              *)
(*     const [results, setResults] = useState(0);                          *)
(*     useEffect(() => {                                                   *)
(*       let stale = false;                                       // Fixed *)
(*       fetchResults(query).then(r => { if (!stale) setResults(r); });     *)
(*       return () => { stale = true; };                          // Fixed *)
(*     }, [query]);                                                        *)
(*     return <button onClick={() => setQuery(query + 1)}>{results}</button>;*)
(*   }                                                                     *)
(*                                                                         *)
(* Without the two marked lines, a slow response to an old query replaces  *)
(* the results of a newer one.                                             *)
(***************************************************************************)
EXTENDS React

CONSTANT Fixed

App == Element("Search", NoProps)
World == [none |-> 0]

View(type, props, state, w) ==
    Output(<<>>,
           <<PassiveEffect("fetch", <<state.query>>)>>,
           IF state.query < 3 THEN {"next"} ELSE {})

Hooks(type, props) == [query |-> 1, results |-> 0]

Act(type, action, ctx, w) ==
    LET query == ctx.state.query
        response == Task("response", query)
    IN CASE action = <<"event", "next">> ->
              Result(w, <<Set(ctx.self, "query", query + 1)>>, <<>>)
         [] action = <<"setup", "fetch">> ->
              Result(w, <<>>, <<response>>)
         [] action = <<"cleanup", "fetch">> ->
              IF Fixed THEN Cancel(Nothing(w), {response}) ELSE Nothing(w)
         [] action[1] = "task" ->
              Result(w, <<Set(ctx.self, "results", query)>>, <<>>)

\* Once every response is in, the results are those of the current query.
ShowsCurrentQuery ==
    (Quiescent /\ tasks = <<>>) =>
        \A p \in Instances("Search") : StateOf(p).results = StateOf(p).query
=============================================================================
