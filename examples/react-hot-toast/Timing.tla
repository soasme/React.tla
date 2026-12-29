------------------------------- MODULE Timing ------------------------------
(* One toaster, the pause on hover, and toasts that reuse an id.           *)
EXTENDS ToastStore

App == Element("App", NoProps)
World == World0

View(type, props, state, w) ==
    IF type = "Toaster" THEN ToasterView(props, state, w, {"enter", "leave"})
    ELSE IF type = "Wrapper" THEN WrapperView(props)
    ELSE Output(<<Element("Toaster", [tid |-> "default", boot |-> Missing])>>,
                <<>>, {"first", "second", "dismiss", "request"})

Hooks(type, props) == IF type = "Toaster" THEN ToasterState(props) ELSE [none |-> 0]

Act(type, action, ctx, w) ==
    IF type = "Wrapper" THEN WrapperDo(action, ctx, w)
    ELSE IF type = "Toaster" THEN
        IF action[1] = "event"
        THEN LET shown == Memory(w, "default").toasts
                 can == IF action[2] = "enter"
                        THEN ~w.over /\ \E i \in DOMAIN shown : shown[i].visible
                        ELSE w.over
             IN IF w.clicks = 4 \/ ~can THEN Nothing(w)
                ELSE ToasterDo(action, ctx, [w EXCEPT !.clicks = @ + 1,
                                                      !.over = action[2] = "enter"])
        ELSE ToasterDo(action, ctx, w)
    \* A request resolves and shows x, outside any event handler.
    ELSE IF action[1] = "task" THEN Done(Show(Acc(ctx.self, w), "x", "blank", "", "", 0))
    ELSE IF w.clicks = 4 THEN Nothing(w)
    ELSE LET a == Acc(ctx.self, [w EXCEPT !.clicks = @ + 1])
         IN CASE action = <<"event", "first">> -> Done(Show(a, "x", "blank", "", "", 0))
              [] action = <<"event", "second">> -> Done(Show(a, "y", "blank", "", "", 0))
              [] action = <<"event", "dismiss">> -> Done(Dismiss(a, "x", ""))
              [] action = <<"event", "request">> ->
                   Done([a EXCEPT !.tasks = <<Task("response", 0)>>])

\* A toast's time is extended only by the time it spent paused.
PausedOnlyWhileShown ==
    \A t \in DOMAIN world.store :
        \A i \in DOMAIN world.store[t].toasts :
            world.store[t].toasts[i].paused <= world.hovered[world.store[t].toasts[i].id]

\* The removal timer never takes away a toast that is showing.
NeverRemovesVisible == ~world.removedVisible

Brief ==
    [clicks |-> world.clicks, now |-> world.now, pending |-> Len(tasks),
     hovered |-> world.hovered,
     store |-> [t \in DOMAIN world.store |->
                  <<world.store[t].pausedAt,
                    [i \in DOMAIN world.store[t].toasts |->
                       [id |-> world.store[t].toasts[i].id,
                        visible |-> world.store[t].toasts[i].visible,
                        created |-> world.store[t].toasts[i].created,
                        extra |-> world.store[t].toasts[i].paused]]>>],
     removedVisible |-> world.removedVisible]
=============================================================================
