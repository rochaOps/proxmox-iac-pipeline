"""Exercise the inventory generator without connecting to a hypervisor."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


SCRIPT = Path(__file__).with_name("inventory_from_tf.py")
NODES = {
    "k8s-control-01": "10.100.60.20",
    **{f"k8s-worker-{i:02d}": f"10.100.60.{20 + i}" for i in range(1, 4)},
}


class InventoryTests(unittest.TestCase):
    def run_generator(self, payload):
        with tempfile.TemporaryDirectory() as directory:
            input_file = Path(directory) / "output.json"
            input_file.write_text(json.dumps(payload), encoding="utf-8")
            return subprocess.run(
                [sys.executable, str(SCRIPT), str(input_file)],
                capture_output=True,
                text=True,
                check=False,
            )

    def get_lab(self, payload):
        result = self.run_generator(payload)
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(result.stdout)["all"]["children"]["lab"]

    def test_complete_cluster(self):
        lab = self.get_lab(NODES)
        groups = lab["children"]["kubernetes"]["children"]
        self.assertEqual(list(groups["kube_control_plane"]["hosts"]), ["k8s-control-01"])
        self.assertEqual(len(groups["kube_workers"]["hosts"]), 3)
        self.assertEqual(groups["kube_workers"]["hosts"]["k8s-worker-02"]["ansible_host"], NODES["k8s-worker-02"])

    def test_missing_ip_fails(self):
        result = self.run_generator({**NODES, "k8s-worker-02": None})
        self.assertEqual(result.returncode, 1)
        self.assertIn("k8s-worker-02", result.stderr)

    def test_partial_cluster_fails(self):
        result = self.run_generator({"k8s-control-01": NODES["k8s-control-01"]})
        self.assertEqual(result.returncode, 1)
        self.assertIn("incomplete Kubernetes inventory", result.stderr)

    def test_empty_lab_is_valid(self):
        lab = self.get_lab({})
        self.assertEqual(lab["hosts"], {})
        for group in lab["children"]["kubernetes"]["children"].values():
            self.assertEqual(group["hosts"], {})

    def test_ordinary_vm_remains_in_lab(self):
        lab = self.get_lab({"example-vm": "10.100.60.100"})
        self.assertEqual(lab["hosts"], {"example-vm": {"ansible_host": "10.100.60.100"}})


if __name__ == "__main__":
    unittest.main()
