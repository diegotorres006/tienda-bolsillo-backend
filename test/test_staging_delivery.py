import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from textwrap import dedent
import unittest


ROOT = Path(__file__).resolve().parents[1]
STAGING = ROOT / "scripts/deploy_staging.sh"
REGISTRY = "registry.example.invalid/team/tienda"
REF = f"{REGISTRY}/tdservice@sha256:{'a' * 64}"
REVISION = "b" * 40
PIPELINE = "40201"
JUMP = "[jump.example.invalid]:2222"
TARGET = "target.example.invalid"


def production_job():
    return (ROOT / "gitlab-ci/common.yml").read_text(encoding="utf-8").split("\ndeploy_production:\n", 1)[1]


class StagingJobTests(unittest.TestCase):
    def test_job_uses_same_pipeline_artifact_and_does_not_restart_stack(self):
        workflow = (ROOT / "gitlab-ci/common.yml").read_text(encoding="utf-8")
        job = workflow.split("\ndeploy_staging:\n", 1)[1].split("\ndeploy_production:\n", 1)[0]
        self.assertIn("resource_group: tdservice-staging", job)
        self.assertIn("- job: build_and_push\n      artifacts: true", job)
        self.assertIn("sh scripts/deploy_staging.sh", job)
        self.assertIn('if: \'$CI_COMMIT_BRANCH == "development" || $CI_COMMIT_BRANCH == "main"\'', job)
        self.assertIn("when: manual", job)
        for removed in ("ssh-keyscan", "StrictHostKeyChecking=no", "sed -i", "docker compose down"):
            self.assertNotIn(removed, job)

    def test_production_requires_both_artifacts_from_earlier_stages(self):
        workflow = (ROOT / "gitlab-ci/common.yml").read_text(encoding="utf-8")
        self.assertIn("- docker\n  - staging\n  - deploy", workflow)
        stage = workflow.split("\ndeploy_staging:\n", 1)[1].split("\ndeploy_production:\n", 1)[0]
        self.assertIn("stage: staging", stage)
        self.assertIn("when: on_success", stage)
        self.assertIn("- staging-release.txt", stage)
        job = production_job()
        self.assertIn("- job: build_and_push\n      artifacts: true", job)
        self.assertIn("- job: deploy_staging\n      artifacts: true", job)
        self.assertNotIn("optional: true", job)
        self.assertIn('if: \'$CI_COMMIT_BRANCH == "main"\'\n      when: manual', job)


