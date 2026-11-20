import base64
import json
import sys
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
from release_tdservice import ReleaseError, release


CANDIDATE = "registry.example.test/tdservice@sha256:" + "b" * 64
PREVIOUS = "registry.example.test/tdservice:old"
REVISION = "c" * 40


class FakeDocker:
    def __init__(self, files):
        self.files = files
        self.running = PREVIOUS
        self.config_files = files[:]
        self.calls = []
        self.fail_preflight = False
        self.fail_health = None
        self.fail_recovery = False
        self.revision = REVISION
        self.candidate_container_id = "id:" + CANDIDATE
        self.running_hash = "basehash"
        self.images = {PREVIOUS: "id:" + PREVIOUS, CANDIDATE: "id:" + CANDIDATE}
        self.move_previous_tag = False
        self.container_id = "container-id"
        self.replace_container_on_failure = False
        self.concurrent_replacement_at_start = None
        self.replace_recovery_files = False
        self.health_checks = []

    def __call__(self, phase, *args):
        self.calls.append(phase)
        if args[0] == "compose":
            files = [args[i + 1] for i, value in enumerate(args) if value == "-f"]
            self_project = args[args.index("--project-name") + 1]
            assert self_project == "fixture"
            assert files[:len(self.files)] == self.files
            if "config" in args:
                image = PREVIOUS if len(files) == len(self.files) else json.loads(Path(files[-1]).read_text())["services"]["api"]["image"]
                if "--hash" in args:
                    return "api " + ("newhash" if image == CANDIDATE else "basehash")
                if "--images" in args:
                    return f"{image}\npostgres:17"
                return json.dumps({"services": {"api": {"image": image}, "db": {"image": "postgres:17"}}})
            if "ps" in args:
                return self.container_id
            if "run" in args:
                assert "--rm" in args and "--no-deps" in args
                assert args[args.index("--pull") + 1] == "never"
                assert "READ ONLY" in args[-1]
                assert "BusinessEmailVerificationHistory" in args[-1]
                if self.fail_preflight:
                    raise ReleaseError("preflight rechazado")
                return ""
            if "up" in args:
                assert "--no-deps" in args and "--no-build" in args
                assert args[args.index("--pull") + 1] == "never" and args[-1] == "api"
                cfg = self(phase + "-config", *args[:args.index("up")], "config", "--format", "json", "api")
                if phase == "arranque del candidato" and self.concurrent_replacement_at_start:
                    self.container_id = "concurrent-id"
                    self.running_hash = "newhash" if self.concurrent_replacement_at_start == "same-hash" else "foreign-hash"
                    self.config_files = [*self.files, "outside-delivery.yaml"]
                    if self.concurrent_replacement_at_start == "failure":
                        raise ReleaseError("up interrumpido")
                    return ""
                self.running = json.loads(cfg)["services"]["api"]["image"]
                self.running_hash = "newhash" if self.running == CANDIDATE else "basehash"
                self.config_files = [*files, "outside-delivery.yaml"] if (
                    phase == "arranque de reversión" and self.replace_recovery_files
                ) else files
                return ""
        if args[:2] == ("image", "inspect"):
            return self.revision if "revision" in args[-1] else self.images[args[2]]
        if args[:2] == ("image", "tag"):
            self.images[args[3]] = args[2]
            return ""
        if args[0] == "inspect":
            if "config_files" in args[-1]:
                return ",".join(self.config_files)
            if "config-hash" in args[-1]:
                return self.running_hash
            return self.candidate_container_id if self.running == CANDIDATE else self.images[self.running]
        if args[0] == "exec":
            endpoint = args[-1]
            self.health_checks.append((self.running, endpoint))
            if self.running == CANDIDATE and endpoint == self.fail_health:
                if self.move_previous_tag:
                    self.images[PREVIOUS] = "moved-image"
                if self.replace_container_on_failure:
                    self.container_id = "concurrent-id"
                raise ReleaseError("candidato sin salud")
            if self.running == PREVIOUS and phase == "salud recuperada" and self.fail_recovery:
                raise ReleaseError("anterior sin salud")
            return ""
        if args[0] == "pull":
            assert args[1] == CANDIDATE
            return ""
        raise AssertionError(args)


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        self.tmp = TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.files = [self.root / "compose.yaml", self.root / "compose.required.yaml"]
        for p in self.files:
            p.write_text("{}", encoding="utf-8")
        self.overlay = self.root / "compose.tdservice-release.json"
        self.docker = FakeDocker([str(p.resolve()) for p in self.files])

    def deploy(self):
        release("fixture", "api", self.files, CANDIDATE, REVISION, docker=self.docker)

    def test_applies_only_the_requested_service_after_preflight_and_checks_both_routes(self):
        self.deploy()
        self.assertEqual(self.docker.running, CANDIDATE)
        self.assertEqual(json.loads(self.overlay.read_text())["services"]["api"]["image"], CANDIDATE)
        self.assertEqual(self.docker.health_checks[-2:], [(CANDIDATE, "/api/health"), (CANDIDATE, "/api/health/subscriptions")])
        self.assertEqual([p.read_text() for p in self.files], ["{}", "{}"])

    def test_bad_schema_does_not_replace_current_service_or_leave_an_override(self):
        self.docker.fail_preflight = True
        with self.assertRaisesRegex(ReleaseError, "preflight"):
            self.deploy()
        self.assertEqual(self.docker.running, PREVIOUS)
        self.assertFalse(self.overlay.exists())

    def test_bad_candidate_restores_exact_previous_override_and_keeps_release_failed(self):
        previous_bytes = json.dumps({"services": {"api": {"image": PREVIOUS}}}, indent=4).encode()
        self.overlay.write_bytes(previous_bytes)
        self.docker.config_files.append(str(self.overlay))
        self.docker.fail_health = "/api/health/subscriptions"
        with self.assertRaisesRegex(ReleaseError, "anterior restaurada"):
            self.deploy()
        self.assertEqual(self.overlay.read_bytes(), previous_bytes)
        self.assertEqual(self.docker.running, PREVIOUS)
        self.assertEqual(self.docker.health_checks[-1], (PREVIOUS, "/api/health"))

    def test_fails_closed_when_active_compose_files_differ(self):
        self.docker.config_files.append("unverified.yaml")
        with self.assertRaisesRegex(ReleaseError, "archivos Compose activos"):
            self.deploy()
        self.assertNotIn("descarga de candidato", self.docker.calls)
        self.assertFalse(self.overlay.exists())

    def test_artifact_from_wrong_revision_stops_before_preflight_or_replacement(self):
        self.docker.revision = "d" * 40
        with self.assertRaisesRegex(ReleaseError, "no corresponde"):
            self.deploy()
        self.assertFalse(self.overlay.exists())
        self.assertNotIn("preflight de esquema", self.docker.calls)

    def test_wrong_running_image_reverts_to_manifest_without_an_override(self):
        self.docker.candidate_container_id = "different-id"
        with self.assertRaisesRegex(ReleaseError, "anterior restaurada"):
            self.deploy()
        self.assertFalse(self.overlay.exists())
        self.assertEqual(self.docker.running, PREVIOUS)

    def test_reports_failed_recovery_without_claiming_the_previous_service_is_healthy(self):
        previous_bytes = json.dumps({"services": {"api": {"image": PREVIOUS}}}, indent=4).encode()
        self.overlay.write_bytes(previous_bytes)
        self.docker.config_files.append(str(self.overlay))
        self.docker.fail_health = "/api/health"
        self.docker.fail_recovery = True
        with self.assertRaisesRegex(ReleaseError, "reversión no verificada"):
            self.deploy()
        self.assertEqual(self.docker.running, PREVIOUS)
        self.assertEqual(self.overlay.read_bytes(), previous_bytes)
        recovery = json.loads((self.overlay.with_suffix(".lock") / "recovery.json").read_text())
        self.assertEqual(set(recovery), {"project", "service", "previous_id", "rollback_ref", "candidate_ref", "candidate_id", "previous_overlay_b64"})
        self.assertEqual(recovery["previous_id"], "id:" + PREVIOUS)
        self.assertEqual(self.docker.images[recovery["rollback_ref"]], "id:" + PREVIOUS)
        self.assertEqual(base64.b64decode(recovery["previous_overlay_b64"]), previous_bytes)

    def test_rejects_effective_config_drift_before_candidate_download(self):
        self.docker.running_hash = "different"
        with self.assertRaisesRegex(ReleaseError, "configuración efectiva"):
            self.deploy()
        self.assertNotIn("descarga de candidato", self.docker.calls)
        self.assertFalse(self.overlay.exists())

    def test_restores_preserved_old_id_even_if_the_original_tag_moves(self):
        self.docker.fail_health = "/api/health"
        self.docker.move_previous_tag = True
        with self.assertRaisesRegex(ReleaseError, "anterior restaurada"):
            self.deploy()
        ref = json.loads(self.overlay.read_text())["services"]["api"]["image"]
        self.assertEqual(self.docker.images[ref], "id:" + PREVIOUS)
        self.assertNotEqual(ref, PREVIOUS)
        self.assertEqual(self.docker.running, ref)

    def test_does_not_recreate_a_service_replaced_by_another_operator(self):
        self.docker.fail_health = "/api/health"
        self.docker.replace_container_on_failure = True
        with self.assertRaisesRegex(ReleaseError, "cambios concurrentes"):
            self.deploy()
        self.assertTrue((self.overlay.with_suffix(".lock") / "recovery.json").is_file())
        self.assertNotIn("arranque de reversión", self.docker.calls)

    def test_does_not_rollback_over_an_unknown_container_seen_during_candidate_start(self):
        for mode in ("failure", "success", "same-hash"):
            with self.subTest(up=mode):
                docker = FakeDocker([str(p.resolve()) for p in self.files])
                docker.concurrent_replacement_at_start = mode
                root = self.root / mode
                root.mkdir()
                files = [root / p.name for p in self.files]
                for p in files:
                    p.write_text("{}", encoding="utf-8")
                docker.files = [str(p.resolve()) for p in files]
                docker.config_files = docker.files[:]
                with self.assertRaisesRegex(ReleaseError, "cambios concurrentes"):
                    release("fixture", "api", files, CANDIDATE, REVISION, docker=docker)
                self.assertEqual(docker.container_id, "concurrent-id")
                self.assertEqual(docker.running_hash, "newhash" if mode == "same-hash" else "foreign-hash")
                self.assertNotIn("arranque de reversión", docker.calls)
                self.assertTrue((root / "compose.tdservice-release.lock/recovery.json").is_file())

    def test_recovery_is_not_certified_if_runtime_uses_other_compose_files(self):
        self.docker.fail_health = "/api/health"
        self.docker.replace_recovery_files = True
        with self.assertRaisesRegex(ReleaseError, "reversión no verificada"):
            self.deploy()
        self.assertTrue((self.overlay.with_suffix(".lock") / "recovery.json").is_file())
        self.assertNotIn("salud recuperada", self.docker.calls)


if __name__ == "__main__":
    unittest.main()
