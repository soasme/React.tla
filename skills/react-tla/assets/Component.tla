---- MODULE Component ----
\* A starting point. It models this component, and its check passes:
\*
\*   function Component() {
\*     const [status, setStatus] = useState("idle");
\*     useEffect(() => {
\*       document.title = status;
\*     }, [status]);
\*     async function save() {
\*       setStatus("saving");
\*       await put();
\*       setStatus("saved");
\*     }
\*     return <button disabled={status !== "idle"} onClick={save}>{status}</button>;
\*   }
EXTENDS React

App == Element("Component", NoProps)
World == [title |-> ""]                  \* document.title, outside React

\* The render: children, effects in hook order, and the handlers on screen.
View(type, props, state, w) ==
    Output(<<>>,
           <<PassiveEffect("title", <<state.status>>)>>,
           IF state.status = "idle" THEN {"save"} ELSE {})

Hooks(type, props) == [status |-> "idle"]

Act(type, action, ctx, w) ==
    CASE action = <<"setup", "title">> ->
           Nothing([w EXCEPT !.title = ctx.state.status])
      [] action = <<"cleanup", "title">> -> Nothing(w)
      [] action = <<"event", "save">> ->        \* up to the await
           Result(w, <<Set(ctx.self, "status", "saving")>>, <<Task("put", 0)>>)
      [] action[1] = "task" ->                  \* after the await
           Result(w, <<Set(ctx.self, "status", "saved")>>, <<>>)

\* Once nothing is in flight, the button no longer says it is saving.
NotStuck ==
    (Quiescent /\ tasks = <<>>) =>
        \A p \in Instances("Component") : StateOf(p).status # "saving"

TitleFollowsStatus ==
    Quiescent => \A p \in Instances("Component") : world.title = StateOf(p).status

Small == Bounded(2, 3)

\* What a counterexample prints for each state.
Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     tasks |-> [n \in DOMAIN tasks |-> <<tasks[n].name, tasks[n].arg>>],
     world |-> world]
====
