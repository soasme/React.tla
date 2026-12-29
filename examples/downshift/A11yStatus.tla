------------------------- MODULE A11yStatus -------------------------
(***************************************************************************)
(* useA11yMessageStatus of downshift 9.7.7 (src/hooks/utils/               *)
(* useA11yMessageStatus.ts, src/utils/setA11yStatus.ts, debounce.ts), as   *)
(* used by useCombobox and useSelect. Quoted, not copied:                  *)
(*                                                                          *)
(*   const updateA11yStatus = debounce((status, document) =>               *)
(*       setStatus(status, document), 200)       // one for the whole page  *)
(*   useEffect(() => { if (!getMsg || isInitialMount ...) return;          *)
(*       updateA11yStatus(getMsg(options), document) }, deps)               *)
(*   useEffect(() => () => { updateA11yStatus.cancel();                     *)
(*       cleanupStatusDiv(document) }, [document])                          *)
(*   setStatus: div = getStatusDiv(document) (created when missing);       *)
(*       div.textContent = status; cleanupStatus(document)  // debounce 500 *)
(*   cleanupStatus: getStatusDiv(document).textContent = ''                 *)
(*                                                                          *)
(* Two debounces live at module level, so every hook instance on the page   *)
(* shares them. The page ("App") shows up to two comboboxes A and B, which  *)
(* a button each mounts and unmounts; a combobox's toggle changes its       *)
(* isOpen, and with it the message.                                         *)
(*                                                                          *)
(* A timer that was cleared is a Task whose number is not the current one   *)
(* (world.gen for the 200 ms debounce, world.cgen for the 500 ms one): when  *)
(* it finishes it does nothing. A Task of another instance cannot be        *)
(* cancelled with Cancel, which only reaches the instance's own Tasks.      *)
(*                                                                          *)
(* isInitialMount is a ref that the first flush of passive effects sets to  *)
(* false (StrictMode's replay sets it to true and false again). A closure   *)
(* has the value the ref had when it rendered, which is the value the ref   *)
(* has when its effect runs if the "mount" effect is listed after it, so    *)
(* world.inited (the names whose ref is false) is read there.               *)
(*                                                                          *)
(* world.req is what the pending timer will announce, world.div and         *)
(* world.text the status div, world.lost the messages that an instance      *)
(* still mounted had requested and another instance's cleanup threw away.  *)
(*                                                                          *)
(* Fixed = TRUE: a cleanup cancels only the timer of its own message, and    *)
(* removes the div (and its clear timer) only when no instance is left.     *)
(*                                                                          *)
(* Not modelled: the message text beyond isOpen, a second document,         *)
(* getA11yStatusMessage being absent, React Native.                          *)
(***************************************************************************)
EXTENDS React, FiniteSets

CONSTANTS Fixed, MaxOps

App == Element("App", NoProps)

NoMsg == <<"none", FALSE>>      \* the type of a message, so TLC can compare them
NoReq == [owner |-> "none", msg |-> NoMsg]

World == [gen |-> 0, req |-> NoReq, div |-> FALSE, text |-> NoMsg,
          cgen |-> 0, mounted |-> {}, lost |-> {}, ops |-> 0, inited |-> {}]

View(type, props, state, w) ==
    IF type = "App"
    THEN Output(<<IF state.showA THEN Element("Box", [name |-> "A"]) ELSE Hole,
                  IF state.showB THEN Element("Box", [name |-> "B"]) ELSE Hole>>,
                <<>>,
                IF w.ops < MaxOps THEN {"toggleA", "toggleB"} ELSE {})
    ELSE Output(<<>>,
                <<PassiveEffect("status", <<state.open>>),
                  PassiveEffect("mount", <<>>),
                  PassiveEffect("clean", <<>>)>>,
                IF w.ops < MaxOps THEN {"toggle"} ELSE {})

Hooks(type, props) ==
    IF type = "App" THEN [showA |-> TRUE, showB |-> FALSE]
    ELSE [open |-> FALSE]

Announce(w, name, open) ==
    [w EXCEPT !.gen = @ + 1, !.req = [owner |-> name, msg |-> <<name, open>>]]

\* The unmount cleanup: updateA11yStatus.cancel(); cleanupStatusDiv(document).
CleanupAll(w, name) ==
    LET discards == w.req.owner # "none" /\ w.req.owner # name
                    /\ w.req.owner \in w.mounted
        ownReq == w.req.owner = name
        last == w.mounted \ {name} = {}
    IN IF Fixed
       THEN [w EXCEPT !.mounted = @ \ {name},
                      !.gen = IF ownReq THEN @ + 1 ELSE @,
                      !.req = IF ownReq THEN NoReq ELSE @,
                      !.div = IF last THEN FALSE ELSE @,
                      !.cgen = IF last THEN @ + 1 ELSE @]
       ELSE [w EXCEPT !.mounted = @ \ {name},
                      !.lost = IF discards THEN @ \union {w.req.msg} ELSE @,
                      !.gen = @ + 1, !.req = NoReq, !.div = FALSE]

Act(type, action, ctx, w) ==
    CASE action = <<"event", "toggleA">> ->
           IF w.ops >= MaxOps THEN Nothing(w)
           ELSE Result([w EXCEPT !.ops = @ + 1],
                       <<Set(ctx.self, "showA", ~ctx.state.showA)>>, <<>>)
      [] action = <<"event", "toggleB">> ->
           IF w.ops >= MaxOps THEN Nothing(w)
           ELSE Result([w EXCEPT !.ops = @ + 1],
                       <<Set(ctx.self, "showB", ~ctx.state.showB)>>, <<>>)
      [] action = <<"event", "toggle">> ->
           IF w.ops >= MaxOps THEN Nothing(w)
           ELSE Result([w EXCEPT !.ops = @ + 1],
                       <<Set(ctx.self, "open", ~ctx.state.open)>>, <<>>)
      \* useIsInitialMount: the ref is false once the mount effects have run.
      [] action = <<"setup", "mount">> ->
           Nothing([w EXCEPT !.inited = @ \union {ctx.props.name}])
      [] action = <<"cleanup", "mount">> ->
           Nothing([w EXCEPT !.inited = @ \ {ctx.props.name}])
      \* useEffect(() => { ...; updateA11yStatus(status, document) }, deps)
      [] action = <<"setup", "status">> ->
           IF ctx.props.name \notin w.inited THEN Nothing(w)
           ELSE Result(Announce(w, ctx.props.name, ctx.state.open), <<>>,
                       <<Task("announce", w.gen + 1)>>)
      [] action = <<"cleanup", "status">> -> Nothing(w)
      [] action = <<"setup", "clean">> ->
           Nothing([w EXCEPT !.mounted = @ \union {ctx.props.name}])
      [] action = <<"cleanup", "clean">> -> Nothing(CleanupAll(w, ctx.props.name))
      \* The 200 ms debounce fires: setStatus(status, document).
      [] action[1] = "task" /\ action[2] = "announce" ->
           IF action[3] # w.gen \/ w.req.owner = "none" THEN Nothing(w)
           ELSE Result([w EXCEPT !.div = TRUE, !.text = w.req.msg, !.req = NoReq,
                                 !.cgen = @ + 1],
                       <<>>, <<Task("clear", w.cgen + 1)>>)
      \* The 500 ms debounce fires: getStatusDiv(document).textContent = ''.
      [] action[1] = "task" /\ action[2] = "clear" ->
           IF action[3] # w.cgen THEN Nothing(w)
           ELSE Nothing([w EXCEPT !.div = TRUE, !.text = NoMsg])

\* A message that a mounted combobox asked for is never thrown away by
\* another combobox mounting or unmounting.
NoLostMessage == world.lost = {}

\* With no combobox left and no timer in flight, the page has no status div.
NoStrayDiv ==
    (Quiescent /\ tasks = <<>> /\ world.mounted = {}) => ~world.div

Small == Bounded(3, 4)

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     tasks |-> [n \in DOMAIN tasks |-> <<tasks[n].name, tasks[n].arg>>],
     world |-> world]
====
