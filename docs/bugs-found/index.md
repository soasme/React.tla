# Bugs found with React.tla

Each page models one open-source React project, runs the model with Manyan, and
reproduces every violation on the project's published code in real React.

| project and version | what was modelled | bugs found | reproduced | upstream status | link |
|---|---|---|---|---|---|
| usehooks-ts 3.1.1 (`61949134`) | `useDebounceCallback`, `useEventListener`, `useLocalStorage`, `useInterval`, `useTimeout` | 6 (5 medium, 1 low) | 6 of 6, React 18.3.1 and 19.3.1 | 4 reported (open issues or PRs), 2 not reported | [usehooks-ts.md](usehooks-ts.md) |
| zustand 5.1.1 | `useStore` over `useSyncExternalStore`; `persist` hydration with an async storage | 2 (1 high, 1 medium) | 2 of 2, React 18.3.1 and 19.3.1 | not reported; related: pmndrs/zustand#562, #3555 | [zustand.md](zustand.md) |
| react-hot-toast 2.6.1 (`e725d38`) | the toast store, `useStore`, `useToaster`, `<ToastWrapper>`'s ref callback | 6 (2 medium, 4 low) | 6 of 6, React 18.3.1 and 19.3.1 | 5 in open PRs timolins/react-hot-toast#440, #443, #445; 1 not reported | [react-hot-toast.md](react-hot-toast.md) |
| use-debounce 10.1.3 (`030d7e1a`) | `useDebouncedCallback` (leading, trailing, maxWait, flush, cancel, flushOnExit, unmount, `<Activity>`); `useThrottledCallback` through the same code | 2 (1 medium, 1 low) | 2 of 2, React 19.3.1; 1 of 2 on React 18.3.1 (the other needs `<Activity>`) | 1 fix proposed in an open PR (#242), 1 not reported | [use-debounce.md](use-debounce.md) |
