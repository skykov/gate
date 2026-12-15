"""The Android build must survive a throttled artefact repository.

CI has already lost a full APK job twice to ``Received status code 429 from
server: Too Many Requests`` while resolving the Kotlin Gradle plugin. Both
mitigations are cheap and independent, so the build carries both: a second
mirror of Maven Central and Gradle's own retry budget.
"""

from __future__ import annotations

import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
SETTINGS = ROOT / "apps/gate_gui/android/settings.gradle.kts"
BUILD = ROOT / "apps/gate_gui/android/build.gradle.kts"
INIT_SCRIPT = ROOT / "packaging/android/maven-mirror.init.gradle"
WORKFLOW = ROOT / ".github/workflows/gate-build.yml"

MIRROR = "https://maven-central.storage-download.googleapis.com/maven2"


def _text(path: pathlib.Path) -> str:
    return path.read_text(encoding="utf-8-sig")


class AndroidRepositoryResilienceTest(unittest.TestCase):
    def test_the_plugin_repositories_carry_a_mirror_before_maven_central(self) -> None:
        text = _text(SETTINGS)
        self.assertIn(f'maven("{MIRROR}")', text)
        self.assertLess(
            text.index(MIRROR),
            text.index("mavenCentral()"),
            "the mirror has to be asked before the repository that throttles us",
        )
        self.assertIn("google()", text)
        self.assertIn("gradlePluginPortal()", text)

    def test_the_project_repositories_carry_the_same_mirror(self) -> None:
        text = _text(BUILD)
        self.assertIn(f'maven("{MIRROR}")', text)
        self.assertLess(text.index(MIRROR), text.index("mavenCentral()"))

    def test_the_apk_step_gives_gradle_a_retry_budget(self) -> None:
        text = _text(WORKFLOW)
        self.assertIn("GRADLE_OPTS", text)
        self.assertIn("org.gradle.internal.repository.max.retries=6", text)
        self.assertIn("org.gradle.internal.repository.initial.backoff=3000", text)

    def test_an_init_script_reaches_the_plugin_resolution_too(self) -> None:
        text = _text(INIT_SCRIPT)
        self.assertIn(MIRROR, text)
        self.assertIn("settingsEvaluated", text)
        self.assertIn("pluginManagement.repositories", text)
        self.assertLess(text.index(MIRROR), text.index("mavenCentral()"))
        # Project-level repositories from an init script trip Gradle's
        # "prefer settings repositories" switch and fail the build outright.
        self.assertNotIn("allprojects", text)

    def test_the_apk_job_installs_the_init_script_and_caches_artefacts(self) -> None:
        text = _text(WORKFLOW)
        self.assertIn('cp packaging/android/maven-mirror.init.gradle', text)
        self.assertIn("$HOME/.gradle/init.d/gate-mirror.gradle", text)
        self.assertIn("actions/cache@v4", text)
        self.assertIn("~/.gradle/caches", text)


if __name__ == "__main__":
    unittest.main()
