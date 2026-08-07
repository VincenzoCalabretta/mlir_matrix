module {
  func.func @matmul(
      %lhs: memref<64x64xi8>,
      %rhs: memref<64x64xi8>,
      %output: memref<64x64xi32>) -> i32 {
    %status = mmaccel.matmul %lhs, %rhs, %output :
        memref<64x64xi8>, memref<64x64xi8> -> memref<64x64xi32>
    return %status : i32
  }
}
