#!/usr/bin/env python3
"""Tests for the wolfBoot native MSVC SBOM settings capture."""

import importlib.util
import shutil
import tempfile
import unittest
from argparse import Namespace
from pathlib import Path
from unittest.mock import patch


SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "wolfboot-sbom-msvc.py"
SPEC = importlib.util.spec_from_file_location("sbom_msvc", SCRIPT)
SBOM = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(SBOM)


class CaptureTests(unittest.TestCase):
    def test_definition_parser(self):
        definitions = SBOM.read_definitions(
            "#define A 1\n#undef A\n#define B 2\n"
            "# define B 3\n#define C(x) (x)\n#define D (4)\n"
            "#define E first \\\nsecond\n#define F\n", {"A": "0", "C": "0"})
        self.assertEqual(definitions, {"B": "3", "D": "(4)",
                                       "E": "first second", "F": ""})

    @staticmethod
    def arguments(compiler="cl.exe", compiler_id="MSVC", settings_h="settings.h"):
        return Namespace(compiler=compiler, compiler_id=compiler_id,
                         configuration="Debug", settings_h=settings_h,
                         define=["WOLFSSL_USER_SETTINGS", "WOLFBOOT_SIGN_ED25519"],
                         include_dir=["include with spaces"])

    def test_final_membership_when_dump_omits_undef(self):
        dump = ("#define wolfboot_sbom_probe 2\n"
                "#define wolfboot_sbom_removed 1\n#define STALE 9\n"
                "#define WOLFCRYPT_ONLY\n#define HAVE_ED25519\n")
        active = ('wolfboot_sbom_active "wolfboot_sbom_probe"\n'
                  'wolfboot_sbom_active "WOLFCRYPT_ONLY"\n'
                  'wolfboot_sbom_active "HAVE_ED25519"\n'
                  'wolfboot_sbom_active "WOLFSSL_USER_SETTINGS"\n'
                  'wolfboot_sbom_active "WOLFBOOT_SIGN_ED25519"\n')
        with patch.object(SBOM, "preprocess", side_effect=[dump, active]) as run:
            text = SBOM.capture(self.arguments())
        self.assertIn("#define HAVE_ED25519\n", text)
        self.assertIn("#define WOLFCRYPT_ONLY\n", text)
        self.assertNotIn("STALE", text)
        self.assertNotIn("wolfboot_sbom_", text)
        command = run.call_args_list[0].args[0]
        self.assertIn("/Zc:preprocessor", command)
        self.assertIn("/MDd", command)
        self.assertIn("include with spaces", command)

    def test_unavailable_macro_dump_is_an_error(self):
        with patch.object(SBOM, "preprocess", return_value="ordinary C output"):
            with self.assertRaisesRegex(RuntimeError, "did not retain"):
                SBOM.capture(self.arguments())

    def test_missing_derived_feature_is_an_error(self):
        dump = "#define wolfboot_sbom_probe 2\n#define WOLFCRYPT_ONLY\n"
        active = ('wolfboot_sbom_active "wolfboot_sbom_probe"\n'
                  'wolfboot_sbom_active "WOLFCRYPT_ONLY"\n'
                  'wolfboot_sbom_active "WOLFSSL_USER_SETTINGS"\n')
        with patch.object(SBOM, "preprocess", side_effect=[dump, active]):
            with self.assertRaisesRegex(RuntimeError, "HAVE_ED25519"):
                SBOM.capture(self.arguments())

    def check_compiler_fixture(self, compiler, compiler_id):
        with tempfile.TemporaryDirectory(prefix="wolfboot sbom test ") as directory:
            settings = Path(directory) / "settings.h"
            settings.write_text("#ifdef WOLFSSL_USER_SETTINGS\n"
                                "#define WOLFCRYPT_ONLY\n#endif\n"
                                "#ifdef WOLFBOOT_SIGN_ED25519\n"
                                "#define HAVE_ED25519\n#endif\n"
                                "#define REMOVED 1\n#undef REMOVED\n"
                                "#define CHANGED 1\n#undef CHANGED\n"
                                "#define CHANGED 2\n", encoding="ascii")
            args = self.arguments(compiler, compiler_id, str(settings))
            text = SBOM.capture(args)
            self.assertIn("#define HAVE_ED25519\n", text)
            self.assertIn("#define CHANGED 2\n", text)
            self.assertNotIn("#define REMOVED", text)

    @unittest.skipUnless(shutil.which("clang-cl"), "clang-cl not installed")
    def test_clang_cl_fixture(self):
        self.check_compiler_fixture(shutil.which("clang-cl"), "Clang")

    @unittest.skipUnless(shutil.which("cl.exe"), "MSVC cl.exe not installed")
    def test_msvc_fixture(self):
        self.check_compiler_fixture(shutil.which("cl.exe"), "MSVC")


if __name__ == "__main__":
    unittest.main()
