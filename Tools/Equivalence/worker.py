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
            self._ready()

    def _destination(self):
        # On a cold hosted runner even the first inventory read can block after
        # bootstatus has finished. Bound recovery to one read per shard.
        command = ["xcrun", "simctl", "list", "devices", "--json"]
        retry = None
        try:
            data = subprocess.check_output(command, timeout=60)
        except subprocess.TimeoutExpired:
            require("inventoryRetry" not in self.simulator, "Repeated simulator inventory timeout")
            retry = dict(completedLaunches=self.launches, status="requested", timeoutSeconds=360)
            self.simulator["inventoryRetry"] = retry
            data = subprocess.check_output(command, timeout=retry["timeoutSeconds"])
        inventory = json.loads(data)
        devices = inventory["devices"].get(self.simulator["identifier"], [])
        matching = [d for d in devices if d["udid"] == self.device and d["isAvailable"]]
        require(len(matching) == 1, "The original simulator is unavailable on the recorded runtime")
        if retry is not None:
            retry["status"] = "located"
        return matching[0]

    def _ready(self):
        # A host-side comparison may leave the simulator idle for several minutes.
        # Restore only our original, explicitly shut down device, before spawning.
        entry = self._destination()
        model = self.simulator.setdefault("deviceType", entry["deviceTypeIdentifier"])
        require(entry["deviceTypeIdentifier"] == model, "Simulator device type changed")
        if entry["state"] == "Shutdown":
            require("reboot" not in self.simulator, "Simulator shut down repeatedly")
            receipt = dict(completedLaunches=self.launches, status="requested")
            self.simulator["reboot"] = receipt
            subprocess.run(["xcrun", "simctl", "bootstatus", self.device, "-b"], timeout=300, check=True)
            entry = self._destination()
            require(entry["state"] == "Booted" and entry["deviceTypeIdentifier"] == model,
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
