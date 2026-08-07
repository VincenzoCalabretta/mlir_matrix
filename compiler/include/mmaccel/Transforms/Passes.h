#pragma once

#include "mlir/Pass/Pass.h"
#include <memory>
#include <string>

namespace mmaccel {

enum class Backend { CPU, Accelerator };

std::unique_ptr<mlir::Pass> createLowerMMAccelPass(Backend backend);

}  // namespace mmaccel
