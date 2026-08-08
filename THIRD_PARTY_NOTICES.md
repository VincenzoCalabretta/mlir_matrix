# Third-party software and generated-artifact notices

Except where stated otherwise, original source and documentation in this
repository are licensed under Apache-2.0 WITH LLVM-exception as set out in
`LICENSE`. That license does not relicense third-party inputs, vendor tools,
or vendor-generated output.

## Dependency inventory

| Component | How it is used | License/status |
| --- | --- | --- |
| LLVM/MLIR 19 | Fetched through the Nix development environment and used to compile the MLIR pass and runtime | Apache-2.0 WITH LLVM-exception. The top-level license is the LLVM Project license text. LLVM/MLIR binaries and generated headers are build inputs, not vendored repository content. |
| Bazel `platforms` 0.0.11 and `rules_cc` 0.1.1 | Fetched from the Bazel Central Registry | Apache-2.0 under their upstream notices. Nothing from these modules is copied into a source release. |
| `zub_1cg` | Pinned Git dependency at scrubbed-history commit `9392cc2b4b87c7a3add18cf03e77a5b0154da28b`; supplies board metadata and `psu_init.tcl` | The pinned repository carries an MIT `LICENSE` and a `NOTICE`. Its notice identifies the PS-init and other Xilinx/AMD-generated files as subject to the vendor toolchain terms. Preserve both files when redistributing material copied from that dependency. Vendor reference PDFs and their derived text were removed from the complete dependency history before publication. |
| Nixpkgs and local Vitis flake | Development/build inputs selected by `flake.lock` and `flake.nix` | Independently licensed collections. The proprietary AMD tools are not stored in this repository and are not covered by this repository's license. |
| AMD/Xilinx Vivado and Vitis 2023.2 | Synthesis, implementation, bitstream generation, and board deployment | Proprietary software governed by the applicable AMD/Xilinx EULA. A repository license grants no right to redistribute these tools or their libraries. |
| AMD/Xilinx LogiCORE IP (`zynq_ultra_ps_e`, AXI DMA, SmartConnect, Processor System Reset) | Instantiated by `fpga/create_bd.tcl` and compiled into the FPGA design | Vendor IP. The Tcl design recipe is project source, but the IP implementation and generated netlists/bitstream remain subject to the AMD/Xilinx license and any IP entitlement. |

## Generated and board-specific files

| Tracked material | Provenance | Redistribution decision |
| --- | --- | --- |
| `fpga/artifacts/mmaccel.bit` | Vivado 2023.2 output for `xczu1cg-sbva484-1-e` | **Not Apache-licensed.** AMD's EULA permits distribution of qualifying Distributable Components converted to a machine-executable bitstream, only for programming a Xilinx device and subject to the EULA and any third-party IP terms. Retain this notice and do not market the bitstream for other devices. |
| `fpga/artifacts/psu_init.tcl` | Byte-identical to the file from the pinned `zub_1cg` dependency (SHA-256 `ee38a3b846798523c7278b0219dd20befdb868e4da40f5bba241f5772f56d2dc`), originally generated for the ZUBoard platform | **Not Apache-licensed and not cleared for unrestricted public redistribution.** AMD's EULA limits source/modifiable-form distribution of a Distributable Component to recipients holding a valid license for the same software. Keep this file out of a release intended for unrestricted redistribution unless AMD or the applicable rightsholder confirms broader permission; otherwise have licensed users regenerate it. |
| `fpga/artifacts/timing_summary.rpt`, `fpga/artifacts/utilization.rpt` | Vivado-generated reports for the project's design | May be published as project build evidence with their generated AMD/Xilinx copyright/tool headers intact. They are not granted under Apache-2.0 WITH LLVM-exception, and publication must not include proprietary tool libraries or confidential third-party IP. |
| `fpga/artifacts/manifest.json` | Project-generated hashes and provenance metadata | Apache-2.0 WITH LLVM-exception. A hash entry is not a license grant for the referenced artifact. |
| `fpga/zuboard_rgb_led.xdc` | Project constraint file containing ZUBoard pin assignments and electrical properties | Apache-2.0 WITH LLVM-exception for the authored file. Underlying board facts and connector/pin data remain attributable to the board vendor; no vendor PDF or CAD package is copied here. |
| Documentation and diagrams | Authored project material | Apache-2.0 WITH LLVM-exception unless a file says otherwise. No vendor PDF is currently tracked. Linking to an AMD/Avnet manual does not redistribute it. |
| Generated executables and host libraries | Outputs of LLVM, the system compiler, libc/libstdc++, and Nix dependencies | Not automatically covered solely by the project license. A binary release needs an exact link/dependency inventory and the corresponding runtime-library notices. No such binaries or vendor libraries should be committed without that audit. |

## AMD/Xilinx terms relied upon

The redistribution classification above uses sections 3(a)(3), 3(c), 4, and
9 of the AMD/Xilinx End User License Agreement for the 2022.2 tool release,
the agreement published for the licensing regime used by Vivado/Vitis 2023.2:

<https://download.amd.com/docnav/documents/eula/end-user-license-agreement_2022.2.pdf>

The precise installed-tool EULA and each licensed IP core's terms control. If
they differ, follow those terms. This inventory records the repository audit;
it is not legal advice or a warranty that a third party's particular binary
distribution satisfies export, patent, IP-core, or hardware-use restrictions.

## Release gate

An open-source release may include the original source, documentation,
manifest, constraint file, and appropriately noticed reports. The checked-in
bitstream may accompany a release only under AMD/Xilinx's device-limited
terms. The checked-in `psu_init.tcl` is a remaining publication blocker for an
unrestricted public source archive; regenerate it locally or obtain explicit
redistribution permission before treating the entire tree as publishable.
