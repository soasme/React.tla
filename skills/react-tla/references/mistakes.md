# Modelling mistakes

Each of these makes a check pass that should fail, or fail for a reason React
does not have.

**Reading the wrong value.** `ctx.state` is what the closure captured. The last
argument of `Do` is the world now. A module variable, or a `ref.current`, is
current (`world`, `ReadRef`), and state is not. `setX(x + 1)` is `Set` with
`ctx.state`, and `setX(v => v + 1)` is `Update`.

**Using `Cancel` for work that still happens.** `Cancel` makes the task never
finish. That is right for `if (!ignore) setData(d)` when the callback does
nothing else. If the request still reaches the server, the promise still
resolves into a variable, or anything runs outside the `if`, keep the task and
record the flag in `world`, then test it when the task finishes.

**Matching the wrong task.** `Cancel` takes this instance's tasks whose name and
`arg` equal the ones given, all of them.

**`arg`s of two kinds.** "Attempted to compare" or "Attempted to check equality"
from `Cancel` or your own `SelectSeq` over `tasks` means TLC met two `arg`s such
as `1` and `<<1, "end">>`. Give the tasks of one name, and of one `Cancel` set,
`arg`s of one kind, and compare `name` before `arg` in your own operators.

**A variable inside an effect is one per run.** StrictMode and a change of
dependencies make several runs, each with its own `let`. Give each run a number
from a counter in `world`, pass it as the task's `arg`, and keep what the run
owns under that number. The cleanup finds its run through `world`, keyed by
`ctx.self` or by `ctx.props` and `ctx.state`.

**Nothing ever unmounts.** `Spec` does not unmount the root. To check what
happens on unmount, add a parent with a button that stops rendering the child
(`IF state.open THEN Element("Child", NoProps) ELSE Hole`), or changes its
`key`.

**Forgetting StrictMode.** In development, effects run setup, cleanup, setup,
and renders run twice. An invariant that counts setups, and not what is live,
fails for that alone.

**One click only.** A handler that is offered in `events` can run any number of
times, between any two other steps. Do not remove it while a request is in
flight unless the code disables the button. Bound the number of times with a
count in `world` or in state.

**An invariant that is checked too early.** Between a click and the commit the
state is old, and between a commit and its passive effects the world is. Guard
with `Quiescent`, and with `tasks = <<>>` if it is about the end result.

**An invariant that cannot fail.** `\A p \in Instances("Nmae")` is true of an
empty set. See that each invariant fails once, on a broken model.

**Growth without end.** Counters, lists and mounts need a bound, through the
events offered or `CONSTRAINT`. A `CONSTRAINT` cuts behaviour, so say in the report
what it cuts.

**Objects and identity.** TLA+ values have no identity. For a prop that is a new
object or function each render, leave `Memo` off, and list in `deps` whatever
changes it.
