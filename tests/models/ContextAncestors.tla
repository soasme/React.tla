-------------------------- MODULE ContextAncestors ---------------------------
(***************************************************************************)
(* ctx.parent and ctx.root name the nearest enclosing user component and   *)
(* the outermost user component, skipping built-in wrappers ($provider,    *)
(* $suspense, $host, etc.), even during the first commit's layout effects  *)
(* when Instances is empty (#113).                                         *)
(*                                                                         *)
(* - App's layout effect sees ctx.parent = NoInstance and                  *)
(*   ctx.root = ctx.self.                                                  *)
(* - Mid's Host ref callback registers viewport on App via ctx.root.       *)
(* - Leaf's layout effect notifies Mid (ctx.parent, skipping $host) and    *)
(*   App (ctx.root, skipping $host, Mid, $suspense, $provider).            *)
(* - Clicking leafClick while App and Mid bail out verifies Dispatch       *)
(*   provides ctx.parent/ctx.root and Bail propagates them to GrandLeaf.   *)
(* - Remounting Mid with a new key updates the new Mid and App's viewport. *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
World == [rootSelfOk |-> FALSE, grandParent |-> NoInstance, grandRoot |-> NoInstance]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(<<Provider("P", 1,
                             <<Suspense("s", <<Element("FB", NoProps)>>,
                                        <<KeyedElement("Mid", state.midKey,
                                                       [id |-> IF state.midKey = "m1"
                                                               THEN 1 ELSE 2])>>)>>)>>,
                  <<LayoutEffect("init", <<>>)>>,
                  IF state.midKey = "m1" THEN {"remountMid"} ELSE {})
      [] type = "Mid" ->
           Output(<<Host(RefCallback("vp", <<>>), <<Element("Leaf", NoProps)>>)>>,
                  <<>>, {})
      [] type = "Leaf" ->
           Output(IF state.clicked THEN <<Element("GrandLeaf", NoProps)>> ELSE <<>>,
                  <<LayoutEffect("mount", <<>>)>>,
                  IF ~state.clicked THEN {"leafClick"} ELSE {})
      [] type = "GrandLeaf" ->
           Output(<<>>, <<LayoutEffect("gmount", <<>>)>>, {})
      [] OTHER -> Output(<<>>, <<>>, {})

Hooks(type, props) ==
    CASE type = "App" ->
           [viewport |-> 0, leafMounted |-> FALSE, rootNotified |-> FALSE, midKey |-> "m1"]
      [] type = "Mid" ->
           [fromLeaf |-> FALSE, leafClicked |-> FALSE]
      [] type = "Leaf" ->
           [clicked |-> FALSE]
      [] OTHER -> [none |-> 0]

Act(type, action, ctx, w) ==
    CASE type = "App" /\ action = <<"setup", "init">> ->
           Nothing([w EXCEPT !.rootSelfOk = (ctx.parent = NoInstance /\ ctx.root = ctx.self)])
      [] type = "App" /\ action = <<"event", "remountMid">> ->
           Result(w, <<Set(ctx.self, "midKey", "m2")>>, <<>>)
      [] type = "Mid" /\ action = <<"setup", "vp">> ->
           Result(w, <<Set(ctx.root, "viewport", ctx.props.id)>>, <<>>)
      [] type = "Leaf" /\ action = <<"setup", "mount">> ->
           Result(w, <<Set(ctx.parent, "fromLeaf", TRUE),
                       Set(ctx.root, "leafMounted", TRUE)>>, <<>>)
      [] type = "Leaf" /\ action = <<"event", "leafClick">> ->
           Result(w, <<Set(ctx.self, "clicked", TRUE),
                       Set(ctx.parent, "leafClicked", TRUE),
                       Set(ctx.root, "rootNotified", TRUE)>>, <<>>)
      [] type = "GrandLeaf" /\ action = <<"setup", "gmount">> ->
           Nothing([w EXCEPT !.grandParent = ctx.parent, !.grandRoot = ctx.root])
      [] OTHER -> Nothing(w)

AllWired ==
    Quiescent =>
        /\ world.rootSelfOk
        /\ \A a \in Instances("App") :
              /\ StateOf(a).viewport = (IF StateOf(a).midKey = "m1" THEN 1 ELSE 2)
              /\ StateOf(a).leafMounted
        /\ \A m \in Instances("Mid") : StateOf(m).fromLeaf
        /\ \A l \in Instances("Leaf") :
              StateOf(l).clicked =>
                  /\ \A a \in Instances("App") : StateOf(a).rootNotified
                  /\ \A m \in Instances("Mid") : StateOf(m).leafClicked
                  /\ \E a \in Instances("App") :
                        /\ world.grandParent = [path |-> l, gen |-> tree[l].gen]
                        /\ world.grandRoot = [path |-> a, gen |-> tree[a].gen]
=============================================================================
