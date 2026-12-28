---- MODULE StaleSearchFixed_TTrace_1798484117 ----
EXTENDS Sequences, TLCExt, Toolbox, Naturals, TLC, StaleSearchFixed

_expression ==
    LET StaleSearchFixed_TEExpression == INSTANCE StaleSearchFixed_TEExpression
    IN StaleSearchFixed_TEExpression!expression
----

_trace ==
    LET StaleSearchFixed_TETrace == INSTANCE StaleSearchFixed_TETrace
    IN StaleSearchFixed_TETrace!trace
----

_inv ==
    ~(
        TLCGet("level") = Len(_TETrace)
        /\
        gens = ((<<[i |-> 1, k |-> ""]>> :> 1))
        /\
        world = ([stale |-> {1}])
        /\
        blocked = (FALSE)
        /\
        log = (<<[e |-> "render", k |-> "", c |-> "Search"], [e |-> "render", k |-> "", c |-> "Search"], [e |-> "P+", k |-> "", id |-> "fetch", c |-> "Search", d |-> <<1>>], [e |-> "P-", k |-> "", id |-> "fetch", c |-> "Search", d |-> <<1>>], [e |-> "P+", k |-> "", id |-> "fetch", c |-> "Search", d |-> <<1>>]>>)
        /\
        flushNow = (FALSE)
        /\
        tree = ((<<[i |-> 1, k |-> ""]>> :> [type |-> "Search", state |-> [query |-> 1, results |-> 0], hidden |-> FALSE, q |-> <<>>, showing |-> "content", events |-> {"next"}, gen |-> 1, el |-> [type |-> "Search", props |-> [none |-> TRUE], key |-> "", memo |-> FALSE, fallback |-> <<>>, children |-> <<>>], key |-> "", fallback |-> <<>>, base |-> [query |-> 1, results |-> 0], kids |-> <<>>, fx |-> <<[ctx |-> [props |-> [none |-> TRUE], state |-> [query |-> 1, results |-> 0], self |-> [path |-> <<[i |-> 1, k |-> ""]>>, gen |-> 1]], kind |-> "passive", id |-> "fetch", deps |-> <<1>>, old |-> [props |-> [none |-> TRUE], state |-> [query |-> 1, results |-> 0], self |-> [path |-> <<[i |-> 1, k |-> ""]>>, gen |-> 1]], go |-> FALSE, oldDeps |-> <<1>>]>>, fresh |-> FALSE, reattach |-> FALSE, alt |-> FALSE, content |-> <<>>]))
        /\
        passive = (<<>>)
        /\
        tasks = (<<>>)
        /\
        status = ("mounted")
    )
----

_init ==
    /\ blocked = _TETrace[1].blocked
    /\ tasks = _TETrace[1].tasks
    /\ log = _TETrace[1].log
    /\ passive = _TETrace[1].passive
    /\ gens = _TETrace[1].gens
    /\ tree = _TETrace[1].tree
    /\ flushNow = _TETrace[1].flushNow
    /\ world = _TETrace[1].world
    /\ status = _TETrace[1].status
----

_next ==
    /\ \E i,j \in DOMAIN _TETrace:
        /\ \/ /\ j = i + 1
              /\ i = TLCGet("level")
        /\ blocked  = _TETrace[i].blocked
        /\ blocked' = _TETrace[j].blocked
        /\ tasks  = _TETrace[i].tasks
        /\ tasks' = _TETrace[j].tasks
        /\ log  = _TETrace[i].log
        /\ log' = _TETrace[j].log
        /\ passive  = _TETrace[i].passive
        /\ passive' = _TETrace[j].passive
        /\ gens  = _TETrace[i].gens
        /\ gens' = _TETrace[j].gens
        /\ tree  = _TETrace[i].tree
        /\ tree' = _TETrace[j].tree
        /\ flushNow  = _TETrace[i].flushNow
        /\ flushNow' = _TETrace[j].flushNow
        /\ world  = _TETrace[i].world
        /\ world' = _TETrace[j].world
        /\ status  = _TETrace[i].status
        /\ status' = _TETrace[j].status

\* Uncomment the ASSUME below to write the states of the error trace
\* to the given file in Json format. Note that you can pass any tuple
\* to `JsonSerialize`. For example, a sub-sequence of _TETrace.
    \* ASSUME
    \*     LET J == INSTANCE Json
    \*         IN J!JsonSerialize("StaleSearchFixed_TTrace_1798484117.json", _TETrace)

