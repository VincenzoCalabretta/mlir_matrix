"""Expose the Nix-provided LLVM/MLIR distribution to Bazel."""

def _required_env(repository_ctx, name):
    value = repository_ctx.os.environ.get(name)
    if not value:
        fail("%s is unset; enter the project with `nix develop`" % name)
    return value

def _mlir_repo_impl(repository_ctx):
    paths = {
        "mlir_include": _required_env(repository_ctx, "MLIR_INCLUDE"),
        "llvm_include": _required_env(repository_ctx, "LLVM_INCLUDE"),
        "mlir_lib": _required_env(repository_ctx, "MLIR_LIB"),
        "llvm_lib": _required_env(repository_ctx, "LLVM_LIB"),
        "bin": _required_env(repository_ctx, "MLIR_BIN"),
        "llvm_bin": _required_env(repository_ctx, "LLVM_BIN"),
    }
    for destination, source in paths.items():
        repository_ctx.symlink(source, destination)
    repository_ctx.file("BUILD.bazel", """
package(default_visibility = ["//visibility:public"])

cc_library(
    name = "headers",
    hdrs = glob(["mlir_include/**/*.h", "mlir_include/**/*.inc", "llvm_include/**/*.h", "llvm_include/**/*.def", "llvm_include/**/*.inc"]),
    includes = ["mlir_include", "llvm_include"],
)

filegroup(
    name = "td_files",
    srcs = glob(["mlir_include/**/*.td"]),
)

cc_import(
    name = "mlir_shared",
    shared_library = "mlir_lib/libMLIR.so",
)

cc_import(
    name = "llvm_shared",
    shared_library = "llvm_lib/libLLVM.so",
)

cc_library(
    name = "mlir",
    deps = [":headers", ":mlir_shared", ":llvm_shared"],
)

exports_files([
    "bin/mlir-tblgen",
    "bin/mlir-translate",
    "mlir_include/mlir/IR/OpBase.td",
    "mlir_lib/libMLIR.so.19.1",
    "llvm_lib/libLLVM.so.19.1",
    "llvm_bin/llc",
])
""")

_mlir_repo = repository_rule(
    implementation = _mlir_repo_impl,
    environ = ["MLIR_BIN", "MLIR_INCLUDE", "MLIR_LIB", "LLVM_BIN", "LLVM_INCLUDE", "LLVM_LIB"],
)

def _mlir_config_impl(_ctx):
    _mlir_repo(name = "nix_mlir")

mlir_config = module_extension(implementation = _mlir_config_impl)
