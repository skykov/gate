"""Guards the Windows update helper's private staging directories.

`begin_install` copies the helper into a folder under the system temp directory
and `install_portable` unpacks the portable archive into one. The name used to
be the process id plus a clock reading, so two calls landing in the same clock
tick picked the same directory and the second one failed with `AlreadyExists`
(run 50451706873). Both call sites now go through `create_temp_directory`, which
mixes in an atomic counter and skips a name that is already taken.
"""

from __future__ import annotations

import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
RUST = ROOT / "crates/gate-update/src/windows.rs"


class UpdateStagingDirectoryTest(unittest.TestCase):
    def setUp(self) -> None:
        self.source = RUST.read_text(encoding="utf-8")

    def test_staging_names_use_the_shared_helper(self) -> None:
        self.assertIn(
            "fn create_temp_directory(prefix: &str) -> io::Result<PathBuf>",
            self.source,
        )
        self.assertIn("static TEMP_DIRECTORY_SEQUENCE: AtomicU64", self.source)
        self.assertIn('create_temp_directory("GatePortable")', self.source)
        self.assertIn(
            'create_temp_directory(&format!("GateUpdate-{parent_pid}"))',
            self.source,
        )

    def test_staging_names_carry_a_counter_and_skip_taken_names(self) -> None:
        start = self.source.index("fn create_temp_directory(")
        end = self.source.index("\nfn install_portable(", start)
        body = self.source[start:end]
        self.assertIn("TEMP_DIRECTORY_SEQUENCE.fetch_add(1, Ordering::Relaxed)", body)
        self.assertIn("{prefix}-{}-{unique}-{sequence}", body)
        self.assertIn("io::ErrorKind::AlreadyExists => continue", body)

    def test_no_temp_directory_is_named_from_only_the_process_and_clock(self) -> None:
        self.assertNotIn('"GatePortable-{}-{unique}"', self.source)
        self.assertNotIn('"GateUpdate-{parent_pid}-{unique}"', self.source)


if __name__ == "__main__":
    unittest.main()
