---- MODULE DebounceLib ----
(***************************************************************************)
(* use-debounce 10.1.3, useDebouncedCallback, as operators on the hook's    *)
(* refs. A `lib` record holds what the hook keeps in useRef:               *)
(*   mounted, lastCall, lastInvoke (lastCallTime, lastInvokeTime),         *)
(*   args (lastArgs; <<>> is null), timer (timerId; 0 is null),            *)
(*   due (when that timer fires), seq (counts the timers started).         *)
(* Time is the number `now`, in the world. A timer is a React.tla Task that *)
(* may only finish when now >= due (see TimerDue in the models).           *)
(*                                                                         *)
(* Source: https://github.com/xnimorz/use-debounce/blob/10.1.3/src/useDebouncedCallback.ts *)
(* Each operator names the part of that file it follows.                    *)
(***************************************************************************)
EXTENDS Naturals, Sequences

CONSTANTS Wait, MaxWait, Leading, Trailing, FlushOnExit
CONSTANT Fixed   \* TRUE: timerExpired clears timerId and lastArgs when it returns because of unmount
\* MaxWait = 0 stands for no maxWait option (maxing = false).

Maxing == MaxWait > 0
MaxW == IF MaxWait > Wait THEN MaxWait ELSE Wait

LibInit == [mounted |-> TRUE, lastCall |-> 0, lastInvoke |-> 0, args |-> <<>>,
            timer |-> 0, due |-> 0, seq |-> 0]

\* shouldInvoke(time). The clock never goes backwards here.
ShouldInvoke(lib, t) ==
    IF ~lib.mounted THEN FALSE
    ELSE \/ lib.lastCall = 0
         \/ t - lib.lastCall >= Wait
         \/ Maxing /\ t - lib.lastInvoke >= MaxW

\* What an operator returns: the new refs, the invocations of func, whether a
\* timer started (it is the one in lib.timer) and the timer to clear.
M0(lib) == [lib |-> lib, inv |-> <<>>, start |-> FALSE, clear |-> 0]

\* startTimer(pendingFunc, wait): clearTimer, then setTimeout.
StartTimerM(m, t, wait) ==
    [m EXCEPT !.clear = m.lib.timer, !.start = TRUE,
              !.lib = [m.lib EXCEPT !.timer = m.lib.seq + 1, !.seq = m.lib.seq + 1, !.due = t + wait]]

\* invokeFunc(time)
InvokeM(m, t, why) ==
    [m EXCEPT !.inv = Append(@, [v |-> Head(m.lib.args), at |-> t, why |-> why]),
              !.lib = [m.lib EXCEPT !.lastInvoke = t, !.args = <<>>]]

\* trailingEdge(time)
TrailingEdgeM(m, t, why) ==
    LET m1 == [m EXCEPT !.lib = [m.lib EXCEPT !.timer = 0]]
    IN IF Trailing /\ m1.lib.args # <<>>
       THEN InvokeM(m1, t, why)
       ELSE [m1 EXCEPT !.lib = [m1.lib EXCEPT !.args = <<>>]]

\* The debounced function, called with v.
CallM(lib, t, v) ==
    LET isInvoking == ShouldInvoke(lib, t)
        m0 == M0([lib EXCEPT !.args = <<v>>, !.lastCall = t])
    IN CASE isInvoking /\ lib.timer = 0 /\ lib.mounted ->
              LET m1 == StartTimerM([m0 EXCEPT !.lib.lastInvoke = t], t, Wait)
              IN IF Leading THEN InvokeM(m1, t, "leading") ELSE m1
         [] isInvoking /\ Maxing ->
              InvokeM(StartTimerM(m0, t, Wait), t, "maxWait")
         [] lib.timer = 0 -> StartTimerM(m0, t, Wait)
         [] OTHER -> m0

\* timerExpired(), when the timer has fired.
TimerM(lib, t) ==
    LET since == t - lib.lastCall
        sinceInvoke == t - lib.lastInvoke
        left == Wait - since
        remaining == IF Maxing /\ MaxW - sinceInvoke < left THEN MaxW - sinceInvoke ELSE left
    IN IF ShouldInvoke(lib, t) THEN TrailingEdgeM(M0(lib), t, "trailing")
       ELSE IF ~lib.mounted THEN M0(IF Fixed THEN [lib EXCEPT !.timer = 0, !.args = <<>>] ELSE lib)
       ELSE StartTimerM(M0(lib), t, remaining)

\* debounced.flush()
FlushM(lib, t, why) ==
    IF lib.timer = 0 THEN M0(lib)
    ELSE TrailingEdgeM([M0(lib) EXCEPT !.clear = lib.timer], t, why)

\* debounced.cancel()
CancelM(lib) ==
    [M0([lib EXCEPT !.lastInvoke = 0, !.args = <<>>, !.lastCall = 0, !.timer = 0])
        EXCEPT !.clear = lib.timer]

\* The hook's own useEffect(() => { mounted.current = true; return cleanup }, []).
SetupM(lib) == M0([lib EXCEPT !.mounted = TRUE])
CleanupM(lib, t) ==
    LET m == IF FlushOnExit THEN FlushM(lib, t, "exit") ELSE M0(lib)
    IN [m EXCEPT !.lib = [m.lib EXCEPT !.mounted = FALSE]]
====
