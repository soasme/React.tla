---------------------------- MODULE FollowOnAppend ----------------------------
(***************************************************************************)
(* @tanstack/react-virtual 3.15.5 (@tanstack/virtual-core 3.22.3), the      *)
(* follow-on-append decision of useVirtualizer, and where it is kept.       *)
(*                                                                         *)
(*   function List({ count }) {                                            *)
(*     const v = useVirtualizer({ count, anchorTo: 'end',                  *)
(*                                followOnAppend: true, ... })             *)
(*     ...                                                                  *)
(*   }                                                                      *)
(*   function App() {                                                       *)
(*     const [count, setCount] = useState(1)                                *)
(*     // a button: startTransition(() => setCount(2))                      *)
(*     return <><List count={count}/>                                       *)
(*              <Suspense><Sibling count={count}/></Suspense></>            *)
(*   }                                                                      *)
(*                                                                         *)
(* useVirtualizerBase calls instance.setOptions(options) in the body of the *)
(* hook, that is, while React renders. In virtual-core's setOptions, when   *)
(* the count changed and the list is at its end, the call stores            *)
(* `pendingScrollAnchor = { kind: 'follow' }` on the instance (index.ts,   *)
(* "this.pendingScrollAnchor = { kind: 'follow', ... }"). When the render   *)
(* decides nothing, it leaves the field as it is. The layout effect that    *)
(* React runs at a commit, `_willUpdate`, reads the field, clears it and   *)
(* calls scrollToEnd (index.ts, "const anchor = this.pendingScrollAnchor"). *)
(*                                                                         *)
(* A render that React drops (a transition whose sibling suspends) has      *)
(* written the field and no commit consumes it. The next render that        *)
(* commits, for the old count, runs the effect and scrolls to the end.      *)
(*                                                                         *)
(* React.tla's Render cannot write the world, so a render pass that React   *)
(* may later drop is an Env step (RenderPass). A commit of count c is       *)
(* preceded by a render of c: the layout effect applies RenderPass(c) first *)
(* when the instance holds another count. The world is the instance and the *)
(* scroll element:                                                          *)
(*   opt      instance.options.count                                        *)
(*   pend     instance.pendingScrollAnchor ("none" or "follow")             *)
(*   atEnd    the scroll element is at its end (isAtEnd)                    *)
(*   shown    the count of the last commit                                  *)
(*   asked    the app started the transition to count 2                     *)
(*   ready    what the suspended sibling waits for has arrived              *)
(*   yank1    a follow ran at a commit that showed no new row               *)
(*   yank2    a follow ran while the user was not at the end                *)
(*   scrolls  how many times the user scrolled (the bound)                  *)
(*                                                                         *)
(* Left out: the rows, measurement, smooth scrolling, the anchor kind       *)
(* (prepend), iOS and wheel holds, direct DOM updates.                      *)
(* Fixed = TRUE: a render that decides no follow clears a pending one. That *)
(* is the repair this model checks, not the project's code.                 *)
(***************************************************************************)
EXTENDS React

CONSTANT Fixed

App == Element("App", NoProps)

World == [opt |-> 1, pend |-> "none", atEnd |-> TRUE, shown |-> 1,
          asked |-> FALSE, ready |-> FALSE,
          yank1 |-> FALSE, yank2 |-> FALSE, scrolls |-> 0]

\* instance.setOptions({ count: c }) in a render pass (virtual-core index.ts,
\* setOptions: `if (followOnAppend) { this.pendingScrollAnchor = ... }`).
RenderPass(w, c) ==
    IF c = w.opt THEN w
    ELSE [w EXCEPT !.opt = c,
                   !.pend = IF c > w.opt /\ w.atEnd THEN "follow"
                            ELSE IF Fixed THEN "none" ELSE @]

View(type, props, state, w) ==
    IF type = "App" THEN
        Output(<<Element("List", [count |-> state.count]),
                 Suspense("s", <<Element("Fallback", NoProps)>>,
                          <<Element("Sibling", [count |-> state.count])>>)>>,
               <<>>,
               IF state.count = 1 THEN {"append"} ELSE {})
    ELSE IF type = "List" THEN
        \* useIsomorphicLayoutEffect(() => instance._willUpdate()), no deps.
        Output(<<>>, <<EveryRender(LayoutEffect("will", <<>>))>>,
               {"scrollAway", "scrollEnd"})
    ELSE IF type = "Sibling" THEN
        \* Waits for the data of the new count, as a Suspense data source does.
        IF props.count = 2 /\ ~w.ready THEN Suspend ELSE Output(<<>>, <<>>, {})
    ELSE Output(<<>>, <<>>, {})

Hooks(type, props) ==
    IF type = "App" THEN [count |-> 1]
    ELSE [tick |-> 0]                   \* useReducer((x) => x + 1, 0)

Updater(fn, value, arg) == (value + 1) % 2

Act(type, action, ctx, w) ==
    CASE type = "App" /\ action = <<"event", "append">> /\ w.asked -> Nothing(w)
      [] type = "App" /\ action = <<"event", "append">> ->
           \* The user presses the button once: startTransition(() => setCount(2))
           Result([w EXCEPT !.asked = TRUE],
                  <<Transition(Set(ctx.self, "count", 2))>>, <<>>)
      [] type = "List" /\ action = <<"event", "scrollAway">> ->
           \* the user scrolls up; the scroll listener calls maybeNotify,
           \* which renders the list again (isScrolling changed).
           Result([w EXCEPT !.atEnd = FALSE, !.scrolls = @ + 1],
                  <<Reduce(ctx.self, "tick", "inc", 0)>>, <<>>)
      [] type = "List" /\ action = <<"event", "scrollEnd">> ->
           Result([w EXCEPT !.atEnd = TRUE, !.scrolls = @ + 1],
                  <<Reduce(ctx.self, "tick", "inc", 0)>>, <<>>)
      [] type = "List" /\ action = <<"setup", "will">> ->
           \* _willUpdate: take pendingScrollAnchor, scrollToEnd for a follow.
           LET w1 == RenderPass(w, ctx.props.count)
               follow == w1.pend = "follow"
               w2 == [w1 EXCEPT !.pend = "none", !.shown = ctx.props.count]
           IN Nothing(IF follow
                      THEN [w2 EXCEPT !.atEnd = TRUE,
                                      !.yank1 = @ \/ ctx.props.count = w.shown,
                                      !.yank2 = @ \/ ~w1.atEnd]
                      ELSE w2)
      [] type = "List" /\ action = <<"cleanup", "will">> -> Nothing(w)

\* The render pass of the transition render: List renders before the sibling
\* that suspends, and React may start that render again at any time.
\* The data arrives some time after the transition started.
Changes(w) ==
    {Result(RenderPass(w, 2), <<>>, <<>>) : p \in
        {p \in {1} : w.asked /\ w.shown < 2 /\ w.opt # 2}}
    \cup {Result([w EXCEPT !.ready = TRUE], <<>>, <<>>) : p \in
        {p \in {1} : w.asked /\ ~w.ready}}

\* A list that has not scrolled the user to the end without a new row on screen.
NoYankWithoutAppend == ~world.yank1

\* A list that scrolls to the end on an append only when the user is at the end.
FollowOnlyAtEnd == ~world.yank2

Small == Bounded(2, 0) /\ world.scrolls <= 2

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     world |-> world]
=============================================================================
