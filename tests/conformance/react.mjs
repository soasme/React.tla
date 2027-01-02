// Runs one scenario on real React, once for every order its tasks can finish
// in, and prints the logs as JSON.
//   node react.mjs SCENARIO.json REACT_DIR strict|plain
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { resolve, join } from 'node:path';
import { Writable } from 'node:stream';

const [file, dir, mode] = process.argv.slice(2);  // mode: strict, plain or prod
const scenario = JSON.parse(readFileSync(file, 'utf8'));
const load = createRequire(join(resolve(dir), 'package.json'));
const { JSDOM } = load('jsdom');
const { window } = new JSDOM('', { runScripts: 'dangerously' });
window.requestAnimationFrame = (cb) => setTimeout(cb, 0);
globalThis.window = window;
globalThis.document = window.document;
// React builds a FormData from the form, which must be jsdom's.
globalThis.FormData = window.FormData;
const React = load('react');
const { createRoot, hydrateRoot } = load('react-dom/client');
const { createPortal, flushSync, useFormStatus } = load('react-dom');
const { renderToString, renderToPipeableStream } = load('react-dom/server');
const h = React.createElement;

// A run is quiescent once nothing was logged for this long. Suspense holds a
// retry back for up to 300 ms.
const SETTLE_MS = 400;
let log, tasks, resources, serverResources, activity;
// The timers not yet run: one unit of a scenario's delay is this long.
const TIMER_MS = 50;
const timers = new Map();

// React 18 rethrows an error nothing caught, and reports one that was.
const expected = (error) => error?.message === 'thrown by the scenario';
window.addEventListener('error', (event) => { if (expected(event.error)) event.preventDefault(); });
process.on('uncaughtException', (error) => { if (!expected(error)) { console.log(error); process.exit(1); } });
const report = console.error;
console.error = (...args) => { if (!args.some((a) => expected(a) || String(a).includes('The above error'))) report(...args); };
window.console.error = () => {};

const note = (entry) => { log.push(entry); activity = Date.now(); };
const settle = async () => {
  activity = Date.now();
  while (timers.size || Date.now() - activity < SETTLE_MS) await new Promise((r) => setTimeout(r, 20));
};

function resource(name, pool = resources) {
  if (!pool.has(name)) {
    let done;
    const promise = new Promise((r) => { done = r; });
    pool.set(name, { promise, done, ready: false });
  }
  return pool.get(name);
}

const value = (props, state, name) => (name in state ? state[name] : props[name]);

// The external stores, their listeners, the change a render is to make, and
// an action queued in a microtask after a layout effect commits.
let stores, listeners, tear, fireAfter;
// Rendering to HTML: development React 18 calls a component with a layout
// effect twice there, so a server has useEffect instead.
let serving = false;
const setStore = (name, v) => {
  stores[name] = v;
  for (const listener of [...listeners]) listener();
};

// The outside: what an Env result does. It has no component.
const world = { component: scenario.world ?? {}, props: {}, state: {}, refs: {} };

// Outlast the scheduler's slice, so that React yields after this component
// and the store changes before the next one renders.
function tearAfter(c, k) {
  if (!tear || tear.after[0] !== c || tear.after[1] !== k) return;
  const { store, task, emit } = tear;
  tear = null;
  setImmediate(() => {
    setStore(...store);
    if (emit) window.dispatchEvent(new window.Event(emit));
    if (task) startTask(task, world);
  });
  for (const end = Date.now() + 10; Date.now() < end;);
}

const reducers = {
  add: (old, n) => old + n,
  // Returns the same state for an action it does not take.
  max: (old, n) => (n > old ? n : old),
};

// The listeners on window: each instance's, by the object that is its refs.
let added, listening;
function listen(name, ctx) {
  const listener = () => act(ctx.component.listens.find(([n]) => n === name)?.[1] ?? [], ctx);
  window.addEventListener(name, listener);
  added.push([name, listener]);
  if (!listening.has(ctx.refs)) listening.set(ctx.refs, []);
  listening.get(ctx.refs).push({ name, ctx, listener });
}
function unlisten(name, ctx) {
  const mine = listening.get(ctx.refs) ?? [];
  let n = mine.findIndex((l) => l.name === name && l.ctx === ctx);
  if (n < 0) n = mine.findIndex((l) => l.name === name);
  if (n >= 0) window.removeEventListener(name, mine.splice(n, 1)[0].listener);
}

