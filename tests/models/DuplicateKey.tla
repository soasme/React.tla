---------------------------- MODULE DuplicateKey ----------------------------
(* Two siblings with one key fail the check with a message. *)
EXTENDS React

App == Element("App", NoProps)
View(type, props, state, world) ==
    IF type = "App"
    THEN Output(<<KeyedElement("Item", "a", NoProps), KeyedElement("Item", "a", NoProps)>>,
                <<>>, {})
    ELSE Output(<<>>, <<>>, {})
Hooks(type, props) == [none |-> TRUE]
Act(type, action, ctx, world) == Nothing(world)
=============================================================================
