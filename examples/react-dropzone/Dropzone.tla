---- MODULE Dropzone ----
(***************************************************************************)
(* react-dropzone 20.2.3, src/index.tsx (useDropzone), for a zone whose     *)
(* getFilesFromEvent is asynchronous (a custom one, or the answer of the    *)
(* File System Access API):                                                 *)
(*                                                                         *)
(*   function Zone() {                                                     *)
(*     const { getRootProps, getInputProps, isDragActive,                  *)
(*             isFileDialogActive, isProcessing, acceptedFiles }           *)
(*       = useDropzone({ getFilesFromEvent, onDrop, onDragEnter,           *)
(*                       onFileDialogCancel, useFsAccessApi });            *)
(*     return <div {...getRootProps()}>      // a root with a child         *)
(*              <input {...getInputProps()} /> ... </div>;                *)
(*   }                                                                     *)
(*   function App() { // a button mounts and unmounts <Zone/>              *)
(*                                                                         *)
(* The hook keeps a reducer (state: drag, dialog, proc, acc below), and     *)
(* refs: dragTargetsRef (the elements the drag entered), processingAbortRef *)
(* (the AbortController of the run in flight), inputRef (the <input>),      *)
(* isFileDialogActiveRef (a mirror of the state; a handler that runs on     *)
(* the screen sees the state of the last commit, as ctx.state does).        *)
(*                                                                         *)
(* The world is the browser: the queue of DOM events the drag produces,     *)
(* the native file dialog, the window's focus listeners and their timers,   *)
(* and the AbortSignals.                                                    *)
(*                                                                         *)
(* Modelled: onDragEnter/onDragLeave/onDrop/onChange of the root and input; *)
(* onClick and openFileDialog (native input and showOpenFilePicker); the    *)
(* window focus listener of the effect with [isFileDialogActive] and its    *)
(* 300 ms timer; beginProcessing, endProcessing, the abort on unmount, and  *)
(* the setFiles commit; StrictMode; unmount.                                *)
(* Left out: accept, size and validator checks (every file is accepted,     *)
(* with no validator, so setFiles commits at once), noDrag, disabled,       *)
(* noDragEventsBubbling, paste, keyboard, focus state, isDragGlobal, the    *)
(* document drop listener, clearFiles and removeFile, two zones.            *)
(*                                                                         *)
(* A task is something that ends after any time. The 300 ms timer is such a *)
(* task, so it can also end after the user has acted again, as a slow timer *)
(* can. The reads of getFilesFromEvent are tasks too. The default           *)
(* getFilesFromEvent answers within microtasks, before the next browser     *)
(* event, so it does not show the bugs of the reads that end late.          *)
(*                                                                         *)
(* Fixed = TRUE adds the fix of each bug in a comment marked FIX.           *)
(***************************************************************************)
EXTENDS React, FiniteSets, Naturals, Sequences

CONSTANTS Fs,         \* useFsAccessApi with showOpenFilePicker (else the native input)
          Fixed,      \* TRUE: apply the FIX lines
          MaxMoves,   \* moves of the drag cursor
          MaxClicks,  \* clicks on the zone
          MaxFocus,   \* focus events of the window
          MaxToggles  \* mounts and unmounts of the zone

App == Element("App", NoProps)

\* domq: DOM events of the drag, in order, each [kind, t] with t "root" or
\*   "child". cursor: where the dragged files are. phase: the drag.
\* open: the zone is mounted. runs: counter of processing runs.
\* aborted: the AbortSignals that are aborted. reads: counter of enter reads.
\* nativeDialog: the browser's file dialog is open. inputFiles: the input
\* holds files. fl: the window's focus listeners, [self, d] with d the
\* isFileDialogActive of the render that added it.
\* Counters for the invariants: opens (file dialogs opened), cancels
\* (onFileDialogCancel calls), late (callbacks after the unmount), errs
\* (onError calls), dropped (onDrop calls: the run, and was it mounted).
World == [domq |-> <<>>, cursor |-> "out", phase |-> "idle", moves |-> 0,
          open |-> TRUE, toggles |-> 0, runs |-> 0, aborted |-> {}, reads |-> 0,
          nativeDialog |-> FALSE, inputFiles |-> FALSE, fl |-> {},
          clicks |-> 0, focus |-> 0, timers |-> 0,
          opens |-> 0, cancels |-> 0, late |-> 0, errs |-> 0, dropped |-> <<>>,
          enters |-> 0]

View(type, props, state, w) ==
    IF type = "App"
    THEN Output(<<IF state.open THEN Element("Zone", NoProps) ELSE Hole>>, <<>>,
                IF w.toggles < MaxToggles THEN {"toggle"} ELSE {})
    ELSE Output(<<Host(RefCallback("inputRef", <<>>), <<>>)>>,
                <<PassiveEffect("abort", <<>>),
                  \* useEffect(() => { window.addEventListener("focus", ..) }, [.., isFileDialogActive, ..])
                  PassiveEffect("focus", <<state.dialog>>)>>,
                \* The handlers are always on screen; Act checks the world, as the
                \* browser sends an event only when there is one to send.
                {"enter", "leave", "drop", "change", "winFocus"} \union
                (IF Fs THEN {"clickPick", "clickCancel", "clickFail", "clickReadFail"}
                 ELSE {"clickNative", "nativeCancel", "nativePick"}))

\* drag: isDragActive, dialog: isFileDialogActive, proc: isProcessing,
\* acc: the run whose files are in acceptedFiles (0: none).
Hooks(type, props) ==
    IF type = "App" THEN [open |-> TRUE]
    ELSE [drag |-> FALSE, dialog |-> FALSE, proc |-> FALSE, acc |-> 0]

----------------------------------------------------------------------------
\* The refs of a Zone.
Targets(ctx) == ReadRef(ctx, "targets", <<>>)    \* dragTargetsRef.current
Run(ctx)     == ReadRef(ctx, "run", 0)           \* the run of processingAbortRef.current
Gen(ctx)     == ReadRef(ctx, "gen", 0)           \* FIX: drag generation, bumped when a drag ends
InputOn(ctx) == ReadRef(ctx, "input", FALSE)     \* inputRef.current # null

\* reducer "reset": ...initialState
Reset(self) == <<Set(self, "drag", FALSE), Set(self, "dialog", FALSE),
                 Set(self, "proc", FALSE), Set(self, "acc", 0)>>

\* FIX: a drag that ends invalidates the enter reads started before.
BumpGen(ctx) == IF Fixed THEN <<SetRef(ctx.self, "gen", Gen(ctx) + 1)>> ELSE <<>>

\* The part of an array a handler took out of the queue.
Pop(w) == [w EXCEPT !.domq = Tail(@)]

\* beginProcessing(): abort the run in flight, make a new one, isProcessing true.
\* Returns the world, the updates, and the run's number.
Begin(ctx, w) ==
    [w |-> [w EXCEPT !.runs = @ + 1, !.aborted = @ \union {Run(ctx)}],
     ups |-> <<SetRef(ctx.self, "run", w.runs + 1), Set(ctx.self, "proc", TRUE)>>,
     run |-> w.runs + 1]

\* The commit of setFiles: acceptedFiles, isProcessing false, then onDrop.
Commit(ctx, w, r) ==
    Result([w EXCEPT !.dropped = @ \o <<[run |-> r, open |-> w.open, latest |-> (r = Run(ctx))]>>],
           <<Set(ctx.self, "acc", r), Set(ctx.self, "proc", FALSE)>>, <<>>)

\* The window's focus listener, with the isFileDialogActive it closed over.
\* onWindowFocus: if (!fsAccessApiWorksRef.current && isFileDialogActive) setTimeout(.., 300)
FocusFire(ctx, w) ==
    LET mine == {l \in w.fl : l.self = ctx.self}
    IN IF ~Fs /\ \E l \in mine : l.d
          \* FIX: no timer for a dialog whose cancel is already on its way.
          /\ ~(Fixed /\ ReadRef(ctx, "closing", FALSE))
       THEN LET r == Result([w EXCEPT !.timers = @ + 1], <<>>, <<Task("cancelTimer", 0)>>)
            IN \* FIX: clearTimeout of the timer in flight before setting another.
               IF Fixed THEN Cancel(r, {Task("cancelTimer", 0)}) ELSE r
       ELSE Nothing(w)

\* openFileDialog(): dispatch({type: "openDialog"}) then onFileDialogOpen().
\* The reducer starts again from initialState, and does not abort a run.
OpenDialog(ctx, w) ==
    LET w1 == [w EXCEPT !.clicks = @ + 1, !.opens = @ + 1,
                 \* FIX: the run in flight is aborted, as the state it would set is gone.
                 !.aborted = IF Fixed THEN @ \union {Run(ctx)} ELSE @]
    IN [w |-> w1,
        ups |-> Reset(ctx.self) \o <<Set(ctx.self, "dialog", TRUE)>>
                \o (IF Fixed THEN <<SetRef(ctx.self, "closing", FALSE)>> ELSE <<>>)
                \o BumpGen(ctx)]

Act(type, action, ctx, w) ==
    LET self == ctx.self
        head == IF w.domq # <<>> THEN Head(w.domq) ELSE [kind |-> "none", t |-> "root"]
    IN CASE action = <<"event", "toggle">> ->
              IF w.toggles >= MaxToggles THEN Nothing(w)
              ELSE Result([w EXCEPT !.toggles = @ + 1, !.open = ~ctx.state.open],
                          <<Set(self, "open", ~ctx.state.open)>>, <<>>)

         \* useEffect(() => () => processingAbortRef.current?.abort(), [])
         [] action = <<"setup", "abort">> ->
              \* FIX: remember that the hook is mounted.
              Result(w, IF Fixed THEN <<SetRef(self, "alive", TRUE)>> ELSE <<>>, <<>>)
         [] action = <<"cleanup", "abort">> ->
              Result([w EXCEPT !.aborted = @ \union {Run(ctx)}],
                     BumpGen(ctx) \o (IF Fixed THEN <<SetRef(self, "alive", FALSE)>> ELSE <<>>), <<>>)

         \* <input ref={inputRef}>
         [] action = <<"setup", "inputRef">> ->
              Result(w, <<SetRef(self, "input", TRUE)>>, <<>>)
         [] action = <<"cleanup", "inputRef">> ->
              Result(w, <<SetRef(self, "input", FALSE)>>, <<>>)

         \* window.addEventListener("focus", onWindowFocus) and its removal.
         [] action = <<"setup", "focus">> ->
              Nothing([w EXCEPT !.fl = @ \union {[self |-> self, d |-> ctx.state.dialog]}])
         [] action = <<"cleanup", "focus">> ->
              LET r == Nothing([w EXCEPT !.fl = {l \in @ : ~(l.self = self /\ l.d = ctx.state.dialog)}])
              IN \* FIX: the cleanup clears the timers of the listener.
                 IF Fixed THEN Cancel(r, {Task("cancelTimer", 0)}) ELSE r

         \* onDragEnterCb
         [] action = <<"event", "enter">> ->
              IF head.kind # "enter" THEN Nothing(w)
              ELSE IF ctx.state.dialog   \* if (isFileDialogActiveRef.current) return;
              THEN Nothing(Pop(w))
              ELSE Result([Pop(w) EXCEPT !.reads = @ + 1],
                          <<SetRef(self, "targets", Targets(ctx) \o <<head.t>>)>>,
                          <<Task("enterRead", <<w.reads + 1, Gen(ctx)>>)>>)
         \* getFilesFromEvent(event).then(files => { dispatch({type: "setDraggedFiles", isDragActive: true}); onDragEnter(event) })
         [] action[1] = "task" /\ action[2] = "enterRead" ->
              IF Fixed /\ action[3][2] # Gen(ctx) THEN Nothing(w)
              ELSE Result([w EXCEPT !.enters = @ + 1, !.late = @ + (IF w.open THEN 0 ELSE 1)],
                          <<Set(self, "drag", TRUE)>>, <<>>)

         \* onDragLeaveCb: remove the target once; deactivate when none is left.
         [] action = <<"event", "leave">> ->
              IF head.kind # "leave" THEN Nothing(w)
              ELSE LET idx == IF \E i \in DOMAIN Targets(ctx) : Targets(ctx)[i] = head.t
                              THEN CHOOSE i \in DOMAIN Targets(ctx) : Targets(ctx)[i] = head.t ELSE 0
                       rest == IF idx = 0 THEN Targets(ctx)
                               ELSE SubSeq(Targets(ctx), 1, idx - 1) \o SubSeq(Targets(ctx), idx + 1, Len(Targets(ctx)))
                   IN IF rest # <<>>
                      THEN Result(Pop(w), <<SetRef(self, "targets", rest)>>, <<>>)
                      ELSE Result(Pop(w), <<SetRef(self, "targets", rest), Set(self, "drag", FALSE)>> \o BumpGen(ctx), <<>>)

         \* onDropCb (a drop, or the input's change after the native dialog)
         [] action = <<"event", "drop">> \/ action = <<"event", "change">> ->
              IF head.kind # action[2] THEN Nothing(w)
              \* if (isFileDialogActiveRef.current && event.dataTransfer) return;
              ELSE IF ctx.state.dialog /\ action[2] = "drop" THEN Result(Pop(w), <<SetRef(self, "targets", <<>>)>> \o BumpGen(ctx), <<>>)
              ELSE LET b == Begin(ctx, Pop(w))
                   IN Result(b.w,
                             <<SetRef(self, "targets", <<>>)>> \o Reset(self) \o b.ups \o BumpGen(ctx),
                             <<Task("read", b.run)>>)
         \* getFilesFromEvent(event).then(files => { if (signal.aborted) return; setFiles(files) })
         [] action[1] = "task" /\ action[2] = "read" ->
              IF action[3] \in w.aborted THEN Nothing(w)
              ELSE Commit(ctx, w, action[3])

         \* onClick -> openFileDialog, native input: input.click()
         [] action = <<"event", "clickNative">> ->
              IF w.clicks >= MaxClicks THEN Nothing(w)
              ELSE LET o == OpenDialog(ctx, w)
                   IN Result([o.w EXCEPT !.nativeDialog = TRUE, !.inputFiles = FALSE], o.ups, <<>>)
         \* The user closes the native dialog: without a file, the window gets focus.
         [] action = <<"event", "nativeCancel">> ->
              IF ~w.nativeDialog THEN Nothing(w)
              ELSE FocusFire(ctx, [w EXCEPT !.nativeDialog = FALSE])
         \* With files: the input's change event runs onDropCb.
         [] action = <<"event", "nativePick">> ->
              IF ~w.nativeDialog THEN Nothing(w)
              ELSE Nothing([w EXCEPT !.nativeDialog = FALSE, !.inputFiles = TRUE,
                                     !.domq = @ \o <<[kind |-> "change", t |-> "root"]>>])
         \* Another focus of the window while no dialog is open.
         [] action = <<"event", "winFocus">> ->
              IF w.focus >= MaxFocus \/ w.nativeDialog THEN Nothing(w)
              ELSE FocusFire(ctx, [w EXCEPT !.focus = @ + 1])
         \* The timer: if (inputRef.current) { if (!files?.length) { closeDialog; onFileDialogCancel() } }
         [] action[1] = "task" /\ action[2] = "cancelTimer" ->
              IF InputOn(ctx) /\ ~w.inputFiles
              THEN Result([w EXCEPT !.cancels = @ + 1],
                          <<Set(self, "dialog", FALSE)>> \o
                          (IF Fixed THEN <<SetRef(self, "closing", TRUE)>> ELSE <<>>), <<>>)
              ELSE Nothing(w)

         \* openFileDialog with showOpenFilePicker: the picker answers later.
         [] action \in {<<"event", "clickPick">>, <<"event", "clickCancel">>,
                        <<"event", "clickFail">>, <<"event", "clickReadFail">>} ->
              IF w.clicks >= MaxClicks THEN Nothing(w)
              ELSE LET o == OpenDialog(ctx, w)
                   IN Result(o.w, o.ups, <<Task("picker", action[2])>>)
         [] action[1] = "task" /\ action[2] = "picker" ->
              CASE action[3] = "clickCancel" ->      \* AbortError: onFileDialogCancel, closeDialog
                     Result([w EXCEPT !.cancels = @ + 1], <<Set(self, "dialog", FALSE)>>, <<>>)
                [] action[3] = "clickFail" ->        \* another error: onErrCb(e) only
                     Result([w EXCEPT !.errs = @ + 1],
                            IF Fixed THEN <<Set(self, "dialog", FALSE)>> ELSE <<>>, <<>>)
                [] Fixed /\ ~ReadRef(ctx, "alive", FALSE) ->
                     Nothing(w)                      \* FIX: the zone is gone
                [] OTHER ->                          \* the user picked: signal = beginProcessing()
                     LET b == Begin(ctx, w)
                     IN Result(b.w, b.ups, <<Task("pickRead", <<b.run, action[3]>>)>>)
         \* .then(files => { dispatch(closeDialog); if (signal.aborted) return; setFiles(files) })
         [] action[1] = "task" /\ action[2] = "pickRead" ->
              IF action[3][2] = "clickReadFail"
              \* .catch: endProcessing(signal) if not aborted; onErrCb(e). The dialog stays.
              THEN Result([w EXCEPT !.errs = @ + 1],
                          (IF action[3][1] \in w.aborted THEN <<>> ELSE <<Set(self, "proc", FALSE)>>) \o
                          (IF Fixed THEN <<Set(self, "dialog", FALSE)>> ELSE <<>>), <<>>)
              ELSE IF action[3][1] \in w.aborted THEN Result(w, <<Set(self, "dialog", FALSE)>>, <<>>)
              ELSE LET c == Commit(ctx, w, action[3][1])
                   IN Result(c.world, <<Set(self, "dialog", FALSE)>> \o c.updates, <<>>)
         [] OTHER -> Nothing(w)

\* The user drags files over the zone, in order, one DOM event at a time.
Move(w, ev, cursor) ==
    Nothing([w EXCEPT !.domq = ev, !.cursor = cursor, !.moves = @ + 1])

Drag(w) ==
    IF ~w.open \/ w.domq # <<>> \/ w.phase = "done" \/ w.moves >= MaxMoves THEN {}
    ELSE LET start == [w EXCEPT !.phase = "dragging"]
         IN CASE w.cursor = "out" ->
                   {Move(start, <<[kind |-> "enter", t |-> "root"]>>, "root")}
              [] w.cursor = "root" ->
                   {Move(start, <<[kind |-> "enter", t |-> "child"], [kind |-> "leave", t |-> "root"]>>, "child"),
                    Move(start, <<[kind |-> "leave", t |-> "root"]>>, "out"),
                    Nothing([[start EXCEPT !.domq = <<[kind |-> "drop", t |-> "root"]>>,
                              !.cursor = "out", !.phase = "done"] EXCEPT !.moves = @ + 1])}
              [] w.cursor = "child" ->
                   {Move(start, <<[kind |-> "enter", t |-> "root"], [kind |-> "leave", t |-> "child"]>>, "root"),
                    Move(start, <<[kind |-> "leave", t |-> "child"]>>, "out"),
                    Nothing([[start EXCEPT !.domq = <<[kind |-> "drop", t |-> "child"]>>,
                              !.cursor = "out", !.phase = "done"] EXCEPT !.moves = @ + 1])}

----------------------------------------------------------------------------
\* What must hold.

\* A: when no drag is over the page and nothing is in flight, the zone does
\* not say a drag is active.
NoPhantomDrag ==
    (Quiescent /\ tasks = <<>> /\ world.cursor = "out" /\ world.domq = <<>>) =>
        \A p \in Instances("Zone") : ~StateOf(p).drag

\* B: when no dialog is open anywhere and nothing is in flight, the zone does
\* not say a file dialog is open (it would ignore every drop and drag).
NoPhantomDialog ==
    (Quiescent /\ tasks = <<>> /\ ~world.nativeDialog /\ world.domq = <<>>) =>
        \A p \in Instances("Zone") : ~StateOf(p).dialog

\* C: isProcessing is true exactly while a run, not aborted, has a read in flight.
RunInFlight == \E n \in DOMAIN tasks :
    /\ tasks[n].name = "read" /\ tasks[n].arg \notin world.aborted
IsProcessingIsTrue ==
    Quiescent =>
        \A p \in Instances("Zone") :
            (\E n \in DOMAIN tasks : tasks[n].name \in {"read", "pickRead"}
                /\ (IF tasks[n].name = "read" THEN tasks[n].arg ELSE tasks[n].arg[1]) \notin world.aborted)
            => StateOf(p).proc

\* D: one dialog, one onFileDialogCancel at most.
OneCancelPerDialog == world.cancels <= world.opens

\* E: onDrop only for the run that is current, only while mounted.
DropIsCurrent == \A i \in DOMAIN world.dropped : world.dropped[i].open /\ world.dropped[i].latest

\* F: no onDragEnter callback after the unmount.
NoLateCallback == world.late = 0

Small == Bounded(2, 4) /\ world.moves <= MaxMoves

Brief ==
    [zone |-> {tree[p].state : p \in Instances("Zone")},
     mounted |-> Instances("Zone") # {},
     tasks |-> [n \in DOMAIN tasks |-> <<tasks[n].name, tasks[n].arg>>],
     domq |-> world.domq, cursor |-> world.cursor,
     aborted |-> world.aborted, runs |-> world.runs,
     native |-> world.nativeDialog, opens |-> world.opens, cancels |-> world.cancels,
     late |-> world.late, errs |-> world.errs]
====
