"""Compile one mmaccel MLIR module into an AArch64 bare-metal object."""

def _mmaccel_kernel_impl(ctx):
    output = ctx.actions.declare_file(ctx.label.name + ".o")
    args = ctx.actions.args()
    args.add(ctx.file.src)
    args.add("--backend=" + ctx.attr.backend)
    args.add("--entry-symbol=" + ctx.attr.entry_symbol)
    command = """
set -euo pipefail
export LD_LIBRARY_PATH="$(dirname "$8"):$(dirname "$9")"
tmp_mlir="$TMPDIR/lowered.mlir"
tmp_llvm="$TMPDIR/lowered.ll"
"$1" "$2" "$3" "$4" > "$tmp_mlir"
"$5" --mlir-to-llvmir "$tmp_mlir" > "$tmp_llvm"
"$6" -O3 -mtriple=aarch64-none-elf -mcpu=cortex-a53 -filetype=obj "$tmp_llvm" -o "$7"
"""
    ctx.actions.run_shell(
        arguments = [
            ctx.executable.compiler.path,
            ctx.file.src.path,
            "--backend=" + ctx.attr.backend,
            "--entry-symbol=" + ctx.attr.entry_symbol,
            ctx.file._translate.path,
            ctx.file._llc.path,
            output.path,
            ctx.file._mlir_shared.path,
            ctx.file._llvm_shared.path,
        ],
        command = command,
        inputs = [ctx.file.src],
        outputs = [output],
        tools = [ctx.executable.compiler, ctx.file._translate, ctx.file._llc, ctx.file._mlir_shared, ctx.file._llvm_shared],
        mnemonic = "MMAccelCompile",
    )
    return [DefaultInfo(files = depset([output]))]

mmaccel_kernel = rule(
    implementation = _mmaccel_kernel_impl,
    attrs = {
        "src": attr.label(allow_single_file = [".mlir"], mandatory = True),
        "backend": attr.string(mandatory = True, values = ["cpu", "accelerator"]),
        "entry_symbol": attr.string(mandatory = True),
        "compiler": attr.label(default = "//compiler:mmaccel-opt", executable = True, cfg = "exec"),
        "_translate": attr.label(default = "@nix_mlir//:bin/mlir-translate", allow_single_file = True, cfg = "exec"),
        "_llc": attr.label(default = "@nix_mlir//:llvm_bin/llc", allow_single_file = True, cfg = "exec"),
        "_mlir_shared": attr.label(default = "@nix_mlir//:mlir_lib/libMLIR.so.19.1", allow_single_file = True, cfg = "exec"),
        "_llvm_shared": attr.label(default = "@nix_mlir//:llvm_lib/libLLVM.so.19.1", allow_single_file = True, cfg = "exec"),
    },
)