@unittest.skipUnless(os.name == "posix" and shutil.which("sh"), "requiere shell POSIX")
class StagingTransportTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="tb-staging-test-")
        self.addCleanup(tmp.cleanup)
        self.work = Path(tmp.name)
        bin_dir = self.work / "bin"
        bin_dir.mkdir()
        self.trace = self.work / "trace.json"
        self.known = self.work / "known-hosts-fixture"
        self.known.write_text(f"{JUMP} ssh-ed25519 fixture\n{TARGET} ssh-ed25519 fixture\n")
        self.artifact = self.work / "release-image.txt"
        self.artifact.write_text(REF + "\n")
        self.receipt = self.work / "staging-release.txt"
        script = self.work / "scripts/release_tdservice.py"
        script.parent.mkdir()
        self.payload = b"# synthetic remote payload\n"
        script.write_bytes(self.payload)
        self.env = {
            "PATH": os.pathsep.join((str(bin_dir), str(Path(sys.executable).parent), os.defpath)),
            "HOME": str(self.work), "TRACE": str(self.trace), "REMOTE_EXIT": "0",
            "STAGING_JUMP_HOST": "jump.example.invalid", "STAGING_JUMP_PORT": "2222",
            "STAGING_JUMP_USER": "tester", "STAGING_INTERNAL_HOST": TARGET,
            "STAGING_SSH_KNOWN_HOSTS": str(self.known), "STAGING_SSH_PRIVATE_KEY": "synthetic-key",
            "STAGING_COMPOSE_PROJECT": "shop", "STAGING_COMPOSE_SERVICE": "tdservice",
            "STAGING_COMPOSE_FILES": "/srv/staging/compose.yaml:/srv/staging/override.yaml",
            "CI_REGISTRY_IMAGE": REGISTRY, "CI_COMMIT_SHA": REVISION, "CI_PIPELINE_ID": PIPELINE,
            "PROD_COMPOSE_PROJECT": "shop-prod", "PROD_COMPOSE_SERVICE": "tdservice",
            "PROD_COMPOSE_FILES": "/srv/prod/compose.yaml", "PROD_USER": "fixture",
            "PROD_HOST": "production.example.invalid",
        }
        self.stub(bin_dir / "ssh-keygen", """
import sys
from pathlib import Path
_, flag, host, file_flag, path = sys.argv
assert (flag, file_flag) == ('-F', '-f')
sys.exit(not any(row.split()[0] == host for row in Path(path).read_text().splitlines()))
""")
        self.stub(bin_dir / "ssh", """
import json, os, shlex, sys
from pathlib import Path
if sys.argv[1] == '-F':
    _, _, config_file, destination, command = sys.argv
    assert destination == 'tb-staging-target'
    assert not Path('staging-release.txt').exists()
    config = Path(config_file).read_text()
    files = [shlex.split(line)[1] for line in config.splitlines() if line.strip().startswith(('IdentityFile ', 'UserKnownHostsFile '))]
    assert len(files) == 2 and all(Path(p).stat().st_mode & 0o077 == 0 for p in files)
    files = [config_file, *files]
else:
    _, first, batch, second, strict, destination, command = sys.argv
    assert (first, batch, second, strict) == ('-o', 'BatchMode=yes', '-o', 'StrictHostKeyChecking=yes')
    config, files = '', []
Path(os.environ['TRACE']).write_text(json.dumps({'config': config, 'destination': destination,
    'command': shlex.split(command), 'payload': sys.stdin.read(), 'temporary_files': files}))
sys.exit(int(os.environ['REMOTE_EXIT']))
""")

    @staticmethod
    def stub(path, source):
        path.write_text(f"#!{sys.executable}\n{source}")
        path.chmod(0o700)

    def invoke(self, **overrides):
        return subprocess.run(["sh", str(STAGING)], cwd=self.work, env={**self.env, **overrides},
                              capture_output=True, text=True, timeout=8)

    def invoke_production(self, **overrides):
        script = production_job().split("  script:\n    - |\n", 1)[1].split("\n  rules:", 1)[0]
        return subprocess.run(["sh", "-c", dedent(script)], cwd=self.work, env={**self.env, **overrides},
                              capture_output=True, text=True, timeout=8)

    def test_verified_transport_passes_exact_digest_and_revision(self):
        result = self.invoke()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.receipt.read_bytes(), f"{PIPELINE}\n{REVISION}\n{REF}\n".encode())
        call = json.loads(self.trace.read_text())
        self.assertEqual(call["command"], ["python3", "-", "shop", "tdservice", REF, REVISION,
                                          self.env["STAGING_COMPOSE_FILES"]])
        self.assertEqual(call["payload"].encode(), self.payload)
        self.assertIn("ProxyJump tb-staging-jump", call["config"])
        for rule in ("StrictHostKeyChecking yes", "BatchMode yes", "GlobalKnownHostsFile /dev/null",
                     "IdentityAgent none", "ForwardAgent no", "IdentitiesOnly yes"):
            self.assertIn(rule, call["config"])
        self.assertTrue(all(not Path(p).exists() for p in call["temporary_files"]))

    def test_missing_either_pinned_host_fails_before_ssh(self):
        for host in (JUMP, TARGET):
            with self.subTest(host=host):
                self.known.write_text(f"{host} ssh-ed25519 fixture\n")
                result = self.invoke()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("SSH", result.stderr)
                self.assertFalse(self.trace.exists())

    def test_not_a_candidate_artifact_or_invalid_arguments_never_reach_ssh(self):
        for ref, overrides in (
            (f"{REGISTRY}/tdservice:latest", {}),
            (REF.replace(REGISTRY, "other.example.invalid/project"), {}),
            (REF + "\n" + REF, {}),
            (REF[:-1], {}),
            (REF, {"CI_COMMIT_SHA": "1234567"}),
            (REF, {"STAGING_COMPOSE_FILES": "/srv/base.yaml:relative.yaml"}),
            (REF, {"STAGING_JUMP_USER": "tester\nStrictHostKeyChecking no"}),
            (REF, {"STAGING_JUMP_PORT": "65536"}),
            (REF, {"STAGING_SSH_PRIVATE_KEY": ""}),
            (REF, {"CI_PIPELINE_ID": ""}),
        ):
            with self.subTest(ref=ref, overrides=overrides):
                self.artifact.write_text(ref + "\n")
                self.assertNotEqual(self.invoke(**overrides).returncode, 0)
                self.assertFalse(self.trace.exists())

    def test_remote_failure_is_not_a_success(self):
        self.receipt.write_text("constancia de una ejecución anterior")
        result = self.invoke(REMOTE_EXIT="23")
        self.assertEqual(result.returncode, 23, result.stderr)
        self.assertFalse(self.receipt.exists())
        call = json.loads(self.trace.read_text())
        self.assertTrue(all(not Path(p).exists() for p in call["temporary_files"]))

    def test_production_rejects_missing_or_nonidentical_receipt_before_ssh(self):
        for receipt in (None, "", f"40202\n{REVISION}\n{REF}\n", f"{PIPELINE}\n{'c'*40}\n{REF}\n",
                        f"{PIPELINE}\n{REVISION}\n{REF[:-1]}c\n", f"{PIPELINE}\n{REVISION}\n",
                        f"{PIPELINE}\n{REVISION}\n{REF}\n\n"):
            with self.subTest(receipt=receipt):
                self.trace.unlink(missing_ok=True)
                if receipt is None:
                    self.receipt.unlink(missing_ok=True)
                else:
                    self.receipt.write_text(receipt)
                result = self.invoke_production()
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertFalse(self.trace.exists())

    def test_production_promotes_the_exact_artifact_that_passed_staging(self):
        staged = self.invoke()
        self.assertEqual(staged.returncode, 0, staged.stderr)
        staged_call = json.loads(self.trace.read_text())
        self.trace.unlink()
        promoted = self.invoke_production()
        self.assertEqual(promoted.returncode, 0, promoted.stderr)
        call = json.loads(self.trace.read_text())
        self.assertEqual(call["destination"], "fixture@production.example.invalid")
        self.assertEqual(call["command"], ["python3", "-", "shop-prod", "tdservice", REF, REVISION,
                                          self.env["PROD_COMPOSE_FILES"]])
        self.assertEqual(call["command"][4:6], staged_call["command"][4:6])
        self.assertEqual(call["payload"].encode(), self.payload)

    def test_matching_malformed_identifiers_cannot_reach_production_ssh(self):
        for ref, revision in ((REF[:-1], REVISION), (REF[:-1] + "z", REVISION), (REF, REVISION[:-1])):
            with self.subTest(ref=ref, revision=revision):
                self.trace.unlink(missing_ok=True)
                self.artifact.write_text(ref + "\n")
                self.receipt.write_text(f"{PIPELINE}\n{revision}\n{ref}\n")
                result = self.invoke_production(CI_COMMIT_SHA=revision)
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(self.trace.exists())
