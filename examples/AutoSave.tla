------------------------------ MODULE AutoSave ------------------------------
(***************************************************************************)
(* A field that saves itself once nobody has typed for a while:            *)
(*                                                                         *)
(*   const [text, setText] = useState(0);                                  *)
(*   useEffect(() => {                                                     *)
(*     const id = setTimeout(() => save(text), 2000);                      *)
(*     return () => clearTimeout(id);                             // Fixed *)
(*   }, [text]);                                                           *)
(*                                                                         *)
(* Without the marked line a timer of an earlier keystroke saves old text  *)
(* while the user is still typing.                                         *)
(***************************************************************************)
EXTENDS React

CONSTANT Fixed

App == Element("Editor", NoProps)
\* typed: what the field holds. stale: an older text was saved.
World == [typed |-> 0, saved |-> 0, stale |-> FALSE]

View(type, props, state, w) ==
    Output(<<>>, <<PassiveEffect("save", <<state.text>>)>>,
           IF state.text < 2 THEN {"type"} ELSE {})

Hooks(type, props) == [text |-> 0]

Act(type, action, ctx, w) ==
    CASE action = <<"event", "type">> ->
           Result([w EXCEPT !.typed = ctx.state.text + 1],
                  <<Set(ctx.self, "text", ctx.state.text + 1)>>, <<>>)
      \* two units of time, a second each
      [] action = <<"setup", "save">> ->
           Result(w, <<>>, <<Timer("save", ctx.state.text, 2)>>)
      [] action = <<"cleanup", "save">> ->
           IF Fixed THEN CancelNamed(Nothing(w), {"save"}) ELSE Nothing(w)
      [] action[1] = "task" ->
           Nothing([w EXCEPT !.saved = action[3], !.stale = @ \/ action[3] # w.typed])

SavesOnlyTheLatest == ~world.stale

SavedAtRest == (Quiescent /\ tasks = <<>>) => world.saved = world.typed
=============================================================================
