-------------------------- MODULE UseEventListener --------------------------
(***************************************************************************)
(* useEventListener of usehooks-ts 3.1.1 (src/useEventListener/             *)
(* useEventListener.ts) with an element ref, as its documentation shows:   *)
(*                                                                          *)
(*   const ref = useRef(null);                                              *)
(*   useEventListener('click', onClick, ref);                               *)
(*   return open && <div ref={ref}>...</div>;                               *)
(*                                                                          *)
(* The hook's effect, with `element` the ref object:                        *)
(*   useEffect(() => {                                                      *)
(*     const targetElement = element?.current ?? window                     *)
(*     targetElement.addEventListener(eventName, listener, options)         *)
(*     return () => targetElement.removeEventListener(...)                  *)
(*   }, [eventName, element, options])                                      *)
(*                                                                          *)
(* The ref object is the same on every render, so the effect does not run   *)
(* again when the <div> appears, goes or is replaced. `ref.current` is      *)
(* `refEl` (each time the <div> is shown it is the next one) and the       *)
(* listener's target is `target` in the world. The ref is the callback of   *)
(* Host. The <div> is shown and hidden up to three times.                   *)
(*                                                                          *)
(* Fixed = TRUE re-subscribes when the element changes, and never falls     *)
(* back to window when a ref was given. Not modelled: the event's options,  *)
(* other element types, several listeners.                                  *)
(***************************************************************************)
EXTENDS React

CONSTANT Fixed, StartOpen   \* StartOpen: the <div> is there on the first render

App == Element("Panel", NoProps)

World == [refEl |-> 0,            \* ref.current: 0 for none, else the number of the <div>
          opens |-> IF StartOpen THEN 1 ELSE 0,   \* times the <div> was shown; its number
          toggles |-> 0,          \* bound on the clicks of "toggle"
          target |-> 0,           \* the listener's target: 0 none, -1 window, else a <div>
          handled |-> 0,          \* times the handler ran
          wrong |-> 0]            \* ... for a click that was not on the listener's <div>

View(type, props, state, w) ==
    Output(<<IF state.open
             THEN Host(RefCallback("el", <<>>), <<>>)
             ELSE Hole>>,
           \* the element's attach (a layout phase) comes before this passive effect
           <<PassiveEffect("listen", <<"click", IF Fixed THEN state.open ELSE 0>>)>>,
           {"toggle", "clickInside", "clickOutside"})

Hooks(type, props) == [open |-> StartOpen]

Act(type, action, ctx, w) ==
    CASE action = <<"event", "toggle">> ->
           IF w.toggles >= 3 THEN Nothing(w)
           ELSE Result([w EXCEPT !.toggles = @ + 1,
                                !.opens = IF ctx.state.open THEN @ ELSE @ + 1],
                       <<Set(ctx.self, "open", ~ctx.state.open)>>, <<>>)
      [] action = <<"setup", "el">> ->
           Nothing([w EXCEPT !.refEl = w.opens])   \* StrictMode attaches the same <div> again
      [] action = <<"cleanup", "el">> -> Nothing([w EXCEPT !.refEl = 0])
      [] action = <<"setup", "listen">> ->
           \* element?.current ?? window
           Nothing([w EXCEPT !.target =
                      IF w.refEl > 0 THEN w.refEl ELSE IF Fixed THEN 0 ELSE -1])
      [] action = <<"cleanup", "listen">> -> Nothing([w EXCEPT !.target = 0])
      \* a click on the <div> on screen: heard by a listener on it or on the window
      [] action = <<"event", "clickInside">> ->
           IF w.refEl > 0 /\ w.handled < 2 /\ w.target \in {w.refEl, -1}
           THEN Nothing([w EXCEPT !.handled = @ + 1])
           ELSE Nothing(w)
      \* a click anywhere else: heard only by a listener on the window
      [] action = <<"event", "clickOutside">> ->
           IF w.handled < 2 /\ w.target = -1
           THEN Nothing([w EXCEPT !.handled = @ + 1, !.wrong = @ + 1])
           ELSE Nothing(w)

\* A listener given an element hears that element and nothing else.
NeverHearsTheWindow == world.wrong = 0

\* While the element is on screen, the listener is on it.
FollowsTheElement ==
    Quiescent => (world.refEl > 0 => world.target = world.refEl)

Small == Bounded(3, 0)

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     world |-> world,
     log |-> log]
=============================================================================
