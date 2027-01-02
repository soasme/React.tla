--------------------------- MODULE StreamHydrate ----------------------------
(***************************************************************************)
(* A streaming SSR page: the shell mounts with an external theme store,    *)
(* while Profile and Feed stream behind sibling Suspense boundaries in any *)
(* order. Feed hydrates and accepts a like click as soon as its chunk      *)
(* arrives, even if Profile is still streaming.                            *)
(***************************************************************************)
EXTENDS React

ShellWorld == [ready |-> {}, theme |-> "light"]
StreamedWorld == [ready |-> {"profile", "feed"}, theme |-> "light"]
App == StreamHydrate(ShellWorld, StreamedWorld, Element("Page", NoProps))
World == [ready |-> {"profile", "feed"}, theme |-> "dark"]

View(type, props, state, w) ==
    CASE type = "Page" ->
           Output(<<Element("Header", NoProps),
                    Suspense("profile", <<Element("Skeleton", NoProps)>>,
                             <<Element("Profile", NoProps)>>),
                    Suspense("feed", <<Element("Skeleton", NoProps)>>,
                             <<Element("Feed", NoProps)>>)>>,
                  <<>>, {})
      [] type = "Header" ->
           Output(<<Text(state.theme)>>, <<>>, {})
      [] type = "Profile" ->
           IF "profile" \in w.ready THEN Output(<<Text("bio")>>, <<>>, {}) ELSE Suspend
      [] type = "Feed" ->
           IF "feed" \in w.ready
           THEN Output(<<Text(state.theme)>>, <<>>, IF state.likes = 0 THEN {"like"} ELSE {})
           ELSE Suspend
      [] OTHER -> Output(<<Text("loading")>>, <<>>, {})

Hooks(type, props) ==
    CASE type = "Header" ->
           WithHooks([none |-> 0], <<UseSyncExternalStore("theme", <<>>)>>)
      [] type = "Feed" ->
           WithHooks([likes |-> 0], <<UseSyncExternalStore("theme", <<>>)>>)
      [] OTHER -> [none |-> 0]

Updaters(fn, value, arg) ==
    IF fn = "theme" THEN value.theme ELSE value

Act(type, action, ctx, w) ==
    IF action = <<"event", "like">>
    THEN Result(w, <<Set(ctx.self, "likes", ctx.state.likes + 1)>>, <<>>)
    ELSE Nothing(w)

NoClientFallback ==
    Instances("Skeleton") = {}

FeedBounded ==
    \A p \in Instances("Feed") : StateOf(p).likes <= 1

ShellHydrated ==
    status = "mounted" => Instances("Header") # {}

SyncedAtRest ==
    (Quiescent /\ \A p \in DOMAIN tree : tree[p].ssr # "streaming") =>
        /\ Instances("Profile") # {}
        /\ Instances("Feed") # {}
        /\ \A p \in Instances("Header") : StateOf(p).theme = world.theme
        /\ \A p \in Instances("Feed") : StateOf(p).theme = world.theme
=============================================================================
