"""One config per scenario, renderer, React version, StrictMode and fix."""
SCENARIOS = [  # name, module, invariant, Env, extra constants, fix
    ("SwitchShows", "Switch", "ShowsItsToaster", "NoEnv", 'Start_ = "mounted"', "snapshot"),
    ("SwitchCrash", "Switch", "NeverCrashes", "NoEnv", 'Start_ = "late"', "snapshot"),
    ("SwitchRemoves", "Switch", "DismissedIsRemoved", "Tick", 'Start_ = "mounted"', "dispatch"),
    ("Remount", "Remount", "NeverRemovesVisible", "Tick", "", "clear"),
    ("TimingRemove", "Timing", "NeverRemovesVisible", "Tick", "", "recheck"),
    ("TimingPause", "Timing", "PausedOnlyWhileShown", "Tick", "", "pause"),
    ("PromiseIcon", "Promise", "SuccessHasItsOwnIcon", "NoEnv", "", None),
]
import os
os.makedirs("cfg", exist_ok=True)
import os
os.makedirs("cfg", exist_ok=True)
names = []
for name, module, inv, env, extra, fix in SCENARIOS:
    for headless in ("FALSE", "TRUE"):
        for react in (19, 18):
            for strict in ("FALSE", "TRUE"):
                # SwitchRemoves and the like need the snapshot fix to be reachable too
                for fixed in ([""] + ([fix] if fix else [])):
                    run = "-".join([name, "headless" if headless == "TRUE" else "toaster",
                                    str(react), "strict" if strict == "TRUE" else "plain",
                                    "fixed" if fixed else "asis"])
                    names.append(f"{run} {module}")
                    fixes = '{"%s"}' % fixed if fixed else "{}"
                    open(f"cfg/{run}.cfg", "w").write(f"""SPECIFICATION Spec
INVARIANT {inv}
ALIAS Brief
CHECK_DEADLOCK FALSE
CONSTANTS
  ReactMajor = {react}
  StrictMode = {strict}
  Trace = FALSE
  RootElement <- App
  InitialWorld <- World
  Render <- View
  InitState <- Hooks
  Do <- Act
  Apply <- NoUpdaters
  Env <- {env}
  Headless = {headless}
  Fix = {fixes}
  {extra}
""")
open("runs.txt", "w").write("\n".join(names) + "\n")
