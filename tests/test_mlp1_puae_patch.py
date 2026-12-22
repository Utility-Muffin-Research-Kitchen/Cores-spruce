from pathlib import Path
import unittest


REPO_ROOT = Path(__file__).resolve().parents[1]


class Mlp1PuaePatchTest(unittest.TestCase):
    def test_patch_uses_only_the_puae_system_subdirectory(self) -> None:
        for core in ("puae", "puae2021"):
            patch = (REPO_ROOT / f"patches/mlp1/{core}.patch").read_text(encoding="utf-8")
            self.assertIn('+            "puae");', patch)
            self.assertIn("+         path_mkdir(retro_system_directory);", patch)
            self.assertNotIn("BIOS/PUAE", patch)
            self.assertNotIn("BIOS/AMIGA", patch)

    def test_patch_links_the_unix_math_dependency(self) -> None:
        for core in ("puae", "puae2021"):
            patch = (REPO_ROOT / f"patches/mlp1/{core}.patch").read_text(encoding="utf-8")
            self.assertIn("+   LDFLAGS += -lm -lpthread", patch)

    def test_a_halted_cpu_still_ends_the_frame(self) -> None:
        # Only puae2021 has this loop; puae ends the frame by itself.
        patch = (REPO_ROOT / "patches/mlp1/puae2021.patch").read_text(encoding="utf-8")
        halt = patch.split(" \t\t\tcpu_halt (regs.halted);\n", 1)[1]
        self.assertIn("+\t\t\t\tlibretro_frame_end = false;\n+\t\t\t\treturn 0;\n", halt)

    def test_archives_find_and_order_their_disks(self) -> None:
        for core in ("puae", "puae2021"):
            patch = (REPO_ROOT / f"patches/mlp1/{core}.patch").read_text(encoding="utf-8")
            # Both places that read an archive: the first disk and a later one.
            self.assertEqual(patch.count("+         lift_floppies(retro_temp_directory);"), 2)
            self.assertEqual(patch.count(" sort_disk_images(zip_m3u_list, zip_m3u_num);"), 2)
            self.assertIn('+   bool boot = strstr(name, "(Boot)") != NULL;', patch)
            self.assertIn('+                  || strstr(zip_first_disk, "(AGA)"))', patch)
            # Folders are made for an entry, so an entry must not leave the target.
            self.assertIn('+         log_cb(RETRO_LOG_WARN, "Unzip: Skipping %s\\n", filename_inzip);', patch)

    def test_a_missing_kickstart_message_names_the_folder(self) -> None:
        for core in ("puae", "puae2021"):
            patch = (REPO_ROOT / f"patches/mlp1/{core}.patch").read_text(encoding="utf-8")
            self.assertEqual(patch.count("not found! Put it in BIOS/puae"), 2)

    def test_build_normalizes_pinned_core_info_for_raw_images(self) -> None:
        build = (REPO_ROOT / "build-mlp1.sh").read_text(encoding="utf-8")
        self.assertIn("s/fdi|ipf/fdi|raw|ipf/", build)


if __name__ == "__main__":
    unittest.main()
