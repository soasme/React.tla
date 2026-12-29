---------------------------- MODULE FormState -----------------------------
(***************************************************************************)
(* react-hook-form 7.94.0: the isSubmitting and isValidating flags of      *)
(* useForm, with overlapping handleSubmit calls and overlapping async      *)
(* field validations. The component under test:                           *)
(*                                                                         *)
(*   const { register, handleSubmit,                                      *)
(*           formState: { isSubmitting, isValidating } } = useForm();     *)
(*   <input {...register("name", { validate: asyncCheck })} />            *)
(*   <button onClick={handleSubmit(onValid)}>{isSubmitting ...}</button>   *)
(*                                                                         *)
(* The form control lives outside React (World). useForm subscribes to it  *)
(* in a layout effect and copies its formState into useState on each      *)
(* notification, as src/useForm.ts does.                                   *)
(*                                                                         *)
(* Fixed = TRUE keeps a count of runs in flight and clears the flag only   *)
(* when the last one ends.                                                 *)
(***************************************************************************)
EXTENDS React, Naturals

CONSTANTS Fixed, MaxSubmits, MaxChanges

App == Element("Form", NoProps)

\* sub, val: the control's flags. subs, vals: runs of handleSubmit and of
\* the field validator that have started and not ended (the truth).
World == [sub |-> FALSE, val |-> FALSE, subs |-> 0, vals |-> 0,
          started |-> 0, changed |-> 0]

\* The submit button is not disabled (the documented usage). The input fires
\* onChange, which runs the async validator.
View(type, props, state, w) ==
    Output(<<>>,
           <<>>,
           (IF w.started < MaxSubmits THEN {"submit"} ELSE {})
           \cup (IF w.changed < MaxChanges THEN {"change"} ELSE {}))

Hooks(type, props) == [isSubmitting |-> FALSE, isValidating |-> FALSE]

Act(type, action, ctx, w) ==
    CASE action = <<"event", "submit">> /\ w.started >= MaxSubmits ->
           Nothing(w)             \* the bound: a handler of an old render can still run
      [] action = <<"event", "change">> /\ w.changed >= MaxChanges -> Nothing(w)
      [] action = <<"event", "submit">> ->
           \* createFormControl.ts handleSubmit: _subjects.state.next({isSubmitting: true}),
           \* then await validation and onValid.
           Result([w EXCEPT !.sub = TRUE, !.subs = @ + 1, !.started = @ + 1],
                  <<Set(ctx.self, "isSubmitting", TRUE)>>,
                  <<Task("submitDone", w.started)>>)
      [] action[1] = "task" /\ action[2] = "submitDone" ->
           \* end of handleSubmit: _subjects.state.next({isSubmitting: false})
           LET left == w.subs - 1
               clear == IF Fixed THEN left = 0 ELSE TRUE
           IN Result([w EXCEPT !.subs = left, !.sub = IF clear THEN FALSE ELSE @],
                     <<Set(ctx.self, "isSubmitting", IF clear THEN FALSE ELSE w.sub)>>,
                     <<>>)
      [] action = <<"event", "change">> ->
           \* onChange: _updateIsValidating([name], true), then await validateField.
           Result([w EXCEPT !.val = TRUE, !.vals = @ + 1, !.changed = @ + 1],
                  <<Set(ctx.self, "isValidating", TRUE)>>,
                  <<Task("validated", w.changed)>>)
      [] action[1] = "task" /\ action[2] = "validated" ->
           \* after await: _updateIsValidating(_namesNotStale([name], id)); the
           \* name is unset from validatingFields.
           LET left == w.vals - 1
               clear == IF Fixed THEN left = 0 ELSE TRUE
           IN Result([w EXCEPT !.vals = left, !.val = IF clear THEN FALSE ELSE @],
                     <<Set(ctx.self, "isValidating", IF clear THEN FALSE ELSE w.val)>>,
                     <<>>)

\* Once React is idle, the flags on screen say whether a run is in flight.
SubmittingMatchesRuns ==
    Quiescent => \A p \in Instances("Form") :
        StateOf(p).isSubmitting = (world.subs > 0)

ValidatingMatchesRuns ==
    Quiescent => \A p \in Instances("Form") :
        StateOf(p).isValidating = (world.vals > 0)

Small == Bounded(2, 3)

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     tasks |-> [n \in DOMAIN tasks |-> <<tasks[n].name, tasks[n].arg>>],
     world |-> world]
=============================================================================
