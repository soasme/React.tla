------------------------------ MODULE Notistack ------------------------------
(***************************************************************************)
(* notistack 3.0.2 (tag v3.0.2, src/SnackbarProvider, src/SnackbarItem):    *)
(* <SnackbarProvider>, a class that keeps [snacks, queue]; one <Item> per   *)
(* snack, which stands for SnackbarItem, <Snackbar> and the two             *)
(* transitions (Slide, then Collapse). The app calls enqueueSnackbar and    *)
(* closeSnackbar from outside the provider, as events of <App>.             *)
(*                                                                          *)
(* The provider's reducers are the updaters of its setState; the line of    *)
(* each is in a comment (SnackbarProvider.tsx unless it says another file). *)
(*                                                                          *)
(* An enqueued snack is numbered 1, 2, ... (its `msg`). Items are keyed by  *)
(* msg, and the code keys them by `snack.id`: React's handling of two       *)
(* children with one key is not modelled (issue 110). The real-React tests  *)
(* run it.                                                                  *)
(*                                                                          *)
(* Time is made of tasks, in any order but only when React is idle (TasksWait):*)
(*   "enter"  Slide's enter timeout        "auto"  the autoHide timer       *)
(*   "exit"   Slide's exit timeout         "col"   the 125 ms before        *)
(*   "cexit"  Collapse's exit timeout              setCollapsed             *)
(*                                                                          *)
(* The world holds what the app and the tests see (issues of React.tla in  *)
(* the comments are the gaps a workaround stands in for):                   *)
(*   want    msgs the app enqueued and did not close, drop or see exit      *)
(*   exited  msgs whose exit finished (onExited called)                     *)
(*   oc      how often a close callback (onClose) ran for each msg; dup:    *)
(*           the library called it again for a msg it had called it for     *)
(*   pst     the provider's `this.state` as of its last commit              *)
(*   tz      the provider instance (children call its setState; React.tla   *)
(*           has no callback props, issue 76)                               *)
(*   rq      msgs whose latest props have requestClose: Transition reads    *)
(*           this.props when its timer fires (issue 111)                    *)
(*                                                                          *)
(* A key is a string; "0" stands for the number 0 (TLC does not compare a  *)
(* string with a number). A callback that throws is `threw` (React.tla does *)
(* not model errors thrown by callbacks, issue 71), and nothing else of     *)
(* that callback runs.                                                      *)
(*                                                                          *)
(* Not modelled: the delays of the timers (tasks, any order; issues 38 and  *)
(* 75); a window event reaching every listening snack at once (issue 40:    *)
(* the timer scenarios hold one open snack); anchorOrigin and the           *)
(* containers; content and variants; domRoot; the onEnter and onExit        *)
(* callbacks; what a user's onClose does (it is counted); the call of the   *)
(* maxSnack onClose inside a setState updater (issue 74).                   *)
(***************************************************************************)
EXTENDS React, FiniteSets, Sequences, TLC

CONSTANTS Keys,          \* the keys the app uses: strings, and maybe 0
          MaxSnack,      \* <SnackbarProvider maxSnack>
          MaxOps,        \* calls of enqueueSnackbar and closeSnackbar
          Distinct,      \* the app enqueues each key at most once
          Prevent,       \* <SnackbarProvider preventDuplicate>
          PersistKeys,   \* keys enqueued with persist: true
          AutoHide,      \* the provider has an autoHideDuration (not persist)
          CloseKey,      \* the app may call closeSnackbar(key)
          CloseAll,      \* the app may call closeSnackbar()
          Pointer,       \* the user may hover a snack
          WinFocus,      \* the window may lose and gain focus
          MaxUi,         \* hovers, leaves, blurs and focuses the user does
          CanUnmount,       \* the app may unmount the provider
          Fixes,         \* a set of the changes of the write-up
          MaxMounts, MaxTasks

None == "none"
All == "all"                \* the key of closeSnackbar() with no argument
Fix(f) == f \in Fixes

App == Element("App", NoProps)

World == [ops |-> 0, tz |-> [path |-> <<>>, gen |-> 0], mounted |-> FALSE,
          keyOf |-> [m \in 1..MaxOps |-> None],
          want |-> {}, exited |-> {}, rq |-> {},
          oc |-> [m \in 1..MaxOps |-> 0],
          pst |-> [snacks |-> <<>>, queue |-> <<>>],
          tm |-> {},          \* msgs whose autoHide timer runs
          lis |-> {},         \* msgs whose window focus and blur listeners are on
          hover |-> {},       \* msgs under the pointer
          win |-> TRUE,       \* the window has focus
          ui |-> 0, dup |-> FALSE, threw |-> FALSE, badDrop |-> FALSE, late |-> FALSE, fired |-> FALSE]

(***************************************************************************)
(* The provider's updaters: setState((state) => ...)                        *)
(***************************************************************************)
Range(s) == {s[i] : i \in DOMAIN s}
Closing(s) == ~s.open \/ s.rq
Process(v) ==                                                   \* processQueue :149
    IF v.queue = <<>> THEN v
    ELSE [snacks |-> Append(v.snacks, Head(v.queue)), queue |-> Tail(v.queue)]

DismissOldest(v) ==                                             \* handleDismissOldest :169
    IF \E i \in DOMAIN v.snacks : Closing(v.snacks[i]) THEN v
    ELSE LET pc == Cardinality({i \in DOMAIN v.snacks : v.snacks[i].open /\ v.snacks[i].persist})
             ignore == pc = MaxSnack
             idx == {i \in DOMAIN v.snacks : ~v.snacks[i].persist \/ ignore}
         IN IF idx = {} THEN v
            ELSE LET j == CHOOSE i \in idx : \A k \in idx : i <= k
                 IN [v EXCEPT !.snacks[j] =
                       IF @.entered THEN [@ EXCEPT !.open = FALSE]     \* open: false
                       ELSE [@ EXCEPT !.rq = TRUE]]                    \* requestClose

Display(v) ==                                                   \* handleDisplaySnack :133
    IF Len(v.snacks) >= MaxSnack THEN DismissOldest(v) ELSE Process(v)

Upd(fn, v, a) ==
    CASE fn = "enq" ->                                          \* enqueueSnackbar :99
           IF a.prevent /\ \E s \in Range(v.snacks) \cup Range(v.queue) : s.id = a.snack.id
           THEN v
           ELSE Display([v EXCEPT !.queue = Append(@, a.snack)])
      [] fn = "entered" ->                                      \* handleEnteredSnack :232
           [v EXCEPT !.snacks = [i \in DOMAIN @ |->
               IF @[i].id = a THEN [@[i] EXCEPT !.entered = TRUE] ELSE @[i]]]
      [] fn = "close1" ->                                       \* the fix: close this msg only
           [v EXCEPT !.snacks = [i \in DOMAIN @ |->
               IF @[i].msg = a THEN [@[i] EXCEPT !.open = FALSE] ELSE @[i]]]
      [] fn = "close" ->                                        \* handleCloseSnack :248
           LET all == a = All
           IN [snacks |-> [i \in DOMAIN v.snacks |->
                  IF all \/ v.snacks[i].id = a
                  THEN (IF v.snacks[i].entered THEN [v.snacks[i] EXCEPT !.open = FALSE]
                        ELSE [v.snacks[i] EXCEPT !.rq = TRUE])
                  ELSE v.snacks[i]],
               queue |-> IF Fix("all") /\ all THEN <<>>
                         ELSE SelectSeq(v.queue, LAMBDA s : s.id # a)]
      [] fn = "exited" ->                                       \* handleExitedSnack :287
           LET v1 == Process([v EXCEPT !.snacks =
                        SelectSeq(@, LAMBDA s : IF Fix("exit") THEN s.msg # a.msg ELSE s.id # a.id)])
           IN IF v1.queue = <<>> THEN v1 ELSE DismissOldest(v1)
      [] OTHER -> v


(***************************************************************************)
(* The render                                                               *)
(***************************************************************************)
ItemKey(m) == "s" \o ToString(m)

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(<<IF state.open THEN Element("Provider", NoProps) ELSE Hole>>, <<>>,
                  {<<"enq", k>> : k \in Keys} \cup
                  (IF CloseKey THEN {<<"close", k>> : k \in Keys} ELSE {}) \cup
                  (IF CloseAll THEN {<<"closeAll", All>>} ELSE {}) \cup
                  (IF WinFocus THEN {<<"winBlur", All>>, <<"winFocus", All>>} ELSE {}) \cup
                  (IF CanUnmount /\ state.open THEN {<<"unmount", All>>} ELSE {}))
      [] type = "Provider" ->
           Output([i \in DOMAIN state.st.snacks |->
                     KeyedElement("Item", ItemKey(state.st.snacks[i].msg),
                                  [snack |-> state.st.snacks[i]])],
                  <<>>,
                  {})
      [] OTHER ->
           LET s == props.snack
           IN Output(<<>>,
                <<EveryRender(LayoutEffect("sync", <<>>)),             \* this.props of the Transition
                  LayoutEffect("slide", <<s.open>>),                   \* Transition.tsx :90-111
                  PassiveEffect("auto", <<s.open, Fix("once") /\ s.rq>>),                 \* Snackbar.tsx :45
                  PassiveEffect("win", <<s.open>>),                    \* Snackbar.tsx :85
                  PassiveEffect("item", <<>>)>>,                       \* SnackbarItem.tsx :46
                (IF Pointer THEN {"enter", "leave"} ELSE {}) \cup
                (IF WinFocus THEN {"blur", "focus"} ELSE {}))

Hooks(type, props) ==
    CASE type = "App" -> [open |-> TRUE]
      [] type = "Provider" ->
           ClassState([st |-> [snacks |-> <<>>, queue |-> <<>>]],
                      {"componentDidMount", "componentDidUpdate", "componentWillUnmount"})
      [] OTHER -> [slide |-> "init", collapsed |-> TRUE]

(***************************************************************************)
(* Close notifications: onClose of the snack and of the provider            *)
(***************************************************************************)
Tick(w) == [w EXCEPT !.fired = ~@]
\* The library calls onClose for a snack it has called it for already: `dup`.
Notify(w, m) == [w EXCEPT !.oc[m] = @ + 1, !.dup = @ \/ w.oc[m] >= 1]
\* The app asked: closeSnackbar(key) calls onClose, however often it is called.
NotifyApp(w, m) == [w EXCEPT !.oc[m] = @ + 1]

\* The id that createChainedFunction appends to a callback's arguments: it
\* is skipped for a falsy id, so a callback of key 0 ("0") gets no key (index of
\* utils/createChainedFunction.ts, `if (snackbarId && ...)`).
Chained(k) == IF Fix("key0") THEN TRUE ELSE k # "0"

\* The Snackbar's autoHide timer is restarted: setAutoHideTimer (Snackbar.tsx :35)
Restart(w, m) ==
    Cancel(Result([w EXCEPT !.tm = @ \cup {m}], <<>>, <<Task("auto", m)>>), {Task("auto", m)})

Stop(w, m) ==
    IF m \in w.tm THEN Cancel(Nothing([w EXCEPT !.tm = @ \ {m}]), {Task("auto", m)})
    ELSE Nothing(w)

ItemAct(action, ctx, w) ==
    LET s == ctx.props.snack
        m == s.msg
        k == s.id
        eligible == AutoHide /\ ~s.persist
    IN CASE action = <<"setup", "sync">> ->
              Nothing([w EXCEPT !.rq = IF s.rq THEN @ \cup {m} ELSE @ \ {m}])
         [] action = <<"cleanup", "sync">> -> Nothing(w)
         [] action = <<"setup", "slide">> ->                  \* appear, then exit when in is false
              IF s.open
              THEN Result(w, <<Set(ctx.self, "slide", "entering")>>, <<Task("enter", m)>>)
              ELSE Result(w, <<Set(ctx.self, "slide", "exiting")>>, <<Task("exit", m)>>)
         [] action = <<"cleanup", "slide">> ->                \* cancelNextCallback
              Cancel(Nothing(w), {Task("enter", m), Task("exit", m)})
         [] action = <<"setup", "auto">> ->                   \* Snackbar.tsx :45-55
              IF s.open /\ eligible /\ ~(Fix("timer") /\ ~w.win) /\ ~(Fix("once") /\ s.rq) THEN Restart(w, m) ELSE Nothing(w)
         [] action = <<"cleanup", "auto">> -> Stop(w, m)
         [] action = <<"setup", "win">> ->                    \* Snackbar.tsx :85-95
              IF s.open /\ WinFocus THEN Nothing([w EXCEPT !.lis = @ \cup {m}]) ELSE Nothing(w)
         [] action = <<"cleanup", "win">> -> Nothing([w EXCEPT !.lis = @ \ {m}])
         [] action = <<"setup", "item">> -> Nothing(w)
         [] action = <<"cleanup", "item">> ->                 \* SnackbarItem.tsx :46: clearTimeout
              Cancel(Nothing(w), {Task("col", m), Task("cexit", m)})
         [] action = <<"task", "enter", m>> ->                \* Transition onEntered
              \* handleEnteredSnack, then handleEntered: asks to close if requestClose
              LET closes == m \in w.rq
                  w0 == Tick(w)
                  w1 == IF closes /\ ~Fix("once") THEN Notify(w0, m) ELSE w0
              IN IF ~Chained(k)
                 THEN Result([w0 EXCEPT !.threw = TRUE], <<Set(ctx.self, "slide", "entered")>>, <<>>)
                 ELSE Result(w1,
                        <<Set(ctx.self, "slide", "entered"), Update(w.tz, "st", "entered", k)>>
                        \o (IF ~closes THEN <<>>
                            ELSE IF Fix("once") THEN <<Update(w.tz, "st", "close1", m)>>
                            ELSE <<Update(w.tz, "st", "close", k)>>),
                        <<>>)
         [] action = <<"task", "exit", m>> ->                 \* Slide onExited: handleExitedScreen
              Result(Tick(w), <<Set(ctx.self, "slide", "exited")>>, <<Task("col", m)>>)
         [] action = <<"task", "col", m>> ->                  \* setCollapsed(col => !col)
              Result(Tick(w), <<Set(ctx.self, "collapsed", FALSE)>>, <<Task("cexit", m)>>)
         [] action = <<"task", "cexit", m>> ->                \* Collapse onExited: handleExitedSnack
              LET w1 == [Tick(w) EXCEPT !.exited = @ \cup {m}]
              IN IF ~Chained(k) THEN Nothing([w1 EXCEPT !.threw = TRUE])
                 ELSE Result(w1, <<Update(w.tz, "st", "exited", [id |-> k, msg |-> m])>>, <<>>)
         [] action = <<"task", "auto", m>> ->                 \* handleClose(null, "timeout", id)
              LET w1 == Notify([Tick(w) EXCEPT !.tm = @ \ {m}], m)
              IN Result(w1, <<Update(w.tz, "st", "close", k)>>, <<>>)
         [] action[1] = "event" /\ w.ui >= MaxUi -> Nothing(w)
         [] action = <<"event", "enter">> ->                  \* onMouseEnter: handlePause
              IF m \in w.hover THEN Nothing(w)                \* it is over the snack already
              ELSE Stop([w EXCEPT !.hover = @ \cup {m}, !.ui = @ + 1], m)
         [] action = <<"event", "leave">> ->                  \* onMouseLeave: handleResume
              LET w1 == [w EXCEPT !.hover = @ \ {m}, !.ui = @ + 1]
              IN IF m \notin w.hover THEN Nothing(w)          \* a leave follows an enter
                 ELSE IF eligible /\ ~(Fix("timer") /\ (~s.open \/ s.rq \/ ~w.win))
                 THEN Restart(w1, m) ELSE Nothing(w1)
         [] action = <<"event", "blur">> ->                   \* window blur: handlePause
              IF ~w.win \/ w.lis \ {m} # {} THEN Nothing(w)   \* blurred already; or two listeners (issue 40)
              ELSE IF m \in w.lis THEN Stop([w EXCEPT !.win = FALSE, !.ui = @ + 1], m)
                 ELSE Nothing([w EXCEPT !.win = FALSE, !.ui = @ + 1])
         [] action = <<"event", "focus">> ->                  \* window focus: handleResume
              LET w1 == [w EXCEPT !.win = TRUE, !.ui = @ + 1]
              IN IF w.win \/ w.lis \ {m} # {} THEN Nothing(w)  \* a focus follows a blur; two listeners (issue 40)
                 ELSE IF m \in w.lis /\ eligible /\ ~(Fix("timer") /\ (m \in w.hover \/ s.rq))
                 THEN Restart(w1, m) ELSE Nothing(w1)

ProviderAct(action, ctx, w) ==
    \* this.state is read by closeSnackbar from outside: pst mirrors it after each commit.
    CASE action = <<"componentDidMount">> ->
           Nothing([w EXCEPT !.tz = ctx.self, !.mounted = TRUE, !.pst = ctx.state.st])
      [] action[1] = "componentDidUpdate" -> Nothing([w EXCEPT !.pst = ctx.state.st])
      [] action = <<"componentWillUnmount">> -> Nothing([w EXCEPT !.mounted = FALSE])

AppAct(action, ctx, w) ==
    LET n == w.ops + 1
        pst == w.pst
        stored == Range(pst.snacks) \cup Range(pst.queue)
    IN CASE action[1] = "event" /\ action[2][1] = "enq" ->
              \* enqueueSnackbar(msg, {key}) :99
              LET k == action[2][2]
                  sn == [id |-> k, msg |-> n, open |-> TRUE, entered |-> FALSE, rq |-> FALSE,
                         persist |-> k \in PersistKeys]
                  same == {s \in stored : s.id = k}
                  dup == Prevent /\ same # {}
                  live == {s \in same : ~Closing(s)}
                  droppedForClosing == dup /\ live = {} /\ ~Fix("prevent")
                  skip == Prevent /\ same # {} /\ (Fix("prevent") => live # {})
                  w1 == [w EXCEPT !.ops = n, !.keyOf[n] = k,
                                  !.want = IF skip THEN @ ELSE @ \cup {n},
                                  !.badDrop = @ \/ droppedForClosing]
              IN IF w.ops >= MaxOps \/ ~w.mounted \/ (Distinct /\ \E i \in 1..MaxOps : w.keyOf[i] = k)
                 THEN Nothing(w)
                 ELSE Result(w1, <<Update(w.tz, "st", "enq",
                                   [snack |-> sn,
                                    prevent |-> Prevent /\ ~(Fix("prevent") /\ live = {})])>>, <<>>)
         [] action[1] = "event" /\ action[2][1] = "close" ->
              \* closeSnackbar(key) :270: onClose of the snack, then handleCloseSnack
              LET k == action[2][2]
                  hit == {s \in Range(pst.snacks) : s.id = k}
                  first == CHOOSE s \in hit : TRUE
                  w1 == [w EXCEPT !.ops = n,
                                  !.want = {m \in @ : w.keyOf[m] # k \/ m >= n},
                                  !.late = @ \/ (~w.mounted /\ hit # {})]
                  w2 == IF hit = {} THEN w1 ELSE NotifyApp(w1, first.msg)
              IN IF w.ops >= MaxOps \/ (Fix("unmount") /\ ~w.mounted) THEN Nothing(w)
                 ELSE Result(w2, <<Update(w.tz, "st", "close", k)>>, <<>>)
         [] action = <<"event", <<"closeAll", All>>>> ->
              IF w.ops >= MaxOps THEN Nothing(w)
              ELSE Result([w EXCEPT !.ops = n, !.want = {}], <<Update(w.tz, "st", "close", All)>>, <<>>)
         [] action = <<"event", <<"winBlur", All>>>> ->       \* the window loses focus, no snack listens
              IF w.lis # {} \/ ~w.win \/ w.ui >= MaxUi THEN Nothing(w)
              ELSE Nothing([w EXCEPT !.win = FALSE, !.ui = @ + 1])
         [] action = <<"event", <<"winFocus", All>>>> ->
              IF w.lis # {} \/ w.win \/ w.ui >= MaxUi THEN Nothing(w)
              ELSE Nothing([w EXCEPT !.win = TRUE, !.ui = @ + 1])
         [] action = <<"event", <<"unmount", All>>>> -> Result(w, <<Set(ctx.self, "open", FALSE)>>, <<>>)

Act(type, action, ctx, w) ==
    CASE type = "App" -> AppAct(action, ctx, w)
      [] type = "Provider" -> ProviderAct(action, ctx, w)
      [] OTHER -> ItemAct(action, ctx, w)

(***************************************************************************)
(* What must always be true                                                 *)
(***************************************************************************)
Providers == Instances("Provider")
Items == Instances("Item")
StoredMsgs ==
    UNION {{s.msg : s \in Range(StateOf(p).st.snacks)} \cup {s.msg : s \in Range(StateOf(p).st.queue)}
           : p \in Providers}

\* A snack the app enqueued and did not close stays in the provider's state until
\* its own exit has finished: it is not dropped by another snack's exit.
NoLostSnack ==
    (Quiescent /\ Providers # {}) =>
        \A m \in world.want : (m \notin world.exited) => m \in StoredMsgs

\* The library does not call onClose again for a snack it told the app about
\* (a timeout, a close request that the Slide finishes, a pointer that leaves).
OneCloseCall == ~world.dup

\* No callback of the library throws.
NoThrow == ~world.threw

\* preventDuplicate drops an enqueue only for a snack that stays on screen.
NoDropForClosing == ~world.badDrop

\* After closeSnackbar() nothing the app closed is left in the queue.
CloseAllEmptiesQueue ==
    (Quiescent /\ Providers # {}) =>
        \A p \in Providers : \A s \in Range(StateOf(p).st.queue) : s.msg \in world.want

\* Once everything is settled, nothing waits in the queue.
QueueDrains ==
    (Quiescent /\ tasks = <<>> /\ Providers # {}) =>
        \A p \in Providers : StateOf(p).st.queue = <<>>

\* The autoHide timer of an open snack runs exactly when the pointer is not over it
\* and the window has focus.
TimerFollowsUser ==
    Quiescent =>
        \A p \in Items :
            LET s == PropsOf(p).snack
            IN (s.open /\ ~s.rq /\ AutoHide /\ ~s.persist /\ s.msg \in world.lis) =>
                  ((s.msg \in world.tm) = (s.msg \notin world.hover /\ world.win))

\* The app is not told about a close after the provider is gone.
NoCallbackAfterUnmount == ~world.late

Small == Bounded(MaxMounts, MaxTasks)

\* A timer is a task of its own: it fires when React has nothing left to do.
TasksWait == world'.fired # world.fired => Quiescent

\* The user's pointer and window events come when React has finished (issue 87):
\* the milliseconds between a setState and its render are not explored.
UiWaits == world'.ui # world.ui => Quiescent
Waits == TasksWait /\ UiWaits

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state, tree[p].el.props>> : p \in DOMAIN tree},
     tasks |-> [n \in DOMAIN tasks |-> <<tasks[n].name, tasks[n].arg>>],
     world |-> [want |-> world.want, exited |-> world.exited, oc |-> world.oc, tm |-> world.tm,
                hover |-> world.hover, win |-> world.win, threw |-> world.threw],
     log |-> log]
=============================================================================
