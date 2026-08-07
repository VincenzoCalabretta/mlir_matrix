# Generated FPGA artifacts

Run `bazel run //fpga:build_fpga` with Vivado and XSCT 2023.2, then run
`bazel run //fpga:publish_artifacts`. The publisher places the qualified
bitstream, matching `psu_init.tcl`, reports, and SHA-256 manifest here.

Generated artifacts are intentionally absent from the initial source commit
because the required proprietary Vivado 2023.2 installation is not available
in the open-source Nix environment.
