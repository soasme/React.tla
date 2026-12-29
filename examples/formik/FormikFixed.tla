------------------------------- MODULE FormikFixed -------------------------------
(***************************************************************************)
(* formik 2.4.9: the state and the async work of `useFormik` (the core of  *)
(* `<Formik>`), packages/formik/src/Formik.tsx. The component under test:  *)
(*                                                                         *)
(*   const f = useFormik({ initialValues, enableReinitialize: true,       *)
(*                         validate: asyncValidate, onSubmit: asyncSave }) *)
(*   <input name="a" onChange={f.handleChange} onBlur={f.handleBlur} />    *)
(*   <button onClick={f.handleSubmit}>                                     *)
(*                                                                         *)
(* What the model keeps from the source:                                   *)
(*  - the state is NOT React state. It is `stateRef.current`, changed      *)
(*    at once by `dispatch` (a reducer), and `setIteration(x => x + 1)`    *)
(*    only asks for a render. The render reads `stateRef.current`.        *)
(*  - every handler is a `useEventCallback`: the function is stored in a   *)
(*    ref in a layout effect, so it sees `state` of the LAST COMMITTED     *)
(*    render, not `stateRef.current`. World.seen is that snapshot.         *)
(*  - validation always goes through promises and ends with               *)
(*    SET_ISVALIDATING false, then SET_ERRORS (when still mounted).        *)
(*  - submitForm: SUBMIT_ATTEMPT, validate, then onSubmit(state.values),   *)
(*    then SUBMIT_SUCCESS or SUBMIT_FAILURE.                               *)
(*  - enableReinitialize: a passive effect that calls resetForm().         *)
(*                                                                         *)
(* Left out: touched, status, the field registry, field-level validators, *)
(* validationSchema, validateField, FieldArray, onReset, `isValid`/`dirty`. *)
(*                                                                         *)
(* Values are 0 or 1 and 0 is invalid. Fixes is a set of changes to the    *)
(* code: "latest" (ignore the answer of a validation that is not the      *)
(* newest), "count" (isSubmitting clears when the last submit ends),       *)
(* "live" (handlers read stateRef.current), "validated" (onSubmit gets the *)
(* values that were validated), "epoch" (a reset drops the answers of      *)
(* runs that began before it).                                              *)
(***************************************************************************)
EXTENDS React, Naturals, Sequences, FiniteSets

CONSTANTS Fixes, Changes, MaxChanges, MaxBlurs, MaxSubmits, MaxLoads, MaxCloses,
          Reinitialize

NoErr == [a |-> FALSE, b |-> FALSE]
Errs(v) == [a |-> (v.a = 0), b |-> (v.b = 0)]       \* the async `validate`
Invalid(e) == e.a \/ e.b
InitVals(n) == [a |-> n, b |-> 0]

App == Element("App", NoProps)

FirstState == [values |-> InitVals(0), errors |-> NoErr,
               isSubmitting |-> FALSE, isValidating |-> FALSE, submitCount |-> 0]

World == [st |-> FirstState,        \* stateRef.current
          seen |-> FirstState,      \* `state` of the last committed render
          mounted |-> FALSE,        \* isMounted.current
          initv |-> 0,              \* initialValues.current
          dom |-> InitVals(0),      \* what the inputs hold
          intent |-> InitVals(0),   \* the values after every write, applied one by one
          chgd |-> FALSE,           \* a validation was started since the last reset
          runsV |-> 0, runsS |-> 0, \* validations and submits in flight (the truth)
          nextSeq |-> 1, epoch |-> 0, nextId |-> 1,
          submitted |-> <<>>,       \* each onSubmit call: the values it got
          late |-> FALSE,           \* a dispatch ran while unmounted
          nChg |-> 0, nBlur |-> 0, nSub |-> 0, nLoad |-> 0, nClose |-> 0]

\* ---- the reducer, `formikReducer` ----
Red(st, m) ==
    CASE m.t = "field"      -> [st EXCEPT !.values = [@ EXCEPT ![m.f] = m.v]]
      [] m.t = "values"     -> [st EXCEPT !.values = m.v]
      [] m.t = "validating" -> [st EXCEPT !.isValidating = m.v]
      [] m.t = "errors"     -> [st EXCEPT !.errors = m.v]
      [] m.t = "attempt"    -> [st EXCEPT !.isSubmitting = TRUE, !.submitCount = @ + 1]
      [] m.t = "subEnd"     -> [st EXCEPT !.isSubmitting = FALSE]
      [] m.t = "reset"      -> [st EXCEPT !.values = m.v, !.errors = NoErr,
                                 !.isSubmitting = m.sub, !.isValidating = m.val,
                                 !.submitCount = 0]

