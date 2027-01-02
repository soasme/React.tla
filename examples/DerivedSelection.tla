------------------------ MODULE DerivedSelection ----------------------------
(***************************************************************************)
(* A component that resets a selection when props.page changes by calling  *)
(* setState during render (`if (page !== prevPage) { setPrevPage(page);    *)
(* setSelected(0); return null }`).                                        *)
(*                                                                         *)
(* When Fixed = FALSE, a transition update queued on page 1 can commit     *)
(* after a sync switch to page 2 has already updated prevPage to 2: the    *)
(* transition rebases selected back to 1 while prevPage already equals     *)
(* props.page, leaving a stale selection from page 1 on page 2.            *)
(*                                                                         *)
(* When Fixed = TRUE, Render also resets selected when it does not match   *)
(* props.page, so SelectionMatchesPage holds in every reachable state.     *)
(***************************************************************************)
EXTENDS React

CONSTANT Fixed

App == Element("App", NoProps)
World == [none |-> 0]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(<<Element("Picker", [page |-> state.page])>>,
                  <<>>,
                  IF state.page = 1 THEN {"next"} ELSE {})
      [] type = "Picker" ->
           IF props.page # state.prevPage
              \/ (Fixed /\ state.selected # 0 /\ state.selected # props.page)
           THEN Rerender(<<Set(Self, "prevPage", props.page),
                           Set(Self, "selected", 0)>>)
           ELSE Output(<<>>, <<>>, IF state.selected = 0 THEN {"pick"} ELSE {})

Hooks(type, props) ==
    CASE type = "App" -> [page |-> 1]
      [] type = "Picker" -> [prevPage |-> props.page, selected |-> 0]

Act(type, action, ctx, w) ==
    CASE type = "App" /\ action = <<"event", "next">> ->
           Result(w, <<Set(ctx.self, "page", 2)>>, <<>>)
      [] type = "Picker" /\ action = <<"event", "pick">> ->
           Result(w, <<Transition(Set(ctx.self, "selected", ctx.props.page))>>, <<>>)
      [] OTHER -> Nothing(w)

SelectionMatchesPage ==
    Quiescent =>
        \A p \in Instances("Picker") :
            StateOf(p).selected = 0 \/ StateOf(p).selected = PropsOf(p).page
=============================================================================
