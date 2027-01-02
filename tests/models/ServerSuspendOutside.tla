------------------------ MODULE ServerSuspendOutside ------------------------
\* A component that suspends outside Suspense during server rendering:
\* the check must fail.
EXTENDS React

App == Hydrate([ready |-> FALSE], Element("App", NoProps))
World == [ready |-> TRUE]
View(type, props, state, w) ==
    IF w.ready THEN Output(<<>>, <<>>, {}) ELSE Suspend
Hooks(type, props) == [none |-> 0]
Act(type, action, ctx, w) == Nothing(w)
=============================================================================
