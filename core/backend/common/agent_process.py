"""What every helper that runs a coding agent shares: sane time limits from the
environment, the state directory, and ending an agent with everything it started.
Prints nothing and never exits.
"""
import math
import os
import signal


def env_seconds(name, default, cap):
    """A sane, positive, finite number of seconds from the environment, else the
    default. Junk, inf/nan and absurd values (over `cap`) all fall back, so a bad
    setting can never make a runner wait forever on a live agent."""
    try:
        value = float(os.environ.get(name, ""))
    except ValueError:
        return default
    if not math.isfinite(value) or value <= 0 or value > cap:
        return default
    return value


def state_home():
    """XDG_STATE_HOME, but only when it is absolute — the spec says a relative value
    must be ignored (otherwise the files would land under whatever the runner's
    working directory happens to be)."""
    state = os.environ.get("XDG_STATE_HOME") or ""
    if not os.path.isabs(state):
        return os.path.join(os.path.expanduser("~"), ".local", "state")
    return state


def stop_group(proc, grace):
    """TERM the agent's whole process group, then KILL it after `grace` seconds.

    The KILL always goes to the group, so an agent that ignores SIGTERM and anything
    it started die too (unless they left the group themselves).
    """
    try:
        pgid = os.getpgid(proc.pid)
    except OSError:
        return
    for sig in (signal.SIGTERM, signal.SIGKILL):
        try:
            os.killpg(pgid, sig)
        except Exception:  # noqa: BLE001 - a failed signal must not skip the next one
            pass
        try:
            proc.wait(timeout=grace)
        except Exception:  # noqa: BLE001 - nor may a failed wait
            pass
