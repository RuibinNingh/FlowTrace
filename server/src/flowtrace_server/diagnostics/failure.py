"""Where an exception came from. Never its message, arguments or locals.

An exception's text can carry an amount, a note or SQL parameters, so only its
class, positions inside this package and PostgreSQL's own identifiers are kept.
"""

import re
from pathlib import Path
from traceback import walk_tb

PACKAGE = Path(__file__).resolve().parent.parent
MAX_FRAMES = 10
TYPE = re.compile(r"[A-Za-z_][A-Za-z0-9_]{0,79}\Z")
FRAME = re.compile(r"[A-Za-z0-9_/]{1,100}\.py:[0-9]{1,6} [A-Za-z0-9_.<>]{1,100}\Z")
SQLSTATE = re.compile(r"[0-9A-Z]{5}\Z")
CONSTRAINT = re.compile(r"[a-z_][a-z0-9_]{0,62}\Z")


def _frames(error: BaseException) -> list[str]:
    output = []
    for frame, line in walk_tb(error.__traceback__):
        try:
            name = Path(frame.f_code.co_filename).resolve().relative_to(PACKAGE).as_posix()
        except (OSError, ValueError):
            continue
        output.append(f"{name}:{line} {frame.f_code.co_qualname}")
    return output


def describe(error: BaseException) -> dict:
    """Newest position first, following the cause the code did not hide."""
    chain = [error]
    while len(chain) < 6:
        last = chain[-1]
        if isinstance(last, BaseExceptionGroup) and len(last.exceptions) == 1:
            following = last.exceptions[0]
        else:
            following = last.__cause__ or (None if last.__suppress_context__ else last.__context__)
        if following is None or following in chain:
            break
        chain.append(following)
    frames = list(dict.fromkeys(frame for item in chain for frame in _frames(item)))
    result = {"error_type": type(error).__name__, "frames": frames[::-1][:MAX_FRAMES]}
    if len(chain) > 1:
        result["cause_type"] = type(chain[-1]).__name__
    for item in chain:
        native = getattr(item, "orig", None) or item
        state = getattr(native, "sqlstate", None)
        if isinstance(state, str):
            result["sqlstate"] = state
            result["constraint"] = getattr(getattr(native, "diag", None), "constraint_name", None)
            break
    return result


def project(fields: dict) -> dict:
    """The same shapes are checked again whenever a stored record is read."""
    output = {}
    for key, shape in (
        ("error_type", TYPE),
        ("cause_type", TYPE),
        ("sqlstate", SQLSTATE),
        ("constraint", CONSTRAINT),
    ):
        value = fields.get(key)
        if isinstance(value, str) and shape.match(value):
            output[key] = value
    frames = fields.get("frames")
    if isinstance(frames, list):
        valid = [f for f in frames[:MAX_FRAMES] if isinstance(f, str) and FRAME.match(f)]
        if valid:
            output["frames"] = valid
    return output
