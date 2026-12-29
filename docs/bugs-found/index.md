# Bugs found with React.tla

Each page models one open-source React project, runs the model with Manyan, and
reproduces every violation on the project's published code in real React.

| project and version | what was modelled | bugs found | reproduced | upstream status | link |
|---|---|---|---|---|---|
| usehooks-ts 3.1.1 (`61949134`) | `useDebounceCallback`, `useEventListener`, `useLocalStorage`, `useInterval`, `useTimeout` | 6 (5 medium, 1 low) | 6 of 6, React 18.3.1 and 19.3.1 | 4 reported (open issues or PRs), 2 not reported | [usehooks-ts.md](usehooks-ts.md) |
| zustand 5.1.1 | `useStore` over `useSyncExternalStore`; `persist` hydration with an async storage | 2 (1 high, 1 medium) | 2 of 2, React 18.3.1 and 19.3.1 | not reported; related: pmndrs/zustand#562, #3555 | [zustand.md](zustand.md) |
| react-hot-toast 2.6.1 (`e725d38`) | the toast store, `useStore`, `useToaster`, `<ToastWrapper>`'s ref callback | 6 (2 medium, 4 low) | 6 of 6, React 18.3.1 and 19.3.1 | 5 in open PRs timolins/react-hot-toast#440, #443, #445; 1 not reported | [react-hot-toast.md](react-hot-toast.md) |
| use-debounce 10.1.3 (`030d7e1a`) | `useDebouncedCallback` (leading, trailing, maxWait, flush, cancel, flushOnExit, unmount, `<Activity>`); `useThrottledCallback` through the same code | 2 (1 medium, 1 low) | 2 of 2, React 19.3.1; 1 of 2 on React 18.3.1 (the other needs `<Activity>`) | 1 fix proposed in an open PR (#242), 1 not reported | [use-debounce.md](use-debounce.md) |
| swr 2.5.1 (`7173e55`) | `useSWR` request bookkeeping: dedupe, revalidation on mount and focus, `mutate`, optimistic updates, responses in any order | 3 (2 medium, 1 low) | 3 of 3, React 18.3.1 and 19.3.1, StrictMode on and off | 1: open issue [#4354](https://github.com/vercel/swr/issues/4354); 2: not reported in this form (root cause `revalidators[0]` is open [#2333](https://github.com/vercel/swr/issues/2333)); 3: open fix [#4382](https://github.com/vercel/swr/pull/4382) | [swr.md](swr.md) |
| jotai 3.1.1 (`438018aa`) | `useAtomValue` on plain and promise atoms: reducer and subscribe effect, continuable-promise cache with Suspense | 1 (medium); sync subscribe path: none | 1 of 1, React 18.3.1 and 19.3.1 | not reported upstream | [jotai.md](jotai.md) |
| react-hook-form 7.94.0 (`236477d0`) | `isSubmitting` and `isValidating` of `useForm`: overlapping `handleSubmit` calls and async field validations | 2 (1 medium, 1 low) | 2 of 2, React 18.3.1 and 19.3.1 | 1 fixed on `master` (#14283, unreleased), 1 not fixed (two fix PRs closed unmerged: #14079, #14282; no issue) | [react-hook-form.md](react-hook-form.md) |
| valtio 2.3.2 (`15c64d4d`) | `useSnapshot` over `subscribe` (batched and sync notification, `lastSnapshot` shortcut, StrictMode, unmount); `snapshot()` and its version cache | 3 (1 high, 1 medium, 1 low) | 3 of 3, React 18.3.1 and 19.3.1, StrictMode on and off | not reported upstream; v3.0.0-alpha.0 does not show them | [valtio.md](valtio.md) |
