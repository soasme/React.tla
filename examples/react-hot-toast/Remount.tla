------------------------------ MODULE Remount ------------------------------
(* A <Toaster/> that is unmounted and mounted again, as on a route change. *)
EXTENDS ToastStore

App == Element("App", NoProps)
World == World0

View(type, props, state, w) ==
    IF type = "Toaster" THEN ToasterView(props, state, w, {})
    ELSE IF type = "Wrapper" THEN WrapperView(props)
    ELSE Output(<<IF state.open
                  THEN Element("Toaster", [tid |-> "default", boot |-> state.boot])
                  ELSE Hole>>,
                <<>>, {"toggle", "show", "dismiss"})

Hooks(type, props) ==
    IF type = "Toaster" THEN ToasterState(props)
    ELSE IF type = "Wrapper" THEN [none |-> 0]
    ELSE [open |-> TRUE, boot |-> Missing]

Act(type, action, ctx, w) ==
    IF type = "Toaster" THEN ToasterDo(action, ctx, w)
    ELSE IF type = "Wrapper" THEN WrapperDo(action, ctx, w)
    ELSE IF w.clicks = 5 THEN Nothing(w)
    ELSE LET a == Acc(ctx.self, [w EXCEPT !.clicks = @ + 1])
         IN CASE action = <<"event", "toggle">> ->
                   Done([a EXCEPT !.ups = <<Set(ctx.self, "open", ~ctx.state.open),
                                 Set(ctx.self, "boot", Memory(w, "default"))>>])
              [] action = <<"event", "show">> -> Done(Show(a, "x", "blank", "", "", 0))
              [] action = <<"event", "dismiss">> -> Done(Dismiss(a, "x", ""))

NeverRemovesVisible == ~world.removedVisible

Brief ==
    [clicks |-> world.clicks, now |-> world.now,
     mountedToasters |-> Cardinality(Toasters), pending |-> Len(tasks),
     store |-> [t \in DOMAIN world.store |->
                  [i \in DOMAIN world.store[t].toasts |->
                     <<world.store[t].toasts[i].id, world.store[t].toasts[i].visible>>]],
     removedVisible |-> world.removedVisible]
=============================================================================
