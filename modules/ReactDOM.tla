----------------------------- MODULE ReactDOM ------------------------------
(***************************************************************************)
(* Browser pointer and focus transitions for Env (#131).                   *)
(*                                                                         *)
(* Keep `dom |-> InitDom` in InitialWorld. Target names use one kind per   *)
(* event name (e.g. strings such as "ref", "flt", "gap"); NoTarget stands  *)
(* for nothing under the pointer or focused.                               *)
(*                                                                         *)
(* Ordering rules matched against browsers:                                *)
(*  - PointerMove: mouseleave (old, if mounted) -> mouseenter (new, if     *)
(*    mounted) -> mousemove (document). relatedTarget points at the other  *)
(*    mounted element during leave/enter and clears to NoTarget before     *)
(*    mousemove.                                                           *)
(*  - PointerLeave: mouseleave (old, if mounted), no enter, no mousemove.  *)
(*  - FocusMove: blur (old, if mounted) runs with activeElement = NoTarget *)
(*    and relatedTarget = nextTarget; then activeElement becomes           *)
(*    nextTarget for focus (new, if mounted); then relatedTarget clears.   *)
(*  - DomPrune: clears stale pointer/activeElement to NoTarget with no     *)
(*    leave or blur event when an element has been removed.                *)
(***************************************************************************)
EXTENDS ReactElements

NoTarget == "$none"

InitDom ==
    [pointer |-> NoTarget, activeElement |-> NoTarget, relatedTarget |-> NoTarget]

\* Pure event sequence without updating world.dom.
PointerUpdates(from, to, mounted) ==
    (IF from \in mounted /\ from # to THEN <<DispatchEventOn(from, "mouseleave")>> ELSE <<>>)
    \o (IF to \in mounted /\ to # from THEN <<DispatchEventOn(to, "mouseenter")>> ELSE <<>>)
    \o <<DispatchEvent("mousemove")>>

\* Move the pointer to `to` (which may be a gap place not in `mounted`).
PointerMove(w, to, mounted) ==
    LET from == w.dom.pointer
        leave == from \in mounted /\ from # to
        enter == to \in mounted /\ to # from
        leaveDom == [pointer |-> to, activeElement |-> w.dom.activeElement,
                     relatedTarget |-> IF to \in mounted THEN to ELSE NoTarget]
        enterDom == [pointer |-> to, activeElement |-> w.dom.activeElement,
                     relatedTarget |-> IF from \in mounted THEN from ELSE NoTarget]
        moveDom == [pointer |-> to, activeElement |-> w.dom.activeElement,
                    relatedTarget |-> NoTarget]
        updates ==
            (IF leave THEN <<SetWorld([dom |-> leaveDom]),
                             DispatchEventOn(from, "mouseleave")>> ELSE <<>>)
            \o (IF enter THEN <<SetWorld([dom |-> enterDom]),
                                DispatchEventOn(to, "mouseenter")>> ELSE <<>>)
            \o <<SetWorld([dom |-> moveDom]), DispatchEvent("mousemove")>>
    IN Result(w, updates, <<>>)

\* Move the pointer out of the window: leave only, no enter, no mousemove.
PointerLeave(w, mounted) ==
    LET from == w.dom.pointer
        leaveDom == [pointer |-> NoTarget, activeElement |-> w.dom.activeElement,
                     relatedTarget |-> NoTarget]
    IN Result([w EXCEPT !.dom = leaveDom],
              IF from \in mounted THEN <<DispatchEventOn(from, "mouseleave")>> ELSE <<>>,
              <<>>)

\* Move focus to `to` (or NoTarget when unmounted or blurred away).
\* During blur, activeElement is NoTarget (not `to` yet) and relatedTarget
\* is the next focused mounted target.
FocusMove(w, to, mounted) ==
    LET from == w.dom.activeElement
        nextTarget == IF to \in mounted THEN to ELSE NoTarget
        blur == from \in mounted /\ from # nextTarget
        focus == nextTarget \in mounted /\ from # nextTarget
        blurDom == [pointer |-> w.dom.pointer, activeElement |-> NoTarget,
                    relatedTarget |-> nextTarget]
        focusDom == [pointer |-> w.dom.pointer, activeElement |-> nextTarget,
                     relatedTarget |-> IF from \in mounted THEN from ELSE NoTarget]
        settledDom == [pointer |-> w.dom.pointer, activeElement |-> nextTarget,
                       relatedTarget |-> NoTarget]
        updates ==
            (IF blur THEN <<SetWorld([dom |-> blurDom]),
                            DispatchEventOn(from, "blur")>> ELSE <<>>)
            \o (IF focus THEN <<SetWorld([dom |-> focusDom]),
                                DispatchEventOn(nextTarget, "focus")>> ELSE <<>>)
            \o <<SetWorld([dom |-> settledDom])>>
    IN Result(w, updates, <<>>)

\* Clear stale pointer or activeElement after elements are removed, with no
\* leave or blur event.
DomPrune(w, places, mounted) ==
    LET p == IF w.dom.pointer \in places \cup {NoTarget} THEN w.dom.pointer ELSE NoTarget
        a == IF w.dom.activeElement \in mounted \cup {NoTarget} THEN w.dom.activeElement ELSE NoTarget
    IN IF p = w.dom.pointer /\ a = w.dom.activeElement THEN {}
       ELSE {Nothing([w EXCEPT !.dom = [pointer |-> p, activeElement |-> a,
                                        relatedTarget |-> NoTarget]])}

\* Convenience sets for Env(world).
PointerTransitions(w, places, mounted) ==
    {PointerMove(w, to, mounted) : to \in places \ {w.dom.pointer}}
    \cup IF w.dom.pointer # NoTarget THEN {PointerLeave(w, mounted)} ELSE {}

FocusTransitions(w, targets, mounted) ==
    {FocusMove(w, to, mounted) :
        to \in {t \in targets \cap mounted : t # w.dom.activeElement}
               \cup (IF w.dom.activeElement # NoTarget THEN {NoTarget} ELSE {})}
=============================================================================
