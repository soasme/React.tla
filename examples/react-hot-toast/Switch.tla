------------------------------- MODULE Switch ------------------------------
(* <Toaster toasterId={tid}/> whose toasterId prop changes.                *)
EXTENDS ToastStore

CONSTANT Start_      \* "mounted": there from the start; "late": opened by a click

App == Element("App", NoProps)
World == World0

View(type, props, state, w) ==
    IF type = "Toaster" THEN ToasterView(props, state, w, {})
    ELSE IF type = "Wrapper" THEN WrapperView(props)
    ELSE Output(<<IF state.open
                  THEN Element("Toaster", [tid |-> state.tid, boot |-> state.boot])
                  ELSE Hole>>,
                <<>>, {"open", "switch", "toast", "dismiss"})

Hooks(type, props) ==
    IF type = "Toaster" THEN ToasterState(props)
    ELSE IF type = "Wrapper" THEN [none |-> 0]
    ELSE [open |-> Start_ = "mounted", tid |-> "a", boot |-> Missing]

Other(tid) == IF tid = "a" THEN "b" ELSE "a"

Act(type, action, ctx, w) ==
    IF type = "Toaster" THEN ToasterDo(action, ctx, w)
    ELSE IF type = "Wrapper" THEN WrapperDo(action, ctx, w)
    ELSE IF w.clicks = 3 THEN Nothing(w)
    ELSE LET a == Acc(ctx.self, [w EXCEPT !.clicks = @ + 1])
             tid == ctx.state.tid
         IN CASE action = <<"event", "open">> ->
                   IF ctx.state.open THEN Nothing(w)
                   ELSE Done([a EXCEPT !.ups = <<Set(ctx.self, "open", TRUE),
                                 Set(ctx.self, "boot", Memory(w, tid))>>])
              [] action = <<"event", "switch">> ->
                   Done([a EXCEPT !.ups = <<Set(ctx.self, "tid", Other(tid))>>])
              [] action = <<"event", "toast">> ->
                   Done(Show(a, "t" \o tid, "loading", tid, "", 0))
              [] action = <<"event", "dismiss">> ->
                   Done(Dismiss(a, "t" \o tid, tid))

\* A Toaster shows the toasts of its toasterId.
ShowsItsToaster ==
    Settled => \A p \in Toasters :
        StateOf(p).snap.toasts = Memory(world, PropsOf(p).tid).toasts

\* A dismissed toast is removed from the toaster that shows it.
DismissedIsRemoved ==
    Settled => \A p \in Toasters :
        LET s == Memory(world, PropsOf(p).tid)
        IN \A i \in DOMAIN s.toasts : ~s.toasts[i].dismissed

NeverCrashes == status # "unmounted"

Brief ==
    [clicks |-> world.clicks, pending |-> Len(tasks),
     toasterId |-> {PropsOf(p).tid : p \in Toasters},
     shown |-> {[i \in DOMAIN StateOf(p).snap.toasts |->
                   <<StateOf(p).snap.toasts[i].id, StateOf(p).snap.toasts[i].visible>>]
                : p \in Toasters},
     store |-> [t \in DOMAIN world.store |->
                  [i \in DOMAIN world.store[t].toasts |->
                     <<world.store[t].toasts[i].id, world.store[t].toasts[i].visible>>]],
     mounted |-> status]
=============================================================================
