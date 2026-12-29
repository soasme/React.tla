---------------------------- MODULE SonnerHolds ----------------------------
(***************************************************************************)
(* Sonner.tla under bounds in which three of its invariants hold: the app  *)
(* calls toast() and toast.dismiss() up to twice, on two ids (one with a   *)
(* duration, one without), the second frame of a dismissal is the same     *)
(* frame as the first, nobody clicks, hovers or focuses.                   *)
(*                                                                         *)
(*   StoreMatchesScreen   toast.getToasts() is what is on screen           *)
(*   HeightsMatchToasts   a toast that is shown has a place in the stack,  *)
(*                        and one that is gone has none                    *)
(*   TimerRunsWhenIdle    a toast with a duration has its timer running    *)
(*                                                                         *)
(* The other invariants fail within these bounds (see Sonner.cfg and the   *)
(* README), so a pass here says only that these three are not what breaks. *)
(***************************************************************************)
EXTENDS Sonner
=============================================================================
