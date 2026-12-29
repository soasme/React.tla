------------------------------ MODULE Sentinel ------------------------------
(***************************************************************************)
(* <InfiniteScroll> of react-infinite-scroll-component 7.2.1: the load      *)
(* guard (actionTriggeredRef), the loader (showLoader), and the            *)
(* IntersectionObserver on the sentinel. The hook useInfiniteScroll has     *)
(* the same code (src/useInfiniteScroll.ts:114-156), so it is modelled too. *)
(*                                                                         *)
(*   function App() {                                                      *)
(*     const [items, setItems] = useState(first page);                     *)
(*     const [hasMore, setHasMore] = useState(true);                       *)
(*     return <InfiniteScroll dataLength={items.length} hasMore={hasMore}  *)
(*              next={fetchMore} loader={<Spinner/>}>{items...}</..>;      *)
(*   }                                                                     *)
(*                                                                         *)
(* Source: https://github.com/ankeetmaini/react-infinite-scroll-component/ *)
(* tree/v7.2.1 (8f5ee8c782e9542009c53d3cf09a4e548c4660d5), src/index.tsx.  *)
(* Line numbers in comments are those of that tag. No code is copied.      *)
(*                                                                         *)
(* Everything outside React is the Env: the user scrolls (the sentinel     *)
(* comes into view or leaves it), the browser computes and delivers        *)
(* IntersectionObserver entries (an entry only when the value changed      *)
(* since the last one of that observer, the first one when it starts to    *)
(* observe), the server answers next(), and the app removes an item or     *)
(* changes hasMore. An assumption: disconnect() drops the entries that are *)
(* queued and not yet delivered (the specification does not say so, and   *)
(* it was not established in Chromium; the cost is that next() after       *)
(* disconnect is not explored).                                            *)
(***************************************************************************)
EXTENDS React, Naturals, Sequences, FiniteSets

CONSTANTS
    MaxEvents,     \* scrolls, removed items and hasMore changes the checker may use
    Outcomes,      \* what the server can answer: "full" (a page that pushes the sentinel out of view),
                   \* "short" (a page after which it is still in view), "fail" (next() rejects), "end" (nothing new, hasMore=false)
    CanRemove,     \* the app can drop an item (dataLength changes without a load)
    CanToggleMore, \* the app can switch hasMore
    Batch,         \* the browser can deliver several entries in one call (two computes before the notify task)
    FixObserver    \* the observer is made again when dataLength changes

NoSelf == [path |-> <<>>, gen |-> 0]
Unset == "unset"
Str(b) == IF b THEN "in" ELSE "out"

App == Element("App", NoProps)

World ==
    [ vis   |-> FALSE,       \* the sentinel is inside the root and its margin
      obs   |-> 0,           \* number of the live observer, 0 if none
      prev  |-> Unset,       \* what that observer computed last
      q     |-> <<>>,        \* entries computed, not delivered
      nio   |-> 0,
      guard |-> FALSE,       \* actionTriggeredRef
      loads |-> 0,           \* calls of next() the server has not answered
      calls |-> 0,
      n     |-> 0,           \* user actions so far
      me    |-> NoSelf,      \* the instance of <InfiniteScroll>
      app   |-> NoSelf ]

View(type, props, state, w) ==
    IF type = "App"
    THEN Output(<<IF state.open THEN Element("Scroll", [dataLength |-> state.len, hasMore |-> state.more]) ELSE Hole>>,
                <<PassiveEffect("register", <<>>)>>, {})
    ELSE Output(<<>>,
                <<PassiveEffect("reset", <<props.dataLength>>),                         \* Effect 2a, :207-210
                  PassiveEffect("io", <<props.hasMore, IF FixObserver THEN props.dataLength ELSE 0>>)>>,   \* Effect 2b, :218-246
                {})

Hooks(type, props) ==
    IF type = "App" THEN [len |-> 1, more |-> TRUE, open |-> TRUE]
    ELSE [showLoader |-> FALSE]

Updater(fn, value, arg) ==
    CASE fn = "inc" -> value + 1
      [] fn = "dec" -> value - 1
      [] fn = "flip" -> ~value
      [] OTHER -> value

\* The callback of new IntersectionObserver, :222-231, given the entries of one delivery.
\* It reads only the first one: ([entry]) =>.
Callback(w, entries) ==
    LET e == Head(entries)
        w1 == [w EXCEPT !.q = IF Batch THEN <<>> ELSE Tail(@)]
    IN IF ~e \/ w1.guard                                  \* :223
       THEN Result(w1, <<>>, <<>>)
       ELSE Result([w1 EXCEPT !.guard = TRUE,             \* :224
                              !.loads = @ + 1, !.calls = @ + 1],   \* nextRef.current(), :226
                   <<Set(w.me, "showLoader", TRUE)>>, <<>>)   \* :225

Act(type, action, ctx, w) ==
    IF type = "App"
    THEN CASE action = <<"setup", "register">> -> Nothing([w EXCEPT !.app = ctx.self])
           [] OTHER -> Nothing(w)
    ELSE CASE action = <<"setup", "reset">> ->           \* :207-210
                Result([w EXCEPT !.guard = FALSE], <<Set(ctx.self, "showLoader", FALSE)>>, <<>>) \* actionTriggeredRef.current = false; setShowLoader(false)
           \* the effect returns early without hasMore (:219), the observer is not made
           [] action = <<"setup", "io">> ->
                IF ~ctx.props.hasMore THEN Nothing([w EXCEPT !.me = ctx.self])
                ELSE Nothing([w EXCEPT !.me = ctx.self,
                                       !.nio = @ + 1, !.obs = @ + 1, !.prev = Unset])         \* observer.observe(sentinel), :243
           [] action = <<"cleanup", "io">> ->            \* observer.disconnect(), :245
                Nothing([w EXCEPT !.obs = 0, !.prev = Unset, !.q = <<>>])
           [] OTHER -> Nothing(w)

\* The world outside React. A step is only offered once both components have run their first effect.
\* The browser has computed the current position for the live observer: layout changes do not
\* pile up unseen between two frames (that would only add another way to the short page).
Seen(w) == w.obs = 0 \/ w.prev = Str(w.vis)

Outside(w) ==
    IF w.me = NoSelf \/ w.app = NoSelf THEN {}
    ELSE
      { Result([w EXCEPT !.vis = ~@, !.n = @ + 1], <<>>, <<>>) : x \in IF w.n < MaxEvents /\ Seen(w) THEN {0} ELSE {} }
      \* the browser computes: an entry when the value changed
      \cup { Result([w EXCEPT !.q = Append(@, w.vis), !.prev = Str(w.vis)], <<>>, <<>>) :
               x \in IF w.obs # 0 /\ w.prev # Str(w.vis) THEN {0} ELSE {} }
      \* the browser delivers what it queued
      \cup { Callback(w, w.q) : x \in IF w.q # <<>> THEN {0} ELSE {} }
      \* the server answers a call of next()
      \cup { LET w1 == [w EXCEPT !.loads = @ - 1]
             IN CASE o = "full" -> Result([w1 EXCEPT !.vis = FALSE], <<Update(w.app, "len", "inc", 0)>>, <<>>)
                  [] o = "short" -> Result(w1, <<Update(w.app, "len", "inc", 0)>>, <<>>)
                  [] o = "fail" -> Result(w1, <<>>, <<>>)
                  [] o = "end" -> Result(w1, <<Update(w.app, "more", "flip", 0)>>, <<>>)
           : o \in IF w.loads > 0 THEN {x \in Outcomes : x # "full" \/ Seen(w)} ELSE {} }
      \cup { Result([w EXCEPT !.n = @ + 1], <<Update(w.app, "len", "dec", 0)>>, <<>>) :
               x \in IF CanRemove /\ w.n < MaxEvents THEN {0} ELSE {} }
      \cup { Result([w EXCEPT !.n = @ + 1], <<Update(w.app, "more", "flip", 0)>>, <<>>) :
               x \in IF CanToggleMore /\ w.n < MaxEvents THEN {0} ELSE {} }

(***************************************************************************)
(* What must hold                                                           *)
(***************************************************************************)
Computed == world.q = <<>> /\ (world.obs = 0 \/ world.prev = Str(world.vis))
Settled == Quiescent /\ Computed
Apps == Instances("App")
Scrolls == Instances("Scroll")
More == \A a \in Apps : StateOf(a).more

\* The sentinel is in view, there is more, and no request is out: nothing will ever load the next page
\* (the observer says nothing until the value changes).
NoDeadEnd ==
    Settled => ~(More /\ world.vis /\ world.loads = 0 /\ Scrolls # {})

\* The loader is shown only while a request is out.
NoStuckSpinner ==
    Settled => \A s \in Scrolls : (StateOf(s).showLoader /\ PropsOf(s).hasMore) => world.loads > 0

\* next() is not called again while an earlier call is unanswered.
OneAtATime == world.loads <= 1

Small == Bounded(1, 3) /\ world.calls <= 3

Brief ==
    [app |-> {tree[p].state : p \in Apps},
     loader |-> {<<tree[p].state.showLoader, tree[p].el.props.hasMore, tree[p].el.props.dataLength>> : p \in Scrolls},
     vis |-> world.vis, observer |-> world.obs, prev |-> world.prev, queued |-> world.q,
     guard |-> world.guard, loads |-> world.loads, n |-> world.n]
=============================================================================