=============================================================================

 Note that you can extract this module `StaleSearchFixed_TEExpression`
  to a dedicated file to reuse `expression` (the module in the 
  dedicated `StaleSearchFixed_TEExpression.tla` file takes precedence 
  over the module `StaleSearchFixed_TEExpression` below).

---- MODULE StaleSearchFixed_TEExpression ----
EXTENDS Sequences, TLCExt, Toolbox, Naturals, TLC, StaleSearchFixed

expression == 
    [
        \* To hide variables of the `StaleSearchFixed` spec from the error trace,
        \* remove the variables below.  The trace will be written in the order
        \* of the fields of this record.
        blocked |-> blocked
        ,tasks |-> tasks
        ,log |-> log
        ,passive |-> passive
        ,gens |-> gens
        ,tree |-> tree
        ,flushNow |-> flushNow
        ,world |-> world
        ,status |-> status
        
        \* Put additional constant-, state-, and action-level expressions here:
        \* ,_stateNumber |-> _TEPosition
        \* ,_blockedUnchanged |-> blocked = blocked'
        
        \* Format the `blocked` variable as Json value.
        \* ,_blockedJson |->
        \*     LET J == INSTANCE Json
        \*     IN J!ToJson(blocked)
        
        \* Lastly, you may build expressions over arbitrary sets of states by
        \* leveraging the _TETrace operator.  For example, this is how to
        \* count the number of times a spec variable changed up to the current
        \* state in the trace.
        \* ,_blockedModCount |->
        \*     LET F[s \in DOMAIN _TETrace] ==
        \*         IF s = 1 THEN 0
        \*         ELSE IF _TETrace[s].blocked # _TETrace[s-1].blocked
        \*             THEN 1 + F[s-1] ELSE F[s-1]
        \*     IN F[_TEPosition - 1]
    ]

=============================================================================



Parsing and semantic processing can take forever if the trace below is long.
 In this case, it is advised to uncomment the module below to deserialize the
 trace from a generated JSON file.

\*
\*---- MODULE StaleSearchFixed_TETrace ----
\*EXTENDS TLC, Json, StaleSearchFixed
\*
\*trace == LET s == JsonDeserialize("StaleSearchFixed_TTrace_1798484117.trace.json").counterexample.state
\*         IN [i \in DOMAIN s |-> s[i][2]]
\*
\*=============================================================================
\*

---- MODULE StaleSearchFixed_TETrace ----
EXTENDS TLC, StaleSearchFixed

