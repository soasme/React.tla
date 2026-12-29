------------------------- MODULE ReduxSelectorFixed -------------------------
(* ReduxSelector with the fix: compare the new selection only with the last   *)
(* one of the same selector and store (Keep = TRUE in the cfg).               *)
EXTENDS ReduxSelector
====