RECURSIVE RedAll(_, _)
RedAll(st, ms) == IF ms = <<>> THEN st ELSE RedAll(Red(st, Head(ms)), Tail(ms))

\* `dispatch` of a sequence of messages, then one `setIteration` if it changed.
Disp(w, self, ms) ==
    LET st2 == RedAll(w.st, ms)
    IN <<[w EXCEPT !.st = st2, !.late = @ \/ (w.nClose > 0 /\ ~w.mounted /\ ms # <<>>)],
         IF st2 # w.st THEN <<Update(self, "iter", "inc", 0)>> ELSE <<>>>>

Cur(w) == IF "live" \in Fixes THEN w.st.values ELSE w.seen.values   \* `state.values` in a handler

\* validateFormWithHighPriority(values): SET_ISVALIDATING true, then a promise.
StartV(w, vals, sub) ==
    [w EXCEPT !.runsV = @ + 1, !.nextSeq = @ + 1]

VTask(w, vals, sub) ==
    Task("validate", [vals |-> vals, seq |-> w.nextSeq, sub |-> sub,
                      epoch |-> w.epoch])

Hooks(type, props) ==
    IF type = "App" THEN [open |-> TRUE, init |-> 0] ELSE [iter |-> 0]

View(type, props, state, w) ==
    IF type = "App" THEN
        Output(<<IF state.open THEN Element("Form", [init |-> state.init]) ELSE Hole>>,
               <<>>,
               (IF w.nLoad < MaxLoads THEN {"reload"} ELSE {})
               \cup (IF state.open /\ w.nClose < MaxCloses THEN {"close"} ELSE {}))
    ELSE
        Output(<<>>,
               <<PassiveEffect("mounted", <<>>),
                 PassiveEffect("reinit", <<props.init>>),
                 EveryRender(LayoutEffect("sync", <<>>))>>,
               (IF w.nChg < MaxChanges THEN Changes ELSE {})
               \cup (IF w.nBlur < MaxBlurs THEN {"blur"} ELSE {})
               \cup (IF w.nSub < MaxSubmits THEN {"submit"} ELSE {}))

\* The end of a validation run, shared by form and submit validations.
Done(w, ctx, arg) ==
    LET w1 == [w EXCEPT !.runsV = @ - 1]
        newest == arg.seq = w.nextSeq - 1
        dropped == "epoch" \in Fixes /\ arg.epoch # w.epoch
        applyErrors == w.mounted /\ ("latest" \notin Fixes \/ newest) /\ ~dropped
        clearFlag == w.mounted /\ ("latest" \notin Fixes \/ w.runsV = 1)
        ms == (IF clearFlag THEN <<[t |-> "validating", v |-> FALSE]>> ELSE <<>>)
              \o (IF applyErrors THEN <<[t |-> "errors", v |-> Errs(arg.vals)]>> ELSE <<>>)
        dd == Disp(w1, ctx.self, ms)
        w2 == dd[1]
        isValid == ~Invalid(Errs(arg.vals))
    IN IF ~arg.sub THEN Result(w2, dd[2], <<>>)
       ELSE IF isValid THEN
           \* executeSubmit(): onSubmit(state.values), state of the last commit
           LET vs == IF "validated" \in Fixes THEN arg.vals ELSE Cur(w2)
           IN Result([w2 EXCEPT !.nextId = @ + 1,
                      !.submitted = Append(@, [vals |-> vs])],
                     dd[2], <<Task("onSubmit", w.nextId)>>)
       ELSE LET clear == w.mounted /\ ("count" \notin Fixes \/ w.runsS = 1)
                d2 == IF clear THEN Disp(w2, ctx.self, <<[t |-> "subEnd"]>>) ELSE <<w2, <<>>>>
            IN Result([d2[1] EXCEPT !.runsS = @ - 1], dd[2] \o d2[2], <<>>)

SetField(w, f, v) == [w EXCEPT !.dom = [@ EXCEPT ![f] = v],
                               !.intent = [@ EXCEPT ![f] = v], !.chgd = TRUE,
                               !.nChg = @ + 1]

Act(type, action, ctx, w) ==
  CASE action = <<"setup", "mounted">> -> Nothing([w EXCEPT !.mounted = TRUE])
    [] action = <<"cleanup", "mounted">> -> Nothing([w EXCEPT !.mounted = FALSE])
    [] action = <<"setup", "sync">> -> Nothing([w EXCEPT !.seen = w.st])
    [] action = <<"cleanup", "sync">> -> Nothing(w)
    [] action = <<"cleanup", "reinit">> -> Nothing(w)
    [] action = <<"setup", "reinit">> ->
         \* useEffect: enableReinitialize and initialValues changed -> resetForm()
         IF Reinitialize /\ w.mounted /\ ctx.props.init # w.initv
         THEN LET v == InitVals(ctx.props.init)
                  dd == Disp(w, ctx.self, <<[t |-> "reset", v |-> v,
                                           sub |-> "epoch" \in Fixes /\ w.runsS > 0,
                                           val |-> "epoch" \in Fixes /\ w.runsV > 0]>>)
              IN Result([dd[1] EXCEPT !.initv = ctx.props.init, !.dom = v, !.intent = v,
                                      !.chgd = FALSE, !.epoch = @ + 1], dd[2], <<>>)
         ELSE Nothing(w)
    [] action = <<"event", "reload">> ->
         IF w.nLoad >= MaxLoads THEN Nothing(w)
         ELSE Result([w EXCEPT !.nLoad = @ + 1], <<Set(ctx.self, "init", 1)>>, <<>>)
    [] action = <<"event", "close">> ->
         IF w.nClose >= MaxCloses THEN Nothing(w)
         ELSE Result([w EXCEPT !.nClose = @ + 1], <<Set(ctx.self, "open", FALSE)>>, <<>>)
    [] action \in {<<"event", "typeA">>, <<"event", "typeB">>} ->
         \* handleChange -> setFieldValue(name, value): dispatch, then
         \* validateFormWithHighPriority(setIn(state.values, name, value))
         IF w.nChg >= MaxChanges THEN Nothing(w)
         ELSE LET f == IF action[2] = "typeA" THEN "a" ELSE "b"
                  v == 1 - w.dom[f]
                  w0 == SetField(w, f, v)
                  vals == [Cur(w) EXCEPT ![f] = v]
                  dd == Disp(w0, ctx.self,
                           <<[t |-> "field", f |-> f, v |-> v], [t |-> "validating", v |-> TRUE]>>)
              IN Result(StartV(dd[1], vals, FALSE), dd[2], <<VTask(w, vals, FALSE)>>)
    [] action = <<"event", "fill">> ->
         \* two setFieldValue calls in one handler (or in two effects of one commit)
         IF w.nChg >= MaxChanges THEN Nothing(w)
         ELSE LET w0 == [w EXCEPT !.dom = [a |-> 1, b |-> 1], !.intent = [a |-> 1, b |-> 1],
                                   !.chgd = TRUE, !.nChg = @ + 1]
                  vals1 == [Cur(w) EXCEPT !.a = 1]
                  d1 == Disp(w0, ctx.self,
                           <<[t |-> "field", f |-> "a", v |-> 1], [t |-> "validating", v |-> TRUE]>>)
                  w1 == StartV(d1[1], vals1, FALSE)
                  vals2 == [Cur(w1) EXCEPT !.b = 1]
                  d2 == Disp(w1, ctx.self,
                           <<[t |-> "field", f |-> "b", v |-> 1], [t |-> "validating", v |-> TRUE]>>)
              IN Result(StartV(d2[1], vals2, FALSE), d1[2] \o d2[2],
                        <<VTask(w, vals1, FALSE), VTask(w1, vals2, FALSE)>>)
    [] action = <<"event", "fillFn">> ->
         \* setValues(v => ({...v, a: 1})); setValues(v => ({...v, b: 1}))
         IF w.nChg >= MaxChanges THEN Nothing(w)
         ELSE LET w0 == [w EXCEPT !.dom = [a |-> 1, b |-> 1], !.intent = [a |-> 1, b |-> 1],
                                   !.chgd = TRUE, !.nChg = @ + 1]
                  vals1 == [Cur(w) EXCEPT !.a = 1]
                  d1 == Disp(w0, ctx.self,
                           <<[t |-> "values", v |-> vals1], [t |-> "validating", v |-> TRUE]>>)
                  w1 == StartV(d1[1], vals1, FALSE)
                  vals2 == [Cur(w1) EXCEPT !.b = 1]
                  d2 == Disp(w1, ctx.self,
                           <<[t |-> "values", v |-> vals2], [t |-> "validating", v |-> TRUE]>>)
              IN Result(StartV(d2[1], vals2, FALSE), d1[2] \o d2[2],
                        <<VTask(w, vals1, FALSE), VTask(w1, vals2, FALSE)>>)
    [] action = <<"event", "blur">> ->
         \* handleBlur -> setFieldTouched -> validateFormWithHighPriority(state.values)
         IF w.nBlur >= MaxBlurs THEN Nothing(w)
         ELSE LET vals == Cur(w)
                  dd == Disp([w EXCEPT !.nBlur = @ + 1, !.chgd = TRUE], ctx.self,
                                 <<[t |-> "validating", v |-> TRUE]>>)
              IN Result(StartV(dd[1], vals, FALSE), dd[2], <<VTask(w, vals, FALSE)>>)
    [] action = <<"event", "submit">> ->
         \* submitForm: SUBMIT_ATTEMPT, then validateFormWithHighPriority()
         IF w.nSub >= MaxSubmits THEN Nothing(w)
         ELSE LET vals == Cur(w)
                  dd == Disp([w EXCEPT !.nSub = @ + 1, !.runsS = @ + 1, !.chgd = TRUE], ctx.self,
                                 <<[t |-> "attempt"], [t |-> "validating", v |-> TRUE]>>)
              IN Result(StartV(dd[1], vals, TRUE), dd[2], <<VTask(w, vals, TRUE)>>)
    [] action[1] = "task" /\ action[2] = "validate" -> Done(w, ctx, action[3])
    [] action[1] = "task" /\ action[2] = "onSubmit" ->
         \* .then(() => { if (isMounted.current) dispatch(SUBMIT_SUCCESS) })
         LET w1 == [w EXCEPT !.runsS = @ - 1]
             clear == ~("count" \in Fixes) \/ w.runsS = 1
             dd == IF w.mounted /\ clear
                   THEN Disp(w1, ctx.self, <<[t |-> "subEnd"]>>) ELSE <<w1, <<>>>>
         IN Result(dd[1], dd[2], <<>>)

ApplyFn(fn, v, a) == IF fn = "inc" THEN v + 1 ELSE v

\* ---- what must hold ----
AtRest == Quiescent /\ tasks = <<>> /\ world.mounted     \* a form that is on screen

\* Once a validation has run and every validation has answered, the errors on
\* screen are those of the values on screen.
ErrorsMatchValues ==
    (AtRest /\ world.chgd) => world.seen.errors = Errs(world.seen.values)

\* A form that was reset and has not been validated since shows no errors.
ResetIsClean ==
    (AtRest /\ ~world.chgd) => world.seen.errors = NoErr

\* The form shows the values the user wrote, every write kept.
ValuesKeepWrites ==
    AtRest => world.seen.values = world.intent

\* isValidating says whether a validation is in flight.
ValidatingMatchesRuns ==
    (Quiescent /\ world.mounted) => world.seen.isValidating = (world.runsV > 0)

\* isSubmitting says whether a submit is in flight.
SubmittingMatchesRuns ==
    (Quiescent /\ world.mounted) => world.seen.isSubmitting = (world.runsS > 0)

\* onSubmit never gets values that fail the validation.
SubmitsValidValues ==
    \A i \in DOMAIN world.submitted : ~Invalid(Errs(world.submitted[i].vals))

\* Nothing is dispatched after the form unmounted (the isMounted guards).
NoLateDispatch == ~world.late

Small == Bounded(2, 5)

Brief ==
    [tasks |-> [n \in DOMAIN tasks |-> <<tasks[n].name, tasks[n].arg>>],
     ref |-> world.st, shown |-> world.seen,
     runs |-> <<world.runsV, world.runsS>>, intent |-> world.intent,
     submitted |-> world.submitted]
=============================================================================
