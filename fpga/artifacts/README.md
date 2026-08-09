# Generated FPGA artifacts

Run `bazel run //fpga:build_fpga` with a licensed Vivado and XSCT 2023.2
installation, then run `bazel run //fpga:publish_artifacts`. The publisher
places the qualified bitstream, reports, and SHA-256 manifest here.

The source-form `psu_init.tcl` is generated locally into ignored
`fpga/build/` and is intentionally never copied into this public artifact
directory.

Generated artifacts are intentionally absent from the initial source commit
because the required proprietary Vivado 2023.2 installation is not available
in the open-source Nix environment.
