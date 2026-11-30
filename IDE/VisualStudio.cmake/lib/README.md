# wolfCrypt Visual Studio project

The `wolfcrypt.vcxproj` project and its associated `.vcxproj.filters` file
are intentionally kept in this `lib` directory.

CMake generates the wolfCrypt Visual Studio project in this subdirectory.
Keeping the project here preserves the CMake-generated directory layout
and avoids relocating the project or updating references each time CMake
regenerates the Visual Studio solution and project files.

The parent `wolfBoot.slnx` solution and the `ALL_BUILD.vcxproj` and
`wolfboot.vcxproj` projects reference `lib/wolfcrypt.vcxproj`.

Although Visual Studio does not require the project to reside in a `lib`
subdirectory, retaining this location maintains compatibility with the
CMake build and regeneration process.

Do not delete this entire directory when cleaning build outputs. Preserve
this README and the project and filter files. Generated build outputs,
such as the `Debug` directory, can be cleaned separately. User-specific
`.vcxproj.user` files should not be committed to the repository.

CMake regeneration may reintroduce machine-specific paths into generated
project files. Review regenerated files for portability before committing.