function startTimer(name, delay, ctx) {
  const timer = setTimeout(() => {
    timers.delete(timer);
    activity = Date.now();
    act((ctx.component.tasks ?? []).find(([n]) => n === name)?.[1] ?? [], ctx);
  }, delay * TIMER_MS);
  timers.set(timer, { name, refs: ctx.refs });
}
function clearTimers(name, ctx) {
  for (const [timer, mine] of timers) {
    if (mine.name !== name || mine.refs !== ctx.refs) continue;
    clearTimeout(timer);
    timers.delete(timer);
  }
}

function act(actions, ctx, lane) {
  for (const [kind, hook, n, rest] of actions) {
    if (kind === 'set') ctx.set[hook](n);
    else if (kind === 'add') ctx.set[hook]((old) => old + n);
    else if (kind === 'mul') ctx.set[hook]((old) => old * n);
    else if (kind === 'setref') ctx.refs[hook] = n;
    else if (kind === 'copyRef') ctx.handles[hook].current = ctx.handles[n].current;
    else if (kind === 'saveHas') setStore(hook, ctx.handles[n].current !== null ? 1 : 0);
    else if (kind === 'saveSame') {
      const a = ctx.handles[n].current, b = ctx.handles[rest].current;
      setStore(hook, a === null ? 0 : a === b ? 1 : 2);
    }
    else if (kind === 'snap') ctx.set[hook](value(ctx.props, ctx.state, n));
    else if (kind === 'keep') ctx.refs[hook] = value(ctx.props, ctx.state, n);
    else if (kind === 'save') setStore(hook, ctx.refs[n] ?? 0);
    else if (kind === 'see') setStore(hook, ctx.event(n));
    else if (kind === 'fromref') ctx.set[hook](ctx.refs[n] ?? 0);
    else if (kind === 'store') setStore(hook, n);
    else if (kind === 'storefrom') setStore(hook, value(ctx.props, ctx.state, n));
    else if (kind === 'listen') listen(hook, ctx);
    else if (kind === 'unlisten') unlisten(hook, ctx);
    else if (kind === 'emit') window.dispatchEvent(new window.Event(hook));
    else if (kind === 'start') ctx.start[hook](() => act(n, ctx));
    else if (kind === 'async') {
      ctx.start[hook](async () => {
        act(n, ctx);
        const later = (ctx.component.tasks ?? []).find(([t]) => t === rest)?.[1] ?? [];
        await new Promise((done) => tasks.push(done));
        act(later, ctx);
      });
    } else if (kind === 'optimistic') ctx.optimistic[hook](n);
    else if (kind === 'act') React.startTransition(() => ctx.dispatch[hook](rest));
    else if (kind === 'call') ctx.handles[hook].current?.call(n);
    else if (kind === 'peek') {
      const handle = ctx.handles[n].current;
      if (handle) ctx.set[hook](handle.state[rest]);
    } else if (kind === 'dispatch') ctx.set[hook](n);
    else if (kind === 'from') ctx.set[hook](value(ctx.props, ctx.state, hook) + n);
    else if (kind === 'transition') React.startTransition(() => act(hook, ctx, 'transition'));
    else if (kind === 'task') startTask(hook, ctx);
    else if (kind === 'timer') startTimer(hook, n, ctx);
    else if (kind === 'cleartimer') clearTimers(hook, ctx);
    else if (kind === 'micro') {
      queueMicrotask(() => act((ctx.component.tasks ?? []).find(([t]) => t === hook)?.[1] ?? [], ctx));
    }
    else if (kind === 'flush') {
      flushSync(() => act(hook, ctx));
      act(n, ctx);
    }
    else throw new Error(`unknown action ${kind}`);
  }
}

