---------------------------- MODULE HostObjectRef ----------------------------
(***************************************************************************)
(* Object refs on host elements: RefObject(name), KeyedHost with an object *)
(* ref, Host(ForwardedRef(props), <<>>), and Host(NoRef, <<>>).            *)
(*                                                                          *)
(* Checks that:                                                             *)
(*  - When Quiescent, RefOf equals the mounted $host node [path, gen] when  *)
(*    shown and NoInstance when hidden.                                     *)
(*  - StrictMode replay re-attaches the same node identity; remounting or   *)
(*    changing the key produces a new node identity.                        *)
(*  - Under React 19 StrictMode, passive cleanup during mount replay sees   *)
(*    NoInstance; under React 18 StrictMode, it sees the attached node.     *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
World == [lastEl |-> NoInstance,
          lastKey |-> NoInstance,
          lastFwd |-> NoInstance,
          prevShow |-> TRUE,
          prevKeyVal |-> 0,
          passiveSaw |-> "unset",
          badIdentity |-> FALSE]

View(type, props, state, w) ==
    IF type = "Box"
    THEN Output(<<Host(ForwardedRef(props), <<>>)>>, <<>>, {})
    ELSE Output(<<IF state.show THEN Host(RefObject("el"), <<>>) ELSE Hole,
                  KeyedHost(IF state.k = 0 THEN "a" ELSE "b", RefObject("k"), <<>>),
                  IF state.show THEN WithRef(Element("Box", NoProps), "fwd") ELSE Hole,
                  Host(NoRef, <<>>)>>,
                <<LayoutEffect("l", <<state.show, state.k>>),
                  PassiveEffect("p", <<>>)>>,
                {"toggle", "rekey"})

Hooks(type, props) == IF type = "App" THEN [show |-> TRUE, k |-> 0] ELSE [none |-> 0]

Act(type, action, ctx, w) ==
    CASE action = <<"event", "toggle">> ->
           Result(w, <<Set(ctx.self, "show", ~ctx.state.show)>>, <<>>)
      [] action = <<"event", "rekey">> ->
           Result(w, <<Set(ctx.self, "k", 1 - ctx.state.k)>>, <<>>)
      [] action = <<"setup", "l">> ->
           LET el == ReadRef(ctx, "el", NoInstance)
               k == ReadRef(ctx, "k", NoInstance)
               fwd == ReadRef(ctx, "fwd", NoInstance)
               badEl == w.lastEl # NoInstance /\ el # NoInstance /\
                        (IF ctx.state.show /\ ~w.prevShow THEN el = w.lastEl
                         ELSE ctx.state.show /\ w.prevShow /\ el # w.lastEl)
               badK == w.lastKey # NoInstance /\ k # NoInstance /\
                       (IF ctx.state.k # w.prevKeyVal THEN k = w.lastKey
                        ELSE k # w.lastKey)
           IN Nothing([w EXCEPT
                  !.lastEl = IF el # NoInstance THEN el ELSE @,
                  !.lastKey = IF k # NoInstance THEN k ELSE @,
                  !.lastFwd = IF fwd # NoInstance THEN fwd ELSE @,
                  !.prevShow = ctx.state.show,
                  !.prevKeyVal = ctx.state.k,
                  !.badIdentity = @ \/ badEl \/ badK])
      [] action = <<"cleanup", "p">> ->
           LET el == ReadRef(ctx, "el", NoInstance)
           IN Nothing([w EXCEPT !.passiveSaw =
                  IF @ = "unset" THEN (IF el = NoInstance THEN "null" ELSE "node") ELSE @])
      [] OTHER -> Nothing(w)

MountedHost(p, seg) ==
    LET child == Append(p, seg)
    IN [path |-> child, gen |-> tree[child].gen]

RefsMatchDom ==
    Quiescent =>
        \A p \in Instances("App") :
            LET st == StateOf(p)
                el == RefOf(p, "el", NoInstance)
                k == RefOf(p, "k", NoInstance)
                fwd == RefOf(p, "fwd", NoInstance)
            IN /\ (IF st.show
                   THEN el = MountedHost(p, [k |-> NoKey, i |-> 1])
                   ELSE el = NoInstance)
               /\ k = MountedHost(p, [k |-> IF st.k = 0 THEN "a" ELSE "b", i |-> 0])
               /\ (IF st.show
                   THEN fwd = MountedHost(Append(p, [k |-> NoKey, i |-> 3]),
                                          [k |-> NoKey, i |-> 1])
                   ELSE fwd = NoInstance)

IdentityOk == ~world.badIdentity

StrictPassiveOk ==
    (StrictMode /\ world.passiveSaw # "unset") =>
        world.passiveSaw = (IF ReactMajor = 19 THEN "null" ELSE "node")

Short == Bounded(5, 0)
=============================================================================
