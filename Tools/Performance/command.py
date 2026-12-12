"""Bound the lifetime and combined diagnostics of a benchmark invocation and its children."""
import os
from pathlib import Path
import selectors
import signal
import subprocess
import time

import ci


def run(command, *, cwd, timeout, budget=8 << 20, log=None, check=True, env=None, records=None):
    started = time.monotonic()
    deadline = started + timeout
    captured = bytearray()
    with subprocess.Popen(command, cwd=cwd, start_new_session=True, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, env=env) as process:
        try:
            with selectors.DefaultSelector() as selector:
                selector.register(process.stdout, selectors.EVENT_READ)
                while True:
                    remaining = deadline - time.monotonic()
                    if remaining <= 0 or not selector.select(remaining):
                        raise TimeoutError(f"Command exceeded {timeout}s")
                    chunk = os.read(process.stdout.fileno(), min(65536, budget + 1 - len(captured)))
                    if not chunk:
                        break
                    captured.extend(chunk)
                    if len(captured) > budget:
                        raise ValueError(f"Command output exceeded {budget} bytes")
            process.wait(timeout=max(0, deadline - time.monotonic()))
        except BaseException as failure:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            except PermissionError as error:
                # Darwin can report EPERM when the only member has already
                # exited. Keep the original limit failure only after reaping it.
                try:
                    process.wait(timeout=0.1)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()
                    raise error from failure
                failure.add_note(f"Process group cleanup after child exit: {error}")
            process.wait()
            raise
        finally:
            output = captured[:budget].decode(errors="replace")
            if log:
                with Path(log).open("x") as stream:
                    stream.write(ci.redact(output))
            if records is not None:
                records.append(dict(command=[ci.redact(str(arg)) for arg in command], exitCode=process.returncode,
                                    durationSeconds=round(time.monotonic() - started, 3)))
    result = subprocess.CompletedProcess(command, process.returncode, stdout=output)
    if check:
        result.check_returncode()
    return result
