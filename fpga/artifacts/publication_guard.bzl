"""Publication-policy checks for generated FPGA artifacts."""

def reject_restricted_sources(paths):
    if paths:
        fail("generated psu_init.tcl must not be present in the public artifact package")
