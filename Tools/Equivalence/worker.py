"""Launch the conformance executable once per measurement on a fixed destination."""
import json
import os
import signal
import subprocess

from Equivalence.inputs import ROOT, read
from Equivalence.receipts import require


class Worker:
    def __init__(self, binary, *, device=None, simulator=None):
        self.binary = binary
        self.device = device
        self.simulator = simulator
        self.launches = 0
        require((device is None) == (simulator is None), "Incomplete simulator destination")
        if device is not None:
            entry = self._destination()
            require(entry["state"] == "Booted", "Initial simulator boot did not complete")
            simulator["deviceType"] = entry["deviceTypeIdentifier"]

    def _destination(self):
        inventory = json.loads(subprocess.check_output(
            ["xcrun", "simctl", "list", "devices", "--json"], timeout=60))
        devices = inventory["devices"].get(self.simulator["identifier"], [])
        matching = [d for d in devices if d["udid"] == self.device and d["isAvailable"]]
        require(len(matching) == 1, "The original simulator is unavailable on the recorded runtime")
        return matching[0]

    def _ready(self):
        # A host-side comparison may leave the simulator idle for several minutes.
        # Restore only our original, explicitly shut down device, before spawning.
        entry = self._destination()
        require(entry["deviceTypeIdentifier"] == self.simulator["deviceType"], "Simulator device type changed")
        if entry["state"] == "Shutdown":
            require("reboot" not in self.simulator, "Simulator shut down repeatedly")
            receipt = dict(completedLaunches=self.launches, status="requested")
            self.simulator["reboot"] = receipt
            subprocess.run(["xcrun", "simctl", "bootstatus", self.device, "-b"], timeout=300, check=True)
            entry = self._destination()
            require(entry["state"] == "Booted" and entry["deviceTypeIdentifier"] == self.simulator["deviceType"],
                    "Original simulator did not return after reboot")
            receipt["status"] = "booted"
        require(entry["state"] == "Booted", "Simulator is not ready for launch")

    def run(self, arguments, path):
        path.unlink(missing_ok=True)
        command = [self.binary, *arguments, path]
        if self.device is not None:
            self._ready()
            command = ["xcrun", "simctl", "spawn", self.device, *command]
        # Never retry a launched command, a timeout or an invalid report.
        with subprocess.Popen(command, cwd=ROOT, start_new_session=True) as child:
            try:
                code = child.wait(timeout=25 * 60)
            except subprocess.TimeoutExpired:
                try:
                    os.killpg(child.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                raise RuntimeError("Native conformance worker timed out") from None
            require(code == 0, f"Native conformance worker exited with status {code}")
        require(path.is_file() and 0 < path.stat().st_size <= 512 * 1024**2, "Missing or oversized native report")
        result = read(path)
        path.unlink()
        self.launches += 1
        return result
