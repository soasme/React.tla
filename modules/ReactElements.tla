---------------------------- MODULE ReactElements ----------------------------
(***************************************************************************)
(* What a component is written with: elements, hooks' updates, effects and *)
(* the result of an effect or a handler.                                   *)
(***************************************************************************)
EXTENDS Integers, Sequences, TLC

(* Internal to React: f on these keys only, made without [x \in keys |-> f[x]]: *)
(* Manyan 0.38.0 may keep that as a function it cannot select a .field of.     *)
RECURSIVE RestrictRecord(_, _)
RestrictRecord(f, keys) ==
    IF keys = {} THEN <<>>
    ELSE LET k == CHOOSE x \in keys : TRUE
         IN (k :> f[k]) @@ RestrictRecord(f, keys \ {k})

----------------------------------------------------------------------------
(* Elements: what Render returns as children. *)

\* A key of "" is no key: the element is matched by its position.
NoKey == ""
NoProps == [none |-> TRUE]

\* owner: the component whose render made the element, when a prop holds it.
Unowned == <<>>

KeyedElement(type, key, props) ==
    [type |-> type, key |-> key, props |-> props, memo |-> FALSE,
     fallback |-> <<>>, children |-> <<>>, owner |-> Unowned]

Element(type, props) == KeyedElement(type, NoKey, props)

\* Any value can be a prop, and DOMAIN fails on a number: so look at the text
\* first, which starts with [ for a record.
IsElement(value) ==
    /\ SubSeq(ToString(value), 1, 1) = "["
    /\ {"type", "key", "props", "owner"} \subseteq DOMAIN value

\* The element of a component wrapped in React.memo.
Memo(element) == [element EXCEPT !.memo = TRUE]

(* Props that are new in every render of the owner, as `threshold={[0, 1]}`  *)
(* or `style={{}}` written in JSX: `FreshProps(fields, props)` adds those   *)
(* to props. Each render of the owner that makes the element gives them a    *)
(* value that differs from the one the committed instance has, so `=` (as   *)
(* `!==` in JS) tells the previous props from the next, and Memo does not    *)
(* bail out. An owner that does not render keeps them, and so does an      *)
(* element that a component passes on from its props. Compare only the      *)
(* previous and the next props: a value is not told from one two renders    *)
(* before.                                                                   *)
FreshProps(fields, props) == ("$fresh" :> fields) @@ props

\* `false` in JSX: nothing, but it keeps its position among its siblings.
Hole == Element("$hole", NoProps)

\* <Suspense key={key} fallback={fallback}>{children}</Suspense>
Suspense(key, fallback, children) ==
    [KeyedElement("$suspense", key, NoProps) EXCEPT
        !.fallback = fallback, !.children = children]

\* Text on the page. Only Text and Host elements make up the HTML that server
\* rendering and hydration compare.
Text(value) == KeyedElement("$text", NoKey, [value |-> value])

(* RootElement <- Hydrate(serverWorld, element): the server renders element *)
(* to HTML reading serverWorld (renderToString), and hydrateRoot() then     *)
(* takes it over, with InitialWorld. A store's server snapshot is that of   *)
(* serverWorld. If the HTML differs outside Suspense, React renders the     *)
(* root again from nothing and calls onRecoverableError: Do gets            *)
(* <<"recoverableError">> for the root. Suspense boundaries that suspend on *)
(* the server render their fallback HTML and recover on the client; ready   *)
(* boundaries hydrate selectively.                                          *)
Hydrate(serverWorld, element) ==
    [KeyedElement("$hydrate", NoKey, [world |-> serverWorld, stream |-> FALSE])
        EXCEPT !.children = <<element>>]

(* RootElement <- StreamHydrate(serverWorld, streamWorld, element):         *)
(* renderToPipeableStream() + hydrateRoot(). The server renders the shell   *)
(* reading serverWorld; Suspense boundaries that suspend send their         *)
(* fallback HTML and later stream their content rendered with streamWorld,  *)
(* in any order. React selectively hydrates each boundary once its HTML is  *)
(* present.                                                                 *)
StreamHydrate(serverWorld, streamWorld, element) ==
    [KeyedElement("$hydrate", NoKey,
                  [world |-> serverWorld, stream |-> TRUE, ready |-> streamWorld])
        EXCEPT !.children = <<element>>]

(* RootElement <- WithTasks(<<Task(name, arg), ...>>, element): work that  *)
(* was started before root.render(), such as the storage.getItem of a      *)
(* store created at module level. It can finish before the first render or *)
(* at any time after. It belongs to the world: Do gets                     *)
(* <<"task", name, arg>> with "$world" as the type.                        *)
WithTasks(tasks, element) ==
    [KeyedElement("$tasks", NoKey, [tasks |-> tasks]) EXCEPT !.children = <<element>>]

(* RootElement <- EventsWhenQuiescent(element): offer handler events,      *)
(* form submits and Env steps only when React is Quiescent (no pending     *)
(* renders, retries or passive effects), and disable mid-transition Tear.  *)
(* Composes with WithClock, WithTasks and Hydrate in any order.            *)
EventsWhenQuiescent(element) ==
    [KeyedElement("$quiescent", NoKey, NoProps) EXCEPT !.children = <<element>>]

----------------------------------------------------------------------------
(* What Render returns. *)

\* events: the names of the handlers this render attaches.
Output(children, effects, events) ==
    [suspend |-> FALSE, error |-> FALSE, children |-> children,
     effects |-> effects, events |-> events]

\* Output whose offered events also depend on the current world without
\* waiting for a render. When events are enumerated, React offers
\* events \cup Apply(fn, world, ctx), where ctx has self, parent, root, props,
\* state, live refs (for ReadRef), and context for a class using WithContext.
WithEvents(output, fn) == ("eventFn" :> fn) @@ output

\* The component reads something that is not ready (use(), React.lazy).
Suspend == [suspend |-> TRUE, error |-> FALSE, children |-> <<>>,
            effects |-> <<>>, events |-> {}]

\* The component reads a promise that has not settled yet. The Suspense
\* boundary above it retries only when (name, arg) settles: through a Shared
\* task of that name and arg, or Resolve(name, arg) in a Result's updates.
SuspendOn(name, arg) == [wait |-> [name |-> name, arg |-> arg]] @@ Suspend

(* The component throws while it renders. The nearest class with           *)
(* "getDerivedStateFromError" above it catches: see ClassState. Without    *)
(* one, the whole tree is removed. A render that throws is not in the log. *)
Throw == [Suspend EXCEPT !.suspend = FALSE, !.error = TRUE]

(* Render-phase state updates of a function component (derived state from  *)
(* props): React discards this pass's output, applies updates in order to  *)
(* this component's own hooks, and calls Render again at once (up to 25    *)
(* re-renders before throwing, as React's RE_RENDER_LIMIT).                *)
Rerender(updates) ==
    [suspend |-> FALSE, error |-> FALSE, children |-> <<>>,
     effects |-> <<>>, events |-> {}, rerender |-> updates]

(* Effects. deps is the dependency array as a sequence: <<>> runs on mount *)
(* only. The order in the sequence is the order of the hooks.              *)
LayoutEffect(id, deps) ==
    [kind |-> "layout", id |-> id, deps |-> deps, always |-> FALSE, tag |-> ""]
PassiveEffect(id, deps) == [LayoutEffect(id, deps) EXCEPT !.kind = "passive"]
(* useInsertionEffect. It runs in the commit before refs are attached and   *)
(* layout effects are set up. The commit takes one component at a time,     *)
(* children first: its insertion cleanups and setups, then its layout       *)
(* cleanups. StrictMode does not replay it, and Suspense and Activity leave *)
(* it in place when they hide the component. A deleted component's cleanups *)
(* run before its layout cleanups on React 19, and in hook order on React   *)
(* 18, which skips them if Suspense was hiding it. It must not update state.*)
InsertionEffect(id, deps) == [LayoutEffect(id, deps) EXCEPT !.kind = "insertion"]
(* useEffectEvent, React 19.2 and later: list UseEffectEvent among the      *)
(* effects of Output. A commit that renders the component gives its effect  *)
(* events that render's closure before it runs any effect or cleanup. In    *)
(* Do, EffectEventCtx(ctx) is what such a function reads: self, props and   *)
(* state of the latest committed render, for the body written in place of   *)
(* the call, with the refs as they are now. It stays after the component is *)
(* gone. ReactMajor = 18 fails the check.                                   *)
UseEffectEvent ==
    [LayoutEffect("$event", <<>>) EXCEPT !.kind = "event", !.always = TRUE]
EffectEventCtx(ctx) ==
    IF Assert("$event" \in DOMAIN ctx.refs,
              "EffectEventCtx needs UseEffectEvent among the effects of the component")
    THEN ctx.refs["$event"] @@ [refs |-> ctx.refs, dom |-> ctx.dom, committed |-> ctx.committed]
    ELSE ctx
\* An effect with no dependency array runs after every render.
EveryRender(effect) == [effect EXCEPT !.always = TRUE]

(* A ref callback, ref={callback}. It attaches and detaches as a layout    *)
(* effect does: Do gets <<"setup", id>> for the call with the element and  *)
(* <<"cleanup", id>> for the call with null. deps are those of its         *)
(* useCallback; wrap it in EveryRender for a function written inline.      *)
RefCallback(id, deps) == [LayoutEffect(id, deps) EXCEPT !.tag = "ref"]
\* One that returns a cleanup, which <<"cleanup", id>> then stands for.
\* React 19 only: ReactMajor = 18 fails the check.
RefCallbackWithCleanup(id, deps) == [RefCallback(id, deps) EXCEPT !.tag = "ref+cleanup"]

(* createPortal(children, container, key). The children are part of this   *)
(* tree: effects, context, errors and Suspense follow it as for any other. *)
(* Which container they are in is not modelled; the key names it.          *)
Portal(key, children) ==
    [KeyedElement("$portal", key, NoProps) EXCEPT !.children = children]

(* <form action={...}>{children}</form>, React 19. Submitting it runs       *)
(* Do(type, <<"submit", name>>, ctx, world) of the component that rendered  *)
(* it, in a transition, as React calls a form action. An action that awaits *)
(* lists an Action task in its result. UseFormStatus is useFormStatus's     *)
(* `pending`: TRUE below a form whose action is running, else FALSE.        *)
Form(name, children) ==
    [KeyedElement("$form", NoKey, [form |-> name]) EXCEPT !.children = children]
UseFormStatus(name) ==
    [kind |-> "context", name |-> name, context |-> "$formStatus",
     default |-> [pending |-> FALSE, data |-> 0]]

(* <Activity mode={mode}>{children}</Activity>, mode "visible" or "hidden". *)
(* React 19 only: ReactMajor = 18 fails the check. A hidden subtree keeps   *)
(* its state, has no effects or refs set up, and renders after everything   *)
(* else.                                                                    *)
Activity(mode, children) ==
    [KeyedElement("$activity", NoKey, [mode |-> mode]) EXCEPT !.children = children]

\* <Context.Provider value={value}>{children}</Context.Provider>
Provider(context, value, children) ==
    [KeyedElement("$provider", NoKey, [context |-> context, value |-> value])
        EXCEPT !.children = children]

\* A DOM element with a ref callback, such as <div ref={ref}>{children}</div>.
\* A new key is a new node: the old one's ref is detached and the new one's
\* attached in the same commit.
KeyedHost(key, ref, children) ==
    [KeyedElement("$host", key, [ref |-> ref, attrs |-> NoProps]) EXCEPT !.children = children]
Host(ref, children) == KeyedHost(NoKey, ref, children)

(* A DOM element with attributes, a record, such as                       *)
(* <div aria-selected={x}>{children}</div>: DomElement has no ref, and    *)
(* WithAttributes gives them to a Host. An attribute keeps values of one  *)
(* kind, which TLC needs to compare them.                                 *)
NoHostRef == [tag |-> "none"]
WithAttributes(element, attrs) == [element EXCEPT !.props.attrs = attrs]
DomElement(attrs, children) == WithAttributes(Host(NoHostRef, children), attrs)


----------------------------------------------------------------------------
(* State updates. self is ctx.self, the instance that owns the hook. *)

\* No instance: what a field of world or state that is to hold a ctx.self holds
\* until then. TLC compares it with one, which it cannot do with "none" or 0.
\* No instance is ever this one, so an update to it is dropped.
NoInstance == [path |-> <<>>, gen |-> 0]

\* The instance currently rendering, for Set/Update/Reduce inside Rerender.
Self == [path |-> <<>>, gen |-> -1]

\* setHook(value)
Set(self, hook, value) ==
    [to |-> self, hook |-> hook, fn |-> "set", arg |-> value, trans |-> FALSE,
     eager |-> TRUE]

\* setHook(old => Apply(fn, old, arg))
Update(self, hook, fn, arg) ==
    [to |-> self, hook |-> hook, fn |-> fn, arg |-> arg, trans |-> FALSE,
     eager |-> TRUE]

\* dispatch(action) of useReducer: the next state is Apply(reducer, old,
\* action), worked out when the component renders. So unlike setHook, a
\* dispatch that changes nothing is not dropped at once: it always renders.
Reduce(self, hook, reducer, action) ==
    [Update(self, hook, reducer, action) EXCEPT !.eager = FALSE]

\* The same Update or Reduce, with the current world passed to Apply as
\* Apply(fn, old, [arg |-> arg, world |-> world]). On an empty queue,
\* WithWorld(Update) computes eagerState at dispatch and reuses it at render;
\* WithWorld(Reduce) (or an Update on a non-empty queue) runs at render.
WithWorld(update) == [readsWorld |-> TRUE] @@ update

\* this.setState(next, callback) on a class component: Do gets
\* <<"setStateCallback", id>> in the commit that applies this update, after
\* componentDidUpdate (and even when shouldComponentUpdate returns FALSE).
\* Fails the check on a function component.
WithCallback(update, id) == [callback |-> id] @@ update

\* The same update made inside startTransition.
Transition(update) == [update EXCEPT !.trans = TRUE]

\* const [isPending, startTransition] = useTransition(): isPending is a field
\* of InitState that starts FALSE, and this is startTransition(() => updates).
StartTransition(self, isPending, updates) ==
    <<Set(self, isPending, TRUE),
      Transition(Set(self, isPending, FALSE))>>
    \o [i \in DOMAIN updates |-> Transition(updates[i])]

----------------------------------------------------------------------------
(* Refs, useRef. ref.current is read when the code runs, not when the      *)
(* component rendered: ReadRef in Do sees the latest SetRef.              *)

\* ref.current = value, among the updates of a Result.
SetRef(self, name, value) ==
    [to |-> self, hook |-> name, fn |-> "$ref", arg |-> value]

\* ref.current, for a useRef(initial). ctx is the one Do was given.
ReadRef(ctx, name, initial) ==
    IF name \in DOMAIN ctx.refs THEN ctx.refs[name] ELSE initial

----------------------------------------------------------------------------
(***************************************************************************)
(* A ref passed to a component: forwardRef, or the ref prop of React 19.   *)
(* The parent renders WithRef(element, "r"), and the child finds it as      *)
(* props.ref, to use or to pass on as [ref |-> props.ref]. The child lists  *)
(* ImperativeHandle(id, ForwardedRef(props), deps) among its effects, in    *)
(* hook order. ReadRef(ctx, "r", NoHandle) in the parent is then the        *)
(* handle, and its ctx that of the render that made it, so                  *)
(* handle.ctx.state.n is what a method closing over n returns. To call a    *)
(* method, put Invoke(handle, method, arg) among the updates: the child's   *)
(* Do gets <<"method", id, method, arg>> with that ctx. On NoHandle it does *)
(* nothing, as ref.current?.method() does.                                  *)
(***************************************************************************)
WithRef(element, name) == [element EXCEPT !.props = ("$ref" :> name) @@ @]

NoRef == [none |-> TRUE]
NoHandle == [none |-> TRUE]

ForwardedRef(props) == IF "ref" \in DOMAIN props THEN props.ref ELSE NoRef

\* useImperativeHandle. React adds the ref to the dependency array.
ImperativeHandle(id, ref, deps) ==
    [LayoutEffect(id, Append(deps, ref)) EXCEPT !.tag = "handle"]

Invoke(handle, method, arg) ==
    [fn |-> "$invoke", handle |-> handle, method |-> method, arg |-> arg]

----------------------------------------------------------------------------
(* Hooks whose value a render works out. InitState returns them with the   *)
(* state, WithHooks([items |-> <<>>], <<UseMemo("total", <<"items">>)>>),  *)
(* and each gets a field of the state, in that order.                      *)
WithHooks(state, hooks) == state @@ ("$hooks" :> hooks)

(* Refs that a render reads. InitState names them with each useRef's       *)
(* initial value, WithReads([open |-> FALSE], [first |-> TRUE]), and each   *)
(* gets a field of the state: ref.current when the render ran. Its effects *)
(* and handlers keep it in ctx.state; ReadRef(ctx, ..) reads the live ref. *)
WithReads(state, reads) == state @@ ("$reads" :> reads)

(* useId. The value stands for React's string: it can be compared, passed   *)
(* down and listed in deps, and it is the same on the server and after      *)
(* hydration. An instance keeps it, and no other instance, or a later one   *)
(* at the same place, has it. Its text is not modelled.                     *)
UseId(name) == [kind |-> "id", name |-> name]

(* The instance's own ctx.self ([path, gen]), available as state.name in  *)
(* Render (and in UseMemo / StoreSubscription deps), so Render can read   *)
(* per-instance data from world keyed by ctx.self.                        *)
UseSelf(name) == [kind |-> "self", name |-> name]

(* A snapshot of world taken during render, stored as state.name in       *)
(* Render and ctx.state.name in that render's effects, cleanups,          *)
(* handlers, tasks, and UseEffectEvent (and usable in later UseMemo       *)
(* deps). Apply(name, world, arg) runs against the same world Render      *)
(* sees, where arg is props (or [self, props] under PerInstance, or       *)
(* [self, props, refs, inRender] under WithRefs). Unlike                  *)
(* UseSyncExternalStore, world changes do not re-render the component,    *)
(* bailouts keep the last render's snapshot, and dropped renders never    *)
(* commit it. Copy it into a ref with EveryRender(LayoutEffect(..)) and   *)
(* SetRef(ctx.self, "latest", ctx.state.name) for useEventCallback /      *)
(* useLatest.                                                             *)
UseWorld(name) == [kind |-> "world", name |-> name]

(***************************************************************************)
(* A class component. InitState returns this.state through ClassState, with *)
(* the names of the methods the class defines, out of                       *)
(* "getDerivedStateFromProps", "shouldComponentUpdate",                     *)
(* "componentDidMount", "componentDidUpdate" and "componentWillUnmount".    *)
(* Wrap it in WithContext(.., context, default) for static contextType.     *)
(* this.setState is Set and Update, one for each field; WithCallback(u, id) *)
(* attaches a callback delivered to Do as <<"setStateCallback", id>> in     *)
(* the commit that applies that update. Do gets                             *)
(* <<"componentDidMount">>, <<"componentDidUpdate", prevProps, prevState>>  *)
(* or <<"componentWillUnmount">>, and ctx.props and ctx.state are           *)
(* this.props and this.state as they are now. (A task that finishes after   *)
(* the instance is gone sees those of the render that started it.)          *)
(* The two others go through Apply, with t the type:                        *)
(*   Apply("getDerivedStateFromProps", state, [type |-> t, props |-> p])    *)
(*     is the whole next state.                                             *)
(*   Apply("shouldComponentUpdate",                                         *)
(*         [type |-> t, props |-> this.props, state |-> this.state],        *)
(*         [props |-> nextProps, state |-> nextState])  is TRUE or FALSE.   *)
(* A class is an error boundary with "getDerivedStateFromError", where     *)
(*   Apply("getDerivedStateFromError", state, [type |-> t, props |-> p])    *)
(* is the next state, and may define "componentDidCatch".                  *)
(***************************************************************************)
ClassState(state, methods) == state @@ ("$class" :> methods)

\* static contextType = context, for a class component: wrap ClassState in
\* WithContext(.., context, default). The value is state.context in Render
\* and ctx.context in Do (live while mounted), while this.props and this.state
\* stay unchanged. Fails the check on a function component or if "context" is
\* already a field of the state.
WithContext(state, context, default) ==
    state @@ ("$context" :> [context |-> context, default |-> default])

\* React's own effect for the lifecycle methods of a class.
ClassEffect(prev) ==
    [EveryRender(LayoutEffect("class", prev)) EXCEPT !.tag = "class"]

(* useMemo. The value is Apply(name, state, props), and deps are the names *)
(* of the state and prop fields in the dependency array: a name that is    *)
(* missing leaves the value stale, as it does in React.                    *)
UseMemo(name, deps) == [kind |-> "memo", name |-> name, deps |-> deps]

\* useContext(context), where createContext(default) made the context.
UseContext(name, context, default) ==
    [kind |-> "context", name |-> name, context |-> context, default |-> default]

\* useSyncExternalStore. getSnapshot is Apply(name, world, props), and deps,
\* as for UseMemo, are those of the useCallback around subscribe. React
\* subscribes by itself: Do is not called, and a change of the world that
\* gives another snapshot renders the component at once. When subscribing
\* or unsubscribing does something, list StoreSubscription among the effects.
UseSyncExternalStore(name, deps) == [kind |-> "store", name |-> name, deps |-> deps]

\* A UseSyncExternalStore or UseWorld whose snapshot/reader is per instance:
\* Apply receives [self |-> self, props |-> props] instead of props, where
\* self is the instance's ctx.self.
PerInstance(store) == [perInstance |-> TRUE] @@ store

\* A UseSyncExternalStore or UseWorld whose snapshot/reader reads the
\* instance's refs and tells a render from a later check: Apply receives
\* [self |-> self, props |-> props, refs |-> refs, inRender |-> inRender],
\* where ReadRef(arg, refName, initial) reads the instance's ref and inRender
\* is TRUE during render and FALSE on store notifications, subscribe setup and
\* the consistency check before a transition commits.
WithRefs(store) == [refs |-> TRUE] @@ store

(* The subscribe of the UseSyncExternalStore called name, listed among the  *)
(* effects of Output where the hook is called: React subscribes in a        *)
(* passive effect, in hook order. Do gets <<"setup", name>> for subscribe   *)
(* and <<"cleanup", name>> for the unsubscribe it returned, at the deps the *)
(* hook declares. A change of the world renders the instance at once only   *)
(* between the two; after the setup React reads the snapshot again. Wrap it *)
(* in EveryRender for a subscribe function written inline. List it in every *)
(* render, as a hook is called in every render.                             *)
StoreSubscription(name) == [PassiveEffect(name, <<>>) EXCEPT !.tag = "subscribe"]

(* useDeferredValue of the state or prop field `of`: an urgent render      *)
(* keeps the old value, and a transition-priority render follows.          *)
UseDeferredValue(name, of) == [kind |-> "deferred", name |-> name, of |-> of, initial |-> <<>>]
\* With the initialValue argument, which the first render returns. React 19
\* only: ReactMajor = 18 fails the check.
UseDeferredValueFrom(name, of, initial) ==
    [UseDeferredValue(name, of) EXCEPT !.initial = <<initial>>]

----------------------------------------------------------------------------
(* What an effect, a cleanup or a handler does, returned by Do. *)

Result(world, updates, tasks) ==
    [world |-> world, updates |-> updates, tasks |-> tasks, cancel |-> {}]
Nothing(world) == Result(world, <<>>, <<>>)

\* Also give up this instance's tasks in flight that are in `tasks`: what an
\* AbortController or a `let ignore` flag does in a cleanup.
Cancel(result, tasks) == [result EXCEPT !.cancel = tasks]

(* An Env result that a discrete event of the browser causes, such as a    *)
(* click or the end of a touch: its updates, and those of its listeners,   *)
(* are urgent, as a handler's are. Without it they have the default        *)
(* priority, as those of a storage event, a timer or a message.            *)
Discrete(result) == [discrete |-> TRUE] @@ result

\* Asynchronous work (a fetch, a timer) that finishes later, in any order.
\* When it does, Do gets <<"task", name, arg>> with the ctx that started it,
\* so it sees the props and state of that render: a JavaScript closure.
Task(name, arg) == [name |-> name, arg |-> arg, action |-> FALSE, pending |-> ""]

(* setTimeout(fn, delay), as a task: Do gets <<"task", name, arg>> once    *)
(* delay units of time have passed, and only when no timer that is due      *)
(* earlier, or as early and started before it, is still in flight. Time     *)
(* passes (the step Elapse) only while a timer is in flight, React is       *)
(* Quiescent and no timer is due, so a Timer of delay 0, such as a message *)
(* on its way, is handled before any time passes. Units are yours: keep    *)
(* the numbers small. setInterval is a task that starts its Timer again.   *)
(* clearTimeout is Cancel or CancelNamed.                                  *)
Timer(name, arg, delay) == [left |-> delay, slack |-> 0] @@ Task(name, arg)
\* A timer that can run up to n units late, as in a busy or background tab:
\* time can pass while it is due.
Late(timer, n) == [timer EXCEPT !.slack = n]
IsTimer(task) == "left" \in DOMAIN task

(* RootElement <- WithClock(max, element): the variable clock counts the   *)
(* units of time passed, Date.now() in Do and in invariants. Time stops at *)
(* max. WithClock goes around WithTasks and Hydrate. Without it clock      *)
(* stays 0, and timers that start each other again make a finite model.    *)
WithClock(max, element) ==
    [KeyedElement("$clock", NoKey, [max |-> max]) EXCEPT !.children = <<element>>]

\* Also give up this instance's tasks in flight whose name is in `names`,
\* whatever their arg.
CancelNamed(result, names) ==
    ("cancelNames" :>
        (names \cup IF "cancelNames" \in DOMAIN result THEN result.cancelNames ELSE {}))
    @@ result

(* queueMicrotask(fn), or promise.then(fn) of a promise already resolved:  *)
(* Do gets <<"task", name, arg>>. Microtasks run in the order queued, once *)
(* React's synchronous work is done, and before any other task, event,     *)
(* render or passive effects. A handler's own updates render before the    *)
(* microtask it queues, as when setState comes first. On ReactMajor = 18   *)
(* the pending passive effects may also run first.                         *)
Microtask(name, arg) == [micro |-> TRUE] @@ Task(name, arg)
IsMicrotask(task) == "micro" \in DOMAIN task

(* A Task or Timer that finishes only when React is Quiescent: it never    *)
(* comes between two of React's own steps. Without it, a timer that is due *)
(* can run before the passive effects of a commit, as in a browser.        *)
WhenQuiescent(task) == [idle |-> TRUE] @@ task

(* Tasks made with InOrder that have one name finish in the order they were *)
(* started: the answers on one socket, the entries of a queue. Timers keep  *)
(* their own order (due time, then set order) and neither blocks the other. *)
InOrder(task) == [fifo |-> TRUE] @@ task

(* A message posted to another instance's channel (BroadcastChannel):       *)
(* delivered later, FIFO per (channel, sender, receiver), as                *)
(* <<"message", channel, message>> with the receiver's ctx and live refs.   *)
(* SetRef, Cancel/CancelNamed and new tasks belong to the receiver. If `to` *)
(* is no longer mounted, the message is dropped silently. Channel names     *)
(* take messages of one kind, and already-posted messages are not cancelled *)
(* by the sender's Cancel or CancelNamed.                                   *)
PostMessage(channel, to, message) == [to |-> to] @@ Task(channel, message)
IsMessage(task) == "to" \in DOMAIN task

(* The browser dispatches DOM events one after the other, each in a task   *)
(* of its own, with nothing else of the browser in between: no other task,  *)
(* event, Env step, unmount or time. DomEvents(steps) is among the tasks of an Env   *)
(* result, and each step is DomEvent(to, event), the handler `event` of the *)
(* instance `to`, a discrete event as Dispatch. A step is delivered once    *)
(* React has no synchronous work left, after the render of the one before,  *)
(* and is dropped if `to` is gone or does not offer the event then.         *)
(* Microtasks and React's own work still run in between.                    *)
DomEvent(to, event) == [to |-> to, event |-> event]
DomEvents(steps) == [events |-> steps] @@ Task("$events", 0)
IsDomEvents(task) == "events" \in DOMAIN task

(* A task that can finish with any outcome in `outcomes` (a non-empty set), *)
(* such as {"ok", "error"}. Do gets <<"task", name, arg, outcome>>.         *)
WithOutcomes(task, outcomes) == [outcomes |-> outcomes] @@ task

(* A promise that resolves or rejects: Do gets <<"task", name, arg, "ok">>  *)
(* or <<"task", name, arg, "error">>.                                       *)
Settles(name, arg) == WithOutcomes(Task(name, arg), {"ok", "error"})

(* A shared promise: when it finishes, its outcome is remembered so later   *)
(* callers can Await(name, arg) it while pending or after it has settled.   *)
(* Cancelling a Shared task silences only that caller's continuation so the *)
(* shared promise still settles for other awaiters. For a Shared(Timer),    *)
(* Cancel or CancelNamed is clearTimeout: the timer is dropped and awaiters *)
(* stay pending.                                                            *)
Shared(task) == [shared |-> TRUE] @@ task
IsShared(task) == "shared" \in DOMAIN task

(* Await a Shared task of the same (name, arg). Runs as a microtask once    *)
(* that task has settled (or at once if already settled and none is         *)
(* pending), with the awaiting instance's ctx and the same outcome.         *)
Await(name, arg) == [await |-> TRUE] @@ Task(name, arg)
IsAwait(task) == "await" \in DOMAIN task

\* Mark the promise (name, arg) as settled, among the updates of a Result
\* (for a promise resolved by the world or by code, rather than a Shared task).
Resolve(name, arg) ==
    [fn |-> "$resolve", hook |-> "$promise", name |-> name, arg |-> arg]

(* What an async startTransition callback does after its await, as a task.  *)
(* List it beside the updates of StartTransition. While one is in flight,   *)
(* React 19 holds every transition back. Updates made when it finishes are  *)
(* urgent unless wrapped in Transition, as in React.                        *)
Action(name, arg) == [Task(name, arg) EXCEPT !.action = TRUE]

(* flushSync(() => { updates }), in a handler or a task. Do returns         *)
(* FlushSync(result, then), where result is what happens up to the end of   *)
(* the callback. React renders and commits its updates, with their layout   *)
(* and passive effects, and then Do gets <<"flushed", then>> for the rest   *)
(* of the handler, with the same ctx: the props and state of the old        *)
(* render, and the refs and the world as they are by then. The rest may     *)
(* flush again. Every update in result is flushed, also one that a task     *)
(* makes before flushSync, which React 18 would leave for later.            *)
FlushSync(result, then) == result @@ ("$flush" :> then)
Flushes(result) == "$flush" \in DOMAIN result
Unflushed(result) == [f \in DOMAIN result \ {"$flush"} |-> result[f]]

----------------------------------------------------------------------------
(* useOptimistic and useActionState. React 19 only: ReactMajor = 18 fails  *)
(* the check.                                                              *)

\* useOptimistic(value) of the state or prop field `of`.
UseOptimistic(name, of) == [kind |-> "optimistic", name |-> name, of |-> of]

\* addOptimistic(arg): the value shows Apply(reducer, value, arg) until the
\* transition around it commits.
AddOptimistic(self, name, reducer, arg) ==
    Update(self, name, "$optimistic", <<reducer, arg>>)

(* const [name, dispatch, isPending] = useActionState(action, initial):     *)
(* name and isPending are fields of InitState, and this is dispatch(arg)    *)
(* inside a transition. Actions run one at a time. When one finishes, Do    *)
(* gets <<"action", name, previous, arg>> and returns the next state as     *)
(* Set(ctx.self, name, next).                                              *)
DispatchAction(self, name, isPending, arg) ==
    Update(self, name, "$action", <<isPending, arg>>)

----------------------------------------------------------------------------
(***************************************************************************)
(* The committed DOM. In Do, DomNodes(ctx) is the DOM elements in document *)
(* order, as the code that runs would find them: a layout cleanup or a ref *)
(* being detached sees the DOM as React has changed it so far, and other  *)
(* code that of the latest commit. An element is                           *)
(*   id      the same for as long as the node lives; a later node at the  *)
(*           same place may have it too                                    *)
(*   by      the self of the component that rendered it: ref.current of a  *)
(*           component is the element with by = ctx.self                   *)
(*   attrs   its attributes                                                *)
(*   text    the values of the Text below it, in order (textContent)       *)
(*   hidden  Suspense or Activity hides it; it is still in the DOM         *)
(*   up      the index of the element around it, 0 at the top              *)
(* A form is an element with attrs [form |-> name]. The nodes of portals   *)
(* are in other containers: they come last. What code writes to the DOM    *)
(* itself, such as with setAttribute, is not here.                         *)
(***************************************************************************)
RECURSIVE DomBelow(_, _, _, _)
RECURSIVE DomText(_, _)
RECURSIVE DomKids(_, _, _, _)
RECURSIVE DomTexts(_, _, _)

\* The Text values below path; a portal's are in another container.
DomTexts(nodes, kids, i) ==
    IF i > Len(kids) THEN <<>>
    ELSE DomText(nodes, kids[i]) \o DomTexts(nodes, kids, i + 1)
DomText(nodes, path) ==
    LET node == nodes[path]
    IN CASE node.type = "$text" -> <<node.el.props.value>>
         [] node.type = "$portal" -> <<>>
         [] OTHER -> DomTexts(nodes, node.kids, 1)

\* found is <<the elements of the root's container, those of portals>>.
DomKids(nodes, kids, at, found) ==
    IF kids = <<>> THEN found
    ELSE DomKids(nodes, Tail(kids), at, DomBelow(nodes, Head(kids), at, found))
\* at is <<which of the two, the index of the element around>>.
DomBelow(nodes, path, at, found) ==
    LET node == nodes[path]
        element == node.type \in {"$host", "$form"}
        entry ==
            [id |-> [path |-> path, gen |-> node.gen],
             by |-> IF node.type = "$host" /\ "ctx" \notin DOMAIN node.el.props THEN NoInstance
                    ELSE node.el.props.ctx.self,
             attrs |-> IF node.type = "$host" THEN node.el.props.attrs
                       ELSE [form |-> node.el.props.form],
             text |-> DomText(nodes, path),
             hidden |-> node.hidden,
             up |-> at[2]]
    IN IF node.type = "$portal"
       THEN DomKids(nodes, node.kids, <<2, 0>>, found)
       ELSE IF ~element THEN DomKids(nodes, node.kids, at, found)
       ELSE LET with == [found EXCEPT ![at[1]] = Append(@, entry)]
            IN DomKids(nodes, node.kids, <<at[1], Len(with[at[1]])>>, with)

DomNodes(ctx) ==
    LET root == <<[k |-> NoKey, i |-> 1]>>
    IN IF root \notin DOMAIN ctx.committed THEN <<>>
       ELSE LET found == DomBelow(ctx.committed, root, <<1, 0>>, <<<<>>, <<>>>>)
                own == found[1]
                \* The indexes of a portal's elements count from the end of the root's.
                other == [n \in DOMAIN found[2] |->
                             [found[2][n] EXCEPT !.up = IF @ = 0 THEN 0 ELSE @ + Len(own)]]
            IN own \o other

(* element.closest: the index of the i-th of DomNodes, or of the nearest  *)
(* element around it, that Test accepts; 0 if none does.                  *)
Closest(nodes, i, Test(_)) ==
    LET RECURSIVE Around(_)
        Around(n) == IF n = 0 THEN 0 ELSE IF Test(nodes[n]) THEN n ELSE Around(nodes[n].up)
    IN Around(i)

----------------------------------------------------------------------------
(***************************************************************************)
(* Events of the world that code listens for: addEventListener on window,  *)
(* an observer's callback, a socket. Listen and Unlisten go among the      *)
(* updates of a Result, as addEventListener and removeEventListener in a   *)
(* setup and its cleanup, and DispatchEvent is the event: among those of an Env     *)
(* result, or of any other, as window.dispatchEvent. Each listener's Do    *)
(* then gets <<"event", name>>, one after the other in the order they      *)
(* started to listen, with the ctx that listened: its props and state are  *)
(* those of that render, as for the closure given to addEventListener. A   *)
(* handler that React keeps current reads a ref. A listener that is not    *)
(* removed stays, also when its instance is gone.                          *)
(***************************************************************************)
Listen(self, name) == [fn |-> "$listen", hook |-> "$listener", to |-> self, name |-> name]
Unlisten(self, name) == [Listen(self, name) EXCEPT !.fn = "$unlisten"]
\* Same, with an `arg` (e.g. a sensor id) delivered as <<"event", name, arg>>
\* so one instance can hold and remove several listeners for the same event.
ListenWith(self, name, arg) == [arg |-> arg] @@ Listen(self, name)
UnlistenWith(self, name, arg) == [arg |-> arg] @@ Unlisten(self, name)
\* `from` is who dispatched: React's code, the world, or a listener of the world's.
DispatchEvent(name) == [fn |-> "$emit", hook |-> "$listener", name |-> name, from |-> "react"]
\* Same, scoped to a target `node` (e.g. a DOM node id or ctx.self) for
\* node.addEventListener / node.removeEventListener / node.dispatchEvent.
\* Use one kind of `node` per event `name`: TLC cannot compare e.g. ctx.self with a string or integer id.
ListenOn(self, node, name) == [node |-> node] @@ Listen(self, name)
UnlistenOn(self, node, name) == [node |-> node] @@ Unlisten(self, name)
DispatchEventOn(node, name) == [node |-> node] @@ DispatchEvent(name)
\* Patch selected fields of `world` synchronously inside Result.updates
\* (between dispatched events), keeping any other fields written earlier.
SetWorld(patch) == [fn |-> "$world", hook |-> "$world", patch |-> patch]

----------------------------------------------------------------------------
(* Defaults for constants a component does not use: Apply <- NoUpdaters,   *)
(* Env <- NoEnv.                                                           *)
NoUpdaters(fn, value, arg) == value
NoEnv(world) == {}
=============================================================================