function startTask(name, ctx) {
  tasks.push(() => {
    const r = resource(name);
    act((ctx.component.tasks ?? []).find(([n]) => n === name)?.[1] ?? [], ctx);
    r.ready = true;
    r.done();
  });
}

const contexts = Object.fromEntries(Object.entries(scenario.contexts ?? {})
  .map(([name, initial]) => [name, React.createContext(initial)]));

const types = new Map();
function typeOf(name, memo) {
  const id = `${name}:${memo}`;
  if (!types.has(id)) {
    let plain = scenario.components[name].class ? classComponent(name) : component(name);
    // A component that takes a ref is a forwardRef one, which React 18 needs.
    if (scenario.components[name].forward) plain = React.forwardRef(plain);
    types.set(id, memo ? React.memo(plain) : plain);
  }
  return types.get(id);
}

function toElement(d, ctx, position) {
  const { props, state } = ctx;
  if (d.if && value(props, state, d.if[0]) !== d.if[1]) return false;
  const list = (ds) => ds.map((c, i) => toElement(c, ctx, i));
  if (d.provide) {
    return h(contexts[d.provide].Provider, { key: position, value: value(props, state, d.value) },
      ...list(d.children));
  }
  // A form action: the component's `submits` entry for this form.
  if (d.form) {
    const [, actions, later] = ctx.component.submits.find(([name]) => name === d.form);
    const action = () => {
      act(actions, ctx);
      if (!later) return undefined;
      const then = ctx.component.tasks.find(([t]) => t === later)[1];
      return new Promise((done) => tasks.push(done)).then(() => act(then, ctx));
    };
    return h('form', { key: position, 'data-form': d.form, action }, ...list(d.children));
  }
  if (d.activity) {
    return h(React.Activity, { key: position, mode: value(props, state, d.activity) }, ...list(d.children));
  }
  if (d.portal) return createPortal(list(d.children), portals[d.portal], d.portal);
  if (d.text) return h('x-t', { key: position }, String(value(props, state, d.text)));
  if (d.host) {
    // `hostKey`: the hook or prop whose value is the key.
    const own = d.hostKey ? String(value(props, state, d.hostKey)) : d.key;
    return h('x-h', { key: own === undefined ? position : `key ${own}`, ref: ctx.callbacks[d.host] },
      ...list(d.children ?? []));
  }
  if ('hostRef' in d) {
    const own = d.hostKey ? String(value(props, state, d.hostKey)) : d.key;
    const ref = d.hostRef === '$forward' ? ctx.forwarded
      : d.hostRef ? ctx.handles[d.hostRef] : null;
    return h('x-h', { key: own === undefined ? position : `key ${own}`, ref },
      ...list(d.children ?? []));
  }
  if (d.suspense) {
    return h(React.Suspense, { key: d.key, fallback: h(React.Fragment, null, ...list(d.fallback)) },
      ...list(d.suspense));
  }
  // "pass": the element that a prop holds, the object its owner made.
  if (d.pass) return props[d.pass];
  // "fresh": the props that are a new object in every render of this component.
  // "elements": props that are new elements made here.
  const given = Object.fromEntries([...(d.props ?? []).map(([n, from]) =>
    [n, d.fresh?.includes(n) ? {} : value(props, state, from)]),
    ...(d.elements ?? []).map(([n, element]) => [n, toElement(element, ctx, 0)])]);
  if (d.ref) given.ref = d.ref === '$forward' ? ctx.forwarded : ctx.handles[d.ref];
  // A memo component compares its props; __key only labels the log.
  return h(typeOf(d.type, !!d.memo), { ...given, key: d.key, __key: d.key ?? '' });
}

