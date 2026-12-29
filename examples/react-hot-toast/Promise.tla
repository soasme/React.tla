------------------------------ MODULE Promise ------------------------------
(* toast.promise with options for the loading toast only.                  *)
EXTENDS ToastStore

App == Element("App", NoProps)
World == World0

View(type, props, state, w) ==
    IF type = "Toaster" THEN ToasterView(props, state, w, {})
    ELSE IF type = "Wrapper" THEN WrapperView(props)
    ELSE Output(<<Element("Toaster", [tid |-> "default", boot |-> Missing])>>,
                <<>>, {"save"})

Hooks(type, props) == IF type = "Toaster" THEN ToasterState(props) ELSE [none |-> 0]

\* toast.promise(save(), msgs, { loading: { icon: "hourglass" } })
Act(type, action, ctx, w) ==
    IF type = "Toaster" THEN ToasterDo(action, ctx, w)
    ELSE IF type = "Wrapper" THEN WrapperDo(action, ctx, w)
    ELSE IF action = <<"event", "save">> THEN
        IF w.clicks = 1 THEN Nothing(w)
        ELSE LET b == Show(Acc(ctx.self, [w EXCEPT !.clicks = 1]),
                           "p", "loading", "", "hourglass", 0)
             IN Done([b EXCEPT !.tasks = <<Task("resolved", 0)>>])
    ELSE Done(Show(Acc(ctx.self, w), "p", "success", "", "", 0))

\* The success toast has the success icon, not the one asked for loading.
SuccessHasItsOwnIcon ==
    \A t \in DOMAIN world.store :
        \A i \in DOMAIN world.store[t].toasts :
            LET x == world.store[t].toasts[i] IN x.type = "success" => x.icon = ""

Brief ==
    [clicks |-> world.clicks, pending |-> Len(tasks),
     store |-> [t \in DOMAIN world.store |->
                  [i \in DOMAIN world.store[t].toasts |->
                     <<world.store[t].toasts[i].type, world.store[t].toasts[i].icon>>]]]
=============================================================================
