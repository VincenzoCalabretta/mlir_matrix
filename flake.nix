{
  description = "MLIR-driven INT8 matrix accelerator for the ZUBoard 1CG";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.05";
    zub_1cg.url = "git+ssh://git@10.10.0.101/v/zub_1cg.git?rev=9392cc2b4b87c7a3add18cf03e77a5b0154da28b";
  };

  outputs = { self, nixpkgs, zub_1cg }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; };
      llvm = pkgs.llvmPackages_19;
      mlirDev = llvm.mlir.dev;
      llvmDev = llvm.libllvm.dev;
    in {
      devShells.${system}.default = zub_1cg.lib.mkDevShell {
        inherit system;
        extraPackages = [
          llvm.clang
          llvm.libllvm
          llvm.libllvm.lib
          llvm.mlir
          llvm.mlir.dev
          pkgs.verilator
        ];
        extraShellHook = ''
          export MLIR_BIN="${llvm.mlir}/bin"
          export MLIR_INCLUDE="${mlirDev}/include"
          export MLIR_LIB="${llvm.mlir}/lib"
          export LLVM_INCLUDE="${llvmDev}/include"
          export LLVM_LIB="${llvm.libllvm.lib}/lib"
          export LLVM_BIN="${llvm.libllvm}/bin"
          echo "mlir_matrix: LLVM/MLIR ${llvm.mlir.version}, Bazel $(bazel --version 2>/dev/null || true)"
        '';
      };
    };
}