trace == 
    <<
    ([gens |-> <<>>,world |-> [stale |-> {}],blocked |-> FALSE,log |-> <<>>,flushNow |-> FALSE,tree |-> <<>>,passive |-> <<>>,tasks |-> <<>>,status |-> "new"]),
    ([gens |-> (<<[i |-> 1, k |-> ""]>> :> 1),world |-> [stale |-> {}],blocked |-> FALSE,log |-> <<[e |-> "render", k |-> "", c |-> "Search"], [e |-> "render", k |-> "", c |-> "Search"]>>,flushNow |-> FALSE,tree |-> (<<[i |-> 1, k |-> ""]>> :> [type |-> "Search", state |-> [query |-> 1, results |-> 0], hidden |-> FALSE, q |-> <<>>, showing |-> "content", events |-> {"next"}, gen |-> 1, el |-> [type |-> "Search", props |-> [none |-> TRUE], key |-> "", memo |-> FALSE, fallback |-> <<>>, children |-> <<>>], key |-> "", fallback |-> <<>>, base |-> [query |-> 1, results |-> 0], kids |-> <<>>, fx |-> <<[ctx |-> [props |-> [none |-> TRUE], state |-> [query |-> 1, results |-> 0], self |-> [path |-> <<[i |-> 1, k |-> ""]>>, gen |-> 1]], kind |-> "passive", id |-> "fetch", deps |-> <<1>>, old |-> [props |-> [none |-> TRUE], state |-> [query |-> 1, results |-> 0], self |-> [path |-> <<[i |-> 1, k |-> ""]>>, gen |-> 1]], go |-> FALSE, oldDeps |-> <<1>>]>>, fresh |-> FALSE, reattach |-> FALSE, alt |-> FALSE, content |-> <<>>]),passive |-> <<[type |-> "Search", ctx |-> [props |-> [none |-> TRUE], state |-> [query |-> 1, results |-> 0], self |-> [path |-> <<[i |-> 1, k |-> ""]>>, gen |-> 1]], kind |-> "passive", run |-> "setup", path |-> <<[i |-> 1, k |-> ""]>>, key |-> "", id |-> "fetch", deps |-> <<1>>], [type |-> "Search", ctx |-> [props |-> [none |-> TRUE], state |-> [query |-> 1, results |-> 0], self |-> [path |-> <<[i |-> 1, k |-> ""]>>, gen |-> 1]], kind |-> "passive", run |-> "cleanup", path |-> <<[i |-> 1, k |-> ""]>>, key |-> "", id |-> "fetch", deps |-> <<1>>], [type |-> "Search", ctx |-> [props |-> [none |-> TRUE], state |-> [query |-> 1, results |-> 0], self |-> [path |-> <<[i |-> 1, k |-> ""]>>, gen |-> 1]], kind |-> "passive", run |-> "setup", path |-> <<[i |-> 1, k |-> ""]>>, key |-> "", id |-> "fetch", deps |-> <<1>>]>>,tasks |-> <<>>,status |-> "mounted"]),
    ([gens |-> (<<[i |-> 1, k |-> ""]>> :> 1),world |-> [stale |-> {1}],blocked |-> FALSE,log |-> <<[e |-> "render", k |-> "", c |-> "Search"], [e |-> "render", k |-> "", c |-> "Search"], [e |-> "P+", k |-> "", id |-> "fetch", c |-> "Search", d |-> <<1>>], [e |-> "P-", k |-> "", id |-> "fetch", c |-> "Search", d |-> <<1>>], [e |-> "P+", k |-> "", id |-> "fetch", c |-> "Search", d |-> <<1>>]>>,flushNow |-> FALSE,tree |-> (<<[i |-> 1, k |-> ""]>> :> [type |-> "Search", state |-> [query |-> 1, results |-> 0], hidden |-> FALSE, q |-> <<>>, showing |-> "content", events |-> {"next"}, gen |-> 1, el |-> [type |-> "Search", props |-> [none |-> TRUE], key |-> "", memo |-> FALSE, fallback |-> <<>>, children |-> <<>>], key |-> "", fallback |-> <<>>, base |-> [query |-> 1, results |-> 0], kids |-> <<>>, fx |-> <<[ctx |-> [props |-> [none |-> TRUE], state |-> [query |-> 1, results |-> 0], self |-> [path |-> <<[i |-> 1, k |-> ""]>>, gen |-> 1]], kind |-> "passive", id |-> "fetch", deps |-> <<1>>, old |-> [props |-> [none |-> TRUE], state |-> [query |-> 1, results |-> 0], self |-> [path |-> <<[i |-> 1, k |-> ""]>>, gen |-> 1]], go |-> FALSE, oldDeps |-> <<1>>]>>, fresh |-> FALSE, reattach |-> FALSE, alt |-> FALSE, content |-> <<>>]),passive |-> <<>>,tasks |-> <<[type |-> "Search", ctx |-> [props |-> [none |-> TRUE], state |-> [query |-> 1, results |-> 0], self |-> [path |-> <<[i |-> 1, k |-> ""]>>, gen |-> 1]], name |-> "response", arg |-> 1], [type |-> "Search", ctx |-> [props |-> [none |-> TRUE], state |-> [query |-> 1, results |-> 0], self |-> [path |-> <<[i |-> 1, k |-> ""]>>, gen |-> 1]], name |-> "response", arg |-> 1]>>,status |-> "mounted"]),
    ([gens |-> (<<[i |-> 1, k |-> ""]>> :> 1),world |-> [stale |-> {1}],blocked |-> FALSE,log |-> <<[e |-> "render", k |-> "", c |-> "Search"], [e |-> "render", k |-> "", c |-> "Search"], [e |-> "P+", k |-> "", id |-> "fetch", c |-> "Search", d |-> <<1>>], [e |-> "P-", k |-> "", id |-> "fetch", c |-> "Search", d |-> <<1>>], [e |-> "P+", k |-> "", id |-> "fetch", c |-> "Search", d |-> <<1>>]>>,flushNow |-> FALSE,tree |-> (<<[i |-> 1, k |-> ""]>> :> [type |-> "Search", state |-> [query |-> 1, results |-> 0], hidden |-> FALSE, q |-> <<>>, showing |-> "content", events |-> {"next"}, gen |-> 1, el |-> [type |-> "Search", props |-> [none |-> TRUE], key |-> "", memo |-> FALSE, fallback |-> <<>>, children |-> <<>>], key |-> "", fallback |-> <<>>, base |-> [query |-> 1, results |-> 0], kids |-> <<>>, fx |-> <<[ctx |-> [props |-> [none |-> TRUE], state |-> [query |-> 1, results |-> 0], self |-> [path |-> <<[i |-> 1, k |-> ""]>>, gen |-> 1]], kind |-> "passive", id |-> "fetch", deps |-> <<1>>, old |-> [props |-> [none |-> TRUE], state |-> [query |-> 1, results |-> 0], self |-> [path |-> <<[i |-> 1, k |-> ""]>>, gen |-> 1]], go |-> FALSE, oldDeps |-> <<1>>]>>, fresh |-> FALSE, reattach |-> FALSE, alt |-> FALSE, content |-> <<>>]),passive |-> <<>>,tasks |-> <<[type |-> "Search", ctx |-> [props |-> [none |-> TRUE], state |-> [query |-> 1, results |-> 0], self |-> [path |-> <<[i |-> 1, k |-> ""]>>, gen |-> 1]], name |-> "response", arg |-> 1]>>,status |-> "mounted"]),
    ([gens |-> (<<[i |-> 1, k |-> ""]>> :> 1),world |-> [stale |-> {1}],blocked |-> FALSE,log |-> <<[e |-> "render", k |-> "", c |-> "Search"], [e |-> "render", k |-> "", c |-> "Search"], [e |-> "P+", k |-> "", id |-> "fetch", c |-> "Search", d |-> <<1>>], [e |-> "P-", k |-> "", id |-> "fetch", c |-> "Search", d |-> <<1>>], [e |-> "P+", k |-> "", id |-> "fetch", c |-> "Search", d |-> <<1>>]>>,flushNow |-> FALSE,tree |-> (<<[i |-> 1, k |-> ""]>> :> [type |-> "Search", state |-> [query |-> 1, results |-> 0], hidden |-> FALSE, q |-> <<>>, showing |-> "content", events |-> {"next"}, gen |-> 1, el |-> [type |-> "Search", props |-> [none |-> TRUE], key |-> "", memo |-> FALSE, fallback |-> <<>>, children |-> <<>>], key |-> "", fallback |-> <<>>, base |-> [query |-> 1, results |-> 0], kids |-> <<>>, fx |-> <<[ctx |-> [props |-> [none |-> TRUE], state |-> [query |-> 1, results |-> 0], self |-> [path |-> <<[i |-> 1, k |-> ""]>>, gen |-> 1]], kind |-> "passive", id |-> "fetch", deps |-> <<1>>, old |-> [props |-> [none |-> TRUE], state |-> [query |-> 1, results |-> 0], self |-> [path |-> <<[i |-> 1, k |-> ""]>>, gen |-> 1]], go |-> FALSE, oldDeps |-> <<1>>]>>, fresh |-> FALSE, reattach |-> FALSE, alt |-> FALSE, content |-> <<>>]),passive |-> <<>>,tasks |-> <<>>,status |-> "mounted"])
    >>
----


=============================================================================

---- CONFIG StaleSearchFixed_TTrace_1798484117 ----
CONSTANTS
    ReactMajor = 19
    StrictMode = TRUE
    Trace = TRUE
    RootElement <- App
    InitialWorld <- World
    Render <- View
    InitState <- Hooks
    Do <- Act
    Apply <- NoUpdaters
    Env <- NoEnv
    Fixed = TRUE

INVARIANT
    _inv

CHECK_DEADLOCK
    \* CHECK_DEADLOCK off because of PROPERTY or INVARIANT above.
    FALSE

INIT
    _init

NEXT
    _next

CONSTANT
    _TETrace <- _trace

ALIAS
    _expression
=============================================================================
\* Generated on Tue Dec 29 07:55:17 NZDT 2026