function component(name) {
  const c = scenario.components[name];
  return function Component({ __key = '', ...props }, forwarded) {
    // React 19 hands the ref to forwardRef's second argument, not in props.
    delete props.ref;
    const state = {}, set = {};
    for (const [hook, initial] of Object.entries(c.state ?? {})) {
      [state[hook], set[hook]] = React.useState(initial);
    }
    // Hooks that hold state come before the render is noted: React 19 tries a
    // transition while its action runs, and suspends inside them.
    const start = {};
    for (const field of c.transitions ?? []) [state[field], start[field]] = React.useTransition();
    // useOptimistic: [field, of].
    const optimistic = {};
    for (const [field, of] of c.optimistic ?? []) {
      [state[field], optimistic[field]] = React.useOptimistic(value(props, state, of), (old, x) => old + x);
    }
    // useActionState: [field, isPending, initial], an action that adds.
    const dispatch = {};
    for (const [field, pending, initial] of c.actions ?? []) {
      [state[field], dispatch[field], state[pending]] = React.useActionState(async (previous, x) => {
        await new Promise((done) => tasks.push(done));
        return previous + x;
      }, initial);
    }
    // A render that throws is not noted: development React 18 calls it twice.
    if (c.throws && value(props, state, c.throws[0]) === c.throws[1]) throw new Error('thrown by the scenario');
    note({ e: 'render', c: name, k: __key });
    const refs = React.useRef({}).current;
    // The refs this component gives to children.
    const handles = {};
    for (const held of c.holds ?? []) handles[held] = React.useRef(null);
    const ctx = { component: c, props, state, set, refs, dispatch, start, optimistic,
      handles, forwarded, callbacks: {} };
    if (c.suspends && value(props, state, c.suspends.when[0]) === c.suspends.when[1]) {
      const r = resource(c.suspends.resource, serving ? serverResources : resources);
      if (!r.ready) throw r.promise;
    }
    // useReducer: each hook names its reducer and initial value.
    for (const [hook, [reducer, initial]] of Object.entries(c.reducers ?? {})) {
      [state[hook], set[hook]] = React.useReducer(reducers[reducer], initial);
    }
    // Ref callbacks: inline without deps, else kept by useCallback.
    for (const [id, callback] of Object.entries(c.callbacks ?? {})) {
      const deps = callback.deps?.map((n) => value(props, state, n));
      const entry = (e) => ({ e, c: name, k: __key, id, d: deps ?? [] });
      const detach = () => {
        note(entry('R-'));
        act(callback.detach ?? [], ctx);
      };
      const ref = (element) => {
        if (!element) return detach();
        note(entry('R+'));
        act(callback.attach ?? [], ctx);
        return callback.returns && !React.version.startsWith('18.') ? detach : undefined;
      };
      const kept = React.useCallback(ref, deps ?? []);
      ctx.callbacks[id] = deps ? kept : ref;
    }
    for (const field of c.statuses ?? []) state[field] = useFormStatus().pending;
    for (const field of c.ids ?? []) state[field] = React.useId();
    for (const [field, context] of c.uses ?? []) state[field] = React.useContext(contexts[context]);
    // refreads: [field, initial], ref.current read while rendering.
    for (const [field, initial] of c.refreads ?? []) state[field] = refs[field] ?? initial;
    // useSyncExternalStore: [field, store, deps of subscribe]. `subscription`
    // is the entry of `effects` that places it, if there is one.
    const useStore = ([field, store, names], subscription = {}) => {
      const deps = names.map((n) => value(props, state, n));
      const subscribe = (listener) => {
        note({ e: 'P+', c: name, k: __key, id: field, d: deps });
        listeners.add(listener);
        act(subscription.setup ?? [], ctx);
        return () => {
          note({ e: 'P-', c: name, k: __key, id: field, d: deps });
          listeners.delete(listener);
          act(subscription.cleanup ?? [], ctx);
        };
      };
      const kept = React.useCallback(subscribe, deps);
      state[field] = React.useSyncExternalStore(subscription.inline ? subscribe : kept,
        () => stores[store], scenario.server && (() => scenario.server.stores[store]));
    };
    const placed = (field) => (c.effects ?? []).find((e) => e.kind === 'store' && e.id === field);
    for (const entry of c.stores ?? []) if (!placed(entry[0])) useStore(entry);
    // useDeferredValue: [field, of, initial]. React 18 ignores the initial value.
    for (const [field, of, ...initial] of c.deferred ?? []) {
      state[field] = React.useDeferredValue(value(props, state, of), ...initial);
    }
    // useMemo: the sum of the values named, computed again when a dep changes.
    for (const [memo, deps, sum] of c.memos ?? []) {
      state[memo] = React.useMemo(() => {
        note({ e: 'memo', c: name, k: __key, id: memo });
        return sum.reduce((total, n) => total + value(props, state, n), 0);
      }, deps.map((n) => value(props, state, n)));
    }
    for (const effect of c.effects ?? []) {
      // useEffectEvent: one function that reads the value it is asked for.
      if (effect.kind === 'event') {
        ctx.event = React.useEffectEvent((from) => value(props, state, from));
        continue;
      }
      if (effect.kind === 'store') {
        useStore(c.stores.find(([field]) => field === effect.id), effect);
        continue;
      }
      if (effect.kind === 'handle') {
        const deps = effect.deps?.map((n) => value(props, state, n));
        React.useImperativeHandle(forwarded, () => {
          note({ e: 'H+', c: name, k: __key, id: effect.id, d: deps ?? [] });
          return { state, call: (method) => act(c.methods[method], ctx) };
        }, deps);
        continue;
      }
      const use = effect.kind === 'insertion' ? React.useInsertionEffect
        : effect.kind === 'layout' && !serving ? React.useLayoutEffect : React.useEffect;
      const deps = effect.deps?.map((n) => value(props, state, n));
      use(() => {
        const d = deps ?? [];
        const phase = { insertion: 'I', layout: 'L', passive: 'P' }[effect.kind];
        note({ e: `${phase}+`, c: name, k: __key, id: effect.id, d });
        act(effect.setup ?? [], ctx);
        if (effect.kind === 'layout' && !serving && fireAfter) {
          const fn = fireAfter;
          fireAfter = null;
          queueMicrotask(() => {
            if (!fn()) throw new Error(`${scenario.name}: afterCommit action cannot happen`);
          });
        }
        return () => {
          note({ e: `${phase}-`, c: name, k: __key, id: effect.id, d });
          act(effect.cleanup ?? [], ctx);
        };
      }, deps);
    }
    // reads: [field, store], read while rendering.
    const read = Object.fromEntries((c.reads ?? []).map(([field, store]) => [field, stores[store]]));
    tearAfter(name, __key);
    if (c.rerender) {
      const [op, lhs, rhs] = c.rerender.when;
      const lv = value(props, state, lhs);
      const match = op === 'eq' ? lv === rhs
        : op === 'neq' ? lv !== rhs
        : op === 'lt' ? lv < rhs
        : op === 'neqField' ? lv !== value(props, state, rhs)
        : false;
      if (match) {
        act(c.rerender.actions, ctx);
        return null;
      }
    }
    const list = c.by && value(props, state, c.by) === 1 ? c.alt : c.children ?? [];
    return h('x-c', { 'data-c': name, 'data-k': __key, 'data-s': JSON.stringify(state) },
      ...(c.events ?? []).map(([event, actions]) =>
        h('x-on', { key: `on:${event}`, 'data-ev': event, onClick: () => act(actions, ctx) })),
      ...(c.continuous ?? []).map(([event, actions]) =>
        h('x-on', { key: `cont:${event}`, 'data-ev': event, 'data-cont': '1',
                    onMouseMove: () => act(actions, ctx) })),
      h(React.Fragment, { key: 'children' }, ...list.map((d, i) => toElement(d, { ...ctx, state: { ...state, ...read } }, i))));
  };
}

