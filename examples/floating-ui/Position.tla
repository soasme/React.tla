------------------------------ MODULE Position ------------------------------
(***************************************************************************)
(* useFloating of @floating-ui/react-dom 2.x as @floating-ui/react 0.27.20 *)
(* uses it, with whileElementsMounted: autoUpdate:                          *)
(*                                                                          *)
(*   function Pop() {                                                       *)
(*     const [open, setOpen] = useState(false);                             *)
(*     const {refs, x, y, isPositioned} = useFloating({                     *)
(*       open, whileElementsMounted: autoUpdate});                          *)
(*     return <>                                                            *)
(*       <button ref={refs.setReference} key={n}                            *)
(*               onClick={() => setOpen(!open)}/>                           *)
(*       {open && <div ref={refs.setFloating} key={m}/>}                    *)
(*     </>;                                                                 *)
(*   }                                                                      *)
(*                                                                          *)
(* Source: https://github.com/floating-ui/floating-ui at tag                *)
(* @floating-ui/react@0.27.20 (12d94738472e922e1b3fa31b02b2b61b9ed77e6a),   *)
(* packages/react-dom/src/useFloating.ts and packages/dom/src/autoUpdate.ts.*)
(* Line numbers in comments are those of that tag. No code is copied.       *)
(*                                                                          *)
(* The DOM elements are numbers. `data` is what setData holds: the pair of  *)
(* elements that computePosition measured (its x and y), and isPositioned.  *)
(* update() reads referenceRef and floatingRef when it is called, and the   *)
(* result is written when computePosition resolves (:93-107). With          *)
(* Async = FALSE that is before anything else happens, which is what the    *)
(* platform of @floating-ui/dom does (every await is a microtask). With     *)
(* Async = TRUE the platform is a custom one (the `platform` option)        *)
(* whose measurements finish in any order.                                  *)
(*                                                                          *)
(* autoUpdate's own listeners (scroll, resize, ResizeObserver,              *)
(* IntersectionObserver) are one subscription in the world; any of them can *)
(* call update() (the "poke" step of Env).                                  *)
(*                                                                          *)
(* Not modelled: the middleware and deepEqual, the strategy and the value of *)
(* x and y, elements given through the `elements` option, the               *)
(* animation frame loop, and what autoUpdate does with each of its sources. *)
(***************************************************************************)
EXTENDS React, Naturals, FiniteSets

CONSTANTS
    Async,      \* the platform measures asynchronously, in any order
    MaxEvents,  \* clicks, swaps and pokes
    Fixed       \* update() ignores the result of a call for elements that are not the current ones

App == Element("Page", NoProps)

World ==
    [ wr |-> 0, wf |-> 0,          \* referenceRef.current and floatingRef.current
      dr |-> [ref |-> 0, flt |-> 0, placed |-> FALSE],   \* dataRef.current
      op |-> FALSE,                \* openRef.current
      mounted |-> FALSE,           \* isMountedRef.current
      subs |-> {},                 \* live autoUpdate subscriptions: pairs <<reference, floating>>
      self |-> [path |-> <<>>, gen |-> 0],
      nf |-> 0,                    \* floating elements made so far
      n |-> 0,
      late |-> 0 ]                 \* results written for elements that are no longer the ones in use

\* computePosition(...).then(...) for the pair <<r, f>>, :93-107
Written(w, r, f) ==
    LET d == [ref |-> r, flt |-> f, placed |-> w.op]
    IN IF w.mounted /\ d # w.dr
       THEN [w |-> [w EXCEPT !.dr = d], ups |-> <<Set(w.self, "data", d)>>, tasks |-> <<>>]
       ELSE [w |-> w, ups |-> <<>>, tasks |-> <<>>]

\* The call of update(): measure the elements in the refs now.
Measure(w) ==
    IF w.wr = 0 \/ w.wf = 0 THEN [w |-> w, ups |-> <<>>, tasks |-> <<>>]
    ELSE IF Async THEN [w |-> w, ups |-> <<>>, tasks |-> <<Task("measured", <<w.wr, w.wf>>)>>]
    ELSE Written(w, w.wr, w.wf)

View(type, props, state, w) ==
    IF type = "Page"
    THEN Output(<<IF state.show THEN Element("Pop", NoProps) ELSE Hole>>, <<>>,
                IF w.n >= MaxEvents THEN {} ELSE {"hide"})
    ELSE Output(<<Host(RefCallback("ref", <<state.rid>>), <<>>),
                  IF state.open THEN Host(RefCallback("flt", <<state.fid>>), <<>>) ELSE Hole>>,
                <<PassiveEffect("reg", <<>>),
                  EveryRender(LayoutEffect("latest", <<>>)),        \* useLatestRef(open), :73
                  LayoutEffect("mounted", <<>>),                    \* isMountedRef, :117-122
                  LayoutEffect("open", <<state.open>>),             \* :110-115
                  LayoutEffect("elements", <<state.re, state.fe>>)>>,   \* :124-139
                IF w.n >= MaxEvents THEN {}
                ELSE {"toggle", "swapRef", "swapFlt"})

Hooks(type, props) ==
    IF type = "Page" THEN [show |-> TRUE]
    ELSE [open |-> FALSE, rid |-> 1, fid |-> 1, re |-> 0, fe |-> 0,
          data |-> [ref |-> 0, flt |-> 0, placed |-> FALSE]]

Act(type, action, ctx, w) ==
  IF type = "Page"
  THEN IF action = <<"event", "hide">> /\ w.n < MaxEvents
       THEN Result([w EXCEPT !.n = @ + 1], <<Set(ctx.self, "show", FALSE)>>, <<>>)
       ELSE Nothing(w)
  ELSE
    LET bump == [w EXCEPT !.n = @ + 1]
    IN CASE action = <<"setup", "reg">> -> Nothing([w EXCEPT !.self = ctx.self])
      [] action = <<"event", "toggle">> ->
           IF w.n >= MaxEvents THEN Nothing(w)
           ELSE Result(bump, <<Set(ctx.self, "open", ~ctx.state.open)>>, <<>>)
      [] action = <<"event", "swapRef">> ->
           IF w.n >= MaxEvents THEN Nothing(w)
           ELSE Result(bump, <<Set(ctx.self, "rid", ctx.state.rid + 1)>>, <<>>)
      [] action = <<"event", "swapFlt">> ->
           IF w.n >= MaxEvents \/ ~ctx.state.open THEN Nothing(w)
           ELSE Result(bump, <<Set(ctx.self, "fid", ctx.state.fid + 1)>>, <<>>)
      \* setReference(node): if (node !== referenceRef.current) { referenceRef.current = node; _setReference(node) }, :56-61
      [] action = <<"setup", "ref">> ->
           LET node == ctx.state.rid
           IN IF node # w.wr THEN Result([w EXCEPT !.wr = node], <<Set(ctx.self, "re", node)>>, <<>>)
              ELSE Nothing(w)
      [] action = <<"cleanup", "ref">> ->
           IF w.wr # 0 THEN Result([w EXCEPT !.wr = 0], <<Set(ctx.self, "re", 0)>>, <<>>) ELSE Nothing(w)
      [] action = <<"setup", "flt">> ->
           LET node == w.nf + 1
           IN Result([w EXCEPT !.wf = node, !.nf = node], <<Set(ctx.self, "fe", node)>>, <<>>)
      [] action = <<"cleanup", "flt">> ->
           IF w.wf # 0 THEN Result([w EXCEPT !.wf = 0], <<Set(ctx.self, "fe", 0)>>, <<>>) ELSE Nothing(w)
      [] action = <<"setup", "latest">> -> Nothing([w EXCEPT !.op = ctx.state.open])
      [] action = <<"setup", "mounted">> -> Nothing([w EXCEPT !.mounted = TRUE])
      [] action = <<"cleanup", "mounted">> -> Nothing([w EXCEPT !.mounted = FALSE])
      \* if (open === false && dataRef.current.isPositioned) { ...isPositioned = false; setData(...) }
      [] action = <<"setup", "open">> ->
           IF ~ctx.state.open /\ w.dr.placed
           THEN Result([w EXCEPT !.dr.placed = FALSE],
                       <<Update(ctx.self, "data", "unplace", 0)>>, <<>>)
           ELSE Nothing(w)
      \* referenceRef.current = referenceEl; ...; return whileElementsMounted(reference, floating, update)
      [] action = <<"setup", "elements">> ->
           LET w1 == [w EXCEPT !.wr = IF ctx.state.re # 0 THEN ctx.state.re ELSE @,
                               !.wf = IF ctx.state.fe # 0 THEN ctx.state.fe ELSE @]
           IN IF ctx.state.re # 0 /\ ctx.state.fe # 0
              THEN LET w2 == [w1 EXCEPT !.subs = @ \cup {<<ctx.state.re, ctx.state.fe>>}]
                       m == Measure(w2)               \* autoUpdate calls update() once subscribed
                   IN Result(m.w, m.ups, m.tasks)
              ELSE Nothing(w1)
      [] action = <<"cleanup", "elements">> ->
           Nothing([w EXCEPT !.subs = @ \ {<<ctx.state.re, ctx.state.fe>>}])
      \* the result of computePosition for the elements that were measured
      [] action[1] = "task" ->
           LET r == action[3][1]
               f == action[3][2]
               m == IF Fixed /\ <<r, f>> \notin w.subs THEN [w |-> w, ups |-> <<>>, tasks |-> <<>>]
                    ELSE Written(w, r, f)
           IN Result([m.w EXCEPT !.late = IF <<r, f>> \notin w.subs /\ m.ups # <<>> THEN @ + 1 ELSE @],
                     m.ups, m.tasks)
      [] OTHER -> Nothing(w)

Updater(fn, value, arg) == IF fn = "unplace" THEN [value EXCEPT !.placed = FALSE] ELSE value

\* The outside: a scroll, a resize or a layout shift that autoUpdate listens to.
Outer(w) ==
    { LET m == Measure([w EXCEPT !.n = @ + 1]) IN Result(m.w, m.ups, m.tasks) :
        x \in IF w.n < MaxEvents /\ w.subs # {} /\ Quiescent THEN {0} ELSE {} }

----------------------------------------------------------------------------
Pops == Instances("Pop")
Placed(p) == StateOf(p).data

\* Once nothing is in flight, the position is that of the elements on screen.
PositionIsCurrent ==
    (Quiescent /\ tasks = <<>>) =>
        \A p \in Pops :
            (StateOf(p).re # 0 /\ StateOf(p).fe # 0) =>
                Placed(p).ref = StateOf(p).re /\ Placed(p).flt = StateOf(p).fe

\* autoUpdate listens for exactly the elements on screen, and for nothing else.
SubscribedToWhatIsOnScreen ==
    Quiescent =>
        \A p \in Pops :
            world.subs = IF StateOf(p).re # 0 /\ StateOf(p).fe # 0
                         THEN {<<StateOf(p).re, StateOf(p).fe>>} ELSE {}

\* A popover that is closed is not marked as positioned.
ClosedIsNotPositioned ==
    (Quiescent /\ tasks = <<>>) => \A p \in Pops : ~StateOf(p).open => ~Placed(p).placed

Small == Bounded(2, 3) /\ world.n <= MaxEvents

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     tasks |-> [n \in DOMAIN tasks |-> <<tasks[n].name, tasks[n].arg>>],
     w |-> world]
=============================================================================
