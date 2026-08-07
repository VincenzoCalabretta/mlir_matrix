module {
  func.func @matmul(%a: memref<32x64xi8>, %b: memref<64x64xi8>,
                    %c: memref<64x64xi32>) -> i32 {
    %s = mmaccel.matmul %a, %b, %c : memref<32x64xi8>, memref<64x64xi8> -> memref<64x64xi32>
    return %s : i32
  }
}
