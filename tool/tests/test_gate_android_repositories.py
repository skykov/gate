"""The Android build must survive a throttled artefact repository.

CI has already lost a full APK job twice to ``Received status code 429 from
server: Too Many Requests`` while resolving the Kotlin Gradle plugin, and once
more to the same answer for ``io.flutter:*_debug`` while running the Android
unit tests. The mitigations are cheap and independent, so the build carries
all of them: Flutter's own Maven repository for its engine artefacts, a second
mirror of Maven Central and Gradle's own retry budget.
"""

from __future__ import annotations

import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
SETTINGS = ROOT / "apps/gate_gui/android/settings.gradle.kts"
BUILD = ROOT / "apps/gate_gui/android/build.gradle.kts"
WORKFLOW = ROOT / ".github/workflows/gate-build.yml"

MIRROR = "https://maven-central.storage-download.googleapis.com/maven2"
FLUTTER_REPO = "https://storage.googleapis.com/download.flutter.io"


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

    def test_the_project_repositories_ask_flutter_before_maven_central(self) -> None:
        # io.flutter:armeabi_v7a_debug and friends are served by Flutter's own
        # Maven repository; Maven Central only mirrors them and throttles CI.
        text = _text(BUILD)
        self.assertIn(f'maven("{FLUTTER_REPO}")', text)
        self.assertIn("allprojects", text)
        self.assertLess(
            text.index(FLUTTER_REPO),
            text.index(MIRROR),
            "Flutter's repository answers first, then the Maven Central mirror",
        )

    def test_the_apk_step_gives_gradle_a_retry_budget(self) -> None:
        text = _text(WORKFLOW)
        self.assertIn("GRADLE_OPTS", text)
        self.assertIn("org.gradle.internal.repository.max.retries=6", text)
        self.assertIn("org.gradle.internal.repository.initial.backoff=3000", text)

    def test_the_apk_job_caches_the_gradle_artefacts(self) -> None:
        # A mirror in front of plugin resolution fails Gradle's dependency
        # verification (the mirror's POM bytes are not the ones the metadata
        # records), so the cache is what removes the network from the picture.
        text = _text(WORKFLOW)
        self.assertIn("actions/cache@v4", text)
        self.assertIn("~/.gradle/caches", text)
        self.assertIn("~/.gradle/wrapper", text)


if __name__ == "__main__":
    unittest.main()
