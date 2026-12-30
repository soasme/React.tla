--------------------------- MODULE TearingEvent ----------------------------
\* Tearing.tla with the price changed by a listener of an event of the world.
EXTENDS Tearing

Listening(type, action, ctx, w) ==
    CASE action = <<"setup", "show">> ->
           Result(w, <<Listen(ctx.self, "tick"),
                       Transition(Set(ctx.self, "shown", 1))>>, <<>>)
      \* It renders no one: it changes the price and writes a ref.
      [] action = <<"event", "tick">> ->
           Result([w EXCEPT !.price = 2], <<SetRef(ctx.self, "ticked", 1)>>, <<>>)
      [] OTHER -> Nothing(w)

Ticks(w) == IF w.price = 1 THEN {Result(w, <<DispatchEvent("tick")>>, <<>>)} ELSE {}
=============================================================================