// What a component with these events and children shows.
function body(name, k, state, events, continuous, ctx, children, ref) {
  return h('x-c', { ref, 'data-c': name, 'data-k': k, 'data-s': JSON.stringify(state) },
    ...events.map(([event, actions]) =>
      h('x-on', { key: `on:${event}`, 'data-ev': event, onClick: () => act(actions, ctx) })),
    ...continuous.map(([event, actions]) =>
      h('x-on', { key: `cont:${event}`, 'data-ev': event, 'data-cont': '1',
                  onMouseMove: () => act(actions, ctx) })),
    h(React.Fragment, { key: 'children' }, ...children));
}

// A class: setState for every field, and `this` read when the code runs.
function classComponent(name) {
  const c = scenario.components[name];
  const spec = c.class;
  class Component extends React.Component {
    constructor(given) {
      super(given);
      this.state = { ...c.state };
      const self = this;
      // A skipped update changes this.state and not the screen, so the screen
      // is asked for this.state.
      this.element = (element) => { if (element) element.live = () => self.state; };
      const set = Object.fromEntries(Object.keys(this.state).map((field) => [field, (next) =>
        self.setState(typeof next === 'function'
          ? (state) => ({ [field]: next(state[field]) })
          : { [field]: next })]));
      this.ctx = {
        component: c, set, refs: {}, callbacks: {},
        get props() { const { __key, ...props } = self.props; return props; },
        get state() { return self.state; },
      };
      // Stable ref callbacks (methods on the class instance) read live this.
      for (const [id, callback] of Object.entries(c.callbacks ?? {})) {
        if (callback.deps) this.ctx.callbacks[id] = this.makeCallback(id, callback);
      }
    }

    makeCallback(id, callback) {
      const deps = callback.deps?.map((n) => value(this.ctx.props, this.state, n)) ?? [];
      const entry = (e) => ({ e, c: name, k: this.props.__key, id, d: deps });
      const detach = () => {
        note(entry('R-'));
        act(callback.detach ?? [], this.ctx);
      };
      return (element) => {
        if (!element) return detach();
        note(entry('R+'));
        act(callback.attach ?? [], this.ctx);
        return callback.returns && !React.version.startsWith('18.') ? detach : undefined;
      };
    }

    lifecycle(method, actions) {
      note({ e: method, c: name, k: this.props.__key, id: '', d: [] });
      act(actions, this.ctx);
    }

    render() {
      note({ e: 'render', c: name, k: this.props.__key });
      tearAfter(name, this.props.__key);
      for (const [id, callback] of Object.entries(c.callbacks ?? {})) {
        if (!callback.deps) this.ctx.callbacks[id] = this.makeCallback(id, callback);
      }
      const list = c.by && this.state[c.by] === 1 ? c.alt : c.children ?? [];
      return body(name, this.props.__key, this.state, c.events ?? [], c.continuous ?? [], this.ctx,
        list.map((d, i) => toElement(d, this.ctx, i)), this.element);
    }
  }
  if (spec.derive) {
    const [field, prop] = spec.derive;
    Component.getDerivedStateFromProps = (props) => ({ [field]: props[prop] + 100 });
  }
  if (spec.skip) {
    const [field, stop] = spec.skip;
    Component.prototype.shouldComponentUpdate = (props, state) => state[field] !== stop;
  }
  if (spec.catch) {
    const [field, to] = spec.catch;
    Component.getDerivedStateFromError = () => ({ [field]: to });
  }
  if (spec.didCatch) {
    Component.prototype.componentDidCatch = function () {
      this.lifecycle('componentDidCatch', spec.didCatch);
    };
  }
  if (spec.didMount) {
    Component.prototype.componentDidMount = function () {
      this.lifecycle('componentDidMount', spec.didMount);
    };
  }
  if (spec.didUpdate) {
    const [field, actions] = spec.didUpdate;
    Component.prototype.componentDidUpdate = function (props, state) {
      const changed = value(props, state, field) !== value(this.ctx.props, this.state, field);
      this.lifecycle('componentDidUpdate', changed ? actions : []);
    };
  }
  if (spec.willUnmount) {
    Component.prototype.componentWillUnmount = function () {
      this.lifecycle('componentWillUnmount', spec.willUnmount);
    };
  }
  return Component;
}

