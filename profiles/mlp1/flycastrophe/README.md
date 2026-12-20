# Flycastrophe PGO profile

`profile.tar.gz` holds GCC `.gcda` profile data from an instrumented build of
the commit pinned in `config/mlp1-flycastrophe.lock.json`, trained on a
Miniloong Pocket 1.

`scripts/mlp1-flycastrophe-recipe.sh` verifies `pgo.profile_sha256` and checks
that `pgo.trained_commit` matches `core.source_commit` before building. It
unpacks the archive into `/tmp/pgo` inside the build container and builds from
`/tmp/src` into `/tmp/build` with `pgo.use_flags`, matching the Flycastrophe
package's build paths so GCC's mangled `.gcda` names line up and the final
`.so` matches `artifact.sha256` byte for byte.

## Updating the profile

Training happens in the Flycastrophe package repository, not in Cores-spruce.
A profile only fits the commit it was trained on; any mismatch stops the build.

When repinning `flycastrophe`:

1. Train, pack and verify the new profile and core in the Flycastrophe package
   repository.
2. Replace `profiles/mlp1/flycastrophe/profile.tar.gz` with the new archive.
3. Update `config/mlp1-flycastrophe.lock.json` (`core`, `submodules`, `pgo`
   and `artifact`) to match the package lock.
4. Update `info/mlp1/flycastrophe_libretro.info` if its version or metadata
   changed.
