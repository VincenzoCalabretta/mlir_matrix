{
  description = "MLIR-driven INT8 matrix accelerator for the ZUBoard 1CG";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.05";
    vitis-tools.url = "path:/home/v/opt/vitis-flake";
    zub_1cg.url = "git+ssh://git@10.10.0.101/v/zub_1cg.git?rev=9392cc2b4b87c7a3add18cf03e77a5b0154da28b";
  };

  outputs = { self, nixpkgs, vitis-tools, zub_1cg }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; };
      llvm = pkgs.llvmPackages_19;
      mlirDev = llvm.mlir.dev;
      llvmDev = llvm.libllvm.dev;
      vivado = vitis-tools.packages.${system}.vivado;
      xsct = vitis-tools.packages.${system}.xsct;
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
          vivado
          xsct
        ];
        extraShellHook = ''
          export MLIR_BIN="${llvm.mlir}/bin"
          export MLIR_INCLUDE="${mlirDev}/include"
          export MLIR_LIB="${llvm.mlir}/lib"
          export LLVM_INCLUDE="${llvmDev}/include"
          export LLVM_LIB="${llvm.libllvm.lib}/lib"
          export LLVM_BIN="${llvm.libllvm}/bin"
          export VIVADO="${vivado}/bin/vivado"
          export XSCT="${xsct}/bin/xsct"
          echo "mlir_matrix: LLVM/MLIR ${llvm.mlir.version}, Bazel $(bazel --version 2>/dev/null || true)"
        '';
      };
    };
}