const visible = (el) => {
  for (; el; el = el.parentElement) if (el.style?.display === 'none') return false;
  return true;
};

// The containers of createPortal, one for each name in the scenario.
let portals;
// Elements in the root's container and then in each portal's.
const find = (container, selector) =>
  [container, ...Object.values(portals)].flatMap((c) => [...c.querySelectorAll(selector)]);

// What is on the screen.
const shown = (container) =>
  find(container, 'x-c').filter(visible).map((el) => ({
    c: el.dataset.c,
    k: el.dataset.k,
    s: el.live?.() ?? JSON.parse(el.dataset.s),
  }));

// Replays the script, taking the task choices in `choices` and then the first;
// returns how many there were at each choice.
async function run(choices) {
  log = [];
  tasks = [];
  resources = new Map();
  serverResources = new Map();
  for (const name of scenario.ready ?? []) {
    const r = resource(name, resources);
    r.ready = true;
    r.done();
  }
  for (const name of scenario.server?.ready ?? []) {
    const r = resource(name, serverResources);
    r.ready = true;
    r.done();
  }
  stores = { ...scenario.stores };
  listeners = new Set();
  added = [];
  listening = new Map();
  world.refs = {};
  timers.clear();
  tear = null;
  fireAfter = null;
  const widths = [];
  const container = document.body.appendChild(document.createElement('div'));
  portals = Object.fromEntries((scenario.portals ?? [])
    .map((name) => [name, document.body.appendChild(document.createElement('div'))]));
  const app = h(typeOf(scenario.root, false), { __key: '' });
  const element = mode === 'strict' ? h(React.StrictMode, null, app) : app;
  // The scenario's own errors are expected, caught or not.
  const options = { onCaughtError() {}, onUncaughtError() {} };
  // startup: tasks of the world started before the first render. Each may
  // finish before it, in any order, or after React settles.
  for (const name of scenario.startup ?? []) startTask(name, world);
  const startup = tasks.splice(0);
  const pick = (width) => {
    const n = choices[widths.length] ?? 0;
    widths.push(width);
    return n;
  };
  const beforeRender = () => {
    while (startup.length) {
      const n = pick(startup.length + 1);
      if (!n) return;
      startup.splice(n - 1, 1)[0]();
    }
  };
  let root, onChunk = null, streamAbort = null, readyState = 'complete';
  // Takes one action; false if the screen or the tasks do not allow it.
  const perform = ({ event, continuous, submit, task, unmount, world: actions }) => {
    if (actions) {
      act(actions, world);
    } else if (submit) {
      const [c, k, name] = submit;
      const form = find(container, `x-c[data-c="${c}"][data-k="${k}"]`).filter(visible)[0]
        ?.querySelector(`form[data-form="${name}"]`);
      if (!form) return false;
      form.dispatchEvent(new window.Event('submit', { bubbles: true, cancelable: true }));
    } else if (event) {
      const [c, k, name] = event;
      const target = find(container, `x-c[data-c="${c}"][data-k="${k}"]`).filter(visible)[0];
      const button = target?.querySelector(`:scope > x-on[data-ev="${name}"]`);
      if (!button) return false;
      button.dispatchEvent(new window.MouseEvent('click', { bubbles: true }));
    } else if (continuous) {
      const [c, k, name] = continuous;
      const target = find(container, `x-c[data-c="${c}"][data-k="${k}"]`).filter(visible)[0];
      const el = target?.querySelector(`:scope > x-on[data-ev="${name}"][data-cont="1"]`);
      if (!el) return false;
      el.dispatchEvent(new window.MouseEvent('mousemove', { bubbles: true }));
    } else if (task) {
      if (!tasks.length) return false;
      const n = choices[widths.length] ?? 0;
      widths.push(tasks.length);
      tasks.splice(n, 1)[0]();
    } else if (unmount) {
      root.unmount();
    }
    return true;
  };
  fireAfter = scenario.afterMount ? () => perform(scenario.afterMount) : null;
  const inject = (html) => {
    const tmp = document.createElement('div');
    tmp.innerHTML = html;
    while (tmp.firstChild) {
      const node = tmp.firstChild;
      tmp.removeChild(node);
      if (node.tagName === 'SCRIPT') window.eval(node.textContent);
      else container.appendChild(node);
    }
  };
  if (scenario.server) {
    const client = stores;
    stores = { ...scenario.server.stores };
    serving = true;
    if (scenario.server.stream) {
      readyState = 'loading';
      Object.defineProperty(document, 'readyState', { configurable: true, get: () => readyState });
      const chunks = [];
      const writable = new Writable({
        write(chunk, enc, cb) {
          const s = chunk.toString('utf8');
          chunks.push(s);
          if (onChunk) onChunk(s);
          cb();
        },
      });
      await new Promise((resolveShell) => {
        const { pipe, abort } = renderToPipeableStream(element, {
          onShellReady() {
            pipe(writable);
            setTimeout(resolveShell, 50);
          },
          onError() {},
        });
        streamAbort = abort;
      });
      serving = false;
      stores = client;
      inject(chunks.join(''));
    } else {
      container.innerHTML = renderToString(element);
      serving = false;
      stores = client;
    }
    beforeRender();
    note({ e: 'hydrate', c: '', k: '' });
    // React 18 reports a mismatch several times over.
    let reported = false;
    root = hydrateRoot(container, element, {
      ...options,
      onRecoverableError() {
        if (reported) return;
        reported = true;
        note({ e: 'recoverable', c: '', k: '' });
        act(scenario.recovered ?? [], {});
      },
    });
  } else {
    beforeRender();
    root = createRoot(container, options);
    root.render(element);
  }
  // An early first step comes as soon as React has committed, before its passive effects.
  if (scenario.steps[0]?.early) {
    while (!container.firstChild) await new Promise((r) => setTimeout(r, 0));
  } else await settle();
  fireAfter = null;
  while (startup.length) {
    startup.splice(pick(startup.length), 1)[0]();
    await settle();
  }
  const screens = [];
  for (const step of scenario.steps) {
    screens.push(shown(container));
    if (step.stream) {
      const streamed = [];
      onChunk = (s) => streamed.push(s);
      const clientStores = stores;
      stores = { ...scenario.server.stores };
      serving = true;
      const sr = resource(step.stream, serverResources);
      sr.ready = true;
      sr.done();
      await new Promise((r) => setTimeout(r, 80));
      serving = false;
      stores = clientStores;
      onChunk = null;
      inject(streamed.join(''));
      await settle();
      continue;
    }
    // The handlers of `events` are clicked one to a macrotask, with no wait
    // between; one that is no longer on the screen gets nothing.
    if (step.events) {
      const targets = step.events.map(([c, k, name]) =>
        ({ c, k, name, gone: !find(container, `x-c[data-c="${c}"][data-k="${k}"]`).filter(visible)[0] }));
      if (targets.some((t) => t.gone)) return null;
      for (const { c, k, name } of targets) {
        await new Promise((done) => setTimeout(() => {
          const target = find(container, `x-c[data-c="${c}"][data-k="${k}"]`).filter(visible)[0];
          target?.querySelector(`:scope > x-on[data-ev="${name}"]`)
            ?.dispatchEvent(new window.MouseEvent('click', { bubbles: true }));
          done();
        }, 0));
      }
      await settle();
      continue;
    }
    // Each step is one macrotask.
    tear = step.tear ?? null;
    fireAfter = step.afterCommit ? () => perform(step.afterCommit) : null;
    const steps = step.now ?? [step];
    const possible = step.early ? steps.every(perform) : await new Promise((done) =>
      setTimeout(() => done(steps.every(perform)), 0));
    if (!possible) return null;
    await settle();
    fireAfter = null;
  }
  screens.push(shown(container));
  const result = [...log, { e: 'ui', screens }];
  if (scenario.server?.stream) {
    readyState = 'complete';
    try { streamAbort?.(); } catch {}
    Object.defineProperty(document, 'readyState', { configurable: true, get: () => 'complete' });
  }
  root.unmount();
  await settle();
  container.remove();
  for (const [name, listener] of added) window.removeEventListener(name, listener);
  for (const target of Object.values(portals)) target.remove();
  return { log: result, widths };
}

const logs = [];
const pending = [[]];
while (pending.length) {
  const choices = pending.pop();
  const result = await run(choices);
  if (!result) throw new Error(`${scenario.name}: a step of the script cannot happen`);
  logs.push(result.log);
  for (let i = choices.length; i < result.widths.length; i++) {
    for (let n = 1; n < result.widths[i]; n++) {
      pending.push([...choices, ...Array(i - choices.length).fill(0), n]);
    }
  }
}
process.stdout.write(JSON.stringify(logs));
process.exit(0);
