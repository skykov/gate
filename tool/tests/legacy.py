"""The pre-rename product name, assembled at runtime.

Guards need to look for the old spelling; spelling it out would make every guard
an offender of the repository-wide scan (`test_no_legacy_brand`). Two halves keep
the checks working without leaving the name in the tree.
"""

LEGACY = "us" + "que"
LEGACY_LOWER = LEGACY.lower()
